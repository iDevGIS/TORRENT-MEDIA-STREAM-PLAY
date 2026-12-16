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
    ("Details", "details", "viewer", "03e Film details · play / resume, add to a playlist, Share (a link to this video), what the PC has, file, more"),
    ("Paused", "paused", "viewer", "03c Open a video that is paused on the PC"),
    ("Pcs", "pcs", "viewer", "03f Your PCs · paired with several PCs, watch one at a time: switch, pair another, forget · each PC with the picture and colour it set for itself"),
    ("Player", "player", "viewer", "04a Player · watch while the PC downloads; Share by the title (a link to this video, episode and second); pictures along the seek bar (20 moments of the whole video, cut by the PC, for a video that is all there; while a finger drags, the picture of that moment follows it in a box with its time; none through the relay, for music or in a live room)"),
    ("Quality", "quality", "viewer", "04b Quality (ABR) and route"),
    ("Episodes", "episodes", "viewer", "04c Player · a series: every episode under the picture, like an album's tracks, with a still of each one watched"),
    ("Tracks", "tracks", "viewer", "04d Sound & subtitles · CC on the picture: the video's sound tracks and subtitles, subtitle files, Subtitle style"),
    ("SubStyle", "substyle", "viewer", "04e Subtitle style · the same style as the PC: presets and your own, font, size, colour, outline, shadow or box, height"),
    ("Remote", "remote", "remote", "05a Remote · Online card, stop/start, Add a video, Phones and Link, every video"),
    ("Peers", "peers", "remote", "05b Remote · one video's peers, live"),
    ("Limits", "limits", "remote", "05c Remote · speed limits on the PC"),
    ("AddVideo", "addvideo", "remote", "05d Remote · Add a video: paste a magnet link or choose a .torrent file on the phone, the PC downloads it"),
    ("People", "people", "remote", "05e Phones and Link · Phones: two tab tiles with their counts, Pair another phone, Remotes and Viewers as one card each"),
    ("PeopleLink", "link", "remote", "05f Phones and Link · Link: this PC's address, Invite someone (link or key), waiting invites, members, the Link switch"),
    ("PeopleLinkOff", "linkoff", "remote", "05g Phones and Link · Link is off: what Link is, Turn Link on"),
    ("PairPhone", "pairphone", "remote", "05h Pair another phone · the QR to scan, the code, the pairing link to share (tap the QR: a phone from outside asks first)"),
    ("Invite", "invite", "remote", "05i An invite · the link with its QR to share; an invite key is 8 letters and digits to read out"),
    ("DetailsRemote", "details", "remote", "05j Film details · Remote: Go live on the PC (End live while the room is on), stop / start on the PC"),
    ("Live", "live", "viewer", "06a Live room · audience: chat, heart, raise hand"),
    ("Stage", "stage", "viewer", "06b Live room · on stage: mic, camera, leave"),
    ("Settings", "settings", "viewer", "07a Settings · PC + role, theme, language, playback, notifications, privacy"),
    ("Language", "lang", "viewer", "07b Language · the desktop app's languages"),
    ("About", "about", "viewer", "07c About · version, updates, the PC's version, licenses"),
    ("Phones", "phones", "remote", "07d Phones on this PC · Remote: every phone, online / offline, OS, model, Deck build"),
    ("PhonesViewer", "phones", "viewer", "07e Phones on this PC · what a Viewer sees (its own phone only)"),
    ("Banners", "banners", "viewer", "08 In-app banners · update, offline, relay, ready, live, role"),
    ("PlHome", "plhome", "viewer", "09a Playlists · Home, scrolled down: the Playlists row after the rows by kind, a tile each (the others' say whose) and one to make another"),
    ("Playlists", "playlists", "viewer", "09b Playlists · this phone's own lists, then From others: a picture of the first covers, name, how many, whose"),
    ("Playlist", "playlist", "viewer", "09c One playlist · Play, Shuffle / Repeat, Crossfade with − / + (0 to 15 s), items in their order: a film, an episode, a song; a handle to move a row, × to take it out, one that is gone"),
    ("PlAdd", "pladd", "viewer", "09d Add to playlist · from a video's page (the whole video; a series goes in episode by episode) or the + on an episode or track row"),
    ("PlPlayer", "plplayer", "viewer", "09e Player · a playlist plays: its name and 2 of 12, Previous / Next, Shuffle / Repeat, the crossfade's − / + under it, its items in the order they play"),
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
    x = i * (W + GAP) + (80 if i >= 6 else 0) + (80 if i >= 11 else 0) + (80 if i >= 21 else 0) + (80 if i >= 23 else 0) + (80 if i >= 28 else 0) + (80 if i >= 29 else 0)
    for theme, y, suffix in (("light", 0, ""), ("dark", ROW_D, "Dark")):
        fn = f"{name}{suffix}.dc.html"
        open(f"{OUT}/{fn}", "w", encoding="utf-8", newline="\n").write(
            wrapper(f"{title} · {theme}", screen, role, theme))
        boards[fn] = {"x": x, "y": y, "w": W, "h": H, "title": title + ("" if theme == "light" else " · dark"), "is_interactive": True}
        order.append(fn)

span = x + W
PL_X = 29 * (W + GAP) + 80 * 6            # where the 09 Playlists boards start

# -- 10 Link on the web: the browser viewer (Web.dc.html), a phone and an iPad -------------------------------------
wp = OUT + "/Web.dc.html"
web = open(wp, encoding="utf-8").read()
if "__LOGO__" in web or "/*ART*/" in web:
    phone = open(p, encoding="utf-8").read()
    art = phone[phone.index("const tint = "):phone.index("function qr()")]
    art = phone[phone.index("const ART = {"):phone.index("const tint = ")] + art
    open(wp, "w", encoding="utf-8", newline="\n").write(web.replace("__LOGO__", logo).replace("/*ART*/", art.rstrip()))

WEB = [
    ("WebJoin", "join", "phone", "10a Link on the web · an invite link opened: name yourself, Join (the first browser becomes the member)"),
    ("WebKey", "key", "phone", "10b The invite was already used · asks for an invite key (the host makes one on the PC)"),
    ("WebGone", "gone", "phone", "10c The link no longer works · a new address on the PC, or this browser was removed"),
    ("WebOffline", "offline", "phone", "10d The PC isn't online · keeps trying"),
    ("WebLibrary", "library", "phone", "10e Library in a phone browser · the phone app's look: a hero whose slides fill story bars, the role chip, LIVE NOW, rows by kind under headings with their own picture and colour, the floating bar"),
    ("WebPlayer", "player", "phone", "10f Player in a phone browser · the phone app's player: the picture blurred behind, a Library pill, quality and CC chips, back and forward 10 s, Share (a link to this video, track and second), pictures along the seek bar as on the phone (a mouse over the bar shows that moment too), the route card as a beam of light, episode rows; an album shows mirrored sound bars over its cover; on a phone the whole page scrolls under the picture, which stays at the top"),
    ("WebMe", "me", "phone", "10g You · this browser's place: name, theme, Leave"),
    ("WebLibraryPad", "library", "tablet", "10h Library on an iPad · the same page, wider: rows become a grid"),
    ("WebPlayerPad", "player", "tablet", "10i Player on an iPad · episodes beside the picture"),
    ("WebJoinPad", "join", "tablet", "10j An invite on an iPad"),
    ("WebLive", "live", "phone", "10k The live room in a phone browser · a seat like a phone's: the PC's picture and sound, chat, hearts (the heart button, or two taps on the picture: a double tap never zooms the page); the host and the seats in a row, glass chat; the library shows LIVE NOW while the room is on"),
    ("WebLivePad", "live", "tablet", "10l The live room on an iPad · the chat beside the picture"),
    ("WebLists", "lists", "phone", "10m Playlists in a phone browser · the bar's Playlists tab: this browser's own lists, a field that names a new one, then From others"),
    ("WebPlist", "plist", "phone", "10n One playlist · Play, Shuffle / Repeat (words on a wide page), Crossfade with − / + on its own line, rename, delete; numbered rows moved by their handle"),
    ("WebPlAdd", "pladd", "phone", "10o Add to playlist · the sheet over the player: pick a list or name a new one"),
    ("WebQueue", "qplayer", "phone", "10p Player while a playlist plays · Previous / Next in place of the 10-second jumps, the playlist's line with Shuffle / Repeat and the crossfade's − / +, its items under the picture"),
    ("WebPlistPad", "plist", "tablet", "10q One playlist on an iPad · the modes say their names"),
]
WEB_Y = 3 * ROW_D + 200
wx = 0
for name, screen, size, title in WEB:
    w, h = (1024, 768) if size == "tablet" else (W, H)
    for theme, y, suffix in (("light", WEB_Y, ""), ("dark", WEB_Y + ROW_D, "Dark")):
        fn = f"{name}{suffix}.dc.html"
        html = wrapper(f"{title} · {theme}", screen, "viewer", theme)
        html = html.replace('<dc-import name="Phone" ', f'<dc-import name="Web" size="{size}" ').replace(' role="viewer"', "")
        html = html.replace("390px", f"{w}px").replace("844px", f"{h}px").replace('"width":390,"height":844', f'"width":{w},"height":{h}')
        open(f"{OUT}/{fn}", "w", encoding="utf-8", newline="\n").write(html)
        boards[fn] = {"x": wx, "y": y, "w": w, "h": h, "title": title + ("" if theme == "light" else " · dark"), "is_interactive": True}
        order.append(fn)
    wx += w + GAP
web_span = wx - GAP
boards["Phone.dc.html"] = {"x": 0, "y": 2 * ROW_D, "w": W, "h": H, "title": "Component · Phone (Tweaks: theme, screen, role)", "is_interactive": True}
order.append("Phone.dc.html")
boards["Web.dc.html"] = {"x": W + GAP + 290, "y": 2 * ROW_D, "w": W, "h": H, "title": "Component · Web (Tweaks: theme, screen, size)", "is_interactive": True}
order.append("Web.dc.html")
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
        "rowWL": {"x": 0, "y": WEB_Y - 250, "text": "LIGHT — Link on the web · Link members watch in a browser (phone, iPad, computer), nothing to install", "kind": "title1", "maxW": web_span},
        "rowWD": {"x": 0, "y": WEB_Y + ROW_D - 250, "text": "DARK — Link on the web", "kind": "title1", "maxW": web_span},
        "webAssume": {"x": -560, "y": WEB_Y, "w": 460, "size": "m", "fill": "blue", "text":
            "10 Link on the web — assumptions\n\n"
            "• A web page at link.idevgis.com/{host-key}: the PC's address, fixed until the host makes a new one. Viewer only: no Remote tab, no Live room yet\n"
            "• The address alone lets nobody in. An invite link (…#i=…, once, a day) makes the first browser a Link member: a token kept in that browser. A used link asks for an invite key the host makes on the PC (once, a day, 3 tries)\n"
            "• New address on the PC = this link is dead (10c) and every member needs a new invite\n"
            "• The same sealed tmsp/1 session as the phone app, through the relay; the picture comes straight from the PC (WebRTC, TURN when it must), as H.264 with Auto / 1080 / 720 / 480. No Original (a browser can't play every file)\n"
            "• One responsive page: a phone in portrait (390), an iPad (1024), a computer. The grey bar on top is the browser's own\n"
            "• The PC side is board 09 Link on the P2P Stream Play canvas\n"
            "• A share link opened in a chat program's own browser (LINE, Facebook, Instagram; 1.33.25): those keep links to themselves, so the phone never offers the app. The page then shows a bar on top: Have TMSP Deck on this phone? · Open in TMSP Deck (a tmsp://open/… link only the app answers) · ×. Not in Safari or Chrome. Links made from 1.33.25 carry ?openExternalBrowser=1 before the #: LINE hands those to the phone itself\n"
            "• Playlists (10m–10q, 1.33.17): a member's lists are its own, kept on the PC under the member; removing the member deletes them. Everyone's are seen and played (From others), only the owner changes one (1.37.0). An item is one file. The playing list is a snapshot taken at Play\n"
            "• Crossfade on the page (1.33.18): music is read whole into memory, so the next song is read ahead and a second sound plays the old song's tail down over the seconds set (0 to 15, 5 at first; 1.33.20); it works with any PC. Not in Safari on iPhone / iPad (a page can't set the volume there): no control either"},
        "webPlay": {"x": -560, "y": WEB_Y + ROW_D, "w": 460, "size": "m", "fill": "green", "text":
            "Play — what works\n\n"
            "• 10a: type a name → Join → library\n"
            "• 10b: type 8 letters or digits → Join with the key → library; fewer shows the wrong-key line\n"
            "• 10e / 10h: Resume or any tile → player · the bar's gear → You (10g) · the bar's Live or LIVE NOW → the room (10k)\n"
            "• 10f / 10i: play / pause · Library → library · Share copies a link to this video, track and second (#/video/track/seconds)\n"
            "• 10k / 10l: Library → library · two taps on the picture = a heart\n"
            "• 10g: System / Light / Dark switch the page · Leave → 10c\n"
            "• 10e: the bar's Playlists → 10m · a list → 10n · Play or a row → 10p · Shuffle and Repeat (all → one → off) toggle; Crossfade's − / + step a second and its middle switches it off and back, everywhere they show · 10o closes back to the player"},
        "rowL": {"x": 0, "y": -250, "text": "LIGHT — TMSP Deck mobile · phones watch from your PC (Draft 3 · settings, banners, see all, details, phones)", "kind": "title1", "maxW": span},
        "rowD": {"x": 0, "y": ROW_D - 250, "text": "DARK — TMSP Deck mobile · phones watch from your PC (Draft 3 · settings, banners, see all, details, phones)", "kind": "title1", "maxW": span},
        "assume": {"x": -560, "y": 0, "w": 460, "size": "m", "fill": "blue", "text":
            "Draft 1 — assumptions\n\n"
            "• One app for iOS + Android, 390×844 shown. It watches, controls and broadcasts the library that is already on your own PC: no search, no way to fetch torrents\n"
            "• Pairing as in the other Decks: scan the QR on the PC (Phones ▸ Pair a phone) or a one-time link (5 min). Your Wi-Fi first; from outside the home the relay carries the sealed session until a direct P2P (WebRTC) link is up, TURN when none gets through (built: 2a relay, 2b P2P)\n"
            "• Roles are set and changed only on the PC. New phones join as Viewer. A Remote can't change anyone's role, its own included\n"
            "• Viewer: watch only, the PC's state is read-only. It may open a video paused on the PC: only the parts played download, then it pauses again (pause-all and a full disk still win)\n"
            "• Remote adds the Remote tab: the desktop's Online card, stop/start per video, live peers, the PC's speed limits. A Remote also adds videos (a magnet link or a .torrent file from the phone), sends the PC live on a video and ends the room, and runs Phones and Link: pair, block or unpair phones, Link on or off, invites, members. Roles stay on the PC: no phone can make another a Remote\n"
            "• Watch = HLS with ABR (Auto/1080/720/480/audio), made on the PC only around the playhead; never stored on our servers\n"
            "• Live room: 4 stage seats (camera, voice, chat) + everyone else watches; raised hands go to the host on the PC; the film gets quieter while someone talks\n"
            "• Titles are Blender open movies (CC BY); peers use documentation addresses (203.0.113.x etc.)"},
        "play": {"x": -560, "y": ROW_D, "w": 460, "size": "m", "fill": "green", "text":
            "Play — what works (every board is the same prototype)\n\n"
            "• 03a: tap the code or Paste pairing link → Library with a \"Paired\" toast\n"
            "• 03b: the hero is a sharp picture drawing slowly closer; the bars under it fill and it turns every 7 s (tap a bar; swipe in the app): Resume → player · LIVE NOW card → room · a continue card → player · rows by kind (getting ready, series, movies; music as squares in the app), a badge only when not ready or new · Big Buck Bunny (paused on the PC) → 03c sheet → Watch anyway → player · See all → 03d · tabs\n"
            "• 03d: See all (from 03b) · Grid / List · type to search (empty state when nothing matches) · sort cycles Recent → A–Z → Size · chips filter\n"
            "• 03e: tap any poster (or ⓘ on the banner) → details · Play / Resume / Watch anyway · Remote gets Stop/Start on the PC · More on your PC → another film · back\n"
            "• Share (03e by Play, 04a by the title; 1.33.21): the phone's share sheet with the same link as the Link page's, link.idevgis.com/<the PC's address>#/video/track/seconds. A phone with TMSP Deck paired with that PC opens it in the app, at that second; any other opens the Link page (an invite is still needed there). The button shows only while Link is on at the PC: the address comes from it\n"
            "• 03f: the PC chip (▾) on 03b or Settings ▸ Switch PC → Your PCs: pick the other PC (the chip and Settings follow, with a toast) · Pair another PC → 03a · Forget moves on to the next PC · each PC shows the picture and colour set on it (PC Phones ▸ Edit, like a channel's logo) on the chip, in the list and in Settings; a PC from before shows the app's logo\n"
            "• 07d: Settings → Phones on this PC · All / Online / Offline · tap a phone to open its build, OS, model, connection · a Viewer sees only its own phone (07e)\n"
            "• 04: play/pause · the quality chip → sheet (04b): Auto, the sizes, Audio, Original (the file as it is); the chip and rate follow · ⌄ back. Built: the PC transcodes only around where you watch and the phone picks each 4 s segment's size; the route card says how the video comes: Direct (your Wi-Fi), P2P from outside the home (the top bar says P2P · ms, the card Peer to peer), Relay only for the library and controls when no P2P link gets through · 04c (a series, from Continue ▸ Caminandes): the picture, head and route stay put and only the Episodes list scrolls, like an album's tracks; each row is the show's picture with the episode's number, how far this phone watched, a tick once watched; one watched or whole on the PC shows its still (a frame the PC kept), its number in the corner\n"
            "• 04d: CC on the picture → Sound & subtitles: pick a sound track or a subtitle (the PC starts its picture again from there; subtitle files show over the picture) · Subtitle style → 04e\n"
            "• 04e: tap a preset: the subtitle on the picture above changes at once · your own presets have × · the same style as the PC, which draws a subtitle from the video in it when it re-encodes\n"
            "• 05a: big button stops/starts everything (amber + pulsing ring, numbers dimmed) · each video's round button · Limits → 05c, steps are tappable · a row → 05b peers · Add a video → 05d · Phones and Link → 05e · End live shows while the room a Remote started is on\n"
            "• 05d: Paste fills a magnet link (or type one starting magnet:) → Add this link → back with \"Added. The PC is getting it now.\" · Choose a .torrent file does the same (the phone's file picker in the app)\n"
            "• 05e: the two tiles are the tabs (Phones / Link) · Pair another phone → 05h · tap a phone → its sheet: Block for 15 minutes / 1 hour / 1 day / until unblocked, Unblock, Unpair this phone (the list and the counts follow) · This phone has no sheet · back → 05a\n"
            "• 05f: the address shares it · Invite link / Invite key → 05i and a new line under Waiting invites · a waiting invite → shows it again, × cancels it · a member → Block / Remove · the switch turns Link off → 05g\n"
            "• 05g: Turn Link on → 05f (members stayed)\n"
            "• 05h: tap the QR = a phone from outside the home asks: its name and three words → Allow (it joins the Viewers, with a toast) or Refuse (a new code) · outside the sheet closes it; the code dies with the sheet\n"
            "• 05i: the invite link with its QR; close it and tap Invite key (or the waiting key) for the key\n"
            "• 05j: Go live on the PC → toast, the button turns into End live (and 05a gets its End live); on another video it is dimmed while the room is on · Stop / Start on the PC\n"
            "• 06a: type and send, ♥, Raise → \"Try: host says yes\" → on stage (06b) · mic / camera toggle · Leave stage\n"
            "• 07a: System / Light / Dark switches the whole prototype · toggles flip · Language → 07b, pick one (the row shows it) · About → 07c, Check for updates\n\n"
            "Still static: value rows in Settings, seek, flip camera"},
        "plAssume": {"x": PL_X, "y": -960, "w": 460, "size": "m", "fill": "blue", "text":
            "09 Playlists — assumptions (1.33.17 – 1.37.0)\n\n"
            "• The lists are this phone's own. They are kept on the PC, under the phone, as its watch positions are: still there after the app is installed again; unpairing the phone deletes them. The PC, each phone and each browser have their own; everyone sees and plays everyone's (From others), and only the owner changes or deletes one: another's opens with no rename, delete, handle or × (1.37.0). With an older PC only its own show\n"
            "• An item is one file: a whole video, one episode, one song, mixed from any series and album. A series or an album put in whole goes in episode by episode, track by track. At most 50 lists, 500 items\n"
            "• A video that left the PC stays in the list, greyed (\"A video that is gone\"), and is stepped over\n"
            "• The phone plays the list: the order (Shuffle keeps what plays first), Repeat off / all / one. The playing list is a snapshot taken at Play\n"
            "• Crossfade (0 to 15 s, 5 at first, song into song only; − / + step a second, the middle switches between off and the length used last; 1.33.20): needs 1.33.18 on the PC, which keeps the ending song readable while the next starts; with an older PC the control is hidden. A PC from before playlists hides the whole feature\n"
            "• Icons are the PC's own paths (Icons.js): playlist, shuffle, repeat, repeatOne, crossfade, grip"},
        "plPlay": {"x": PL_X + 500, "y": -960, "w": 460, "size": "m", "fill": "green", "text":
            "Play — what works (09)\n\n"
            "• 03b (scroll down) / 09a: a tile → 09c · New playlist or See all → 09b\n"
            "• 09b: a list → 09c · + adds a line (naming it is a sheet in the app)\n"
            "• 09c: Play or a row → 09e · Shuffle and Repeat toggle (Repeat: all → one → off), the crossfade's − / + and middle work and the line under them says the result · × and the gone row answer with a toast · Rename / Delete are the app's sheets\n"
            "• 03e: the playlist button by Play → 09d · a list → back with \"Added to …\"\n"
            "• 09e: the pills toggle · ⌄ back\n\n"
            "Still static: dragging a row, Previous / Next"},
        "todo": {"x": -1080, "y": 0, "w": 460, "size": "m", "fill": "yellow", "text":
            "Next boards (desktop side, on the P2P Stream Play canvas)\n\n"
            "✓ 01 Phones: done, board 07 Phones on the desktop canvas (list, roles, pair, unpair)\n"
            "✓ 02 Go live: done, board 08 Go live on the desktop canvas (setup, on air, end)\n"
            "• 07 Partners (later): PCs in one home, load, who has which video"},
    },
}
open(f"{OUT}/canvas.json", "w", encoding="utf-8", newline="\n").write(json.dumps(canvas, indent=1, ensure_ascii=False))
print(len(boards), "boards; span", span)
