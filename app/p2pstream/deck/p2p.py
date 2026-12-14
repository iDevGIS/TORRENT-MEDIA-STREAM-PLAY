"""Straight to the phone from outside the home (TMSP Deck 2b): WebRTC, set up through the sealed relay session.

As Desktop Deck's D-125 (packages/desk_rtc), with aiortc here since the PC is Python:
    phone -> cmd p2p.ice   {}       <- {"ice":[{urls, username?, credential?}]}   (the relay's TURN for this PC)
    phone -> cmd p2p.offer {"sdp"}  <- {"sdp"}   the PC's answer, every candidate gathered into it (no trickle)
The phone makes the offer and two ordered, reliable data channels:
    "deck"  text: the same sealed tmsp/1 frames as the LAN and the relay. The phone signs in again with its token,
            and only as the phone that asked (`expect`); the session's `via` is "p2p". DTLS is a second lock.
    "http"  a small HTTP tunnel, so the phone plays from outside exactly as at home. The p2p session's frames name
            the PC's own servers as http://pc.p2p:<port>/... (session.send rewrites loopback URLs); the phone's
            local proxy sends {"i","p":<port>,"u":<path>,"r"?:<Range>} and gets back
                text {"i","s":<status>,"h":{...}}, binary <i: 4 bytes BE><bytes>..., text {"i","e":1}
            {"i","x":1} cancels. Only ports this session was given are reached (session.ports), on 127.0.0.1.
Video goes through the "http" channel as the same HLS segments (or the original file with Range) as on the LAN:
the phone's player, its ABR and its proxies don't change. SDP and TURN credentials are never logged.
"""
from __future__ import annotations

import asyncio
import http.client
import json
import logging
import re
import socket
import threading

log = logging.getLogger("p2pstream.deck")

SETUP = 25.0               # offer to open "deck" channel and the phone signed in
MAX_SDP = 12000
MAX_PEERS = 4              # the relay's own cap of phones per PC
CHUNK = 60_000             # bytes per binary message (SCTP's 64 KB limit, as PC-WRAP's file chunks)
HIGH_WATER = 1 << 20       # stop reading the PC's server while this much waits to go out
MAX_OPEN = 8               # requests at once through one tunnel (the player and its proxy ask a few)
MAX_WAIT = 96              # more wait their turn (a library's covers, asked for all at once); past that, 429

LOOPBACK = "http://127.0.0.1:"
P2P_ORIGIN = "http://pc.p2p:"
_PORT_RE = re.compile(r"http://127\.0\.0\.1:(\d{1,5})")
_KEEP_HEADERS = ("content-type", "content-length", "content-range", "accept-ranges", "cache-control")


def to_p2p(text: str, ports: set[int]) -> str:
    """A frame for a p2p phone: the PC's loopback servers become pc.p2p, and their ports may be asked for."""
    if LOOPBACK not in text:
        return text
    ports.update(int(p) for p in _PORT_RE.findall(text))
    return text.replace(LOOPBACK, P2P_ORIGIN)


def ice_from_turn(turn: dict | None) -> list[dict]:
    """The relay's TURN credential (coturn REST: stun + turn over UDP) as WebRTC ice servers."""
    if not isinstance(turn, dict) or not isinstance(turn.get("urls"), list):
        return []
    s = {"urls": [u for u in turn["urls"] if isinstance(u, str)]}
    if isinstance(turn.get("username"), str) and isinstance(turn.get("credential"), str):
        s.update(username=turn["username"], credential=turn["credential"])
    return [s] if s["urls"] else []


def sdp_ok(sdp) -> bool:
    return isinstance(sdp, str) and 0 < len(sdp) <= MAX_SDP and sdp.startswith("v=0")


def _load():
    import aiortc  # noqa: F401  (heavy: PyAV comes with it; imported off the loop the first time)
    # aioice logs every candidate pair and every address it can't bind (link-local adapters) at INFO: hundreds of
    # lines per connection in the app's log
    for name in ("aioice", "aiortc"):
        logging.getLogger(name).setLevel(logging.WARNING)
    import aioice.ice
    if not getattr(aioice.ice.get_host_addresses, "_tmsp", False):
        aioice.ice.get_host_addresses = _host_addresses(aioice.ice.get_host_addresses)


def _host_addresses(every):
    """aioice asks the STUN server from every IPv4 address and waits for all: an adapter that can't reach the
    internet (Hyper-V / WSL switches, Tailscale, link-local) held each answer to the PC for its full 5 s timeout.
    IPv4 keeps the addresses whose adapter has a router (cast/net.py; all of them if Windows' tables can't be read);
    IPv6 is left alone (STUN goes over IPv4 here, so it costs nothing). Measured: 5.0 s -> 0.02 s."""
    from ..cast.net import routed_ipv4s

    def pick(use_ipv4: bool, use_ipv6: bool) -> list[str]:
        found = every(use_ipv4, use_ipv6)
        keep = routed_ipv4s()
        if keep is None:
            return found
        out = [a for a in found if ":" in a or a in keep]
        return out or found

    pick._tmsp = True
    return pick


class ChannelLine:
    """The "deck" data channel seen by the server as a connection (as relay.Line): frames in, frames out."""

    def __init__(self, ch, peer: "Peer"):
        self.ch = ch
        self.peer = peer
        self.q: asyncio.Queue[str | None] = asyncio.Queue(maxsize=256)
        self.closed = False

    def feed(self, d) -> None:
        if self.closed:
            return
        if not isinstance(d, str):
            return self.end()
        try:
            self.q.put_nowait(d)
        except asyncio.QueueFull:
            self.end()

    def end(self) -> None:
        if not self.closed:
            self.closed = True
            try:
                self.q.put_nowait(None)
            except asyncio.QueueFull:
                pass

    async def frames(self):
        while True:
            d = await self.q.get()
            if d is None:
                return
            yield d

    async def send(self, text: str) -> None:
        if not self.closed and self.ch.readyState == "open":
            self.ch.send(text)

    async def close(self) -> None:
        self.end()
        # a last error frame ("auth_failed") is still in the channel's buffer: let it go before the connection does
        for _ in range(100):
            if self.ch.readyState != "open" or self.ch.bufferedAmount == 0:
                break
            await asyncio.sleep(0.01)
        await asyncio.sleep(0.05)
        await self.peer.close("session closed it")


class Tunnel:
    """The "http" channel: requests to the PC's own servers on loopback, for one signed-in p2p session."""

    def __init__(self, ch, peer: "Peer"):
        self.ch = ch
        self.peer = peer
        self.loop = asyncio.get_running_loop()
        self.open: dict[int, threading.Event] = {}      # request id -> cancelled
        self.conns: dict[int, http.client.HTTPConnection] = {}
        self.waiting: dict[int, tuple] = {}             # request id -> (port, path, range), in the order asked

    def on_message(self, m) -> None:
        if not isinstance(m, str) or len(m) > 4096:
            return
        try:
            r = json.loads(m)
            i = r["i"]
            if type(i) is not int:
                raise ValueError
        except (ValueError, KeyError, TypeError):
            return
        if r.get("x"):
            self._cancel(i)
            return
        s = self.peer.session
        port, path, rng = r.get("p"), r.get("u"), r.get("r")
        if s is None or not s.ready or s.closed:
            return self._head(i, 401)
        if type(port) is not int or port not in s.ports or not isinstance(path, str) or not path.startswith("/") \
                or ".." in path or len(path) > 2048 or (rng is not None and not isinstance(rng, str)):
            return self._head(i, 403)
        if i in self.open or i in self.waiting or len(self.waiting) >= MAX_WAIT:
            return self._head(i, 429)
        self.waiting[i] = (port, path, rng)
        self._next()

    def _next(self) -> None:
        """Starts waiting requests while slots are free. The phone's home page asks for every cover at once (20 and
        more): past eight they got 429 and stayed drawn posters, and a video opened in that moment was refused too.
        Now they wait their turn, and the video's requests go ahead of covers and sound bars (/c/, /b/)."""
        while self.waiting and len(self.open) < MAX_OPEN:
            i = next((k for k, v in self.waiting.items() if not v[1].startswith(("/c/", "/b/", "/s/"))),
                     next(iter(self.waiting)))
            port, path, rng = self.waiting.pop(i)
            ev = threading.Event()
            self.open[i] = ev
            threading.Thread(target=self._fetch, args=(i, port, path, rng, ev), daemon=True, name="p2p-http").start()

    def _cancel(self, i: int) -> None:
        """The phone gave up on it (a seek, a timeout): its slot is free now, and a thread still waiting for the
        answer (an HLS segment being made) is woken by closing its socket. Before, eight of those filled every
        slot: everything else got 429 and the phone's retries made the encode jump between levels."""
        self.waiting.pop(i, None)
        ev = self.open.pop(i, None)
        if ev is not None:
            ev.set()
            self._next()
        conn = self.conns.get(i)
        if conn is not None and conn.sock is not None:
            try:
                conn.sock.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass

    def _head(self, i: int, status: int, headers: dict | None = None, end: bool = True) -> None:
        if status >= 400:
            log.info("deck: p2p http answered %d", status)
        if self.ch.readyState == "open":
            self.ch.send(json.dumps({"i": i, "s": status, "h": headers or {}, **({"e": 1} if end else {})},
                                    separators=(",", ":")))

    def _call(self, fn, *a):
        """Runs fn on the loop and waits for it (from the worker thread)."""
        return asyncio.run_coroutine_threadsafe(fn(*a), self.loop).result(60)

    async def _send_head(self, i, status, headers):
        self._head(i, status, headers, end=False)

    async def _send_chunk(self, i: int, data: bytes) -> bool:
        while self.ch.readyState == "open" and self.ch.bufferedAmount > HIGH_WATER:
            await asyncio.sleep(0.005)
        if self.ch.readyState != "open":
            return False
        self.ch.send(i.to_bytes(4, "big") + data)
        self.peer.sent += len(data)
        return True

    async def _send_end(self, i: int):
        self.open.pop(i, None)
        if self.ch.readyState == "open":
            self.ch.send(json.dumps({"i": i, "e": 1}, separators=(",", ":")))
        self._next()

    def _freed(self, i: int, ev: threading.Event) -> None:
        if self.open.get(i) is ev:
            self.open.pop(i, None)
        self._next()

    def _fetch(self, i: int, port: int, path: str, rng: str | None, cancelled: threading.Event) -> None:
        conn = http.client.HTTPConnection("127.0.0.1", port, timeout=90)
        self.conns[i] = conn
        started = False
        try:
            conn.connect()
            if cancelled.is_set():
                return
            conn.request("GET", path, headers={"Range": rng} if rng else {})
            res = conn.getresponse()
            head = {k.lower(): v for k, v in res.getheaders() if k.lower() in _KEEP_HEADERS}
            self._call(self._send_head, i, res.status, head)
            started = True
            while not cancelled.is_set():
                data = res.read(CHUNK)
                if not data:
                    break
                if not self._call(self._send_chunk, i, data):
                    break
        except Exception:
            if not started and not cancelled.is_set():
                try:
                    asyncio.run_coroutine_threadsafe(self._send_head(i, 502, {}), self.loop).result(5)
                except Exception:
                    pass
        finally:
            self.conns.pop(i, None)
            conn.close()
            done = False
            if not cancelled.is_set():
                try:
                    self._call(self._send_end, i)
                    done = True
                except Exception:
                    pass
            if not done:
                try:
                    self.loop.call_soon_threadsafe(self._freed, i, cancelled)
                except RuntimeError:        # the loop is gone: the app is quitting
                    pass


class Peer:
    """One phone's RTCPeerConnection, answered for a session that came through the relay."""

    def __init__(self, server, device: str):
        self.server = server
        self.device = device           # only this phone may sign in on it
        self.pc = None
        self.session = None            # the HostSession on the "deck" channel, once it exists
        self.line: ChannelLine | None = None
        self.tunnel: Tunnel | None = None
        self.sent = 0
        self.closed = False

    async def answer(self, offer: str, ice: list[dict]) -> str:
        from aiortc import RTCConfiguration, RTCIceServer, RTCPeerConnection, RTCSessionDescription
        servers = [RTCIceServer(urls=s["urls"], username=s.get("username"), credential=s.get("credential"))
                   for s in ice]
        self.pc = pc = RTCPeerConnection(RTCConfiguration(iceServers=servers))

        @pc.on("datachannel")
        def on_channel(ch):
            if ch.label == "deck" and self.line is None:
                self._deck(ch)
            elif ch.label == "http" and self.tunnel is None:
                self.tunnel = Tunnel(ch, self)
                ch.on("message", self.tunnel.on_message)
            else:
                ch.close()

        @pc.on("connectionstatechange")
        async def on_state():
            if pc.connectionState in ("failed", "closed"):
                await self.close(f"connection {pc.connectionState}")

        await pc.setRemoteDescription(RTCSessionDescription(sdp=offer, type="offer"))
        await pc.setLocalDescription(await pc.createAnswer())      # aiortc gathers every candidate here
        asyncio.ensure_future(self._deadline())
        return pc.localDescription.sdp

    def _deck(self, ch) -> None:
        self.line = line = ChannelLine(ch, self)
        ch.on("message", line.feed)
        ch.on("close", lambda: (log.info("deck: p2p deck channel closed"), line.end()))
        s = self.server._session(line.send, line.close, "p2p", "127.0.0.1")
        s.expect = self.device
        self.session = s
        asyncio.ensure_future(self._drive(s, line))

    async def _drive(self, s, line: ChannelLine) -> None:
        try:
            await self.server._drive(s, line.frames())
        finally:
            await self.close("session ended")

    async def _deadline(self) -> None:
        await asyncio.sleep(SETUP)
        if self.session is None or not self.session.ready:
            await self.close("not signed in in time")

    async def close(self, why: str = "closed") -> None:
        if self.closed:
            return
        self.closed = True
        log.info("deck: p2p closed (%s, %d KB sent)", why, self.sent // 1024)
        if self.line is not None:
            self.line.end()
        if self.tunnel is not None:
            self.tunnel.waiting.clear()
            for i in list(self.tunnel.open):
                self.tunnel._cancel(i)
        if self.pc is not None:
            try:
                await self.pc.close()
            except Exception:
                pass
        self.server._peer_gone(self)


async def load() -> None:
    await asyncio.to_thread(_load)
