"""Render the app logo (p2pstream/qml/logo.svg, the PC app's icon) as TMSP Deck's phone icons.

    python tools/make_mobile_icons.py      # after changing logo.svg (with tools/make_icon.py for Windows)

- iOS (mobile/ios/Runner/Assets.xcassets/AppIcon.appiconset): full-bleed squares with no alpha. iOS rounds the corners
  itself, and the App Store refuses an icon with transparency, so the logo's own rounded corners and rim are dropped.
- Android: an adaptive icon (Android 8+; the launcher picks the mask: circle, squircle...): the square logo is the
  foreground, scaled so its art sits inside the 66 dp safe zone and its background still covers every mask; plus the
  old ic_launcher.png (the logo with its own rounded corners) for older phones.
"""
import json
import os
import re
import sys

APP = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROOT = os.path.dirname(APP)
sys.path.insert(0, APP)

from PySide6.QtCore import QByteArray, QRectF, Qt  # noqa: E402
from PySide6.QtGui import QColor, QGuiApplication, QImage, QPainter  # noqa: E402
from PySide6.QtSvg import QSvgRenderer  # noqa: E402

from p2pstream.tray import logo_svg  # noqa: E402

BG = "#07080F"          # the logo's darkest background colour: iOS fill, Android's adaptive background
RES = os.path.join(ROOT, "mobile", "android", "app", "src", "main", "res")
IOS = os.path.join(ROOT, "mobile", "ios", "Runner", "Assets.xcassets", "AppIcon.appiconset")
DENSITY = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}


def square_svg() -> str:
    """The logo without its rounded corners and its rim: a full square."""
    svg = logo_svg()
    svg = re.sub(r'<rect x="\.75"[^>]*stroke[^>]*/>', "", svg)            # the thin rim
    return re.sub(r'(<rect width="64" height="64") rx="15"', r"\1", svg)


def render(svg: str, size: int, *, art: float = 1.0, fill: str | None = None) -> QImage:
    """`art` = the share of the canvas the 64-unit logo covers (centred)."""
    img = QImage(size, size, QImage.Format_ARGB32_Premultiplied if fill is None else QImage.Format_RGB32)
    img.fill(QColor(fill) if fill else Qt.transparent)
    p = QPainter(img)
    p.setRenderHint(QPainter.Antialiasing)
    p.setRenderHint(QPainter.SmoothPixmapTransform)
    side = size * art
    QSvgRenderer(QByteArray(svg.encode())).render(p, QRectF((size - side) / 2, (size - side) / 2, side, side))
    p.end()
    return img


def ios() -> None:
    sq = square_svg()
    with open(os.path.join(IOS, "Contents.json"), encoding="utf-8") as f:
        images = json.load(f)["images"]
    done = set()
    for im in images:
        name = im.get("filename")
        if not name or name in done:
            continue
        w = float(im["size"].split("x")[0])
        px = round(w * int(im["scale"].rstrip("x")))
        render(sq, px, fill=BG).convertToFormat(QImage.Format_RGB888).save(os.path.join(IOS, name))
        done.add(name)
    print("iOS:", len(done), "icons")


def android() -> None:
    sq, rounded = square_svg(), logo_svg()
    for d, k in DENSITY.items():
        folder = os.path.join(RES, f"mipmap-{d}")
        os.makedirs(folder, exist_ok=True)
        render(rounded, round(48 * k)).save(os.path.join(folder, "ic_launcher.png"))
        # 108 dp layer, 72 dp shown: the square at 74 dp covers any mask and keeps the ring in the safe zone
        render(sq, round(108 * k), art=74 / 108).save(os.path.join(folder, "ic_launcher_foreground.png"))
    anydpi = os.path.join(RES, "mipmap-anydpi-v26")
    os.makedirs(anydpi, exist_ok=True)
    with open(os.path.join(anydpi, "ic_launcher.xml"), "w", encoding="utf-8") as f:
        f.write('<?xml version="1.0" encoding="utf-8"?>\n'
                '<!-- Written by app/tools/make_mobile_icons.py from the PC app\'s logo.svg -->\n'
                '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
                '    <background android:drawable="@color/ic_launcher_background"/>\n'
                '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
                '</adaptive-icon>\n')
    with open(os.path.join(RES, "values", "ic_launcher_background.xml"), "w", encoding="utf-8") as f:
        f.write('<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
                f'    <color name="ic_launcher_background">{BG}</color>\n</resources>\n')
    print("Android:", len(DENSITY), "densities + adaptive icon")


if __name__ == "__main__":
    app = QGuiApplication(sys.argv)
    ios()
    android()
