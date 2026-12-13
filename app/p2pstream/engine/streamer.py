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
import re
import secrets
from collections import OrderedDict
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import libtorrent as lt

VIDEO_EXT = (".mp4", ".m4v", ".mkv", ".webm", ".mov", ".avi", ".ts", ".m2ts", ".flv", ".wmv")
# music: an album plays its tracks like a series' episodes (only when the torrent has no video)
AUDIO_EXT = (".flac", ".mp3", ".m4a", ".aac", ".ogg", ".oga", ".opus", ".wav", ".wma", ".ape", ".wv", ".alac",
             ".aiff", ".aif", ".dsf", ".dff", ".mka")
SUB_EXT = (".srt", ".vtt", ".ass", ".ssa")
mimetypes.add_type("video/x-matroska", ".mkv")
mimetypes.add_type("video/webm", ".webm")
mimetypes.add_type("video/mp2t", ".ts")

# DLNA renderers (TVs) want these on the video response: byte seeks allowed, streaming transfer.
DLNA_FEATURES = "DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000"
CAST_SUB_EXT = (".srt", ".vtt")   # subtitle formats a TV can be sent (as WebVTT or SRT)

CHUNK = 256 * 1024
HEAD_PIECES = 6
TAIL_BYTES = 2 * 1024 * 1024  # the end of the file gets rushed too: the MP4/MOV `moov` and the MKV cues live there
CACHE_PIECES = 6
V2_SETTLE = 1.0   # v2-only torrents have no SHA-1 per piece: wait this long after "have"


def is_pad(path: str) -> bool:
    parts = path.replace("\\", "/").split("/")
    return len(parts) >= 2 and parts[-2] == ".pad"


_SAMPLE = re.compile(r"(?i)(^|[\W_])(sample|trailer)([\W_]|$)")


def _natural(path: str) -> list:
    """Sort key: "Ep 2" before "Ep 10"."""
    return [int(t) if t.isdigit() else t.lower() for t in re.split(r"(\d+)", path.replace("\\", "/"))]


def video_files(fs) -> list[int]:
    """The video files of a torrent in name order (episodes of a series, parts of a course).
    Samples and trailers are left out, unless they are the only videos.
    A torrent with no video but music files (an album) gives its tracks instead, in name order."""
    real = [i for i in range(fs.num_files()) if not is_pad(fs.file_path(i)) and fs.file_size(i) > 0]
    videos = [i for i in real if fs.file_path(i).lower().endswith(VIDEO_EXT)]
    if not videos:
        return sorted((i for i in real if fs.file_path(i).lower().endswith(AUDIO_EXT)),
                      key=lambda i: _natural(fs.file_path(i)))
    main = [i for i in videos if not _SAMPLE.search(os.path.basename(fs.file_path(i)))]
    return sorted(main or videos, key=lambda i: _natural(fs.file_path(i)))


def pick_video(fs, preferred: int = -1) -> int:
    """The video to play: `preferred` if it is one of the videos; else, when there are several videos of
    similar size (a series), the first one in name order; else the largest (a film, maybe with extras)."""
    videos = video_files(fs)
    if preferred in videos:
        return preferred
    if not videos:
        real = [i for i in range(fs.num_files()) if not is_pad(fs.file_path(i)) and fs.file_size(i) > 0]
        if not real:
            raise ValueError("torrent has no files")
        return max(real, key=fs.file_size)
    if not fs.file_path(videos[0]).lower().endswith(VIDEO_EXT):
        return videos[0]            # an album starts at its first track, whatever their sizes
    largest = max(fs.file_size(i) for i in videos)
    similar = [i for i in videos if fs.file_size(i) >= largest / 2]
    return similar[0] if len(similar) >= 2 else max(videos, key=fs.file_size)


def plan_priorities(fs, current: int, old: list[int], wanted=()) -> list[int]:
    """File priorities while `current` is the video being watched.

    One video: subtitles first (7), the video (4), the other files after it (1).
    Several videos: only the one you watch and the next one are downloaded, plus any you ticked in the
    details dialog (`wanted`), so a 45-episode series doesn't fetch all 45 at once.
    A non-video file the user unticked (priority 0) stays skipped.
    """
    videos = video_files(fs)
    multi = len(videos) >= 2
    nxt = videos[videos.index(current) + 1] if current in videos and videos.index(current) + 1 < len(videos) else -1
    keep = set(wanted)
    prios = []
    for i in range(fs.num_files()):
        p = fs.file_path(i).lower()
        if i == current:
            prios.append(4)
        elif multi and i in videos:
            prios.append(1 if i == nxt or i in keep else 0)
        elif i < len(old) and old[i] == 0:
            prios.append(0)
        else:
            prios.append(7 if p.endswith(SUB_EXT) else 1)
    return prios


def read_text(path: str) -> str:
    """A subtitle file as text: UTF-8 (with or without BOM), else Thai Windows-874, else Latin-1."""
    with open(path, "rb") as f:
        raw = f.read()
    for enc in ("utf-8-sig", "cp874"):
        try:
            return raw.decode(enc)
        except UnicodeDecodeError:
            pass
    return raw.decode("latin-1")


def srt_to_vtt(text: str) -> str:
    """SubRip to WebVTT: a header, and a dot instead of the comma in the times."""
    import re
    text = text.replace("\r\n", "\n").replace("\r", "\n").lstrip("\ufeff")
    if text.startswith("WEBVTT"):
        return text
    text = re.sub(r"(\d{1,2}:\d{2}:\d{2}),(\d{3})", r"\1.\2", text)
    return "WEBVTT\n\n" + text


def vtt_to_srt(text: str) -> str:
    """WebVTT to SubRip, for TVs that only read SRT: numbered cues, comma times, no header."""
    import re
    text = text.replace("\r\n", "\n").replace("\r", "\n").lstrip("\ufeff")
    if not text.startswith("WEBVTT"):
        return text
    out = []
    for block in re.split(r"\n\s*\n", text):
        lines = [l for l in block.split("\n") if l.strip()]
        for i, line in enumerate(lines):
            if "-->" in line:
                a, _, b = line.partition("-->")
                fix = lambda s: re.sub(r"^(\d{2}:\d{2})\.", r"00:\1.", s.strip().split(" ")[0]).replace(".", ",")  # noqa: E731
                out.append(f"{len(out) + 1}\n{fix(a)} --> {fix(b)}\n" + "\n".join(lines[i + 1:]))
                break
    return "\n\n".join(out) + "\n"


class _QuietServer(ThreadingHTTPServer):
    daemon_threads = True

    def handle_error(self, request, client_address):
        pass   # players drop connections on every seek; that is normal


def pad_parts(h, save_path: str) -> None:
    """Make libtorrent's .parts file whole slots long. It keeps there the bytes of files that are not
    downloaded, one slot of a piece's length per piece, and writes only the bytes it has: a slot at the end
    of the file is as short as what was put in it."""
    try:
        ti = h.torrent_file()
        ih = h.info_hashes()
        names = {str(ih.get_best())}
        if ih.has_v1():
            names.add(str(ih.v1))
        plen = ti.piece_length()
        header = -(-(2 + ti.num_pieces()) * 4 // 1024) * 1024
        for name in names:
            path = os.path.join(save_path, f".{name}.parts")
            try:
                size = os.path.getsize(path)
            except OSError:
                continue
            whole = header + -(-max(0, size - header) // plen) * plen
            if whole > size:
                with open(path, "r+b") as f:
                    f.truncate(whole)
    except (OSError, RuntimeError):
        pass


def set_priorities(h, save_path: str, fs, prios: list[int]) -> None:
    """`prioritize_files`, for a torrent whose skipped files may be wanted now. A piece such a file shares
    with its neighbours is already here, the file's part of it kept in libtorrent's .parts file; libtorrent
    moves it into the file as the priority changes. When the piece's slot was the last one in the .parts file
    and not full, that move read past the end, gave up with "file too short" (partfile_write), left the file
    empty, stopped the torrent with an error and kept the old priorities: an album's track opened after the
    tracks around it never played. The priorities change a moment after this call and a new piece may open a
    new short slot in between, so `Library.poll` mends the same error when it still comes (`_mend_parts`)."""
    try:
        old = list(h.get_file_priorities())
    except RuntimeError:
        old = []
    if any(new > 0 and i < len(old) and old[i] == 0 for i, new in enumerate(prios)):
        pad_parts(h, save_path)
    h.prioritize_files(prios)


class Streamer:
    WINDOW = 16  # pieces ahead of the read position that get deadlines

    def __init__(self, handle: lt.torrent_handle, save_path: str, host: str = "127.0.0.1",
                 file_index: int = -1, wanted=()):
        self.h = handle
        self.save_path = save_path
        self.want_index = file_index     # the episode to play (-1: the default pick_video choice)
        self.wanted = tuple(wanted)      # other videos ticked in the details dialog
        self.host = host
        self.token = secrets.token_urlsafe(12)
        self.ready = False
        self.stopped = False
        self.httpd: ThreadingHTTPServer | None = None
        self.url: str | None = None
        # Casting: a second server on the LAN address the TV can reach, and the subtitle sent along
        self.lan_httpd: ThreadingHTTPServer | None = None
        self.lan_url: str | None = None
        self.lan_seen = 0.0           # time of the last request on the LAN server (the TV is pulling)
        self.lan_sent = 0             # bytes the LAN server sent (a phone's "now" rate on the Phones page)
        self.cast_sub: str | None = None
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
        idx = pick_video(fs, self.want_index)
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

        self.priorities = plan_priorities(fs, idx, list(self.h.get_file_priorities()), self.wanted)
        set_priorities(self.h, self.save_path, fs, self.priorities)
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

        A piece at the edge of the file also holds bytes of the file before or after it (a v1 torrent has
        no padding). When that file is not downloaded, libtorrent keeps those bytes in its .parts file, not
        in the file: the piece can't be read back whole, and its hash can't be checked here. Then the
        video's own part is served once the piece has been "have" for a moment, as for v2.
        """
        start = p * self.plen
        end = start + self.ti.piece_size(p)
        buf = bytearray()
        whole = True                 # every byte of the piece was read from the files
        for off, size, path in self._files:
            a, b = max(start, off), min(end, off + size)
            if a >= b:
                continue
            if path is None:
                buf += bytes(b - a)
                continue
            chunk = b""
            try:
                with open(path, "rb") as f:
                    f.seek(a - off)
                    chunk = f.read(b - a)
            except OSError:
                pass
            if len(chunk) < b - a:
                if off == self.base:             # the video itself is not there yet
                    return None
                whole = False
                chunk = bytes(b - a)
            buf += chunk
        ok = whole and self.v1 and hashlib.sha1(buf).digest() == bytes(self.ti.hash_for_piece(p))
        if not ok:
            # v2 has no SHA-1 per piece. A v1 piece shared with a file that is not downloaded fails its
            # check for good (that file's bytes are zeros or missing here); one inside the video fails only
            # until its blocks are written
            shared = start < self.base or end > self.base + self.size
            if self.v1 and not shared:
                return None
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
    def _paths(self) -> tuple[str, str]:
        return f"/v/{self.token}/video" + os.path.splitext(self.name)[1].lower(), f"/s/{self.token}/sub"

    def sub_files(self) -> list[dict]:
        """The torrent's subtitle files that are on disk, with the path the LAN server gives each at (f<k>.<ext>):
        the phone loads them over the picture, Original or Auto alike."""
        out = []
        for k, path in enumerate(self.subtitle_paths()):
            name = os.path.basename(path)
            out.append({"k": k, "name": name, "path": f"{self._paths()[1][:-3]}f{k}{os.path.splitext(name)[1].lower()}"})
        return out

    def sub_urls(self, base: str) -> dict:
        """URLs of the cast subtitle on the server at `base` (http://host:port): vtt and srt. Empty if none."""
        if not self.cast_sub:
            return {}
        sub = self._paths()[1]
        return {"vtt": f"{base}{sub}.vtt", "srt": f"{base}{sub}.srt"}

    def _handler(self, lan: bool):
        st = self
        video_path, sub_path = self._paths()

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, *a):
                pass

            def do_HEAD(self):
                self._handle(head=True)

            def do_GET(self):
                self._handle(head=False)

            def _handle(self, head: bool):
                if lan:
                    st.lan_seen = time.monotonic()
                path = self.path.split("?")[0]
                if path in (sub_path + ".vtt", sub_path + ".srt") and st.cast_sub:
                    self._subtitle(head, path.endswith(".vtt"))
                    return
                if lan and path.startswith(sub_path[:-3] + "f"):       # /s/<token>/f<k>.<ext>: a phone's subtitle file
                    self._file_sub(head, path[len(sub_path) - 2:])
                    return
                if path != video_path:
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
                if lan:
                    self.send_header("Access-Control-Allow-Origin", "*")
                    self.send_header("transferMode.dlna.org", "Streaming")
                    self.send_header("contentFeatures.dlna.org", DLNA_FEATURES)
                    if self.headers.get("getcaptionInfo.sec") and st.cast_sub:
                        # Samsung TVs ask for the subtitle URL this way
                        self.send_header("CaptionInfo.sec", f"http://{self.headers.get('Host', '')}{sub_path}.srt")
                self.end_headers()
                if head:
                    return
                try:
                    for chunk in st.read(start, end):
                        self.wfile.write(chunk)
                        if lan:
                            with st._lock:
                                st.lan_sent += len(chunk)
                except (ConnectionError, OSError):
                    pass  # player seeked or closed

            def _file_sub(self, head: bool, name: str):
                """One of the torrent's subtitle files, as UTF-8 text in its own format (the phone's libmpv reads
                SRT, VTT and ASS as they are)."""
                files = st.subtitle_paths()
                try:
                    k = int(os.path.splitext(name)[0])
                    text = read_text(files[k])
                except (ValueError, IndexError, OSError):
                    self.send_error(404)
                    return
                body = text.encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "text/plain; charset=utf-8")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                if not head:
                    self.wfile.write(body)

            def _subtitle(self, head: bool, vtt: bool):
                try:
                    text = read_text(st.cast_sub)
                except OSError:
                    self.send_error(404)
                    return
                body = (srt_to_vtt(text) if vtt else vtt_to_srt(text)).encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "text/vtt; charset=utf-8" if vtt else "text/srt; charset=utf-8")
                self.send_header("Content-Length", str(len(body)))
                self.send_header("Access-Control-Allow-Origin", "*")
                self.end_headers()
                if not head:
                    self.wfile.write(body)

        return Handler

    def _start(self, host: str, port: int, lan: bool) -> ThreadingHTTPServer:
        httpd = _QuietServer((host, port), self._handler(lan))
        httpd.daemon_threads = True
        # shutdown() waits for serve_forever to look again: with the default 0.5 s, leaving the player froze the app
        # for up to half a second (stop() runs on the GUI thread)
        threading.Thread(target=httpd.serve_forever, kwargs={"poll_interval": 0.05},
                         name="streamer-http-lan" if lan else "streamer-http", daemon=True).start()
        return httpd

    def serve(self, port: int = 0) -> str:
        """Start the HTTP server for the built-in player. Returns the video URL (contains a random token)."""
        self.httpd = self._start(self.host, port, lan=False)
        self.url = f"http://{self.host}:{self.httpd.server_address[1]}{self._paths()[0]}"
        return self.url

    def serve_lan(self, ip: str, port: int = 0) -> str:
        """Also serve the video on a LAN address, for a TV to pull while casting. Same random token.
        Only one LAN server at a time; stop_lan() closes it when casting ends."""
        if self.lan_httpd is not None and self.lan_httpd.server_address[0] != ip:
            self.stop_lan()
        if self.lan_httpd is None:
            self.lan_httpd = self._start(ip, port, lan=True)
            self.lan_seen = 0.0
        self.lan_url = f"http://{ip}:{self.lan_httpd.server_address[1]}{self._paths()[0]}"
        return self.lan_url

    def stop_lan(self) -> None:
        if self.lan_httpd is not None:
            self.lan_httpd.shutdown()
            self.lan_httpd.server_close()
            self.lan_httpd = None
            self.lan_url = None

    def stop(self) -> None:
        self.stopped = True
        self.stop_lan()
        if self.httpd:
            self.httpd.shutdown()
            self.httpd.server_close()
            self.httpd = None
