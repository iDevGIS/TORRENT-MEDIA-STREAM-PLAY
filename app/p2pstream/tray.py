"""System tray: the app keeps sharing lessons after the window is closed."""
from __future__ import annotations

import os

from . import DISPLAY_NAME

from PySide6.QtCore import QByteArray, QCoreApplication, QObject, Qt
from PySide6.QtGui import QAction, QIcon, QPainter, QPixmap
from PySide6.QtSvg import QSvgRenderer
from PySide6.QtWidgets import QMenu, QSystemTrayIcon

# The logo ("Glass play = mesh", violet, DESIGN board 06d): a ring of arriving pieces around a raised glass play button whose corners are three peers
# (frosted glass, lit from the top). One file, also shown by the QML (qml/logo.svg).
# Source and size checks: DESIGN/icons/icons.py (orbit_glass_color("violet")).
LOGO_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "qml", "logo.svg")


def logo_svg() -> str:
    with open(LOGO_PATH, encoding="utf-8") as f:
        return f.read()


def logo_icon() -> QIcon:
    """App icon at every size Windows asks for."""
    renderer = QSvgRenderer(QByteArray(logo_svg().encode()))
    icon = QIcon()
    for size in (16, 20, 24, 32, 48, 64, 128, 256):
        pm = QPixmap(size, size)
        pm.fill(Qt.transparent)
        p = QPainter(pm)
        p.setRenderHint(QPainter.Antialiasing)
        renderer.render(p)
        p.end()
        icon.addPixmap(pm)
    return icon


class Tray(QObject):
    def __init__(self, backend, show_window, parent=None):
        super().__init__(parent)
        self.backend = backend
        self.show_window = show_window
        self.icon = QSystemTrayIcon(logo_icon(), self)
        self.menu = QMenu()
        self._hint_shown = False
        self.icon.setContextMenu(self.menu)
        self.icon.activated.connect(self._activated)
        self.build()
        backend.langChanged.connect(self.build)
        backend.totalsChanged.connect(self._update)
        backend.lessonFinished.connect(self._finished)
        self.icon.show()

    @staticmethod
    def available() -> bool:
        return QSystemTrayIcon.isSystemTrayAvailable()

    def build(self):
        self.menu.clear()
        self.a_open = QAction(QCoreApplication.translate("Tray","Open %1").replace("%1", DISPLAY_NAME), self.menu)
        self.a_open.triggered.connect(self.show_window)
        self.a_downloads = QAction(QCoreApplication.translate("Tray","Open downloads folder"), self.menu)
        self.a_downloads.triggered.connect(self.backend.openDownloads)
        self.a_pause = QAction(QCoreApplication.translate("Tray","Pause all sharing"), self.menu)
        self.a_pause.setCheckable(True)
        self.a_pause.setChecked(self.backend.allPaused)
        self.a_pause.toggled.connect(self.backend.setAllPaused)
        self.a_quit = QAction(QCoreApplication.translate("Tray","Quit %1").replace("%1", DISPLAY_NAME), self.menu)
        self.a_quit.triggered.connect(self.backend.requestQuit)
        self.status = QAction("", self.menu)
        self.status.setEnabled(False)
        for a in (self.status, None, self.a_open, self.a_downloads, None, self.a_pause, None, self.a_quit):
            if a is None:
                self.menu.addSeparator()
            else:
                self.menu.addAction(a)
        self._update()

    def _update(self):
        t = self.backend.totals
        down, up, peers = t.get("down", 0), t.get("up", 0), t.get("peers", 0)
        if self.backend.allPaused:
            line = QCoreApplication.translate("Tray","Sharing paused")
        else:
            line = QCoreApplication.translate("Tray","↓ %1/s · ↑ %2/s · %3 peers").replace("%1", _kb(down)).replace("%2", _kb(up)).replace(
                "%3", str(peers))
        self.status.setText(line)
        self.icon.setToolTip(DISPLAY_NAME + "\n" + line)
        if self.a_pause.isChecked() != self.backend.allPaused:
            self.a_pause.blockSignals(True)
            self.a_pause.setChecked(self.backend.allPaused)
            self.a_pause.blockSignals(False)

    def _activated(self, reason):
        if reason in (QSystemTrayIcon.Trigger, QSystemTrayIcon.DoubleClick):
            self.show_window()

    def _finished(self, name: str):
        self.icon.showMessage(QCoreApplication.translate("Tray","Video downloaded"),
                              QCoreApplication.translate("Tray","%1 is ready. Sharing it with others.").replace("%1", name),
                              QSystemTrayIcon.Information, 5000)

    def window_hidden(self):
        """First time the window closes into the tray, say so."""
        if self._hint_shown:
            return
        self._hint_shown = True
        self.icon.showMessage(DISPLAY_NAME, QCoreApplication.translate("Tray","Still sharing videos in the background. "
                                            "Right-click this icon to quit."),
                              QSystemTrayIcon.Information, 6000)


def _kb(n: int) -> str:
    if n >= 1024 * 1024:
        return f"{n / 1024 / 1024:.1f} MB"
    return f"{n / 1024:.0f} KB"
