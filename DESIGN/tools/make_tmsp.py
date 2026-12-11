import json, os, re, sys

REPO = "d:/AI-JOB-2027/TORRENT-MEDIA-STREAM-PLAY/DESIGN"
OUT = REPO + "/tmsp-deck/project"

# logo from the desktop board
main = open(REPO + "/project/Main.dc.html", encoding="utf-8").read()
logo = re.search(r"const LOGO_SRC = '([^']*)'", main).group(1)
p = OUT + "/Phone.dc.html"
src = open(p, encoding="utf-8").read()
if "__LOGO__" in src:
    open(p, "w", encoding="utf-8", newline="\n").write(src.replace("__LOGO__", logo))

SCREENS = [
    ("Pair", "pair", "viewer", "03a Pair · scan the QR on your PC (tap the code)"),
    ("Library", "library", "viewer", "03b Library · Viewer · swipeable hero (continue / new / downloading / series), live now, continue, rows by kind"),
    ("All", "all", "viewer", "03d See all · every video on the PC: grid / list, search, filter, sort"),
    ("Details", "details", "viewer", "03e Film details · play / resume, what the PC has, file, more"),
    ("Paused", "paused", "viewer", "03c Open a video that is paused on the PC"),
    ("Pcs", "pcs", "viewer", "03f Your PCs · paired with several PCs, watch one at a time: switch, pair another, forget · each PC with the picture and colour it set for itself"),
    ("Player", "player", "viewer", "04a Player · watch while the PC downloads"),
    ("Quality", "quality", "viewer", "04b Quality (ABR) and route"),
    ("Episodes", "episodes", "viewer", "04c Player · a series: every episode under the picture, like an album's tracks, with a still of each one watched"),
    ("Tracks", "tracks", "viewer", "04d Sound & subtitles · CC on the picture: the video's sound tracks and subtitles, subtitle files, Subtitle style"),
    ("SubStyle", "substyle", "viewer", "04e Subtitle style · the same style as the PC: presets and your own, font, size, colour, outline, shadow or box, height"),
    ("Remote", "remote", "remote", "05a Remote · Online card, stop/start, every video"),
    ("Peers", "peers", "remote", "05b Remote · one video's peers, live"),
    ("Limits", "limits", "remote", "05c Remote · speed limits on the PC"),
    ("Live", "live", "viewer", "06a Live room · audience: chat, heart, raise hand"),
    ("Stage", "stage", "viewer", "06b Live room · on stage: mic, camera, leave"),
    ("Settings", "settings", "viewer", "07a Settings · PC + role, theme, language, playback, notifications, privacy"),
    ("Language", "lang", "viewer", "07b Language · the desktop app's languages"),
    ("About", "about", "viewer", "07c About · version, updates, the PC's version, licenses"),
    ("Phones", "phones", "remote", "07d Phones on this PC · Remote: every phone, online / offline, OS, model, Deck build"),
    ("PhonesViewer", "phones", "viewer", "07e Phones on this PC · what a Viewer sees (its own phone only)"),
    ("Banners", "banners", "viewer", "08 In-app banners · update, offline, relay, ready, live, role"),
]

def wrapper(title, screen, role, theme):
    return f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>{title}</title>
<script src="./support.js"></script>
</head>
<body>
<x-dc>
<helmet>
<style>
html,body{{margin:0;overflow:hidden}}
</style>
</helmet>
<div style="width: 390px; height: 844px">
<dc-import name="Phone" theme="{theme}" screen="{screen}" role="{role}" hint-size="390px,844px"></dc-import>
</div>
</x-dc>
<script type="text/x-dc" data-dc-script data-props='{{"$preview":{{"width":390,"height":844}}}}'>
class Component extends DCLogic {{
  renderVals() {{
    return {{}};
  }}
}}
</script>
</body>
</html>
"""

W, H, GAP = 390, 844, 90
ROW_D = H + 360
boards, order = {}, []
for i, (name, screen, role, title) in enumerate(SCREENS):
    x = i * (W + GAP) + (80 if i >= 6 else 0) + (80 if i >= 11 else 0) + (80 if i >= 14 else 0) + (80 if i >= 16 else 0) + (80 if i >= 21 else 0)
    for theme, y, suffix in (("light", 0, ""), ("dark", ROW_D, "Dark")):
        fn = f"{name}{suffix}.dc.html"
        open(f"{OUT}/{fn}", "w", encoding="utf-8", newline="\n").write(
            wrapper(f"{title} · {theme}", screen, role, theme))
        boards[fn] = {"x": x, "y": y, "w": W, "h": H, "title": title + ("" if theme == "light" else " · dark"), "is_interactive": True}
        order.append(fn)

span = x + W
boards["Phone.dc.html"] = {"x": 0, "y": 2 * ROW_D, "w": W, "h": H, "title": "Component · Phone (Tweaks: theme, screen, role)", "is_interactive": True}
order.append("Phone.dc.html")
boards["Poster.dc.html"] = {"x": W + GAP, "y": 2 * ROW_D, "w": 200, "h": 300, "title": "Component · Poster artwork (drawn per film)"}
order.append("Poster.dc.html")
canvas = {
    "v": 3,
    "createdOnFiles": {"v": 1, "at": "2026-12-09T12:00:00Z"},
    "title": "TMSP Deck — Mobile UX/UI (Phase 1)",
    "launch": {"view": "canvas"},
    "pages": [],
    "boards": boards,
    "order": order,
    "designSystems": [],
    "notes": {
        "rowC": {"x": 0, "y": 2 * ROW_D - 250, "text": "Component", "kind": "title1", "maxW": 1200},
        "rowL": {"x": 0, "y": -250, "text": "LIGHT — TMSP Deck mobile · phones watch from your PC (Draft 3 · settings, banners, see all, details, phones)", "kind": "title1", "maxW": span},
        "rowD": {"x": 0, "y": ROW_D - 250, "text": "DARK — TMSP Deck mobile · phones watch from your PC (Draft 3 · settings, banners, see all, details, phones)", "kind": "title1", "maxW": span},
        "assume": {"x": -560, "y": 0, "w": 460, "size": "m", "fill": "blue", "text":
            "Draft 1 — assumptions\n\n"
            "• One app for iOS + Android, 390×844 shown. It watches, controls and broadcasts the library that is already on your own PC: no search, no way to fetch torrents\n"
            "• Pairing as in the other Decks: scan the QR on the PC (Phones ▸ Pair a phone) or a one-time link (5 min). Your Wi-Fi first; from outside the home the relay carries the sealed session until a direct P2P (WebRTC) link is up, TURN when none gets through (built: 2a relay, 2b P2P)\n"
            "• Roles are set and changed only on the PC. New phones join as Viewer. A Remote can't change anyone's role, its own included\n"
            "• Viewer: watch only, the PC's state is read-only. It may open a video paused on the PC: only the parts played download, then it pauses again (pause-all and a full disk still win)\n"
            "• Remote adds the Remote tab: the desktop's Online card, stop/start per video, live peers, the PC's speed limits\n"
            "• Watch = HLS with ABR (Auto/1080/720/480/audio), made on the PC only around the playhead; never stored on our servers\n"
            "• Live room: 4 stage seats (camera, voice, chat) + everyone else watches; raised hands go to the host on the PC; the film gets quieter while someone talks\n"
            "• Titles are Blender open movies (CC BY); peers use documentation addresses (203.0.113.x etc.)"},
        "play": {"x": -560, "y": ROW_D, "w": 460, "size": "m", "fill": "green", "text":
            "Play — what works (every board is the same prototype)\n\n"
            "• 03a: tap the code or Paste pairing link → Library with a \"Paired\" toast\n"
            "• 03b: the hero is a sharp picture drawing slowly closer; the bars under it fill and it turns every 7 s (tap a bar; swipe in the app): Resume → player · LIVE NOW card → room · a continue card → player · rows by kind (getting ready, series, movies; music as squares in the app), a badge only when not ready or new · Big Buck Bunny (paused on the PC) → 03c sheet → Watch anyway → player · See all → 03d · tabs\n"
            "• 03d: See all (from 03b) · Grid / List · type to search (empty state when nothing matches) · sort cycles Recent → A–Z → Size · chips filter\n"
            "• 03e: tap any poster (or ⓘ on the banner) → details · Play / Resume / Watch anyway · Remote gets Stop/Start on the PC · More on your PC → another film · back\n"
            "• 03f: the PC chip (▾) on 03b or Settings ▸ Switch PC → Your PCs: pick the other PC (the chip and Settings follow, with a toast) · Pair another PC → 03a · Forget moves on to the next PC · each PC shows the picture and colour set on it (PC Phones ▸ Edit, like a channel's logo) on the chip, in the list and in Settings; a PC from before shows the app's logo\n"
            "• 07d: Settings → Phones on this PC · All / Online / Offline · tap a phone to open its build, OS, model, connection · a Viewer sees only its own phone (07e)\n"
            "• 04: play/pause · the quality chip → sheet (04b): Auto, the sizes, Audio, Original (the file as it is); the chip and rate follow · ⌄ back. Built: the PC transcodes only around where you watch and the phone picks each 4 s segment's size; the route card says how the video comes: Direct (your Wi-Fi), P2P from outside the home (the top bar says P2P · ms, the card Peer to peer), Relay only for the library and controls when no P2P link gets through · 04c (a series, from Continue ▸ Caminandes): the picture, head and route stay put and only the Episodes list scrolls, like an album's tracks; each row is the show's picture with the episode's number, how far this phone watched, a tick once watched; one watched or whole on the PC shows its still (a frame the PC kept), its number in the corner\n"
            "• 04d: CC on the picture → Sound & subtitles: pick a sound track or a subtitle (the PC starts its picture again from there; subtitle files show over the picture) · Subtitle style → 04e\n"
            "• 04e: tap a preset: the subtitle on the picture above changes at once · your own presets have × · the same style as the PC, which draws a subtitle from the video in it when it re-encodes\n"
            "• 05a: big button stops/starts everything (amber + pulsing ring, numbers dimmed) · each video's round button · Limits → 05c, steps are tappable · a row → 05b peers\n"
            "• 06a: type and send, ♥, Raise → \"Try: host says yes\" → on stage (06b) · mic / camera toggle · Leave stage\n"
            "• 07a: System / Light / Dark switches the whole prototype · toggles flip · Language → 07b, pick one (the row shows it) · About → 07c, Check for updates\n\n"
            "Still static: value rows in Settings, seek, flip camera"},
        "todo": {"x": -1080, "y": 0, "w": 460, "size": "m", "fill": "yellow", "text":
            "Next boards (desktop side, on the P2P Stream Play canvas)\n\n"
            "✓ 01 Phones: done, board 07 Phones on the desktop canvas (list, roles, pair, unpair)\n"
            "✓ 02 Go live: done, board 08 Go live on the desktop canvas (setup, on air, end)\n"
            "• 07 Partners (later): PCs in one home, load, who has which video"},
    },
}
open(f"{OUT}/canvas.json", "w", encoding="utf-8", newline="\n").write(json.dumps(canvas, indent=1, ensure_ascii=False))
print(len(boards), "boards; span", span)
