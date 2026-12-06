"""System tray: the app keeps sharing lessons after the window is closed."""
from __future__ import annotations

import os

from . import DISPLAY_NAME

from PySide6.QtCore import QByteArray, QCoreApplication, QMetaObject, QObject, Qt, QTimer, Q_ARG
from PySide6.QtGui import QAction, QCursor, QGuiApplication, QIcon, QPainter, QPixmap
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
    def __init__(self, backend, show_window, window=None, parent=None):
        super().__init__(parent)
        self.backend = backend
        self.show_window = show_window
        self.window = window          # Main.qml's window: opens the left-click panel and its dialogs
        self._click = QTimer(self)    # a single click opens the panel, a double click the window
        self._click.setSingleShot(True)
        self._click.timeout.connect(self.show_panel)
        self.icon = QSystemTrayIcon(logo_icon(), self)
        self.menu = QMenu()
        self._hint_shown = False
        self._message = ""            # what the last balloon was about: a click on "update" opens its dialog
        self.icon.messageClicked.connect(self._message_clicked)
        if window is None:            # no QML window: the plain native menu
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
        """The right-click menu (design board 03b), with what the app can do from here."""
        tr = lambda text: QCoreApplication.translate("Tray", text)
        self.menu.clear()
        self.status = QAction("", self.menu)
        self.status.setEnabled(False)
        self.a_open = QAction(tr("Open %1").replace("%1", DISPLAY_NAME), self.menu)
        f = self.a_open.font()
        f.setBold(True)
        self.a_open.setFont(f)
        self.a_open.triggered.connect(self.show_window)
        self.a_continue = QAction("", self.menu)
        self.a_continue.triggered.connect(self._continue)
        self.a_file = QAction(tr("Open a video…"), self.menu)
        self.a_file.triggered.connect(lambda: self._in_window("openTorrentFile"))
        self.a_clip = QAction(tr("Open magnet link from clipboard"), self.menu)
        self.a_clip.triggered.connect(lambda: self._in_window("openFromClipboard"))
        self.a_pause = QAction(tr("Share videos with peers"), self.menu)
        self.a_pause.setCheckable(True)
        self.a_pause.setChecked(not self.backend.allPaused)
        self.a_pause.toggled.connect(lambda on: self.backend.setAllPaused(not on))
        self.a_storage = QAction(tr("Storage…"), self.menu)
        self.a_storage.triggered.connect(lambda: self._in_window("openStorage"))
        self.a_downloads = QAction(tr("Open downloads folder"), self.menu)
        self.a_downloads.triggered.connect(self.backend.openDownloads)
        self.a_quit = QAction(tr("Quit %1").replace("%1", DISPLAY_NAME), self.menu)
        self.a_quit.triggered.connect(self.backend.requestQuit)
        for a in (self.status, None, self.a_open, self.a_continue, self.a_file, self.a_clip, None,
                  self.a_pause, self.a_storage, self.a_downloads, None, self.a_quit):
            if a is None:
                self.menu.addSeparator()
            else:
                self.menu.addAction(a)
        self._update()

    def _last(self):
        """The video opened most recently (the library's "Continue watching")."""
        return next((l for l in self.backend.lessons if l.get("last_opened", 0) > 0), None)

    def _continue(self):
        last = self._last()
        if last is not None:
            self.show_window()
            self.backend.play(last["id"])

    def _in_window(self, method: str):
        self.show_window()
        if self.window is not None:
            QMetaObject.invokeMethod(self.window, method)

    def show_panel(self):
        """The left-click panel, next to the tray icon (above it with the taskbar at the bottom)."""
        if self.window is None:
            self.show_window()
            return
        g = self.icon.geometry()
        screen = QGuiApplication.screenAt(g.center()) if g.isValid() else None
        screen = screen or QGuiApplication.primaryScreen()
        a = screen.availableGeometry()
        if not g.isValid():           # no icon position: the corner of the taskbar
            g = a.adjusted(a.width() - 40, a.height() - 2, 0, 0)
        icon = {"x": g.x(), "y": g.y(), "width": g.width(), "height": g.height()}
        area = {"x": a.x(), "y": a.y(), "width": a.width(), "height": a.height()}
        QMetaObject.invokeMethod(self.window, "showTrayPanel", Q_ARG("QVariant", icon), Q_ARG("QVariant", area))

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
        if self.a_pause.isChecked() == self.backend.allPaused:
            self.a_pause.blockSignals(True)
            self.a_pause.setChecked(not self.backend.allPaused)
            self.a_pause.blockSignals(False)
        last = self._last()
        self.a_continue.setVisible(last is not None)
        if last is not None:
            name = last.get("name", "")
            name = name if len(name) <= 40 else name[:39] + "…"
            self.a_continue.setText(QCoreApplication.translate("Tray", "Continue: %1 · %2%").replace("%1", name)
                                    .replace("%2", str(int(last.get("progress", 0) * 100))))

    def _activated(self, reason):
        if reason == QSystemTrayIcon.Trigger:
            self._click.start(QGuiApplication.styleHints().mouseDoubleClickInterval())
        elif reason == QSystemTrayIcon.DoubleClick:
            self._click.stop()
            self.show_window()
        elif reason == QSystemTrayIcon.Context:
            self._click.stop()
            self.show_menu()

    def _area(self, point):
        screen = QGuiApplication.screenAt(point) or QGuiApplication.primaryScreen()
        a = screen.availableGeometry()
        return {"x": a.x(), "y": a.y(), "width": a.width(), "height": a.height()}

    def show_menu(self, pos=None):
        """The right-click menu, drawn like design board 03b (TrayMenu.qml), at the mouse."""
        if self.window is None:
            return
        p = pos or QCursor.pos()
        QMetaObject.invokeMethod(self.window, "showTrayMenu", Q_ARG("QVariant", {"x": p.x(), "y": p.y()}),
                                 Q_ARG("QVariant", self._area(p)))

    def _finished(self, name: str):
        self._message = ""
        self.icon.showMessage(QCoreApplication.translate("Tray","Video downloaded"),
                              QCoreApplication.translate("Tray","%1 is ready. Sharing it with others.").replace("%1", name),
                              QSystemTrayIcon.Information, 5000)

    def update_found(self, version: str):
        self._message = "update"
        self.icon.showMessage(QCoreApplication.translate("Tray", "Update available"),
                              QCoreApplication.translate("Tray", "Version %1 is ready. Click to see what’s new.")
                              .replace("%1", version), QSystemTrayIcon.Information, 8000)

    def _message_clicked(self):
        if self._message == "update" and self.window is not None:
            self._in_window("openUpdates")

    def window_hidden(self):
        """First time the window closes into the tray, say so."""
        if self._hint_shown:
            return
        self._hint_shown = True
        self._message = ""
        self.icon.showMessage(DISPLAY_NAME, QCoreApplication.translate("Tray","Still sharing videos in the background. "
                                            "Right-click this icon to quit."),
                              QSystemTrayIcon.Information, 6000)


def _kb(n: int) -> str:
    if n >= 1024 * 1024:
        return f"{n / 1024 / 1024:.1f} MB"
    return f"{n / 1024:.0f} KB"
