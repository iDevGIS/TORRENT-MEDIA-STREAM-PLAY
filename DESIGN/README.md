# DESIGN — P2P Stream Play app interface (TORRENT-MEDIA-STREAM-PLAY)

UI mockups for the desktop app. The boards use the current concept: "videos" and "peers" (the first concept,
"P2P Edu", talked about lessons and teachers). The boards default to English.

`project/` holds the board sources: `canvas.json` (the layout and notes) and one `.dc.html` per board.

## Offline viewer

Open `DESIGN/index.html` to see the whole canvas: pan, zoom, and click a board to use it.
Any `DESIGN/project/<Board>.dc.html` also opens on its own. Both work straight from disk (`file://`), or serve
the folder with `python -m http.server` inside `DESIGN/` and open http://localhost:8000/.

After editing a board or `canvas.json`, regenerate the bundle:

```
python DESIGN/tools/build_viewer.py
```

This writes `DESIGN/project/support.js` (every board + `canvas.json` + `viewer/dc-lite.js`). It is generated:
don't edit it by hand.

Some boards refer to images by `/_blob/<id>` URLs. `viewer/assets.json` maps each one to the
same file under `DESIGN/icons/`, so the viewer can show it offline. Add a line there when a board uses a new image.

## Boards

**Draft 2 (2026-12-05):** a desktop program window (1280×800, Windows + macOS title bars) with a VLC-style player.

| Board | File | What it shows |
|---|---|---|
| 01 My videos | `Main.dc.html` | The sidebar (the name on top and the foot stay: update card, theme, pin, language, version; the groups between scroll and fold: My library with the + that slides the add panel open, Phones, Link, Watch together, This PC, Network), the Continue watching card, the heading line (count, Groups, five-icon view switch) and the videos, which alone scroll. Props besides `theme` / `os` / `lang`: `view` (grid / tiles / list / details / tree), `groups`, `sort` (none / name / state / progress / size, Details), `wide` (a 1680 px window: every Details column), `data` (sample / films: Blender open movies), `mini` (none / video / music), `menu` (none / video), `fold` (none / library / phones / link / together / pc / network / several), `side` (top / bottom: where the sidebar's groups are scrolled to) |
| 01l–01p Library views | `MainIcons`, `MainList`, `MainDetails`, `MainDetailsWide`, `MainTree`, `MainGroups` (+ `…Dark` each) | `view`: Icons (small tiles), List (rows), Details (a table with sortable headings; 1280 px shows Name, Status, Progress, Size, Files, the 1680 px board adds Peers, Speed, Shared, Added), Tree (a series opens to episodes, an album to tracks). `groups`: Series / Movies / Music |
| 01q Mini player | `MainMini`, `MainMiniMusic` (+ `…Dark`) | `mini`: the Now playing card in the sidebar, over the foot. A video shows its picture, an album its cover; pause and close |
| 01r A video's menu | `MainVideoMenu` (+ `Dark`) | `menu="video"`: Watch, Go live, Details and files, Open folder, Copy magnet link, Pause, Remove from library, Remove and delete files |
| 01s Folded groups | `MainFold` (+ `Dark`) | `fold`: a group's name folds its body |
| 01b Drop a file | `MainDrop.dc.html` | Whole-window drop overlay (`dropping` prop) |
| 01g–01h Peers page | `PeersList.dc.html` / `Peers.dc.html` | The Online card or a video's Peers tile opens it, a page like the player. List: every peer under its video. Map: you, your videos and their peers in 3D (turns; drag to turn) or 2D, coloured by program, traffic dots on the links, a legend, the selected peer's card. Generated from a small force layout like the app's |
| 01i–01j Peers page: trackers, nobody yet | `PeersTrackers.dc.html` / `PeersEmpty.dc.html` | Trackers (T): each video's trackers with their state (working, asking, not working with the reason, not asked yet), how many peers each last gave, what it said, seeds · downloading from the last scrape and the next ask; a passkey in an address is hidden; Private videos say trackers only. Nobody yet: rings go out from you on the map, the words sit under you (what it looks through) with a way to the trackers |
| 02 Player | `Player.dc.html` | Video stage + controls: play, ±10 s, next, volume/mute (boost to 200%), speed, subtitles, audio track, picture, PiP, fullscreen. The seek bar shows downloaded ranges. A Go live chip sits left of the download pill (hidden while casting) |
| 02b–02d menus | `PlayerSubs` / `PlayerAudio` / `PlayerSettings` | `menu` prop: subtitles (track, add .srt, size, delay, background), audio (track, boost, voice, delay), picture (aspect, snapshot, A–B, VLC) |
| 02e Download panel | `PlayerInfo.dc.html` | `drawer` prop: %, speeds, peers, piece map, keep sharing, files |
| 02f Fullscreen | `PlayerFull.dc.html` | `full` prop: controls float over the video |
| 02g–02h Cast to TV | `PlayerCast` / `PlayerCasting` | `menu="cast"`: pick a TV (Chromecast / DLNA / AirPlay) · `casting="living"`: the video plays on the TV and the app becomes the remote |
| 02s Subtitle style | `PlayerSubStyle` / `PlayerSubStyleDark` | `effects="subs"`, `subpreset` (default / large / yellow / box / shadow / cinema / mine): the Subtitles menu's Subtitle style… opens it in the Effects slot (SubtitleStylePanel.qml); presets, font, size, colour, outline, shadow or box, height; the subtitle on the video follows. The 02j Episodes boards show each watched episode's still; 02q Sound effects has the live spectrum faintly behind the bands |
| 03 System tray | `Tray.dc.html` (+ `TrayMenu`, `TrayToast`, `TrayMac`, `…Dark`) | 960×640 desktop corner. `view`: `panel` (left-click summary), `menu` (right-click native menu with speed-limit submenu), `toast` (first time the window is closed) |
| 04 App menu | `AppMenu.dc.html` (+ `AppMenuFile`, `…Subs`, `…Video`, `…Tools`, `…Dark`, `…ViewDark`, `…HelpDark`) | VLC-style menu bar: 8 menus, an icon and shortcut on every item, submenus. Props `open`, `sub`, `screen` (player / main), `theme`. Drawn over the real screen |
| 05 Languages | `MainTh`, `MainJa`, `MainKoDark`, `MainZh`, `MainViDark`, `MainId`, `MainLangPicker`, `AppMenuLang` | `lang` prop on `Main` and `WindowBar` (en / th / ja / ko / zh / vi / id, default `en`). `langMenu` opens the 🌐 picker at the foot of the sidebar. Strings live in `STR` inside `Main.dc.html` |
| macOS | `PlayerMac`, `MainMacDark` | `os="mac"` title bar |
| 06 New app icon | `Icons.dc.html` (+ `IconsDark`) | 6 icon concepts for TORRENT-MEDIA-STREAM-PLAY (A Aurora, B Orbit, C Mosaic, D Stream, E Hex Mesh, F Neon Peers). Click a card to see it in the title bar, sidebar and taskbar. SVG source and generator: `DESIGN/icons/` (`python sheet.py out.png` renders every size on light and dark with Qt) |
| 06b Hybrids · Orbit × Hex Mesh | `IconsMix.dc.html` (+ `IconsMixDark`) | 3 hybrids of B and E (G Hex Orbit, H Orbit Mesh, I Hex Pieces) next to the two originals; same click-to-preview. Source: `HYBRIDS` in `DESIGN/icons/icons.py`, render with `python sheet.py hybrids.png hybrids` |
| 06c Hex Orbit · mesh | `IconsMesh.dc.html` (+ `IconsMeshDark`) | Hex Orbit with the ring swapped for a 6-peer mesh around the play button: J/K mesh parallel to the hex edge, L/M rotated 30° with spokes into the play; K/M show two peers still joining. Source: `MESH_RING` in `icons.py`, `python sheet.py meshring.png mesh_ring` |
| 06d Orbit Mesh · play hub | `IconsPlay.dc.html` (+ `IconsPlayDark`) | H Orbit Mesh with the cyan centre dot turned into a play button: N play hub (N+ gel button), O with peer-to-corner links, P bigger mesh + play, and the glass variants Q (violet, ✓ in use in the app), Q− (smaller ▶) and R (cyan). Source: `MESH_PLAY` / `mesh_play_center()` in `icons.py`, `python sheet.py meshplay.png mesh_play` |
| 10 Playlists | `Playlists.dc.html` (+ `PlaylistsDark`, `PlaylistsQueue`, `PlaylistsPick`, `PlaylistsTree`, `…Dark` each) | `view`: `page` (the Playlists page: the lists on the left with mosaic covers, the open one with Play / Shuffle / Repeat / Crossfade (− / +, 0 to 15 s; the middle switches it off and back) / Rename / Delete and its rows: handle, number, cover, title, where it is from, length, ×; a row not downloaded yet and one that left the library), `queue` (10a: the player while a list plays: Previous / Next, the playlist button, the list in the drawer slot with Shuffle, Repeat and the crossfade control), `pick` (10b: the Add to playlist dialog), `tree` (10c: the library's Tree view, where every track and episode row has its own Add to playlist button). Covers are drawn gradients, the data is open movies and a made-up album |
| Component | `WindowBar.dc.html` | Title bar, props `theme`, `os`, `label`, `open`, `menus`, `lang` |

Every screen takes `theme` (`light` / `dark`) and `os` (`windows` / `mac`). The other boards are small
`<dc-import>` wrappers that only set props, the same pattern as the Desktop Deck UX/UI canvas.
