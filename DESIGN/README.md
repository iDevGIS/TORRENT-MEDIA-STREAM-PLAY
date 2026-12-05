# DESIGN — P2P Stream Play app interface (TORRENT-MEDIA-STREAM-PLAY)

The early boards (Draft 2–2.5) still use the first concept's words (lessons, teachers). The app now says "videos" and "peers".

Live canvas (Claude Design artifact): https://claude.ai/artifact/Ny41w5qQCr1jtdRiySk4eS

`project/` holds the canvas source exactly as published (`canvas.json` + one `.dc.html` per board).
Edit here, then republish these files to the same artifact.

**Draft 2 (2026-12-05):** a desktop program window (1280×800, Windows + macOS title bars) with a VLC-style player.

| Board | File | What it shows |
|---|---|---|
| 01 บทเรียนของฉัน | `Main.dc.html` | Sidebar, library cards with status, one field to open a lesson (magnet or drop a .torrent) |
| 01b ลากไฟล์มาวาง | `MainDrop.dc.html` | Whole-window drop overlay (`dropping` prop) |
| 02 ตัวเล่น | `Player.dc.html` | Video stage + controls: play, ±10 s, next, volume/mute (boost to 200%), speed, subtitles, audio track, picture, PiP, fullscreen. Seek bar shows downloaded ranges |
| 02b–02d menus | `PlayerSubs` / `PlayerAudio` / `PlayerSettings` | `menu` prop: subtitles (track, add .srt, size, delay, background), audio (track, boost, voice, delay), picture (aspect, snapshot, A–B, VLC) |
| 02e แผงการโหลด | `PlayerInfo.dc.html` | `drawer` prop: %, speeds, peers, piece map, keep sharing, files |
| 02f เต็มจอ | `PlayerFull.dc.html` | `full` prop: controls float over the video |
| 02g–02h ส่งไปทีวี | `PlayerCast` / `PlayerCasting` | `menu="cast"`: pick a TV (Chromecast / DLNA / AirPlay) · `casting="living"`: the video plays on the TV and the app becomes the remote |
| 03 System tray | `Tray.dc.html` (+ `TrayMenu`, `TrayToast`, `TrayMac`, `…Dark`) | 960×640 desktop corner. `view`: `panel` (left-click summary), `menu` (right-click native menu with speed-limit submenu), `toast` (first time the window is closed) |
| 04 เมนูโปรแกรม | `AppMenu.dc.html` (+ `AppMenuFile`, `…Subs`, `…Video`, `…Tools`, `…Dark`, `…ViewDark`, `…HelpDark`) | VLC-style menu bar: 8 menus, an icon and shortcut on every item, submenus. Props `open`, `sub`, `screen` (player / main), `theme`. Drawn over the real screen |
| 05 ภาษา | `MainEn`, `MainJa`, `MainKoDark`, `MainZh`, `MainViDark`, `MainId`, `MainLangPicker`, `AppMenuLang` | `lang` prop on `Main` and `WindowBar` (th / en / ja / ko / zh / vi / id). `langMenu` opens the 🌐 picker in the sidebar. Strings live in `STR` inside `Main.dc.html` |
| macOS | `PlayerMac`, `MainMacDark` | `os="mac"` title bar |
| 06 ไอคอนแอปใหม่ | `Icons.dc.html` (+ `IconsDark`) | 6 icon concepts for TORRENT-MEDIA-STREAM-PLAY (A Aurora, B Orbit, C Mosaic, D Stream, E Hex Mesh, F Neon Peers). Click a card to see it in the title bar, sidebar and taskbar. SVG source and generator: `DESIGN/icons/` (`python sheet.py out.png` renders every size on light and dark with Qt) |
| 06b ลูกผสม Orbit × Hex Mesh | `IconsMix.dc.html` (+ `IconsMixDark`) | 3 hybrids of B and E (G Hex Orbit, H Orbit Mesh, I Hex Pieces) next to the two originals; same click-to-preview. Source: `HYBRIDS` in `DESIGN/icons/icons.py`, render with `python sheet.py hybrids.png hybrids` |
| 06c Hex Orbit · mesh | `IconsMesh.dc.html` (+ `IconsMeshDark`) | Hex Orbit with the ring swapped for a 6-peer mesh around the play button: J/K mesh parallel to the hex edge, L/M rotated 30° with spokes into the play; K/M show two peers still joining. Source: `MESH_RING` in `icons.py`, `python sheet.py meshring.png mesh_ring` |
| 06d Orbit Mesh · play hub | `IconsPlay.dc.html` (+ `IconsPlayDark`) | H Orbit Mesh with the cyan centre dot turned into a play button: N play hub, O with peer-to-corner links, P bigger mesh + play. Source: `MESH_PLAY` / `mesh_play_center()` in `icons.py`, `python sheet.py meshplay.png mesh_play` |
| Component | `WindowBar.dc.html` | Title bar, props `theme`, `os`, `label`, `open`, `menus`, `lang` |

Every screen takes `theme` (`light` / `dark`) and `os` (`windows` / `mac`). The other boards are small
`<dc-import>` wrappers that only set props, the same pattern as the Desktop Deck UX/UI canvas.
