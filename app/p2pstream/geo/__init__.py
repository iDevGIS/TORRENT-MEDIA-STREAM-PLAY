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


def _data() -> dict:
    global _world
    if _world is None:
        try:
            with open(WORLD, encoding="utf-8") as f:
                _world = json.load(f)
        except (OSError, ValueError):
            _world = {"bounds": [-2700, -1400, 2700, 1400], "shapes": {}, "boxes": {}, "points": {}, "names": {}}
    return _world


@functools.lru_cache(maxsize=4)
def world(lang: str) -> str:
    """world.json for the World view as one JSON string, with the country names of `lang` (English if missing)."""
    _data()
    names = _world["names"].get(lang) or _world["names"].get("en", {})
    out = {k: v for k, v in _world.items() if k not in ("names", "dots", "grid")}
    out["names"] = names
    out.update(_svg())
    return json.dumps(out, ensure_ascii=False, separators=(",", ":"))


@functools.lru_cache(maxsize=4)
def names(lang: str) -> str:
    """Country names in `lang` (English if missing) as JSON {code: name}: the Peers list's flags and search."""
    n = _data()["names"]
    return json.dumps(n.get(lang) or n.get("en", {}), ensure_ascii=False, separators=(",", ":"))


@functools.lru_cache(maxsize=1)
def _svg() -> dict:
    """The drawing as SVG path strings (Qt parses them in C++, far faster than QML making points): each country's
    outline, its land dots (small squares) and the grid of meridians and parallels."""
    shapes = {c: "".join("M" + " ".join(f"{r[i]} {r[i + 1]}" for i in range(0, len(r), 2)) + "Z" for r in rings)
              for c, rings in _world.get("shapes", {}).items()}
    grid = "".join("M" + " ".join(f"{g[i]} {g[i + 1]}" for i in range(0, len(g), 2)) for g in _world.get("grid", []))
    return {"outlines": shapes, "dots": _dot_paths(0), "grid": grid, "cores": _cores()}


def _cores() -> dict:
    """Each country's main land (its biggest ring) as a box: the glow's size. The whole box was the wrong one for
    countries with far-off parts: the USA's spans Alaska and Hawaii, Russia's the whole world (Chukotka wraps)."""
    out = {}
    for c, rings in _world.get("shapes", {}).items():
        def area(r):
            return abs(sum(r[i] * r[(i + 3) % len(r)] - r[(i + 2) % len(r)] * r[i + 1] for i in range(0, len(r), 2))) / 2
        r = max(rings, key=area)
        xs, ys = r[0::2], r[1::2]
        out[c] = [min(xs), min(ys), max(xs), max(ys)]
    return out


DOT_LEVELS = 8          # dot sizes for zooming in: level k is for zoom ~1.6^k


def dot_size(level: int) -> float:
    """Half a land dot at a zoom level, in map units: 2 (~0.6 px with the whole world in view), smaller as you zoom
    in, so that on screen a dot grows only with zoom^0.35 (drawn at one size, the dots grew into big squares)."""
    return round(2 * 1.6 ** (-0.65 * max(0, min(DOT_LEVELS - 1, level))), 2)


@functools.lru_cache(maxsize=DOT_LEVELS)
def _dot_paths(level: int) -> dict:
    h = dot_size(level)
    return {c: "".join(f"M{d[i] - h:g} {d[i + 1] - h:g}h{2 * h:g}v{2 * h:g}h{-2 * h:g}z" for i in range(0, len(d), 2))
            for c, d in _data().get("dots", {}).items()}


@functools.lru_cache(maxsize=DOT_LEVELS)
def world_dots(level: int) -> str:
    """The land dots for a zoom level (see dot_size) as JSON: {country: SVG path}."""
    return json.dumps(_dot_paths(max(0, min(DOT_LEVELS - 1, level))), separators=(",", ":"))
