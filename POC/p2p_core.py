"""
p2p_core.py — P2P engine for serverless teaching-video distribution (libtorrent 2.x).

  create_torrent()  : turn a video file / lesson folder into .torrent + magnet
  seed()            : share it (teacher side, or students who keep sharing)
  add_source()      : add a magnet / .torrent (student side)
  Streamer          : sequential download + local HTTP server with Range
                      support, so a player can start before the download ends
  open_player()     : open the stream in VLC (if installed) or the browser
"""
import html
import mimetypes
import os
import shutil
import subprocess
import threading
import time
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import libtorrent as lt

VIDEO_EXT = (".mp4", ".m4v", ".mkv", ".webm", ".mov", ".avi", ".ts")
mimetypes.add_type("video/x-matroska", ".mkv")
mimetypes.add_type("video/webm", ".webm")
mimetypes.add_type("video/mp2t", ".ts")

DEFAULT_TRACKERS = [
    "udp://tracker.opentrackr.org:1337/announce",
    "udp://open.demonii.com:1337/announce",
    "udp://tracker.openbittorrent.com:6969/announce",
]

CHUNK = 256 * 1024


def make_session(port: int = 6881, **overrides) -> lt.session:
    settings = {
        "listen_interfaces": f"0.0.0.0:{port},[::]:{port}",
        "enable_dht": True,
        "enable_lsd": True,      # finds peers on the same LAN (classroom!)
        "enable_upnp": True,
        "enable_natpmp": True,
        "alert_mask": lt.alert.category_t.error_notification,
    }
    settings.update(overrides)
    return lt.session(settings)


def create_torrent(src: str, out_path: str | None = None, trackers=DEFAULT_TRACKERS,
                   web_seeds=(), comment: str = ""):
    """Hash a file or folder. Returns (torrent_path, magnet, torrent_info)."""
    src = os.path.abspath(src).rstrip("\\/")
    fs = lt.file_storage()
    lt.add_files(fs, src)
    if fs.num_files() == 0:
        raise ValueError("No files found to share.")
    t = lt.create_torrent(fs)
    for tier, tr in enumerate(x.strip() for x in trackers if x.strip()):
        t.add_tracker(tr, tier)
    for ws in web_seeds:
        if ws.strip():
            t.add_url_seed(ws.strip())
    t.set_creator("P2P Edu")
    if comment:
        t.set_comment(comment)
    lt.set_piece_hashes(t, os.path.dirname(src))
    out_path = out_path or src + ".torrent"
    with open(out_path, "wb") as f:
        f.write(lt.bencode(t.generate()))
    ti = lt.torrent_info(out_path)
    return out_path, lt.make_magnet_uri(ti), ti


def seed(ses: lt.session, torrent, save_path: str) -> lt.torrent_handle:
    """Share data that already exists in save_path (parent dir of the shared file/folder)."""
    p = lt.add_torrent_params()
    p.ti = torrent if isinstance(torrent, lt.torrent_info) else lt.torrent_info(torrent)
    p.save_path = save_path
    return ses.add_torrent(p)  # libtorrent verifies existing data, then seeds


def add_source(ses: lt.session, src: str, save_path: str) -> lt.torrent_handle:
    src = src.strip().strip('"')
    if src.startswith("magnet:"):
        p = lt.parse_magnet_uri(src)
    else:
        p = lt.add_torrent_params()
        p.ti = lt.torrent_info(src)
    os.makedirs(save_path, exist_ok=True)
    p.save_path = save_path
    return ses.add_torrent(p)


class Streamer:
    """Serves one video file of a torrent over HTTP while it downloads."""
    WINDOW = 16  # pieces ahead of the play position that get deadlines

    def __init__(self, handle: lt.torrent_handle, save_path: str):
        self.h = handle
        self.save_path = save_path
        self.ready = False
        self.stopped = False
        self.complete = False
        self.httpd = None
        self.url = None

    # -- setup ----------------------------------------------------------------
    def has_metadata(self) -> bool:
        return self.h.status().has_metadata

    def setup(self):
        ti = self.h.torrent_file()
        fs = ti.files()
        self.plen = ti.piece_length()
        real = [i for i in range(fs.num_files())
                if not fs.file_path(i).replace("\\", "/").split("/")[-2:-1] == [".pad"]
                and fs.file_size(i) > 0]
        videos = [i for i in real if fs.file_path(i).lower().endswith(VIDEO_EXT)]
        idx = max(videos or real, key=fs.file_size)
        self.file_index = idx
        self.name = os.path.basename(fs.file_path(idx))
        self.size = fs.file_size(idx)
        self.base = fs.file_offset(idx)
        self.path = os.path.join(self.save_path, fs.file_path(idx))
        self.mime = mimetypes.guess_type(self.path)[0] or "application/octet-stream"
        self.first = self.base // self.plen
        self.last = (self.base + self.size - 1) // self.plen

        prios = [0] * fs.num_files()
        prios[idx] = 4
        self.h.prioritize_files(prios)
        self.h.set_flags(lt.torrent_flags.sequential_download)
        # head + tail first: players read the container index (moov / cues) there
        self._window(self.first, 6)
        for p in range(max(self.last - 1, self.first), self.last + 1):
            self.h.set_piece_deadline(p, 600)
        self.ready = True

    def head_ready(self, pieces: int = 3) -> bool:
        if not self.ready:
            return False
        want = list(range(self.first, min(self.first + pieces, self.last + 1))) + [self.last]
        return all(self._have(p) for p in want)

    # -- piece helpers --------------------------------------------------------
    def _have(self, p: int) -> bool:
        if self.complete:
            return True
        try:
            return self.h.have_piece(p)
        except Exception:  # handle removed
            return False

    def _window(self, p: int, n: int | None = None):
        n = n or self.WINDOW
        try:
            for i, q in enumerate(range(p, min(p + n, self.last + 1))):
                if not self.h.have_piece(q):
                    self.h.set_piece_deadline(q, 300 + i * 150)
        except Exception:
            pass

    def _wait_piece(self, p: int) -> bool:
        while not self.stopped:
            if self._have(p):
                return True
            time.sleep(0.05)
        return False

    def read(self, start: int, end: int):
        """Yield bytes [start, end] (inclusive) of the video, waiting for pieces."""
        f = None
        try:
            while f is None and not self.stopped:
                try:
                    f = open(self.path, "rb")
                except FileNotFoundError:
                    time.sleep(0.1)
            pos, last_piece = start, None
            while pos <= end and not self.stopped:
                p = (self.base + pos) // self.plen
                if p != last_piece:
                    self._window(p)
                    last_piece = p
                if not self._wait_piece(p):
                    return
                piece_end = (p + 1) * self.plen - self.base
                n = min(end + 1, piece_end, pos + CHUNK) - pos
                f.seek(pos)
                data = f.read(n)
                if len(data) < n:          # disk write not visible yet
                    time.sleep(0.05)
                    continue
                yield data
                pos += n
        finally:
            if f:
                f.close()

    # -- HTTP -----------------------------------------------------------------
    def serve(self, port: int = 0) -> str:
        st = self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, *a):
                pass

            def do_HEAD(self):
                self._handle(head=True)

            def do_GET(self):
                self._handle(head=False)

            def _handle(self, head: bool):
                if self.path in ("/", "/index.html"):
                    body = PAGE.format(title=html.escape(st.name)).encode()
                    self.send_response(200)
                    self.send_header("Content-Type", "text/html; charset=utf-8")
                    self.send_header("Content-Length", str(len(body)))
                    self.end_headers()
                    if not head:
                        self.wfile.write(body)
                    return
                if not self.path.startswith("/video"):
                    self.send_error(404)
                    return
                size = st.size
                start, end = 0, size - 1
                rng = self.headers.get("Range", "")
                if rng.startswith("bytes="):
                    a, _, b = rng[6:].split(",")[0].strip().partition("-")
                    if a:
                        start = int(a)
                        end = min(int(b), size - 1) if b else size - 1
                    elif b:
                        start = max(0, size - int(b))
                    if start > end or start >= size:
                        self.send_response(416)
                        self.send_header("Content-Range", f"bytes */{size}")
                        self.send_header("Content-Length", "0")
                        self.end_headers()
                        return
                    self.send_response(206)
                    self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
                else:
                    self.send_response(200)
                self.send_header("Content-Type", st.mime)
                self.send_header("Accept-Ranges", "bytes")
                self.send_header("Content-Length", str(end - start + 1))
                self.end_headers()
                if head:
                    return
                try:
                    for chunk in st.read(start, end):
                        self.wfile.write(chunk)
                except (ConnectionError, OSError):
                    pass  # player seeked / closed

        self.httpd = ThreadingHTTPServer(("127.0.0.1", port), Handler)
        self.httpd.daemon_threads = True
        threading.Thread(target=self.httpd.serve_forever, daemon=True).start()
        self.url = f"http://127.0.0.1:{self.httpd.server_address[1]}"
        return self.url

    def stop(self):
        self.stopped = True
        if self.httpd:
            self.httpd.shutdown()
            self.httpd.server_close()
            self.httpd = None


PAGE = """<!doctype html><html><head><meta charset="utf-8"><title>{title}</title>
<style>html,body{{margin:0;height:100%;background:#000;color:#ccc;font-family:Segoe UI,sans-serif}}
video{{width:100%;height:calc(100% - 32px);background:#000}}p{{margin:6px 10px;font-size:13px}}</style>
</head><body><video src="/video" controls autoplay></video><p>▶ {title} — P2P stream</p></body></html>"""


def find_vlc() -> str | None:
    for p in (r"C:\Program Files\VideoLAN\VLC\vlc.exe",
              r"C:\Program Files (x86)\VideoLAN\VLC\vlc.exe"):
        if os.path.exists(p):
            return p
    return shutil.which("vlc")


def open_player(base_url: str, prefer: str = "auto") -> str:
    """prefer: auto | vlc | browser. Returns the player used."""
    vlc = find_vlc()
    if prefer != "browser" and vlc:
        subprocess.Popen([vlc, base_url + "/video"])
        return "VLC"
    webbrowser.open(base_url + "/")
    return "browser"
