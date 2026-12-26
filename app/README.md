# TORRENT-MEDIA-STREAM-PLAY app (v1.29.0)

The **P2P Stream Play** desktop app for Windows (macOS coming soon). Open a video with a magnet link or a
`.torrent` file, watch it while it downloads, and keep sharing it with other peers from the tray.
Use it only for content you own or are licensed to share. The project overview is in [../README.md](../README.md).

Until 2026-12-06 the project was called "P2P Edu". On the first start, `p2pstream/migrate.py` moves an old
install's data, settings and default downloads folder to the new name, and rewrites the saved paths.

Built separately from `../POC/` and never imports from it.

## Run (Windows, dev)

```
pip install -r requirements.txt
python -m p2pstream                 # or double-click "P2P Stream Play.bat"
python -m p2pstream "magnet:?xt=..." # open a video straight away
python -m pytest -q              # engine + picture tests, offline (~30 s, needs a display)
python tools/i18n.py --check     # rebuild translations after changing UI text
```

`vendor/mpv/libmpv-2.dll` is the libmpv build from shinchiro/mpv-winbuild-cmake (2026-12-04,
mpv v0.42.0-248). It is a **GPL** build: fine while the source is open, but a closed-source
release needs an LGPL libmpv build (`-Dgpl=false`) or a switch to libVLC.
On macOS put `libmpv.2.dylib` in `vendor/mpv/` (e.g. from Homebrew `mpv`).
It is stored with **Git LFS** (123 MB, over GitHub's 100 MB file limit): install Git LFS before cloning,
or run `git lfs pull` afterwards. Without it the file is a small text pointer and the player will not load.

## Build the Windows exe

```
pip install pyinstaller pillow
python tools/make_icon.py                      # after changing p2pstream/qml/logo.svg (the one logo file) -> assets/p2pstream.ico
python -m PyInstaller p2pstream.spec --noconfirm   # -> dist/TORRENT-MEDIA-STREAM-PLAY/TORRENT-MEDIA-STREAM-PLAY.exe
python tools/package.py            # -> dist/...-setup.exe (needs Inno Setup 6) and the portable .zip
```

- One folder (~284 MB, mostly libmpv 118 MB + Qt). Copy or zip **the whole `dist/TORRENT-MEDIA-STREAM-PLAY/` folder**;
  the exe alone won't run.
- The spec drops Qt modules the app doesn't use (WebEngine, 3D, Multimedia, PDF, unused Controls styles,
  `opengl32sw`). Adding a new QML import or Qt module? Check `DROP` in `p2pstream.spec` first.
- Dev screenshots: `P2PSTREAM_SCREENSHOT=out.png` (+ `P2PSTREAM_SCREENSHOT_WINDOW=1` to render the window itself,
  so other windows on screen don't get in; not for the player) and `P2PSTREAM_DEV_OPEN=details|limits|play|about|about:bottom`.
  Casting: `P2PSTREAM_DEV_SHOW=cast` opens the Cast menu, `P2PSTREAM_DEV_CAST=<part of a TV name or dlna>` casts
  to it (`P2PSTREAM_DEV_CAST_LEAD` ms before the shot).
- Display name `TORRENT-MEDIA-STREAM-PLAY` lives in `p2pstream/__init__.py` (`DISPLAY_NAME`, `TAGLINE`).
  `APP_NAME` / `ORG_NAME` ("P2P Stream Play") name the data, settings and downloads folders; changing them
  needs a migration (see `p2pstream/migrate.py`).
- No console in the windowed exe: Qt/QML warnings and Python tracebacks go to `p2pstream.log` in the data
  folder (`%APPDATA%\P2P Stream Play\P2P Stream Play`, or `$P2PSTREAM_PROFILE/data`), rotated at 2 MB.
- Not code-signed yet, so Windows SmartScreen warns on first run ("More info" -> "Run anyway").
- Version: `p2pstream/__init__.py` **and** `assets/version_info.txt`.

## Layout

| Path | What |
|---|---|
| `p2pstream/engine/` | No Qt. `session.py` (libtorrent settings), `library.py` (videos, resume data, `library.json`), `streamer.py` (HTTP + Range while downloading) |
| `p2pstream/mpvitem.py` | `MpvVideo` QML item: libmpv drawn through the OpenGL render API, plus the sound panel's data (`audioInfo`, `levels`). HDR / RTX mode (`nativeOutput`): mpv switches to `gpu-next` on Direct3D 11 in a native child window, with a transparent overlay window over it for the controls |
| `p2pstream/video.py` | No Qt. Names the picture from mpv's track and `video-params`: resolution class, HDR format (Dolby Vision, HDR10, HLG, SDR), codec, bit depth, frame rate, mastering peak, decoder; for HDR / RTX mode the RTX Video filter and what reaches the screen |
| `p2pstream/audio.py` | No Qt. Names the audio system and channel layout of a track, and reads per-channel levels from mpv's `astats` filter (`AF_METER`) |
| `p2pstream/backend.py` | The QObject the QML talks to (`backend` in QML) |
| `p2pstream/cast/` | No Qt. Cast to TV: `CastManager`, `dlna.py` (SSDP + SOAP), `chromecast.py` (pychromecast), `airplay.py` (pyatv, pairing) |
| `p2pstream/caster.py` | The QObject for casting (`caster` in QML), polls `CastManager` |
| `p2pstream/tray.py` | System tray: open, downloads folder, pause all sharing, quit |
| `p2pstream/engine/local.py` | No Qt. The user's own files and media folders: sorts a folder into films, series and albums; `LocalHandle` stands in for a torrent handle, `LocalStreamer` serves the files |
| `p2pstream/single.py` | One app per profile: a second start hands its magnet/`.torrent` to the running app (local socket) |
| `p2pstream/app.py` | Entry point: forces Qt Quick onto OpenGL, loads translations, wires everything |
| `p2pstream/qml/` | `Main`, `Sidebar`, `LibraryPage`, `LessonCard`, `Thumb`, `PlayerPage`, `SeekBar`, `AudioMeter` (the sound panel, with `VideoBadge` for the picture), `VideoInfoPanel` (V), `LimitMenu`, `VideoLimitMenu`, `WebSeedPanel`, `AboutDialog` (+ `team/` photos), `Theme` (design colours), `Icons.js` |
| `p2pstream/i18n/` | Generated `.ts`/`.qm` for en, th, ja, ko, zh, zh_TW, vi, id |
| `tools/translations.py` | The translation table (edit this, then run `tools/i18n.py`) |
| `tools/package.py` | Release files from `dist/`: the Setup (`installer.iss`, Inno Setup 6) and the portable zip |
| `tools/seed_lesson.py` | Dev: share a test file as the first seeder and print a magnet with `x.pe=127.0.0.1:port` |
| `tests/test_engine.py` | Offline E2E: magnet-only join, Range reads mid-download, resume after restart, mpv seeking ahead |
| `tests/test_cast.py` | Casting against a fake DLNA TV, subtitle conversion, the no-pull (firewall) error |
| `tests/test_local.py` | Own files and media folders: how a folder is sorted, nothing is deleted, new and missing files, a phone plays an episode |
| `tests/test_single.py` | A second start hands over its magnet to the running app |
| `tests/test_episodes.py` | A torrent with several videos: episode order, only the watched and next episodes download, positions per episode; an album's tracks |
| `tests/test_updater.py` | Updates against a fake GitHub: version order, release notes, the CHANGELOG sections for "What's new", a download that doesn't match its SHA-256 is thrown away, and the Updater's states |
| `tests/test_video.py` | The picture's names: 4K HDR10 HEVC, Dolby Vision, HLG and SDR files, wide films, bit depths and decoders; the RTX Video filter and the HDR output states |
| `tests/test_audio.py` | The sound panel: audio system and layout names (Atmos, DTS:X, 5.1.2), level parsing, and mpv's meter hearing a loud left and quiet right channel, Auto volume's filters and mpv evening out a quiet and a loud file, the Sound output list and mpv switching devices |
| `tests/test_storage.py` | The space limit pauses a download and lets it go on when lifted; moving videos to a new folder |
| `tests/test_xs.py` | A magnet with `xs=` and a web seed plays with no peer; another video's .torrent is refused; the address goes into the magnet; Save .torrent |
| `tests/test_peers.py` | The Peers page's rows for a seeder and a web seed; the Online card's counts |
| `tests/test_trackers.py` | The Trackers list against fake trackers: one hands out the seeder (the only way to it), one fails, one refuses; scrape counts; passkeys hidden; Save .torrent keeps the trackers |
| `tests/test_webseed.py` | A web seed alone streams a video (head and tail first); adding, keeping and removing one; its check says what is wrong |

Data: `%APPDATA%/P2P Stream Play/P2P Stream Play/` (`library.json`, `resume/*.resume`).
Downloads: `Videos/P2P Stream Play`. Settings: registry `HKCU\Software\P2P Stream Play`. `P2PSTREAM_PROFILE=<dir>` runs with a throwaway profile;
`P2PSTREAM_SCREENSHOT=<png>` saves the window after `P2PSTREAM_SCREENSHOT_DELAY` ms and quits.

## What the app does (1.29.0)

- Library: paste a magnet (Enter, or "Open" pastes from the clipboard), open or drop a `.torrent`,
  cards with live status, filters, "Continue watching", right-click menu
  (watch, open folder, copy magnet, pause/resume, remove, delete files).
- Player (mpv): play/pause, ±10 s, volume with boost to 200 %, speed, subtitle tracks
  (subtitles inside the torrent load by themselves, add `.srt`, size, timing), audio tracks and delay,
  snapshot (to Pictures, named after the video and the moment), fullscreen with auto-hiding controls, download drawer with a piece map.
  The seek bar shows what is downloaded. Seeking ahead fetches that part first.
  Watch position is saved and restored.
- Episodes: a torrent with several videos (a series, a course) plays them in name order. Next episode (`N`/`P`),
  Episodes menu (`E`), "Up next" with an 8-second countdown, per-episode positions. Only the current and next
  episodes download; tick others in the details dialog.
- Music: a torrent with no video plays its music files as tracks (track 1 first, straight on to the next, Tracks
  list). A file with no picture shows the music visualizer (`MusicVisualizer.qml`): Spectrum, Waveform, Sine wave,
  Ring or Terrain, from 16 bands measured by `audio.bands_filter`. The Tracks panel shows each track's download
  state and sound (`tags.py`: FLAC/MP3/WAV details), with a details card.
- Effects panel (`EffectsPanel.qml`), one page at a time: Equalizer… (Audio menu, Ctrl+E) = ten bands with presets
  (`audio.eq_filter`, moved live with `af-command`); Adjust picture… (Picture quality menu) =
  brightness/contrast/saturation/gamma/hue (`MpvVideo.imageAdjust`).
- Picture in picture (Ctrl+P, `Main.enterPip` / `leavePip`): the main window itself turns frameless and on top.
- AI control (`aiserver.py`, `aibridge.py`, `AiDialog.qml`): an MCP server on 127.0.0.1 with a key, off by default;
  an assistant looks at the library, runs the player and keeps playlists, at the level the owner picked.
- Windows media controls (`smtc.py`): the media flyout, lock screen and media keys (WinRT, `winrt-*` packages).
- Picture quality (✨ button, `U`): upscaling Standard / Sharp (mpv `ewa_lanczossharp`) /
  AMD FSR / NVIDIA Image Scaling / AI super resolution (FSRCNNX); the last three are GLSL shaders
  shipped in `vendor/shaders/` (sources, licenses and how they were checked in its README). Smooth motion = mpv interpolation with
  `video-sync=display-resample` at the screen's refresh rate. Both remembered in settings.
- Details and files (ⓘ on a card, or the hero): size, % and bytes done, time left, speeds, peers,
  bytes shared, added date, watch position, location; every file with its own progress. Untick a file
  to skip it (the video can't be skipped; skipped files stay skipped when streaming). Pause / continue,
  copy magnet, remove (keep files) or delete files.
- Speed limits: click the Online card (bottom left). Download and upload separately, remembered in
  settings. LAN peers are not limited (libtorrent's local peer class). "Don't upload" (upLimit -1) keeps every
  peer choked, LAN included: no unchoke slots, no allowed-fast pieces, and the local peer class stops ignoring
  the slot count. Turning it off reconnects the torrents, since libtorrent never unchokes those peers again.
- Per-video limits (`VideoLimitMenu`, details dialog and the player's drawer): `Lesson.down_limit` / `up_limit`
  in library.json (0 = follow the global limits), applied with `set_download_limit` / `set_upload_limit`.
- Web seeds (`WebSeedPanel`, details dialog): `Lesson.web_seeds` (the user's own; seeds from the torrent or the
  magnet are libtorrent's), `Library.add_web_seed` / `remove_web_seed` / `check_web_seed` (`probe_web_seed` asks
  for byte 0 of the file at the URL `seed_file_url` builds, BEP 19), `magnet_link` adds `ws=`.
- `xs=` (the .torrent's address): `Library.fetch_metadata` downloads it for a magnet without metadata (on add and
  on load), `same_torrent` checks the hash, then `set_metadata(info_section())`. `Lesson.torrent_url` +
  `set_torrent_url` / `check_torrent_url` for the creator (`magnet_link` adds it); `export_torrent` writes a
  .torrent with the web seeds (from resume data when v2 piece layers are missing).
- Peers (`PeersPage`: `PeerGraph` in 3D/2D + `WorldMap` + `PeerList`; from the sidebar's Online card and the details
  dialog's Peers tile, `Main.openPeers`): `Library.peers`
  turns `get_peer_info()` into rows (`peer_row`: address, program, speeds, how much it has, TCP/uTP/HTTP,
  encryption, who connected, where it was found); half-open connections are left out, a web seed shows its URL.
  `TrackerList` shows `Library.trackers`: `tracker_row` per `h.trackers()` entry (state, scrape counts, next
  announce) plus what the tracker alerts said (`tracker_log`: peers given, error, warning); `hide_secrets` hides
  passkeys.
  `totals()` adds `sending` / `receiving` for the card. `WorldMap` (World view, W) puts each peer in its country:
  `peer_row`'s `country` comes from `p2pstream/geo` (a DB-IP table in the app, looked up locally: nothing online),
  the map is `geo.world()` (Natural Earth shapes, CLDR names), made by `tools/make_geo.py`. The list, the map's
  panels and the LIVE feed show the country's flag (`Flag.qml`, PNGs made by `tools/make_flags.py`). Each program has its mark
  (`ClientBadge.qml`: the open-source programs' own icons, `tools/make_client_logos.py`, `qml/clients/README.md`).
- The Online card warns **"Others can't connect to you"** when no peer from the internet ever connects in
  (`engine/reach.py`), and says why (the provider's shared address / CGNAT, the router, or a firewall) and what to do.
- Cast to TV (`C`): DLNA, Chromecast and AirPlay (one-time PIN pairing). The player is the remote; "Stop casting
  and play here" carries on locally from the TV's position. Subtitles: a picked external SRT/VTT goes along to
  Chromecast (as WebVTT) and DLNA (SRT, `sec:CaptionInfoEx` for Samsung); none over AirPlay.
- Keeps sharing after the window closes (tray), restarts seeding from resume data on launch.
- 8 languages (Traditional Chinese from `tools/translations_zh_tw.py`), light / dark / match system.

## Gotchas

- PySide: keep Python references to objects returned from C++ virtuals
  (`createRenderer`, `createFramebufferObject`), or Qt gets a dangling pointer (heap corruption).
- mpv must get its render context **before** `loadfile`, or video output fails ("No render context set").
  `MpvVideo` holds the source until the first render.
- Free the mpv render context on Qt's render thread before `terminate()` (`MpvVideo.shutdown()`).
- `QQuickWindow.grabWindow()` hangs with the mpv item; grab the screen instead.
- Smooth motion needs mpv to know the display: `MpvVideo` sets `display-fps-override` from the
  screen and calls `report_swap()` on `QQuickWindow.frameSwapped` (render thread, DirectConnection).
- NVIDIA RTX Video Super Resolution (`vf=d3d11vpp=scaling-mode=nvidia`) does **not** work here:
  it needs D3D11 frames, and the OpenGL render API decodes via NVDEC/CUDA. It would need mpv's own
  D3D11 window (no QML overlay on top). Not done.
- `seekTo` must not wait for `duration`: right after `file-loaded` mpv may not have reported it.
- libtorrent 2.x can report `have_piece` before the data is on disk; the streamer checks
  each piece's SHA-1 before serving it.

## Not yet (next versions)

App menu bar (VLC style), settings screen (download folder, start with OS, speed limits),
"Share a video" (publish your own), code signing, macOS testing.
