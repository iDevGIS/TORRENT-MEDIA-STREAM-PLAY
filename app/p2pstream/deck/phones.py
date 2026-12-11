"""The phones paired with this PC (TMSP Deck), their roles and their watch positions.

Kept in <data>/deck/phones.json. A phone's token is the secret it proves itself with: on Windows it is stored
encrypted for this Windows user (DPAPI), elsewhere as is. Never log a token.

Roles (docs/tmsp-deck-concept.md): every new phone pairs as **viewer**; only the PC makes one **remote**, and a phone
can never change a role, its own included.

**Blocking** keeps a phone paired but turns it away: for a while (a soft ban, `block` = the time it ends) or until the
PC lifts it (`block` = FOREVER). Its role, positions and token stay, so lifting it needs no pairing again. Pairing it
anew with a code shown on the PC starts it over unblocked (only the PC's owner can show a code).
"""
from __future__ import annotations

import json
import os
import secrets
import sys
import threading
import time

from .crypto import b64d, b64e

VIEWER = "viewer"
REMOTE = "remote"
ROLES = (VIEWER, REMOTE)
FILE = "phones.json"
FOREVER = -1.0          # blocked until the PC unblocks it


# -- DPAPI (Windows): the token file is useless on another account or PC ------------------------------------------------
if sys.platform == "win32":
    import ctypes
    from ctypes import wintypes

    class _Blob(ctypes.Structure):
        _fields_ = [("cbData", wintypes.DWORD), ("pbData", ctypes.POINTER(ctypes.c_char))]

    def _dpapi(data: bytes, protect: bool) -> bytes:
        crypt32, kernel32 = ctypes.windll.crypt32, ctypes.windll.kernel32
        out = _Blob()
        buf = ctypes.create_string_buffer(data, len(data))   # kept alive until the call returns
        src = _Blob(len(data), ctypes.cast(buf, ctypes.POINTER(ctypes.c_char)))
        fn = crypt32.CryptProtectData if protect else crypt32.CryptUnprotectData
        ok = fn(ctypes.byref(src), None, None, None, None, 0x1, ctypes.byref(out))   # 0x1 = UI_FORBIDDEN
        if not ok:
            raise OSError("DPAPI failed")
        try:
            return ctypes.string_at(out.pbData, out.cbData)
        finally:
            kernel32.LocalFree(out.pbData)

    def protect(token: str) -> str:
        return "dp:" + b64e(_dpapi(token.encode("ascii"), True))

    def unprotect(stored: str) -> str:
        if stored.startswith("dp:"):
            return _dpapi(b64d(stored[3:]), False).decode("ascii")
        return stored
else:
    def protect(token: str) -> str:
        return token

    def unprotect(stored: str) -> str:
        return stored


class PhoneBook:
    """Thread-safe: the deck server's thread and the GUI thread both use it."""

    def __init__(self, folder: str):
        self.folder = folder
        self.path = os.path.join(folder, FILE)
        self._lock = threading.RLock()
        self._data = {"home": "", "agent": "", "phones": {}}
        self._load()
        changed = False
        if not self._data.get("home"):
            # a home has one PC for now; partners later join the same home, so phones never pair again
            self._data["home"] = b64e(secrets.token_bytes(12))
            changed = True
        if not self._data.get("agent"):
            self._data["agent"] = "pc-" + b64e(secrets.token_bytes(9))
            changed = True
        if changed:
            self._save()

    def _load(self) -> None:
        try:
            with open(self.path, encoding="utf-8") as f:
                d = json.load(f)
            if isinstance(d, dict) and isinstance(d.get("phones"), dict):
                self._data.update(d)
        except (OSError, ValueError):
            pass

    def _save(self) -> None:
        os.makedirs(self.folder, exist_ok=True)
        tmp = self.path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(self._data, f, ensure_ascii=False, indent=1)
        os.replace(tmp, self.path)

    @property
    def home_id(self) -> str:
        return self._data["home"]

    @property
    def agent_id(self) -> str:
        return self._data["agent"]

    @property
    def pc_name(self) -> str:
        """The name phones see for this PC, set on the Phones page ("" = the computer's own name)."""
        n = self._data.get("name")
        return n if isinstance(n, str) else ""

    @pc_name.setter
    def pc_name(self, value: str) -> None:
        with self._lock:
            if value != self.pc_name:
                self._data["name"] = value
                self._save()

    @property
    def pc_look(self) -> dict:
        """This PC's picture and colour on phones ({"icon", "color"}; unchecked, see server.clean_look)."""
        v = self._data.get("look")
        return dict(v) if isinstance(v, dict) else {}

    @pc_look.setter
    def pc_look(self, value: dict) -> None:
        with self._lock:
            if value != self.pc_look:
                self._data["look"] = dict(value)
                self._save()

    @property
    def port(self) -> int:
        """The port the deck server last listened on (0 = none yet): paired phones know this one."""
        p = self._data.get("port")
        return p if isinstance(p, int) and 0 < p < 65536 else 0

    @port.setter
    def port(self, value: int) -> None:
        with self._lock:
            if value != self._data.get("port"):
                self._data["port"] = value
                self._save()

    # -- reach from anywhere (deck/relay.py) ----------------------------------------------------------------------------
    @property
    def relay_secret(self) -> bytes:
        """This PC's relay secret `rs` (32 B, made once, kept encrypted like the tokens). The relay works the room id
        out of it, so someone who saw the id in a QR can't take this PC's place. Never log it."""
        with self._lock:
            stored = self._data.get("rs")
            if isinstance(stored, str):
                try:
                    rs = b64d(unprotect(stored))
                    if len(rs) == 32:
                        return rs
                except (OSError, ValueError):
                    pass
            rs = secrets.token_bytes(32)
            self._data["rs"] = protect(b64e(rs))
            self._save()
            return rs

    @property
    def remote(self) -> bool:
        """Phones may reach this PC from outside the home through the relay (on unless turned off)."""
        return self._data.get("remote") is not False

    @remote.setter
    def remote(self, value: bool) -> None:
        with self._lock:
            if bool(value) != self.remote:
                self._data["remote"] = bool(value)
                self._save()

    # -- pairing --------------------------------------------------------------------------------------------------------
    def add(self, device: str, token: str) -> None:
        with self._lock:
            now = time.time()
            # pairing the same phone again (a new link from outside) starts it over as a Viewer with a new token,
            # but keeps where it stopped in each video: only Unpair deletes those
            old = self._data["phones"].get(device) or {}
            self._data["phones"][device] = {"token": protect(token), "role": VIEWER, "paired": now, "seen": now,
                                            "name": "", "kind": "", "app": "", "build": 0, "model": "", "os": "",
                                            "pos": dict(old.get("pos") or {})}
            self._save()

    def token(self, device: str) -> str | None:
        with self._lock:
            p = self._data["phones"].get(device)
            if not p:
                return None
            try:
                return unprotect(p["token"])
            except OSError:
                return None

    def intro(self, device: str, info: dict) -> None:
        """What the phone says about itself (name, kind, app version and build, model, OS). Display only."""
        with self._lock:
            p = self._data["phones"].get(device)
            if not p:
                return
            for k, cap in (("name", 64), ("kind", 16), ("app", 16), ("model", 64), ("os", 48)):
                v = info.get(k)
                if isinstance(v, str):
                    p[k] = v[:cap]
            b = info.get("build")
            if type(b) is int and 0 <= b < 10**9:
                p["build"] = b
            p["seen"] = time.time()
            self._save()

    def name_of(self, device: str) -> str:
        """The phone's own name (its intro), "" if it gave none."""
        with self._lock:
            p = self._data["phones"].get(device)
            return (p or {}).get("name", "") or ""

    def seen(self, device: str, via: str = "") -> None:
        """The phone was here just now; `via` = how it came ("lan" / "relay"), shown on the Phones page."""
        with self._lock:
            p = self._data["phones"].get(device)
            if p:
                p["seen"] = time.time()
                if via:
                    p["via"] = via
                self._save()

    def remove(self, device: str) -> bool:
        with self._lock:
            gone = self._data["phones"].pop(device, None) is not None
            if gone:
                self._save()
            return gone

    # -- roles: only the PC calls this ----------------------------------------------------------------------------------
    def role(self, device: str) -> str | None:
        with self._lock:
            p = self._data["phones"].get(device)
            return p["role"] if p else None

    def set_role(self, device: str, role: str) -> bool:
        if role not in ROLES:
            raise ValueError(role)
        with self._lock:
            p = self._data["phones"].get(device)
            if not p or p["role"] == role:
                return False
            p["role"] = role
            self._save()
            return True

    # -- blocking: only the PC calls block / unblock -------------------------------------------------------------------
    def blocked(self, device: str) -> float | None:
        """None = not blocked; FOREVER; else the time (epoch) the block ends. An ended block is cleared here."""
        with self._lock:
            p = self._data["phones"].get(device)
            b = p.get("block", 0.0) if p else 0.0
            if not b:
                return None
            if b != FOREVER and b <= time.time():
                p["block"] = 0.0
                self._save()
                return None
            return b

    def block(self, device: str, seconds: float | None) -> bool:
        """Blocks for `seconds`, or until unblocked when None."""
        with self._lock:
            p = self._data["phones"].get(device)
            if not p:
                return False
            p["block"] = FOREVER if seconds is None else time.time() + max(1.0, float(seconds))
            self._save()
            return True

    def unblock(self, device: str) -> bool:
        with self._lock:
            p = self._data["phones"].get(device)
            if not p or not p.get("block"):
                return False
            p["block"] = 0.0
            self._save()
            return True

    # -- watch positions, per phone -------------------------------------------------------------------------------------
    def position(self, device: str, key: str) -> dict:
        with self._lock:
            p = self._data["phones"].get(device)
            return dict(p["pos"].get(key, {})) if p else {}

    def set_position(self, device: str, key: str, pos: float, dur: float) -> None:
        with self._lock:
            p = self._data["phones"].get(device)
            if not p:
                return
            p["pos"][key] = {"p": round(pos, 1), "d": round(dur, 1), "w": dur > 0 and pos >= dur * 0.95,
                             "t": time.time()}
            if len(p["pos"]) > 500:   # oldest out
                for k in sorted(p["pos"], key=lambda k: p["pos"][k].get("t", 0))[:100]:
                    del p["pos"][k]
            self._save()

    def phones(self) -> list[dict]:
        """For the PC's Phones page: no tokens."""
        with self._lock:
            out = []
            for dev, p in self._data["phones"].items():
                row = {k: v for k, v in p.items() if k not in ("token", "pos")}
                row["id"] = dev
                b = p.get("block", 0.0)
                row["block"] = b if b == FOREVER or b > time.time() else 0.0
                out.append(row)
            return sorted(out, key=lambda r: r["paired"])
