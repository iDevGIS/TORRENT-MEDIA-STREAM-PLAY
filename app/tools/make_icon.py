"""Render the app logo to assets/p2pstream.ico (Windows) and assets/p2pstream.png (256 px)."""
import os
import sys

APP = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, APP)

from PIL import Image  # noqa: E402
from PySide6.QtGui import QGuiApplication  # noqa: E402

from p2pstream.tray import logo_icon  # noqa: E402

app = QGuiApplication(sys.argv)
out = os.path.join(APP, "assets")
os.makedirs(out, exist_ok=True)
png = os.path.join(out, "p2pstream.png")
logo_icon().pixmap(256, 256).save(png)
Image.open(png).save(os.path.join(out, "p2pstream.ico"),
                     sizes=[(16, 16), (20, 20), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
print("wrote", out)
