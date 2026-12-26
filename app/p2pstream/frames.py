"""A picture of each episode of a series, for the Episodes panel (TrackPanel.qml) and the phone's episode rows.

An episode you watch keeps the first good frame the player grabbed of it (backend.captureThumb). An episode already
on disk that you haven't watched gets one here: a second libmpv with vo=image writes one frame as a JPEG
(~0.1 s, no window, no sound), a fifth of the way in, past the logos and the recap; a dark frame (a fade, a title
card on black) is tried again further in. Only whole files: a partial one would read missing pieces as zeros.
"""
from __future__ import annotations

import logging
import os
import shutil
import tempfile

log = logging.getLogger(__name__)

TRY_AT = ("20%", "35%", "50%", "65%")       # where to look for a frame that isn't dark
WIDTH = 640


def dark(path: str) -> bool:
    """True for a frame too dark or too flat to tell an episode by (the same test as MpvVideo.thumbnail)."""
    from PySide6.QtCore import Qt
    from PySide6.QtGui import QColor, QImage
    img = QImage(path)
    if img.isNull():
        return True
    probe = img.scaled(32, 18, Qt.IgnoreAspectRatio, Qt.SmoothTransformation)
    luma = [QColor(probe.pixel(x, y)).lightness() for x in range(32) for y in range(18)]
    return sum(luma) / len(luma) < 28 or max(luma) - min(luma) < 12


def picture(src: str | bytes, out: str) -> bool:
    """A picture (a file, or its bytes) as a video's card, `out` (JPEG)."""
    from PySide6.QtCore import Qt
    from PySide6.QtGui import QImage
    img = QImage.fromData(src) if isinstance(src, bytes) else QImage(src)
    if img.isNull():
        return False
    if img.width() > WIDTH:
        img = img.scaledToWidth(WIDTH, Qt.SmoothTransformation)
    tmp = out + ".tmp"
    if not img.convertToFormat(QImage.Format_RGB32).save(tmp, "JPG", 88):
        return False
    os.replace(tmp, out)
    return True


def grab(src: str, out: str) -> bool:
    """Write a frame of the video `src` to `out` (JPEG). False when none could be made (the last dark one is kept
    only if nothing better turned up, so the row still shows the episode rather than a number)."""
    import mpv                                      # the app has put libmpv on the path (platform.prepare_libmpv)
    work = tempfile.mkdtemp(prefix="frame-", dir=os.path.dirname(out))
    best = ""
    try:
        for n, at in enumerate(TRY_AT):
            outdir = os.path.join(work, str(n))
            os.makedirs(outdir)
            p = None
            try:
                p = mpv.MPV(vo="image", ao="null", aid="no", sid="no", start=at, frames=1, hwdec="no",
                            vf=f"scale={WIDTH}:-2", ytdl=False, input_default_bindings=False,
                            **{"vo-image-format": "jpg", "vo-image-jpeg-quality": 82, "vo-image-outdir": outdir,
                               "vo-image-tag-colorspace": "no", "sws-allow-zimg": "yes", "load-scripts": "no",
                               "osc": "no", "config": "no"})
                p.play(src)
                p.wait_for_playback(timeout=20)
            except Exception as e:                  # a file mpv can't open, or one that never ends its frame
                log.debug("episode frame %s at %s: %s", src, at, e)
            finally:
                if p is not None:
                    try:
                        p.terminate()
                    except Exception:
                        pass
            files = sorted(os.listdir(outdir))
            if not files:
                continue
            path = os.path.join(outdir, files[0])
            if not dark(path):
                best = path
                break
            best = best or path
        if not best:
            return False
        os.replace(best, out)
        return True
    finally:
        shutil.rmtree(work, ignore_errors=True)
