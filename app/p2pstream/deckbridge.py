"""TMSP Deck in the app: runs deck.server for the phones and gives QML the Phones page (context property `deck`).

The server only listens while it has a reason to: a phone is paired, or the Pair dialog is open. Someone who never
pairs a phone never has the port open. Roles are set here only (PhonesPage.qml), never by a phone.
"""
from __future__ import annotations

import concurrent.futures
import hashlib
import logging
import os
import tempfile
import time

from PySide6.QtCore import Property, QObject, Qt, QThread, QTimer, Signal, Slot

from . import BUILD, __version__
from .cast.net import local_ipv4s
from .deck.host import LibraryHost
from .deck.phones import PhoneBook
from .deck.server import DeckServer, clean_look, clean_name, local_name
from .deck.session import Info

log = logging.getLogger("p2pstream.deck")
GUI_WAIT = 10.0


class _Gui(QObject):
    """Runs a function on the GUI thread for the deck server's worker threads, and waits for its result."""
    call = Signal(object)

    def __init__(self):
        super().__init__()
        self.call.connect(self._run, Qt.QueuedConnection)

    @Slot(object)
    def _run(self, job):
        fn, fut = job
        if fut.set_running_or_notify_cancel():
            try:
                fut.set_result(fn())
            except BaseException as e:          # Refused and friends go back to the caller's thread
                fut.set_exception(e)

    def __call__(self, fn):
        if QThread.currentThread() is self.thread():
            return fn()                         # already on the GUI thread (quitting: stop_all)
        fut = concurrent.futures.Future()
        self.call.emit((fn, fut))
        return fut.result(GUI_WAIT)


class DeckBridge(QObject):
    phonesChanged = Signal()
    pairingChanged = Signal()
    paired = Signal(str)                 # a phone just paired (its id): the dialog closes and says so
    nameChanged = Signal()

    def __init__(self, library, data_dir: str, parent=None):
        super().__init__(parent)
        self.lib = library
        self.book = PhoneBook(f"{data_dir}/deck")
        self._gui = _Gui()
        # a phone's transcoded segments (deck/hls.py): a temp folder per data folder (a demo profile beside the app)
        work = os.path.join(tempfile.gettempdir(),
                            "p2pstream-hls-" + hashlib.sha1(os.path.abspath(data_dir).encode()).hexdigest()[:8])
        self.host = LibraryHost(library, self.book, self._gui, work_dir=work)
        self.server: DeckServer | None = None
        self._pair_uri = ""
        self._pair_qr = ""
        self._pair_code = ""
        self._pair_until = 0.0
        self._pair_err = ""
        self._just_paired = ""
        self._traffic: dict[str, dict] = {}
        self._changed = False
        self._timer = QTimer(self)        # online / now-watching and the code's countdown; cheap
        self._timer.setInterval(1000)
        self._timer.timeout.connect(self._tick)
        self._timer.start()
        if self.book.phones():
            self._ensure_server()

    # -- server -------------------------------------------------------------------------------------------------------
    def _ensure_server(self) -> bool:
        if self.server is not None and self.server.port:
            return True
        self.server = DeckServer(self.book, Info(self._shown_name(), __version__, BUILD,
                                                    {"look": clean_look(self.book.pc_look)}), self.host,
                                 on_change=self._mark_changed)
        if not self.server.start():
            log.warning("deck: could not listen: %s", self.server.error)
            self.server = None
            return False
        return True

    def _mark_changed(self):          # server thread
        self._changed = True

    def _tick(self):
        if self.server is not None and self.server.offer is not None and self.server.offer.used:
            # the code was used: who paired is the newest phone
            phones = self.book.phones()
            newest = max(phones, key=lambda p: p["paired"]) if phones else None
            self.server.cancel_offer()
            self._pair_uri = self._pair_qr = self._pair_code = ""
            self.pairingChanged.emit()
            if newest:
                self._just_paired = newest["id"]
                self.paired.emit(newest["id"])
        elif self._pair_uri and time.time() > self._pair_until:
            self.startPairing()               # a new code every 5 minutes while the dialog is open
        if self._pair_uri:
            self.pairingChanged.emit()        # the countdown
        self._changed = False
        self._traffic = self.host.traffic()
        self.phonesChanged.emit()

    def stop(self) -> None:
        self._timer.stop()
        if self.server is not None:
            self.host.stop_all()
            self.server.stop()
            self.server = None

    # -- QML ----------------------------------------------------------------------------------------------------------
    @Property("QVariantList", notify=phonesChanged)
    def phones(self):
        online = self.server.online() if self.server is not None else set()
        watching = self.host.watching()
        out = []
        for p in self.book.phones():
            p = dict(p)
            p["online"] = p["id"] in online
            p["watching"] = watching.get(p["id"], "")
            tr = self._traffic.get(p["id"]) if p["watching"] else None
            p["rate"] = tr["rate"] if tr else 0           # bytes/s to the phone now
            p["sent"] = tr["sent"] if tr else 0
            p["videoDone"] = tr["progress"] if tr else 0.0
            p["videoDown"] = tr["down"] if tr else 0
            p["isNew"] = p["id"] == self._just_paired
            out.append(p)
        return out

    @Property(str, notify=pairingChanged)
    def pairQr(self):
        return self._pair_qr

    @Property(str, notify=pairingChanged)
    def pairCode(self):
        return self._pair_code

    @Property(int, notify=pairingChanged)
    def pairSecondsLeft(self):
        return max(0, int(self._pair_until - time.time())) if self._pair_uri else 0

    @Property(str, notify=pairingChanged)
    def pairError(self):
        return self._pair_err

    # -- this PC's name on phones (a "channel name"; "" = the computer's name) -------------------------------------------
    def _shown_name(self) -> str:
        return self.book.pc_name or local_name()

    @Property(str, notify=nameChanged)
    def pcName(self):
        return self._shown_name()

    @Property(bool, notify=nameChanged)
    def pcNameSet(self):
        return bool(self.book.pc_name)

    @Property(str, constant=True)
    def computerName(self):
        return local_name()

    @Slot(str, result=str)
    def setPcName(self, text: str) -> str:
        """Name this PC for phones; empty (or the computer's own name) goes back to the computer's name."""
        name = clean_name(text)
        self.book.pc_name = "" if name == local_name() else name
        shown = self._shown_name()
        if self.server is not None:
            self.server.set_name(shown)
        if self._pair_uri:
            self.startPairing()               # the QR carries the name too
        self.nameChanged.emit()
        return shown

    @Property(str, notify=nameChanged)
    def pcIcon(self):
        return clean_look(self.book.pc_look)["icon"]

    @Property(str, notify=nameChanged)
    def pcColor(self):
        return clean_look(self.book.pc_look)["color"]

    @Slot(str, str)
    def setPcLook(self, icon: str, color: str) -> None:
        """This PC's picture and colour on phones (PcLookCard): saved, and sent to every phone connected now."""
        look = clean_look({"icon": icon, "color": color})
        self.book.pc_look = look
        if self.server is not None:
            self.server.set_look(look)
        self.nameChanged.emit()

    @Property(str, constant=True)
    def appVersion(self):
        return f"{__version__} ({BUILD})"

    @Slot()
    def startPairing(self):
        """The Pair dialog opened (or its code ran out): a new one-use code, as a QR."""
        if not self._ensure_server():
            self._pair_uri = self._pair_qr = self._pair_code = ""
            self._pair_err = "listen"                 # the port is taken and no other would open
            self.pairingChanged.emit()
            return
        self._pair_err = ""
        import segno
        offer = self.server.new_offer()
        hosts = local_ipv4s()
        self._pair_uri = self.server.pair_uri(offer, hosts)
        self._pair_code = offer.code
        self._pair_until = offer.expires
        self._pair_qr = segno.make(self._pair_uri, error="m").svg_data_uri(dark="#10131A", light=None, scale=8, border=0)
        self.pairingChanged.emit()

    @Slot()
    def stopPairing(self):
        if self.server is not None:
            self.server.cancel_offer()
        self._pair_uri = self._pair_qr = self._pair_code = ""
        self._pair_until = 0.0
        self._pair_err = ""
        self.pairingChanged.emit()
        if self.server is not None and not self.book.phones():
            self.stop_server()

    def stop_server(self):
        if self.server is not None:
            self.server.stop()
            self.server = None

    @Slot(str, str, result=bool)
    def setRole(self, device: str, role: str) -> bool:
        ok = self.server.set_role(device, role) if self.server is not None else self.book.set_role(device, role)
        self.phonesChanged.emit()
        return ok

    @Slot(str)
    def disconnect(self, device: str):
        if self.server is not None:
            self.server.disconnect(device)

    @Slot(str, int)
    def block(self, device: str, minutes: int):
        """Turns the phone away for `minutes`, or until unblocked when 0 (the Phones page's Block menu)."""
        seconds = minutes * 60 if minutes > 0 else None
        if self.server is not None:
            self.server.block(device, seconds)
        else:
            self.book.block(device, seconds)
        self.phonesChanged.emit()

    @Slot(str)
    def unblock(self, device: str):
        if self.server is not None:
            self.server.unblock(device)
        else:
            self.book.unblock(device)
        self.phonesChanged.emit()

    @Slot(str)
    def unpair(self, device: str):
        if self.server is not None:
            self.server.unpair(device)
        else:
            self.book.remove(device)
        if self._just_paired == device:
            self._just_paired = ""
        self.phonesChanged.emit()
        if not self.book.phones() and not self._pair_uri:
            self.stop_server()
