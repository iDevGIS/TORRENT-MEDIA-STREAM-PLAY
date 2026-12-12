"""TMSP Deck from outside the home: the PC's end of the relay (PC-WRAP-LINK's `class Relay`, as Desktop Deck's D-124).

The PC keeps one outgoing WebSocket to `<origin>/ws/tmsp-host`; a phone away from home connects to
`<origin>/ws/tmsp/<rid>` and the relay forwards whole text frames between them. Each phone becomes its own line here,
driven by the same HostSession as on the LAN, so everything after the handshake is sealed (ChaCha20-Poly1305) and
the relay can only pass frames on or drop them. Pairing over the relay needs the QR / link (its `k` never travels)
and the PC's owner to allow the phone (session.py).

    PC    -> {"type":"tmsp-hello","key","rs"}      <- {"type":"tmsp-ready","turn"} | {"type":"error","error"}
    relay -> {"type":"open","c"} · {"type":"msg","c","d"} · {"type":"close","c"} · {"type":"tmsp-replaced"}
    PC    -> {"type":"msg","c","d"} · {"type":"close","c"}

rid = base64url(SHA-256("tmsp-rid" || rs)[:16]): the relay works it out from rs itself, so someone who only saw the
rid (in a QR) can't take this PC's place. Never log rs, the key, the whole rid or a frame.
"""
from __future__ import annotations

import asyncio
import hashlib
import json
import logging
import os

from . import crypto

log = logging.getLogger("p2pstream.deck")

RELAY_HOST = "link.idevgis.com"      # Desktop Deck's relay server under our own name (เฮีย 2026-12-12; the first name,
                                     # link.desktop-deck.com, still answers: older versions and saved phones use it)
HOST_PATH = "/ws/tmsp-host"
PHONE_PATH = "/ws/tmsp/"
RID_LABEL = b"tmsp-rid"
RETRY = (1, 2, 5, 10, 30, 60)             # seconds between tries, the last one repeats
REPLACED_WAIT = 60                        # another copy of this PC took the relay: don't fight it

OFF, CONNECTING, ONLINE, REFUSED, REPLACED, NO_KEY = "off", "connecting", "online", "refused", "replaced", "nokey"


def rid_of(rs: bytes) -> str:
    return crypto.b64e(hashlib.sha256(RID_LABEL + rs).digest()[:16])


def relay_key() -> str:
    """The key that lets a PC register on the relay. Not in the (public) repository: P2PSTREAM_RELAY_KEY, else the
    gitignored relay_key.py that the release build writes. None = this copy can't be reached from outside."""
    k = os.environ.get("P2PSTREAM_RELAY_KEY", "").strip()
    if k:
        return k
    try:
        from .relay_key import KEY       # type: ignore[import-not-found]
        return str(KEY).strip()
    except ImportError:
        return ""


def relay_host() -> str:
    """The relay's host (P2PSTREAM_RELAY_HOST for a local test relay: "ws://127.0.0.1:8797")."""
    return os.environ.get("P2PSTREAM_RELAY_HOST", "").strip() or RELAY_HOST


def origin_of(host: str) -> str:
    return host.rstrip("/") if "://" in host else f"wss://{host}"


class Line:
    """One phone on the relay, seen by the server as a connection: frames in through `feed`, out through `send`."""

    def __init__(self, relay: "RelayHost", c: int):
        self.relay = relay
        self.c = c
        self.q: asyncio.Queue[str | None] = asyncio.Queue(maxsize=256)
        self.closed = False

    def feed(self, d: str) -> None:
        if self.closed:
            return
        try:
            self.q.put_nowait(d)
        except asyncio.QueueFull:          # a phone flooding us: it is dropped, its frames are lost anyway
            self.relay._drop(self.c)

    def end(self) -> None:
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
        if not self.closed:
            await self.relay._out({"type": "msg", "c": self.c, "d": text})

    async def close(self) -> None:
        if not self.closed:
            self.closed = True
            await self.relay._out({"type": "close", "c": self.c})
            self.relay.lines.pop(self.c, None)
            self.end()


class RelayHost:
    """Keeps the PC registered on the relay; `on_line(line)` is started as a task for every phone that comes."""

    def __init__(self, origin: str, key: str, rs: bytes, on_line, on_state=lambda state: None,
                 retry=RETRY, replaced_wait=REPLACED_WAIT):
        self.origin = origin
        self.key = key
        self.rs = rs
        self.rid = rid_of(rs)
        self.on_line = on_line
        self.on_state = on_state
        self.retry = retry
        self.replaced_wait = replaced_wait
        self.state = OFF if key else NO_KEY
        self.lines: dict[int, Line] = {}
        self.turn: dict = {}
        self._ws = None
        self._task: asyncio.Task | None = None

    def start(self) -> None:
        if self.key and self._task is None:
            self._task = asyncio.ensure_future(self._run())

    async def stop(self) -> None:
        if self._task is not None:
            self._task.cancel()
            try:
                await self._task
            except BaseException:
                pass
            self._task = None
        self._end_lines()
        self._set(OFF if self.key else NO_KEY)

    def _set(self, state: str) -> None:
        if state != self.state:
            self.state = state
            log.info("deck: relay %s", state)
            self.on_state(state)

    async def _run(self) -> None:
        from websockets.asyncio.client import connect
        tries = 0
        while True:
            self._set(CONNECTING)
            wait = self.retry[min(tries, len(self.retry) - 1)]
            try:
                async with connect(self.origin + HOST_PATH, open_timeout=10, max_size=64 * 1024,
                                   ping_interval=20, ping_timeout=20, compression=None) as ws:
                    self._ws = ws
                    await ws.send(json.dumps({"type": "tmsp-hello", "key": self.key, "rs": crypto.b64e(self.rs)}))
                    r = json.loads(await asyncio.wait_for(ws.recv(), 10))
                    if r.get("type") != "tmsp-ready":
                        # wrong key / bad rs: no point trying again until the app starts again
                        log.warning("deck: the relay refused this PC (%s)", r.get("error"))
                        self._set(REFUSED)
                        return
                    self.turn = r.get("turn") if isinstance(r.get("turn"), dict) else {}
                    tries = 0
                    self._set(ONLINE)
                    replaced = await self._pump(ws)
                    if replaced:
                        self._set(REPLACED)
                        wait = self.replaced_wait
            except asyncio.CancelledError:
                raise
            except Exception as e:           # offline, DNS, the relay restarting ...
                log.info("deck: relay unreachable: %s", type(e).__name__)
            finally:
                self._ws = None
                self._end_lines()
            tries += 1
            if self.state != REPLACED:
                self._set(CONNECTING)
            await asyncio.sleep(wait)

    async def _pump(self, ws) -> bool:
        """Reads the relay until it closes; True when another copy of this PC replaced us."""
        async for raw in ws:
            if not isinstance(raw, str):
                continue
            try:
                m = json.loads(raw)
            except ValueError:
                continue
            if not isinstance(m, dict):
                continue
            t, c = m.get("type"), m.get("c")
            if t == "tmsp-replaced":
                return True
            if type(c) is not int:
                continue
            if t == "open":
                line = Line(self, c)
                self.lines[c] = line
                asyncio.ensure_future(self.on_line(line))
            elif t == "msg":
                line = self.lines.get(c)
                if line is not None and isinstance(m.get("d"), str):
                    line.feed(m["d"])
            elif t == "close":
                line = self.lines.pop(c, None)
                if line is not None:
                    line.end()
        return False

    async def _out(self, m: dict) -> None:
        ws = self._ws
        if ws is not None:
            try:
                await ws.send(json.dumps(m, separators=(",", ":")))
            except Exception:
                pass

    def _drop(self, c: int) -> None:
        line = self.lines.get(c)
        if line is not None:
            asyncio.ensure_future(line.close())

    def _end_lines(self) -> None:
        for line in list(self.lines.values()):
            line.end()
        self.lines.clear()
