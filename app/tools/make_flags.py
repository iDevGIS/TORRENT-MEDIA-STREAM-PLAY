"""Makes the country flags the Peers page shows next to each peer: p2pstream/qml/flags/<code>.png.

Windows draws no flag emoji (a flag comes out as two letters), so the app carries its own: small PNGs rendered here
from flag-icons (https://github.com/lipis/flag-icons, MIT; its LICENSE is copied next to them). The app needs no SVG
support for them, and each one is a few hundred bytes.

Download the package into a folder of its own first (it is data from the web: read, never run):
  https://registry.npmjs.org/flag-icons/-/flag-icons-<version>.tgz   (unpack it: package/flags/4x3/*.svg)
then:  python -I tools/make_flags.py <that package folder>
"""
from __future__ import annotations

import os
import shutil
import sys

from PySide6.QtCore import QRectF, Qt
from PySide6.QtGui import QGuiApplication, QImage, QPainter, QPainterPath
from PySide6.QtSvg import QSvgRenderer

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "p2pstream", "qml", "flags")
W, H = 48, 36           # 4:3; shown at 20 x 15, so sharp up to 240 % display scaling
RADIUS = 4


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    src = os.path.join(sys.argv[1], "flags", "4x3")
    app = QGuiApplication(sys.argv[:1])                     # noqa: F841 (QPainter on a QImage wants an app)
    os.makedirs(OUT, exist_ok=True)
    for old in os.listdir(OUT):
        if old.endswith(".png"):
            os.remove(os.path.join(OUT, old))
    done = 0
    for name in sorted(os.listdir(src)):
        code, ext = os.path.splitext(name)
        if ext != ".svg" or len(code) != 2 or code == "xx":   # countries only (no gb-eng, eu-style groups, "xx")
            continue
        r = QSvgRenderer(os.path.join(src, name))
        if not r.isValid():
            print("skipped", name)
            continue
        img = QImage(W, H, QImage.Format.Format_ARGB32_Premultiplied)
        img.fill(Qt.GlobalColor.transparent)
        p = QPainter(img)
        p.setRenderHints(QPainter.RenderHint.Antialiasing | QPainter.RenderHint.SmoothPixmapTransform)
        clip = QPainterPath()
        clip.addRoundedRect(QRectF(0, 0, W, H), RADIUS, RADIUS)
        p.setClipPath(clip)
        r.render(p, QRectF(0, 0, W, H))
        p.end()
        img.save(os.path.join(OUT, code.upper() + ".png"), "PNG", 0)
        done += 1
    shutil.copyfile(os.path.join(sys.argv[1], "LICENSE"), os.path.join(OUT, "LICENSE.flag-icons.txt"))
    size = sum(os.path.getsize(os.path.join(OUT, f)) for f in os.listdir(OUT))
    print(f"{done} flags, {size // 1024} KB in {os.path.normpath(OUT)}")


if __name__ == "__main__":
    main()
