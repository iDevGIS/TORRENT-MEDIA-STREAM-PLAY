"""Small pictures along a video, for the strip over a phone's seek bar and the picture that follows the finger.

The phone says which moments it wants, the PC only cuts: a sheet is `n` pictures, the first at `at` ms and one every
`step` ms after it, COLS in a row, each at most TILE pixels a side, as one JPEG. One sheet of twenty covers the whole
video when it opens; finer sheets are asked for only around where a finger drags (mobile/lib/deck/film_strip.dart,
the same shape as Desktop Deck's). Served by the cover server at /s/<key>/<video>:<file>/<at>-<step>-<n>.

Cut with PyAV (it comes with aiortc; no ffmpeg.exe, no Pillow or numpy in the build): for each moment, seek to the
key frame before it and take that frame (a key frame is whole: nothing else is decoded, and "near enough" is what a
small picture needs), then one filter graph scales the frames, tiles them and one MJPEG frame is the sheet.
Only a file that is all on this PC (Library.file_on_disk): a hole in a file decodes as green blocks.
"""
from __future__ import annotations

import logging
import threading
from collections import OrderedDict
from fractions import Fraction

log = logging.getLogger("p2pstream")

COLS = 5              # pictures in a row
MAX = 25              # pictures in a sheet
TILE = 160            # a picture's longest side
MIN_STEP = 200        # ms: the closest two pictures may be
LONGEST = 24 * 3600 * 1000
KEEP = 32             # sheets kept in memory (a sheet is some 60 KB)


def ok(at, step, n) -> bool:
    """Whether at / step / n name a sheet: n moments of a video no longer than a day."""
    if not all(isinstance(x, int) and not isinstance(x, bool) for x in (at, step, n)):
        return False
    if at < 0 or n < 1 or n > MAX or step < 0 or (n > 1 and step < MIN_STEP):
        return False
    return at + step * (n - 1) <= LONGEST


def parse(text: str):
    """"<at>-<step>-<n>" (the last part of a sheet's address) as three numbers, or None."""
    parts = text.split("-")
    if len(parts) != 3 or not all(p.isdigit() and len(p) <= 9 for p in parts):
        return None
    at, step, n = (int(p) for p in parts)
    return (at, step, n) if ok(at, step, n) else None


def tile_size(width: int, height: int) -> tuple[int, int]:
    """A picture's size: the longest side TILE, both even."""
    if width <= 0 or height <= 0:
        return TILE, TILE * 9 // 16 // 2 * 2
    if width >= height:
        return TILE, max(2, round(TILE * height / width / 2) * 2)
    return max(2, round(TILE * width / height / 2) * 2), TILE


def sheet(path: str, at: int, step: int, n: int) -> bytes:
    """The sheet as JPEG bytes. Raises when the file has no picture or can't be read."""
    import av

    with av.open(path) as src:
        vs = next(s for s in src.streams.video if not (s.disposition & av.stream.Disposition.attached_pic))
        vs.thread_type = "AUTO"
        vs.codec_context.skip_frame = "NONKEY"          # key frames only: nothing between them is decoded
        tb = vs.time_base or Fraction(1, 1000)
        start = vs.start_time or 0
        frames, last = [], None
        for i in range(n):
            want = start + int((at + step * i) / 1000 / tb)
            got = None
            try:
                src.seek(max(want, start), stream=vs, backward=True, any_frame=False)
                for f in src.decode(vs):
                    got = f
                    break
            except Exception:                        # past the end, or a damaged spot: the picture before stands in
                got = None
            got = got or last
            if got is None:
                continue
            last = got
            frames.append(got)
        if not frames:
            raise ValueError("no picture")
        while len(frames) < n:                        # the first moments failed: fill from what there is
            frames.append(frames[-1])
        first = frames[0]
        sar = vs.sample_aspect_ratio or 1
        w, h = tile_size(round(first.width * float(sar or 1)), first.height)
        cols, rows = min(n, COLS), -(-n // COLS)
        g = av.filter.Graph()
        buf = g.add_buffer(width=first.width, height=first.height, format=first.format, time_base=Fraction(1, 25))
        scale = g.add("scale", f"{w}:{h}:flags=bilinear:out_range=pc")
        fmt = g.add("format", "yuvj420p")
        tile = g.add("tile", f"{cols}x{rows}:nb_frames={n}")
        sink = g.add("buffersink")
        buf.link_to(scale)
        scale.link_to(fmt)
        fmt.link_to(tile)
        tile.link_to(sink)
        g.configure()
        for i, f in enumerate(frames):
            if f.width != first.width or f.height != first.height or f.format.name != first.format.name:
                f = f.reformat(width=first.width, height=first.height, format=first.format.name)
            f.pts = i
            f.time_base = Fraction(1, 25)
            buf.push(f)
        buf.push(None)
        out = sink.pull()
    enc = av.CodecContext.create("mjpeg", "w")
    enc.width, enc.height, enc.pix_fmt = out.width, out.height, "yuvj420p"
    enc.time_base = Fraction(1, 25)
    enc.options = {"qscale": "5", "qmin": "5", "qmax": "5"}
    enc.flags |= av.codec.context.Flags.qscale
    out.pts = 0
    out.time_base = Fraction(1, 25)
    data = b"".join(bytes(p) for p in enc.encode(out)) + b"".join(bytes(p) for p in enc.encode(None))
    if not data.startswith(b"\xff\xd8"):
        raise ValueError("no sheet")
    return data


class Strips:
    """Sheets made and kept: one is cut at a time (a finger asks for many), the newest KEEP stay in memory."""

    def __init__(self):
        self._lock = threading.Lock()
        self._made: OrderedDict[tuple, bytes] = OrderedDict()
        self._bad: set[str] = set()

    def get(self, path: str, at: int, step: int, n: int) -> bytes | None:
        if not path or not ok(at, step, n) or path in self._bad:
            return None
        key = (path, at, step, n)
        with self._lock:
            have = self._made.get(key)
            if have is not None:
                self._made.move_to_end(key)
                return have
            try:
                data = sheet(path, at, step, n)
            except Exception as e:
                log.info("deck: no strip of pictures for a video (%s)", type(e).__name__)
                self._bad.add(path)                  # a file that can't be cut is not tried again and again
                return None
            self._made[key] = data
            while len(self._made) > KEEP:
                self._made.popitem(last=False)
            return data
