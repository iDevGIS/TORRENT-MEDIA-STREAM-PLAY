"""
Streamer: serve one video file of a torrent over HTTP (with Range) while it downloads.

Adapted from POC/p2p_core.py (copied, not imported). Each read maps the file offset
to a piece, gives deadlines to the next WINDOW pieces and waits for that piece.
The head and tail pieces are fetched first because MP4 moov / MKV cues live there.
"""
from __future__ import annotations

import hashlib
import mimetypes
import os
import secrets
from collections import OrderedDict
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import libtorrent as lt

VIDEO_EXT = (".mp4", ".m4v", ".mkv", ".webm", ".mov", ".avi", ".ts", ".m2ts", ".flv", ".wmv")
SUB_EXT = (".srt", ".vtt", ".ass", ".ssa")
mimetypes.add_type("video/x-matroska", ".mkv")
mimetypes.add_type("video/webm", ".webm")
mimetypes.add_type("video/mp2t", ".ts")

CHUNK = 256 * 1024
HEAD_PIECES = 6
TAIL_BYTES = 2 * 1024 * 1024  # the end of the file gets rushed too: the MP4/MOV `moov` and the MKV cues live there
CACHE_PIECES = 6
V2_SETTLE = 1.0   # v2-only torrents have no SHA-1 per piece: wait this long after "have"


def is_pad(path: str) -> bool:
    parts = path.replace("\\", "/").split("/")
    return len(parts) >= 2 and parts[-2] == ".pad"


def pick_video(fs) -> int:
    """Index of the largest video file (largest file if there is no video)."""
    real = [i for i in range(fs.num_files()) if not is_pad(fs.file_path(i)) and fs.file_size(i) > 0]
    if not real:
        raise ValueError("torrent has no files")
    videos = [i for i in real if fs.file_path(i).lower().endswith(VIDEO_EXT)]
    return max(videos or real, key=fs.file_size)


class _QuietServer(ThreadingHTTPServer):
    daemon_threads = True

    def handle_error(self, request, client_address):
        pass   # players drop connections on every seek; that is normal


class Streamer:
    WINDOW = 16  # pieces ahead of the read position that get deadlines

    def __init__(self, handle: lt.torrent_handle, save_path: str, host: str = "127.0.0.1"):
        self.h = handle
        self.save_path = save_path
        self.host = host
        self.token = secrets.token_urlsafe(12)
        self.ready = False
        self.stopped = False
        self.httpd: ThreadingHTTPServer | None = None
        self.url: str | None = None
        self.rush_piece = -1          # piece the player is currently waiting for
        self._cache: OrderedDict[int, bytes] = OrderedDict()
        self._lock = threading.Lock()
        self._have_since: dict[int, float] = {}

    # -- setup ----------------------------------------------------------------
    def has_metadata(self) -> bool:
        try:
            return self.h.status().has_metadata
        except Exception:
            return False

    def setup(self) -> None:
        ti = self.h.torrent_file()
        fs = ti.layout()
        self.plen = ti.piece_length()
        idx = pick_video(fs)
        self.file_index = idx
        self.rel_path = fs.file_path(idx)
        self.name = os.path.basename(self.rel_path)
        self.size = fs.file_size(idx)
        self.base = fs.file_offset(idx)
        self.path = os.path.join(self.save_path, self.rel_path)
        self.mime = mimetypes.guess_type(self.path)[0] or "application/octet-stream"
        self.first = self.base // self.plen
        self.last = (self.base + self.size - 1) // self.plen
        self.ti = ti
        self.v1 = ti.info_hashes().has_v1()
        # piece -> [(file path or None for pad, offset in file, offset in piece, length)]
        self._files = [(fs.file_offset(i), fs.file_size(i),
                        None if fs.file_flags(i) & lt.file_storage.flag_pad_file
                        else os.path.join(self.save_path, fs.file_path(i)))
                       for i in range(fs.num_files())]

        # Subtitles first, then the video; other files (handouts) after the video.
        # A file the user unticked in the details dialog (priority 0) stays skipped.
        old = list(self.h.get_file_priorities())
        prios = []
        for i in range(fs.num_files()):
            p = fs.file_path(i).lower()
            if i != idx and i < len(old) and old[i] == 0:
                prios.append(0)
            else:
                prios.append(4 if i == idx else (7 if p.endswith(SUB_EXT) else 1))
        self.h.prioritize_files(prios)
        self.h.set_flags(lt.torrent_flags.sequential_download)
        self.h.resume()
        tail = max(2, -(-TAIL_BYTES // self.plen))
        self.tail_first = max(self.first, self.last - tail + 1)
        self._rush_ends()
        self.ready = True

    def _rush_ends(self) -> None:
        """Deadlines for the missing head and tail pieces.

        Called again while waiting (see head_ready). Deadlines set only once in setup() could be lost when
        the torrent was already downloading (prioritize_files() is asynchronous and resets piece
        priorities when it lands). Then sequential download reached the tail last, and playback waited
        for the whole file (test_tail_is_rushed_from_a_slow_seeder).
        """
        self._window(self.first, HEAD_PIECES)
        try:
            for p in range(self.tail_first, self.last + 1):
                if not self.h.have_piece(p):
                    self.h.set_piece_deadline(p, 600)
        except Exception:
            pass

    def subtitle_paths(self) -> list[str]:
        """Subtitle files in the torrent that are fully on disk."""
        out = []
        try:
            ti = self.h.torrent_file()
            fs = ti.layout()
            prog = self.h.file_progress()
            for i in range(fs.num_files()):
                p = fs.file_path(i)
                if p.lower().endswith(SUB_EXT) and prog[i] >= fs.file_size(i) > 0:
                    out.append(os.path.join(self.save_path, p))
        except Exception:
            pass
        return out

    def head_ready(self, pieces: int = 3) -> bool:
        if not self.ready:
            return False
        want = list(range(self.first, min(self.first + pieces, self.last + 1))) + [self.last]
        if all(self._have(p) for p in want):
            return True
        self._rush_ends()
        return False

    # -- progress for the UI --------------------------------------------------
    def piece_bits(self) -> list[bool]:
        """have/not-have for the pieces of the video file."""
        if not self.ready:
            return []
        try:
            pieces = self.h.status(lt.status_flags_t.query_pieces).pieces
            return list(pieces[self.first:self.last + 1])
        except Exception:
            return []

    def segments(self) -> list[list[float]]:
        """Downloaded ranges of the video as [start, end] fractions 0..1."""
        bits = self.piece_bits()
        n = len(bits)
        out, start = [], None
        for i, b in enumerate(bits):
            if b and start is None:
                start = i
            elif not b and start is not None:
                out.append([start / n, i / n])
                start = None
        if start is not None:
            out.append([start / n, 1.0])
        return out

    def cells(self, count: int = 100) -> list[int]:
        """Piece map squeezed into `count` cells: 0 missing, 1 partial, 2 have, 3 rushing."""
        bits = self.piece_bits()
        if not bits:
            return [0] * count
        n = len(bits)
        rush = self.rush_piece - self.first
        out = []
        for c in range(count):
            a, b = c * n // count, max(c * n // count + 1, (c + 1) * n // count)
            seg = bits[a:b]
            if a <= rush < b and not all(seg):
                out.append(3)
            elif all(seg):
                out.append(2)
            elif any(seg):
                out.append(1)
            else:
                out.append(0)
        return out

    # -- piece helpers --------------------------------------------------------
    def _have(self, p: int) -> bool:
        try:
            return self.h.have_piece(p)
        except Exception:
            return False

    def _window(self, p: int, n: int | None = None) -> None:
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
                if self.rush_piece == p:
                    self.rush_piece = -1
                return True
            self.rush_piece = p
            time.sleep(0.05)
        return False

    def _load_piece(self, p: int) -> bytes | None:
        """The video-file part of piece p, read from disk and checked against the piece hash.

        libtorrent 2.x can report have_piece() while the blocks are still in its store
        buffer, so the file on disk may still hold zeros. Verify before serving.
        """
        start = p * self.plen
        end = start + self.ti.piece_size(p)
        buf = bytearray()
        for off, size, path in self._files:
            a, b = max(start, off), min(end, off + size)
            if a >= b:
                continue
            if path is None:
                buf += bytes(b - a)
                continue
            try:
                with open(path, "rb") as f:
                    f.seek(a - off)
                    chunk = f.read(b - a)
            except OSError:
                return None
            if len(chunk) < b - a:
                return None
            buf += chunk
        if self.v1:
            if hashlib.sha1(buf).digest() != bytes(self.ti.hash_for_piece(p)):
                return None
        else:
            seen = self._have_since.setdefault(p, time.monotonic())
            if time.monotonic() - seen < V2_SETTLE:
                return None
        fa = max(start, self.base) - start
        fb = min(end, self.base + self.size) - start
        return bytes(buf[fa:fb])

    def _piece(self, p: int) -> bytes | None:
        with self._lock:
            data = self._cache.get(p)
            if data is not None:
                self._cache.move_to_end(p)
                return data
        data = self._load_piece(p)
        if data is not None:
            with self._lock:
                self._cache[p] = data
                while len(self._cache) > CACHE_PIECES:
                    self._cache.popitem(last=False)
        return data

    def read(self, start: int, end: int):
        """Yield bytes [start, end] (inclusive) of the video, waiting for pieces."""
        pos = start
        while pos <= end and not self.stopped:
            p = (self.base + pos) // self.plen
            self._window(p)
            if not self._wait_piece(p):
                return
            data = self._piece(p)
            if data is None:            # not on disk yet: try again shortly
                self.rush_piece = p
                time.sleep(0.05)
                continue
            piece_file_start = max(p * self.plen, self.base) - self.base
            a = pos - piece_file_start
            b = min(end + 1 - piece_file_start, len(data))
            while a < b and not self.stopped:
                n = min(CHUNK, b - a)
                yield data[a:a + n]
                a += n
                pos += n

    # -- HTTP -----------------------------------------------------------------
    def serve(self, port: int = 0) -> str:
        """Start the HTTP server. Returns the video URL (contains a random token)."""
        st = self
        video_path = f"/v/{self.token}/" + "video" + os.path.splitext(self.name)[1].lower()

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, *a):
                pass

            def do_HEAD(self):
                self._handle(head=True)

            def do_GET(self):
                self._handle(head=False)

            def _handle(self, head: bool):
                if self.path.split("?")[0] != video_path:
                    self.send_error(404)
                    return
                size = st.size
                start, end = 0, size - 1
                rng = self.headers.get("Range", "")
                if rng.startswith("bytes="):
                    a, _, b = rng[6:].split(",")[0].strip().partition("-")
                    try:
                        if a:
                            start = int(a)
                            end = min(int(b), size - 1) if b else size - 1
                        elif b:
                            start = max(0, size - int(b))
                    except ValueError:
                        start, end = 1, 0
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
                    pass  # player seeked or closed

        self.httpd = _QuietServer((self.host, port), Handler)
        self.httpd.daemon_threads = True
        threading.Thread(target=self.httpd.serve_forever, name="streamer-http", daemon=True).start()
        self.url = f"http://{self.host}:{self.httpd.server_address[1]}{video_path}"
        return self.url

    def stop(self) -> None:
        self.stopped = True
        if self.httpd:
            self.httpd.shutdown()
            self.httpd.server_close()
            self.httpd = None
