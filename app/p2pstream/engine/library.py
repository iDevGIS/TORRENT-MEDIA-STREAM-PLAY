"""
Library: the lessons this computer has, kept across restarts.

- library.json lists the lessons (source, save path, watch position, paused).
- resume/<id>.resume holds libtorrent resume data with the info dict, so a lesson
  added by magnet comes back without asking peers for metadata, and finished
  lessons start seeding again without re-hashing.
- a local video (local.py: the user's own files, no torrent) is a lesson with `local` set; `folders` in
  library.json are the media folders it looks through.
- thumbs/<id>.jpg is a frame from the video, taken by the player (see thumb_path).

No Qt here: the UI polls `poll()` and `snapshot()` on a timer.
"""
from __future__ import annotations

import ipaddress
import json
import logging
import os
import pathlib
import random
import shutil
import socket
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import asdict, dataclass, field

import libtorrent as lt

from .reach import Reach
from .session import CLIENT_NAME, set_upload_off, upload_is_off
from .. import __version__, geo, tags
from . import local
from .local import LocalHandle, open_stream
from ..names import pretty_title
from .streamer import AUDIO_EXT, SUB_EXT, Streamer, pad_parts, pick_video, plan_priorities, set_priorities, video_files

log = logging.getLogger("p2pstream")

SAVE_EVERY = 60.0  # seconds between periodic resume-data saves
SCAN_EVERY = 120.0  # seconds between looks at the media folders (on a worker thread)


class SourceError(ValueError):
    """Bad input. `code` is one of: empty, not_magnet, bad_magnet, bad_torrent, not_found."""

    def __init__(self, code: str, detail: str = ""):
        super().__init__(detail or code)
        self.code = code


def parse_source(src: str) -> lt.add_torrent_params:
    src = (src or "").strip().strip('"').strip()
    if not src:
        raise SourceError("empty")
    if src.lower().startswith("magnet:"):
        try:
            return lt.parse_magnet_uri(src)
        except Exception as e:
            raise SourceError("bad_magnet", str(e)) from e
    if src.lower().startswith("file:///"):
        src = src[8:] if os.name == "nt" else src[7:]
    if src.lower().endswith(".torrent") or os.path.isfile(src):
        if not os.path.isfile(src):
            raise SourceError("not_found", src)
        try:
            atp = lt.add_torrent_params()
            atp.ti = lt.torrent_info(src)
            return atp
        except Exception as e:
            raise SourceError("bad_torrent", str(e)) from e
    raise SourceError("not_magnet", src)


def check_web_seed(url: str) -> str:
    """The URL cleaned up, or "" if it can't be a web seed (http/https with a host)."""
    url = (url or "").strip()
    try:
        u = urllib.parse.urlsplit(url)
    except ValueError:
        return ""
    if u.scheme.lower() not in ("http", "https") or not u.hostname or any(c.isspace() for c in url):
        return ""
    return url


def with_web_seeds(magnet: str, urls: list[str]) -> str:
    """The magnet link with a ws= for each URL it doesn't carry yet."""
    have = set(urllib.parse.parse_qs(magnet.partition("?")[2]).get("ws", []))
    extra = "".join("&ws=" + urllib.parse.quote(u, safe="") for u in urls if u not in have)
    return magnet + extra


def seed_file_url(url: str, ti: lt.torrent_info, index: int) -> str:
    """The URL libtorrent asks a web seed for one file (BEP 19): a folder URL (ending in /) gets the file's path
    in the torrent, the torrent's own folder included; a torrent with several files always takes a folder URL."""
    fs = ti.layout()
    if ti.num_files() > 1 and not url.endswith("/"):
        url += "/"
    if url.endswith("/"):
        url += urllib.parse.quote(fs.file_path(index).replace("\\", "/"), safe="/")
    return url


def net_error(e: Exception) -> tuple[str, str]:
    """A failed web request as (code, detail): not_found, http (detail: the status), no_host (the name isn't
    known), refused (nothing answers there), timeout, unreachable (detail: why)."""
    if isinstance(e, urllib.error.HTTPError):
        return ("not_found", "") if e.code in (404, 410) else ("http", str(e.code))
    reason = getattr(e, "reason", e)
    if isinstance(reason, socket.gaierror):
        return "no_host", ""
    if isinstance(reason, ConnectionRefusedError):
        return "refused", ""
    if isinstance(reason, TimeoutError) or "timed out" in str(reason):
        return "timeout", ""
    return "unreachable", str(reason)


def probe_web_seed(url: str, size: int = -1, timeout: float = 10) -> tuple[str, str]:
    """Ask a web seed for the first byte of a file. Returns (code, detail): ok, no_ranges (the server sends the
    whole file, so libtorrent can't use it), size (detail: the server's size; it doesn't match), or a
    net_error code."""
    req = urllib.request.Request(url, headers={"Range": "bytes=0-0",
                                               "User-Agent": f"{CLIENT_NAME}/{__version__}"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            if r.status != 206:
                return "no_ranges", ""
            total = (r.headers.get("Content-Range") or "").rpartition("/")[2]
            if size >= 0 and total.isdigit() and int(total) != size:
                return "size", total
            return "ok", ""
    except (urllib.error.URLError, OSError, ValueError) as e:
        return net_error(e)


TORRENT_MAX = 32 * 1024 * 1024       # a .torrent bigger than this is not one


def exact_sources(magnet: str) -> list[str]:
    """The http(s) addresses of the .torrent file a magnet link names (xs=, "exact source")."""
    if not magnet.lower().startswith("magnet:"):
        return []
    q = urllib.parse.parse_qs(magnet.partition("?")[2])
    return [u for u in q.get("xs", []) if check_web_seed(u)]


def same_torrent(a: lt.info_hash_t, b: lt.info_hash_t) -> bool:
    """True when the hashes both have agree, and at least one is there (v1 and/or v2)."""
    shared = False
    for has, get in (("has_v1", "v1"), ("has_v2", "v2")):
        if getattr(a, has)() and getattr(b, has)():
            if getattr(a, get) != getattr(b, get):
                return False
            shared = True
    return shared


def fetch_torrent(url: str, want: lt.info_hash_t | None = None, timeout: float = 20) -> tuple[str, object]:
    """Download a .torrent file. Returns ("ok", torrent_info), or an error code and detail:
    net_error codes, too_big, not_torrent, other (it is the .torrent of another video)."""
    req = urllib.request.Request(url, headers={"User-Agent": f"{CLIENT_NAME}/{__version__}"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            data = r.read(TORRENT_MAX + 1)
    except (urllib.error.URLError, OSError, ValueError) as e:
        return net_error(e)
    if len(data) > TORRENT_MAX:
        return "too_big", ""
    try:
        ti = lt.torrent_info(data)
    except Exception:
        return "not_torrent", ""
    if want is not None and not same_torrent(ti.info_hashes(), want):
        return "other", ""
    return "ok", ti


def _words(get) -> str:
    """An alert's text. Windows gives its own error messages in the system's language and code page (Thai:
    cp874), and the bindings read them as UTF-8: `message()` raised UnicodeDecodeError, and one such alert
    (a tracker that could not be reached) stopped the whole poll, the alerts after it lost."""
    try:
        return get() or ""
    except UnicodeDecodeError:
        return ""
    except Exception:
        return ""


def _error_text(ec) -> str:
    """An error code's message; a system error whose text can't be read is asked from Windows as Unicode."""
    text = _words(ec.message)
    if text:
        return text
    try:
        code = ec.value()
        if os.name == "nt" and ec.category().name() == "system":
            import ctypes
            return ctypes.FormatError(code).strip() or f"error {code}"
        return f"error {code}"
    except Exception:
        return "error"


def hash_id(atp: lt.add_torrent_params) -> str:
    ih = atp.ti.info_hashes() if atp.ti is not None else atp.info_hashes
    return str(ih.get_best())


@dataclass
class Lesson:
    id: str
    name: str
    source: str
    save_path: str
    added: float = field(default_factory=time.time)
    last_opened: float = 0.0
    position: float = 0.0       # seconds watched
    duration: float = 0.0
    watched: bool = False
    paused: bool = False        # paused by the user (not auto-managed)
    # A torrent with several videos (a series, a course): position/duration/watched above are for the
    # current episode; every episode's own are kept in `episodes`.
    episode: int = -1           # file index of the current episode (-1: the default pick)
    episodes: dict = field(default_factory=dict)   # "<file index>" -> {"p": seconds, "d": duration, "w": watched}
    wanted: list = field(default_factory=list)     # other episodes ticked to download in the background
    # this video's own speed limits, bytes/s; 0 = only the limits for all videos (set_rate_limits) apply
    down_limit: int = 0
    up_limit: int = 0
    # the most peers this video connects to at once; 0 = no number of its own (set_peer_limit's is for all videos)
    peer_limit: int = 0
    # web seeds the user added (BEP 19 URLs: an HTTP server holding the same files). Seeds that came in the
    # .torrent (url-list) or the magnet (ws=) are libtorrent's own and are not listed here.
    web_seeds: list = field(default_factory=list)
    # where the user put this video's .torrent file on the web; Copy magnet link adds it as xs= so a viewer
    # can start without any peer (a web seed can't give a magnet its metadata)
    torrent_url: str = ""
    # the user's own files, no torrent (local.py): `save_path` is the folder they are under, `paths` their
    # [path, size] in it, `folder` the media folder they were found in ("" = picked by hand), `poster` the
    # picture kept beside them
    local: bool = False
    folder: str = ""
    paths: list = field(default_factory=list)
    poster: str = ""

    def record(self) -> dict:
        return asdict(self)


PEER_SOURCES = (("tracker", lt.peer_info.tracker), ("dht", lt.peer_info.dht), ("pex", lt.peer_info.pex),
                ("lsd", lt.peer_info.lsd), ("resume", lt.peer_info.resume_data))
UTP_SOCKET = 1 << 17                     # peer_info::utp_socket (the bindings leave it out)
PEERS_STANDARD = int(lt.default_settings()["connections_limit"])    # 200: what libtorrent allows when nothing is set
PEERS_LEAST = 2                          # libtorrent takes no fewer (a torrent's max_connections)


def peer_row(p) -> dict:
    """One connected peer (or web seed) for the Peers panel: who, how fast both ways, how much it has,
    how we are connected, and where we heard of it. Nothing here leaves the computer."""
    web = p.connection_type in (lt.peer_info.web_seed, lt.peer_info.http_seed)
    try:
        host, port = p.ip
    except Exception:
        host, port = "", 0
    try:
        client = p.client or ""          # bytes: the program's name as the peer sends it
        if isinstance(client, bytes):
            client = client.decode("utf-8", "replace")
    except Exception:
        client = ""
    flags = int(p.flags)
    src = int(p.source)
    if web:
        address = host
    else:
        address = f"[{host}]:{port}" if ":" in host else f"{host}:{port}"
    return dict(
        address=address, client=client if not web else "", web=web,
        down=int(p.payload_down_speed), up=int(p.payload_up_speed),
        got=int(p.total_download), sent=int(p.total_upload),
        progress=1.0 if web else float(p.progress), seed=bool(flags & lt.peer_info.seed) or web,
        transport="http" if web else "utp" if flags & UTP_SOCKET else "tcp",
        encrypted=bool(flags & (lt.peer_info.rc4_encrypted | lt.peer_info.plaintext_encrypted)),
        incoming=not web and not flags & lt.peer_info.outgoing_connection,
        connecting=bool(flags & (lt.peer_info.connecting | lt.peer_info.handshake)),
        sources=[n for n, bit in PEER_SOURCES if src & bit],
        lan=not web and is_lan(host),
        country=geo.country(host))          # looked up on this computer (geo: a table, no request)


def is_lan(host: str) -> bool:
    try:
        a = ipaddress.ip_address(host)
        return a.is_private or a.is_loopback or a.is_link_local
    except ValueError:
        return False


# A private tracker's URL holds the user's passkey: the Trackers list shows it hidden, and nothing logs it whole
SECRET_KEYS = {"passkey", "pk", "key", "authkey", "auth", "token", "uid", "pid", "secret", "apikey", "torrent_pass", "sid"}
HIDDEN = "\u2022\u2022\u2022\u2022"

ANNOUNCE_SKIPPED = 180                   # libtorrent errors::announce_skipped (the bindings don't name it)
FILE_TOO_SHORT = 23                      # libtorrent errors::file_too_short
MENDS_A_MINUTE = 6


def _secret_like(s: str) -> bool:
    return len(s) >= 16 and any(c.isdigit() for c in s) and all(c.isalnum() or c in "-_" for c in s)


def hide_secrets(url: str) -> str:
    """A tracker URL to show: a user:password, a passkey in the path (a long run of letters and digits) and
    secret query values (passkey=, key=, ...) become ••••."""
    try:
        u = urllib.parse.urlsplit(url)
    except ValueError:
        return HIDDEN
    host = u.netloc.rsplit("@", 1)
    netloc = HIDDEN + "@" + host[1] if len(host) == 2 else u.netloc
    path = "/".join(HIDDEN if _secret_like(seg) else seg for seg in u.path.split("/"))
    query = "&".join(
        k + ("=" + (HIDDEN if k.lower() in SECRET_KEYS or _secret_like(v) else v) if v or "=" in pair else "")
        for pair in u.query.split("&") if pair
        for k, _, v in [pair.partition("=")])
    return f"{u.scheme}://{netloc}{path}" + ("?" + query if query else "")


def tracker_row(t: dict, log: dict | None = None, now: float | None = None) -> dict:
    """One tracker of a video for the Peers page's Trackers list: its address (secrets hidden), state, what its
    last scrape said, how many peers its last reply gave and when it announces next. `t` is one entry of
    handle.trackers() (a dict in these bindings); `log` what the tracker alerts said (Library.tracker_log)."""
    now = time.time() if now is None else now
    log = log or {}
    # one entry per (local endpoint, v1/v2 hash): keep the ones in use (a v1 torrent's v2 slot stays empty)
    ihs = [ih for ep in t.get("endpoints", []) for ih in ep.get("info_hashes", [])
           if ih.get("start_sent") or ih.get("updating") or ih.get("fails") or (ih.get("scrape_complete") or -1) >= 0
           or ih.get("message")]
    updating = any(ih.get("updating") for ih in ihs)
    fails = max((ih.get("fails") or 0 for ih in ihs), default=0)
    replied, failed = log.get("at", -1.0), log.get("err_at", -1.0)
    ok = (t.get("verified") or any(ih.get("start_sent") and not ih.get("fails") for ih in ihs)) and not failed > replied
    state = ("working" if ok else "error" if fails or failed > replied else "announcing" if updating else "waiting")
    nxt = [ih["next_announce"] - now for ih in ihs if isinstance(ih.get("next_announce"), int) and ih["next_announce"] > 0]
    scrape = lambda k: max([ih.get(k, -1) for ih in ihs] + [t.get(k, -1) if ihs else -1])
    url = t.get("url", "")
    scheme = urllib.parse.urlsplit(url).scheme.lower()
    return dict(
        address=hide_secrets(url), host=urllib.parse.urlsplit(url).hostname or "",
        kind={"udp": "UDP", "http": "HTTP", "https": "HTTPS", "ws": "WebSocket", "wss": "WebSocket"}.get(scheme, scheme.upper()),
        tier=t.get("tier", 0), state=state, updating=updating,
        seeds=scrape("scrape_complete"), leechers=scrape("scrape_incomplete"), done=scrape("scrape_downloaded"),
        peers=log.get("peers", -1), ago=round(now - log["wall"]) if "wall" in log else -1,
        nextIn=max(0, round(min(nxt))) if nxt else -1,
        error=log.get("error", "") if state == "error" else "",
        message=log.get("warning", "") or next((ih["message"] for ih in ihs if ih.get("message")), ""))


def peer_sort_key(r: dict):
    """Peers that send or get something first, then whole copies, then the rest; by address within those.
    Not by speed: that changes every second and the rows would jump around."""
    return (not (r["down"] or r["up"]), r["connecting"], not r["seed"], r["address"])


class Library:
    def __init__(self, ses: lt.session, data_dir: str, download_dir: str):
        self.ses = ses
        self.data_dir = data_dir
        self.download_dir = download_dir
        self.resume_dir = os.path.join(data_dir, "resume")
        self.index_path = os.path.join(data_dir, "library.json")
        self.thumb_dir = os.path.join(data_dir, "thumbs")
        self.cover_dir = os.path.join(data_dir, "covers")       # album tracks' cover pictures, per lesson
        self._tags: dict = {}       # (lid, file) -> (final, bytes done when read, {title, artist, cover})
        self._frames_tried: set = set()     # (lid, file) whose picture was asked for (frames.grab), made or not
        self._frames_lock = threading.Lock()
        self._frames_jobs: list = []        # (lid, file, source path), one worker makes them in turn
        os.makedirs(self.resume_dir, exist_ok=True)
        os.makedirs(self.thumb_dir, exist_ok=True)
        os.makedirs(download_dir, exist_ok=True)
        self.lessons: dict[str, Lesson] = {}
        self.handles: dict[str, lt.torrent_handle] = {}
        self.errors: dict[str, str] = {}
        self._mends: dict[str, list[float]] = {}        # when a video's .parts file was mended (_mend_parts)
        # lid -> web seed URL -> the last check of it: {"code": checking | ok | not_found | ..., "detail", "at"}
        self.seed_checks: dict[str, dict[str, dict]] = {}
        # what the tracker alerts said, per video and tracker URL: peers (last reply), at / wall (when),
        # error / err_at (last failure), warning (the tracker's message)
        self.tracker_log: dict[str, dict[str, dict]] = {}
        self.external_ip = ""               # our public address, from libtorrent (external_ip_alert)
        self.reach = Reach()                # can others connect to us? (the Online card)
        self.torrent_checks: dict[str, dict] = {}            # lid -> the last check of its torrent_url
        self.xs_fetching: set[str] = set()                   # magnets whose .torrent is being fetched (xs=)
        self._exports: dict[str, str] = {}                   # lid -> where to write its .torrent (resume data)
        self.streamer: Streamer | None = None
        self.streaming_id: str | None = None
        self._pending_resume = 0
        self._last_save = time.monotonic()
        self.all_paused = False
        self._prio_pending: dict[str, list[int]] = {}
        # Storage: a space limit for everything the app downloads (0 = no limit). When it is reached,
        # downloads pause (full_paused) and resume once there is room again; finished videos keep sharing.
        self.storage_limit = 0
        self.full_paused: set[str] = set()
        self.moving: set[str] = set()       # videos being moved to a new folder (move_storage)
        # media folders: {"path", "hidden": [ids the user removed]}; what the last look said of each is in
        # `_folder_state` ("" = fine, "looking", "away" = not there now)
        self.folders: list[dict] = []
        self._folder_state: dict[str, str] = {}
        self._folder_new: set[str] = set()              # added just now: the first look is told to the user
        self._scans: list[tuple] = []                   # what the scan thread found, for poll()
        self._scanning = False
        self._scan_again = False
        self._last_scan = -1e9
        self._local_status: dict[str, tuple] = {}       # lid -> (what it was made from, good until, status)

    # -- persistence ----------------------------------------------------------
    def load(self) -> None:
        try:
            with open(self.index_path, encoding="utf-8") as f:
                data = json.load(f)
            records = data.get("lessons", [])
            self.folders = [{"path": str(d["path"]), "hidden": [str(i) for i in d.get("hidden", [])]}
                            for d in data.get("folders", [])]
        except FileNotFoundError:
            records = []
        except (OSError, ValueError, KeyError, TypeError, AttributeError):
            records = []
        for r in records:
            try:
                lesson = Lesson(**{k: v for k, v in r.items() if k in Lesson.__dataclass_fields__})
            except TypeError:
                continue
            if lesson.local:
                try:
                    self.handles[lesson.id] = LocalHandle(lesson.paths)
                    self.lessons[lesson.id] = lesson
                except (TypeError, ValueError):
                    pass
                continue
            atp = self._resume_params(lesson.id)
            if atp is None:
                try:
                    atp = parse_source(lesson.source)
                except SourceError:
                    continue
            h = self._add_handle(lesson, atp)
            if not h.status().has_metadata:
                self.fetch_metadata(lesson.id)

    def save_index(self) -> None:
        tmp = self.index_path + ".tmp"
        data = {"version": 1, "lessons": [l.record() for l in self.lessons.values()], "folders": self.folders}
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=1)
        os.replace(tmp, self.index_path)

    def thumb_path(self, lid: str) -> str:
        return os.path.join(self.thumb_dir, lid + ".jpg")

    def thumb_url(self, lid: str) -> str:
        """file: URL of the thumbnail, with its time as a query so the UI reloads a new one. "" if none."""
        path = self.thumb_path(lid)
        try:
            stamp = int(os.path.getmtime(path) * 1000)
        except OSError:
            return ""
        return pathlib.Path(path).as_uri() + f"?v={stamp}"

    def episode_thumb_path(self, lid: str, i: int) -> str:
        """An episode's picture (a series): the first good frame you watched, else one frames.grab took."""
        return os.path.join(self.thumb_dir, lid, f"{i}.jpg")

    def episode_thumb_url(self, lid: str, i: int) -> str:
        path = self.episode_thumb_path(lid, i)
        try:
            stamp = int(os.path.getmtime(path) * 1000)
        except OSError:
            return ""
        return pathlib.Path(path).as_uri() + f"?v={stamp}"

    def _want_frame(self, lid: str, i: int, src: str) -> None:
        """Make a picture of a whole episode on disk that has none, on a worker thread (one at a time)."""
        key = (lid, i)
        with self._frames_lock:
            if key in self._frames_tried:
                return
            self._frames_tried.add(key)
            self._frames_jobs.append((lid, i, src))
            if len(self._frames_jobs) > 1:
                return              # the worker running takes it next
        threading.Thread(target=self._frames_worker, name="episode-frames", daemon=True).start()

    def _frames_worker(self) -> None:
        from .. import frames
        while True:
            with self._frames_lock:
                if not self._frames_jobs:
                    return
                lid, i, src = self._frames_jobs[0]
            out = self.thumb_path(lid) if i < 0 else self.episode_thumb_path(lid, i)
            try:
                if lid in self.lessons and not os.path.exists(out):
                    os.makedirs(os.path.dirname(out), exist_ok=True)
                    if i >= 0:
                        frames.grab(src, out)
                    elif not (src.lower().endswith(local.IMAGE_EXT) and frames.picture(src, out)):
                        self._card_picture(lid, src, out)
            except Exception as e:
                log.debug("episode frame %s/%s: %s", lid, i, e)
            with self._frames_lock:
                self._frames_jobs.pop(0)

    def _card_picture(self, lid: str, src: str, out: str) -> None:
        """A local video's card before it was ever played: a frame, or for music the cover in its tags."""
        from .. import frames
        if src.lower().endswith(local.IMAGE_EXT):       # a poster that can't be read: the video itself
            src = self.file_on_disk(lid)
        if src.lower().endswith(AUDIO_EXT):
            found = tags.read(src, lambda n: True, os.path.getsize(src)) or {}
            if found.get("cover"):
                frames.picture(found["cover"], out)
        elif src:
            frames.grab(src, out)

    def _want_card(self, lid: str) -> None:
        lesson = self.lessons[lid]
        if not os.path.exists(self.thumb_path(lid)):
            src = lesson.poster or self.file_on_disk(lid)
            if src:
                self._want_frame(lid, -1, src)

    def _resume_path(self, lid: str) -> str:
        return os.path.join(self.resume_dir, lid + ".resume")

    def _resume_params(self, lid: str) -> lt.add_torrent_params | None:
        try:
            with open(self._resume_path(lid), "rb") as f:
                return lt.read_resume_data(f.read())
        except Exception:
            return None

    def request_resume(self, lid: str | None = None) -> None:
        ids = [lid] if lid else list(self.handles)
        for i in ids:
            h = self.handles.get(i)
            if h is None or not h.is_valid() or isinstance(h, LocalHandle):
                continue
            try:
                h.save_resume_data(lt.save_resume_flags_t.save_info_dict)
                self._pending_resume += 1
            except Exception:
                pass

    def shutdown(self, timeout: float = 5.0) -> None:
        """Stop streaming, write resume data for every lesson, save the index."""
        self.stop_stream()
        self.ses.pause()
        self.request_resume()
        end = time.monotonic() + timeout
        while self._pending_resume > 0 and time.monotonic() < end:
            self.ses.wait_for_alert(200)
            self.poll()
        self.save_index()

    # -- adding / removing ----------------------------------------------------
    def _add_handle(self, lesson: Lesson, atp: lt.add_torrent_params) -> lt.torrent_handle:
        atp.save_path = lesson.save_path or self.download_dir
        if lesson.paused or self.all_paused:
            atp.flags |= lt.torrent_flags.paused
            atp.flags &= ~lt.torrent_flags.auto_managed
        h = self.ses.add_torrent(atp)
        self.lessons[lesson.id] = lesson
        self.handles[lesson.id] = h
        self._apply_lesson_limits(lesson, h)
        for url in lesson.web_seeds:
            h.add_url_seed(url)
        return h

    def add(self, src: str) -> tuple[Lesson, bool]:
        """Add a magnet or .torrent path. Returns (lesson, is_new)."""
        atp = parse_source(src)
        lid = hash_id(atp)
        if lid in self.lessons:
            return self.lessons[lid], False
        if atp.ti is not None:
            name = atp.ti.name()
            stored = os.path.abspath(src.strip().strip('"'))
            source = stored
        else:
            name = atp.name or lid[:12]
            source = src.strip()
        # The same lesson may arrive under another hash (v1-only vs hybrid magnet).
        for ih in (atp.ti.info_hashes() if atp.ti is not None else atp.info_hashes,):
            for known_id, h in self.handles.items():
                if isinstance(h, LocalHandle):
                    continue
                try:
                    kh = h.info_hashes()
                except Exception:
                    continue
                if (ih.has_v1() and kh.has_v1() and ih.v1 == kh.v1) or                    (ih.has_v2() and kh.has_v2() and ih.v2 == kh.v2):
                    return self.lessons[known_id], False
        lesson = Lesson(id=lid, name=name, source=source, save_path=self.download_dir)
        self._add_handle(lesson, atp)
        self.save_index()
        if atp.ti is not None:
            self.apply_priorities(lid)  # several videos: only the first episode and the next one
            self.request_resume(lid)   # keep the info dict even if the .torrent moves
        else:
            self.fetch_metadata(lid)   # xs=: the .torrent on the web, while peers are looked for too
        return lesson, True

    # -- the user's own files, no torrent (local.py) -------------------------------------
    def add_file(self, path: str) -> tuple[Lesson, bool]:
        """Add a video or a song that is on this PC. It plays from where it is. Returns (lesson, is_new)."""
        item = local.file_item(path)
        if item is None:
            raise SourceError("not_media" if os.path.isfile(path) else "file_gone", path)
        for f in self.folders:          # removed from a media folder before, and wanted after all
            if item.id in f["hidden"]:
                f["hidden"].remove(item.id)
        new = item.id not in self.lessons
        lesson = self._put_local(item, "")
        if new:
            lesson.added = time.time()
        self.save_index()
        return lesson, new

    def add_folder(self, path: str) -> str:
        """Keep a folder's videos and music in the library: read now (poll() has the answer) and again every
        SCAN_EVERY. Returns "" or an error code."""
        path = os.path.abspath(path)
        if not os.path.isdir(path):
            return "folder_gone"
        f = self._folder(path)
        if f is None:
            self.folders.append({"path": path, "hidden": []})
        else:
            f["hidden"] = []            # asked for again: everything in it
            path = f["path"]
        self._folder_new.add(path)
        self.save_index()
        self.rescan()
        return ""

    def _folder(self, path: str) -> dict | None:
        key = os.path.normcase(os.path.abspath(path))
        return next((f for f in self.folders if os.path.normcase(f["path"]) == key), None)

    def remove_folder(self, path: str) -> None:
        """Forget a media folder and the videos found in it. The files stay where they are."""
        f = self._folder(path)
        if f is None:
            return
        self.folders.remove(f)
        self._folder_state.pop(f["path"], None)
        self._folder_new.discard(f["path"])
        for lid in [l.id for l in self.lessons.values() if l.local and l.folder == f["path"]]:
            self._forget(lid)
        self.save_index()
        self.rescan()                   # a folder over or under it may hold the same videos

    def media_folders(self) -> list[dict]:
        """The media folders: path, name, how many videos came from each, state ("", looking, away)."""
        return [{"path": f["path"], "name": os.path.basename(f["path"].rstrip("\\/")) or f["path"],
                 "count": sum(1 for l in self.lessons.values() if l.local and l.folder == f["path"]),
                 "state": self._folder_state.get(f["path"], "looking")} for f in self.folders]

    def _put_local(self, item: local.Item, folder: str) -> Lesson:
        """A video found on this PC goes into the library, or its files are brought up to date."""
        lid = item.id
        lesson, h = self.lessons.get(lid), self.handles.get(lid)
        if lesson is None:
            lesson = Lesson(id=lid, name=item.name, source=item.key, save_path=item.base, added=item.added,
                            local=True, folder=folder, poster=item.poster)
            self.lessons[lid] = lesson
            h = self.handles[lid] = LocalHandle(item.files)
        else:
            lesson.poster = item.poster
            h.away = False
            if h.update(item.files):
                self._tags = {k: v for k, v in self._tags.items() if k[0] != lid}
                with self._frames_lock:
                    self._frames_tried = {k for k in self._frames_tried if k[0] != lid}
        lesson.paths = [list(f) for f in h.info.files]
        self._want_card(lid)
        return lesson

    def rescan(self) -> None:
        """Look through the media folders again, on a worker thread. poll() takes in what it finds."""
        self._last_scan = time.monotonic()
        if self._scanning:
            self._scan_again = True
            return
        folders = [f["path"] for f in self.folders]
        singles = [(l.id, l.source) for l in self.lessons.values() if l.local and not l.folder]
        if not folders and not singles:
            return
        self._scanning = True
        for p in folders:
            if self._folder_state.get(p) != "away":
                self._folder_state[p] = "looking"
        torrents = [(l.save_path, h) for lid, l in self.lessons.items()
                    if not l.local and (h := self.handles.get(lid)) is not None]

        def run():
            try:
                skip = set()            # what the torrents download: theirs, and maybe half there
                for base, h in torrents:
                    try:
                        fs = h.torrent_file().layout()
                        skip.update(os.path.normcase(os.path.abspath(os.path.join(base, fs.file_path(i))))
                                    for i in range(fs.num_files()))
                    except Exception:   # no metadata yet, or removed meanwhile
                        pass
                for p in folders:
                    try:
                        self._scans.append(("folder", p, local.scan(p, skip)))
                    except Exception:
                        log.exception("media folder")
                        self._scans.append(("folder", p, None))
                for lid, path in singles:
                    self._scans.append(("file", lid, local.file_item(path)))
            finally:
                self._scans.append(("done", "", None))

        threading.Thread(target=run, name="media-scan", daemon=True).start()

    def _take_scans(self) -> list[tuple[str, str, str]]:
        events, changed = [], False
        while self._scans:
            kind, key, found = self._scans.pop(0)
            changed = True
            if kind == "done":
                self._scanning = False
                if self._scan_again:
                    self._scan_again = False
                    self.rescan()
            elif kind == "file":
                if key in self.lessons and not self.lessons[key].folder:
                    if found is None:
                        self.handles[key].away = True
                    else:
                        self._put_local(found, "")
            elif (f := self._folder(key)) is not None:
                self._take_folder(f, found)
                if key in self._folder_new and self._folder_state.get(key) != "looking":
                    self._folder_new.discard(key)
                    events.append(("folder", key, str(sum(1 for l in self.lessons.values() if l.folder == key))))
        if changed:
            self.save_index()
        return events

    def _take_folder(self, f: dict, found) -> None:
        path = f["path"]
        mine = [l.id for l in self.lessons.values() if l.local and l.folder == path]
        items, whole = found if found is not None else ([], False)
        # the folder is not there, or empty where there were videos (a mount point with its drive off): they wait
        if found is None or (not items and mine):
            self._folder_state[path] = "away"
            for lid in mine:
                self.handles[lid].away = True
            return
        self._folder_state[path] = ""
        seen = set()
        for item in items:
            lid = item.id
            seen.add(lid)
            if lid in f["hidden"] and lid not in self.lessons:
                continue
            self._put_local(item, path)
        for lid in mine:
            if lid in seen:
                continue
            if whole and lid != self.streaming_id:
                self._forget(lid)       # deleted or moved away on the disk
            else:
                self.handles[lid].away = True

    def fetch_metadata(self, lid: str) -> None:
        """A magnet with xs= (the address of its .torrent file): download that file on a worker thread and give
        libtorrent its info, checked against the magnet's hash. With a web seed, a video then starts with no
        peer at all. The metadata_received_alert that follows does the rest, as when peers send it."""
        lesson, h = self.lessons.get(lid), self.handles.get(lid)
        urls = exact_sources(lesson.source) if lesson else []
        if not urls or h is None or lid in self.xs_fetching:
            return
        want = h.info_hashes()
        self.xs_fetching.add(lid)

        def run():
            try:
                for url in urls:
                    if not h.is_valid() or h.status().has_metadata:
                        return
                    code, got = fetch_torrent(url, want)
                    if code == "ok":
                        h.set_metadata(got.info_section())
                        return
                    log.warning("xs %s: %s %s", url, code, got)
            except Exception as e:                       # the video was removed meanwhile, ...
                log.warning("xs: %r", e)
            finally:
                self.xs_fetching.discard(lid)

        threading.Thread(target=run, name="xs-fetch", daemon=True).start()

    def remove(self, lid: str, delete_files: bool = False) -> None:
        lesson = self.lessons.get(lid)
        if lesson is not None and lesson.local:
            at = os.path.normcase(os.path.join(lesson.save_path, ""))
            for f in self.folders:              # or the next look at its folder would bring it back
                if at.startswith(os.path.normcase(os.path.join(f["path"], ""))) and lid not in f["hidden"]:
                    f["hidden"].append(lid)
        self._forget(lid, delete_files)
        self.save_index()

    def _forget(self, lid: str, delete_files: bool = False) -> None:
        if self.streaming_id == lid:
            self.stop_stream()
        h = self.handles.pop(lid, None)
        self.lessons.pop(lid, None)
        # a local video's files are the user's: never deleted, whatever was asked
        if h is not None and h.is_valid() and not isinstance(h, LocalHandle):
            flags = lt.session.delete_files if delete_files else 0
            self.ses.remove_torrent(h, flags)
        for path in (self._resume_path(lid), self.thumb_path(lid)):
            try:
                os.remove(path)
            except OSError:
                pass
        shutil.rmtree(os.path.join(self.cover_dir, lid), ignore_errors=True)
        shutil.rmtree(os.path.join(self.thumb_dir, lid), ignore_errors=True)
        self._tags = {k: v for k, v in self._tags.items() if k[0] != lid}
        self.errors.pop(lid, None)
        self._local_status.pop(lid, None)
        self.seed_checks.pop(lid, None)
        self.tracker_log.pop(lid, None)
        self.torrent_checks.pop(lid, None)
        self._exports.pop(lid, None)
        self._prio_pending.pop(lid, None)
        self.full_paused.discard(lid)
        self.moving.discard(lid)
        with self._frames_lock:
            self._frames_tried = {k for k in self._frames_tried if k[0] != lid}

    # -- pause / resume -----------------------------------------------------
    def set_paused(self, lid: str, paused: bool) -> None:
        h, lesson = self.handles.get(lid), self.lessons.get(lid)
        if h is None or lesson is None or lesson.local:      # a local video sends and gets nothing
            return
        if not paused and self.all_paused:
            # Everything is paused and this one is started (its card's play button): run this one only. The
            # session goes on; every other video stays paused, now one by one (resuming the session alone did
            # nothing for this card, and starting them all was more than was asked)
            for other, ol in self.lessons.items():
                if other != lid and not ol.paused:
                    self.set_paused(other, True)
            self.set_all_paused(False)
        lesson.paused = paused
        self.full_paused.discard(lid)
        if paused:
            h.unset_flags(lt.torrent_flags.auto_managed)
            h.pause()
        else:
            h.set_flags(lt.torrent_flags.auto_managed)
            h.resume()
        self.save_index()

    def set_all_paused(self, paused: bool) -> None:
        """Tray: pause all sharing (and downloading) without touching per-lesson choices."""
        self.all_paused = paused
        if paused:
            self.ses.pause()
        else:
            self.ses.resume()

    # -- watching -------------------------------------------------------------
    def start_stream(self, lid: str) -> Streamer:
        if self.streaming_id == lid and self.streamer is not None:
            return self.streamer
        self.stop_stream()
        h = self.handles[lid]
        lesson = self.lessons[lid]
        if lesson.paused:
            self.set_paused(lid, False)
        if self.all_paused and not lesson.local:
            self.set_all_paused(False)
        lesson.last_opened = time.time()
        self.streamer = open_stream(h, lesson.save_path, file_index=lesson.episode, wanted=lesson.wanted)
        self.streaming_id = lid
        self.save_index()
        return self.streamer

    def stop_stream(self) -> None:
        if self.streamer is not None:
            self.streamer.stop()
            h = self.handles.get(self.streaming_id or "")
            if h is not None and h.is_valid() and not isinstance(h, LocalHandle):
                try:
                    h.unset_flags(lt.torrent_flags.sequential_download)
                    h.clear_piece_deadlines()
                except Exception:
                    pass
        self.streamer = None
        self.streaming_id = None

    def set_position(self, lid: str, position: float, duration: float) -> None:
        lesson = self.lessons.get(lid)
        if lesson is None:
            return
        lesson.position = max(0.0, position)
        if duration > 0:
            lesson.duration = duration
        videos = self._videos(lid)
        if len(videos) < 2:
            if duration > 0 and position >= duration * 0.95:
                lesson.watched = True
            return
        idx = self.current_video(lid)
        ep = dict(lesson.episodes.get(str(idx), {}))
        ep["p"] = lesson.position
        if duration > 0:
            ep["d"] = duration
            if position >= duration * 0.95:
                ep["w"] = True
        lesson.episodes[str(idx)] = ep
        lesson.watched = all(lesson.episodes.get(str(i), {}).get("w") for i in videos)

    # -- episodes (a torrent with several videos) ---------------------------------------
    def _videos(self, lid: str) -> list[int]:
        h = self.handles.get(lid)
        try:
            ti = h.torrent_file() if h is not None and h.is_valid() else None
            return video_files(ti.layout()) if ti is not None else []
        except Exception:
            return []

    def is_music(self, lid: str) -> bool:
        """The torrent has no video, only sound files (an album): `video_files` fell back to AUDIO_EXT."""
        videos = self._videos(lid)
        try:
            return bool(videos) and self.handles[lid].torrent_file().layout().file_path(videos[0]).lower().endswith(AUDIO_EXT)
        except Exception:
            return False

    def current_video(self, lid: str) -> int:
        """File index of the video that plays for this lesson (-1 before the metadata arrives)."""
        if self.streaming_id == lid and self.streamer is not None and self.streamer.ready:
            return self.streamer.file_index
        h = self.handles.get(lid)
        try:
            ti = h.torrent_file() if h is not None and h.is_valid() else None
            return pick_video(ti.layout(), self.lessons[lid].episode) if ti is not None else -1
        except Exception:
            return -1

    def file_on_disk(self, lid: str, index: int = -1) -> str:
        """The path of a video's file (-1 = the one that plays) when all of it is on this PC, else ""."""
        h, lesson = self.handles.get(lid), self.lessons.get(lid)
        try:
            index = self.current_video(lid) if index < 0 else index
            fs = h.torrent_file().layout()
            if index < 0 or h.file_progress(flags=lt.torrent_handle.piece_granularity)[index] < fs.file_size(index):
                return ""
            path = os.path.join(lesson.save_path, fs.file_path(index))
            return path if os.path.getsize(path) == fs.file_size(index) else ""
        except Exception:
            return ""

    def set_episode(self, lid: str, index: int) -> bool:
        """Make `index` the current episode. Its own watch position becomes the lesson's."""
        lesson = self.lessons.get(lid)
        if lesson is None or index not in self._videos(lid):
            return False
        if self.streaming_id == lid:
            self.stop_stream()
        lesson.episode = index
        ep = lesson.episodes.get(str(index), {})
        lesson.position, lesson.duration = float(ep.get("p", 0.0)), float(ep.get("d", 0.0))
        if index in lesson.wanted:
            lesson.wanted.remove(index)
        self.apply_priorities(lid)
        self.save_index()
        return True

    def episode_resume(self, lid: str) -> float:
        """Where to start the current video: the saved position, or 0 if it was watched or nearly ended."""
        lesson = self.lessons[lid]
        if len(self._videos(lid)) >= 2:
            ep = lesson.episodes.get(str(self.current_video(lid)), {})
            pos, dur, watched = float(ep.get("p", 0)), float(ep.get("d", 0)), bool(ep.get("w"))
        else:
            pos, dur, watched = lesson.position, lesson.duration, lesson.watched
        return 0.0 if watched or (dur and pos > dur - 15) else pos

    def episodes(self, lid: str) -> list[dict]:
        """The videos of a lesson in order, with each one's download and watch progress."""
        h = self.handles.get(lid)
        lesson = self.lessons.get(lid)
        videos = self._videos(lid)
        if lesson is None or not videos:
            return []
        fs = h.torrent_file().layout()
        done = h.file_progress(flags=lt.torrent_handle.piece_granularity)
        prios = self._priorities(lid, h)
        cur = self.current_video(lid)
        music = fs.file_path(videos[0]).lower().endswith(AUDIO_EXT)
        folder_art = self._folder_art(lesson, fs, done) if music else {}
        out = []
        for no, i in enumerate(videos, 1):
            size = fs.file_size(i)
            ep = lesson.episodes.get(str(i), {})
            row = {"index": i, "no": no, "name": os.path.basename(fs.file_path(i)), "size": size,
                   "progress": min(int(done[i]), size) / size if size else 1.0,
                   "position": float(ep.get("p", 0)), "duration": float(ep.get("d", 0)),
                   "watched": bool(ep.get("w")), "current": i == cur,
                   "wanted": (prios[i] if i < len(prios) else 4) > 0, "music": music}
            if music:
                meta = self._track_meta(lid, h, lesson, fs, i, int(done[i]))
                row.update(title=meta["title"], artist=meta["artist"],
                           cover=meta["cover"] or folder_art.get(os.path.dirname(fs.file_path(i)), ""),
                           file=fs.file_path(i), ticked=i in lesson.wanted,
                           codec=meta.get("codec") or os.path.splitext(fs.file_path(i))[1][1:].upper(),
                           rate=meta.get("rate", 0), bits=meta.get("bits", 0), channels=meta.get("channels", 0),
                           bitrate=meta.get("bitrate", 0), length=meta.get("length", 0.0) or row["duration"],
                           album=meta.get("album", ""))
            else:       # an episode: "Blood River (2025) · S01E01" = title S01E01 under the show's name
                show, _, ep_name = pretty_title(row["name"]).rpartition(" · ")
                row.update(title=ep_name or row["name"], artist=show, file=fs.file_path(i),
                           ticked=i in lesson.wanted, length=row["duration"], cover=self.episode_thumb_url(lid, i))
                if not row["cover"] and size and done[i] >= size:
                    self._want_frame(lid, i, os.path.join(lesson.save_path, fs.file_path(i)))
            out.append(row)
        return out

    def _track_meta(self, lid: str, h, lesson, fs, i: int, done: int) -> dict:
        """Title, artist, cover and sound details (codec, rate, length...) of an album track: from its tags once their bytes are on disk (tags.py), else
        from the file name. Read again only when more of the file has arrived."""
        key = (lid, i)
        old = self._tags.get(key)
        if old is not None and (old[0] or old[1] == done):
            return old[2]
        size = fs.file_size(i)
        meta = dict(tags.from_name(fs.file_path(i)), cover="")

        def ready(n: int) -> bool:
            n = max(1, min(n, size))
            if done >= size:
                return True
            base, plen = fs.file_offset(i), fs.piece_length()
            first, last = base // plen, (base + n - 1) // plen
            return all(h.have_piece(p) for p in range(first, last + 1))

        found = tags.read(os.path.join(lesson.save_path, fs.file_path(i)), ready, size)
        if found:
            meta.update({k: found[k] for k in ("codec", "rate", "bits", "channels", "bitrate", "length", "album")
                         if found.get(k)})
            if found.get("title"):
                meta["title"] = found["title"]
                meta["artist"] = found.get("artist") or meta["artist"]
            if found.get("cover"):
                path = os.path.join(self.cover_dir, lid, f"{i}{tags.cover_ext(found.get('mime', ''))}")
                try:
                    os.makedirs(os.path.dirname(path), exist_ok=True)
                    with open(path, "wb") as f:
                        f.write(found["cover"])
                    meta["cover"] = pathlib.Path(path).as_uri()
                except OSError:
                    pass
        self._tags[key] = (found is not None, done, meta)
        return meta

    def _folder_art(self, lesson, fs, done) -> dict:
        """A downloaded picture in an album folder (cover.jpg, folder.jpg, or the only picture there), per folder."""
        found: dict[str, tuple[int, str]] = {}
        for i in range(fs.num_files()):
            path = fs.file_path(i)
            if not path.lower().endswith(tags.IMAGE_EXT) or int(done[i]) < fs.file_size(i):
                continue
            stem = os.path.splitext(os.path.basename(path))[0].lower()
            rank = 0 if stem in tags.COVER_NAMES else 1
            d = os.path.dirname(path)
            if d not in found or rank < found[d][0]:
                found[d] = (rank, pathlib.Path(os.path.join(lesson.save_path, path)).as_uri())
        return {d: url for d, (_, url) in found.items()}

    def _mend_parts(self, lid: str, a) -> bool:
        """"File too short" while libtorrent moved a file's bytes out of its .parts file (see
        `streamer.set_priorities`): it stopped the torrent and dropped the new priorities. Make the .parts file
        whole, clear the error and ask again. True = mended, don't show it. At most a few times a minute: an
        error that keeps coming back is shown."""
        if a.error.value() != FILE_TOO_SHORT or a.error.category().name() != "libtorrent":
            return False
        h, lesson = self.handles.get(lid), self.lessons.get(lid)
        if h is None or lesson is None or not h.is_valid() or h.torrent_file() is None:
            return False
        now = time.monotonic()
        tries = [t for t in self._mends.get(lid, []) if now - t < 60]
        if tries and now - tries[-1] < 0.5:           # the same failure's second alert (file, then torrent)
            return True
        if len(tries) >= MENDS_A_MINUTE:
            return False
        self._mends[lid] = tries + [now]
        logging.getLogger("p2pstream").info("mending the .parts file of %s", lid[:6])
        pad_parts(h, lesson.save_path)
        h.clear_error()
        fs = h.torrent_file().layout()
        prios = self._prio_pending.get(lid) or plan_priorities(
            fs, pick_video(fs, lesson.episode), list(h.get_file_priorities()), lesson.wanted)
        h.prioritize_files(prios)
        self._prio_pending[lid] = prios
        if not (lesson.paused or self.all_paused or lid in self.full_paused):
            h.set_flags(lt.torrent_flags.auto_managed)
            h.resume()
        self.errors.pop(lid, None)
        return True

    def apply_priorities(self, lid: str) -> None:
        """Download only what the current episode needs (see plan_priorities)."""
        h = self.handles.get(lid)
        lesson = self.lessons.get(lid)
        if h is None or lesson is None or lesson.local or not h.is_valid() or h.torrent_file() is None:
            return
        fs = h.torrent_file().layout()
        prios = plan_priorities(fs, pick_video(fs, lesson.episode), self._priorities(lid, h), lesson.wanted)
        set_priorities(h, lesson.save_path, fs, prios)
        self._prio_pending[lid] = prios
        self.request_resume(lid)

    def note_priorities(self, lid: str, prios: list[int]) -> None:
        """The streamer just set these (asynchronously): answer with them until libtorrent catches up."""
        self._prio_pending[lid] = list(prios)

    # -- polling ----------------------------------------------------------------
    def _id_of(self, h: lt.torrent_handle) -> str | None:
        for lid, hh in self.handles.items():
            if not isinstance(hh, LocalHandle) and hh == h:
                return lid
        return None

    def poll(self) -> list[tuple[str, str, str]]:
        """Handle alerts. Returns events as (kind, lesson_id, detail)."""
        events = []
        for a in self.ses.pop_alerts():
            if isinstance(a, lt.save_resume_data_alert):
                self._pending_resume = max(0, self._pending_resume - 1)
                lid = self._id_of(a.handle)
                if lid and lid in self._exports:
                    events.append(self._write_torrent(lid, self._exports.pop(lid), a.params))
                if lid:
                    try:
                        buf = lt.write_resume_data_buf(a.params)
                        tmp = self._resume_path(lid) + ".tmp"
                        with open(tmp, "wb") as f:
                            f.write(buf)
                        os.replace(tmp, self._resume_path(lid))
                    except OSError:
                        pass
            elif isinstance(a, lt.save_resume_data_failed_alert):
                self._pending_resume = max(0, self._pending_resume - 1)
                lid = self._id_of(a.handle)
                if lid and lid in self._exports:
                    events.append(("export_failed", lid, self._exports.pop(lid)))
            elif isinstance(a, lt.metadata_received_alert):
                lid = self._id_of(a.handle)
                if lid:
                    try:
                        self.lessons[lid].name = a.handle.torrent_file().name()
                    except Exception:
                        pass
                    if self.streaming_id != lid:
                        self.apply_priorities(lid)
                    self.request_resume(lid)
                    self.save_index()
                    events.append(("metadata", lid, ""))
            elif isinstance(a, lt.torrent_finished_alert):
                lid = self._id_of(a.handle)
                if lid:
                    self.request_resume(lid)
                    events.append(("finished", lid, ""))
            elif isinstance(a, lt.storage_moved_alert):
                lid = self._id_of(a.handle)
                if lid:
                    self.moving.discard(lid)
                    self.lessons[lid].save_path = a.storage_path()
                    self.request_resume(lid)
                    self.save_index()
                    events.append(("moved", lid, a.storage_path()))
            elif isinstance(a, lt.storage_moved_failed_alert):
                lid = self._id_of(a.handle)
                if lid:
                    self.moving.discard(lid)
                    events.append(("error", lid, _words(a.message) or _error_text(a.error)))
            elif isinstance(a, lt.url_seed_alert):
                # its message says little (an HTTP 404 comes as "completed successfully"): check the URL
                # ourselves for the reason, at most once a minute
                lid = self._id_of(a.handle)
                last = self.seed_checks.get(lid, {}).get(a.server_url, {}) if lid else {}
                if lid and time.monotonic() - last.get("at", -1e9) > 60:
                    self.check_web_seed(lid, a.server_url)
            elif isinstance(a, (lt.portmap_alert, lt.portmap_error_alert)):
                self.reach.port_mapped(isinstance(a, lt.portmap_alert))
            elif isinstance(a, lt.external_ip_alert):
                # our public address, as peers or trackers see it: the World view puts you in its country
                self.external_ip = str(a.external_address)
            elif isinstance(a, (lt.tracker_reply_alert, lt.tracker_error_alert, lt.tracker_warning_alert)):
                lid = self._id_of(a.handle)
                if lid:
                    e = self.tracker_log.setdefault(lid, {}).setdefault(a.tracker_url(), {})
                    if isinstance(a, lt.tracker_reply_alert):
                        e.update(peers=a.num_peers, at=time.monotonic(), wall=time.time())
                    elif isinstance(a, lt.tracker_error_alert):
                        # the tracker's own words ("unregistered torrent"), else the network's ("refused").
                        # "Skipping tracker announce (unreachable)" comes many times a second while a failing
                        # tracker waits for its next try: it isn't news, keep the reason it failed for
                        skipped = a.error.value() == ANNOUNCE_SKIPPED and a.error.category().name() == "libtorrent"
                        if not (skipped and e.get("error")):
                            e.update(error=_words(a.failure_reason) or _error_text(a.error), err_at=time.monotonic())
                    else:                    # the bindings give the text only inside message()
                        e["warning"] = _words(a.message).split("warning: ", 1)[-1]
            elif isinstance(a, (lt.torrent_error_alert, lt.file_error_alert)):
                lid = self._id_of(a.handle)
                if lid and self._mend_parts(lid, a):
                    continue
                if lid:
                    self.errors[lid] = _words(a.message) or _error_text(a.error)
                    events.append(("error", lid, self.errors[lid]))
        self._enforce_storage()
        events += self._take_scans()
        if time.monotonic() - self._last_scan > SCAN_EVERY:
            self.rescan()
        if time.monotonic() - self._last_save > SAVE_EVERY:
            self._last_save = time.monotonic()
            for lid, h in self.handles.items():
                try:
                    if h.status().need_save_resume:
                        self.request_resume(lid)
                except Exception:
                    pass
            self.save_index()
        return events

    def status(self, lid: str) -> dict:
        lesson = self.lessons[lid]
        if not lesson.local:
            return self._status(lid)
        # the UI asks for every video twice a second, and a media folder can hold thousands that never change:
        # the last answer is kept a few seconds (its picture is the one thing `key` doesn't see change)
        h, now = self.handles[lid], time.monotonic()
        key = (h.info, h.away, self.streaming_id == lid, lesson.last_opened, lesson.position, lesson.duration,
               lesson.watched, lesson.episode, lesson.poster)
        old = self._local_status.get(lid)
        if old is None or old[0] != key or now > old[1]:
            old = self._local_status[lid] = (key, now + 3 + random.random() * 3, self._status(lid))
        return dict(old[2])

    def _status(self, lid: str) -> dict:
        lesson = self.lessons[lid]
        h = self.handles.get(lid)
        d = lesson.record()
        d.update(state="missing", progress=0.0, down=0, up=0, peers=0, seeds=0,
                 size=0, done=0, uploaded=0, downloaded=0, total=0, eta=-1, files=0,
                 location=os.path.normpath(lesson.save_path), error=self.errors.get(lid, ""), video="", videoTitle="",
                 thumb=self.thumb_url(lid), episodes=0, episodeNo=0, nextEpisode=-1, prevEpisode=-1,
                 episodesWatched=0, nextName="", title=pretty_title(lesson.name), webSeeds=0, webSeedDown=0)
        for k in ("wanted", "episode", "paths", "poster"):
            d.pop(k, None)
        if h is None or not h.is_valid():
            return d
        if lesson.local:
            size = 0 if h.away else sum(h.info.file_size(i) for i in self._videos(lid))
            d.update(state="away" if h.away else "local", progress=0.0 if h.away else 1.0, size=size, done=size, total=size)
            self._episode_status(d, lid, h)
            return d
        s = h.status()
        paused = bool(s.flags & lt.torrent_flags.paused) or self.all_paused
        if d["error"]:
            state = "error"
        elif lid in self.moving:
            state = "moving"
        elif lid in self.full_paused:
            state = "full"
        elif not s.has_metadata:
            state = "paused" if paused else "metadata"
        elif s.state in (lt.torrent_status.checking_files, lt.torrent_status.checking_resume_data):
            state = "checking"
        elif paused:
            state = "paused"
        elif s.is_seeding or s.is_finished:
            state = "seeding"
        else:
            state = "downloading"
        d.update(state=state, progress=float(s.progress), down=int(s.download_payload_rate),
                 up=int(s.upload_payload_rate), peers=int(s.num_peers), seeds=int(s.num_seeds),
                 size=int(s.total_wanted), done=int(s.total_wanted_done),
                 uploaded=int(s.all_time_upload), downloaded=int(s.all_time_download),
                 total=int(s.total_wanted), eta=int((s.total_wanted - s.total_wanted_done) / s.download_payload_rate)
                 if s.download_payload_rate > 0 and s.total_wanted > s.total_wanted_done else -1,
                 files=0, location=os.path.normpath(lesson.save_path))
        try:
            seeds = h.url_seeds()
            d["webSeeds"] = len(seeds)
            if seeds and state == "downloading":
                d["webSeedDown"] = sum(int(p.payload_down_speed) for p in h.get_peer_info()
                                       if p.connection_type == lt.peer_info.web_seed)
        except Exception:
            pass
        if s.has_metadata:
            self._episode_status(d, lid, h)
        return d

    def _episode_status(self, d: dict, lid: str, h) -> None:
        """What `status` says about the files: which one plays, how many episodes, the next one."""
        lesson = self.lessons[lid]
        try:
            fs = h.torrent_file().layout()
            videos = video_files(fs)
            cur = self.current_video(lid)
            d["video"] = os.path.basename(fs.file_path(cur)) if cur >= 0 else ""
            d["videoTitle"] = pretty_title(d["video"]) if d["video"] else ""
            d["files"] = sum(1 for i in range(fs.num_files()) if not fs.file_flags(i) & lt.file_storage.flag_pad_file
                             and not (lesson.local and fs.file_size(i) == 0))
            d["music"] = bool(videos) and fs.file_path(videos[0]).lower().endswith(AUDIO_EXT)   # an album
            if len(videos) >= 2 and cur in videos:
                k = videos.index(cur)
                d.update(episodes=len(videos), episodeNo=k + 1,
                         nextEpisode=videos[k + 1] if k + 1 < len(videos) else -1,
                         prevEpisode=videos[k - 1] if k > 0 else -1,
                         episodesWatched=sum(1 for i in videos if lesson.episodes.get(str(i), {}).get("w")),
                         nextName=os.path.basename(fs.file_path(videos[k + 1])) if k + 1 < len(videos) else "")
        except Exception:
            pass

    def snapshot(self) -> list[dict]:
        """All lessons, most recently opened/added first."""
        order = sorted(self.lessons.values(), key=lambda l: max(l.last_opened, l.added), reverse=True)
        return [self.status(l.id) for l in order]

    def totals(self) -> dict:
        s = self.ses.status()
        peers = sum(h.status().num_peers for h in self.handles.values() if h.is_valid())
        down_limit, up_limit = self.rate_limits()
        sending, receiving = self.peer_counts()
        return {"down": int(s.payload_download_rate), "up": int(s.payload_upload_rate), "peers": peers,
                "sending": sending, "receiving": receiving,
                "reach": "" if self.all_paused else self.reach.state(), "reachWhy": self.reach.why(),
                "port": self.ses.listen_port(),
                "paused": self.all_paused, "downLimit": down_limit, "upLimit": up_limit,
                "peerLimit": self.peer_limit(), "peerStandard": PEERS_STANDARD,
                "used": self.used_bytes(), "storageLimit": self.storage_limit, "full": bool(self.full_paused),
                "downloadDir": os.path.normpath(self.download_dir), "free": free_space(self.download_dir)}

    # -- storage: where videos go, and how much space they may use -----------------------
    def used_bytes(self) -> int:
        """Bytes of all videos on this computer (the pieces we have)."""
        total = 0
        for h in self.handles.values():
            try:
                if h.is_valid():
                    total += int(h.status().total_done)
            except Exception:
                pass
        return total

    def set_storage_limit(self, limit: int) -> None:
        self.storage_limit = max(0, int(limit))
        self._enforce_storage()

    def _enforce_storage(self) -> None:
        limit = self.storage_limit
        if limit and self.used_bytes() >= limit:
            for lid, h in self.handles.items():
                lesson = self.lessons.get(lid)
                if lid in self.full_paused or lesson is None or lesson.paused or not h.is_valid():
                    continue
                s = h.status()
                # Metadata is tiny and finished videos only share: those go on.
                if s.has_metadata and not (s.is_seeding or s.is_finished) and not s.flags & lt.torrent_flags.paused:
                    h.unset_flags(lt.torrent_flags.auto_managed)
                    h.pause()
                    self.full_paused.add(lid)
        elif self.full_paused and not self.all_paused:     # (the tray's "pause all" keeps them waiting)
            for lid in list(self.full_paused):
                h, lesson = self.handles.get(lid), self.lessons.get(lid)
                self.full_paused.discard(lid)
                if h is not None and h.is_valid() and lesson is not None and not lesson.paused:
                    h.set_flags(lt.torrent_flags.auto_managed)
                    h.resume()

    def set_download_dir(self, path: str, move: bool = False) -> int:
        """New videos go to `path`. With move, videos in the old folder move there too (in the background).
        Returns how many videos are being moved. Raises OSError if the folder can't be written to."""
        path = os.path.abspath(os.path.expanduser(path))
        os.makedirs(path, exist_ok=True)
        probe = os.path.join(path, ".p2pstream-write-test")
        with open(probe, "w") as f:
            f.write("ok")
        os.remove(probe)
        old = os.path.normcase(os.path.abspath(self.download_dir))
        self.download_dir = path
        moved = 0
        if move and os.path.normcase(path) != old:
            for lid, lesson in self.lessons.items():
                h = self.handles.get(lid)
                if lid == self.streaming_id or h is None or not h.is_valid() or lesson.local:
                    continue
                if os.path.normcase(os.path.abspath(lesson.save_path)) == old:
                    h.move_storage(path)
                    self.moving.add(lid)
                    moved += 1
        return moved

    # -- files of one lesson ----------------------------------------------------
    def files(self, lid: str) -> list[dict]:
        """Real files of a lesson (no pad files): path, size, bytes done, wanted, is the video."""
        h = self.handles.get(lid)
        if h is None or not h.is_valid():
            return []
        ti = h.torrent_file()
        if ti is None:
            return []
        fs = ti.layout()
        done = h.file_progress(flags=lt.torrent_handle.piece_granularity)
        prios = self._priorities(lid, h)
        video = self.current_video(lid)
        videos = video_files(fs)
        multi = len(videos) >= 2
        out = []
        for i in range(fs.num_files()):
            if fs.file_flags(i) & lt.file_storage.flag_pad_file or \
                    (fs.file_size(i) == 0 and self.lessons[lid].local):      # gone from the disk
                continue
            size = fs.file_size(i)
            got = min(int(done[i]) if i < len(done) else 0, size)
            out.append({"index": i, "path": fs.file_path(i).replace("\\", "/"), "size": size, "done": got,
                        "progress": (got / size) if size else 1.0,
                        "wanted": (prios[i] if i < len(prios) else 4) > 0, "video": i == video,
                        "episode": multi and i in videos})
        return out

    def set_file_wanted(self, lid: str, index: int, wanted: bool) -> None:
        """Skip (priority 0) or download a file. The video itself can't be skipped."""
        h = self.handles.get(lid)
        if h is None or not h.is_valid() or isinstance(h, LocalHandle) or h.torrent_file() is None:
            return
        fs = h.torrent_file().layout()
        if not 0 <= index < fs.num_files() or index == self.current_video(lid):
            return
        lesson = self.lessons[lid]
        videos = video_files(fs)
        if len(videos) >= 2 and index in videos:      # an episode: remembered, so it survives switching
            if wanted and index not in lesson.wanted:
                lesson.wanted.append(index)
            elif not wanted and index in lesson.wanted:
                lesson.wanted.remove(index)
            self.save_index()
        prios = self._priorities(lid, h)
        prios[index] = (7 if fs.file_path(index).lower().endswith(SUB_EXT) else 1) if wanted else 0
        set_priorities(h, lesson.save_path, fs, prios)
        self._prio_pending[lid] = prios
        self.request_resume(lid)

    def _priorities(self, lid: str, h: lt.torrent_handle) -> list[int]:
        # prioritize_files() is applied asynchronously: until libtorrent reports the new
        # priorities, answer with the ones we just set so the UI doesn't flicker back.
        actual = list(h.get_file_priorities())
        pending = self._prio_pending.get(lid)
        if pending is None:
            return actual
        if [p > 0 for p in actual] == [p > 0 for p in pending]:
            del self._prio_pending[lid]
            return actual
        return list(pending)

    # -- speed limits (bytes/s, 0 = no limit, up < 0 = don't upload) ----------------
    def set_rate_limits(self, down: int, up: int) -> None:
        """Limits internet traffic. Peers on the same LAN are not limited (libtorrent's local peer class),
        but up < 0 (don't upload) stops uploads to everyone."""
        was_off = upload_is_off(self.ses)
        self.ses.apply_settings({"download_rate_limit": max(0, int(down)), "upload_rate_limit": max(0, int(up))})
        set_upload_off(self.ses, int(up) < 0)
        if was_off and int(up) >= 0:
            # libtorrent never unchokes the peers it choked while uploads were off, so reconnect them
            for h in self.handles.values():
                if h.is_valid() and not isinstance(h, LocalHandle) and not h.status().flags & lt.torrent_flags.paused:
                    h.pause()
                    h.resume()

    def set_lesson_limits(self, lid: str, down: int, up: int) -> None:
        """One video's own limits (bytes/s, 0 = back to the limits for all videos). libtorrent counts them inside
        the session's: a video can be held below the limit for all videos, never above it."""
        lesson = self.lessons.get(lid)
        if lesson is None:
            return
        lesson.down_limit, lesson.up_limit = max(0, int(down)), max(0, int(up))
        h = self.handles.get(lid)
        if h is not None and h.is_valid() and not lesson.local:
            self._apply_lesson_limits(lesson, h)
        self.save_index()

    @staticmethod
    def _apply_lesson_limits(lesson: Lesson, h: lt.torrent_handle) -> None:
        h.set_download_limit(lesson.down_limit if lesson.down_limit > 0 else -1)      # -1: no limit of its own
        h.set_upload_limit(lesson.up_limit if lesson.up_limit > 0 else -1)
        h.set_max_connections(max(PEERS_LEAST, lesson.peer_limit) if lesson.peer_limit > 0 else -1)

    # -- how many peers at once -----------------------------------------------------------
    def set_peer_limit(self, peers: int) -> None:
        """The most peers connected at once, over every video (0 = libtorrent's own number, PEERS_STANDARD).
        Lowered while more are connected, libtorrent hangs up on the extra ones over the next seconds."""
        peers = int(peers)
        self.ses.apply_settings({"connections_limit": max(PEERS_LEAST, peers) if peers > 0 else PEERS_STANDARD})

    def peer_limit(self) -> int:
        n = int(self.ses.get_settings()["connections_limit"])
        return 0 if n == PEERS_STANDARD else n

    def set_lesson_peer_limit(self, lid: str, peers: int) -> None:
        """One video's own number (0 = none: only the number for all videos holds). It counts inside that one,
        as the speed limits do: a video can have fewer peers than all videos may, never more."""
        lesson = self.lessons.get(lid)
        if lesson is None:
            return
        lesson.peer_limit = max(PEERS_LEAST, int(peers)) if int(peers) > 0 else 0
        h = self.handles.get(lid)
        if h is not None and h.is_valid() and not lesson.local:
            self._apply_lesson_limits(lesson, h)
        self.save_index()

    # -- web seeds --------------------------------------------------------------
    # -- peers: who we are connected to ------------------------------------------------
    def peers(self, lid: str = "") -> list[dict]:
        """Connected peers, grouped by video (just one video when lid is given). Each group: id, title,
        rows (peer_row, busiest first), and the counts the Online card shows."""
        groups = []
        for l in sorted(self.lessons.values(), key=lambda l: max(l.last_opened, l.added), reverse=True):
            if lid and l.id != lid:
                continue
            h = self.handles.get(l.id)
            if h is None or not h.is_valid():
                continue
            try:
                # half-open connections (an address from DHT that never answers) aren't peers yet
                rows = sorted((r for r in map(peer_row, h.get_peer_info()) if not r["connecting"]), key=peer_sort_key)
                seeds = h.url_seeds()
            except Exception:
                continue
            for r in rows:                   # a web seed's own address: its URL, when only one is on that host
                if r["web"]:
                    same = [u for u in seeds if urllib.parse.urlsplit(u).hostname == r["address"].strip("[]")]
                    if len(same) == 1:
                        r["address"] = same[0]
            if not rows and not lid:
                continue
            groups.append(dict(id=l.id, title=pretty_title(l.name) or l.name, rows=rows,
                               sending=sum(1 for r in rows if r["down"] > 0),
                               receiving=sum(1 for r in rows if r["up"] > 0)))
        return groups

    def trackers(self, lid: str = "") -> list[dict]:
        """Each video's trackers (just one video when lid is given; else the videos that have any): id, title,
        private (no DHT or peer exchange: trackers only), fromTrackers (connected peers a tracker told us of)
        and rows (tracker_row, in announce order)."""
        groups = []
        now = time.time()
        for l in sorted(self.lessons.values(), key=lambda l: max(l.last_opened, l.added), reverse=True):
            if lid and l.id != lid:
                continue
            h = self.handles.get(l.id)
            if h is None or not h.is_valid():
                continue
            try:
                entries = h.trackers()
                ti = h.torrent_file()
                found = sum(1 for p in h.get_peer_info() if p.source & lt.peer_info.tracker)
            except Exception:
                continue
            log = self.tracker_log.get(l.id, {})
            rows = [tracker_row(t, log.get(t["url"]), now) for t in entries]
            if not rows and not lid:
                continue
            groups.append(dict(id=l.id, title=pretty_title(l.name) or l.name, rows=rows, fromTrackers=found,
                               private=bool(ti is not None and ti.priv())))
        return groups

    def peer_counts(self) -> tuple[int, int]:
        """(peers sending to us, peers we send to), over all videos."""
        sending = receiving = 0
        for h in self.handles.values():
            try:
                if not h.is_valid() or h.status().num_peers == 0:
                    continue
                for p in h.get_peer_info():
                    sending += p.payload_down_speed > 0
                    receiving += p.payload_up_speed > 0
                    flags = int(p.flags)
                    if p.connection_type not in (lt.peer_info.web_seed, lt.peer_info.http_seed) \
                            and not flags & (lt.peer_info.connecting | lt.peer_info.handshake):
                        self.reach.observe(p.ip[0], not flags & lt.peer_info.outgoing_connection)
            except Exception:
                pass
        return sending, receiving

    def web_seeds(self, lid: str) -> list[dict]:
        """Every web seed of the video: url, own (added by the user, so it can be removed), and its last check:
        check = "" (not checked), checking, or probe_web_seed's code; detail."""
        h, lesson = self.handles.get(lid), self.lessons.get(lid)
        if h is None or lesson is None or not h.is_valid():
            return []
        checks = self.seed_checks.get(lid, {})
        own = set(lesson.web_seeds)
        urls = sorted(h.url_seeds(), key=lambda u: (u not in own, u))
        return [dict(url=u, own=u in own, check=checks.get(u, {}).get("code", ""),
                     detail=checks.get(u, {}).get("detail", "")) for u in urls]

    def check_web_seed(self, lid: str, url: str) -> None:
        """Check a web seed on a worker thread: is the video's file there, the right size, with Range support?"""
        h = self.handles.get(lid)
        if h is None or not h.is_valid() or isinstance(h, LocalHandle):
            return
        target, size = url, -1
        try:
            ti = h.torrent_file()
            if ti is not None:
                fs = ti.layout()
                i = self.current_video(lid)
                if i < 0:
                    i = next(k for k in range(fs.num_files()) if not fs.file_flags(k) & lt.file_storage.flag_pad_file)
                target, size = seed_file_url(url, ti, i), fs.file_size(i)
        except Exception:
            pass
        checks = self.seed_checks.setdefault(lid, {})
        checks[url] = dict(code="checking", detail="", at=time.monotonic())

        def run():
            code, detail = probe_web_seed(target, size)
            checks[url] = dict(code=code, detail=detail, at=time.monotonic())

        threading.Thread(target=run, name="web-seed-check", daemon=True).start()

    def add_web_seed(self, lid: str, url: str) -> str:
        """Add a web seed and check it. Returns "" or an error code: bad_url, exists."""
        h, lesson = self.handles.get(lid), self.lessons.get(lid)
        if h is None or lesson is None or lesson.local or not h.is_valid():
            return "bad_url"
        url = check_web_seed(url)
        if not url:
            return "bad_url"
        if url in lesson.web_seeds or url in h.url_seeds():
            return "exists"
        lesson.web_seeds.append(url)
        h.add_url_seed(url)
        self.check_web_seed(lid, url)
        self.request_resume(lid)
        self.save_index()
        return ""

    def remove_web_seed(self, lid: str, url: str) -> None:
        """Remove a web seed the user added (seeds that came with the torrent stay)."""
        h, lesson = self.handles.get(lid), self.lessons.get(lid)
        if lesson is None or url not in lesson.web_seeds:
            return
        lesson.web_seeds.remove(url)
        self.seed_checks.get(lid, {}).pop(url, None)
        if h is not None and h.is_valid():
            h.remove_url_seed(url)
            self.request_resume(lid)
        self.save_index()

    def magnet_link(self, lid: str) -> str:
        """A magnet link to share: the one it was added with (or made from the torrent), plus its web seeds."""
        h, lesson = self.handles.get(lid), self.lessons.get(lid)
        if h is None or lesson is None or lesson.local:
            return ""
        link = lesson.source if lesson.source.startswith("magnet:") else ""
        if not link:
            ti = h.torrent_file()
            if ti is None:
                return ""
            link = lt.make_magnet_uri(ti)
        try:
            seeds = h.url_seeds() if h.is_valid() else lesson.web_seeds
        except Exception:
            seeds = lesson.web_seeds
        link = with_web_seeds(link, sorted(seeds))
        if lesson.torrent_url and lesson.torrent_url not in exact_sources(link):
            link += "&xs=" + urllib.parse.quote(lesson.torrent_url, safe="")
        return link

    # -- the .torrent file: its address on the web, and saving it ---------------------------------
    def set_torrent_url(self, lid: str, url: str) -> str:
        """Where the video's .torrent file is on the web ("" = none). Checked at once. Returns "" or bad_url."""
        lesson = self.lessons.get(lid)
        if lesson is None or lesson.local:
            return "bad_url"
        url = url.strip()
        if url and not check_web_seed(url):
            return "bad_url"
        lesson.torrent_url = url
        self.torrent_checks.pop(lid, None)
        self.save_index()
        if url:
            self.check_torrent_url(lid)
        return ""

    def check_torrent_url(self, lid: str) -> None:
        """Download the .torrent at torrent_url on a worker thread: is it there, and is it this video's?"""
        lesson, h = self.lessons.get(lid), self.handles.get(lid)
        if lesson is None or h is None or not lesson.torrent_url:
            return
        url, want = lesson.torrent_url, h.info_hashes()
        self.torrent_checks[lid] = dict(code="checking", detail="", url=url)

        def run():
            code, got = fetch_torrent(url, want)
            self.torrent_checks[lid] = dict(code=code, detail="" if code == "ok" else str(got), url=url)

        threading.Thread(target=run, name="torrent-url-check", daemon=True).start()

    def torrent_check(self, lid: str) -> dict:
        lesson = self.lessons.get(lid)
        if lesson is None or not lesson.torrent_url:
            return dict(url="", code="", detail="")
        c = self.torrent_checks.get(lid, {})
        if c.get("url") != lesson.torrent_url:
            c = {}
        return dict(url=lesson.torrent_url, code=c.get("code", ""), detail=c.get("detail", ""))

    def export_torrent(self, lid: str, path: str) -> tuple[str, str, str] | None:
        """Write the video's .torrent file, with its web seeds and trackers, to `path`. Returns the event
        ("exported" / "export_failed" / "export_no_meta", lid, path), or None when it waits for libtorrent's
        resume data (a hybrid torrent added by magnet has its v2 piece layers there; poll() writes it)."""
        h = self.handles.get(lid)
        if h is None or not h.is_valid() or isinstance(h, LocalHandle) or h.torrent_file() is None:
            return ("export_no_meta", lid, path)
        p = lt.add_torrent_params()
        p.ti = h.torrent_file()
        p.url_seeds = h.url_seeds()
        trackers = h.trackers()                   # dicts in these bindings
        p.trackers = [t["url"] for t in trackers]
        p.tracker_tiers = [t["tier"] for t in trackers]
        try:
            return self._write_torrent(lid, path, p, quiet=True)
        except RuntimeError:                       # missing piece layer hashes
            self._exports[lid] = path
            h.save_resume_data(lt.save_resume_flags_t.save_info_dict)
            self._pending_resume += 1
            return None

    @staticmethod
    def _write_torrent(lid: str, path: str, params, quiet: bool = False) -> tuple[str, str, str]:
        try:
            data = lt.bencode(lt.write_torrent_file(params))
            tmp = path + ".tmp"
            with open(tmp, "wb") as f:
                f.write(data)
            os.replace(tmp, path)
            return ("exported", lid, path)
        except RuntimeError:
            if quiet:
                raise
            return ("export_failed", lid, path)
        except OSError:
            return ("export_failed", lid, path)

    def rate_limits(self) -> tuple[int, int]:
        s = self.ses.get_settings()
        up = -1 if upload_is_off(self.ses) else int(s["upload_rate_limit"])
        return int(s["download_rate_limit"]), up

    def folder_of(self, lid: str) -> str:
        lesson = self.lessons[lid]
        h = self.handles.get(lid)
        try:
            ti = h.torrent_file()
            if ti is not None:
                fs = ti.layout()
                first = fs.file_path(pick_video(fs))
                top = first.replace("\\", "/").split("/")[0]
                path = os.path.join(lesson.save_path, top)
                return path if os.path.isdir(path) else lesson.save_path
        except Exception:
            pass
        return lesson.save_path


def free_space(path: str) -> int:
    try:
        return shutil.disk_usage(path).free
    except OSError:
        return -1
