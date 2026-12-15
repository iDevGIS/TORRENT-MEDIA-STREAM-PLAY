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


MIX_RATE = 48000


class _Mix:
    """A crossfade as the host's player does it (crossfade.py), for the room: the song before goes down along a
    quarter sine while this one comes up along the other quarter, so the two stay as loud together. Both are
    decoded, put on this song's time, faded by ffmpeg's `afade` and added by `amix`. Frames come out as 16-bit
    stereo with `pts` in samples from the run's start."""

    def __init__(self, sound, start: float, path: str, length: float, seconds: float, began: float):
        self.start = start
        over = max(0.5, seconds - began)                 # what is left of the fade, from where it began in this song
        self._old = av.open(path)
        olds = self._old.streams.audio
        if not olds:
            self._old.close()
            raise RuntimeError("no sound in the song before")
        self._old_from = max(0.0, length - seconds + start)          # the old song at this run's first sample
        self._old.seek(int(self._old_from * av.time_base))
        self._old_frames = self._old.decode(olds[0])
        self._old_origin = (olds[0].start_time or 0) * olds[0].time_base
        self._rs = [av.AudioResampler(format="fltp", layout="stereo", rate=MIX_RATE) for _ in range(2)]
        self._n = [0, 0]                                 # samples pushed: this song's, the old one's
        self._base = round(start * MIX_RATE)
        self._old_done = False
        g = self._g = av.filter.Graph()
        tb = fractions.Fraction(1, MIX_RATE)
        self._in = [g.add_abuffer(sample_rate=MIX_RATE, format="fltp", layout="stereo", time_base=tb) for _ in range(2)]
        up = g.add("afade", f"t=in:st={began:.3f}:d={over:.3f}:curve=qsin")
        down = g.add("afade", f"t=out:st={began:.3f}:d={over:.3f}:curve=qsin")
        add = g.add("amix", "inputs=2:duration=first:dropout_transition=0:normalize=0")
        fmt = g.add("aformat", f"sample_fmts=s16:sample_rates={MIX_RATE}:channel_layouts=stereo")
        self._out = g.add("abuffersink")
        self._in[0].link_to(up)
        self._in[1].link_to(down)
        up.link_to(add, 0, 0)
        down.link_to(add, 0, 1)
        add.link_to(fmt)
        fmt.link_to(self._out)
        g.configure()

    def _push(self, which: int, frame) -> None:
        for fr in self._rs[which].resample(frame):
            fr.pts = self._base + self._n[which]
            fr.time_base = fractions.Fraction(1, MIX_RATE)
            self._n[which] += fr.samples
            self._in[which].push(fr)

    def _old_until(self, n: int) -> None:
        """Feeds the old song until it is as far as this one (`n` samples), or over."""
        while not self._old_done and self._n[1] < n:
            fr = next(self._old_frames, None)
            if fr is None:
                self._old_done = True
                self._in[1].push(None)
                self._old.close()
                return
            if fr.pts is not None and float(fr.pts * fr.time_base - self._old_origin) + fr.samples / fr.sample_rate < self._old_from:
                continue                                 # before the place the seek was for
            self._push(1, fr)

    def _pull(self) -> list:
        out = []
        while True:
            try:
                fr = self._out.pull()
            except (BlockingIOError, EOFError, av.FFmpegError):
                return out
            fr.pts = (fr.pts or 0) - self._base
            fr.time_base = fractions.Fraction(1, MIX_RATE)
            out.append(fr)

    def take(self, packet) -> list:
        """This song's next packet in, the mixed frames that are ready out."""
        if packet.pts is None or not packet.size:
            return []
        for fr in packet.decode():
            self._push(0, fr)
        self._old_until(self._n[0])
        return self._pull()

    def finish(self) -> list:
        if not self._old_done:
            self._old_done = True
            self._in[1].push(None)
            self._old.close()
        self._in[0].push(None)
        return self._pull()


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

    def __init__(self, url: str, at: float, duration: float, mode: str, cover: str, levels: LiveBands, aid: int = 0,
                 fade: tuple | None = None):
        self.levels, self.mode, self.duration = levels, mode, duration
        self.fade = fade             # (the song before: file, length, the crossfade's seconds; where it began here)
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
            mix = None
            if self.fade is not None:
                try:
                    mix = _Mix(self._sound, self.start, *self.fade)
                except Exception as e:  # noqa: BLE001 - the old song's file said no: this song alone
                    log.info("live: no crossfade (%s)", e)
            if mix is not None:
                sound = box.add_stream("pcm_s16le", rate=MIX_RATE)
                sound.layout = "stereo"
            else:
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
            while mix is not None and not self._stop:
                # two songs into one: decoded, faded and mixed (_Mix), sent on as plain samples
                frames = mix.take(pkt) if pkt is not None else mix.finish()
                for fr in frames:
                    t = fr.pts / MIX_RATE
                    pictures(t)
                    end = t + fr.samples / MIX_RATE
                    for pk in sound.encode(fr):
                        box.mux(pk)
                if pkt is None:
                    for pk in sound.encode(None):
                        box.mux(pk)
                    break
                pkt = next(self._packets, None)
            while mix is None and pkt is not None and not self._stop:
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
