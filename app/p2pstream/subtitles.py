"""How subtitles look: one style (font, size, colour, outline, shadow or box behind, height on the picture), its mpv
options, and presets: built-in ones and the user's own (settings `subStyle` / `subPresets`, SubtitleStylePanel.qml).

The phone (TMSP Deck) keeps its own style and presets in the same shape (mobile/lib/ui/sub_style.dart) and sends its
style with `play`, so a subtitle the PC draws into the picture (HLS, deck/hls.py) looks the way the phone set it.
"""
from __future__ import annotations

import json
import re

DEFAULT = {
    "font": "",             # "" = the player's default sans-serif
    "size": 1.0,            # x mpv's size (0.5 to 2.5)
    "color": "#FFFFFF",
    "bold": False,
    "outline": 2.0,         # outline width, 0 to 5 (not shown with a box)
    "outlineColor": "#000000",
    "back": "none",         # none | shadow | box
    "backColor": "#000000",
    "backOpacity": 0.6,     # 0 to 1, for the shadow or the box
    "lift": 0,              # % of the picture height above the usual place, 0 to 40
    "force": False,         # also restyle subtitles that bring their own look (ASS/SSA)
}

# built-in presets: (id, style); the names are translated in QML (SubtitleStylePanel.presetName)
PRESETS = [
    ("default", {}),
    ("large", {"size": 1.35, "outline": 2.5}),
    ("yellow", {"color": "#FFE14D", "outline": 2.5}),
    ("box", {"back": "box", "backOpacity": 0.65, "outline": 0.0}),
    ("shadow", {"back": "shadow", "outline": 1.0, "backOpacity": 0.8}),
    ("cinema", {"color": "#F2F2F2", "size": 0.9, "outline": 1.5, "back": "shadow", "backOpacity": 0.5, "lift": 4}),
]

_HEX = re.compile(r"^#[0-9A-Fa-f]{6}$")


def clean(style) -> dict:
    """A whole style from anything (a dict, JSON text, a partial or broken one), every value in range."""
    if isinstance(style, str):
        try:
            style = json.loads(style) if style else {}
        except ValueError:
            style = {}
    if not isinstance(style, dict):
        style = {}
    out = dict(DEFAULT)

    def num(k, lo, hi):
        try:
            out[k] = min(hi, max(lo, float(style.get(k, DEFAULT[k]))))
        except (TypeError, ValueError):
            pass

    out["font"] = str(style.get("font") or "")[:80]
    num("size", 0.5, 2.5)
    num("outline", 0.0, 5.0)
    num("backOpacity", 0.0, 1.0)
    num("lift", 0.0, 40.0)
    for k in ("color", "outlineColor", "backColor"):
        v = str(style.get(k) or "")
        out[k] = v.upper() if _HEX.match(v) else DEFAULT[k]
    out["bold"] = bool(style.get("bold", False))
    out["force"] = bool(style.get("force", False))
    out["back"] = style.get("back") if style.get("back") in ("none", "shadow", "box") else "none"
    return out


def preset(pid: str) -> dict:
    return clean(dict(dict(PRESETS).get(pid, {})))


def _argb(rgb: str, alpha: float) -> str:
    """mpv's colour with alpha: #AARRGGBB."""
    return "#%02X%s" % (round(max(0.0, min(1.0, alpha)) * 255), rgb[1:])


def mpv_options(style) -> dict:
    """mpv's sub-* options for a style. The size is sub-scale on top of mpv's own (so `Bigger text` still works)."""
    s = clean(style)
    o = {
        "sub-font": s["font"] or "sans-serif",
        "sub-scale": round(s["size"], 2),
        "sub-color": s["color"],
        "sub-bold": s["bold"],
        "sub-outline-color": s["outlineColor"],
        "sub-pos": round(100 - s["lift"]),
        "sub-ass-override": "force" if s["force"] else "scale",
    }
    if s["back"] == "box":
        # the box is drawn around each line; the outline size is its padding
        o.update({"sub-border-style": "background-box", "sub-back-color": _argb(s["backColor"], s["backOpacity"]),
                  "sub-outline-size": 4.0, "sub-shadow-offset": 0.0})
    else:
        o.update({"sub-border-style": "outline-and-shadow", "sub-outline-size": round(s["outline"] * 1.5, 2),
                  "sub-shadow-offset": 2.5 if s["back"] == "shadow" else 0.0,
                  "sub-shadow-color": _argb(s["backColor"], s["backOpacity"])})
    return o


def clean_presets(raw) -> list[dict]:
    """The user's own presets: [{name, style}], names unique (the last kept), at most 24."""
    if isinstance(raw, str):
        try:
            raw = json.loads(raw) if raw else []
        except ValueError:
            raw = []
    out: dict[str, dict] = {}
    for p in raw if isinstance(raw, list) else []:
        if isinstance(p, dict) and str(p.get("name") or "").strip():
            name = str(p["name"]).strip()[:40]
            out.pop(name, None)
            out[name] = {"name": name, "style": clean(p.get("style"))}
    return list(out.values())[-24:]
