"""Crypto of protocol tmsp/1: the phone <-> PC channel of TMSP Deck.

tmsp/1 is Desktop Deck's wrapdesk/1 (its ADR-0002) with another label, so a Desktop Deck phone and a TMSP phone can
never open each other's frames. The formulas are the same byte for byte; tests/test_deck.py checks them against
wrapdesk/1's published vectors (label "wrapdesk/1") and the Dart side (mobile/packages/tmsp_core) against ours.

Every binary value on the wire is base64url without "=". HMAC = HMAC-SHA256. "||" = bytes joined.

    mac     = HMAC(token, "auth"    || nonce || cnonce)       phone proves it has the token
    smac    = HMAC(token, "srv"     || nonce || cnonce)       PC proves it has the token
    K       = HMAC(token, "session" || nonce || cnonce)       never sent
    tokenx  = token XOR HMAC(k, "pair" || nonce || cnonce)    k = 16 B from the QR
    key_c2s = HKDF-SHA256(K, salt=label, info="c2s")          phone -> PC
    key_s2c = HKDF-SHA256(K, salt=label, info="s2c")          PC -> phone
    frame   = {"t":"s","q":<int>,"x":b64(ChaCha20-Poly1305(key, 0000||u64be(q), utf8(inner), label||d||ascii(q)))}
              d = "C" phone -> PC, "S" PC -> phone; q starts at 0 per direction and goes up by 1.

Never log a token, k, the pairing code, a MAC, K, frame keys or an inner frame.
"""
from __future__ import annotations

import base64
import hashlib
import hmac
import json
import secrets

from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305

PROTOCOL = "tmsp/1"
TOKEN_BYTES = 32
NONCE_BYTES = 16
MAX_INNER_BYTES = 11 * 1024      # inner JSON; keeps a sealed frame under 16 KB
MAX_FRAME_BYTES = 16 * 1024
CLIENT = b"C"                    # phone -> PC
SERVER = b"S"                    # PC -> phone


def b64e(b: bytes) -> str:
    return base64.urlsafe_b64encode(b).rstrip(b"=").decode("ascii")


def b64d(s: str) -> bytes:
    if not isinstance(s, str):
        raise ValueError("not text")
    t = s.strip().rstrip("=")
    if len(t) % 4 == 1:
        raise ValueError("bad base64url length")
    return base64.urlsafe_b64decode(t + "=" * (-len(t) % 4))


def random_b64(n: int) -> str:
    return b64e(secrets.token_bytes(n))


def _h(key: bytes, *parts: bytes) -> bytes:
    return hmac.new(key, b"".join(parts), hashlib.sha256).digest()


def _token(token: str) -> bytes:
    t = b64d(token)
    if len(t) != TOKEN_BYTES:
        raise ValueError("token must be 32 bytes")
    return t


def _n(s: str) -> bytes:
    b = b64d(s)
    if not b:
        raise ValueError("empty nonce")
    return b


def auth_mac(token: str, nonce: str, cnonce: str) -> str:
    return b64e(_h(_token(token), b"auth", _n(nonce), _n(cnonce)))


def server_mac(token: str, nonce: str, cnonce: str) -> str:
    return b64e(_h(_token(token), b"srv", _n(nonce), _n(cnonce)))


def session_key(token: str, nonce: str, cnonce: str) -> bytes:
    return _h(_token(token), b"session", _n(nonce), _n(cnonce))


def mask_token(token: str, k: bytes, nonce: str, cnonce: str) -> str:
    """tokenx; the same call unmasks (XOR)."""
    x = b64d(token)
    if len(x) != TOKEN_BYTES:
        raise ValueError("token must be 32 bytes")
    pad = _h(k, b"pair", _n(nonce), _n(cnonce))
    return b64e(bytes(a ^ b for a, b in zip(x, pad)))


def mac_equals(a: str, b: str) -> bool:
    try:
        x, y = b64d(a), b64d(b)
    except ValueError:
        return False
    return bool(x) and hmac.compare_digest(x, y)


def hkdf(ikm: bytes, salt: bytes, info: bytes, n: int = 32) -> bytes:
    prk = _h(salt, ikm)
    out, t, i = b"", b"", 1
    while len(out) < n:
        t = _h(prk, t, info, bytes([i]))
        out += t
        i += 1
    return out[:n]


def frame_keys(k: bytes, label: str = PROTOCOL) -> tuple[bytes, bytes]:
    """(key_c2s, key_s2c)."""
    s = label.encode("ascii")
    return hkdf(k, s, b"c2s"), hkdf(k, s, b"s2c")


def _nonce(q: int) -> bytes:
    return b"\0" * 4 + q.to_bytes(8, "big")


def _aad(label: str, d: bytes, q: int) -> bytes:
    return label.encode("ascii") + d + str(q).encode("ascii")


def seal_frame(key: bytes, d: bytes, q: int, inner: str, label: str = PROTOCOL) -> str:
    pt = inner.encode("utf-8")
    if len(pt) > MAX_INNER_BYTES:
        raise ValueError("inner frame too big")
    return b64e(ChaCha20Poly1305(key).encrypt(_nonce(q), pt, _aad(label, d, q)))


class SealError(Exception):
    pass


def open_frame(key: bytes, d: bytes, q: int, x: str, label: str = PROTOCOL) -> str:
    try:
        ct = b64d(x)
    except ValueError:
        raise SealError("malformed") from None
    if len(ct) < 16:
        raise SealError("malformed")
    try:
        return ChaCha20Poly1305(key).decrypt(_nonce(q), ct, _aad(label, d, q)).decode("utf-8")
    except InvalidTag:
        raise SealError("aead") from None
    except UnicodeDecodeError:
        raise SealError("utf8") from None


class Channel:
    """One connection's sealed channel. The PC seals in direction S and opens C. After a SealError the connection
    must be dropped without a reply."""

    def __init__(self, k: bytes, out: bytes = SERVER, label: str = PROTOCOL):
        c2s, s2c = frame_keys(k, label)
        self.out = out
        self.inn = CLIENT if out == SERVER else SERVER
        self._kout, self._kin = (s2c, c2s) if out == SERVER else (c2s, s2c)
        self._label = label
        self._tx = 0
        self._rx = 0
        self._broken = False

    def seal(self, inner: str) -> str:
        if self._broken:
            raise SealError("closed")
        q = self._tx
        x = seal_frame(self._kout, self.out, q, inner, self._label)
        self._tx += 1
        return json.dumps({"t": "s", "q": q, "x": x}, separators=(",", ":"))

    def open(self, outer: dict) -> str:
        if self._broken:
            raise SealError("closed")
        try:
            q, x = outer.get("q"), outer.get("x")
            if outer.get("t") != "s" or type(q) is not int or not isinstance(x, str):
                raise SealError("malformed")
            if q != self._rx:
                raise SealError("sequence")
            inner = open_frame(self._kin, self.inn, q, x, self._label)
            self._rx += 1
            return inner
        except SealError:
            self._broken = True
            raise
