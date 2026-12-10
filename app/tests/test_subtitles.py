"""How subtitles look (subtitles.py): a style kept in range, its mpv options, presets, and the phone's style reaching
the PC's encode (deck/hls.py), so a burned-in subtitle looks the way the phone set it."""
from p2pstream import subtitles
from p2pstream.deck import hls


def test_a_style_is_kept_in_range():
    s = subtitles.clean('{"size": 9, "color": "red", "back": "neon", "lift": -2, "font": "Georgia"}')
    assert (s["size"], s["color"], s["back"], s["lift"], s["font"]) == (2.5, "#FFFFFF", "none", 0.0, "Georgia")
    assert subtitles.clean("not json") == subtitles.DEFAULT
    assert subtitles.preset("yellow")["color"] == "#FFE14D" and subtitles.preset("nope") == subtitles.DEFAULT


def test_mpv_options():
    o = subtitles.mpv_options({"back": "box", "backColor": "#1b2a6b", "backOpacity": 0.5, "lift": 20, "force": True})
    assert o["sub-border-style"] == "background-box" and o["sub-back-color"] == "#801B2A6B"
    assert o["sub-pos"] == 80 and o["sub-ass-override"] == "force" and o["sub-font"] == "sans-serif"
    o = subtitles.mpv_options({"back": "shadow", "outline": 2})
    assert o["sub-border-style"] == "outline-and-shadow" and o["sub-outline-size"] == 3.0 and o["sub-shadow-offset"] > 0
    assert subtitles.mpv_options({})["sub-shadow-offset"] == 0.0


def test_presets_one_per_name():
    ps = subtitles.clean_presets([{"name": "Mine", "style": {}}, {"name": "Mine", "style": {"size": 2}}, {"name": " "}])
    assert [p["name"] for p in ps] == ["Mine"] and ps[0]["style"]["size"] == 2.0


def test_the_phone_style_goes_into_the_encode(tmp_path):
    info = {"video": True, "width": 1280, "height": 720, "fps": 24.0, "hdr": "", "duration": 60.0, "tracks": {}}
    h = hls.Hls("http://127.0.0.1:1/v", info, str(tmp_path), enc="libx264", sid=2, style={"color": "#FFE14D", "back": "box"})
    assert h.style["color"] == "#FFE14D"
    o = hls.sub_options(h)
    assert o["sub_color"] == "#FFE14D" and o["sub_border_style"] == "background-box"
    h.sid = 0
    assert hls.sub_options(h) == {}          # nothing burned in: nothing to style
