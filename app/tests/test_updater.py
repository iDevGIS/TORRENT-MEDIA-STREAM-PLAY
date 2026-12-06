"""Updates (updater.py) against a fake GitHub on 127.0.0.1 (a free port picked by the OS): version order,
release notes, the CHANGELOG sections for "What's new", the download check, and the Updater states."""
import hashlib
import http.server
import json
import os
import threading
import time

import pytest
from PySide6.QtCore import QCoreApplication, QSettings

from p2pstream import __version__, updater
from p2pstream.updater import UpdateError

BLOB = os.urandom(700_000)
SETUP = "TORRENT-MEDIA-STREAM-PLAY-9.0.0-windows-x64-setup.exe"


@pytest.fixture()
def github():
    """A fake releases/latest. Change state["release"] / state["blob"] to change what it serves."""
    state = {"blob": BLOB}

    class H(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path == "/latest":
                body = json.dumps(state["release"]).encode()
            elif self.path == "/setup.exe":
                body = state["blob"]
            else:
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *a):
            pass

    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
    base = f"http://127.0.0.1:{srv.server_port}"
    state["url"] = base + "/latest"
    state["release"] = {
        "tag_name": "v9.0.0", "html_url": base + "/page",
        "body": "Big one.\n\n### Added\n- Things.\n\n## Download\n\n- the setup",
        "assets": [
            {"name": "TORRENT-MEDIA-STREAM-PLAY-9.0.0-windows-x64.zip", "browser_download_url": base + "/zip", "size": 1},
            {"name": SETUP, "browser_download_url": base + "/setup.exe", "size": len(BLOB),
             "digest": "sha256:" + hashlib.sha256(BLOB).hexdigest()},
        ],
    }
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    yield state
    srv.shutdown()


def test_version_order():
    assert updater.is_newer("1.10.0", "1.9.9")
    assert updater.is_newer("v2.0", "1.99.99")
    assert updater.is_newer("1.3.3.1", "1.3.3")
    assert not updater.is_newer("1.3.3", "1.3.3")
    assert not updater.is_newer("1.3.3-beta", "1.3.3")
    assert not updater.is_newer("garbage", "0.1")


def test_whats_new_reads_the_changelog():
    log = ("# Changelog\n\n## [Unreleased]\n\n### Added\n- not yet\n\n"
           "## [1.4.0] - 2026-12-07\n\n### Added\n- Updates.\n\n"
           "## [1.3.3] - 2026-12-06\n\n### Changed\n- Tray menu.\n\n"
           "## [1.3.2] - 2026-12-06\n\n### Added\n- Tray panel.\n\n"
           "[1.4.0]: https://example/compare\n[1.3.3]: https://example/x\n")
    got = updater.notes_since(log, "1.3.2", "1.4.0")
    assert [n["version"] for n in got] == ["1.4.0", "1.3.3"]
    assert got[0]["date"] == "2026-12-07" and got[0]["text"] == "### Added\n- Updates."
    assert "https://example" not in got[1]["text"]
    assert [n["version"] for n in updater.notes_since(log, "", "1.3.3")] == ["1.3.3"]
    # the real, shipped changelog has a section for this version
    with open(updater.changelog_path(), encoding="utf-8") as f:
        assert updater.notes_since(f.read(), "", __version__)[0]["version"] == __version__


def test_latest_release_and_checked_download(github, tmp_path):
    rel = updater.latest(github["url"])
    assert rel["version"] == "9.0.0"
    assert rel["notes"] == "Big one.\n\n### Added\n- Things."          # the download part is cut off
    assert rel["asset"]["name"] == SETUP and rel["asset"]["sha256"] == hashlib.sha256(BLOB).hexdigest()

    seen = []
    path = updater.download(rel["asset"], str(tmp_path), lambda d, t: seen.append((d, t)))
    assert open(path, "rb").read() == BLOB and seen[-1] == (len(BLOB), len(BLOB))

    # a file that doesn't match GitHub's SHA-256 is thrown away
    github["blob"] = BLOB[:-1] + bytes([BLOB[-1] ^ 1])
    with pytest.raises(UpdateError) as e:
        updater.download(rel["asset"], str(tmp_path / "bad"))
    assert e.value.code == "bad_file" and os.listdir(tmp_path / "bad") == []

    with pytest.raises(UpdateError) as e:
        updater.download(rel["asset"], str(tmp_path / "stop"), cancelled=lambda: True)
    assert e.value.code == "cancelled"

    with pytest.raises(UpdateError) as e:
        updater.latest(github["url"].replace("/latest", "/nothing"))
    assert e.value.code == "offline"


def test_setup_runs_silently_in_the_same_folder(monkeypatch):
    monkeypatch.setenv("ProgramFiles", r"C:\Program Files")
    user = updater.setup_args(r"C:\Users\me\AppData\Local\Programs\TORRENT-MEDIA-STREAM-PLAY")
    assert "/SILENT" in user and "/relaunch=1" in user and "/CURRENTUSER" in user
    assert user[-1] == r"/DIR=C:\Users\me\AppData\Local\Programs\TORRENT-MEDIA-STREAM-PLAY"
    assert "/ALLUSERS" in updater.setup_args(r"C:\Program Files\TORRENT-MEDIA-STREAM-PLAY")


def _wait(app, cond, timeout=15):
    end = time.time() + timeout
    while not cond() and time.time() < end:
        app.processEvents()
        time.sleep(0.02)
    assert cond()


def test_updater_finds_downloads_and_hands_over_setup(github, tmp_path, monkeypatch):
    app = QCoreApplication.instance() or QCoreApplication([])
    monkeypatch.setenv("P2PSTREAM_UPDATE_URL", github["url"])
    monkeypatch.setattr(updater, "installed_dir", lambda: str(tmp_path / "app"))   # as if installed with Setup
    settings = QSettings(str(tmp_path / "settings.ini"), QSettings.IniFormat)
    up = updater.Updater(settings, str(tmp_path / "data"))
    found, setup = [], []
    up.found.connect(found.append)
    up.installRequested.connect(setup.append)

    assert up.autoCheck and up.canInstall
    up.check()
    _wait(app, lambda: up.state != "checking")
    assert up.state == "available" and up.version == "9.0.0" and found == ["9.0.0"]
    up.check()
    _wait(app, lambda: not up.busy)              # from "available" the check is quiet: the offer stays up
    assert up.state == "available" and found == ["9.0.0"]     # one balloon per version

    up.download()
    _wait(app, lambda: up.state != "downloading")
    assert up.state == "ready" and up.done == len(BLOB)
    up.install()                                 # one last look at GitHub, then the Setup
    _wait(app, lambda: setup)
    assert len(setup) == 1 and open(setup[0], "rb").read() == BLOB

    # the next start cleans up the downloaded Setup
    updater.Updater(settings, str(tmp_path / "data"))
    assert os.listdir(tmp_path / "data" / "updates") == []

    # nothing newer
    github["release"]["tag_name"] = "v" + __version__
    up.check()
    _wait(app, lambda: not up.busy)
    assert up.state == "latest" and up.lastCheck > 0

    # "What's new" shows once, after an update, never on the first start
    settings.remove("lastVersion")
    assert up.takeUpdatedFrom() == ""
    settings.setValue("lastVersion", "0.9.0")
    assert up.takeUpdatedFrom() == "0.9.0"
    assert up.takeUpdatedFrom() == ""


def _release(github, version):
    """Make the fake GitHub's latest release `version`, with a Setup named after it."""
    name = f"TORRENT-MEDIA-STREAM-PLAY-{version}-windows-x64-setup.exe"
    github["release"]["tag_name"] = "v" + version
    github["release"]["assets"][1]["name"] = name
    return name


def test_updater_offers_the_latest_not_the_next(github, tmp_path, monkeypatch):
    """1.6.2 found (or downloaded), then 1.7.0 comes out: the app must offer 1.7.0, not install 1.6.2 first and
    1.7.0 after it (an older offer used to stay up until a day had passed)."""
    app = QCoreApplication.instance() or QCoreApplication([])
    monkeypatch.setenv("P2PSTREAM_UPDATE_URL", github["url"])
    monkeypatch.setattr(updater, "installed_dir", lambda: str(tmp_path / "app"))
    settings = QSettings(str(tmp_path / "settings.ini"), QSettings.IniFormat)
    up = updater.Updater(settings, str(tmp_path / "data"))
    setup = []
    up.installRequested.connect(setup.append)

    _release(github, "9.0.0")
    up.check()
    _wait(app, lambda: not up.busy)
    assert up.state == "available" and up.version == "9.0.0"

    # a newer release while the older one is offered: checking again (opening Updates, the daily check) moves on
    _release(github, "9.1.0")
    up.check()
    _wait(app, lambda: not up.busy)
    assert up.state == "available" and up.version == "9.1.0"

    up.download()
    _wait(app, lambda: not up.busy)
    assert up.state == "ready"
    old = os.path.join(tmp_path, "data", "updates", "TORRENT-MEDIA-STREAM-PLAY-9.1.0-windows-x64-setup.exe")
    assert os.path.isfile(old)

    # downloaded, and a newer one comes out before "Restart to update": the newer one is fetched, not installed blind
    new = _release(github, "9.2.0")
    up.install()
    _wait(app, lambda: up.state == "ready" and up.version == "9.2.0" and not up.busy)
    assert setup == [] and not os.path.exists(old)
    up.install()
    _wait(app, lambda: setup)
    assert os.path.basename(setup[0]) == new

    # offline at "Restart to update": install what was downloaded
    setup.clear()
    up.url = up.url.replace("/latest", "/gone")
    up.install()
    _wait(app, lambda: setup)
    assert os.path.basename(setup[0]) == new and up.state == "ready"
