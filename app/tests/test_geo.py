"""The World view's data: an address's country from the table in the app (looked up here, nothing is sent), and
the world map's shapes, places and names in every language of the app."""
from __future__ import annotations

import json

from p2pstream import geo
from p2pstream.backend import LANG_CODES


def test_country_of_an_address():
    assert geo.country("8.8.8.8") == "US"                 # stable for years in every IP table
    assert geo.country("::ffff:8.8.8.8") == "US"          # IPv4 in IPv6
    assert geo.country("203.150.0.1") == "TH"
    assert geo.country("133.11.0.1") == "JP"              # the University of Tokyo's block
    assert geo.country("2001:200::1") == "JP"             # WIDE (IPv6)
    for nowhere in ("127.0.0.1", "192.168.1.20", "10.0.0.5", "::1", "fe80::1", "2001:db8::1", "tracker.example.org", ""):
        assert geo.country(nowhere) == "", nowhere


def test_world_map_has_every_country_named():
    codes, *_ = geo._load()
    assert len(codes) > 240
    for lang in LANG_CODES:
        w = json.loads(geo.world(lang))
        assert len(w["shapes"]) > 200 and w["bounds"][2] > w["bounds"][0]
        for code in codes[1:]:                             # every country the table can give has a place and a name
            assert code in w["points"] and w["names"].get(code), (lang, code)
    assert json.loads(geo.world("th"))["names"]["TH"] == "ไทย"
    assert json.loads(geo.world("xx"))["names"]["TH"] == "Thailand"     # unknown language: English


def test_land_dots_shrink_as_you_zoom_in():
    sizes = [geo.dot_size(k) for k in range(geo.DOT_LEVELS)]
    assert sizes[0] == 2 and all(a > b for a, b in zip(sizes, sizes[1:]))
    for k in (0, geo.DOT_LEVELS - 1):
        dots = json.loads(geo.world_dots(k))
        assert len(dots) > 200 and dots["TH"].startswith("M") and f"h{2 * sizes[k]:g}v" in dots["TH"]
    assert geo.world_dots(99) == geo.world_dots(geo.DOT_LEVELS - 1)
