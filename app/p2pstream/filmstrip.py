"""Pictures along the player's seek bar: QML asks `image://strip/<video>:<file index>/<at>-<step>-<n>` and gets
a sheet of small pictures cut from the file (deck/strip.py, the same sheets the phones and the Link page get).
Only for a file that is all on this PC; anything else is an empty image, which QML shows as no strip."""
import logging

from PySide6.QtCore import QSize
from PySide6.QtGui import QImage
from PySide6.QtQml import QQmlImageProviderBase
from PySide6.QtQuick import QQuickImageProvider

from .deck import strip

log = logging.getLogger(__name__)

NAME = "strip"


def source(library, lid: str) -> str:
    """The address QML builds its sheets on for the video that plays, or "" when it can have none (music, not all
    here yet)."""
    try:
        if not lid or library.is_music(lid) or not library.file_on_disk(lid):
            return ""
        return f"image://{NAME}/{lid}:{library.current_video(lid)}"
    except Exception:
        return ""


def parse(ident: str):
    """"<video>:<file index>/<at>-<step>-<n>" -> (video, index, (at, step, n)), or None."""
    key, _, spec = ident.partition("/")
    lid, _, idx = key.partition(":")
    want = strip.parse(spec)
    if not lid or not idx.isdigit() or len(idx) > 6 or want is None:
        return None
    return lid, int(idx), want


class StripProvider(QQuickImageProvider):
    """Loaded off the GUI thread (ForceAsynchronousImageLoading): a cut takes up to a second."""

    def __init__(self, library):
        super().__init__(QQmlImageProviderBase.ImageType.Image,
                         QQmlImageProviderBase.Flag.ForceAsynchronousImageLoading)
        self.lib = library
        self.strips = strip.Strips()

    def sheet(self, ident: str) -> bytes | None:
        got = parse(ident)
        if got is None:
            return None
        lid, index, (at, step, n) = got
        path = self.lib.file_on_disk(lid, index)
        return self.strips.get(path, at, step, n) if path else None

    def requestImage(self, ident, size, requested):  # noqa: N802  (Qt's name)
        img = QImage()
        try:
            jpeg = self.sheet(ident)
            if jpeg:
                img = QImage.fromData(jpeg, "JPG")
        except Exception as e:
            log.warning("film strip: %s", e)
        if not img.isNull() and isinstance(size, QSize):
            size.setWidth(img.width())
            size.setHeight(img.height())
        return img
