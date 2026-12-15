"""The sound of an album track as 16 bands, worked out on the PC for the phone's visualizer.

The phone's libmpv comes with a stripped ffmpeg (no astats, bandpass, pan or asplit), so it can't measure what it
plays. The PC can: a second libmpv decodes the finished file as fast as it can (ao=null, untimed) through the same
16 bands as the PC's own visualizer (audio.BANDS), and ametadata prints each band's level to a text file. That
becomes FPS frames a second of one byte per band (0 = silence, 255 = full), about 80 KB for a 4-minute song and
~5 s of work. The phone downloads it once and plays it along with the track's position.
"""
from __future__ import annotations

import os
import queue
import re
import threading

from ..audio import BANDS

FPS = 20
_FRAME = re.compile(r"pts_time:(-?[\d.]+)")
_LEVEL = re.compile(r"lavfi\.astats\.(\d+)\.RMS_level=(\S+)")


def graph(out: str, direct: bool = False) -> str:
    """mpv's af: mono, the 16 bands side by side, their RMS per ~46 ms printed to `out`, then mono out to ao=null.
    `direct`: each reading is written at once (deck/songpic.py reads the file while it grows)."""
    n = len(BANDS)
    split = "".join(f"[s{i}]" for i in range(n))
    bands = ";".join(f"[s{i}]bandpass=f={f}:width_type=o:w=0.5,bandpass=f={f}:width_type=o:w=0.5[o{i}]"
                     for i, f in enumerate(BANDS))
    outs = "".join(f"[o{i}]" for i in range(n))
    path = out.replace("\\", "/").replace(":", "\\:")          # ffmpeg's escaping: C\:/Users/...
    return (f"lavfi=[aformat=channel_layouts=mono,asplit={n}{split};{bands};{outs}amerge=inputs={n},"
            f"asetnsamples=n=2048,astats=metadata=1:reset=1:measure_perchannel=RMS_level:measure_overall=none,"
            f"ametadata=mode=print:file='{path}'{':direct=1' if direct else ''},pan=mono|c0=c0]")


def level(db: float) -> int:
    """A band's dB as a byte: the PC visualizer's scale (-54 dB = 0, a band lifted 6 dB as it holds part of the sound)."""
    if db != db:
        return 0
    return round(max(0.0, min(1.0, (db + 6.0 + 54.0) / 54.0)) * 255)


def parse(text: str) -> bytes:
    """ametadata's print-out -> FPS frames of len(BANDS) bytes; the loudest reading wins inside a frame."""
    n = len(BANDS)
    frames: dict[int, list[int]] = {}
    cur: list[int] | None = None
    for line in text.splitlines():
        m = _FRAME.search(line)
        if m:
            cur = frames.setdefault(max(0, int(float(m.group(1)) * FPS)), [0] * n)
            continue
        m = _LEVEL.match(line)
        if m and cur is not None:
            i = int(m.group(1)) - 1
            if 0 <= i < n:
                try:
                    v = level(float(m.group(2)))
                except ValueError:
                    v = 0
                cur[i] = max(cur[i], v)
    if not frames:
        return b""
    out = bytearray()
    for f in range(max(frames) + 1):
        out += bytes(frames.get(f) or [0] * n)
    return bytes(out)


def analyse(src: str, dest: str, timeout: float = 120.0) -> bool:
    """Decode `src` once and write its bands to `dest` (atomically). False if it couldn't."""
    import mpv                                      # the app has put libmpv on the path (platform.prepare_libmpv)

    text = dest + ".txt"
    done = threading.Event()
    p = None
    try:
        p = mpv.MPV(vo="null", video="no", ao="null", ao_null_untimed=True, audio_display="no", sub="no",
                    af=graph(os.path.abspath(text)))
        p.event_callback("end-file")(lambda _e: done.set())
        p.loadfile(src)
        if not done.wait(timeout):
            return False
    except Exception:                               # a file mpv can't open, a filter missing: no bands for it
        return False
    finally:
        if p is not None:
            try:
                p.terminate()
            except Exception:
                pass
    try:
        with open(text, encoding="utf-8", errors="replace") as f:
            data = parse(f.read())
        if not data:
            return False
        with open(dest + ".part", "wb") as f:
            f.write(data)
        os.replace(dest + ".part", dest)
        return True
    except OSError:
        return False
    finally:
        try:
            os.remove(text)
        except OSError:
            pass


class Bands:
    """Works out tracks' bands one at a time on its own thread, and remembers which ones failed."""

    def __init__(self):
        self._q: queue.Queue[tuple[str, str]] = queue.Queue()
        self._lock = threading.Lock()
        self._asked: set[str] = set()                # dest paths queued, being worked out or failed
        self._thread: threading.Thread | None = None

    def get(self, src: str, dest: str) -> str | None:
        """`dest` once it holds `src`'s bands; else starts working it out (once) and answers None for now."""
        if os.path.isfile(dest):
            return dest
        if not src or not os.path.isfile(src):
            return None
        with self._lock:
            if dest in self._asked:
                return None
            self._asked.add(dest)
            self._q.put((src, dest))
            if self._thread is None or not self._thread.is_alive():
                self._thread = threading.Thread(target=self._work, name="deck-bands", daemon=True)
                self._thread.start()
        return None

    def _work(self) -> None:
        while True:
            try:
                src, dest = self._q.get(timeout=5)
            except queue.Empty:
                with self._lock:
                    if self._q.empty():
                        self._thread = None
                        return
                continue
            try:
                os.makedirs(os.path.dirname(dest), exist_ok=True)
            except OSError:
                continue
            if analyse(src, dest):
                with self._lock:
                    self._asked.discard(dest)       # done: the file answers from now on
