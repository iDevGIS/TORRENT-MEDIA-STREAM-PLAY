"""Makes the program marks the Peers page shows for each peer's program: p2pstream/qml/clients/<family>.png.

The open-source programs get their own icon, taken from their own repository, under its license (all GPL, like this
app; each license is copied next to the PNGs and listed in clients/README.md):
  qbit          qbittorrent/qBittorrent   dist/unix/menuicons/scalable/apps/qbittorrent.svg   GPLv3+ (binary assets)
  transmission  transmission/transmission icons/hicolor_apps_scalable_transmission.svg       GPLv2 / GPLv3
  deluge        deluge-torrent/deluge     deluge/ui/data/icons/hicolor/scalable/apps/deluge.svg GPLv3
  biglybt       BiglySoftware/BiglyBT     assets/linux/biglybt.svg                            GPLv2
µTorrent / BitTorrent are closed programs with a trademarked logo, and rTorrent has none: they get marks drawn here
(a letter on a coin in the program's map colour), never a copy of anyone's logo. So does "other".

Download the SVGs and licenses into a folder of their own first (data from the web: read, never run), named
qbit.svg, qbit.COPYING, transmission.svg, transmission.COPYING, deluge.svg, deluge.LICENSE, biglybt.svg,
biglybt.LICENSE; then:  python -I tools/make_client_logos.py <that folder>
"""
from __future__ import annotations

import os
import shutil
import sys

from PySide6.QtCore import QPointF, QRectF, Qt
from PySide6.QtGui import (QColor, QFont, QGuiApplication, QImage, QLinearGradient, QPainter, QPainterPath, QPen,
                           QRadialGradient)
from PySide6.QtSvg import QSvgRenderer

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "p2pstream", "qml", "clients")
S = 64                  # shown at 12-18 px inside a tile: sharp past 300 % display scaling

LOGOS = {"qbit": "COPYING", "transmission": "COPYING", "deluge": "LICENSE", "biglybt": "LICENSE"}
# drawn marks: glyph, top colour, bottom colour (the map colours of PeersPage.familyColor, lit and shaded)
MARKS = {
    "utorrent": ("µ", "#FFD77A", "#E89A1C"),
    "rtorrent": ("rT", "#8BF0BE", "#22A86A"),
    "other": ("?", "#E4E7EE", "#8C93A3"),
}


def painter(img: QImage) -> QPainter:
    p = QPainter(img)
    p.setRenderHints(QPainter.RenderHint.Antialiasing | QPainter.RenderHint.SmoothPixmapTransform
                     | QPainter.RenderHint.TextAntialiasing)
    return p


def logo(svg: str) -> QImage:
    r = QSvgRenderer(svg)
    if not r.isValid():
        raise SystemExit("not an SVG: " + svg)
    vb = r.viewBoxF()
    k = min(S / vb.width(), S / vb.height())
    w, h = vb.width() * k, vb.height() * k
    img = QImage(S, S, QImage.Format.Format_ARGB32_Premultiplied)
    img.fill(Qt.GlobalColor.transparent)
    p = painter(img)
    r.render(p, QRectF((S - w) / 2, (S - h) / 2, w, h))
    p.end()
    return img


def mark(glyph: str, top: str, bottom: str) -> QImage:
    img = QImage(S, S, QImage.Format.Format_ARGB32_Premultiplied)
    img.fill(Qt.GlobalColor.transparent)
    p = painter(img)
    m = 2
    g = QLinearGradient(0, m, 0, S - m)
    g.setColorAt(0, QColor(top)); g.setColorAt(1, QColor(bottom))
    p.setPen(QPen(QColor(0, 0, 0, 60), 2))
    p.setBrush(g)
    p.drawEllipse(QRectF(m, m, S - 2 * m, S - 2 * m))
    shine = QRadialGradient(QPointF(S * 0.38, S * 0.25), S * 0.5)
    shine.setColorAt(0, QColor(255, 255, 255, 110)); shine.setColorAt(1, QColor(255, 255, 255, 0))
    p.setPen(Qt.PenStyle.NoPen); p.setBrush(shine)
    p.drawEllipse(QRectF(m, m, S - 2 * m, S - 2 * m))
    f = QFont("Segoe UI", 1)
    f.setPixelSize(int(S * (0.66 if len(glyph) == 1 else 0.5)))
    f.setWeight(QFont.Weight.Black if len(glyph) > 1 else QFont.Weight.Bold)
    path = QPainterPath()
    path.addText(0, 0, f, glyph)
    b = path.boundingRect()
    path.translate(S / 2 - b.center().x(), S / 2 - b.center().y())
    p.setBrush(QColor("#141826"))
    p.drawPath(path)
    p.end()
    return img


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    src = sys.argv[1]
    app = QGuiApplication(sys.argv[:1])                     # noqa: F841 (QPainter and fonts want an app)
    os.makedirs(OUT, exist_ok=True)
    for name, lic in LOGOS.items():
        logo(os.path.join(src, name + ".svg")).save(os.path.join(OUT, name + ".png"), "PNG", 0)
        shutil.copyfile(os.path.join(src, f"{name}.{lic}"), os.path.join(OUT, f"LICENSE.{name}.txt"))
    for name, (glyph, top, bottom) in MARKS.items():
        mark(glyph, top, bottom).save(os.path.join(OUT, name + ".png"), "PNG", 0)
    size = sum(os.path.getsize(os.path.join(OUT, f)) for f in os.listdir(OUT) if f.endswith(".png"))
    print(f"{len(LOGOS) + len(MARKS)} marks, {size // 1024} KB in {os.path.normpath(OUT)}")


if __name__ == "__main__":
    main()
