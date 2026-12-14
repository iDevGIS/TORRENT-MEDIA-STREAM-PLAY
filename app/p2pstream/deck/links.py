"""Link members: people who watch this PC from a browser, at https://link.idevgis.com/<host-key>.

Apart from the phones (deck/phones.py): their own file (<data>/deck/links.json), their own address on the relay and
their own way in. A Link member is **always a Viewer**; nothing here or in a browser can make one a Remote.

**The address.** The host-key is a second room on the relay (deck/relay.py), with its own secret `rs`, so it stays the
same until the PC's owner makes a new one. A new address (`regenerate`) is a new `rs`: the old address stops at once,
**every Link member and every waiting invite is removed**, and everyone is invited again. Phones are not touched.

**The way in.** Knowing the address is not enough: a browser becomes a member with an invite, made on the PC.
    invite link   <address>#i=<16 random bytes>: one use, one day. The first browser that opens it is the member.
    invite key    8 letters and digits ("K7QM-3XPA"), told to someone: one use, one day. The page asks for one when
                  the address was opened bare, or with a link that is spent.
Neither travels: the browser sends only an id worked out of it, and the PC masks the new member's token with a key
worked out of it (as pairing does with the QR's `k`), so the relay can pass the frames on but not read the token.
    salt = "tmsp-link/1:" || host-key
    ikm  = the link's 16 bytes | PBKDF2-SHA256(the key's 8 characters, salt, 200 000 rounds, 32 B)
    id   = HKDF-SHA256(ikm, salt, "id", 12 B)        k = HKDF-SHA256(ikm, salt, "k", 16 B)
The rounds are for the key: 40 bits could be searched by someone who saw its id, were each try not this slow.

Handshake (deck/session.py, with `join` in place of `pair`; plain JSON):
    PC      -> {"t":"hello","proto":"tmsp/1",...,"link":true}
    browser -> {"t":"join","invite":<id>,"cnonce"[,"name","browser","os","app","build"]}
                                        -> {"t":"joined","device":<the member's id, made here>,"tokenx","smac"}
               errors: bad_invite | used | expired | full | locked (with "until": too many wrong tries, from anyone)
    browser -> {"t":"auth","device","cnonce","mac"}     -> {"t":"authed","smac"} (or blocked / auth_failed)
Then the same sealed frames and commands as a phone. Video goes straight to the browser over WebRTC (deck/p2p.py:
`p2p.ice` / `p2p.offer`, then the "deck" and "http" data channels), as for a phone away from home; through the relay
alone a member gets the library but `play` answers `away`. **The live room** (deck/live.py) takes a Link member as
it takes a phone: the same `live.*` commands and events, a seat of the same four, its picture and sound over WebRTC
(the PC offers, with the relay's TURN). The room's "who" decides: everyone, or the ticked phones and browsers.

Never log a token, an invite, a key, rs or a frame.
"""
from __future__ import annotations

import asyncio
import collections
import hashlib
import json
import logging
import os
import secrets
import threading
import time

from . import crypto, p2p
from . import relay as relay_mod
from .phones import FOREVER, VIEWER, protect, unprotect
from .session import HostSession, Info, Refused, _cnonce_ok

log = logging.getLogger("p2pstream.deck")

FILE = "links.json"
LINK, KEY = "link", "key"
INVITE_TTL = 24 * 3600.0
INVITES_MAX = 20                 # waiting at once
MEMBERS_MAX = 50
KEEP_SPENT = 7 * 24 * 3600.0     # a used or run-out invite stays in the list this long
KEY_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"     # no I, O, 0, 1: read aloud and typed on a phone
KEY_LEN = 8
KEY_ROUNDS = 200_000
SALT = b"tmsp-link/1:"
FAIL_MAX = 10                    # wrong invites (from anyone) in FAIL_WINDOW: no key is taken for LOCK seconds
FAIL_WINDOW = 600.0
LOCK = 600.0
MAX_PEERS = 4                    # browsers watching at once (the relay's cap per address is 4 too)


def clean_key(text) -> str:
    """An invite key as typed ("k7qm 3xpa", "K7QM-3XPA") -> "K7QM3XPA"; "" if it can't be one."""
    s = "".join(c for c in str(text or "").upper() if c.isalnum())
    return s if len(s) == KEY_LEN and all(c in KEY_ALPHABET for c in s) else ""


def show_key(key: str) -> str:
    return f"{key[:4]}-{key[4:]}"


def invite_keys(kind: str, secret: str, rid: str) -> tuple[str, bytes]:
    """(the id the browser sends, the key that masks the token) of an invite link's secret or an invite key."""
    salt = SALT + rid.encode("ascii")
    if kind == KEY:
        key = clean_key(secret)
        if not key:
            raise ValueError("not an invite key")
        ikm = hashlib.pbkdf2_hmac("sha256", key.encode("ascii"), salt, KEY_ROUNDS, 32)
    else:
        ikm = crypto.b64d(secret)
        if len(ikm) != 16:
            raise ValueError("not an invite link")
    return crypto.b64e(crypto.hkdf(ikm, salt, b"id", 12)), crypto.hkdf(ikm, salt, b"k", 16)


def link_url(host: str, rid: str) -> str:
    """The address people open: the relay's own host (a test relay on ws://127.0.0.1 gives http://127.0.0.1)."""
    if "://" in host:
        scheme, rest = host.split("://", 1)
        return f"{'https' if scheme in ('wss', 'https') else 'http'}://{rest.rstrip('/')}/{rid}"
    return f"https://{host}/{rid}"


# Between the address and the # of a share link (link/_/share.js OUT, the phone's kShareOut): LINE reads it and hands
# the link to the phone itself, which opens it in TMSP Deck; LINE's own browser never would. Nothing else heeds it.
SHARE_OUT = "?openExternalBrowser=1"


def share_url(address: str, lid: str, track: int = -1, t: float = -1) -> str:
    """A link to one video, one track, one second, after the # of this PC's address: link/_/share.js targetHash and
    the phone's core/share.dart shareUrl make the same one (a second needs a track before it, 0 for a single file)."""
    secs = int(t) if t > 0 else -1
    if secs >= 0:
        return f"{address}{SHARE_OUT}#/{lid}/{track if track >= 0 else 0}/{secs}"
    return f"{address}{SHARE_OUT}#/{lid}/{track}" if track >= 0 else f"{address}{SHARE_OUT}#/{lid}"


def _text(v, cap: int) -> str:
    s = "".join(c if c.isprintable() else " " for c in v) if isinstance(v, str) else ""
    return " ".join(s.split())[:cap].strip()


class LinkBook:
    """Link members, their invites and the address's secret. Thread-safe (the deck server's thread and the GUI's).
    It answers a session's questions like a PhoneBook (token, role, blocked, intro, seen, positions)."""

    def __init__(self, folder: str, agent_id: str = ""):
        self.folder = folder
        self.path = os.path.join(folder, FILE)
        self.agent_id = agent_id         # the hello's "agent": this PC, as phones know it
        self.home_id = ""                # homes are for phones
        self._lock = threading.RLock()
        self._data = {"on": False, "members": {}, "invites": {}}
        try:
            with open(self.path, encoding="utf-8") as f:
                d = json.load(f)
            if isinstance(d, dict) and isinstance(d.get("members"), dict) and isinstance(d.get("invites"), dict):
                self._data.update(d)
        except (OSError, ValueError):
            pass

    def _save(self) -> None:
        os.makedirs(self.folder, exist_ok=True)
        tmp = self.path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(self._data, f, ensure_ascii=False, indent=1)
        os.replace(tmp, self.path)

    # -- on / off, the address ----------------------------------------------------------------------------------------
    @property
    def on(self) -> bool:
        return self._data.get("on") is True

    @on.setter
    def on(self, value: bool) -> None:
        with self._lock:
            if bool(value) != self.on:
                self._data["on"] = bool(value)
                self._save()

    @property
    def secret(self) -> bytes:
        """The address's relay secret `rs` (32 B, kept encrypted like the tokens), made when first asked for."""
        with self._lock:
            stored = self._data.get("rs")
            if isinstance(stored, str):
                try:
                    rs = crypto.b64d(unprotect(stored))
                    if len(rs) == 32:
                        return rs
                except (OSError, ValueError):
                    pass
            # no secret (or one this Windows user can't read): whoever was a member belonged to another address
            self._data["members"], self._data["invites"] = {}, {}
            return self._new_secret()

    def _new_secret(self) -> bytes:
        rs = secrets.token_bytes(32)
        self._data["rs"] = protect(crypto.b64e(rs))
        self._save()
        return rs

    @property
    def rid(self) -> str:
        """The host-key: the last part of the address."""
        return relay_mod.rid_of(self.secret)

    def regenerate(self) -> list[str]:
        """A new address. Every member and invite goes with the old one; returns who the members were."""
        with self._lock:
            gone = list(self._data["members"])
            self._data["members"], self._data["invites"] = {}, {}
            self._new_secret()
            return gone

    # -- invites ------------------------------------------------------------------------------------------------------
    def _prune(self, now: float) -> None:
        inv = self._data["invites"]
        for i in [i for i, v in inv.items() if (v.get("used") or v["expires"]) + KEEP_SPENT < now]:
            del inv[i]

    def new_invite(self, kind: str) -> dict | None:
        """A new invite link or key: {"id","kind","secret","expires"} (the secret as people get it: the link's `i=`
        or "K7QM-3XPA"). None = too many wait already."""
        if kind not in (LINK, KEY):
            raise ValueError(kind)
        with self._lock:
            now = time.time()
            self._prune(now)
            if sum(1 for v in self._data["invites"].values() if not v.get("used") and v["expires"] > now) >= INVITES_MAX:
                return None
            rid = self.rid
            if kind == KEY:
                key = "".join(secrets.choice(KEY_ALPHABET) for _ in range(KEY_LEN))
                secret, label = show_key(key), show_key(key)
            else:
                secret = crypto.random_b64(16)
                label = f"#i={secret[:4]}…{secret[-4:]}"
            iid, k = invite_keys(kind, secret, rid)
            self._data["invites"][iid] = {"kind": kind, "label": label, "secret": protect(secret),
                                          "k": protect(crypto.b64e(k)), "made": now, "expires": now + INVITE_TTL,
                                          "used": 0.0, "by": "", "who": ""}
            self._save()
            return {"id": iid, "kind": kind, "secret": secret, "expires": now + INVITE_TTL}

    def invite_secret(self, iid: str) -> str:
        """A waiting invite's secret again (the Invites panel's Copy); "" once it is used, run out or gone."""
        with self._lock:
            v = self._data["invites"].get(iid)
            if not v or v.get("used") or v["expires"] <= time.time():
                return ""
            try:
                return unprotect(v["secret"])
            except OSError:
                return ""

    def revoke(self, iid: str) -> bool:
        with self._lock:
            gone = self._data["invites"].pop(iid, None) is not None
            if gone:
                self._save()
            return gone

    def is_link(self, iid: str) -> bool:
        with self._lock:
            v = self._data["invites"].get(iid)
            return bool(v) and v["kind"] == LINK

    def take_invite(self, iid: str, intro: dict) -> tuple[str, str, str, bytes]:
        """A browser came with an invite: ("ok", the new member's id, its token, k) and the invite is spent; else
        ("bad" | "used" | "expired" | "full", "", "", b"")."""
        with self._lock:
            now = time.time()
            v = self._data["invites"].get(iid)
            if not v:
                return "bad", "", "", b""
            if v.get("used"):
                return "used", "", "", b""
            if v["expires"] <= now:
                return "expired", "", "", b""
            if len(self._data["members"]) >= MEMBERS_MAX:
                return "full", "", "", b""
            try:
                k = crypto.b64d(unprotect(v["k"]))
            except (OSError, ValueError):
                return "bad", "", "", b""
            device = "web-" + crypto.random_b64(9)
            token = crypto.random_b64(crypto.TOKEN_BYTES)
            self._data["members"][device] = {"token": protect(token), "joined": now, "seen": now, "name": "",
                                             "browser": "", "os": "", "app": "", "build": 0, "via": "", "block": 0.0,
                                             "pos": {}}
            self._intro(self._data["members"][device], intro)
            v.update(used=now, by=device, who=self._data["members"][device]["name"], secret="", k="")
            self._save()
            return "ok", device, token, k

    def invites(self) -> list[dict]:
        """For the Link page, newest first: no secrets. state = waiting | used | expired."""
        with self._lock:
            now = time.time()
            self._prune(now)
            out = []
            for iid, v in self._data["invites"].items():
                state = "used" if v.get("used") else "expired" if v["expires"] <= now else "waiting"
                out.append({"id": iid, "kind": v["kind"], "label": v["label"], "made": v["made"],
                            "expires": v["expires"], "used": v.get("used") or 0.0, "who": v.get("who", ""),
                            "state": state})
            return sorted(out, key=lambda r: (r["state"] != "waiting", -r["made"]))

    # -- members: what a session asks (as PhoneBook) --------------------------------------------------------------------
    def has(self, device: str) -> bool:
        with self._lock:
            return device in self._data["members"]

    def token(self, device: str) -> str | None:
        with self._lock:
            m = self._data["members"].get(device)
            if not m:
                return None
            try:
                return unprotect(m["token"])
            except OSError:
                return None

    def role(self, device: str) -> str | None:
        """Always a Viewer: there is no other role to store."""
        return VIEWER if self.has(device) else None

    @staticmethod
    def _intro(m: dict, info: dict) -> None:
        for k, cap in (("name", 40), ("browser", 32), ("os", 48), ("app", 16)):
            if isinstance(info.get(k), str):
                m[k] = _text(info[k], cap)
        b = info.get("build")
        if type(b) is int and 0 <= b < 10**9:
            m["build"] = b

    def intro(self, device: str, info: dict) -> None:
        """What the browser says about itself (a name its user typed, the browser, the system). Display only."""
        with self._lock:
            m = self._data["members"].get(device)
            if m:
                self._intro(m, info)
                m["seen"] = time.time()
                self._save()

    def name_of(self, device: str) -> str:
        with self._lock:
            return (self._data["members"].get(device) or {}).get("name", "") or ""

    def seen(self, device: str, via: str = "") -> None:
        with self._lock:
            m = self._data["members"].get(device)
            if m:
                m["seen"] = time.time()
                if via:
                    m["via"] = via
                self._save()

    def blocked(self, device: str) -> float | None:
        """None = not blocked, else FOREVER: a Link member is blocked until the PC unblocks it."""
        with self._lock:
            m = self._data["members"].get(device)
            return FOREVER if m and m.get("block") else None

    def block(self, device: str, on: bool) -> bool:
        with self._lock:
            m = self._data["members"].get(device)
            if not m or bool(m.get("block")) == bool(on):
                return False
            m["block"] = FOREVER if on else 0.0
            self._save()
            return True

    def remove(self, device: str) -> bool:
        with self._lock:
            gone = self._data["members"].pop(device, None) is not None
            if gone:
                self._save()
            return gone

    def position(self, device: str, key: str) -> dict:
        with self._lock:
            m = self._data["members"].get(device)
            return dict(m["pos"].get(key, {})) if m else {}

    def set_position(self, device: str, key: str, pos: float, dur: float) -> None:
        with self._lock:
            m = self._data["members"].get(device)
            if not m:
                return
            m["pos"][key] = {"p": round(pos, 1), "d": round(dur, 1), "w": dur > 0 and pos >= dur * 0.95,
                             "t": time.time()}
            if len(m["pos"]) > 500:
                for k in sorted(m["pos"], key=lambda k: m["pos"][k].get("t", 0))[:100]:
                    del m["pos"][k]
            self._save()

    def members(self) -> list[dict]:
        """For the Link page: no tokens."""
        with self._lock:
            out = []
            for dev, m in self._data["members"].items():
                row = {k: v for k, v in m.items() if k not in ("token", "pos")}
                row["id"] = dev
                row["block"] = bool(m.get("block"))
                out.append(row)
            return sorted(out, key=lambda r: r["joined"])


class LinkSession(HostSession):
    """A browser's connection: `join` with an invite, or `auth` with the token an invite gave it."""

    gate: "LinkGate"

    async def start(self) -> None:
        await self._plain({"t": "hello", "proto": crypto.PROTOCOL, "app": "TMSP", "version": self.info.version,
                           "build": self.info.build, "agent": self.book.agent_id, "nonce": self.nonce,
                           "via": self.via, "link": True,
                           # for the invite screen ("An invite from …"): whoever has the address may read these
                           "name": self.info.name, "look": self.info.extra.get("look") or {}})

    async def _handshake(self, m: dict) -> None:
        t = m.get("t")
        if t == "ping":
            await self._plain({"t": "pong"})
        elif t == "join" and self.via == "relay":      # a p2p channel is set up by a member: sign in only
            await self._join(m)
        elif t == "auth":
            await self._auth(m)
        else:
            await self._error("auth_required")

    async def _join(self, m: dict) -> None:
        iid, cnonce = m.get("invite"), m.get("cnonce")
        if not isinstance(iid, str) or not 0 < len(iid) <= 32 or not _cnonce_ok(cnonce):
            return await self._error("bad_invite")
        until = self.gate.locked()
        if until and not self.book.is_link(iid):       # a link's id can't be guessed: the lock is for keys
            await self._plain({"t": "error", "code": "locked", "until": int(until)})
            return await self.close()
        intro = {f: m[f] for f in ("name", "browser", "os", "app", "build") if f in m}
        code, device, token, k = self.book.take_invite(iid, intro)
        if code != "ok":
            if code == "bad":
                self.gate.failed()
            return await self._error("bad_invite" if code == "bad" else code)
        self._open(device, token, cnonce)       # before the reply: the browser's first sealed frame may come at once
        await self._plain({"t": "joined", "device": device,
                           "tokenx": crypto.mask_token(token, k, self.nonce, cnonce),
                           "smac": crypto.server_mac(token, self.nonce, cnonce)})
        log.info("deck: a browser joined as a Link member")
        self._on_paired(device)


class LinkGate:
    """The address on the relay and the browsers behind it. Lives on the deck server's loop (deck/server.py) and
    borrows its host, name and cover server; `start`, `stop`, `regenerate`, `remove`, `block` are for any thread.
    To deck/p2p.py it is the "server" of a browser's peer connection (_session, _drive, _peer_gone)."""

    def __init__(self, server, book: LinkBook):
        self.server = server
        self.book = book
        self.relay: relay_mod.RelayHost | None = None
        self.relay_host = ""
        self._key = ""
        self._sessions: set[LinkSession] = set()
        self._peers: set = set()
        self._fails: collections.deque[float] = collections.deque()
        self._locked = 0.0

    # -- wrong invites ----------------------------------------------------------------------------------------------------
    def failed(self) -> None:
        now = time.time()
        self._fails.append(now)
        while self._fails and now - self._fails[0] > FAIL_WINDOW:
            self._fails.popleft()
        if len(self._fails) >= FAIL_MAX:
            self._fails.clear()
            self._locked = now + LOCK
            log.warning("deck: too many wrong Link invites: no invite key is taken for %d min", LOCK // 60)

    def locked(self) -> float:
        """0, or the time (epoch) until which invite keys are not taken."""
        return self._locked if self._locked > time.time() else 0.0

    # -- connections (the server's loop) --------------------------------------------------------------------------------
    def _session(self, send, close, via: str, local: str) -> LinkSession:
        srv = self.server
        s = LinkSession(self.book, srv.info, srv.host, send, close, via=via, on_paired=lambda d: srv.on_change(),
                        local_ip=local, p2p=self._p2p, live=srv.live)
        s.gate = self
        s.online = self.online
        s.cover_key = secrets.token_urlsafe(16)
        extra = {k: v for k, v in srv.info.extra.items() if k != "relay"}      # the phones' way in is not theirs
        if via == "p2p":                 # loopback, which the session turns into the browser's tunnel (deck/p2p.py)
            s.cover_base = f"http://{local}:{srv.cover_port}/c/{s.cover_key}/"
            extra.update(covers=s.cover_base, bands=s.cover_base.replace("/c/", "/b/", 1),
                         strip=s.cover_base.replace("/c/", "/s/", 1))
        else:
            s.cover_base = ""
            extra.update(covers="", bands="", strip="")
        extra.update(via=via, link=True)
        s.info = Info(srv.info.name, srv.info.version, srv.info.build, extra)
        return s

    async def _line(self, line: relay_mod.Line) -> None:
        await self._drive(self._session(line.send, line.close, "relay", ""), line.frames())

    async def _drive(self, s: LinkSession, frames) -> None:
        srv = self.server
        self._sessions.add(s)
        srv._keys[s.cover_key] = s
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
            srv._keys.pop(s.cover_key, None)
            if s.device:
                if s.ready:
                    self.book.seen(s.device, s.via)
                if not any(o.device == s.device for o in self._sessions):
                    await asyncio.to_thread(srv.host.phone_gone, s.device)
                    seat = srv.live.seats.get(s.device)
                    if seat is not None and seat.pc.connectionState != "connected":
                        srv.live.kick(s.device)     # a browser that is still watching keeps its picture
                srv.on_change()

    async def _p2p(self, s: LinkSession, action: str, v: dict) -> dict:
        turn = self.relay.turn if self.relay is not None else None
        if action == "p2p.ice":
            return {"ice": p2p.ice_from_turn(turn)}
        if action != "p2p.offer" or not p2p.sdp_ok(v.get("sdp")) or not s.device:
            raise Refused("bad_args")
        for old in [p for p in self._peers if p.device == s.device]:
            await old.close()          # one channel per browser: a new offer replaces the last
        if len(self._peers) >= MAX_PEERS:
            raise Refused("busy")
        await p2p.load()
        peer = p2p.Peer(self, s.device)
        self._peers.add(peer)
        try:
            sdp = await asyncio.wait_for(peer.answer(v["sdp"], p2p.ice_from_turn(turn)), p2p.SETUP)
        except Exception:
            await peer.close()
            raise Refused("failed")
        return {"sdp": sdp}

    def _peer_gone(self, peer) -> None:
        self._peers.discard(peer)

    async def _drop(self, device: str | None = None) -> None:
        """Closes a member's connections (None: everyone's)."""
        for p in [p for p in self._peers if device is None or p.device == device]:
            await p.close("removed")
        for s in [s for s in self._sessions if device is None or s.device == device]:
            await s.close()

    async def _up(self) -> None:
        if self.relay is None and self._key:
            self.relay = relay_mod.RelayHost(relay_mod.origin_of(self.relay_host), self._key, self.book.secret,
                                             self._line, on_state=lambda state: self.server.on_change())
            self.relay.start()

    async def down(self) -> None:
        r, self.relay = self.relay, None
        if r is not None:
            await r.stop()
        await self._drop()

    # -- what the GUI calls (any thread) --------------------------------------------------------------------------------
    def start(self, host: str, key: str) -> None:
        """Puts the address on the relay (and keeps it there)."""
        if key:
            self.relay_host, self._key = host, key
            self.server._call(self._up)

    def stop(self) -> None:
        async def go():
            await self.down()
            self.server.on_change()
        self.server._call(go)

    @property
    def state(self) -> str:
        return self.relay.state if self.relay is not None else relay_mod.OFF

    def online(self) -> set[str]:
        return {s.device for s in list(self._sessions) if s.ready and s.device}

    def links(self) -> dict[str, str]:
        """How each member here now is connected: "p2p" (straight to this PC) or "relay"."""
        out: dict[str, str] = {}
        for s in list(self._sessions):
            if s.ready and s.device and (s.via == "p2p" or s.device not in out):
                out[s.device] = s.via
        return out

    def regenerate(self) -> None:
        """A new address: the old one stops, every member and invite is gone (LinkBook.regenerate)."""
        gone = self.book.regenerate()
        was_up = self.relay is not None

        async def go():
            await self.down()
            if was_up:
                await self._up()
            self.server.on_change()
        self.server._call(go)
        for device in gone:
            self.server.host.phone_gone(device)
            self.server.live.kick(device)

    def remove(self, device: str) -> None:
        self.book.remove(device)
        self.server._call(self._drop, device)
        self.server.host.phone_gone(device)
        self.server.live.kick(device)
        self.server.on_change()

    def block(self, device: str, on: bool) -> bool:
        if not self.book.block(device, on):
            return False
        if on:
            self.server._call(self._drop, device)
            self.server.host.phone_gone(device)
            self.server.live.kick(device)
        self.server.on_change()
        return True
