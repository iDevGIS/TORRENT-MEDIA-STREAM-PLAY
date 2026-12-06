"""
One running app per profile. A second start (a Start menu click, a double-clicked .torrent, a magnet link
opened by the browser) hands its arguments to the app that is already running and exits, so two libtorrent
sessions never share one library and one port.

The name is per data folder, so a throwaway P2PSTREAM_PROFILE runs next to the real app. On Windows the
app also holds a named mutex, which the installer checks (AppMutex) before it updates or removes files.
"""
from __future__ import annotations

import hashlib
import os
import sys

from PySide6.QtCore import QObject, Signal
from PySide6.QtNetwork import QLocalServer, QLocalSocket

MUTEX_NAME = "TORRENT-MEDIA-STREAM-PLAY"     # keep in step with AppMutex in installer.iss
_mutex = None


def server_name(data_dir: str) -> str:
    key = os.path.normcase(os.path.abspath(data_dir)).encode("utf-8")
    return "p2pstream-" + hashlib.sha1(key).hexdigest()[:16]


def hand_over(name: str, args: list[str]) -> bool:
    """Send args to a running app. False when none is running."""
    sock = QLocalSocket()
    sock.connectToServer(name)
    if not sock.waitForConnected(1000):
        return False
    sock.write(("\n".join(args) + "\n").encode("utf-8"))
    sock.flush()
    sock.waitForBytesWritten(2000)
    sock.disconnectFromServer()
    if sock.state() != QLocalSocket.UnconnectedState:
        sock.waitForDisconnected(1000)
    return True


def hold_mutex() -> None:
    global _mutex
    if sys.platform == "win32" and _mutex is None:
        import ctypes
        _mutex = ctypes.windll.kernel32.CreateMutexW(None, False, MUTEX_NAME)


def release_mutex() -> None:
    """Let go of the mutex before this process ends (an update's Setup checks it)."""
    global _mutex
    if sys.platform == "win32" and _mutex is not None:
        import ctypes
        ctypes.windll.kernel32.CloseHandle(_mutex)
        _mutex = None


class Listener(QObject):
    """Receives what later starts hand over: a list of arguments (empty = just show the window)."""
    received = Signal(list)

    def __init__(self, name: str, parent=None):
        super().__init__(parent)
        self.server = QLocalServer(self)
        self.server.setSocketOptions(QLocalServer.UserAccessOption)
        if not self.server.listen(name):
            QLocalServer.removeServer(name)       # a stale socket left by a crash (macOS/Linux)
            self.server.listen(name)
        self.server.newConnection.connect(self._accept)
        self._open: dict = {}

    def _accept(self):
        while self.server.hasPendingConnections():
            sock = self.server.nextPendingConnection()
            buf = bytearray()
            self._open[id(sock)] = (sock, buf)
            sock.readyRead.connect(lambda s=sock, b=buf: b.extend(bytes(s.readAll())))
            sock.disconnected.connect(lambda s=sock: self._done(s))

    def _done(self, sock):
        _, buf = self._open.pop(id(sock), (None, bytearray()))
        buf.extend(bytes(sock.readAll()))
        sock.deleteLater()
        self.received.emit([a for a in buf.decode("utf-8", "replace").splitlines() if a.strip()])
