"""TMSP Deck's server on the PC: phones connect here over the LAN (a WebSocket speaking tmsp/1, deck.session).

Runs an asyncio loop on its own thread. Everything the GUI calls (new_offer, set_role, unpair, push_state, ...) is
thread-safe. The commands themselves run in worker threads through a DeckHost, which the app implements on top of
the Library (deck.host.LibraryHost) and tests fake.

Videos do not go through the WebSocket: `play` answers with a URL on the PC's LAN address with a random token
(a Streamer per phone, the same server that feeds a TV when casting), so the phone's own player reads it with Range
requests and the PC rushes the pieces it asks for. Covers go through a small HTTP server here, under a key made
for each connection.

From outside the home a phone comes through the relay (deck/relay.py): the same session, `via` "relay". There it
gets the library, its own phone list and, for a Remote, the PC's controls; covers and videos stay on the LAN (2a).
"""
from __future__ import annotations

import asyncio
import logging
import os
import secrets
import socket
import threading
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from . import crypto, p2p
from . import relay as relay_mod
from .phones import ROLES, PhoneBook
from .session import HostSession, Info, PairOffer, Refused

log = logging.getLogger("p2pstream.deck")

DEFAULT_PORT = 47295          # Desktop Deck uses 47291, PC-WRAP Deck 47290
PORT_SPAN = 10                # 47295-47304: the ports a phone searches when its saved one doesn't answer (link.dart)
PAIR_SCHEME = "tmsp"
PAIR_VERSION = "1"


class DeckHost:
    """What the server needs from the app. Called from worker threads."""

    def state_for(self, device: str, role: str) -> dict:
        return {}

    def run(self, device: str, role: str, action: str, v: dict, session: HostSession) -> dict:
        raise NotImplementedError

    def cover(self, lid: str) -> str | None:
        """Path of a video's cover image, or None."""
        return None

    def bands(self, key: str) -> str | None:
        """Path of an album track's sound bands (deck/bands.py), or None (not yet / not known)."""
        return None

    def strip(self, key: str, spec: str) -> bytes | None:
        """A sheet of small pictures along a video (deck/strip.py) as JPEG bytes, or None."""
        return None

    def phone_gone(self, device: str) -> None:
        """The phone disconnected or was unpaired: stop what it was watching."""

    def role_changed(self, device: str, role: str) -> None:
        pass


def pair_uri(hosts: list[str], port: int, code: str, name: str, agent: str, home: str, k: bytes,
             rid: str = "", relay: str = "") -> str:
    """tmsp://pair?v=1&h=<ip,ip>&p=<port>&c=<6 digits>&n=<PC name>&s=<agent>&m=<home>&k=<16 B>[&r=<rid>&w=<relay>]
    r/w = the PC can be reached through the relay: the phone may pair from anywhere (the PC's owner allows it).
    No hosts = no h (the link for a friend: it pairs through the relay, so the house's addresses stay at home)."""
    q = {"v": PAIR_VERSION, **({"h": ",".join(hosts)} if hosts else {}), "p": str(port), "c": code, "n": name, "s": agent, "m": home,
         "k": crypto.b64e(k)}
    if rid and relay:
        q.update(r=rid, w=relay)
    return f"{PAIR_SCHEME}://pair?" + urllib.parse.urlencode(q, quote_via=urllib.parse.quote)


class _Covers(ThreadingHTTPServer):
    daemon_threads = True

    def handle_error(self, request, client_address):
        pass


class DeckServer:
    def __init__(self, book: PhoneBook, info: Info, host: DeckHost, *, port: int = DEFAULT_PORT,
                 bind: str = "0.0.0.0", on_change=lambda: None):
        self.book = book
        self.info = info
        self.host = host
        self.want_port = port
        self.bind = bind
        self.on_change = on_change          # phones list / who is online changed (called from the server thread)
        self.port = 0
        self.cover_port = 0
        self.offer: PairOffer | None = None
        self._loop: asyncio.AbstractEventLoop | None = None
        self._thread: threading.Thread | None = None
        self._server = None
        self._covers: _Covers | None = None
        self._sessions: set[HostSession] = set()
        self._keys: dict[str, HostSession] = {}     # cover key -> session
        self._started = threading.Event()
        self.error = ""
        self.relay: relay_mod.RelayHost | None = None
        self.relay_host = ""                # the relay's host as phones are told (pair link w=, state relay.w)
        self.ask_req: dict | None = None    # a phone pairing over the relay, waiting for the PC's owner
        self._ask_fut: asyncio.Future | None = None
        self._peers: set = set()            # p2p.Peer: phones straight to this PC from outside
        self.gate = None                    # links.LinkGate: browsers (Link members), once link_gate() made it
        from . import live
        self.on_live = lambda: None         # the live room changed (any thread): the PC's console redraws
        self.live = live.Room(self._every,           # phones and browsers (Link members) alike
                              ice=lambda: p2p.ice_from_turn(self.relay.turn if self.relay is not None else None),
                              on_change=lambda: self.on_live())

    # -- life -----------------------------------------------------------------------------------------------------------
    def start(self) -> bool:
        self._thread = threading.Thread(target=self._run, name="deck-server", daemon=True)
        self._thread.start()
        self._started.wait(10)
        return self.port > 0

    def _run(self) -> None:
        loop = asyncio.new_event_loop()
        self._loop = loop
        asyncio.set_event_loop(loop)
        try:
            loop.run_until_complete(self._listen())
        except Exception as e:     # port taken twice, no network...
            self.error = str(e)
            log.warning("deck: server did not start: %s", e)
            self._started.set()
            return
        self._started.set()
        loop.run_forever()
        loop.close()

    async def _listen(self) -> None:
        from websockets.asyncio.server import serve
        for port in self.ports():
            try:
                self._server = await serve(self._handle, self.bind, port, max_size=crypto.MAX_FRAME_BYTES,
                                           ping_interval=20, ping_timeout=20, compression=None)
                break
            except OSError:
                if port == 0:
                    raise
        self.port = self._server.sockets[0].getsockname()[1]
        if self.want_port:
            self.book.port = self.port      # paired phones look here first next time
        self._covers = _Covers((self.bind, 0), self._cover_handler())
        self.cover_port = self._covers.server_address[1]
        threading.Thread(target=self._covers.serve_forever, kwargs={"poll_interval": 0.2},
                         name="deck-covers", daemon=True).start()
        log.info("deck: listening on port %d", self.port)

    def ports(self) -> list[int]:
        """Ports to try in order. The one used last comes first, because paired phones saved it. Then the
        default and the few after it, which a phone searches when its saved port doesn't answer (another app
        took it); a random port only when all of them are taken. want_port 0 (tests) = random only."""
        if not self.want_port:
            return [0]
        out: list[int] = []
        for p in (self.book.port, self.want_port, *range(DEFAULT_PORT, DEFAULT_PORT + PORT_SPAN)):
            if p and p not in out:
                out.append(p)
        return out + [0]

    def stop(self) -> None:
        loop = self._loop
        if loop is None:
            return

        async def down():
            await self.live.close()
            if self.gate is not None:
                await self.gate.down()
            if self.relay is not None:
                await self.relay.stop()
            for peer in list(self._peers):
                await peer.close()
            for s in list(self._sessions):
                await s.close()
            if self._server is not None:
                self._server.close()
                await self._server.wait_closed()
        try:
            asyncio.run_coroutine_threadsafe(down(), loop).result(5)
        except Exception:
            pass
        loop.call_soon_threadsafe(loop.stop)
        if self._covers is not None:
            self._covers.shutdown()
            self._covers.server_close()
        if self._thread is not None:
            self._thread.join(5)
        self._loop = None

    def _call(self, coro_fn, *a):
        """Runs a coroutine on the server loop from any thread (fire and forget)."""
        if self._loop is not None and self._loop.is_running():
            def done(f):                # fire and forget must not mean silent: End live once failed without a line
                if not f.cancelled() and f.exception() is not None:
                    log.error("deck: %s failed", getattr(coro_fn, "__name__", "call"), exc_info=f.exception())
            asyncio.run_coroutine_threadsafe(coro_fn(*a), self._loop).add_done_callback(done)

    # -- connections ----------------------------------------------------------------------------------------------------
    async def _handle(self, ws) -> None:
        async def send(text: str):
            await ws.send(text)

        async def close():
            await ws.close()

        local = ws.local_address[0] if ws.local_address else ""
        await self._drive(self._session(send, close, "lan", local), ws)

    async def _relay_line(self, line: relay_mod.Line) -> None:
        await self._drive(self._session(line.send, line.close, "relay", ""), line.frames())

    def _session(self, send, close, via: str, local: str) -> HostSession:
        s = HostSession(self.book, self.info, self.host, send, close, via=via, offer=lambda: self.offer,
                        on_paired=self._paired, local_ip=local, ask=self._ask, p2p=self._p2p,
                        live=self.live)
        s.online = self.online          # who else is connected (the phones command)
        s.cover_key = secrets.token_urlsafe(16)
        extra = dict(self.info.extra)
        if via in ("lan", "p2p"):       # p2p: loopback, which the session turns into the phone's tunnel (deck/p2p.py)
            s.cover_base = f"http://{local}:{self.cover_port}/c/{s.cover_key}/"
            extra.update(covers=s.cover_base, bands=s.cover_base.replace("/c/", "/b/", 1),
                         strip=s.cover_base.replace("/c/", "/s/", 1))
        else:                           # the cover server is on the LAN only: the phone draws its posters
            s.cover_base = ""
            extra.update(covers="", bands="", strip="")
        extra["via"] = via
        s.info = Info(self.info.name, self.info.version, self.info.build, extra)
        return s

    async def _drive(self, s: HostSession, frames) -> None:
        self._sessions.add(s)
        self._keys[s.cover_key] = s
        watchdog = asyncio.ensure_future(s.handshake_watchdog())
        try:
            await s.start()
            async for raw in frames:
                await s.on_frame(raw)
                if s.closed:
                    break
        except Exception:
            pass
        finally:
            watchdog.cancel()
            await s.close()
            self._sessions.discard(s)
            self._keys.pop(s.cover_key, None)
            if s.device:
                if s.ready:
                    self.book.seen(s.device, s.via)
                if not any(o.device == s.device for o in self._sessions):
                    await asyncio.to_thread(self.host.phone_gone, s.device)
                    seat = self.live.seats.get(s.device)
                    if seat is not None and seat.pc.connectionState != "connected":
                        self.live.kick(s.device)    # a phone that is still watching keeps its picture
                self.on_change()

    # -- Link members: browsers (deck/links.py) ---------------------------------------------------------------------------
    def link_gate(self, book):
        """The door for Link members, made once; `gate.start(host, key)` puts their address on the relay."""
        if self.gate is None:
            from .links import LinkGate
            self.gate = LinkGate(self, book)
        return self.gate

    def _every(self) -> list:
        """Every connection: the phones' and the browsers'."""
        return list(self._sessions) + (list(self.gate._sessions) if self.gate is not None else [])

    # -- straight to the phone (2b, deck/p2p.py) --------------------------------------------------------------------------
    async def _p2p(self, s: HostSession, action: str, v: dict) -> dict:
        if action == "p2p.ice":
            return {"ice": p2p.ice_from_turn(self.relay.turn if self.relay is not None else None)}
        if action != "p2p.offer" or not p2p.sdp_ok(v.get("sdp")) or not s.device:
            raise Refused("bad_args")
        for old in [p for p in self._peers if p.device == s.device]:
            await old.close()          # one channel per phone: a new offer replaces the last
        if len(self._peers) >= p2p.MAX_PEERS:
            raise Refused("busy")
        await p2p.load()
        peer = p2p.Peer(self, s.device)
        self._peers.add(peer)
        try:
            ice = p2p.ice_from_turn(self.relay.turn if self.relay is not None else None)
            sdp = await asyncio.wait_for(peer.answer(v["sdp"], ice), p2p.SETUP)
        except Exception:
            await peer.close()
            raise Refused("failed")
        return {"sdp": sdp}

    def _peer_gone(self, peer) -> None:
        self._peers.discard(peer)

    # -- pairing over the relay: the PC's owner allows the phone ----------------------------------------------------------
    async def _ask(self, req: dict) -> bool:
        if self._ask_fut is not None and not self._ask_fut.done():
            return False                # one question at a time (a code is one use anyway)
        fut = asyncio.get_running_loop().create_future()
        self._ask_fut = fut
        self.ask_req = req
        self.on_change()
        yes = False
        try:
            yes = await fut
            return yes
        finally:
            if self._ask_fut is fut:
                self._ask_fut = None
                if not yes:             # a yes keeps the question up until the phone is saved (_paired): the
                    self.ask_req = None  # GUI must not take a used code with no new phone for a refusal
                    self.on_change()

    def _paired(self, device: str) -> None:
        self.ask_req = None
        self.on_change()

    def answer(self, allow: bool) -> None:
        """The PC's owner answered the question in the Pair dialog (any thread)."""
        def go():
            fut = self._ask_fut
            if fut is not None and not fut.done():
                fut.set_result(bool(allow))
        if self._loop is not None and self._loop.is_running():
            self._loop.call_soon_threadsafe(go)

    # -- the relay --------------------------------------------------------------------------------------------------------
    def start_relay(self, host: str, key: str) -> None:
        """Registers this PC on the relay (and keeps it there) so phones reach it from anywhere."""
        if not key or self._loop is None:
            return
        self.relay_host = host

        async def go():
            if self.relay is not None:
                return
            self.relay = relay_mod.RelayHost(relay_mod.origin_of(host), key, self.book.relay_secret,
                                             self._relay_line, on_state=self._relay_state)
            self.relay.start()
        self._call(go)

    def stop_relay(self) -> None:
        async def go():
            r, self.relay = self.relay, None
            if r is not None:
                await r.stop()
                for s in list(self._sessions):
                    if s.via == "relay":
                        await s.close()
            self._relay_state(relay_mod.OFF)
        self._call(go)

    @property
    def relay_state(self) -> str:
        return self.relay.state if self.relay is not None else relay_mod.OFF

    def _relay_state(self, state: str) -> None:
        """Phones learn the relay from their (sealed) state, so one paired at home can reach the PC from outside."""
        r = self.relay
        # kept through a blip (connecting / replaced): a phone that loses it forgets the way in
        up = state in (relay_mod.ONLINE, relay_mod.CONNECTING, relay_mod.REPLACED)
        info = {"r": r.rid, "w": self.relay_host} if r is not None and up else None
        if info == self.info.extra.get("relay"):
            return
        if info is None:
            self.info.extra.pop("relay", None)
        else:
            self.info.extra["relay"] = info
        for s in list(self._sessions):
            if info is None:
                s.info.extra.pop("relay", None)
            else:
                s.info.extra["relay"] = info
            if s.ready:
                asyncio.ensure_future(s.push_state())
        self.on_change()

    def _cover_handler(self):
        srv = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *a):
                pass

            def do_GET(self):
                parts = self.path.split("?")[0].split("/")       # "", "c" (cover) or "b" (bands), key, lid
                if len(parts) == 5 and parts[1] == "s":          # "", "s", key, lid[:file], at-step-n: a sheet of pictures
                    s = srv._keys.get(parts[2])
                    body = srv.host.strip(urllib.parse.unquote(parts[3]), parts[4]) if s is not None and s.ready else None
                    if not body:
                        self.send_error(404)
                        return
                    self.send_response(200)
                    self.send_header("Content-Type", "image/jpeg")
                    self.send_header("Content-Length", str(len(body)))
                    self.send_header("Cache-Control", "private, max-age=300")
                    self.end_headers()
                    self.wfile.write(body)
                    return
                kind = parts[1] if len(parts) == 4 else ""
                s = srv._keys.get(parts[2]) if kind in ("c", "b") else None
                path = None
                if s is not None and s.ready:
                    name = urllib.parse.unquote(parts[3])
                    path = srv.host.cover(name) if kind == "c" else srv.host.bands(name)
                if not path or not os.path.isfile(path):
                    self.send_error(404)
                    return
                with open(path, "rb") as f:
                    body = f.read()
                self.send_response(200)
                self.send_header("Content-Type", "application/octet-stream" if kind == "b" else
                                 "image/png" if path.lower().endswith(".png") else "image/jpeg")
                self.send_header("Content-Length", str(len(body)))
                self.send_header("Cache-Control", "private, max-age=300")
                self.end_headers()
                self.wfile.write(body)

        return Handler

    # -- what the GUI calls ---------------------------------------------------------------------------------------------
    def online(self) -> set[str]:
        return {s.device for s in list(self._sessions) if s.ready and s.device}

    def links(self) -> dict[str, str]:
        """How each online phone is connected now: "lan", "p2p" or "relay". A phone moving from the relay to P2P has
        both for a moment: the better one counts."""
        rank = {"lan": 3, "p2p": 2, "relay": 1}
        out: dict[str, str] = {}
        for s in list(self._sessions):
            if s.ready and s.device and rank.get(s.via, 0) > rank.get(out.get(s.device, ""), 0):
                out[s.device] = s.via
        return out

    def new_offer(self) -> PairOffer:
        self.offer = PairOffer.new()
        return self.offer

    def cancel_offer(self) -> None:
        self.offer = None

    def pair_uri(self, offer: PairOffer, hosts: list[str]) -> str:
        r = self.relay
        on = r is not None and r.state == relay_mod.ONLINE
        return pair_uri(hosts, self.port, offer.code, self.info.name, self.book.agent_id, self.book.home_id, offer.k,
                        r.rid if on else "", self.relay_host if on else "")

    def set_name(self, name: str) -> None:
        """Phones see this PC by a new name: the next hello, the pairing QR, and every phone connected now (state)."""
        self.info.name = name

        async def go():
            for s in self._every():
                s.info.name = name
                if s.ready:
                    await s.push_state()
        self._call(go)

    def set_look(self, look: dict) -> None:
        """This PC's picture and colour on phones ({"icon", "color"}): every phone connected now gets it (state)."""
        look = clean_look(look)
        self.info.extra["look"] = look

        async def go():
            for s in self._every():
                s.info.extra["look"] = look
                if s.ready:
                    await s.push_state()
        self._call(go)

    def set_share(self, url: str) -> None:
        """This PC's Link address ("" = Link is off): a phone makes share links to a video with it, and knows which of
        its PCs a link it was sent is for. Every phone connected now gets it (state)."""
        if url == self.info.extra.get("share", ""):
            return

        def put(extra):
            if url:
                extra["share"] = url
            else:
                extra.pop("share", None)
        put(self.info.extra)

        async def go():
            for s in self._every():
                put(s.info.extra)
                if s.ready:
                    await s.push_state()
        self._call(go)

    # -- the live room (deck/live.py): the PC's console calls these from the GUI thread ---------------------------------------
    def live_open(self, url: str, **kw) -> None:
        async def go():
            await p2p.load()
            await self.live.open(url, **kw)
        self._call(go)

    def live_switch(self, url: str, **kw) -> None:
        """Waits (a worker thread) until the room is on the new video."""
        if self._loop is not None and self._loop.is_running():
            asyncio.run_coroutine_threadsafe(self.live.switch(url, **kw), self._loop).result(20)
        else:
            kw.get("cleanup", lambda: None)()

    def live_close(self, done=lambda summary: None) -> None:
        async def go():
            done(await self.live.close())
        self._call(go)

    def push_state(self, device: str | None = None) -> None:
        async def go():
            for s in self._every():
                if s.ready and (device is None or s.device == device):
                    await s.push_state()
        self._call(go)

    def event(self, e: str, device: str | None = None, **data) -> None:
        async def go():
            for s in self._every():
                if s.ready and (device is None or s.device == device):
                    await s.event(e, **data)
        self._call(go)

    def set_role(self, device: str, role: str) -> bool:
        if role not in ROLES or not self.book.set_role(device, role):
            return False
        self.host.role_changed(device, role)
        self.push_state(device)          # the phone redraws at once; the PC checks the role on every command anyway
        self.on_change()
        return True

    def disconnect(self, device: str) -> None:
        """Drops the phone's connection now; it may come back (it is still paired)."""
        async def go():
            for s in list(self._sessions):
                if s.device == device:
                    await s.close()
        self._call(go)

    def block(self, device: str, seconds: float | None) -> bool:
        """Turns the phone away for `seconds` (None = until unblock): drops it now and stops what it watches."""
        if not self.book.block(device, seconds):
            return False

        async def go():
            for s in list(self._sessions):
                if s.device == device:
                    await s.close()
        self._call(go)
        self.host.phone_gone(device)
        self.live.kick(device)      # out of the live room too: a seat whose picture is up outlives its connection
        self.on_change()
        return True

    def unblock(self, device: str) -> bool:
        ok = self.book.unblock(device)      # it comes back on its own: the phone retries
        self.on_change()
        return ok

    def unpair(self, device: str) -> None:
        self.book.remove(device)

        async def go():
            for s in list(self._sessions):
                if s.device == device:
                    await s.close()
        self._call(go)
        self.host.phone_gone(device)
        self.live.kick(device)      # out of the live room too: a seat whose picture is up outlives its connection
        self.on_change()


NAME_MAX = 40


def clean_name(text: str) -> str:
    """A name for this PC as typed: no control characters, spaces collapsed, at most NAME_MAX characters."""
    s = "".join(c if c.isprintable() else " " for c in str(text or ""))
    return " ".join(s.split())[:NAME_MAX].strip()


# This PC's picture and colour on phones, like a channel's logo. Ids only: the PC (PcLookCard.qml) and the phone
# (pc_look.dart) each draw them, with the same paths and colours. The first of each is the default.
LOOK_ICONS = ("screen", "tv", "laptop", "home", "film", "music", "game", "star")
LOOK_COLORS = ("violet", "sky", "mint", "lime", "amber", "coral", "pink", "slate")


def clean_look(look) -> dict:
    """A known picture and colour, else the defaults."""
    look = look if isinstance(look, dict) else {}
    icon, color = look.get("icon"), look.get("color")
    return {"icon": icon if icon in LOOK_ICONS else LOOK_ICONS[0],
            "color": color if color in LOOK_COLORS else LOOK_COLORS[0]}


def local_name() -> str:
    try:
        return socket.gethostname()[:64]
    except OSError:
        return "PC"
