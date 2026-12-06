"""
Updates: ask GitHub for the latest release, download its Windows installer, check it, and run it.

- `latest()` reads https://api.github.com/repos/<repo>/releases/latest (drafts and pre-releases are never
  returned there). GitHub sees the request: this computer's IP address and the User-Agent
  "TORRENT-MEDIA-STREAM-PLAY/<version>". Nothing else is sent. PRIVACY.md says so; keep it true.
- `download()` checks the file against the SHA-256 GitHub lists for the asset ("digest") and its size.
  The app is not code-signed yet, so this proves the file is the one attached to our release, nothing more.
- Only an installed copy (Setup, with unins000.exe next to the exe) updates itself. A portable folder or a
  dev run just opens the release page.
- `notes_since()` reads the CHANGELOG.md shipped with the app for "What's new" after an update.

The Qt side (`Updater`) runs the network work on threads and is the `updater` object in QML.
P2PSTREAM_UPDATE_URL points the check at another URL (tests, a dry run).
"""
from __future__ import annotations

import hashlib
import json
import logging
import os
import re
import subprocess
import sys
import threading
import time
import urllib.request

from PySide6.QtCore import Property, QObject, QSettings, QTimer, QUrl, Signal, Slot
from PySide6.QtGui import QDesktopServices

from . import DISPLAY_NAME, __version__

REPO = "iDevGIS/TORRENT-MEDIA-STREAM-PLAY"
API = f"https://api.github.com/repos/{REPO}/releases/latest"
RELEASES = f"https://github.com/{REPO}/releases"
ASSET_SUFFIX = "-windows-x64-setup.exe"
CHECK_EVERY = 24 * 3600          # seconds between automatic checks
FIRST_CHECK_DELAY = 20_000       # ms after start: let the library and the window come up first
log = logging.getLogger("p2pstream")


class UpdateError(Exception):
    """code: offline | bad_reply | no_asset | bad_file | cancelled"""

    def __init__(self, code: str, detail: str = ""):
        super().__init__(f"{code}: {detail}" if detail else code)
        self.code = code


# -- versions and notes -----------------------------------------------------------------------
def parse_version(v: str) -> tuple[int, ...]:
    """'v1.4.0' -> (1, 4, 0). Anything after the numbers (a '-beta' tag) is ignored."""
    m = re.match(r"\s*v?(\d+(?:\.\d+)*)", v or "")
    return tuple(int(x) for x in m.group(1).split(".")) if m else (0,)


def is_newer(candidate: str, current: str) -> bool:
    a, b = parse_version(candidate), parse_version(current)
    n = max(len(a), len(b))
    return a + (0,) * (n - len(a)) > b + (0,) * (n - len(b))


def release_notes(body: str) -> str:
    """A release's text without the download instructions and links that follow it."""
    body = (body or "").replace("\r\n", "\n")
    cut = re.search(r"^##\s+Download\b", body, re.M)
    return (body[:cut.start()] if cut else body).strip()


def notes_since(changelog: str, since: str, upto: str) -> list[dict]:
    """CHANGELOG.md sections newer than `since`, up to and including `upto`, newest first:
    [{version, date, text}]. `since` = '' gives just `upto`."""
    out = []
    parts = re.split(r"^## \[([^\]]+)\](?:\s*-\s*(\S+))?[^\n]*\n", changelog.replace("\r\n", "\n"), flags=re.M)
    # parts: [head, ver1, date1, text1, ver2, date2, text2, ...]
    for i in range(1, len(parts) - 2, 3):
        ver, date, text = parts[i], parts[i + 1] or "", parts[i + 2]
        if not re.match(r"\d", ver):          # [Unreleased]
            continue
        if is_newer(ver, upto):
            continue
        if since and not is_newer(ver, since):
            break
        text = re.split(r"^\[[^\]]+\]:\s", text, flags=re.M)[0]      # the compare links at the end
        out.append({"version": ver, "date": date, "text": text.strip()})
        if not since:
            break
    return out


def changelog_path() -> str:
    """CHANGELOG.md: bundled next to the package in the exe, at the repo root in a dev run."""
    from .platform import resource_dir
    here = os.path.dirname(os.path.abspath(__file__))
    for p in (os.path.join(resource_dir(), "p2pstream", "CHANGELOG.md"), os.path.join(here, "CHANGELOG.md"),
              os.path.join(os.path.dirname(os.path.dirname(here)), "CHANGELOG.md")):
        if os.path.isfile(p):
            return p
    return ""


# -- network ------------------------------------------------------------------------------------
def _get(url: str, timeout: float):
    req = urllib.request.Request(url, headers={
        "User-Agent": f"{DISPLAY_NAME}/{__version__}",
        "Accept": "application/vnd.github+json",
    })
    return urllib.request.urlopen(req, timeout=timeout)   # noqa: S310 - https (or a test URL)


def latest(url: str = API, timeout: float = 15) -> dict:
    """The latest release: {version, notes, page, asset: {name, url, size, sha256} or None}."""
    try:
        with _get(url, timeout) as r:
            data = json.loads(r.read().decode("utf-8"))
    except (OSError, ValueError) as e:
        raise UpdateError("offline" if isinstance(e, OSError) else "bad_reply", str(e)) from None
    if not isinstance(data, dict) or not data.get("tag_name"):
        raise UpdateError("bad_reply", "no tag_name")
    asset = None
    for a in data.get("assets") or []:
        name = str(a.get("name", ""))
        if name.endswith(ASSET_SUFFIX) and a.get("browser_download_url"):
            digest = str(a.get("digest") or "")
            asset = {"name": name, "url": a["browser_download_url"], "size": int(a.get("size") or 0),
                     "sha256": digest[7:].lower() if digest.startswith("sha256:") else ""}
            break
    return {"version": str(data["tag_name"]).lstrip("v"), "notes": release_notes(str(data.get("body") or "")),
            "page": str(data.get("html_url") or RELEASES), "asset": asset}


def download(asset: dict, folder: str, progress=None, cancelled=None, timeout: float = 30) -> str:
    """Download a release asset into `folder` and check it. Returns the file's path.
    progress(done, total) is called as it goes; cancelled() -> True stops it."""
    if not asset or not asset.get("url"):
        raise UpdateError("no_asset")
    os.makedirs(folder, exist_ok=True)
    name = os.path.basename(asset["name"])
    final = os.path.join(folder, name)
    part = final + ".part"
    sha = hashlib.sha256()
    done = 0
    try:
        with _get(asset["url"], timeout) as r, open(part, "wb") as f:
            total = int(asset.get("size") or r.headers.get("Content-Length") or 0)
            while True:
                if cancelled and cancelled():
                    raise UpdateError("cancelled")
                chunk = r.read(256 * 1024)
                if not chunk:
                    break
                f.write(chunk)
                sha.update(chunk)
                done += len(chunk)
                if progress:
                    progress(done, total)
    except OSError as e:
        _remove(part)
        raise UpdateError("offline", str(e)) from None
    except UpdateError:
        _remove(part)
        raise
    if (asset.get("size") and done != asset["size"]) or (asset.get("sha256") and sha.hexdigest() != asset["sha256"]):
        _remove(part)
        raise UpdateError("bad_file", f"{done} bytes, sha256 {sha.hexdigest()}")
    os.replace(part, final)
    return final


def _remove(path: str) -> None:
    try:
        os.remove(path)
    except OSError:
        pass


# -- installing -----------------------------------------------------------------------------------
def installed_dir() -> str:
    """The folder of an installed (Setup) copy, or '' for a portable folder or a dev run."""
    if sys.platform != "win32" or not getattr(sys, "frozen", False):
        return ""
    d = os.path.dirname(os.path.abspath(sys.executable))
    return d if os.path.isfile(os.path.join(d, "unins000.exe")) else ""


def setup_args(app_dir: str) -> list[str]:
    """Run Setup with only a progress bar, into the same folder, then start the app again (/relaunch=1 is
    read by installer.iss). Program Files means it was installed for all users: Setup asks for admin."""
    pf = [os.environ.get(k, "") for k in ("ProgramFiles", "ProgramW6432", "ProgramFiles(x86)")]
    everyone = any(p and os.path.normcase(app_dir).startswith(os.path.normcase(p) + os.sep) for p in pf)
    return ["/SILENT", "/SUPPRESSMSGBOXES", "/NORESTART", "/CLOSEAPPLICATIONS", "/relaunch=1",
            "/ALLUSERS" if everyone else "/CURRENTUSER", f"/DIR={app_dir}"]


def run_setup(path: str, app_dir: str) -> None:
    """Start Setup on its own (it outlives this app, which must quit right after). Its log goes to
    update-setup.log in the data folder (next to updates/), kept until the next update."""
    flags = 0x00000008 | 0x00000200 if sys.platform == "win32" else 0   # DETACHED_PROCESS | NEW_PROCESS_GROUP
    log_file = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(path))), "update-setup.log")
    proc = subprocess.Popen([path, *setup_args(app_dir), f"/LOG={log_file}"], close_fds=True, creationflags=flags)
    log.info("update: Setup started (pid %s), log %s", proc.pid, log_file)


# -- the QML side -------------------------------------------------------------------------------
class Updater(QObject):
    """state: idle | checking | latest | available | downloading | ready | error
    error: offline | bad_reply | no_asset | bad_file"""
    changed = Signal()
    progressChanged = Signal()
    found = Signal(str)                      # a new version (once per version: tray notification)
    installRequested = Signal(str)           # the checked Setup .exe: app.py quits, then runs it
    _finished = Signal(str, object)          # from the worker threads (queued to the GUI thread)
    _progress = Signal(float, float)

    def __init__(self, settings: QSettings, data_dir: str, parent=None):
        super().__init__(parent)
        self.settings = settings
        self.folder = os.path.join(data_dir, "updates")
        self.url = os.environ.get("P2PSTREAM_UPDATE_URL") or API
        self._state = "idle"
        self._error = ""
        self._release: dict = {}
        self._done = 0.0
        self._total = 0.0
        self._file = ""
        self._file_version = ""   # the version of the downloaded Setup in _file
        self._install_after = False   # "Restart to update" pressed: install once the last look at GitHub is done
        self._cancel = False
        self._closed = False      # set at quit: a thread still running must not signal a deleted object
        self._busy = False
        self._finished.connect(self._on_finished)
        self._progress.connect(self._on_progress)
        self._timer = QTimer(self)
        self._timer.setInterval(3600_000)    # look every hour whether a day has passed since the last check
        self._timer.timeout.connect(self._maybe_check)
        self._clean()

    def start(self):
        """Automatic checks: the first soon after start, then once a day."""
        QTimer.singleShot(FIRST_CHECK_DELAY, self._maybe_check)
        self._timer.start()

    def _clean(self):
        """Setup files from earlier updates (the app now runs from what they installed)."""
        if os.path.isdir(self.folder):
            for name in os.listdir(self.folder):
                _remove(os.path.join(self.folder, name))

    # -- properties
    @Property(str, notify=changed)
    def state(self):
        return self._state

    @Property(str, notify=changed)
    def error(self):
        return self._error

    @Property(str, constant=True)
    def current(self):
        return __version__

    @Property(str, notify=changed)
    def version(self):
        return self._release.get("version", "")

    @Property(str, notify=changed)
    def notes(self):
        return self._release.get("notes", "")

    @Property(float, notify=changed)
    def size(self):
        return float((self._release.get("asset") or {}).get("size") or 0)

    @Property(bool, constant=True)
    def canInstall(self):
        """An installed copy updates itself; a portable one is sent to the release page."""
        return bool(installed_dir())

    @Property(float, notify=progressChanged)
    def done(self):
        return self._done

    @Property(float, notify=progressChanged)
    def total(self):
        return self._total

    def _get_auto(self):
        return self.settings.value("checkUpdates", True, type=bool)

    def _set_auto(self, v):
        self.settings.setValue("checkUpdates", bool(v))
        self.changed.emit()

    autoCheck = Property(bool, _get_auto, _set_auto, notify=changed)

    @Property(bool, notify=changed)
    def busy(self):
        """A check or download is running (a check from "available" / "ready" keeps that state while it runs)."""
        return self._busy

    @Property(float, notify=changed)
    def lastCheck(self):
        return float(self.settings.value("lastUpdateCheck", 0) or 0)

    # -- actions
    def _maybe_check(self):
        if self.autoCheck and not self._busy and self._state != "downloading" \
                and time.time() - self.lastCheck >= CHECK_EVERY - 600:
            self.check()

    def _set(self, state, error=""):
        self._state, self._error = state, error
        self.changed.emit()

    def _emit(self, signal, *args):
        if self._closed:
            return
        try:
            signal.emit(*args)
        except RuntimeError:       # the Updater went away between the check and the emit (quit)
            pass

    def close(self):
        """At quit: stop a download that is still running and keep its thread quiet."""
        self._closed = self._cancel = True

    def _run(self, kind, fn):
        self._busy = True

        def work():
            try:
                result = fn()
            except UpdateError as e:
                result = e
            except Exception as e:   # noqa: BLE001 - never let a thread die silently
                log.exception("update %s", kind)
                result = UpdateError("offline", repr(e))
            self._emit(self._finished, kind, result)
        threading.Thread(target=work, name=f"update-{kind}", daemon=True).start()

    @Slot()
    def check(self):
        """Ask GitHub for the latest release. From "available" or "ready" the check is quiet: the offer stays up
        while it runs, and moves on to a newer release if one came out since (never offer the next one but one)."""
        if self._busy:
            return
        if self._state in ("available", "ready"):
            self._busy = True
            self.changed.emit()
        else:
            self._set("checking")
        self._run("check", lambda: latest(self.url))

    @Slot()
    def download(self):
        asset = self._release.get("asset")
        if self._busy or self._state != "available":
            return
        if not self.canInstall:
            QDesktopServices.openUrl(QUrl(self._release.get("page") or RELEASES))
            return
        self._cancel = False
        self._done, self._total = 0.0, float((asset or {}).get("size") or 0)
        self._set("downloading")
        self._run("download", lambda: download(asset, self.folder, lambda d, t: self._emit(self._progress, d, t),
                                               lambda: self._cancel))

    @Slot()
    def retry(self):
        """After an error: download again if a newer version was found, else check again."""
        if self._busy:
            return
        if self._release and is_newer(self._release.get("version", ""), __version__)                 and (self._release.get("asset") or not self.canInstall):
            self._set("available")
            self.download()
        else:
            self.check()

    @Slot()
    def cancel(self):
        self._cancel = True

    @Slot()
    def install(self):
        """Restart to update: one last look at GitHub first, so a release that came out after the download is the
        one installed (it is downloaded, then "Restart to update" again). Offline: install what was downloaded."""
        if self._state != "ready" or not self._file:
            return
        self._install_after = True
        self.check()

    def _hand_over(self):
        log.info("update: installing %s", self._file)
        self.installRequested.emit(self._file)

    @Slot()
    def openPage(self):
        QDesktopServices.openUrl(QUrl(self._release.get("page") or RELEASES))

    @Slot(str, result="QVariantList")
    def notesSince(self, since: str):
        """What changed after version `since` up to this one, from the bundled CHANGELOG.md."""
        path = changelog_path()
        if not path:
            return []
        with open(path, encoding="utf-8") as f:
            return notes_since(f.read(), since, __version__)

    @Slot(result=str)
    def takeUpdatedFrom(self) -> str:
        """The version that ran before this one, once, right after an update ('' otherwise). The first
        start ever is not an update."""
        before = str(self.settings.value("lastVersion", "") or "")
        self.settings.setValue("lastVersion", __version__)
        return before if before and is_newer(__version__, before) else ""

    def _on_progress(self, done, total):
        self._done, self._total = done, total
        self.progressChanged.emit()

    def _on_finished(self, kind, result):
        self._busy = False
        if kind == "check":
            install, self._install_after = self._install_after, False
            if isinstance(result, UpdateError):
                log.info("update check failed: %s", result)
                if self._state in ("available", "ready"):    # a quiet check: keep the offer
                    self.changed.emit()
                    if install and self._state == "ready":
                        self._hand_over()
                    return
                self._set("error", result.code)
                return
            self.settings.setValue("lastUpdateCheck", time.time())
            self._release = result
            if not is_newer(result["version"], __version__):
                self._drop_file()
                self._set("latest")
                return
            if self._state == "ready" and self._file and self._file_version == result["version"]:
                self.changed.emit()                          # what was downloaded is still the latest
                if install:
                    self._hand_over()
                return
            self._drop_file()                                # a newer release than the one downloaded
            if install:
                log.info("update: %s came out since the download, getting it instead", result["version"])
            if self.canInstall and not result.get("asset"):
                self._set("error", "no_asset")
                return
            log.info("update: %s is available", result["version"])
            self._set("available")
            if str(self.settings.value("notifiedVersion", "")) != result["version"]:
                self.settings.setValue("notifiedVersion", result["version"])
                self.found.emit(result["version"])
            if install:
                self.download()
        elif kind == "download":
            if isinstance(result, UpdateError):
                log.info("update download failed: %s", result)
                if result.code == "cancelled":
                    self._set("available")
                else:
                    self._set("error", result.code)
                return
            self._file = result
            self._file_version = self._release.get("version", "")
            self._set("ready")

    def _drop_file(self):
        """Forget (and delete) a downloaded Setup that is no longer the one to install."""
        if self._file:
            _remove(self._file)
        self._file, self._file_version = "", ""
