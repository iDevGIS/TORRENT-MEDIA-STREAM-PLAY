"""TMSP Deck in the app: runs deck.server for the phones and gives QML the Phones page (context property `deck`).

The server only listens while it has a reason to: a phone is paired, or the Pair dialog is open. Someone who never
pairs a phone never has the port open. Roles are set here only (PhonesPage.qml), never by a phone.

**Reach from anywhere** (deck/relay.py, `PhoneBook.remote`, on by default): while the server runs, this PC also keeps
a connection to the relay, so paired phones reach it from outside the home and the Pair dialog can give a link to
send a friend. A phone pairing that way waits in the dialog until the owner allows it (`asking`, `answerPairing`).
"""
from __future__ import annotations

import concurrent.futures
import hashlib
import logging
import os
import tempfile
import threading
import time

from PySide6.QtCore import Property, QObject, Qt, QThread, QTimer, Signal, Slot
from PySide6.QtGui import QGuiApplication

from . import BUILD, __version__, playlists
from .cast.net import lan_ipv4s
from .deck import relay
from .deck import links as links_mod
from .deck.host import LibraryHost
from .deck.phones import PhoneBook
from .deck.server import DeckServer, clean_look, clean_name, local_name
from .deck.session import Info

log = logging.getLogger("p2pstream.deck")
GUI_WAIT = 10.0
MOVING = -2          # live.Room.episode while the room waits for the player to open another video (liveMove)


class _Gui(QObject):
    """Runs a function on the GUI thread for the deck server's worker threads, and waits for its result."""
    call = Signal(object)

    def __init__(self):
        super().__init__()
        self.call.connect(self._run, Qt.QueuedConnection)
        self._lock = threading.Lock()
        self._waiting: set = set()
        self._closed = False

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
        with self._lock:
            if self._closed:
                raise RuntimeError("the app is quitting")
            self._waiting.add(fut)
        try:
            self.call.emit((fn, fut))
            return fut.result(GUI_WAIT)
        finally:
            with self._lock:
                self._waiting.discard(fut)

    def close(self):
        """The app is quitting: the GUI thread will run nothing more, so nobody waits for it. A worker thread left
        waiting its 10 s kept the process alive after "Restart to update" had started Setup, which found the app
        still running, could not close it and gave up (1.29.0 -> 1.31.0, with a phone connected)."""
        with self._lock:
            self._closed = True
            waiting, self._waiting = list(self._waiting), set()
        for fut in waiting:
            fut.cancel()


class DeckBridge(QObject):
    phonesChanged = Signal()
    pairingChanged = Signal()
    paired = Signal(str)                 # a phone just paired (its id): the dialog closes and says so
    nameChanged = Signal()
    linksChanged = Signal()
    liveChanged = Signal()
    liveEnded = Signal("QVariantMap")    # the end screen's numbers
    liveFailed = Signal(str)             # the room could not open: not_found / not_ready / failed
    liveWanted = Signal(str)             # Go live on a video, asked from its menu or the player: Main starts the room

    def __init__(self, library, data_dir: str, parent=None):
        super().__init__(parent)
        self.lib = library
        self.book = PhoneBook(f"{data_dir}/deck")
        self._gui = _Gui()
        # a phone's transcoded segments (deck/hls.py): a temp folder per data folder (a demo profile beside the app)
        work = os.path.join(tempfile.gettempdir(),
                            "p2pstream-hls-" + hashlib.sha1(os.path.abspath(data_dir).encode()).hexdigest()[:8])
        self.host = LibraryHost(library, self.book, self._gui, work_dir=work)
        self.links = links_mod.LinkBook(f"{data_dir}/deck", self.book.agent_id)   # Link members: browsers
        self.host.links = self.links
        # playlists: this PC's own (owner "pc", Backend uses the same store) and each phone's / member's (pl.* commands);
        # whoever is unpaired or removed, on the PC or by a Remote phone, loses its lists the next time the lists change
        self.lists = playlists.Playlists(os.path.join(data_dir, "playlists.json"))
        self.lists.name_of = self._owner_name
        self.host.lists = self.lists
        self.phonesChanged.connect(self._prune_lists)
        self.linksChanged.connect(self._prune_lists)
        self.host.go_live = lambda lid: self._gui(lambda: self._remote_live(lid))   # a Remote phone's Go live / End live
        self.host.end_live = lambda: self._gui(self.liveEnd)
        self.host.manage = lambda device, action, v: self._gui(lambda: self._manage(device, action, v))
        self._remote_pair = 0.0          # a Remote phone runs the pairing: when it last asked (it stops when it goes quiet)
        self._remote_seen = ""           # the phone paired last when it began
        self.server: DeckServer | None = None
        self._pair_uri = ""
        self._pair_link = ""
        self._pair_qr = ""
        self._pair_code = ""
        self._pair_until = 0.0
        self._pair_err = ""
        self._just_paired = ""
        self._known: set[str] = set()       # phones paired before the code was made: who is new after it is used
        self._offer = None
        self._relay_seen = ""               # relay state the QR was made with
        self._traffic: dict[str, dict] = {}
        self._changed = False
        self._timer = QTimer(self)        # online / now-watching and the code's countdown; cheap
        self._timer.setInterval(1000)
        self._timer.timeout.connect(self._tick)
        self._timer.start()
        self._live_dirty = False
        self._live_starting = False
        self._live_switching = False
        self._live_seen = None           # (file index, position, when, paused): the player's last report on a new episode
        self._live_fade = None           # (the song's file, its length, the fade's seconds, when): a crossfade began
        self._live_last: dict = {"on": False}
        self._live_timer = QTimer(self)   # the room changes on the server thread: QML redraws from here
        self._live_timer.setInterval(250)
        self._live_timer.timeout.connect(self._live_tick)
        self._live_timer.start()
        self._ended = concurrent.futures.Future()
        if self.book.phones() or (self.links.on and relay.relay_key()):
            self._ensure_server()

    # -- server -------------------------------------------------------------------------------------------------------
    def _ensure_server(self) -> bool:
        if self.server is not None and self.server.port:
            return True
        self.server = DeckServer(self.book, Info(self._shown_name(), __version__, BUILD,
                                                    {"look": clean_look(self.book.pc_look)}), self.host,
                                 on_change=self._mark_changed)
        self.server.on_live = self._live_mark
        if not self.server.start():
            log.warning("deck: could not listen: %s", self.server.error)
            self.server = None
            return False
        self._start_relay()
        self._start_link()
        return True

    def _start_relay(self):
        key = relay.relay_key()
        if self.server is not None and self.book.remote and key:
            self.server.start_relay(relay.relay_host(), key)

    def _mark_changed(self):          # server thread
        self._changed = True

    def _tick(self):
        srv = self.server
        if srv is not None and srv.offer is not None and srv.offer.used and srv.ask_req is None:
            # the code was used: a phone that is new since it was made paired (none: refused, or it gave up)
            new = [p for p in self.book.phones() if p["id"] not in self._known]
            if new:
                newest = max(new, key=lambda p: p["paired"])
                srv.cancel_offer()
                self._pair_uri = self._pair_link = self._pair_qr = self._pair_code = ""
                self.pairingChanged.emit()
                self._just_paired = newest["id"]
                self.paired.emit(newest["id"])
            else:
                self.startPairing()           # a new code for the next try
        elif self._pair_uri and self._remote_pair and time.time() - self._remote_pair > 30:
            self._remote_pair = 0.0
            self.stopPairing()                # the Remote phone that asked for the code went away
        elif self._pair_uri and time.time() > self._pair_until:
            self.startPairing()               # a new code every 5 minutes while the dialog is open
        elif self._pair_uri and self.relayState != self._relay_seen:
            self._make_qr()                   # the relay came (or went): the same code, with or without the link
        if self._pair_uri or (srv is not None and srv.ask_req is not None):
            self.pairingChanged.emit()        # the countdown, the question
        if srv is not None:                   # phones share videos by this PC's Link address ("" while Link is off)
            srv.set_share(links_mod.link_url(relay.relay_host(), self.links.rid) if self.linkOn else "")
        self._changed = False
        self._traffic = self.host.traffic()
        self.phonesChanged.emit()
        self.linksChanged.emit()

    def stop(self) -> None:
        self._timer.stop()
        self._live_timer.stop()
        if self.server is not None:
            self.host.stop_all()
            self.server.stop()
            self.server = None

    # -- QML ----------------------------------------------------------------------------------------------------------
    @Property("QVariantList", notify=phonesChanged)
    def phones(self):
        online = self.server.online() if self.server is not None else set()
        links = self.server.links() if self.server is not None else {}
        watching = self.host.watching()
        out = []
        for p in self.book.phones():
            p = dict(p)
            p["online"] = p["id"] in online
            p["link"] = links.get(p["id"], "")           # how it is connected now: lan | p2p | relay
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
            self._pair_uri = self._pair_link = self._pair_qr = self._pair_code = ""
            self._pair_err = "listen"                 # the port is taken and no other would open
            self.pairingChanged.emit()
            return
        self._pair_err = ""
        self._offer = self.server.new_offer()
        self._known = {p["id"] for p in self.book.phones()}
        self._pair_code = self._offer.code
        self._pair_until = self._offer.expires
        self._make_qr()

    def _make_qr(self):
        import segno
        if self.server is None or self._offer is None:
            return
        self._relay_seen = self.relayState
        self._pair_uri = self.server.pair_uri(self._offer, lan_ipv4s())
        link = self.server.pair_uri(self._offer, [])   # the link goes to a friend: no addresses of the house
        self._pair_link = link if "&r=" in link else ""
        self._pair_qr = segno.make(self._pair_uri, error="m").svg_data_uri(dark="#10131A", light=None, scale=8, border=0)
        self.pairingChanged.emit()

    # -- reach from anywhere ------------------------------------------------------------------------------------------
    @Property(str, notify=pairingChanged)
    def relayState(self):
        """off | connecting | online | refused | replaced | nokey (this copy has no relay key) | disabled (turned off)"""
        if not relay.relay_key():
            return relay.NO_KEY
        if not self.book.remote:
            return "disabled"
        return self.server.relay_state if self.server is not None else relay.OFF

    @Property(bool, notify=pairingChanged)
    def remoteOn(self):
        return self.book.remote

    @Slot(bool)
    def setRemote(self, on: bool):
        self.book.remote = on
        if self.server is not None:
            if on:
                self._start_relay()
            else:
                self.server.stop_relay()
        self.pairingChanged.emit()

    @Property(bool, notify=pairingChanged)
    def pairLinkReady(self):
        return bool(self._pair_link)

    @Property(str, notify=pairingChanged)
    def pairLinkShort(self):
        """The link as shown: enough to recognise, not enough to use (it is a secret like the QR)."""
        return self._pair_link.split("&k=")[0][:34] + "…" if self._pair_link else ""

    @Slot()
    def copyPairLink(self):
        if self._pair_link:
            QGuiApplication.clipboard().setText(self._pair_link)

    @Property("QVariantMap", notify=pairingChanged)
    def asking(self):
        """A phone pairing through the relay, waiting for the owner: name, kind, model, os, app, build, words."""
        req = self.server.ask_req if self.server is not None else None
        if not req:
            return {}
        return {k: req.get(k, "") for k in ("name", "kind", "model", "os", "app", "build", "words")}

    @Slot(bool)
    def answerPairing(self, allow: bool):
        if self.server is not None:
            self.server.answer(allow)

    @Slot()
    def stopPairing(self):
        if self.server is not None:
            self.server.cancel_offer()
        if self.server is not None:
            self.server.answer(False)         # a question still open: the dialog closed, so no
        self._pair_uri = self._pair_link = self._pair_qr = self._pair_code = ""
        self._pair_until = 0.0
        self._pair_err = ""
        self._offer = None
        self.pairingChanged.emit()
        self._idle()

    def _idle(self):
        """Nothing needs the server any more (no phone, no Pair dialog, Link off): stop listening."""
        if self.server is not None and not self.book.phones() and not self._pair_uri and not self.links.on:
            self.stop_server()

    def stop_server(self):
        if self.server is not None:
            self.host.stop_all()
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

    def _owner_name(self, owner: str) -> str:
        """Whose playlist it is, as the others see it: this PC's name, the phone's or the member's."""
        if owner == playlists.PC:
            return self.book.pc_name or local_name()
        return self.book.name_of(owner) or self.links.name_of(owner)

    def _prune_lists(self) -> None:
        try:
            self.lists.keep_owners([p["id"] for p in self.book.phones()] + [m["id"] for m in self.links.members()])
        except Exception:
            log.exception("playlists: prune")

    @Slot(str)
    def unpair(self, device: str):
        if self.server is not None:
            self.server.unpair(device)
        else:
            self.book.remove(device)
        if self._just_paired == device:
            self._just_paired = ""
        self.phonesChanged.emit()
        self._idle()

    # -- Link members: people who watch from a browser (deck/links.py; LinksPage.qml) ----------------------------------------
    def _start_link(self):
        key = relay.relay_key()
        if self.server is not None and self.links.on and key:
            self.server.link_gate(self.links).start(relay.relay_host(), key)

    def _gate(self):
        return self.server.gate if self.server is not None else None

    @Property(bool, notify=linksChanged)
    def linkOn(self):
        return self.links.on and bool(relay.relay_key())

    @Property(str, notify=linksChanged)
    def linkState(self):
        """nokey (this copy has no relay key) | off | connecting | online | refused | replaced"""
        if not relay.relay_key():
            return relay.NO_KEY
        gate = self._gate()
        return gate.state if gate is not None and self.links.on else relay.OFF

    @Property(str, notify=linksChanged)
    def linkKey(self):
        """The host-key: the last part of this PC's address ("" while Link is off)."""
        return self.links.rid if self.linkOn else ""

    @Property(str, notify=linksChanged)
    def linkBase(self):
        """The address without the host-key, as shown: "link.idevgis.com/"."""
        return links_mod.link_url(relay.relay_host(), "").split("://", 1)[1]

    @Property("QVariantList", notify=linksChanged)
    def linkMembers(self):
        gate = self._gate()
        online = gate.online() if gate is not None else set()
        how = gate.links() if gate is not None else {}
        watching = self.host.watching()
        out = []
        for m in self.links.members():
            m["online"] = m["id"] in online
            m["link"] = how.get(m["id"], "")                 # p2p (straight to this PC) | relay
            m["watching"] = watching.get(m["id"], "")
            tr = self._traffic.get(m["id"]) if m["watching"] else None
            m["rate"] = tr["rate"] if tr else 0
            m["level"] = tr["level"] if tr else ""
            out.append(m)
        return out

    @Property("QVariantList", notify=linksChanged)
    def linkInvites(self):
        return self.links.invites()

    @Slot(bool, result=bool)
    def setLinkOn(self, on: bool) -> bool:
        """Turns Link on (this PC gets its address on the relay) or off (members and invites are kept)."""
        if on:
            if not relay.relay_key():
                return False
            self.links.on = True
            if not self._ensure_server():
                self.links.on = False
                return False
            self._start_link()
        else:
            self.links.on = False
            gate = self._gate()
            if gate is not None:
                gate.stop()
                for m in self.links.members():
                    self.host.phone_gone(m["id"])
            self._idle()
        self.linksChanged.emit()
        return True

    @Slot(str, result="QVariantMap")
    def linkInvite(self, kind: str):
        """A new invite: kind "link" -> {"id","kind","text": the whole link,"qr","expires"}; "key" -> the key as
        "text". Empty = Link is off, or too many invites wait already."""
        if not self.linkOn or kind not in (links_mod.LINK, links_mod.KEY):
            return {}
        inv = self.links.new_invite(kind)
        if inv is None:
            return {}
        out = {"id": inv["id"], "kind": kind, "text": self._invite_text(kind, inv["secret"]), "qr": "",
               "expires": inv["expires"]}
        if kind == links_mod.LINK:
            import segno
            out["qr"] = segno.make(out["text"], error="m").svg_data_uri(dark="#10131A", light=None, scale=8, border=0)
        self.linksChanged.emit()
        return out

    def _invite_text(self, kind: str, secret: str) -> str:
        if kind == links_mod.KEY:
            return secret
        return links_mod.link_url(relay.relay_host(), self.links.rid) + "#i=" + secret

    @Slot(str, result=bool)
    def linkCopyInvite(self, iid: str) -> bool:
        """Copies a waiting invite again (its link or its key)."""
        kind = next((v["kind"] for v in self.links.invites() if v["id"] == iid), "")
        secret = self.links.invite_secret(iid)
        if not kind or not secret:
            return False
        QGuiApplication.clipboard().setText(self._invite_text(kind, secret))
        return True

    @Slot(str)
    def copyText(self, text: str):
        QGuiApplication.clipboard().setText(text)

    @Slot(str, bool, float, result=bool)
    def copyShareLink(self, lid: str, playing: bool, seconds: float):
        """A link to a video onto the clipboard: it opens in TMSP Deck on a phone paired with this PC, else on the
        Link page. playing: the file the player has open (an episode, a track) at this second. False while Link is
        off: the link is this PC's Link address."""
        if not self.linkOn or lid not in self.lib.lessons:
            return False
        track, st = -1, self.lib.streamer
        if playing and lid == self.lib.streaming_id and st is not None and st.file_index >= 0 \
                and len(self.lib._videos(lid)) >= 2:
            track = st.file_index
        address = links_mod.link_url(relay.relay_host(), self.links.rid)
        QGuiApplication.clipboard().setText(links_mod.share_url(address, lid, track, seconds if playing else -1))
        return True

    @Slot()
    def linkCopyAddress(self):
        if self.linkOn:
            QGuiApplication.clipboard().setText(links_mod.link_url(relay.relay_host(), self.links.rid))

    @Slot(str)
    def linkRevoke(self, iid: str):
        self.links.revoke(iid)
        self.linksChanged.emit()

    @Slot(str, bool)
    def linkBlock(self, device: str, on: bool):
        gate = self._gate()
        if gate is not None:
            gate.block(device, on)
        else:
            self.links.block(device, on)
        self.linksChanged.emit()

    @Slot(str)
    def linkRemove(self, device: str):
        gate = self._gate()
        if gate is not None:
            gate.remove(device)
        else:
            self.links.remove(device)
        self.linksChanged.emit()

    @Slot()
    def linkNewAddress(self):
        """A new address: the old one stops, every Link member and waiting invite is removed. Phones stay."""
        gate = self._gate()
        if gate is not None:
            gate.regenerate()
        else:
            self.links.regenerate()
        self.linksChanged.emit()

    # -- the live room (deck/live.py; LiveConsole.qml) ------------------------------------------------------------------
    def _live_mark(self):            # server thread
        self._live_dirty = True

    def _live_tick(self):
        srv = self.server
        on = srv is not None and srv.live.on
        if self._live_dirty or on:   # on air: the clock and the position move every tick
            self._live_dirty = False
            self._live_last = srv.live.summary() if srv is not None else {"on": False}
            self.liveChanged.emit()
        if self._ended.done():
            summary = self._ended.result()
            self._ended = concurrent.futures.Future()
            if summary:
                self.liveEnded.emit(summary)

    @Property("QVariantMap", notify=liveChanged)
    def live(self):
        return self._live_last

    @Property(bool, notify=liveChanged)
    def liveStarting(self):
        return self._live_starting

    # -- a Remote phone runs the Phones and Link pages (session.ACTIONS mg.*; on the GUI thread) ---------------------------
    def _pairing_now(self) -> dict:
        done = ""
        if self._just_paired and self._just_paired != self._remote_seen:
            done = self.book.name_of(self._just_paired) or "Phone"
        return {"uri": self._pair_uri, "link": self._pair_link, "code": self._pair_code,
                "expires": self._pair_until if self._pair_uri else 0, "ask": self.asking, "done": done}

    def _manage(self, device: str, action: str, v: dict) -> dict:
        from .deck.host import PAGE_BYTES, _page
        from .deck.session import Refused
        if action == "mg.pair":
            self._remote_seen = self._just_paired
            self.startPairing()
            if not self._pair_uri:
                raise Refused("failed")
            self._remote_pair = time.time()
            return self._pairing_now()
        if action == "mg.pairing":
            if self._remote_pair:
                self._remote_pair = time.time()
            return self._pairing_now()
        if action == "mg.answer":
            self.answerPairing(bool(v["allow"]))
            return {}
        if action == "mg.pairStop":
            self._remote_pair = 0.0
            self.stopPairing()
            return {}
        if action in ("mg.block", "mg.unblock", "mg.unpair"):
            target = str(v["id"])
            if target == device or not any(p["id"] == target for p in self.book.phones()):
                raise Refused("not_found" if target != device else "not_allowed")
            if action == "mg.block":
                self.block(target, max(0, int(v.get("minutes", 0))))
            elif action == "mg.unblock":
                self.unblock(target)
            else:
                self.unpair(target)
            return {}
        if action == "mg.link":
            waiting = [{k: i[k] for k in ("id", "kind", "label", "expires")}
                       for i in self.links.invites() if i["state"] == "waiting"]
            return {"on": self.linkOn, "state": self.linkState, "members": len(self.links.members()), "invites": waiting,
                    "address": links_mod.link_url(relay.relay_host(), self.links.rid) if self.linkOn else ""}
        if action == "mg.linkOn":
            if not self.setLinkOn(bool(v["on"])):
                raise Refused("failed")
            return {}
        if action == "mg.members":
            keep = ("id", "name", "kind", "model", "os", "online", "link", "watching", "block", "joined", "seen")
            rows = [{k: m[k] for k in keep if k in m} for m in self.linkMembers]
            page, nxt = _page(rows, int(v.get("from", 0)), PAGE_BYTES)
            return {"members": page, "next": nxt}
        if action == "mg.invite":
            kind = str(v["kind"])
            if kind not in (links_mod.LINK, links_mod.KEY):
                raise ValueError(kind)
            if not self.linkOn:
                raise Refused("off")
            inv = self.links.new_invite(kind)
            if inv is None:
                raise Refused("too_many")
            self.linksChanged.emit()
            return {"id": inv["id"], "kind": kind, "text": self._invite_text(kind, inv["secret"]), "expires": inv["expires"]}
        if action == "mg.inviteText":
            iid = str(v["id"])
            kind = next((i["kind"] for i in self.links.invites() if i["id"] == iid), "")
            secret = self.links.invite_secret(iid)
            if not kind or not secret:
                raise Refused("not_found")
            return {"kind": kind, "text": self._invite_text(kind, secret)}
        if action == "mg.revoke":
            self.linkRevoke(str(v["id"]))
            return {}
        if action in ("mg.memberBlock", "mg.memberRemove"):
            target = str(v["id"])
            if not self.links.has(target):
                raise Refused("not_found")
            if action == "mg.memberBlock":
                self.linkBlock(target, bool(v["on"]))
            else:
                self.linkRemove(target)
            return {}
        raise Refused("unknown_action")

    def _remote_live(self, lid: str) -> str:
        """A Remote phone asked the PC to go live on a video: as its menu's Go live. "" or an error code."""
        if lid not in self.lib.lessons:
            return "not_found"
        if self._live_starting or (self.server is not None and self.server.live.on):
            return "busy"
        self.liveWanted.emit(lid)
        return ""

    @Slot(str)
    def goLive(self, lid: str):
        """Go live on this video at once (a video's menu, the player's Go live): Main opens the room for everyone."""
        self.liveWanted.emit(lid)

    @Slot(str, int, str, str, "QVariantList", bool, bool)
    def liveStart(self, lid: str, episode: int, name: str, who: str, allowed, chat: bool, hearts: bool):
        """Opens the room on a video (the console's Go live). The video's head must be in first: that wait runs on a
        worker thread; liveFailed says why it could not."""
        if self._live_starting or not self._ensure_server():
            return
        self._live_starting = True
        self.liveChanged.emit()
        srv = self.server
        allowed = [str(a) for a in (allowed or [])]

        def go():
            try:
                url, title, cleanup, index, cover = self.host.live_source(lid, episode)
            except Exception as e:
                code = getattr(e, "code", "failed")
                if code == "failed":
                    log.exception("live: open")
                self._gui(lambda: self._live_failed(code))
                return
            srv.live_open(url, name=name, title=title, lid=lid, episode=index, who=who, allowed=allowed,
                          chat=chat, hearts=hearts, cleanup=cleanup, cover=cover)
            self._gui(self._live_opened)

        threading.Thread(target=go, name="live-open", daemon=True).start()

    def _live_failed(self, code: str):
        self._live_starting = False
        self.liveChanged.emit()
        self.liveFailed.emit(code)

    def _live_opened(self):
        self._live_starting = False
        self._live_dirty = True

    @Slot(bool)
    def livePause(self, paused: bool):
        if self.server is not None:
            self.server.live.pause(paused)

    @Slot(float, bool)
    def liveFollow(self, position: float, paused: bool):
        """The host's player, about once a second and on every pause / play: the room follows it."""
        if self.server is None or not self.server.live.on or self._live_switching:
            return
        room, st = self.server.live, self.lib.streamer
        if room.lid == self.lib.streaming_id and st is not None and st.ready and st.file_index >= 0 \
                and st.file_index != room.episode:
            # the player went to another episode: move the room once the player plays on steadily (it opens the
            # file at 0, then jumps to where this episode was left; following both opened the room twice)
            now, seen = time.monotonic(), self._live_seen
            self._live_seen = (st.file_index, position, now, paused)
            fade, self._live_fade = self._live_fade, None
            if fade is not None and now - fade[3] < fade[2] and position < fade[2]:
                # a crossfade into this song: at once (a song opens at 0 and plays on), and the room gets the old
                # song's file to fade out under the new one
                self._live_seen = None
                self._live_switch(room.lid, st.file_index, position, tail=fade[:3])
            elif seen is not None and seen[0] == st.file_index and \
                    abs(position - (seen[1] + (0.0 if paused or seen[3] else now - seen[2]))) < 1.0:
                self._live_seen = None
                self._live_switch(room.lid, st.file_index, position)
            return
        self._live_seen = None
        if room.episode == MOVING:       # the playlist went on to another video and its file is not open yet
            return
        room.follow(position, paused)

    @Slot(str)
    def liveMove(self, lid: str):
        """The playlist went on from the room's video to another one: the room goes along (liveFollow moves it once
        the player has that file, with a crossfade when one began). The phones stay seated."""
        if self.server is None or not self.server.live.on or lid not in self.lib.lessons:
            return
        room = self.server.live
        room.lid, room.episode = lid, MOVING
        self._live_seen = None
        self._live_last = room.summary()
        self.liveChanged.emit()

    @Slot(str, float, float)
    def liveFade(self, path: str, duration: float, seconds: float):
        """The host's player began a crossfade out of the song at `path` (crossfade.py): the room's next song comes
        up under it the same way (live.Feed's `tail`)."""
        if self.server is not None and self.server.live.on and path and duration > seconds > 0:
            self._live_fade = (path, float(duration), float(seconds), time.monotonic())

    def _live_switch(self, lid: str, index: int, position: float, tail=None):
        """The room moves to the episode the host's player is on, at its position; the phones stay seated."""
        self._live_switching = True
        srv = self.server

        def go():
            try:
                url, title, cleanup, got, cover = self.host.live_source(lid, index)
                srv.live_switch(url, title=title, episode=got, start=position, cleanup=cleanup, cover=cover, tail=tail)
            except Exception as e:
                if getattr(e, "code", "failed") == "failed":
                    log.exception("live: switch")
                else:
                    log.info("live: episode %d not ready (%s)", index, e.code)
            finally:
                self._gui(self._live_switched)

        threading.Thread(target=go, name="live-switch", daemon=True).start()

    def _live_switched(self):
        self._live_switching = False
        self._live_dirty = True

    @Slot("QVariantMap")
    def liveTracks(self, tracks):
        """The host's sound track and subtitle (with its style), whenever the player's change."""
        if self.server is not None and self.server.live.on:
            self.server.live.retrack(dict(tracks or {}))

    @Slot(float)
    def liveSeek(self, seconds: float):
        if self.server is not None:
            self.server.live.seek(seconds)

    @Slot(str)
    def liveKick(self, device: str):
        if self.server is not None:
            self.server.live.kick(device)

    @Slot(str)
    def liveSay(self, text: str):
        if self.server is not None and text.strip():
            self.server.live.say(text)

    @Slot()
    def liveHeart(self):
        """The host's own heart: every phone sees it float up."""
        if self.server is not None:
            self.server.live.heart()

    @Slot()
    def liveEnd(self):
        if self.server is not None:
            fut = self._ended
            self.server.live_close(lambda summary: fut.done() or fut.set_result(summary))
