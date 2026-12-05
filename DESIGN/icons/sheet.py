import os
import sys

sys.path.insert(0, os.path.dirname(__file__))
from PySide6.QtCore import QByteArray, QRectF  # noqa: E402
from PySide6.QtGui import QColor, QFont, QGuiApplication, QImage, QPainter  # noqa: E402
from PySide6.QtSvg import QSvgRenderer  # noqa: E402

import icons  # noqa: E402

app = QGuiApplication(sys.argv)
out = sys.argv[1]
sizes = [192, 64, 32, 24, 16]
rowh = 230
W = 40 + sum(s + 28 for s in sizes) + 30
img = QImage(W * 2, rowh * len(getattr(icons, sys.argv[2].upper()) if len(sys.argv) > 2 else icons.CONCEPTS) + 20, QImage.Format_ARGB32)
img.fill(QColor("#F3F4F8"))
p = QPainter(img)
p.setRenderHint(QPainter.Antialiasing)
p.fillRect(W, 0, W, img.height(), QColor("#16181F"))
ROWS = getattr(icons, sys.argv[2].upper()) if len(sys.argv) > 2 else icons.CONCEPTS
for i, (key, name, _, fn) in enumerate(ROWS):
    r = QSvgRenderer(QByteArray(icons.svg(fn).encode()))
    y = 20 + i * rowh
    for half in range(2):
        x = half * W + 20
        p.setPen(QColor("#888"))
        p.setFont(QFont("Segoe UI", 11, QFont.Bold))
        p.drawText(x, y + 12, name)
        x += 20
        for s in sizes:
            r.render(p, QRectF(x, y + 24 + (192 - s) / 2, s, s))
            x += s + 28
p.end()
img.save(out)
for key, _, _, fn in (getattr(icons, sys.argv[2].upper()) if len(sys.argv) > 2 else icons.CONCEPTS):
    open(os.path.join(os.path.dirname(out), key + ".svg"), "w", encoding="utf-8").write(icons.svg(fn))
print("ok")
