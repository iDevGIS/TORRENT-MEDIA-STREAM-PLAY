"""Where peers are, for the Peers page's World view, worked out on this computer: nothing is sent anywhere.

`country(host)` looks an IP address up in ip_country.bin, made from DB-IP's free IP to Country Lite (CC BY 4.0,
"IP geolocation by DB-IP", https://db-ip.com); `world(lang)` is world.json (Natural Earth shapes, CLDR names) with the
names of one language. tools/make_geo.py makes both files.
"""
from __future__ import annotations

import array
import bisect
import functools
import ipaddress
import json
import os
import struct
import sys
import threading
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
TABLE = os.path.join(HERE, "ip_country.bin")
WORLD = os.path.join(HERE, "world.json")

_lock = threading.Lock()
_table: tuple | None = None
_world: dict | None = None


def _load() -> tuple:
    global _table
    with _lock:
        if _table is None:
            try:
                with open(TABLE, "rb") as f:
                    raw = zlib.decompress(f.read())
            except OSError:
                raw = b""
            if not raw.startswith(b"P2PG1"):
                _table = ([""], array.array("I"), b"", array.array("Q"), b"")
                return _table
            n = raw[5]
            codes = [""] + [raw[6 + 2 * i: 8 + 2 * i].decode("ascii") for i in range(n)]
            at = 6 + 2 * n
            n4, n6 = struct.unpack_from("<II", raw, at)
            at += 8
            a4 = array.array("I")
            a4.frombytes(raw[at: at + 4 * n4]); at += 4 * n4
            c4 = raw[at: at + n4]; at += n4
            a6 = array.array("Q")
            a6.frombytes(raw[at: at + 8 * n6]); at += 8 * n6
            c6 = raw[at: at + n6]
            if sys.byteorder != "little":
                a4.byteswap(); a6.byteswap()
            _table = (codes, a4, c4, a6, c6)
        return _table


@functools.lru_cache(maxsize=8192)
def country(host: str) -> str:
    """The two-letter country of an IP address, or "" (a private address, a name, or not known)."""
    try:
        ip = ipaddress.ip_address(host.strip("[]"))
    except ValueError:
        return ""
    if ip.version == 6 and ip.ipv4_mapped:
        ip = ip.ipv4_mapped
    if ip.is_private or ip.is_loopback or ip.is_link_local or ip.is_multicast or ip.is_unspecified:
        return ""
    codes, a4, c4, a6, c6 = _load()
    if ip.version == 4:
        starts, cs, key = a4, c4, int(ip)
    else:
        starts, cs, key = a6, c6, int(ip) >> 64
    i = bisect.bisect_right(starts, key) - 1
    return codes[cs[i]] if 0 <= i < len(cs) and cs[i] < len(codes) else ""


def warm() -> None:
    """Loads the table (~0.1 s) off the GUI thread, so the first look at the World view doesn't wait for it."""
    threading.Thread(target=_load, name="geo-load", daemon=True).start()


@functools.lru_cache(maxsize=4)
def world(lang: str) -> str:
    """world.json for the World view as one JSON string, with the country names of `lang` (English if missing)."""
    global _world
    if _world is None:
        try:
            with open(WORLD, encoding="utf-8") as f:
                _world = json.load(f)
        except (OSError, ValueError):
            _world = {"bounds": [-2700, -1400, 2700, 1400], "shapes": {}, "boxes": {}, "points": {}, "names": {}}
    names = _world["names"].get(lang) or _world["names"].get("en", {})
    out = {k: v for k, v in _world.items() if k not in ("names", "dots", "grid")}
    out["names"] = names
    out.update(_svg())
    return json.dumps(out, ensure_ascii=False, separators=(",", ":"))


@functools.lru_cache(maxsize=1)
def _svg() -> dict:
    """The drawing as SVG path strings (Qt parses them in C++, far faster than QML making points): each country's
    outline, its land dots (small squares) and the grid of meridians and parallels."""
    shapes = {c: "".join("M" + " ".join(f"{r[i]} {r[i + 1]}" for i in range(0, len(r), 2)) + "Z" for r in rings)
              for c, rings in _world.get("shapes", {}).items()}
    h = 2                                         # half a dot, in map units (~0.6 px with the whole world in view)
    dots = {c: "".join(f"M{d[i] - h} {d[i + 1] - h}h{2 * h}v{2 * h}h{-2 * h}z" for i in range(0, len(d), 2))
            for c, d in _world.get("dots", {}).items()}
    grid = "".join("M" + " ".join(f"{g[i]} {g[i + 1]}" for i in range(0, len(g), 2)) for g in _world.get("grid", []))
    return {"outlines": shapes, "dots": dots, "grid": grid}
