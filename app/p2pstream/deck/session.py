"""The PC's side of one tmsp/1 connection with a phone (a port of Desktop Deck's EngineHostSession, ADR-0002).

Handshake (plain JSON; a relay could see it, so no secrets):
    PC    -> {"t":"hello","proto":"tmsp/1","app":"TMSP","version","build","agent","home","nonce","via"}
    phone -> {"t":"pair","code","device","cnonce"[,"manual":true][,"name","kind","model","os","app","build"]}
                                                                      -> {"t":"paired","tokenx","smac"}
             over the relay the PC's owner allows the phone first: -> {"t":"asking"}, then paired, or error refused.
             Both ends show words.check_words(k, nonce, cnonce) meanwhile, to check it is the friend's phone.
    phone -> {"t":"auth","device","cnonce","mac"}                     -> {"t":"authed","smac"}
    errors: {"t":"error","code": bad_code | expired | scan_required | refused | auth_failed | auth_required | self}
            {"t":"error","code":"blocked","until":<epoch s, 0 = until the PC unblocks it>}: still paired, keep the
            token and try again later. Sent only after the phone's MAC checked out, so nobody else learns of a block.
Then every frame is sealed (crypto.Channel). The phone's first sealed frame is
    {"t":"intro","name","kind":"android"|"ios","app":"1.19.0","build":11900,"model","os"}
and the PC answers with {"t":"state",...} (again whenever it changes). Commands:
    phone -> {"t":"cmd","id":<int>,"a":<action>,"v":{...}}
    PC    -> {"t":"ack","id","ok":true[,"r":{...}]} | {"t":"ack","id","ok":false,"err":<code>}
    err: unknown_action | bad_args | not_allowed (the phone's role) | not_found | failed
    PC    -> {"t":"event","e":<name>,...} unasked news (library changed, a phone stream ended)

**The PC checks every command against the phone's role** (ACTIONS); the phone hiding buttons is only for looks.
Rules kept from wrapdesk/1: only pair/auth/ping before auth; any bad sealed frame = drop without a reply; codes are
one use, 5 minutes, 3 wrong tries; never log token, k, code, MACs, keys or inner frames.
"""
from __future__ import annotations

import asyncio
import json
import logging
import re
import secrets
import time
from dataclasses import dataclass, field

from . import crypto, words
from .phones import REMOTE, VIEWER, PhoneBook

log = logging.getLogger("p2pstream.deck")

PAIR_TTL = 300.0
PAIR_TRIES = 3
HANDSHAKE_TIMEOUT = 15.0
ASK_TIMEOUT = 120.0          # the PC's owner has this long to allow a phone pairing over the relay

# action -> lowest role that may run it
ACTIONS = {
    # watching: every phone
    "library": VIEWER,      # {} -> {"videos":[...]}
    "video": VIEWER,        # {"id"} -> one video with its episodes
    "play": VIEWER,         # {"id","episode"?,"quality"?} -> {"url","mime","name","size","resume","pc","hls"?}
    "stop": VIEWER,         # {"id","position"?,"duration"?}
    "position": VIEWER,     # {"id","episode"?,"position","duration"}
    "phones": VIEWER,       # {} -> {"phones":[...]}: a Viewer gets its own phone only, a Remote every phone
    "p2p.ice": VIEWER,      # {} -> {"ice":[...]}: straight to the PC from outside (deck/p2p.py)
    "p2p.offer": VIEWER,    # {"sdp"} -> {"sdp"}: the PC's answer
    # the live room (deck/live.py): only a phone the room is for; the PC alone opens, runs and ends it
    "live.state": VIEWER,   # {} -> the room as this phone sees it ({"on": false} = none)
    "live.join": VIEWER,    # {"profile"?} -> {"sdp": the PC's offer (picture + sound), "room"}; err full / ended / not_found
    "live.answer": VIEWER,  # {"sdp"} -> {}
    "live.leave": VIEWER,   # {}
    "live.chat": VIEWER,    # {"text"} -> {}; everyone in the room gets event liveChat {who, text, at, host, mine}
    "live.heart": VIEWER,   # {} -> {}; everyone gets event liveHeart {who, face, color, host, mine, count}
    "live.profile": VIEWER, # {"name", "face", "color", "pic"?} -> {}: how this phone shows in the room (also live.join's
                            # "profile"); "pic" = a JPEG/PNG ≤ 6 KB in base64 ("" = none, absent = keep)
    "live.pic": VIEWER,     # {"key"} -> {"pic": base64}: someone's picture, by the key seats, chat and hearts carry
    # playlists: each phone's (and each Link member's) own, kept on the PC (playlists.py). Everyone sees and plays
    # everyone's (pl.shared, pl.get); the rest works on this device's own alone (another's = not_found). An item is [video id, file
    # index] (-1 = a video of one file); to play one, `play` with "episode" = the file index
    "pl.lists": VIEWER,     # {"from"?} -> {"lists":[{"id","name","count","art":[cover keys]}], "next"}
    "pl.shared": VIEWER,    # {"from"?} -> as pl.lists, the others' (this PC's too), each with "by" = whose it is
    "pl.get": VIEWER,       # {"id","from"?} -> {"id","name","count","mine","by","items":[{"id","file","title","sub","music","ready",
                            #                    "art","length","gone"}], "next"}; "art" = a cover key or ""
    "pl.new": VIEWER,       # {"name"} -> {"id"}; err full
    "pl.rename": VIEWER,    # {"id","name"}
    "pl.delete": VIEWER,    # {"id"}
    "pl.add": VIEWER,       # {"id","items":[[video id, file]]} -> {"added","count"}: file -2 = everything of that video
    "pl.remove": VIEWER,    # {"id","at"}: the item at that place
    "pl.move": VIEWER,      # {"id","from","to"}
    # running the PC: Remote phones only
    "pause": REMOTE,        # {"id","paused"}
    "pauseAll": REMOTE,     # {"paused"}
    "limits": REMOTE,       # {"down","up"} bytes/s, 0 = none, up -1 = don't upload
    "online": REMOTE,       # {} -> speeds, peers, limits, storage
    "peers": REMOTE,        # {"id"} -> {"peers":[up to 40 slim rows], "total"}
    "add": REMOTE,          # {"magnet"} -> {"id","new"}: a magnet link into the PC's library; err bad_magnet / not_magnet
    "addFile": REMOTE,      # {"up","seq","data": base64 ≤ 6 KB,"last"} -> {} | {"id","new"} on the last: a .torrent file
                            # in pieces that fit a frame (≤ 8 MB in all); err bad_torrent / too_large / bad_args
    "goLive": REMOTE,       # {"id"} -> {}: the PC goes live on this video (its player opens and leads); err busy / not_found
    "endLive": REMOTE,      # {} -> {}: the PC ends its live room
    # the people who watch (DeckBridge._manage): a Remote runs the Phones and Link pages from its phone. Roles stay
    # the PC's alone: no command changes one.
    "mg.pair": REMOTE,        # {} -> {"uri","link","code","expires"}: a new one-use pairing code (the QR's text, the
                              # friend link); it follows the PC's own Pair dialog
    "mg.pairing": REMOTE,     # {} -> {"uri","link","code","expires","ask":{name,kind,model,os,words}|{},"done": name|""}
    "mg.answer": REMOTE,      # {"allow"} -> {}: yes or no to the phone that asks to pair through the relay
    "mg.pairStop": REMOTE,    # {} -> {}
    "mg.block": REMOTE,       # {"id","minutes"} (0 = until unblocked) -> {}; never itself
    "mg.unblock": REMOTE,     # {"id"} -> {}
    "mg.unpair": REMOTE,      # {"id"} -> {}; never itself (Forget this PC does that)
    "mg.link": REMOTE,        # {} -> {"on","state","address","members": n,"invites":[waiting, no secrets]}
    "mg.linkOn": REMOTE,      # {"on"} -> {}
    "mg.members": REMOTE,     # {"from"} -> {"members":[...],"next"}
    "mg.invite": REMOTE,      # {"kind": "link"|"key"} -> {"id","kind","text","expires"}; err off / too_many
    "mg.inviteText": REMOTE,  # {"id"} -> {"kind","text"}: a waiting invite again, to share
    "mg.revoke": REMOTE,      # {"id"} -> {}
    "mg.memberBlock": REMOTE, # {"id","on"} -> {}
    "mg.memberRemove": REMOTE,  # {"id"} -> {}
}
_RANK = {VIEWER: 0, REMOTE: 1}


class Refused(Exception):
    """A command the host turned down: the ack's err code."""

    def __init__(self, code: str):
        super().__init__(code)
        self.code = code


@dataclass
class PairOffer:
    code: str                         # 6 digits
    k: bytes                          # 16 B in the QR
    expires: float
    failures: int = 0
    used: bool = False

    @classmethod
    def new(cls, ttl: float = PAIR_TTL) -> "PairOffer":
        return cls(code=f"{secrets.randbelow(10**6):06d}", k=secrets.token_bytes(16), expires=time.time() + ttl)

    @property
    def alive(self) -> bool:
        return not self.used and self.failures < PAIR_TRIES and time.time() < self.expires


@dataclass
class Info:
    """What the hello and state say about this PC."""
    name: str
    version: str
    build: int
    extra: dict = field(default_factory=dict)


_ID = re.compile(r"^[\x21-\x7e]{1,64}$")


def _cnonce_ok(c) -> bool:
    try:
        return isinstance(c, str) and len(crypto.b64d(c)) == crypto.NONCE_BYTES
    except ValueError:
        return False


class HostSession:
    """One connection. `send(text)` and `close()` are coroutines given by the transport; `host` runs the commands
    (deck.server.DeckHost) in a worker thread."""

    def __init__(self, book: PhoneBook, info: Info, host, send, close, *, via: str = "lan",
                 offer=lambda: None, on_paired=lambda device: None, local_ip: str = "", ask=None, p2p=None, live=None):
        self.book = book
        self.info = info
        self.host = host
        self._send_raw = send
        self._close_raw = close
        self.via = via
        self._offer = offer
        self._on_paired = on_paired
        self._ask = ask                   # (request dict) -> awaitable bool: the PC's owner allows a relay pairing
        self.asking = False
        self.local_ip = local_ip          # the PC address this phone reached (videos are served there)
        self._p2p = p2p                   # (session, action, v) -> awaitable dict: p2p.ice / p2p.offer
        self.live = live                  # deck.live.Room: the live room, if this PC runs one
        self.expect: str | None = None    # p2p: only the phone that set the channel up may sign in on it
        self.ports: set[int] = set()      # p2p: the PC's loopback servers this phone was given (p2p.to_p2p)
        self.nonce = crypto.random_b64(crypto.NONCE_BYTES)
        self.ch: crypto.Channel | None = None
        self.device: str | None = None
        self.ready = False
        self.closed = False
        self._busy = False
        self._tasks: set[asyncio.Task] = set()

    # -- transport side -------------------------------------------------------------------------------------------------
    async def start(self) -> None:
        await self._plain({"t": "hello", "proto": crypto.PROTOCOL, "app": "TMSP", "version": self.info.version,
                           "build": self.info.build, "agent": self.book.agent_id, "home": self.book.home_id,
                           "nonce": self.nonce, "via": self.via})

    async def handshake_watchdog(self) -> None:
        await asyncio.sleep(HANDSHAKE_TIMEOUT)
        while self.asking:                # waiting for the PC's owner (ASK_TIMEOUT ends it)
            await asyncio.sleep(1)
        if self.ch is None:
            await self.close()

    async def on_frame(self, raw) -> None:
        if not isinstance(raw, str) or len(raw) > crypto.MAX_FRAME_BYTES:
            return await self.close()
        try:
            m = json.loads(raw)
            if not isinstance(m, dict):
                raise ValueError
        except ValueError:
            return await self.close()
        if self.ch is None:
            await self._handshake(m)
        else:
            await self._sealed(m)

    async def close(self) -> None:
        if self.closed:
            return
        self.closed = True
        for t in list(self._tasks):
            t.cancel()
        try:
            await self._close_raw()
        except Exception:
            pass

    # -- sending --------------------------------------------------------------------------------------------------------
    async def _plain(self, m: dict) -> None:
        if not self.closed:
            await self._send_raw(json.dumps(m, separators=(",", ":")))

    async def send(self, m: dict) -> None:
        """A sealed frame. A frame too big for the channel is turned into a `too_large` ack by the caller."""
        if self.closed or self.ch is None:
            return
        text = json.dumps(m, separators=(",", ":"), ensure_ascii=False)
        if self.via == "p2p":
            from .p2p import to_p2p
            text = to_p2p(text, self.ports)
        await self._send_raw(self.ch.seal(text))

    async def _error(self, code: str) -> None:
        await self._plain({"t": "error", "code": code})
        await self.close()

    # -- handshake ------------------------------------------------------------------------------------------------------
    async def _handshake(self, m: dict) -> None:
        if self._busy:
            return await self.close()
        t = m.get("t")
        if t == "ping":
            await self._plain({"t": "pong"})
        elif t == "pair" and self.via == "p2p":
            await self._error("auth_required")      # a channel set up by a paired phone: sign in only
        elif t == "pair":
            # a task, so the connection keeps being read while the PC's owner decides: a phone that leaves
            # closes the session, which cancels this and takes the question off the PC's screen
            self._busy = True
            task = asyncio.ensure_future(self._pair(m))
            self._tasks.add(task)
            task.add_done_callback(self._tasks.discard)
        elif t == "auth":
            await self._auth(m)
        else:
            await self._error("auth_required")

    async def _pair(self, m: dict) -> None:
        code, device, cnonce, manual = m.get("code"), m.get("device"), m.get("cnonce"), m.get("manual") is True
        if not isinstance(code, str) or not isinstance(device, str) or not _ID.match(device) or not _cnonce_ok(cnonce):
            return await self._error("bad_code")
        if device == self.book.agent_id:
            return await self._error("self")
        if manual and self.via != "lan":
            return await self._error("scan_required")
        offer: PairOffer | None = self._offer()
        if offer is None or not offer.alive:
            return await self._error("expired")
        if not secrets.compare_digest(code.encode(), offer.code.encode()):
            offer.failures += 1
            return await self._error("bad_code" if offer.alive else "expired")
        offer.used = True
        k = bytes(16) if manual else offer.k
        intro = {f: m[f] for f in ("name", "kind", "model", "os", "app", "build") if f in m}
        if self.via != "lan":
            # the link may have travelled (a chat, a screenshot): the PC's owner says who joins
            if self._ask is None:
                return await self._error("refused")
            self.asking = True
            await self._plain({"t": "asking"})
            try:
                ok = await asyncio.wait_for(self._ask({**intro, "device": device, "via": self.via,
                                                       "words": words.check_words(k, self.nonce, cnonce)}),
                                            ASK_TIMEOUT)
            except asyncio.TimeoutError:
                ok = False
            finally:
                self.asking = False
            if not ok:
                return await self._error("refused")
        token = crypto.random_b64(crypto.TOKEN_BYTES)
        self.book.add(device, token)          # every new phone is a Viewer
        if intro:
            self.book.intro(device, intro)
        self._open(device, token, cnonce)      # before the reply: the phone's first sealed frame may come at once
        await self._plain({"t": "paired", "tokenx": crypto.mask_token(token, k, self.nonce, cnonce),
                           "smac": crypto.server_mac(token, self.nonce, cnonce)})
        log.info("deck: a phone paired (%s)", self.via)
        self._on_paired(device)

    async def _auth(self, m: dict) -> None:
        device, cnonce, mac = m.get("device"), m.get("cnonce"), m.get("mac")
        if not isinstance(device, str) or not _ID.match(device) or not _cnonce_ok(cnonce) or not isinstance(mac, str):
            return await self._error("auth_failed")
        if self.expect is not None and device != self.expect:
            return await self._error("auth_failed")
        token = self.book.token(device)
        if token is None or not crypto.mac_equals(crypto.auth_mac(token, self.nonce, cnonce), mac):
            return await self._error("auth_failed")
        until = self.book.blocked(device)
        if until is not None:
            await self._plain({"t": "error", "code": "blocked", "until": 0 if until < 0 else int(until)})
            return await self.close()
        await self._plain({"t": "authed", "smac": crypto.server_mac(token, self.nonce, cnonce)})
        self._open(device, token, cnonce)

    def _open(self, device: str, token: str, cnonce: str) -> None:
        self.device = device
        self.ch = crypto.Channel(crypto.session_key(token, self.nonce, cnonce), out=crypto.SERVER)

    # -- sealed ---------------------------------------------------------------------------------------------------------
    async def _sealed(self, outer: dict) -> None:
        try:
            m = json.loads(self.ch.open(outer))
            if not isinstance(m, dict):
                raise ValueError
        except (crypto.SealError, ValueError):
            return await self.close()      # no reply
        if self.book.role(self.device) is None or self.book.blocked(self.device) is not None:
            return await self.close()           # unpaired or blocked on the PC meanwhile
        t = m.get("t")
        if not self.ready:
            if t != "intro":
                return await self.close()
            self.book.intro(self.device, m)
            self.ready = True
            return await self.push_state()
        if t == "ping":
            await self.send({"t": "pong"})
        elif t == "cmd":
            task = asyncio.ensure_future(self._cmd(m))
            self._tasks.add(task)
            task.add_done_callback(self._tasks.discard)
        elif t == "intro":
            pass
        else:
            await self.close()

    def role(self) -> str:
        return self.book.role(self.device) or VIEWER

    async def push_state(self) -> None:
        if not self.ready:
            return
        role = self.role()
        await self.send({"t": "state", "name": self.info.name, "version": self.info.version, "build": self.info.build,
                         "home": self.book.home_id, "role": role, **self.info.extra,
                         **({"live": self.live.public(self.device)} if self.live is not None else {}),
                         **(await asyncio.to_thread(self.host.state_for, self.device, role))})

    async def event(self, e: str, **data) -> None:
        if self.ready:
            await self.send({"t": "event", "e": e, **data})

    async def _ack(self, cid, err: str | None = None, r: dict | None = None) -> None:
        m = {"t": "ack", "id": cid, "ok": err is None}
        if err:
            m["err"] = err
        if r is not None:
            m["r"] = r
        try:
            await self.send(m)
        except ValueError:                        # bigger than one frame
            await self.send({"t": "ack", "id": cid, "ok": False, "err": "too_large"})

    async def _cmd(self, m: dict) -> None:
        cid, a, v = m.get("id"), m.get("a"), m.get("v", {})
        if type(cid) is not int:
            return await self.close()
        need = ACTIONS.get(a) if isinstance(a, str) else None
        if need is None:
            return await self._ack(cid, "unknown_action")
        if not isinstance(v, dict):
            return await self._ack(cid, "bad_args")
        if _RANK[self.role()] < _RANK[need]:
            return await self._ack(cid, "not_allowed")
        if a == "play" and self.via == "relay":
            return await self._ack(cid, "away")   # through the relay: the library and the Remote; videos need p2p
        if a.startswith("p2p."):
            # no channel inside the channel, but the TURN login is asked on it too: the live room's own connection
            # needs it (a phone on the p2p line got none, offered only its private addresses and never got a picture)
            if self._p2p is None or (self.via == "p2p" and a != "p2p.ice"):
                return await self._ack(cid, "not_found")
            try:
                return await self._ack(cid, None, await self._p2p(self, a, v))
            except Refused as e:
                return await self._ack(cid, e.code)
            except Exception:
                log.exception("deck: %s failed", a)
                return await self._ack(cid, "failed")
        if a.startswith("live."):
            if self.live is None:
                return await self._ack(cid, "not_found")
            from .live import Refused as LiveRefused
            try:
                return await self._ack(cid, None, await self.live.run(self, a, v))
            except LiveRefused as e:
                return await self._ack(cid, e.code)
            except Exception:
                log.exception("deck: %s failed", a)
                return await self._ack(cid, "failed")
        try:
            r = await asyncio.to_thread(self.host.run, self.device, self.role(), a, v, self)
        except Refused as e:
            return await self._ack(cid, e.code)
        except (KeyError, TypeError, ValueError):
            return await self._ack(cid, "bad_args")
        except Exception:
            log.exception("deck: %s failed", a)
            return await self._ack(cid, "failed")
        await self._ack(cid, None, r if isinstance(r, dict) else {})
