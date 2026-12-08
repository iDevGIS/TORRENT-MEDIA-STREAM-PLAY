"""Makes the Peers page's World view data in p2pstream/geo/ (run again to refresh it, a few times a year):

  ip_country.bin  which country an IP address is in: DB-IP's free "IP to Country Lite" (CC BY 4.0, credit
                  "IP geolocation by DB-IP", https://db-ip.com), ranges of the same country joined, zlib-packed.
  world.json      the countries' shapes in the Equal Earth projection (Natural Earth 1:50m admin 0, public domain,
                  simplified), a point per country for its label and lines, and country names in the app's languages
                  (CLDR, through babel: only needed here, not by the app).

Download the sources into a folder of their own first (they are data from the web: read, never run):
  https://download.db-ip.com/free/dbip-country-lite-YYYY-MM.csv.gz
  https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/ne_50m_admin_0_countries.geojson
then:  python tools/make_geo.py <dbip .csv.gz> <ne_50m .geojson>
"""
from __future__ import annotations

import array
import gzip
import ipaddress
import json
import math
import os
import struct
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "p2pstream", "geo")
LANGS = {"en": "en", "th": "th", "ja": "ja", "ko": "ko", "zh": "zh_Hans", "zh_TW": "zh_Hant_TW", "vi": "vi", "id": "id"}
SCALE = 1000            # projected units (about -2.7..2.7 wide) kept as integers x 1000
DOT_STEP = 12           # the land's dot grid (the World view draws land as dots), in integer units: ~3.5 px apart
TOLERANCE = 1.2         # Douglas-Peucker, in those integer units: ~0.35 px with the whole world 1600 px wide
# places DB-IP names that Natural Earth draws as part of another country, or not at all: a point each (lat, lon)
POINTS = {"BQ": (12.18, -68.25), "BV": (-54.42, 3.36), "CC": (-12.16, 96.87), "CX": (-10.49, 105.62),
          "GF": (3.93, -53.13), "GI": (36.14, -5.35), "GP": (16.25, -61.58), "MQ": (14.64, -61.02),
          "RE": (-21.12, 55.54), "SJ": (78.22, 15.65), "TK": (-9.2, -171.85), "UM": (19.28, 166.65),
          "YT": (-12.83, 45.17), "AQ": (-75.0, 0.0), "EU": (50.0, 10.0), "AP": (15.0, 110.0)}


def equal_earth(lon: float, lat: float) -> tuple[int, int]:
    """Equal Earth (Šavrič, Patterson, Jenny 2018), y down, in integer units."""
    a1, a2, a3, a4 = 1.340264, -0.081106, 0.000893, 0.003796
    m = math.sqrt(3) / 2
    lam, phi = math.radians(lon), math.radians(lat)
    t = math.asin(m * math.sin(phi))
    t2 = t * t
    t6 = t2 * t2 * t2
    x = lam * math.cos(t) / (m * (a1 + 3 * a2 * t2 + t6 * (7 * a3 + 9 * a4 * t2)))
    y = t * (a1 + a2 * t2 + t6 * (a3 + a4 * t2))
    return round(x * SCALE), round(-y * SCALE)


def simplify(pts: list[tuple[int, int]], tol: float) -> list[tuple[int, int]]:
    """Douglas-Peucker on a closed ring (first point not repeated at the end)."""
    if len(pts) < 4:
        return pts
    keep = [False] * len(pts)
    keep[0] = keep[-1] = True
    stack = [(0, len(pts) - 1)]
    while stack:
        a, b = stack.pop()
        (x1, y1), (x2, y2) = pts[a], pts[b]
        dx, dy = x2 - x1, y2 - y1
        d2 = dx * dx + dy * dy
        best, at = -1.0, -1
        for i in range(a + 1, b):
            x, y = pts[i]
            if d2 == 0:
                dist = math.hypot(x - x1, y - y1)
            else:
                dist = abs(dy * x - dx * y + x2 * y1 - y2 * x1) / math.sqrt(d2)
            if dist > best:
                best, at = dist, i
        if best > tol:
            keep[at] = True
            stack += [(a, at), (at, b)]
    out = [p for p, k in zip(pts, keep) if k]
    dedup = [out[0]]
    for p in out[1:]:
        if p != dedup[-1]:
            dedup.append(p)
    return dedup


def inside(rings: list[list[tuple[int, int]]], x: float, y: float) -> bool:
    """Even-odd over every ring of a country (holes included)."""
    hit = False
    for r in rings:
        j = len(r) - 1
        for i in range(len(r)):
            (xi, yi), (xj, yj) = r[i], r[j]
            if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi:
                hit = not hit
            j = i
    return hit


def land_dots(shapes: dict, boxes: dict, points: dict) -> dict:
    """The dot grid over the land, per country: rows offset by half a step (a hex-like pattern). A country too
    small to hold a dot gets one at its place."""
    out = {}
    for code, rings in shapes.items():
        x0, y0, x1, y1 = boxes[code]
        dots = []
        row = int(y0 // DOT_STEP)
        while row * DOT_STEP <= y1:
            y = row * DOT_STEP
            shift = DOT_STEP / 2 if row % 2 else 0
            col = int((x0 - shift) // DOT_STEP)
            while col * DOT_STEP + shift <= x1:
                x = col * DOT_STEP + shift
                if x >= x0 and inside(rings, x, y):
                    dots += [round(x), y]
                col += 1
            row += 1
        out[code] = dots or list(points[code])
    for code, xy in points.items():
        out.setdefault(code, list(xy))
    return out


def graticule() -> list[list[int]]:
    """Meridians every 30 degrees and parallels every 30 (60 S to 60 N), as polylines."""
    lines = []
    for lon in range(-180, 181, 30):
        lines.append([v for lat in range(-60, 86, 5) for v in equal_earth(lon, lat)])
    for lat in (-60, -30, 0, 30, 60):
        lines.append([v for lon in range(-180, 181, 5) for v in equal_earth(lon, lat)])
    return lines


def area(ring: list[tuple[int, int]]) -> float:
    return abs(sum(x1 * y2 - x2 * y1 for (x1, y1), (x2, y2) in zip(ring, ring[1:] + ring[:1]))) / 2


def make_ip_table(src: str) -> tuple[bytes, list[str]]:
    v4: list[tuple[int, str]] = []
    v6: list[tuple[int, str]] = []
    with gzip.open(src, "rt", encoding="ascii") as f:
        for line in f:
            start, _end, cc = line.strip().split(",")
            cc = "" if cc == "ZZ" else cc
            ip = ipaddress.ip_address(start)
            if ip.version == 4:
                if not v4 or v4[-1][1] != cc:
                    v4.append((int(ip), cc))
            else:
                top = int(ip) >> 64                     # the /64 is plenty to place a host in a country
                if v6 and v6[-1][0] == top:
                    v6[-1] = (top, cc)                  # a range inside one /64: the later one wins
                elif not v6 or v6[-1][1] != cc:
                    v6.append((top, cc))
    codes = sorted({c for _, c in v4 + v6} - {""})
    index = {c: i + 1 for i, c in enumerate(codes)}     # 0 = not known
    a4 = array.array("I", [s for s, _ in v4])
    a6 = array.array("Q", [s for s, _ in v6])
    for a in (a4, a6):
        if sys.byteorder != "little":
            a.byteswap()
    body = (b"P2PG1" + struct.pack("<B", len(codes)) + "".join(codes).encode("ascii")
            + struct.pack("<II", len(v4), len(v6))
            + a4.tobytes() + bytes(index.get(c, 0) for _, c in v4)
            + a6.tobytes() + bytes(index.get(c, 0) for _, c in v6))
    print(f"ip table: {len(v4)} IPv4 + {len(v6)} IPv6 ranges, {len(codes)} countries, {len(body) // 1024} KB")
    return zlib.compress(body, 9), codes


def make_world(src: str, codes: list[str]) -> dict:
    from babel import Locale

    with open(src, encoding="utf-8") as f:
        features = json.load(f)["features"]
    shapes, points, boxes = {}, {}, {}
    for ft in features:
        p = ft["properties"]
        code = p["ISO_A2_EH"] if len(p["ISO_A2_EH"]) == 2 else p["ISO_A2"]
        if len(code) != 2:
            continue                                      # N. Cyprus, Somaliland, Siachen: no code of their own
        if code not in points:                            # a place even when no outline survives simplifying
            points[code] = equal_earth(p["LABEL_X"], p["LABEL_Y"])
        geom = ft["geometry"]
        polys = geom["coordinates"] if geom["type"] == "MultiPolygon" else [geom["coordinates"]]
        rings = []
        for poly in polys:
            for ring in poly:
                pts = [equal_earth(lon, lat) for lon, lat in ring[:-1]]
                s = simplify(pts, TOLERANCE)
                if len(s) >= 3:
                    rings.append(s)
        if not rings:
            continue
        biggest = max(rings, key=area)
        rings = [r for r in rings if r is biggest or area(r) > TOLERANCE * TOLERANCE * 4]
        if code == "AQ":                                  # no room for it: the map ends at ~60° south
            continue
        shapes.setdefault(code, []).extend(rings)
    for code, (lat, lon) in POINTS.items():
        points.setdefault(code, equal_earth(lon, lat))
    for code, rings in shapes.items():
        xs = [x for r in rings for x, _ in r]
        ys = [y for r in rings for _, y in r]
        boxes[code] = [min(xs), min(ys), max(xs), max(ys)]
    x0 = min(b[0] for b in boxes.values()); y0 = min(b[1] for b in boxes.values())
    x1 = max(b[2] for b in boxes.values()); y1 = max(b[3] for b in boxes.values())
    missing = [c for c in codes if c not in points]
    if missing:
        raise SystemExit(f"no place for {missing}: add them to POINTS")
    names = {}
    everyone = sorted(set(codes) | set(points))
    for lang, cldr in LANGS.items():
        terr = Locale.parse(cldr).territories
        names[lang] = {c: terr.get(c, c) for c in everyone}
    dots = land_dots(shapes, boxes, points)
    print(f"dots: {sum(len(d) // 2 for d in dots.values())}")
    print(f"world: {len(shapes)} shapes, {sum(len(r) for rs in shapes.values() for r in rs)} points, "
          f"{len(points)} places, bounds {x0},{y0} {x1},{y1}")
    return {"source": "Natural Earth 1:50m (public domain); names: Unicode CLDR",
            "bounds": [x0, y0, x1, y1],
            "shapes": {c: [[v for xy in r for v in xy] for r in rs] for c, rs in sorted(shapes.items())},
            "boxes": boxes,
            "points": {c: list(xy) for c, xy in sorted(points.items())},
            "dots": dict(sorted(dots.items())),
            "grid": graticule(),
            "names": names}


def main() -> None:
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    os.makedirs(OUT, exist_ok=True)
    packed, codes = make_ip_table(sys.argv[1])
    with open(os.path.join(OUT, "ip_country.bin"), "wb") as f:
        f.write(packed)
    world = make_world(sys.argv[2], codes)
    with open(os.path.join(OUT, "world.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(world, f, ensure_ascii=False, separators=(",", ":"))
    for name in ("ip_country.bin", "world.json"):
        print(name, os.path.getsize(os.path.join(OUT, name)) // 1024, "KB")


if __name__ == "__main__":
    main()
