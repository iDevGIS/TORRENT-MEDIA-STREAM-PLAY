"""A song's picture for the live room: the host's visualizer (vizpaint.py), drawn here and sent with the song.

A song has no picture, and the room's phones and browsers play H.264. `SongStream` reads the song (PyAV, from
the Streamer's own server), draws 25 pictures a second with the host's own drawing, and writes both to a socket
as one NUT stream: the pictures raw, the sound's packets as they are. The feed's libmpv encodes that like any
video, so the sound and the picture are in step by their timestamps and nothing else in the room changes.

mpv could not put the two together itself: with the pictures as an external file it seeks them too (a stream
can't) and it does not wait for them, so the whole song was encoded with one picture.

The levels the drawing needs come from `LiveBands`: a second libmpv decodes the song as fast as it can through
the 16 bands (bands.graph) and prints them to a file, read here while it grows (~50 x real time, so it is ahead
of the room from the first second; a room joined in the middle of a song waits a few seconds for it).
"""
from __future__ import annotations

import fractions
import logging
import os
import socket
import tempfile
import threading
import time

import av

from . import bands as bands_mod

log = logging.getLogger("p2pstream.deck.live")

FPS = 25
SIZE = (1280, 720)
LEAD_IN = 3.0          # seconds of the song the drawing runs through unseen before a run (trails, the last 3 s)
CATCH_UP = 8.0         # seconds a run may wait for the levels to reach its start


class LiveBands:
    """The song's 16 bands over time, worked out while the room plays it."""

    def __init__(self, url: str, aid: int = 0):
        self.url, self.aid = url, aid
        self._frames: list[bytes] = []
        self._cond = threading.Condition()
        self._done = False
        self._stop = False
        self._p = None
        fd, self._text = tempfile.mkstemp(prefix="p2pstream-bands-", suffix=".txt")
        os.close(fd)
        self._thread = threading.Thread(target=self._work, name="live-bands", daemon=True)
        self._thread.start()

    def _work(self) -> None:
        import mpv                                       # the app has put libmpv on the path
        ended = threading.Event()
        try:
            p = self._p = mpv.MPV(vo="null", video="no", ao="null", ao_null_untimed=True, audio_display="no", sub="no",
                                  aid=str(self.aid) if self.aid else "auto", ytdl=False, load_scripts=False,
                                  terminal=False, af=bands_mod.graph(self._text, direct=True))
            p.event_callback("end-file")(lambda _e: ended.set())
            p.loadfile(self.url)
            n = len(bands_mod.BANDS)
            cur, cur_i, tail = None, -1, ""
            with open(self._text, encoding="utf-8", errors="replace") as f:
                while not self._stop:
                    chunk = f.read(65536)
                    if not chunk:
                        if ended.is_set():
                            break
                        time.sleep(0.02)
                        continue
                    lines = (tail + chunk).split("\n")
                    tail = lines.pop()
                    ready = []
                    for line in lines:
                        m = bands_mod._FRAME.search(line)
                        if m:
                            i = max(0, int(float(m.group(1)) * bands_mod.FPS))
                            if i != cur_i:
                                if cur is not None:
                                    ready.append((cur_i, bytes(cur)))
                                cur, cur_i = [0] * n, i
                            continue
                        m = bands_mod._LEVEL.match(line)
                        if m and cur is not None:
                            k = int(m.group(1)) - 1
                            if 0 <= k < n:
                                try:
                                    cur[k] = max(cur[k], bands_mod.level(float(m.group(2))))
                                except ValueError:
                                    pass
                    if ready:
                        with self._cond:
                            for i, row in ready:
                                while len(self._frames) < i:                 # a gap: silence
                                    self._frames.append(bytes(n))
                                if len(self._frames) == i:
                                    self._frames.append(row)
                            self._cond.notify_all()
        except Exception as e:  # noqa: BLE001 - no levels: the picture stands still, the song goes on
            log.warning("live: the song's levels stopped: %s", e)
        finally:
            with self._cond:
                self._done = True
                self._cond.notify_all()
            self._quit()

    def _quit(self) -> None:
        p, self._p = self._p, None
        if p is not None:
            try:
                p.terminate()
            except Exception:  # noqa: BLE001
                pass
        try:
            os.remove(self._text)
        except OSError:
            pass

    def wait_for(self, t: float, timeout: float) -> bool:
        """True once the levels reach `t` seconds (or the whole song is done)."""
        i = int(t * bands_mod.FPS)
        with self._cond:
            return self._cond.wait_for(lambda: len(self._frames) > i or self._done or self._stop, timeout)

    def get(self, t: float, wait: float = 0.3):
        """The 16 bands (0..1) at `t`; None when the song has none there."""
        i = int(max(0.0, t) * bands_mod.FPS)
        with self._cond:
            if len(self._frames) <= i and not self._done and wait > 0:
                self._cond.wait_for(lambda: len(self._frames) > i or self._done or self._stop, wait)
            if len(self._frames) <= i:
                return None
            return [b / 255 for b in self._frames[i]]

    def stop(self) -> None:
        self._stop = True
        with self._cond:
            self._cond.notify_all()


def _cover(box, path: str):
    """The cover as a QImage: the file given, else the picture inside the song. None: no cover."""
    from PySide6.QtGui import QImage
    if path and os.path.isfile(path):
        img = QImage(path)
        if not img.isNull():
            return img
    for s in box.streams.video:
        try:
            for pkt in box.demux(s):
                if pkt.size:
                    img = QImage.fromData(bytes(pkt))
                    return None if img.isNull() else img
        except Exception:  # noqa: BLE001
            return None
    return None


class SongStream:
    """One run of a song from `at` on: `port` is where the feed's encoder reads it, `start` the second of the song
    its first sound packet begins at (a packet's edge, at or just before `at`)."""

    def __init__(self, url: str, at: float, duration: float, mode: str, cover: str, levels: LiveBands, aid: int = 0):
        self.levels, self.mode, self.duration = levels, mode, duration
        self._stop = False
        self._conn = None
        self._in = av.open(url, timeout=30)
        try:
            sounds = self._in.streams.audio
            if not sounds:
                raise RuntimeError("no sound in this file")
            self._sound = sounds[aid - 1] if 0 < aid <= len(sounds) else sounds[0]
            self._art = _cover(self._in, cover) if mode == "ring" else None
            self._in.seek(int(max(0.0, at) * av.time_base))
            self._first = None
            self._packets = self._in.demux(self._sound)
            tb = self._sound.time_base
            origin = self._sound.start_time or 0
            for pkt in self._packets:
                if pkt.pts is None or not pkt.size:
                    continue
                if (pkt.pts - origin + (pkt.duration or 0)) * tb > at or not pkt.duration:
                    self._first = pkt
                    break
            if self._first is None:
                raise RuntimeError("no sound from there on")
            self._pts0 = self._first.pts
            self.start = max(0.0, float((self._pts0 - origin) * tb))
            self._srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
            self._srv.bind(("127.0.0.1", 0))
            self._srv.listen(1)
            self._srv.settimeout(30)
            self.port = self._srv.getsockname()[1]
        except Exception:
            self._in.close()
            raise
        self._thread = threading.Thread(target=self._serve, name="live-song", daemon=True)
        self._thread.start()

    def stop(self) -> None:
        self._stop = True
        for s in (self._conn, self._srv):
            try:
                if s is not None:
                    s.close()
            except OSError:
                pass

    def _serve(self) -> None:
        from PySide6.QtGui import QImage
        from .vizpaint import Painter
        box = None
        try:
            conn, _ = self._srv.accept()
            self._conn = conn
            self._srv.close()
            out = self

            class Out:                       # PyAV wants a file to write to; a socket's makefile() it refused
                def write(self, b):
                    conn.sendall(b)
                    return len(b)
            w, h = SIZE
            box = av.open(Out(), "w", format="nut")
            pic = box.add_stream("rawvideo", rate=FPS)
            pic.width, pic.height, pic.pix_fmt = w, h, "bgra"
            sound = box.add_stream_from_template(self._sound)
            painter = Painter(self.mode, SIZE, self._art)
            painter.t = max(0.0, self.start - LEAD_IN)
            self.levels.wait_for(self.start, CATCH_UP)
            get = self.levels.get
            painter.step(self.start - painter.t, lambda t: get(t, 0))        # the trails of what came before
            tb = self._sound.time_base
            n = 0

            def pictures(until: float) -> None:
                nonlocal n
                while n / FPS <= until and not out._stop:
                    if n:
                        painter.step(1 / FPS, get)
                    img = painter.paint()
                    if img.format() != QImage.Format.Format_ARGB32 or img.bytesPerLine() != w * 4:
                        raise RuntimeError("the picture's layout changed")
                    fr = av.VideoFrame(w, h, "bgra")
                    fr.planes[0].update(bytes(img.constBits()))
                    fr.pts = n
                    fr.time_base = fractions.Fraction(1, FPS)
                    for pk in pic.encode(fr):
                        box.mux(pk)
                    n += 1
            pkt = self._first
            end = 0.0
            while pkt is not None and not self._stop:
                if pkt.pts is not None and pkt.size:
                    t = float((pkt.pts - self._pts0) * tb)
                    pictures(t)
                    end = t + float((pkt.duration or 0) * tb)
                    pkt.pts -= self._pts0
                    pkt.dts = pkt.pts
                    pkt.stream = sound
                    box.mux(pkt)
                pkt = next(self._packets, None)
            pictures(end)
            box.close()
            box = None
        except Exception as e:  # noqa: BLE001 - the encoder went away (a seek, another look, End live), or a bad file
            if not self._stop:
                log.info("live: the song's picture stopped: %s", e)
        finally:
            self.stop()
            for c in (box, self._in):
                try:
                    if c is not None:
                        c.close()
                except Exception:  # noqa: BLE001
                    pass
