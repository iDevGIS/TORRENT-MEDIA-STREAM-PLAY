# CLAUDE.md: P2P Stream Play (TORRENT-MEDIA-STREAM-PLAY)

Guidance for Claude Code (and any contributor) working in this repository.

**P2P Stream Play** lets you watch videos over BitTorrent while they download and then keep sharing them,
with no central server. Every viewer is also a source. The desktop app is called **TORRENT-MEDIA-STREAM-PLAY**.
The project overview is in `README.md`, and the history of changes is in `CHANGELOG.md`.

> **Scope:** this app is only for content you own or are licensed to share: your own recordings, a creator's own
> releases, or open-licensed films. Do not add features meant to find, fetch or stream pirated material.
> Never commit `.torrent` files (`*.torrent` is in `.gitignore`), because third-party torrents can contain
> private tracker passkeys. To test, use torrents you make yourself (the tests do this), or legal ones such as the
> Ubuntu ISO or the Blender open movies (Big Buck Bunny, Sintel).

## The app (`app/`, v1.39.0)
Python 3.12, PySide6 6.12 (QML), libtorrent 2.1.3 and libmpv (python-mpv 1.0.8). The file
`app/vendor/mpv/libmpv-2.dll` is a GPL build of libmpv and is stored in Git LFS. Read `app/README.md` first:
it covers the layout, the commands and the gotchas.
```
cd app
python -m p2pstream              # run (P2PSTREAM_PROFILE=<dir> runs with a throwaway profile)
python -m pytest -q              # must print 184 passed
python tools/i18n.py --check     # after changing any qsTr()/translate() text
python tools/make_icon.py        # after changing p2pstream/qml/logo.svg
python tools/make_mobile_icons.py # same: TMSP Deck's icons (iOS full squares, Android adaptive) from logo.svg
python -m PyInstaller p2pstream.spec --noconfirm   # Windows build -> dist/TORRENT-MEDIA-STREAM-PLAY/
python tools/package.py           # release files: -setup.exe (Inno Setup, installer.iss) + portable .zip
python tools/version.py --set 1.39.0   # a new version: writes it for Windows, Android and iOS (see below)
```
- **One version everywhere:** `__version__` in `p2pstream/__init__.py` is the only source. The build number comes
  from it (`build_number`: 1.19.0 → 11900, major·10000 + minor·100 + patch, so minor and patch stay under 100 and the
  build only goes up). `tools/version.py --sync` writes the exe's resource (`assets/version_info.txt`, stuck at 1.5.2
  before), `mobile/pubspec.yaml` (`1.19.0+11900`: Android versionCode/Name, iOS CFBundleVersion/ShortVersionString)
  `mobile/lib/version.dart` and the web page's `link/_/version.js`. `tests/test_version.py` and `tools/package.py` refuse versions out of step. A phone-only
  fix still bumps the PC app too: that is the point (เฮีย: "คุมง่าย").
- **UI text:** English source strings go in QML `qsTr()`. Translations for th, ja, ko, zh, vi and id live in
  `app/tools/translations.py`; Traditional Chinese (`zh_TW`, Taiwan wording) in `app/tools/translations_zh_tw.py`.
  `python tools/zh_tw_draft.py` drafts its rows for new strings from the zh column (Windows `LCMapStringEx` +
  a Taiwan word list); check them before pasting. Say "videos" and "peers", not "lessons", "teachers" or "students".
- **Tests** use ports 46893–46898. Keep dev seeders such as `tools/seed_lesson.py` on port 6893, away from them.
  `app/pytest.ini` turns pytest's **faulthandler off**. mpv's Lua scripts raise and then catch LuaJIT SEH exceptions
  (`0xe24c4a02`), and faulthandler dumps every running thread on each one. That dump killed about 1 run in 10 with an
  access violation in a random place. Don't turn it back on to chase a crash: use `python -X faulthandler` once instead.
- **Names:** `APP_NAME` / `ORG_NAME` ("P2P Stream Play") name the data, settings and downloads folders.
  Changing them needs a migration like `p2pstream/migrate.py`, which moved installs from the first name, "P2P Edu".
  That old name survives only in `POC/` and in code names such as `Lesson`.
- **Before you build or delete `app/dist/`**, check that the exe is not running (`tasklist` on Windows).
  A running copy locks its files. If one is running, build with `--distpath dist-next` instead.

## How streaming works
1. Wait for the metadata, then pick the video (`pick_video`). Ignore the `.pad/` files that v2/hybrid torrents add,
   and samples/trailers. **Several videos of similar size** (a series, a course): they are episodes in name order
   ("Ep 2" before "Ep 10"); play the first, or the one the user picked (`Lesson.episode`). Otherwise the largest.
   `plan_priorities` downloads only the current episode, the next one and episodes ticked in the details dialog
   (`Lesson.wanted`), never the whole season. Watch positions are kept per episode (`Lesson.episodes`).
   Every other file gets priority 0, and `sequential_download` is turned on.
2. The head pieces and the tail pieces (the last 2 MB) get deadlines first, because the MP4/MOV `moov` and the MKV
   cues live there. The player gets the URL only once the head and the last piece are in, so `head_ready()` sets those
   deadlines again on every check: deadlines set once were lost when the torrent was already downloading.
3. A local HTTP server on `127.0.0.1:<random>` serves the file with Range support (`a-b`, `a-`, `-n`, and 416 for
   bad ranges). Each read maps the file offset to a piece, sets deadlines on the next pieces, waits for the piece,
   and checks its SHA-1 before serving it, because libtorrent 2.x can report a piece before its data is on disk.
4. Once the download is complete, the piece checks are skipped. A paused video stays in the session,
   so its stream keeps working.

## Gotchas (learned the hard way)
- **A piece shared with a file that is not downloaded can't be read back whole.** A v1 torrent has no padding, so
  a file's first and last pieces also hold the neighbours' bytes; libtorrent keeps the bytes of priority-0 files in
  its `.<hash>.parts` file, not in theirs. `Streamer._load_piece` checked the whole piece's SHA-1 from the files:
  it never matched, and an album track or an episode opened out of order never played (no error anywhere). Now a
  shared piece whose neighbour can't be read is served once it has been "have" for `V2_SETTLE`, as v2 pieces are.
  `test_a_track_plays_when_its_neighbours_are_not_downloaded` (a v1-only torrent, a slow seeder).
- **"File too short" (`partfile_write`) when a skipped file becomes wanted.** libtorrent's `.parts` file has one slot
  of a piece's length per piece and writes only the bytes it has, so the last slot is as short as what was put in it.
  When a file's priority goes from 0 to more, libtorrent moves the file's part of every piece it has there into the
  file and reads the whole range: past the end of the file = error 23, the torrent stops with an error, the file is
  left empty and **the new priorities are dropped**. Every change of priorities goes through
  `streamer.set_priorities`, which first makes the `.parts` file whole slots long (`pad_parts`); the change lands a
  moment later and a new piece may open a new short slot in between, so `Library._mend_parts` mends the same error
  when it still comes (pad, `clear_error`, priorities again, resume; at most 6 times a minute, then it is shown).
  `test_tracks_open_after_the_tracks_around_them` failed about every second run before. **Not solved:** in that
  test's longer form (9 tracks one after another from one seeder on localhost) the only peer is lost after a few
  tracks and never connected again (both sides list it as a connect candidate; `connect_peer`,
  `min_reconnect_time`, `max_failcount`, `set_max_connections` and pause + resume changed nothing).
- **An alert's `message()` can raise `UnicodeDecodeError`**: Windows words system errors in its own language and
  code page (Thai cp874) and the bindings read UTF-8. One unreachable tracker stopped the whole `poll`. Read alert
  text with `library._words` / `_error_text` (asks Windows for the text as Unicode), never `a.message()` bare.
- **Localhost and LAN peers ignore `download_rate_limit`.** To throttle in tests, change
  `lt.session.local_peer_class_id` via `get_peer_class` / `set_peer_class`.
- `prioritize_files()` is asynchronous: `get_file_priorities()` returns old values for a while. The engine caches
  pending priorities so the UI does not flick back.
- **Test streaming with a slow seeder.** A fast LAN seeder finishes the whole file before anyone notices that the tail
  was never rushed. `test_tail_is_rushed_from_a_slow_seeder` throttles the seeder's upload instead.
- `create_torrent` makes **hybrid v1+v2** torrents by default in libtorrent 2.x, so pad files appear in the file list.
- **Own files, no torrent** (`engine/local.py`, `tests/test_local.py`; `Library.add_file` / `add_folder` / `remove_folder` /
  `rescan`; `AddVideoPanel.qml` Files / Folder): a `Lesson` with `local` True whose handle is a `LocalHandle` (stands
  in for libtorrent's) and whose streamer is a `LocalStreamer`: open streams with `local.open_stream`, never
  `Streamer(...)` directly. Anything that calls libtorrent on a lesson must check `l.local` first. The id is
  `sha1("tmsp-local:" + path)`, 40 hex like an info-hash. **File indexes never move**: a file that is gone keeps its
  slot at size 0 and new ones go to the end (positions, playlists and stills go by index). States `local` and `away`
  (the drive is off; phones see "ready" / "error"). Media folders (`folders` in library.json, with the ids removed by
  hand in `hidden`) are read on a worker thread at start, every `SCAN_EVERY` (120 s) and when asked; `poll` takes the
  result. A scan that could not read everything (`whole` False) or found no root removes nothing. **Never delete the
  user's own files**: `remove(delete_files=True)` ignores the flag for them.
- **QML reads the library as `Lessons.all`, never `backend.lessons`** (`Lessons.qml`, a singleton that parses
  `backend.lessonsJson` once per change): a list Property of a Python object is converted whole again for every
  element a script touches, and 1000 videos froze the window for 13-27 s. `LibraryPage.Cell` builds only the cells near
  the viewport (`look()` tells them to check; binding `active` to the position loops), and a card's menu is built the
  first time it opens.
- **A window that is not drawn (minimised, in the tray) never gives mpv its render context**, so a song asked for by
  an assistant waited until the window was opened. After `mpvitem.BLIND_MS` (1.5 s) the file opens with `vid=no` and
  `_on_ctx_ready` sets `vid=auto` once the window draws. `MpvVideo.playState` says what
  really happens (loading until the position moves, paused, buffering, error); `ai.report` carries it.
- libmpv needs a render context before `loadfile`. Keep Python references to the objects that PySide returns from
  virtual methods, or they get garbage-collected. Free the render context before `terminate()`.
- **There is no upload limit of 0**: `upload_rate_limit = 0` means no limit, and LAN peers skip rate limits and
  unchoke slots. "Don't upload" sets `unchoke_slots_limit` and `allowed_fast_set_size` to 0 and turns off the local
  peer class's `ignore_unchoke_slots` (`session.set_upload_off`). Peers choked that way are never unchoked again,
  so switching it off pauses and resumes each torrent to reconnect them.
- **Per-video speed limits** (`Lesson.down_limit` / `up_limit`, 0 = follow the global ones, `Library.set_lesson_limits`,
  `VideoLimitMenu.qml`): libtorrent's per-torrent limits work *inside* the session's limits, so a video can only be
  slower than the global limit, never faster. They do throttle LAN peers, which the global limit skips. The menu is its
  own file with fixed step lists: a `Repeater` in a `Menu` whose model changes after it is built appends its rows at
  the end (the Upload header landed at the bottom). Each section ends in a Custom row (a `TextField` in KB/s inside the
  menu, ticked when the limit is not a step); keep the steps few, the menu must fit the 620 px minimum window.
  The global `LimitMenu.qml` (9 steps + "Don't upload", 26 px rows) is exactly 620 px tall: a new row needs room made.
- **Peer limit** (`Library.set_peer_limit` / `set_lesson_peer_limit`, setting `peerLimit`, `Lesson.peer_limit`,
  `PeerLimitMenu.qml` on the Peers page's top bar: `peerLimitButton`; `tests/test_storage.py`): the most peers at
  once. All videos = libtorrent's `connections_limit` (0 = its own 200, `PEERS_STANDARD`); one video =
  `h.set_max_connections` (-1 = none of its own; set with the speed limits in `_apply_lesson_limits`), which counts
  inside the first, as the speed limits do. libtorrent takes no fewer than 2. The page's button opens the video's
  menu when the page shows one video, else all videos'; the menu is one file made twice (`video` is set where it
  is made, so its Repeater's model never changes). Rows are plain numbers: `%n peer(s)` had no plural form in
  this file's context and showed "20 peer(s)". Dev: `P2PSTREAM_DEV_OPEN=peers` / `peers:limit` / `peers:video`.
- **Web seeds** (BEP 19; `Lesson.web_seeds`, `WebSeedPanel.qml`, `tests/test_webseed.py`, which serves files with its own
  Range server: `http.server` has no Range support). libtorrent joins web seed requests into ranges of up to
  `urlseed_max_request_bytes` (16 MB) sent in order on one connection, so the tail the player needs waited for the
  whole file: `make_session` sets 2 MB (head + tail at ~12 %; smaller was slower). `url_seed_alert` is useless for
  telling why (a 404 says "completed successfully"; a refused connection posts none), so `probe_web_seed` asks for
  byte 0 itself at the URL libtorrent would use (`seed_file_url`: a folder URL, and any URL of a torrent with
  several files, gets the file's path, the torrent's folder included). A magnet can't get its metadata from a web
  seed: it needs a peer, or its `xs=` .torrent address.
- **`xs=`** (`Library.fetch_metadata`, `tests/test_xs.py`): libtorrent ignores it. The app downloads the .torrent
  (≤ 32 MB), refuses one whose hash differs from the magnet's (`same_torrent`: every hash both have must agree),
  and calls `h.set_metadata(ti.info_section())`; `metadata_received_alert` follows as from peers, and a hybrid
  torrent then downloads from a web seed alone. **Save .torrent** (`export_torrent`): `write_torrent_file` refuses a
  hybrid torrent added by magnet ("missing piece layer hashes": its info has none), so it is written from
  `save_resume_data(save_info_dict)` params instead (they have the merkle trees once the data is in).
- **Peers page** (`PeersPage.qml` = `PeerGraph.qml` map + `PeerList.qml`, `Library.peers` / `peer_row`,
  `tests/test_peers.py`): `peer_info.client` is
  **bytes** (decode it), the bindings leave out the `utp_socket` flag (`1 << 17`), a web seed's `ip` is only
  host:port (the row shows its URL when one seed is on that host), and a magnet's `x.pe` peers come with the
  `resume_data` source ("Link or saved list"). Half-open connections are hidden, so the panel and the Online card
  count the same peers. Rows sort by "sending or getting" then whole copies, never by speed (they would jump).
  **Stop / start buttons** are `PauseButton.qml` (round; `off` = solid amber with the `transfer` icon, two arrows up and down:
  เฮีย found the play triangle it had read as "watch", beside the play button on the picture; `media` = the mini
  player's own play / pause, which keeps the triangle; the phone's Remote buttons use `transfer` too; `pulse` = the ring, Online card
  only): a video card's (`cardPauseButton`) while everything is paused runs that video only (`Library.set_paused`
  pauses the others one by one and lifts the global pause). **Adding a video** is the + by "My library" (`addVideoButton`), which
  slides `AddVideoPanel.qml` open under it (height animated, `clip`; not a popup: เฮีย chose a collapse over a pop;
  errors via `errorText` from Main = LibraryPage's wording); the library page has no command bar.
  The sidebar: the name (`sideTop`) and the foot (`sideFoot`: update card, theme, pin, language, version) stay; the
  groups between them are a `Flickable` (`sideScroll`). A group's name (`SectionHead.foldId`) folds its body (`Fold`,
  height animated; setting `sideFolds` = a JSON list of folded ids: library, phones, link, together, pc, network).
  Link is a group of its own like Phones (`linkCard`, "here now / members"); "Watch together" (`togetherCard`) keeps
  Go live.
  The Online card has no click of its own: its pause button (`pauseAllButton`, `backend.setAllPaused` = `ses.pause()`,
  as in the tray; per-video pauses are kept; round, 32 px; paused = solid amber play with a pulsing ring, amber
  frame, peers and speeds at half opacity) stops every download and upload; its peers chip (`onlinePeersChip`) opens the page, its speeds and limits
  (`onlineSpeedZone`) and the gauge open the speed limits; in the player the peer count in the status pill does too.
  The page is a Loader over everything in Main (`peersOpen`); the player keeps playing under it, so `dialogOpen`
  includes it (HDR mode's native window would cover it) and every player `Shortcut` checks `keysOn` (Shortcuts fire
  whatever covers them: typing K in the search paused the video, and two Esc shortcuts cancel each other).
  **The map is 3D without QtQuick3D** (excluded from the build): a force layout in x/y/z, a perspective camera
  (`view`: rot, yaw, pitch, `eye`), drawn on a Canvas from projected points, far to near, with depth fog. The sky
  is a Shape under the Canvas (a full-window gradient painted per frame halved the frame rate: the Canvas paints
  in software) and small halos are solid circles, not gradients (fill rate). The fit uses the projected size
  (grows at once, shrinks slowly, so turning doesn't make it breathe). A peer is one node per address without
  the port (`peerKey`), linked to every video it shares. **Each video's peers make a ball around it** (`shell`):
  only the ball's own video and peers push a peer (`together`); you, other videos and their peers pushing it bent
  every ball into a fan facing away. A perfect shell looked made, not grown: each peer keeps its own distance
  (`reach`, 0.5–1.4 shells; busy ones drawn in) and peers of one program drift together (lobes). Videos keep the
  clouds apart (both shells × 1.3 + 50). **Traffic dots advance per frame** (`e.tr`: eased speed and count, kept
  across refreshes): `sim.t * speed` made every dot jump at once each second as the rates changed. The world
  turns about the smoothed middle of the nodes (`sim.ox/oy/oz`), not about you. **Peers' names are pooled `Text`
  items** over the Canvas, moved every frame (`placeNames`): Canvas text is software, and naming every peer
  there took ~88 fps to ~15. Zoom names every peer only past the fit **you** zoomed to (`sim.fitZ`): with few peers the fit
  itself zooms in far, and a fixed threshold made **Name every peer** off do nothing. Look defaults are `PeerGraph.defaults` (Reset goes back to them);
  `Main.peerGraphCfg` holds only what was changed (the session).
  To look at it with many peers, replace `Library.peers` with fake groups in a dev script (not in the app).
  **World view** (`WorldMap.qml`, key W; `geo/`, `tools/make_geo.py`, `tests/test_geo.py`): `peer_row` has
  `country`, from `geo.country` (DB-IP Lite in `geo/ip_country.bin`, bisect on range starts, IPv6 by its top 64 bits;
  private and unknown = ""): **never look an address up online** (PRIVACY says so). You = `backend.homeCountry`
  (the `external_ip_alert` address) or the system region. Countries are one `Shape` each (`PathMultiline`,
  `cosmeticStroke`, CurveRenderer; outlines, land dots and the graticule come as **SVG path strings** from
  `geo._svg`: QML making 100k+ `Qt.point`s was the slow way) under one Item that is moved and scaled (pan/zoom redraw
  nothing). Two Canvases: `lines` (lines, peers, hotspots; repainted only on camera/data/hover change via
  `geometry()`) and `fx` (comets, ripples, newborn lines, your pulse; every frame, additive) - ~150 fps with 70
  peers. Labels are Text items placed by `placeLabels` (selected, you, then most peers; under/over/right/left,
  clear of the panels, other countries' dots and ±14 px of each other, else hidden): text in a Canvas is software
  and overlapped. **The land glows** (`landStyle` "glow"): a country with peers
  is filled with a `RadialGradient` from its place, sized by its biggest ring (`geo._cores`: the whole box of the
  USA spans Alaska and Hawaii, Russia's the world). The land dots looked grainy; they stay as `landStyle` dots /
  focus, with zoom levels (`geo.dot_size` / `world_dots`, `backend.worldDots`, swapped 160 ms after the zoom
  settles) because one size grew into big squares, and are not built at all in glow. **Flags** (`Flag.qml`, `qml/flags/<CODE>.png`
  from flag-icons via `tools/make_flags.py`): Windows draws no flag emoji, so they are PNGs; `PeersPage.countryName`
  (`backend.countryNames`) names them in the list and the search. Shapes are Natural Earth 1:50m in Equal Earth, simplified at 1.2 units (2.5 was
  jagged zoomed in); places too small to survive simplifying keep a point (`POINTS` for ones NE lacks). The credit
  "DB-IP.com" must stay on the view (CC BY 4.0).
  To try it: `tools/seed_lesson.py` in its own process; a second session inside the app's process never connected.
- **The library's views** (`LibraryPage.qml`, settings `libraryView` = grid | tiles | list | details | tree and
  `libraryGroups`; `ViewSwitch.qml`: five icons, the one in use also says its name, since there are no tooltips):
  `LessonCard` (grid), `LessonTile` (Icons), `LessonRow` (List, and Tree with `tree: true`: a video with episodes
  opens to rows from `backend.episodes`, asked again every 2 s while open; `LibraryPage.openIds` keeps which are
  open for the session), `LessonLine` (Details: `LibraryPage.cols` gives the widths, 0 = hidden on a narrow page;
  a heading sorts, a third click goes back to the library's own order). Every view's menu is `LessonMenu.qml`.
  **Delegates read their video by index** from `LibraryPage.sections` (one section, or Series / Movies / Music with
  Groups on) and the Repeaters' models are plain counts, so the backend's update every second rebuilds nothing.
  **Only the videos scroll** (`flick`, inside the page's column): the Continue watching card and the heading line
  stay; under 900 px of height the card is smaller (`LibraryPage.low`).
  Dev: `P2PSTREAM_DEV_OPEN=tree` opens every video of the Tree view.
- **Mini player** (`Main.miniPlayer` / `miniFor`, `PlayerPage.mini` / `bare` / `goMini` / `quit`, the sidebar's
  `miniCard`): there is one mpv and one player page, so the mini player **is** the player page: it stays loaded
  (`backend.page` is still "player") and Main draws its Loader at `sidebar.miniX/Y/W/H`, over the picture of the Now
  playing card, while `bare` (pip or mini) hides everything but the stage. `win.inPlayer` is false then, so the
  library and the sidebar show. `PlayerPage.leave()` goes mini while it plays (not paused, not casting);
  `quit()` is the old leave (the card's close, a paused player, the storage-full button). An album has no picture:
  the Loader is hidden (`sidebar.miniVideo`) and the card shows `nowCover`. **Its sound** (`MiniSpectrum.qml` over `nowCover`,
  `PlayerPage.mpvItem`): the page's `MusicVisualizer` is hidden with the Loader, so `spectrumOn` also counts
  `mini && musicOnly`; the cover's `scale` follows `beat`. The card's Next / Previous call `PlayerPage.step` (a
  playlist's order; `playEpisode` there ended the list). `backend.play` of the video that already
  plays only emits `playerRaised` (starting its stream again restarted it); another video ends mini
  (`onPlayerChanged`, `miniFor`). Shortcuts are off (`keysOn`), HDR mode too (a native window can't sit in the
  sidebar). A live room goes on in mini: the player still leads. Dev: `P2PSTREAM_DEV_OPEN=play` +
  `P2PSTREAM_DEV_SHOW=mini`.
- **Trackers** (`Library.trackers` / `tracker_row`, `TrackerList.qml`, `tests/test_trackers.py`): `h.trackers()` gives
  **dicts** here (`t["url"]`, not `t.url`: Save .torrent crashed on any video with trackers), with `endpoints` →
  `info_hashes` (v1 and v2 slots; a v1 torrent's v2 slot is empty with a garbage `next_announce`, skip unused ones).
  The state needs the alerts too (`tracker_notification` in the mask; `Library.tracker_log`): `tracker_reply_alert`
  has `num_peers`, `tracker_error_alert` has `failure_reason()` (the tracker's words) or `error.message()`, and
  `tracker_warning_alert` has its text only in `message()`. Error 180 "skipping tracker announce (unreachable)" comes
  many times a second while a failing tracker waits: keep the earlier reason. `make_session` sets
  `announce_to_all_tiers` / `announce_to_all_trackers` (libtorrent asked only the first that answered).
  **libtorrent's SSRF mitigation** asks a tracker on localhost only at the path `/announce` (no scrape, no passkey
  path: error 201): the test turns it off for its fake trackers. A passkey stays out of the UI (`hide_secrets`) and
  the logs; Save .torrent keeps the URLs whole (the user's own file).
- **Storage limit** (`Library.storage_limit`, setting `storageLimit`, 0 = no limit) counts `total_done` of every
  torrent. At the limit, downloading torrents are paused and kept in `full_paused` (state "full"); finished ones
  keep seeding. A new folder (`set_download_dir`, setting `downloadDir`) uses `move_storage` and updates
  `save_path` on `storage_moved_alert`.
- **Our name on the network** (`session.CLIENT_NAME`, `peer_fingerprint`, `tests/test_peers.py`): `user_agent` =
  "BudToZai-P2P Stream Play/<version> libtorrent/<v>" (the handshake; also our HTTP User-Agent) and the peer ID
  starts `-BZ` + 4 version digits (base 36: 1.11.0 = `-BZ1B00-`). A peer ID is 20 bytes: never make the whole ID
  fixed (two copies would take each other for themselves and hang up); the other 12 bytes stay random. BZ was checked
  free in BEP 20, libtorrent's `identify_client` and WebTorrent's `bittorrent-peerid`. A program that knows only the
  peer ID shows "BZ 1.11.0": `PeersPage.family` counts that as ours, and the old "P2P Stream Play/" name too.
  `ClientBadge.qml`: one tile per program, tinted with its map colour: our logo, the open-source programs' own icons
  (qBittorrent, Transmission, Deluge, BiglyBT: GPL, from their repositories, `qml/clients/README.md`), marks of our own
  for µTorrent (a closed trademark: never its logo or a lookalike), rTorrent (none) and the rest; `tools/make_client_logos.py`.
- Run one libtorrent session per app, on port **6881**. The first run triggers a Windows Firewall prompt.
- **"Others can't connect to you"** (`engine/reach.py`, `tests/test_reach.py`, Online card `reachWarning` in `Sidebar.qml`):
  libtorrent has no reachable flag, so `peer_counts` feeds `Reach.observe` every peer: one from the internet that
  connected to us (`outgoing_connection` unset; LAN, CGNAT 100.64/10 and web seeds don't count) = reachable; 30
  distinct public peers over 10 min and none came in = blocked. Only then (once) `router_wan_kind` asks the router
  over UPnP (SSDP from every local IPv4, then `GetExternalIPAddress`): a private/CGNAT WAN address = "cgnat" (the ISP
  shares the address: upload sits at 0 in a swarm of seeders, nothing on this PC fixes it); else no `portmap_alert`
  (`port_mapping_notification` in the mask) = "router"; else "blocked" (firewall / double NAT). PRIVACY says so.
- **Destroying the player page does not stop mpv**: Python still holds the `MpvVideo` (render callbacks), so the
  sound played on. `PlayerPage.leave()` calls `video.shutdown()` before the Loader drops the page.
- **Sound panel** (`audio.py`, `AudioMeter.qml`): levels come from an `astats` filter on mpv's `af`
  (`af-metadata/meter`), queued and shown `audio-buffer` seconds late so they match what you hear. Name the system
  from `current-tracks/audio` codec + `codec-profile` (ffmpeg spots Atmos/DTS:X there), never the track title.
  python-mpv's `p["a-b"]` reads `options/a-b`: use `p._get_property("a-b")` for dashed properties.
  Names only, no Dolby/DTS logos (trademarks).
- **Auto volume** (`audio.leveling_filter`, setting `autoVolume` = off | even | night, applied by `MpvVideo.leveling`):
  `loudnorm` (EBU R128, -16 LUFS) after the meter; night adds `acompressor` and, for surround, a `pan` fold to stereo
  with the centre at full level, built from the track's speakers (rebuilt when the track changes). Measured: a 27 dB
  quiet/loud file gap becomes 0.2 dB, a 20 dB speech/boom gap ~5 dB, and A/V sync holds. To test filters fast, use
  `ao-null-untimed` and `ametadata=mode=print:file=<relative name>`: polling properties misses frames.
- **Sound output** (setting `audioDevice`, `MpvVideo.audioDevice` / `audioDevices` / `audioDeviceUsed`): the list is
  mpv's observed `audio-device-list` (it updates on plug/unplug), cut to one audio API by `audio.output_devices`
  (OpenAL's "Default" is the same default again). mpv plays **nothing** on a device that is gone, so
  `audio.pick_device` falls back to "auto" while the pick is unplugged and keeps the pick for when it is back.
  Read it with `_get_property("audio-device-list")`: `p["audio-device-list"]` reads `options/…` and fails.
  **A device whose driver fails** (a Sound Blaster G8: "Class not registered" 0x80040154 from WASAPI and OpenAL
  alike) leaves mpv with no sound: a video plays silent, a song never starts. `MpvVideo._on_log` (the log handler
  is always on) catches "Could not open/initialize audio device", `_audio_fallback` marks it in `_AUDIO_BAD` (every
  player, until the device list changes or the menu picks it again), sets `audio.fallback_device` (speakers before
  a screen's HDMI/DP sound) and loads the file again at its position: a new `audio-device` alone (even with
  `ao-reload` or `aid` toggled) never brings back the sound of a file whose output failed. A toast names the device.
- **Video info** (`video.py`, `VideoBadge.qml`, `VideoInfoPanel.qml`): HDR format from `current-tracks/video`
  (`dolby-vision-profile`) and `video-params` `gamma` (pq = HDR10, hlg). Bit depth comes from `hw-pixelformat`
  (p010 = 10-bit). The panel is a HUD: signal path (source → decode → scale → screen), tiles, a nits bar.
- **HDR / RTX mode** (`MpvVideo.nativeOutput`, settings `hdrOutput` / `rtxUpscale` / `rtxHdr`, key H): libmpv's render
  API draws into Qt's 8-bit OpenGL FBO, so HDR is tone-mapped there. HDR mode switches mpv **at runtime** to
  `vo=gpu-next` + `gpu-context=d3d11` + `target-colorspace-hint` in a native child `QWindow` (`wid`) over the item, and
  back to `vo=libmpv` (both directions work mid-play). **Nothing Qt draws can cover a native child window**: PlayerPage's
  `stageUi` layer (and the fullscreen controls) reparent into `stageOverlay`, a transparent owned `Window`
  (`WindowDoesNotAcceptFocus`, so shortcuts stay with the app window) that MpvVideo keeps over the stage
  (`afterAnimating` + window moves). **`_place` sets the overlay's `visible` before its "nothing moved" early return** and counts
  `win.isVisible()`: closed to the tray the app window hides without moving, and the overlay stayed on the desktop alone. Menus over the video use `popupType: Popup.Window` then. Off while casting.
  Dialogs and menus of the main window (sidebar: Storage, Online limits, language, Updates, About) hit the same wall:
  menus take `Main.popupKind`; a `Dialog` as `Popup.Window` gets a system title bar, so `Main.dialogOpen` turns
  `nativeOutput` off while one is open.
  "On screen" = HDR10 when `video-target-params` gamma is pq (Windows HDR on); mpv's target `max-luma` is a guess, not shown.
  RTX (NVIDIA RTX only, `platform.rtx_gpu()`, hwdec `d3d11va`): `vf=d3d11vpp=scale=S:scaling-mode=nvidia` (VSR, S fills
  the screen, ≤4) and `nvidia-true-hdr:format=x2bgr10` (SDR → HDR10; nv12 is refused); `video.rtx_filter`.
  Make an HDR10 test clip with ffmpeg: `lutyuv` + `setparams=...:color_trc=smpte2084` + libx265 `hdr10=1` (zscale
  refuses testsrc's RGB input).
- **Picture size** (`video.fit_options`, setting `pictureSize`, key Z): fit / fill (`panscan`) / stretch / original /
  **crop black bars**. Crop zooms and pans (`video.crop_view`), never `video-crop`, because screenshots come back cropped
  and the picture growing back (IMAX 2.39 → 1.90) would go unseen. A worker grabs `screenshot-raw video` every second,
  `video.find_picture` finds the bars, `CropTracker` widens at once and narrows only after 3 samples that agree.
- **Never grab a frame through vo_libmpv while the GUI thread may call mpv.** It takes screenshots on Qt's render
  thread while the core waits; the GUI thread blocked on a property read (the meter) stops the render thread's sync:
  grabs took 0.2–4 s and frames dropped. Crop mode sets `screenshot-sw` + `sws-fast` (no zimg: 4K HDR ~50 ms instead
  of ~380 ms) and `MpvVideo._grabbing` keeps the GUI thread off mpv (`_prop` returns None) until the grab is done.
- **Music visualizer** (`MusicVisualizer.qml`, setting `visualizer`, `MpvVideo.musicOnly` / `spectrumOn` / `bands`):
  shown when there is no picture or only a cover (`albumart`/`image` track). Ring draws the playing track's cover in its heart
  (`MusicVisualizer.cover` = `PlayerPage.nowCover`, set by `mediaTick` even without SMTC; `loadImage` + a hidden
  `Image` for its size, cropped square). `audio.bands_filter` is a second `af`
  (`@bands`, only while shown): fold to mono, 16 double-bandpass bands, `amerge` them after the file's channels so one
  `astats` reads them as channels N+1…, then `pan` back to the file's own layout (sound unchanged). Read with the meter
  timer and the same `audio-buffer` delay. Easing runs per display frame (`FrameAnimation`; up k=28, down k=9, caps
  rest 0.35 s then fall), with auto gain; repaint ≤ 62/s and stop after 1 s of silence. Desktop Deck's sound panel
  (`DESKTOP-DECK/apps/mobile/lib/ui/shell/deck_sound.dart`) is the reference for looks and tuning.
  **Albums:** `streamer.video_files` falls back to `AUDIO_EXT` when a torrent has no video; tracks are episodes, the
  first track plays first, and the next one starts with no countdown (`PlayerPage.album`).
  **Tracks panel** (`TrackPanel.qml`, in the drawer slot, `PlayerPage.tracksOpen`): a series' episodes use it too (`video: true`:
  numbered tiles with the watch progress, rows titled SxxEyy under the show from `pretty_title`; the Episodes popup is
  fullscreen only; **episode stills**: `frames.py`, `thumbs/<lid>/<file>.jpg`, `tests/test_frames.py`: the player's
  first good grab of an episode, never replaced, since a frame from where you stopped gives the story away; a whole
  episode on disk with none gets one from a second libmpv with `vo=image` (~0.1 s) at 20/35/50/65 %, dark frames
  skipped; the phone gets them as rows' `art`). `Library.episodes` adds title,
  artist and cover for music rows. `tags.py` reads ID3v2 / FLAC tags in plain Python (no tag library) once the
  pieces holding them are on disk, caches per (lesson, file) until more arrives, and writes covers to
  `data/covers/<lesson>/`; else the file name ("004. Title - Artist") and a downloaded cover.jpg/folder.jpg.
  It also reads what the sound is (codec, rate, bits, channels, length, bit rate) from FLAC STREAMINFO, the first
  MP3 frame (+ Xing/VBRI frame count) or a WAV fmt chunk. Rows carry the download state (done / loading / queued
  / partial / off); the ⌄ card can tick a track (`setFileWanted`). Follow the playing track by its file index
  (`currentFile`): the list is fetched again every second, and reacting to the new row object scrolled it back.
- **Windows media controls** (`smtc.py`, context property `mediaControls`): a WinRT `MediaPlayer` with its command
  manager off gives a desktop app SMTC without a window handle; every WinRT call runs on one worker thread with an
  asyncio loop, button presses come back as Qt signals. `PlayerPage.mediaTick` (1 s) sends title/artist/album/cover
  when they change and the state/position (smtc throttles: a change, a jump, or every 5 s). Needs the `winrt-*`
  packages (requirements.txt, hidden imports in the spec); without them it does nothing. Check it with
  `winrt.windows.media.control` (dev only) `GlobalSystemMediaTransportControlsSessionManager`: sessions, then
  `try_pause_async` / `try_skip_next_async` drive the app like the media keys.
- **Responsiveness** (measure, don't guess: a 10 ms QTimer on the GUI thread logs stalls; time from a call to the
  window's next `frameSwapped`). Found and fixed:
  - **Fullscreen is one pixel taller than the screen** (`Main.showFull`). A GL window exactly the screen's size
    goes exclusive fullscreen in the driver, and `showNormal()` blocked for 0.5-0.8 s. Qt still says FullScreen.
  - **Leaving the player:** `MpvVideo.release()` (not `shutdown()`) mutes, frees the render context and terminates
    mpv on a worker thread (`terminate()` waits ~1 s for its stream and sound); `app.py` joins them before quitting
    (`wait_released`). `thumbnail()` grabs on a worker thread: HDR mode's own window through the vo (right
    colours), the render API with a software grab (swscale for SDR; zimg for HDR, since swscale keeps PQ/BT.2020
    and the card came out grey). The streamer's `serve_forever` polls every 0.05 s: `shutdown()` waited up to 0.5 s.
  - HDR mode's menus (`Popup.Window`) take ~80 ms the first time only (the window is made), then ~6 ms.
  - **Opening a video: the GUI thread never waits on mpv's core.** While a file opens (most of all as HDR mode's
    gpu-next/d3d11 output starts), every synchronous read or set waits for the core: the window froze ~0.9 s in
    3 stalls. `_update_audio_info` / `_update_video_info` read `MpvVideo._obs` (the last observed values, so add a
    property to the observe list rather than `_prop()` it). `loadfile`, `pause` and `af` go out with
    `command_async`; a failed `af` comes back as `__af_failed`. Observers and callbacks check `_dead` and catch
    `RuntimeError`: mpv reports while the item is deleted. Now one ~0.3 s stall is left: Qt building the page, and
    the render thread creating `MpvRenderContext` (~0.1 s, still needed because dialogs switch HDR mode off).
    Find stalls by sampling the GUI thread's stack (`sys._current_frames()`) from a watchdog thread; cProfile
    misses native waits. Poll mpv from that thread too, never from a GUI timer.
  - **Shader cache** (`mpvitem.SHADER_CACHE`, set by `app.py`): `gpu-shader-cache-dir` = the local
    `CacheLocation/shaders` (profile: `<profile>/cache/shaders`). libmpv has no default and compiled again for every
    video: HDR mode's first frame took ~0.79 s, ~0.38 s with the cache (standalone); ~0.98 → ~0.82 s in the app.
- **Effects panel** (`EffectsPanel.qml`, one page, no tabs: `tab` sound = Equalizer… in the Audio menu / Ctrl+E, picture =
  Adjust picture… in the Picture quality menu; settings `eqOn` / `eqGains` / `pictureAdjust`): the equalizer is
  `audio.eq_filter`, the **first** `af` (the meter and visualizer hear what you hear): a `volume` preamp (−the biggest
  boost, so nothing clips) and ten `equalizer` bands, always all ten. A slider step must not rebuild `af` (the sound
  gaps): `MpvVideo.equalizer` sends `audio.eq_commands` (`af-command eq g <dB> Parsed_equalizer_N`, `volume` to
  `Parsed_volume_0`) and rewrites `_af` to match. Picture = mpv's `brightness/contrast/saturation/gamma/hue`.
  Behind the bands, faintly, the live spectrum (`MpvVideo.bands`; `spectrumOn` is also on while the sound page shows,
  which rebuilds `af` once as it opens), placed on the bands' log scale (column i = 31.25 Hz x 2^i).
  **Sound space** (settings `soundSpace` = "" | studio | room | club | hall | church | stadium | cave and `soundSpaceAmount` 0-100;
  `audio.space_filter`, `MpvVideo.soundSpace` / `spaceAmount`, under the presets): the second `af`, after the equalizer.
  ffmpeg has no reverb filter: the sound is split and one copy goes through a `volume`, `highpass` / `lowpass` (walls soak
  up the highs), `adelay` (the first wall) and **three `aecho` in a row** (5, 6 and 6 taps: in a row they multiply into a
  couple of hundred reflections; one aecho alone is a few echoes you can count), then `amix` under the untouched sound and
  an `alimiter`. **Stereo is made wide** (`layout == "stereo"`, from `MpvVideo._ch_layout`): each side (`pan=mono|c0=FL` /
  `FR`) gets echoes of its own (`random.Random("space:<id>L")` / `R`, the right's first wall 40 % further, the echoes you
  can tell apart sooner and louder on one side then the other) and `amerge` joins them: the tails' L/R correlation went
  from 1.0 to ±0.2-0.5. The same echoes on both sides sat flat between the speakers. Other layouts get one set on every
  channel. Amount moves `Parsed_volume_0` (the whole sound, a little down) and `Parsed_volume_2` (the echo copy) by
  `af-command` (`space_commands`): keep those two first in the graph. **Levels:** the first ones (the echo 8 dB under the
  sound at 50 %) were "hardly different" to เฮีย; full amount is now the copy at 0.9x-2.6x. PC only: the live room's and
  HLS's encoders don't run it. The panel's presets and spaces are `Tile`s in 4-column grids (a preset draws its curve, a
  space its `space*` icon in Icons.js); QML: `icon` is AbstractButton's and `state` Item's (FINAL), hence `glyph` / `picked`.
  Dev: `P2PSTREAM_DEV_SHOW=effects:space` scrolls to it.
  QML: a property named `picture` makes `pictureChanged`, and `top`/`bottom`/`toggled` are taken by Item/AbstractButton.
- **Playlists** (`playlists.py`, `tests/test_playlists.py`; PC `PlaylistsPage.qml`, `PlaylistPicker.qml`,
  `QueuePanel.qml`, `PlaylistCover.qml`; deck `pl.*`): one store, `<data>/playlists.json`, made by `DeckBridge`
  (`deck.lists`) and handed to the Backend (`use_playlists`): owner "pc" = this PC, a phone's or a Link member's id =
  theirs (`host._playlist`, every `pl.*` is a Viewer action; **everyone sees and plays everyone's, only the owner
  changes one** (เฮีย, 2026-12-17): `others` / `look` = `pl.shared` and `pl.get`'s `mine` / `by`, every change looks in the
  owner's own lists alone; the owner's name is `store.name_of`, a change by a phone reaches QML through the queued
  `_listsTouched`; `_prune_lists` drops the lists of whoever is unpaired or
  removed). **An item is one file**: `[lid, file index]` (-1 = a single video); a series or an album put in whole
  (`expand`, file -2) goes in file by file, so playing is always "play this file" and rows can be mixed and moved one
  by one. A video that left the library stays in the list as `gone`. Limits: 50 lists, 500 items, 100 picks per
  `pl.add`; `pl.lists` / `pl.get` page like `library`. **Who plays the list is the client** (the PC's Backend, the
  phone, the page): the order is `play_order` (shuffle keeps what plays first) and `step` (repeat off / all / one);
  the phone's `core/queue.dart` and the page's `core/queue.js` mirror them. On the PC `Backend.queue` is the list that
  plays (settings `queueShuffle` / `queueRepeat`): `PlayerPage.step` / `onEndReached` ask `queueStep`, which sets the
  episode and calls `play()` with `_queue_step` set; **any other `play()` / `playEpisode()` or leaving the player ends
  the list** (`_end_queue`). The next item being the file that plays (a list of one on repeat) emits `queueReplay`
  (seek to 0) since `play()` of what plays only raises the player. Editing the playing list keeps what plays and
  takes the new order (`_lists_changed`). The mini player stays small when the list moves to another video
  (`Main.onPlayerChanged` moves `miniFor`). The page is a Loader over everything like Phones (`playlistsOpen`, in
  `dialogOpen` and the player's `keysOn`); rows are dragged by their handle (a MouseArea with `preventStealing`,
  `dragFrom` / `dragTo`, a Timer scrolls at the edges). Dev: `P2PSTREAM_DEV_OPEN=playlists` / `playlists:pick` /
  `playlist:play` (makes "Evening mix" of everything in a profile with none), `P2PSTREAM_DEV_SHOW=queue`.
- **Crossfade** (`crossfade.py`, setting `crossfade` = seconds, 0 = off, 5 at first, at most `LONGEST` 15; `FadeStepper.qml` = − / + and a middle that
  switches between off and `crossfadeLast`; the phone's `CrossfadeStepper` and the page's stepper are the same; `MpvVideo.crossfadePrepare` / `crossfadeGo` /
  `crossfadeCancel`, `PlayerPage.fadeTick`; PC only): one mpv plays one file, so the song that ends is not faded
  there. ~4 s before the fade a second libmpv (`Tail`: sound only, this player's volume, device, equalizer, sound space
  and leveling) opens **the file from disk** (`Library.file_on_disk`: only a song that is all there; the player's stream
  belongs to one file and is gone when the next starts), paused at duration - 5 s, with `afade=t=out:st=<that time>:
  curve=qsin` (afade's `st` is the file's own time, also after `start=`). At the fade the tail is unpaused and the list
  steps on: the player always holds the song that is coming, nothing is handed over. The new song comes up on mpv's
  `volume-gain` (dB, apart from the user's volume; a 40 ms timer from `file-loaded`, `crossfade.gain_db` = quarter
  sine, so the two add up to the same loudness), never an extra `af` (a rebuild gaps the sound). Song into song only
  (`queue.nextMusic`), not for Repeat one, casting or paused. **With a live room** (it was off there until 1.34.8:
  songs cut, and เฮีย said so; into another album's song since 1.34.9): **the room follows a playlist to another
  video** (it stayed on the old one, ended, before): `Backend.queueMoved(from, to)` -> `Main` -> `deck.liveMove`
  sets the room's `lid` and its `episode` to `MOVING`, so `liveFollow` leaves the old feed alone (it plays its
  song out) and moves the room once the player has the new file. `PlayerPage.fadeTick` calls `deck.liveFade(file, length, seconds)` before it steps,
  `DeckBridge.liveFollow` then moves the room at the first report of the new file (no wait for "plays on
  steadily") with `tail=`, and the new `Feed`'s `SongStream` mixes the two itself (`songpic._Mix`: both decoded
  with PyAV to 48 kHz, `afade` qsin down / up from where the feed began in the new song, `amix normalize=0`, sent
  as pcm_s16le in the NUT stream instead of the song's own packets). Later runs inside the fade go on along the
  same curve (`Feed._fade_from`). Only the drawn picture's path has it (not `music_graph`). `Room.switch` now
  starts the new feed at position + `LEAD` + the old feed's `startup`: it began a second behind at every song or
  episode and a second run followed ("starting again"), a gap each time. The tail terminates itself from a thread at `end-file` (never from its own event thread).
  `test_a_songs_tail_fades_out_and_the_next_one_comes_up` records a tail with `ao=pcm`. Measured in the app: the next
  song is in 0.22 s after the fade begins.
  **On the phone** (`mobile/lib/core/crossfade.dart`, pref `plCrossfade`, `Deck.fadeOk`): the same shape, a second
  media_kit `Player` for the tail on the song's own URL (mpv's `volume` is cubic: the curve goes through a cube
  root). `host._play` stopped a device's stream as the
  next began, so `play` takes `keep` (seconds, ≤ `KEEP_MAX` 20; the phone sends its fade + 3): the stream before (the file itself, never HLS)
  lives that long in `LibraryHost._tails`; a later plain `play` (a retry after `not_ready`) leaves it to its timer,
  `stop` ends it. A stream kept hands its `repause` to the one that follows for the same video. `pl.lists` answers
  `keep`: the phone fades only when it is there (an older PC would cut the song 5 s early).
  **On the page** (`link/_/core/fade.js`, `player.js preload`, `prefs.plCrossfade`): music there is read whole into
  a blob, so no `keep`: 25 s before the end the next song is asked for and read ahead, at 5 s left a second `Audio`
  plays the old blob's tail down while the page's own element takes the new song up (a 40 ms timer, never Web
  Audio). iOS Safari can't set a media element's volume: no crossfade and no toggle there.
- **Titles** (`names.pretty_title`, status `title` / `videoTitle`): the UI shows the cleaned-up title, never the raw
  torrent name (`name` stays the record and the details dialog's second line). It cuts at the first format word
  (resolution, source, codec, audio, HDR), keeps the year (the last year-like word: "Blade Runner 2049 2017") and
  SxxEyy, and leaves a name that doesn't look like a release name alone. QML uses `title || name`.
- **Quitting** (`app.py really_quit`): after `saveAndStop` every top-level window is hidden first (the main window
  and the player's `stageOverlay`; HDR mode's native picture goes with its parent): the stops that follow take
  seconds, and those windows stayed on screen frozen, frameless. After `exec()` a daemon thread `os._exit`s 8 s later:
  Python waits for every worker thread, and one stuck thread (the deck loop behind a dead phone) kept the process
  and its windows alive for good.
- **A hung window** (`watchdog.py`, started in `app.py`, `tests/test_watchdog.py`): a 1 s QTimer ticks, a thread
  watches it and after 10 s of nothing logs every thread's Python stack once ("watchdog: the window has not
  answered"), then "answers again". **That thread stands still too when the window's thread hangs holding the
  interpreter lock** (seen: `window.grabWindow()` while the player is open waits for the render thread, which is in
  mpv's `render` waiting for the lock; nothing was logged). So each beat also winds
  `faulthandler.dump_traceback_later` (a C thread, no lock needed; not `faulthandler.enable()`, see pytest.ini),
  which writes every stack to `<data>/hang.txt`: the next start logs it ("the last run stopped answering … never
  came back") and a stall that ends is logged at once ("every thread stood still"; longer than 2 min = the PC
  slept, dropped). `P2PSTREAM_SCREENSHOT_WINDOW` refuses the player for that reason: leave it out, and the shot is the window's own picture from Windows (`app._print_window`: PrintWindow with full content, video included; the screen grab it replaced once saved another program's window that stood over ours). The 1.33.8 host hung with a phone on the p2p line (idle CPU, no log line, no
  Windows event) and had to be killed with no trace: look for that line in `p2pstream.log` first next time.
- **Subtitles clear the fullscreen controls** (`PlayerPage.barRaise` -> `MpvVideo.subRaise`, with the live room's
  `footRaise`): while the controls float over the picture, subtitles move up by their height (the film strip made the
  bar 40 px taller and it sat on them). `_place_subs` sets `sub-pos` with `command_async`. **Never declare a QML
  property on the `MpvVideo` element itself**: `readonly property real barRaise` there, not even used, left HDR
  mode's fullscreen all black (picture and controls; plain mode was fine); the same property on the page works.
  To look at HDR mode's fullscreen: PrintWindow (the dev screenshot) has the picture and subtitles but not the
  overlay window, and a screen grab is black unless another window stands over the video.
- **Fullscreen title vs. the Video info panel:** both sit top-left; the panel's `topMargin` is 64 in fullscreen.
- **No tooltips anywhere** (the owner's call: they got in the way and looked cheap). Not `ToolTip.*`, not a hover
  hint: a control says what it does with its icon, its text or the place it sits in; icon-only buttons keep
  `Accessible.name` for screen readers. Hover cards that show data (the maps' peer and country cards) are not tooltips.
- **Ticks in menus: `tickable` / `ticked`, never `checkable` / `checked`** on `StyledMenuItem`. A checkable MenuItem
  toggles `checked` itself on click, so clicking the row that was already on removed its tick while the setting stayed
  ("I can't switch modes"). `ticked:` only shows the state; `onTriggered` sets it.
- **Menus fed by a model that fills in late** (audio/subtitle tracks): use `Instantiator` + `insertItem`, not a
  `Repeater`, or the late items land in the wrong place. Insert at `rowOf(header) + 1 + index` and only after the
  menu's own rows exist (`active: built`, set in `Component.onCompleted`), or the rows end up under another heading.
- **Subtitle style** (`subtitles.py`, `SubtitleStylePanel.qml`, settings `subStyle` / `subPresets`, `tests/test_subtitles.py`):
  one style (font, size, colour, bold, outline, none/shadow/box behind with its colour and opacity, lift, force for
  ASS) -> mpv's `sub-*` options (`mpv_options`; libmpv 0.42 has `sub-border-style=background-box`, the outline size is
  the box's padding), applied live by `MpvVideo.subStyle`. Six built-in presets (`PRESETS`, names translated in QML)
  and the user's own (name -> style, at most 24). Bigger/Smaller text move the style's size. It shares the right slot
  with Effects (`openEffects("subs")`). The phone keeps the same shape (`mobile/lib/core/sub_style.dart`), draws
  subtitles itself (`SubtitleOverlay`; media_kit's view is off) and sends its style with `play`, so a subtitle the
  PC burns in (`hls.sub_options`) looks the same. QML: `top`/`bottom` are Item's own (FINAL) properties.
- **Snapshots** (Shift+S, `snapshots.py`, `Backend.snapshotPath`, `tests/test_snapshots.py`): `Pictures/P2P Stream Play`
  (a profile: `<profile>/Pictures`), named `<title> 00-12-34.png` (an episode by its `videoTitle`, the video position,
  " (2)" on a clash); mpv's `screenshot-to-file` with subtitles. Never into the downloads folder (PRIVACY says so).
- **Always on top** (setting `alwaysOnTop`, `Backend.keepOnTop`, `Main.applyOnTop`; the sidebar's pin, the player's
  and the tray's menu, Ctrl+T): asks Windows (`SetWindowPos` HWND_TOPMOST), never Qt's `WindowStaysOnTopHint`: that
  flag on a shown window made it 1 x 25 px bigger each time (Qt works the frame out again). Asked again on every
  visibility change and after `leavePip` (Qt sets its own flags then).
- **Picture in picture** (`Main.enterPip` / `leavePip`, `PlayerPage.pip`): the same window turns frameless and on
  top (a second window would need a second GL context for mpv). **Hide the window while its flags change**, or
  Windows draws its title bar over the page when it comes back; set the geometry back **before** the 960×620
  minimum, or Qt warns and clamps it. HDR mode is off while in PiP.

## TMSP Deck: phones (`app/p2pstream/deck/`, `deckbridge.py`, `PhonesPage.qml`, `mobile/`)
Phones watch the PC's videos (concept: `docs/tmsp-deck-concept.md`; design: `DESIGN/project/Phones*.dc.html`, the
phone app `DESIGN/tmsp-deck/`). Phase 1 is built: LAN pairing, roles, the library, direct play, and HLS with ABR.
Phase 2a is built: the relay from outside the home and the pairing link for friends. Phase 2b is built: video from
outside over WebRTC (P2P, TURN when it must). Live A is built: a room for up to 4 phones straight to the PC. Not yet:
Live's stage (voice, camera, raised hands) and broadcast (audience ≤ 30; needs a media server: the owner's OK first).
- **Live (`deck/live.py`, `tests/test_live.py`, `LiveConsole.qml`, `LivePanel.qml`, `LiveOverlay.qml`; phone
  `deck/live_rtc.dart`, `ui/live_screen.dart`, design 06a/08)**: **like a live stream: the host's player leads.** Go live
  (console) opens the room, then the video in the player; phones join whenever they like and see that second. The
  player sends `deck.liveFollow(position, paused)` every second and `deck.liveTracks` (aid, sid or an external
  subtitle file, subtitle style) when they change; leaving the player ends the room (asks first, in the Live panel).
  **`Feed` = a second libmpv in encoding mode** (as `deck/hls.py`): `o=tcp://127.0.0.1:<port>`, `of=mpegts`,
  `hls.video_filter` to ≤ 720p (`out_size`), h264_nvenc (else libx264; baseline, no B-frames, a keyframe each second,
  CBR 3.5 Mb/s, nvenc `tune=ll`/`zerolatency`) + Opus 48 kHz, the host's `aid`. **Subtitles**: a text one
  (`text_subs`: not PGS/VobSub, PlayerPage sends `image`) is hidden from the picture (`sub-visibility=no`) and its lines
  go out as `liveSub` events on the room's clock (observe `sub-text` + `sub-start`/`sub-end`: mpv reads ahead, so
  queue them by time; clear the queue before the run starts, not after: mpv had read the first line by then); each
  phone draws them in its own `subStyle` (a phone's screen is small). A picture one is **burned in** with the host's
  style (`subtitles.mpv_options`). The room's state has `subs` / `burned`; `Room.retrack` tells the phones (a phone that had joined never heard of a subtitle change), and a phone shows its CC button for a burned one too, to say why it can't be restyled. Python reads the TCP stream with PyAV and paces it at real time (TCP backpressure
  holds mpv); **pace on video only** and release sound from a queue by its time (AAC comes in ~170 ms runs: waiting
  on sound sent the picture in bursts). **mpv quits only while somebody reads its output** (`_drain`, `test_a_run_stopped_midway_lets_its_encoder_quit`): a run stopped mid-way (a seek, other tracks, End live) with the connection left unread waits in a write for ever, and with it closed logs "Writing packet failed" and never quits either; every such mpv stayed in memory with ~12 threads (the host grew from 0.5 to 1.5 GB in an evening of live rooms). HLS runs write files and quit fine. mpv closes its output only when it quits: `end-file` terminates it, **once** (`quit_once`: that and the run's own
  end calling `terminate()` together hung both, and the test suite with them). A seek or
  a track change is a new run; HDR tries libplacebo, then zscale. **Sync** (`Room.follow`): the room runs LEAD 0.3 s
  ahead of the player (the phone's delay); > 0.08 s further ahead = `hold`: 4 ms later per picture until back (the
  player's sound-card clock runs ~0.7 % slow; holding still for the gap froze phones 0.3 s every 40 s), behind by > 0.5 s or
  ahead by > 3 s = a new run at position + LEAD + `startup` (measured, smoothed); never ask again while a run starts
  (`settling`: asking every second never caught up). Measured: within ±0.03 s. **Episodes**: `DeckBridge.liveFollow`
  sees the player's Streamer on another file and moves the room (`Room.switch`: a new Feed on the same clock, the
  phones keep their seats and tracks) only once the player plays on steadily (it opens at 0 then jumps to where the
  episode was left: following both opened the room twice). `Fanout` hands the same `av.Packet`s to every phone's
  `PacketTrack`. Set H.264 as the codec preference (`Fanout.add_to`) or aiortc picks VP8. **The room's clock is the
  wall clock**: packet times never go back across pause, seek and episodes. **`p2p.ice` is answered on the p2p line
  too** (only `p2p.offer` is refused there): a phone away from home is on that line when it joins, and without the
  TURN login its seat had only private addresses (a black picture, dropped after `SETUP`; the log says which now).
  Signaling: the PC offers (`live.join`
  answers the offer, the phone sends `live.answer`; TURN from `p2p.ice` for phones away from home).
  `Room.public(device)` is in the `state` frame and the `live` event (`here` = this phone has a seat; it lags the
  join's answer, so the phone leaves only after it was true), plus `liveChat` / `liveHeart` events. Roles: every
  live.* is a Viewer action; `Room.may` checks who the room is for. **Profiles**: `live.profile` / live.join's
  `profile` = {name, face (an emoji), color (0-7)} (`clean_profile`; the same 8 colours in `Theme.faceColors` and the
  phone's `kFaceColors`), on seats, chat and hearts. `liveHeart` carries the sender (the host's too: `Room.heart`,
  `deck.liveHeart`) and every phone floats it in that colour; **Photos**: `live.profile`'s `pic` = a JPEG/PNG of at
  most 6 KB in base64 (`PIC_MAX`, so it fits one 11 KB frame; the phone shrinks it with image_picker to 96 px), keyed
  sha256[:12] (`clean_pic`); seats, chat and hearts carry only the key, a phone asks `live.pic {key}` once per key
  and caches it, QML gets `summary["pics"]` (`LiveFace.pic`, round by a MultiEffect mask). The phone sends it with
  `live.profile` after its seat is up, not in `live.join`; no `pic` keeps the old one, "" removes it. the phone mutes the room by `enabled = false` on its
  audio track (only there). **In the player**: a LIVE chip (viewers), the Live
  panel in the drawer slot (seats, chat, End live) and `LiveOverlay` (TikTok-style: new messages fade in 12 s, hearts
  float up the right; the host types there, not in HDR mode: the overlay window takes no focus; `keysOn` checks
  `typing`; while that line shows, `MpvVideo.subRaise` = `LiveOverlay.footRaise` moves the PC's subtitles above it,
  outside `subStyle`, which phones get). **The chat rises above the subtitles** (`PlayerPage.subTop` -> `LiveOverlay.subTop`:
  px from the foot, an estimate of two lines of mpv's 38/720 size x the style's size, over 4 % + lift + `subRaise`;
  0 with no subtitle track on): a message is up to 42 % wide and lay across them. The host's line is a rim and a
  glow of one shared `Gradient` (`ov.neon`, its middle stop moved by `flow`) over dark glass, by เฮีย's wish. `P2PSTREAM_LIVE_STATS=1` logs pictures sent, the longest gap and the sync every 5 s.
  **A GPU driver reset (TDR, `nvlddmkm` 153) froze the app and later the PC** while HDR mode + RTX VSR + RTX True HDR
  played and the room encoded on NVENC (2026-12-11); with RTX off it ran clean. Not yet proven which one.
  **Ending never waits on a phone** (`Room.close`: `on_change` first, seats dropped together with `DROP` 3 s each,
  `tell` with `TELL` 3 s per line): a phone that vanished left aiortc's `pc.close()` or a send waiting for ever, End
  live did nothing and logged nothing (`DeckServer._call` is fire and forget; it logs a failure now).
  **Music** (`Feed.music`, `live.music_graph`, `test_a_song_goes_live_with_a_picture_made_for_it`): a file with no
  picture still goes out as H.264, so no phone or browser changed: mpv's `lavfi-complex` draws it (the cover = `vid1`,
  the file's own picture or `cover_art_files` from `host.live_source`'s 5th value; blurred behind and whole in the
  middle; `showfreqs` bars under it; 1280x720, 25 fps, 900 kb/s). The bars' stream leads and `overlay` repeats the
  cover's one frame, so the run ends with the song. **Its look** (เฮีย: the first one was not pretty): the background is the
  cover made small, blurred and made big again (a blur at full size came out as blotches after encoding); the cover's
  round corners are a `geq` on alpha, worked out once; the bars are cut apart by `drawgrid` (its one line across is
  put outside the picture: `h=ih*2:y=ih`) and mirrored; the bars' own copy of the sound gets `highshelf` +12 dB and
  +10 dB first (they sat low on the left; showfreqs' `minamp` can't go above 1e-6, so no `ascale=log`).
  **It has the look of the host's visualizer** (`tracks["viz"]` = `backend.visualizer`, sent by
  `PlayerPage.liveTracks` for a song only; another pick is a new run, as other tracks are): spectrum = those bars,
  waveform = `showwaves` cline, sine = the low notes (two `lowpass` at 160 Hz) as a `p2p` line made thick by
  `dilation`, terrain = the bars blurred into a ridge with `lagfun` trails, ring = the cover as a circle and the
  strip of bars (and its mirror) bent round it by `remap`. All in the host's colours (`_ramp` = MusicVisualizer's
  ramp, `_tint`: `alphaextract` + `alphamerge` over a gradient). **Anything that is the same in every picture (the
  gradient, remap's two maps, a fade) is made by `geq` once: `trim=end_frame=1,loop=-1:1`**; geq on every picture
  is slow. `dilation` and `lagfun` want planar pictures (`format=gbrap`; with rgba the graph gave no picture and no
  error). ffmpeg's `gradients` source did not spread four colours evenly. They are like the host's looks, not the same.
  No `vf`, `aid` (the graph names `[aidN]`) or subtitles then.
  **Since 1.34.7 that filter picture is only the fallback** (`live.PAINT`, `Feed._paint`): เฮีย saw at once that it was
  not the host's visualizer. The room's picture is now the same drawing: `deck/vizpaint.py` is `MusicVisualizer.qml`
  in Python (same levels, easing, five looks; QPainter on a QImage, 5 - 19 ms a picture; **change one, change both**)
  and `deck/songpic.py SongStream` reads the song with PyAV, draws 25 pictures a second and writes them raw (bgra)
  with the song's own sound packets as one NUT stream on a socket, which the feed's mpv encodes like any video (no
  `start`: the stream begins at `SongStream.start`, a packet's edge, and the run's `at` is that). The levels come
  from `LiveBands`: a second libmpv decodes the song untimed through `bands.graph(direct=True)` into a text file read
  while it grows (~50 x real time; a run waits up to `CATCH_UP` for them, and draws `LEAD_IN` 3 s unseen first so
  trails and the waveform are full). **mpv can't join the two itself**: pictures as `external-files` are seeked with
  the song (a stream can't: "EOF reached" after one picture), are not picked without `vid=N`, and mpv does not wait
  for them (the whole song encoded in 0.3 s with one picture); it also takes the stream's first timestamp as 0. PyAV
  refuses a socket's `makefile()` to write to: a small class with `write()`. Text (the axis, the legend) only with
  a `QGuiApplication` (tests have none). A song's `aid` 0 and 1 are the same track: no new run for it.
  The room's title is the track's "title · artist"; `public()` has `music`. **Go live at once**: `deck.goLive(lid)`
  (a video's menu, the player's `playerGoLive` chip) emits `liveWanted`; `Main.goLive` starts the room for everyone,
  named after the video, then `backend.play`; with a room already on air it opens the console instead. Dev:
  `P2PSTREAM_DEV_OPEN=golive`.
  `DeckBridge.live*` slots; `P2PSTREAM_DEV_OPEN=live[:on]`. MAX_DIRECT = 4 (SEATS).
- **From outside the home (2a, `deck/relay.py`, `tests/test_relay.py`, phone `core/link.dart openLink`,
  `test/relay_test.dart`)**: PC-WRAP-LINK's `class Relay` (as Desktop Deck's D-124) on `link.idevgis.com` (the same server as `link.desktop-deck.com`, the name until 1.33.2, which still answers), shared
  with Desktop Deck (เฮีย 2026-12-10), our own paths `/ws/tmsp-host` + `/ws/tmsp/<rid>` and key. The PC keeps one
  WebSocket (`tmsp-hello` key + `rs`; rid = b64url(SHA-256("tmsp-rid"‖rs)[:16]), `rs` in phones.json DPAPI'd); each phone
  is a `relay.Line` driven by the same `HostSession` (`via` "relay"), so the relay only forwards sealed frames. Over the
  relay: no covers/bands (the cover server is LAN only; `covers` "" → the phone draws posters), `play` acks `away` (the
  phone then tries the LAN alone, `Deck.tryLan`, and switches if home), max 4 phones per rid (the relay's cap).
  **The key is not in the repo** (public): `P2PSTREAM_RELAY_KEY`, else the gitignored `deck/relay_key.py` that
  `p2pstream.spec` writes from `~/.tmsp/relay_key` (= the server's `PCWRAP_LINK_TMSP_KEY` in `/etc/pcwrap-link.env`);
  none = "nokey" (no link in the Pair dialog). Server side: PC-WRAP-LINK commit 38720bc (`TMSP = Relay("tmsp", …)`,
  Caddy opens the two paths, `selftest.py tmsp_checks`), deployed 2026-12-10; changing it needs เฮีย's OK each time. `P2PSTREAM_RELAY_HOST=ws://127.0.0.1:<port>` points at a local
  relay (`tests/test_relay.py FakeRelay`). **Pairing over the relay** needs the QR / link (`r=`/`w=` + `k`; a typed code is
  `scan_required`) and the owner's yes: the session sends `{"t":"asking"}`, `DeckServer.ask_req` shows in the Pair dialog
  with the phone's name (the `pair` frame carries its intro now) and `words.check_words(k, nonce, cnonce)` (3 of 256
  words, `deck/words.py` = `mobile/lib/core/words.dart`), 120 s; refused / closed = `refused`, the code is spent and a new
  one shows. A yes keeps `ask_req` until the phone is saved (`_paired`), or the GUI took a used code for a refusal.
  `_pair` runs as a task so a phone that leaves cancels the question. State carries `relay {r, w}` (kept through
  relay blips; absent with `via` set = Reach from anywhere off → the phone forgets it) so phones paired at home learn
  the way in. The phone tries the LAN first and the relay 1.5 s later (`kLanHeadStart`), "Relay · ms" in the top bar.
  Dev: `P2PSTREAM_DEV_OPEN=phones:link` opens Pair and copies the link (a dev phone script can pair from the clipboard).
- **Peer to peer from outside (2b, `deck/p2p.py`, `tests/test_p2p.py`, phone `lib/deck/p2p.dart`)**: as Desktop Deck's
  D-125 (desk_rtc), aiortc 1.17 on the PC, flutter_webrtc on the phone. A phone on the relay asks `p2p.ice` (the relay's
  coturn login from `tmsp-ready.turn`) and sends `p2p.offer` (no trickle: the PC answers with every candidate). Two data
  channels: `deck` (the same sealed tmsp/1 frames; the phone signs in again with its token, only as the phone that
  asked; `via` "p2p") and `http`, a tunnel to the PC's own loopback servers (`session.send` rewrites
  `http://127.0.0.1:` to `http://pc.p2p:`; the phone's proxy maps it back), so HLS, Original with Range, covers and
  bands work as at home. `links()` ranks lan > p2p > relay. The phone keeps the relay until the P2P session is up
  (`Deck._tryStraight`: swap only after `_attach`; a failure before that keeps the relay, after it is the new line's).
  **More requests than `MAX_OPEN` wait their turn** (`Tunnel.waiting`, up to `MAX_WAIT`, then 429; `_next` starts a
  video's requests ahead of covers and bands, `/c/` `/b/`): the phone's home page asks for every cover at once
  (its `P2pTunnel` has no limit of its own; the web page's has 6), and the 429s left drawn posters and refused a
  video opened in that moment (138 in the owner's log in one day).
  Found the hard way: **a cancelled request must free its tunnel slot at once** (`Tunnel._cancel` shuts the socket
  down): the player's cancels held all `MAX_OPEN` 8 and everything else got 429. **HLS: the newest request wins**
  (`Hls._asks`): an older waiter that would restart the encode gives up (404), or two levels asked at once restarted
  the encode for each other forever. **aioice asks STUN from every address** (Hyper-V/WSL switches: 5 s to gather):
  `_load` patches `aioice.ice.get_host_addresses` to IPv4s with a default route (`cast.net.routed_ipv4s`,
  `GetIpForwardTable` via ctypes) and IPv6 as is (0.03 s). Its loggers are at WARNING; never log SDP or TURN logins.
  `p2pstream.spec` collects aiortc/aioice + `pylibsrtp`, `google_crc32c`, `av` (~+50 MB). **The QR's `h=`** is
  `cast.net.lan_ipv4s()` (routed, else CGNAT/Tailscale; no virtual switches) and **the friend link has no `h=`** (the
  house's private addresses mean nothing elsewhere; the phone accepts an empty `h` when `r=` is there). Dev:
  `--dart-define=TMSP_FORCE_RELAY=true` makes a phone connect through the relay (then P2P) even at home, after pairing.
- **Protocol tmsp/1** = Desktop Deck's wrapdesk/1 (its ADR-0002) with the label swapped: QR pairing with a one-use
  6-digit code + 16-byte key (5 min, 3 wrong tries), a 32-byte token per phone, then every frame ChaCha20-Poly1305.
  `deck/crypto.py` and `mobile/lib/core/tmsp_crypto.dart` are checked against wrapdesk/1's vectors
  (`tests/data/wrapdesk1.json`, copied from DESKTOP-DECK) and the Dart side against `mobile/test/data/tmsp1.json`
  (made by the Python side): change one, change both. QR: `tmsp://pair?v=1&h=<ips>&p=<port>&c=&n=&s=<agent>&m=<home>&k=`.
- **Roles are the PC's** (`deck/session.py ACTIONS`): every phone pairs as Viewer; `DeckServer.set_role` is called only
  from the Phones page (with a confirm for Remote). No command changes a role (`unknown_action`). The session checks
  the role on every command and `LibraryHost.run` checks again. A Viewer sees "ready / downloading xx %", never peers,
  speeds or limits. A Viewer **may play a video paused on the PC**: it is resumed for that viewing and paused again on
  `stop` (unless Pause all or a full disk: those win).
- **A Remote adds videos and goes live** (`host.run` `add` / `addFile` / `goLive` / `endLive`,
  `test_a_remote_phone_adds_videos_and_sends_the_pc_live`; phone `remote_screen.dart showAddVideo` / `goLive` /
  `endLive`, `Deck.addTorrent`): `add` takes only a `magnet:` link; a .torrent file comes as `addFile` pieces of
  6144 bytes in base64 (one frame holds 11 KB; `up` id + `seq` in step, 8 MB in all = `TORRENT_MAX` = the phone's
  `kTorrentMax`), is saved as `<data>/deck/added/<sha1>.torrent` and added with `Library.add` (no player opens).
  `goLive` runs `DeckBridge._remote_live` on the GUI thread (`host.go_live`): `busy` with a room on air, else
  `liveWanted` as the PC's own menu (the PC's player opens and leads). The phone picks the file with `file_selector`,
  with no type filter (phones' pickers don't know .torrent and grey every file out).
- **A Remote runs the Phones and Link pages** (`session.ACTIONS` `mg.*`, `host.manage` = `DeckBridge._manage` on the
  GUI thread, `test_a_remote_phone_runs_the_phones_and_link_pages`; phone `ui/people_screen.dart`, "Phones and Link"
  in the control room; two tab tiles Phones / Browsers, groups `_Group` of `_Line`s in one card: เฮีย wanted it in parts): `mg.pair` starts the same offer as the PC's Pair dialog (`startPairing`; one offer, shared)
  and the phone polls `mg.pairing` every 2 s (the code as it changes, `ask` = `asking`, `done` = the new phone's
  name); `mg.answer` is the owner's yes for a phone pairing through the relay; quiet for 30 s = `stopPairing`
  (`_remote_pair`, in `_tick`). `mg.block` / `unblock` / `unpair` never on itself. Link: `mg.link` (state, address,
  waiting invites without secrets), `mg.linkOn`, `mg.members` (paged), `mg.invite` / `inviteText` / `revoke`,
  `mg.memberBlock` / `memberRemove`. **Not there on purpose: roles (the PC's alone; the test checks no action has
  "role" in its name) and New address.** The phone draws QRs itself (`qr` package, `QrBox`; `qrPng` for sharing
  with `share_plus`): a QR as SVG from the PC would not fit a frame. `phones` rows carry `id` for a Remote.
- **Server** (`deck/server.py`): websockets on its own asyncio thread, port **47295**, plus a small
  HTTP server for covers under a per-connection key. It listens only while a phone is paired or the Pair dialog is
  open (`DeckBridge._ensure_server`). Commands run in worker threads and reach the Library through `DeckBridge._Gui`
  (a queued signal + Future; on the GUI thread it calls directly, or quitting deadlocked).
- **One frame holds 11 KB of JSON** (`crypto.MAX_INNER_BYTES`, wrapdesk/1's size): a bigger answer became `too_large`, and
  an album's 100 tracks showed no list. `library` and `video` answer in pages (`host._page`, `from` → `next`, -1 = done);
  the phone's `Deck.paged` asks until done. Any new command whose answer grows with the library must page too.
  Album tracks carry `title` / `artist` from their tags (`epName`, "Tracks", "100 tracks") and `art`: their cover (tags'
  picture or the folder's cover.jpg) is served as `<lid>:<file index>` (`LibraryHost._art`, pictures only). An album opens
  straight on its player page (`PlayerScreen(start: false)`: idle until a track or Play; head + track list, no More on
  your PC). A series' player lists every episode the same way (`_TrackRow` with `cover`: the show's picture, its number,
  this phone's watch progress from `me`; `video` rows carry `title` SxxEyy / `artist` the show from the PC). **Visualizer on the phone**: its libmpv's ffmpeg is stripped (no astats, bandpass, pan, asplit, amerge, aformat: probed), so the PC works each finished track out (`deck/bands.py`: a second libmpv, ao=null untimed, the 16 bands into `ametadata=mode=print:file='C\:/...'`, ~5 s for 4 min) into 20 frames/s x 16 bytes, cached as `<covers>/<lid>/<index>.bands` and served at `/b/<key>/<lid>:<index>` (Info `bands`); `deck/spectrum.dart` plays it along with the position. Track rows carry `sound` (codec, rate, bits, channels, kb/s) for the tags. **Background play**: `deck/playback.dart` (audio_service: Android mediaPlayback service + notification, iOS
  UIBackgroundModes audio); media_kit's `Video` pauses in the background unless `pauseUponEnteringBackgroundMode: false`.
- **Its port** (`DeckServer.ports`, `PhoneBook.port` in phones.json, `test_deck_port_is_kept_and_moves_on_when_taken`):
  the port used last first (paired phones saved it), then 47295-47304 (`PORT_SPAN`), a random one only when all
  are taken; the one it got is saved. Another app on 47295 (a second copy of this app, as when a demo profile
  runs beside the installed one) used to give a random port each start and paired phones never found the PC again.
  The phone (`Deck._search`) tries its saved port, then the whole range at once; only its own PC (agent id in the
  hello, then the token) is taken, and the new port is saved. Keep `kPortSpan` (pair_uri.dart) = `PORT_SPAN`.
- **Video** does not go through the WebSocket: `play` makes a `Streamer` per phone and `serve_lan(<the address the
  phone connected to>)`, the TV path, so piece rushing works; it waits up to 25 s for `head_ready` else `not_ready`
  (the phone retries). Plain HTTP on the LAN with a random path (PRIVACY says so). Positions are per phone
  (`PhoneBook`, `<lid>` or `<lid>:<file index>` for a series).
- **Quality / HLS with ABR** (`deck/hls.py`, `tests/test_hls.py`; phone `lib/deck/hls_proxy.dart`, `ui/quality_sheet.dart`,
  `test/hls_proxy_test.dart`; design 04b): `play` with `quality` (auto / 1080 / 720 / 480 / audio; "original" or none =
  the file as before) also answers `hls` (base, levels, seg, count). **No ffmpeg.exe**: a second libmpv in encoding
  mode (`o=`, `of=segment`, vo/ao=lavc; h264_nvenc, else libx264; ~40x real time at 720p, ~6x for 4K HDR) reads the
  Streamer's own localhost server (`Streamer(host="127.0.0.1").serve()`), so pieces are rushed for it. **Segments line
  up across levels and runs**: `fps=` makes it CFR, `g` = one GOP per segment, no scene-cut keyframes (`no-scenecut`,
  `sc_threshold=0`), a run from segment n uses `start=n*seg` + `output_ts_offset`; so the phone may mix levels freely
  (the decoder re-inits on the size change). A request the running encode won't reach within REACH starts a new run
  there; a run pauses AHEAD segments past the last request. Gotchas found: **mpv adds its streams in the order their
  encoders open** (a run that seeks has the sound first: PID 0x100 was audio in one run and video in the next, "No
  start code is found"), so `fix_pids` rewrites every segment to video 0x100 / audio 0x101 (PMT + CRC) when served;
  `mpegts_flags=+initial_discontinuity` stops "Packet corrupt" between files; **the last segment is only closed when
  the encoder quits** (`end-file` comes first: terminate, then `ended`); `container-fps` is an average (24.0094), so
  `frame_rate` snaps to the standard rates; ofopts paths need `%len%` quoting (`C:`). HDR10/HLG: libplacebo tone
  mapping, zscale+tonemap if it won't start. **ABR is on the phone**: the proxy (loopback HTTP for media_kit) fetches
  whole segments one at a time, AHEAD ahead. Each sample is the lower of **the PC** (the level's rate x segment
  seconds / whole request: how much faster than real time it came, so a slow encode counts) and **the network**
  (bytes / transfer after the headers, only from segments ≥ 1 MiB). Plain bytes / time dropped 1080p to 720p on a
  fast Wi-Fi at the end credits (257 KB, 13x real time, "10 Mb/s"): VBR makes dark segments tiny, and a small body is
  latency and TCP ramp. Estimate = min(fast, slow average, last), 720p first, up one step only with ≥ 2 segments in
  hand (player cache counted), down at once. Measuring at the player would lie: mpv stops reading when its cache is
  full. `cache-secs` 30 for HLS, so the level last fetched is ~30 s ahead of the picture: the chip and route card show
  `HlsProxy.levelAt(position)` (Auto), or the size picked. Switching Auto ↔ a size is seamless from the next segment
  not yet fetched; Original / Audio open again at the position.
- **The logo in the QR codes** (`QrLogo.qml` in the Pair and Invite link dialogs; the phone's `QrBox` / `qrPng`,
  `test/qr_logo_test.dart`): a white plate 19 % of a side, drawn over the finished code. **The code stays at error level M:**
  measured with OpenCV on blurred, tilted, dim pictures (60 each): at 280 px M reads 59 without and 56 with a plate of
  18 %, Q 52 / 49, H 32 / 21: a higher level's smaller squares cost more than its repair gives. Don't make the logo bigger
  (26 %: 42). Change the PC and the phone together.
- **Block** (`PhoneBook.block` / `blocked`, `DeckServer.block` / `unblock`, the Phones page's Block menu: 15 min, an
  hour, a day, or until unblocked): the phone stays paired (role, positions, token kept) but `_auth` answers
  `{"t":"error","code":"blocked","until":<epoch, 0 = no end>}`, only after its MAC checked out (nobody else learns of
  it), and the PC drops it at once and stops its stream. The phone keeps the PC and retries (`DeckStatus.blocked`).
  Pairing it again with a code shown on the PC starts it over unblocked.
- **The PC's name for phones** (`PhoneBook.pc_name` = phones.json `name`, "" = the computer's name; `PcNameCard.qml` on
  the Phones page, `DeckBridge.pcName` / `setPcName` / `computerName`, `server.clean_name`: printable, one line, ≤ 40):
  like a channel name. `DeckServer.set_name` sets every live session's own `Info` copy and pushes `state` (the phone
  renames its saved PC from `state.name`, no phone change needed); the pair QR's `n=` carries it, so an open Pair dialog
  makes its code again. `test_the_pc_names_itself_for_phones_and_they_see_it_at_once`.
  **Its picture and colour** (like a channel's logo; `PhoneBook.pc_look` = phones.json `look`, `server.LOOK_ICONS` /
  `LOOK_COLORS` / `clean_look`, `DeckBridge.pcIcon` / `pcColor` / `setPcLook`, `PcLook.qml`, Edit on `PcNameCard`):
  ids only, in `Info.extra["look"]` so `state` carries it (`DeckServer.set_look` updates each session's own copy and
  pushes). The phone draws the same paths and colours (`mobile/lib/ui/pc_look.dart`; change both together), keeps each
  PC's look in `SavedPc.icon` / `color` (the PC list shows offline PCs' too) and shows the app's logo for a PC that
  sends none (older). Not in the QR (kept short): a new phone gets it with its first `state`. Dev: `P2PSTREAM_DEV_OPEN=phones:edit`.
- **Traffic** (`LibraryHost.traffic`, once a second from `DeckBridge._tick`): `Streamer.lan_sent` counts what the LAN
  server sent; the rate is averaged over 5 s (players read in bursts). The page shows it per phone ("x to this
  phone", Streaming now / Sent this viewing / how much of the video the PC has); the sidebar's **Phones card** (its own
  section; เฮีย wanted it short and pretty: one row of stacked phone tiles with a state dot each, "0/4 online" over
  role counts as icons, the pair QR; a slim strip with the title and the total rate only while one watches; the
  whole card opens the page) shows the total.
- **PhoneBook** (`<data>/deck/phones.json`): `home` (homeId, for partners later), `agent`, phones with role and
  intro (name, kind, app, build, model, os); tokens DPAPI-encrypted on Windows. Unpair deletes the row and its positions.
- **The phone app** (`mobile/`, Flutter 3.50 with Material from the `material_ui` package, `com.idevgis.tmspdeck`):
  `lib/core/` is the protocol without Flutter, `lib/deck/` the connection (reconnects with backoff; `auth_failed` =
  unpaired on the PC: forget; `Deck.videos` is the library, fetched every 3 s, and a ping every 12 s for "Direct · ms";
  theme and playback choices in `store.pref`), `lib/ui/` the screens, **built to `DESIGN/tmsp-deck/project/Phone.dc.html`**:
  `kit.dart` holds its tokens (`Tok` = const T, dark/light), the gradient, the fonts (Sora / Inter / Geist Mono, bundled
  under OFL in `assets/fonts/`, registered with `LicenseRegistry`), its icon paths (`kIcons` = const I) and the drawn
  posters (`Poster`: the PC's cover over art picked by a hash of the id; an album, the row's `music` = `Library.is_music`,
  gets a record over sound bars instead; the library's hero is blurred with `blur`); `cards.dart` the shared tiles; one file per
  screen (library + All, details + the paused sheet, player, remote + Limits + Peers, settings + About + Phones, pair);
  **Several PCs** (`Deck.pcs` / `pc`, `DeckStore.pcs` = `tmsp.pcs` + `tmsp.current`; a phone from before
  with one `tmsp.pc` is moved over, `test/store_test.dart`): connected to one at a time, as PC-WRAP Deck's "Your PCs".
  `pcs_sheet.dart` opens from the PC chip (▾) and Settings ▸ Switch PC: pick one (`Deck.select`), Pair another PC,
  Forget (the next PC takes over). Pairing an already-paired PC replaces its token. `Deck._gen` drops a connect
  still running for the PC switched away from, and a failed pairing goes back to the current PC. Design board 03f.
  **Home** (`library_screen.dart`, design 03b): a swipeable hero (`PageView`, Ken Burns, story bars that fill over
  7 s), LIVE NOW (`LibraryScreen.onLive`), Continue as big cards, then rows by kind in 16:9 (getting ready, series,
  movies; music square): covers are video frames, a 2:3 crop cut faces off. Filters live only in See all. Fonts have
  no ♪: use `Ico('note')`. `shell.dart` the floating tab bar (Remote only for a Remote; Live only while the PC's room is open to this phone, the bar hidden in the room). The `phones` command gives
  the Phones screen (a Viewer gets its own row only); `limits` takes up -1 = don't upload. media_kit (libmpv) plays; Android needs `usesCleartextTraffic` and iOS `NSAllowsLocalNetworking` for the
  LAN HTTP. `flutter test` / `flutter analyze` must pass. `pubspec.yaml`'s version is written by `tools/version.py`.
- **Playlists on the phone** (`core/queue.dart` = `playlists.py`'s order, `test/queue_test.dart`; `ui/playlists_screen.dart`,
  Home's "Your playlists" row, `Deck.playlists` / `playlistCmd` / `playlist(id)`, `PlayerScreen(queue:)`): shuffle and
  repeat in `store.pref` (`plShuffle`, `plRepeat`); lists are fetched every 5th library refresh and after a change. A PC
  from before playlists answers `unknown_action`: `playlistsOk = false` hides the row and the buttons (asked again
  every ~5 min). The playing list is a snapshot taken at Play and plays on whatever `autoNext` says. Replay (Repeat
  one, a list of one) asks the PC for `play` again: a finished media_kit player is not seeked. Reorder uses
  `onReorderItem` (its new index is the final place, what `pl.move` wants). The icons `playlist`, `shuffle`,
  `repeat`, `repeatOne`, `grip` are the PC's `Icons.js` paths: change both together.
- **Share links on the phone** (`core/share.dart` = the page's `link/_/share.js`, `test/share_test.dart`; `Deck.shareBase`
  / `shareLink` / `openShared` / `wanted`, `details_screen.dart shareVideo`, `main.dart _openLink`, `Shell._follow`):
  the same link as the Link page's, `https://link.idevgis.com/<host key>#/<video>/<track>/<seconds>`. A phone is not
  a Link member, so the PC tells it its Link address in the state (`share`, `DeckServer.set_share`, set every second
  from `DeckBridge._tick`; none while Link is off: no Share button then) and the phone keeps it per PC
  (`SavedPc.share`). **Opened where the app is, else on the web**: Android App Links (the manifest's `autoVerify`
  filter for `link.idevgis.com`; the `app_links` plugin, `flutter_deeplinking_enabled` false) and iOS Universal
  Links (`Runner.entitlements` `applinks:link.idevgis.com`, the App ID's Associated Domains, team `RY57XSVEEQ`) ask
  the site for `link/.well-known/assetlinks.json` (the release key's SHA-256) and `apple-app-site-association`
  (paths of 22 characters only); `deploy.ps1` puts them there and Caddy serves the two paths as JSON (PC-WRAP-LINK
  `@applinks`; every other unknown path answers 200 text/plain). A link whose host key is a paired PC's switches to
  that PC and opens the player at the track and second (`PlayerScreen.at`) once its library is here (dropped after
  60 s). **Any other link at that host** (another PC's, an invite, the page) goes to the browser, and on Android
  **never by a plain VIEW intent**: the system gives this app every link of that site, a Custom Tab's too, and
  url_launcher's sent it straight back, round and round. `MainActivity`'s `tmsp/browser` channel finds the phone's
  browser (who opens `https://example.com/`; the manifest's `<queries>`) and names its package; `_openLink` also
  refuses the same link twice in 10 s. Check on a phone: `adb shell pm get-app-links com.idevgis.tmspdeck`
  (`verified`; only an APK signed with the release key) and `am start -a android.intent.action.VIEW -d <link>`.
  iOS: เฮีย tried Universal Links on an iPhone (2026-12-16) and they work; Apple's servers cache the association file for a day or more.
  **Chat programs' own browsers** (LINE, Facebook, Instagram: เฮีย tapped a link in LINE on an iPhone and got the page)
  keep https links to themselves, so neither App Links nor Universal Links ever run. Two answers, both in every
  maker (`share.js OUT` / `appLink` / `inApp`, `share.dart kShareOut` / `fromAppLink`, `links.SHARE_OUT`): the link
  carries `?openExternalBrowser=1` before the # (LINE's own switch: it hands the link to the system; the page drops
  it from the address bar), and in such a browser (`inApp(navigator.userAgent)`) a link to a video shows the
  `.appbar` (outside `#app`, so no redraw touches it) with **Open in TMSP Deck** = `tmsp://open/<host key>/<video>/
  <track>/<seconds>` (a path, no #: some web views drop it). The app takes the scheme (Android: a filter for host
  `open` only; iOS `CFBundleURLTypes`, which also gets a scanned `tmsp://pair`: `fromAppLink` answers null and
  `_openLink` drops it) and turns it back into the https link.
  **On the PC**: Copy share link in a video's menu (`LessonMenu`, the whole video) and the player's menu (what
  plays, at its second: `lib.streamer.file_index` when the video has several files), `Main.copyShare` ->
  `DeckBridge.copyShareLink` -> `links.share_url` (= `share.js targetHash`); hidden while Link is off.
  **Two things a link found** (`player_screen.dart`): the PC's `stop` ends whatever the phone plays (it takes no
  heed of the id), and a page pushed over an open player starts before the old page is disposed (once it has slid
  away), so the old page's `stop` cut the new stream: black, then "ended", the episode ticked and the next one
  began. `_PlayerScreenState._last` = the page that asked to play last; only that one sends `stop`. And **a file
  begins at its second by `Media(url, start:)`** (mpv's own `start`): a `seek` sent when the length came was lost
  on a series' MKV (a song and a film took it). HLS still seeks (its length may be there before `open` returns).
- **iPhone builds** (no Mac): Codemagic, `codemagic.yaml` at the repo root, workflow `ios-testflight`, started by hand.
  It signs with the account's API key `desktopdeck-asc`, the cert `idevgis-distribution` and the profile
  `tmspdeck_appstore` (App ID `com.idevgis.tmspdeck` with App Groups `group.com.idevgis.tmspdeck` and Push, for Live
  Activities and background pushes later; a new capability or extension = a new profile, fetched again in Codemagic).
  App Store Connect: "TMSP Deck", Apple ID 6845540792. The build number is pubspec's: one TestFlight upload per
  version (the workflow stops if it is already there). `ITSAppUsesNonExemptEncryption` = false, as Desktop Deck.
- **Pictures along the seek bar** (`deck/strip.py`, `tests/test_strip.py`; phone `lib/deck/film_strip.dart`,
  `player_screen.dart _Scrub` / `_filmFor`, `test/film_strip_test.dart`; the same shape as Desktop Deck's
  `film_strip.dart`, 0.2.79): **the phone says which moments, the PC only cuts.** A sheet = `n` pictures, the first
  at `at` ms and one every `step` ms after, 5 in a row (`COLS`), at most 25 (`MAX`), longest side 160 px, as one
  JPEG, at the cover server's `/s/<key>/<video>[:<file index>]/<at>-<step>-<n>` (the state's `strip`, "" through
  the relay; the tunnel's queue counts `/s/` with covers and bands). One sheet of 20 over the whole video when the
  player has the length (`FilmStrip._loadWide`), fine sheets (25 pictures, `stripStepFor` apart: 1 s for a short
  video up to 4 min for a very long one) only around a dragging finger, 6 kept decoded. **Cut with PyAV alone**
  (the build leaves out Pillow and numpy): `skip_frame = NONKEY` and a seek to the key frame before each moment
  (a key frame is whole and near enough for a picture 160 px wide), then one filter graph `scale → format=yuvj420p
  → tile` and one MJPEG frame; 20 pictures take 0.3 – 0.9 s on the demo files. `Strips` cuts one sheet at a time,
  keeps 32 in memory and never tries a file again that failed. **Only a file that is all on the PC**
  (`Library.file_on_disk`: a hole decodes as green blocks; Tears of Steel at 5 % gave "no picture") and not music;
  anything else is 404 and the phone's strip is `dead` (no bar, the plain line). HDR pictures are not tone-mapped
  (PyAV's ffmpeg has `tonemap` but no `zscale`). Tried on the Xiaomi against the app run from source with a
  scratch profile: pairing a phone with a second copy on the same PC needs the link with `h=` and `p=` (the typed
  code always asks port 47295, the installed app's).
  **On the page** (`link/_/strip.js` = `film_strip.dart`, `link/test/strip.test.mjs`; `app.js drawFilm` /
  `paintFilm`, `canvas.film` and `.peek` inside `.scrub`, both absolutely placed over the rail so nothing moves):
  sheets come through the tunnel (`deck.state.strip`) and are decoded with `createImageBitmap`; the strip's key has
  the length in it, so a new episode makes a new one. A mouse over the bar (`hover`) shows the peek as a drag does.
  `openPlayer`'s fifth parameter was once named `started` and hid the helper of that name: a series opened from the
  library threw and never started (found here by the console; `playing` now).
  **In the PC's own player** (`filmstrip.py`, `SeekBar.qml` `film*`, `FilmPeek.qml`, `PlayerPage.filmSource` /
  `askFilm`): QML asks `image://strip/<video>:<file index>/<at>-<step>-<n>` (`StripProvider`, a
  `QQuickImageProvider` with `ForceAsynchronousImageLoading`: a cut takes up to a second; its own `Strips`) and
  works the moments out itself (the same numbers as `strip.js`). `backend.filmStrip()` gives the address or ""
  (music, not whole yet: asked again every 20 s). **A tile is an `Item` with `clip` over the whole sheet moved
  under it**, not `sourceClipRect` (one cached pixmap for every tile). The strip makes the seek bar, and so the
  controls, 40 px taller (`controls.height` follows `seek.implicitHeight`). **The peek lives in `stageUi`**, not in
  the seek bar: it stands over the picture, and in HDR mode only that layer (moved into `stageOverlay`) can.
  QML: `left` is Item's own (FINAL), hence `barX`. The peek's round corners are a `MultiEffect` mask and its shadow a
  `MultiEffect` shadow (stacked faint shapes showed as rings over a bright picture); `aim` = where the mouse is. Dev: `P2PSTREAM_DEV_SHOW=film` (`SeekBar.devHover`).
- Tests: `tests/test_deck.py` (ports: random; the video test uses 46896/46897 like test_cast), `tests/test_version.py`.

## Link members: browsers (`app/p2pstream/deck/links.py`, `LinksPage.qml`, `link/`, `tests/test_links.py`, `test_link_web.py`)
People watch this PC's videos in a browser at `https://link.idevgis.com/<host-key>` (design: PC board 09 Link,
TMSP Deck board 10 Link on the web). A Link member is **always a Viewer**; a separate group from phones
(`<data>/deck/links.json`), because the way in is different.
- **The address** = a second room on the relay with its own `rs` (same `rid_of`), fixed until **New address**
  (`LinkBook.regenerate`): a new `rs`, **every member and waiting invite removed**. A browser that was away sees the
  old address as "offline" (nobody answers there): there is no way to tell it apart.
- **The way in** (`links.py`'s docstring has the derivation): an invite link (`#i=` 16 bytes) or an invite key
  (8 characters, PBKDF2 200 000 rounds), each one use, one day; the first browser is the member. No prompt on the PC
  (เฮีย's call). Handshake = tmsp/1 with `join` in place of `pair`; the hello has `link: true`, the PC's `name` and
  `look`. 10 wrong invites in 10 min (from anyone) lock invite keys for 10 min. MAX_PEERS 4 (the relay's cap).
- **Video** needs the P2P line (`deck/p2p.py`): through the relay `play` answers `away`. HLS (`quality: "auto"`) for
  video, the original file for music. A subtitle is burned in by the PC (`sub`, -1 = off).
- **The live room** takes a Link member as it takes a phone (`DeckServer.live = Room(self._every)`: phones' and
  browsers' sessions; `LinkSession(live=srv.live)`): the same `live.*` commands and events, one of the same 4
  seats. The console's audience is "Everyone" (phones + members) or "Choose who" (`LiveConsole.guests`). On the page:
  `core/live.js LiveSeat` (ICE from `p2p.ice`; the PC offers, the answer carries its candidates; receive only, so no
  permissions; a browser that refuses sound without a tap plays muted with a **Tap for sound** button), a LIVE card
  in the library and the room screen in `app.js` (`ui.room` from `state.live` and `live` events; **the first
  `state` comes before `deck.on` hears of it**, so the room is also read from `deck.state` when the status turns
  online). A member sends a name and a colour, no photo. Removing or blocking a member (or a phone) kicks its seat:
  a seat whose picture is up outlives its connection (`Room.kick`). Dev: `P2PSTREAM_DEV_OPEN` only runs in
  screenshot mode (`P2PSTREAM_SCREENSHOT` + a long `_DELAY` and `P2PSTREAM_DEV_LEAD` to keep the app up).
- **Share links** (`link/_/share.js`, `app.js follow` / `address` / `share`, `link/test/share.test.mjs`):
  `/<host key>#/<video id>/<file index>/<seconds>`, after an invite if there is one (`#i=<invite>/<video>/…`).
  **In the fragment, never the path**: a video's id is its torrent's info-hash, and a path reaches the server (and
  would need a Caddy rule). `ui.goto` is read at load, kept through the join (which clears the #) and opened once the
  library is here (`follow`, from `refresh`). While a video is open `address()` keeps the bar at `#/<id>[/<track>]`
  with `replaceState(history.state, …)` (the state is what `closePlayer` checks before `history.back()`). A link
  pasted into an open tab comes as `popstate` (setting only the # fires it: closing the player there first wiped the
  target), so that handler follows a target before it closes anything. Share = `navigator.share` on touch, else the
  clipboard. `follow` strips the # from the entry under the player before `openPlayer` pushes: left there, the Library
  button's `history.back()` read the link again and opened the player once more. The Library pill (`.back-pill`) sits outside the stage's `.ui` so it can stay over an album (`.stay`).
  The music bars set `--beat` (0..1, the bass) on the stage; CSS scales the cover with it.
- **Playlists on the page** (`_/core/queue.js` = `playlists.py`'s `play_order` / `step`, `test/queue.test.mjs`; `app.js`
  `ui.queue`, `playList`, `queueStep`, `queuePlay`, `queueLine`; the PC's `pl.*`): a Playlists tab, a playlist's screen
  (rows dragged by their handle with pointer events, `touch-action: none`; **`draw()` does nothing while `ui.drag` is
  set**, so a refresh can't move rows under the finger), the Add to playlist sheet (About = the whole video, the `+`
  on an episode row = that file; the `+` is a `span[role=button]` because `.ep` is itself a button). Shuffle / repeat
  are the browser's `prefs.plShuffle` / `plRepeat`. The playing list is a snapshot taken at Play. `openPlayer(row,
  autoplay, at, queued)`: without `queued` it ends the playlist; it no longer pushes a second history entry when the
  player is open. The library's pages carry `data-page` and `draw()` morphs only within the same page. While a list
  plays the stage has Previous / Next in place of the 10-second jumps, for films too.
- **Media controls on the page** (`app.js mediaNow`, Media Session API): metadata (an episode: its title under the
  show; a track: title, artist, album), the cover as the tunnel's blob URL, play / pause / seek / next / previous
  (`stepEpisode`), position state; in the live room metadata only (the host leads). Called from `drawStage`,
  `drawLive` and `draw`; the metadata is replaced only when its key changes.
- **The page** (`link/`: plain ES modules, no build step, no dependencies but `_/vendor/hls.light.min.js`): `_/core/`
  is the protocol (ChaCha20-Poly1305 written out in `chacha.js`, since WebCrypto has none; HMAC/HKDF/PBKDF2 are
  WebCrypto's), `deck.js` the connection (relay, then P2P; the http tunnel takes 6 requests at once, the PC allows 8),
  `player.js` (hls.js with a loader that reads from the tunnel; a level switch is `nextLevel`, seamless), `app.js`
  the screens, `i18n.js` English + Thai (keyed by the English). `art.js h('tag#id.class')` parses the id itself:
  Chrome accepts `createElement('div#x')`, Safari throws. CSP in `index.html`: nothing loads from another site.
  `node --test "link/test/*.test.mjs"` (vectors shared with the PC: `link/test/data/`); `tests/test_link_web.py` runs
  `link/test/e2e.mjs` in Node against a FakeRelay and the real LinkGate (skipped without Node).
  **It looks like the phone app** (`mobile/lib/ui`, `Phone.dc.html`; เฮีย: the first look was "ไม่น่าใช้"): a hero with
  slides and story bars (`slides()`, `ui.hero`; the bar's `animationend` brings the next slide, so reduced motion
  stops it), a Viewer chip, LIVE NOW, the floating bar (`tabs()`: a zero-height sticky `.dock` at the end of the
  scroller), `.ambient` (the poster blurred behind the player and the room), the route card, the phone's episode rows
  and seats. **Never rebuild what is on screen** (`art.js morph(a, b)`): the library is fetched every 5 s and
  `replaceChildren` made the page blink (covers faded in again, animations restarted). `draw()` morphs the library;
  `drawStage`'s `.mid`, `drawAbout`, `drawList` and the room's seats build a fresh element and morph it in.
  **Music**: `spectrum.js` draws the PC's bands file (`state.bands` + `<lid>:<index>` through the tunnel, as the
  phone's `spectrum.dart`; asked again every 3 s while the PC works it out) on `canvas.viz` over the cover, by
  `media.currentTime`. Not Web Audio: sound routed through an AudioContext stops when a phone's screen locks. An
  album's player has Previous / Next track in place of the 10-second jumps.
  Handlers live in `el._on` behind one `dispatch` listener so morph can hand them over; `data-keep` keeps a poster
  whole while its key is the same; an svg is compared by `outerHTML`.
  Dev: `node link/tools/serve.mjs` + `?relay=ws://127.0.0.1:<port>` (taken only on localhost).
- **The server**: Caddy on `link.idevgis.com` (and the first name, `link.desktop-deck.com`, kept for older versions,
  old invites and members who joined there: a browser's membership belongs to the address it joined at) serves `/opt/tmsp-link/web` (`/<22 characters>` → index.html,
  files under `/_/`; PC-WRAP-LINK `server/Caddyfile`, changing it needs เฮีย's OK each time). `link/tools/deploy.ps1
  -Server <ssh host>` puts `index.html` + `_/` there (swapped in whole). **Deploy after every version bump**:
  `tools/version.py` writes `link/_/version.js`.
- **The card a chat app shows** (`link/index.html` og: tags, `link/_/card.png` from `app/tools/make_link_card.py`): the
  same for every address. LINE took the `<title>` and the `<noscript>` text, not the og: tags ("needs JavaScript"
  as the card's text): keep both worded as an invitation. Chat apps cache a card per address for days.
- iOS "Add to Home Screen" has its own storage: it is another browser to the PC and needs its own invite.

## AI control: an MCP server (`app/p2pstream/aiserver.py`, `aibridge.py`, `AiDialog.qml`, `tests/test_ai.py`)
An AI assistant on this PC runs the app over MCP (context property `ai`; the card under **This PC**). Off until
turned on (setting `aiOn`); `aiAccess` = look | play (the first pick) | manage. Design: PC boards 01t (`MainAi*.dc.html`, Main's `dialog` ai | aiOff).
- **`aiserver.py` is the protocol and the door, plain Python** (no `mcp` SDK in the build: it would bring starlette,
  uvicorn and pydantic for five methods). Streamable HTTP in its simplest form: `POST /mcp`, one JSON-RPC message
  in, JSON out, `GET` = 405 (nothing is pushed). `initialize` answers the client's protocol version when it is one
  of `PROTOCOLS`, else the newest. **Four locks before a message is read:** 127.0.0.1 only; `Host` must be this
  address (DNS rebinding); an `Origin` (a browser) must be too, and `OPTIONS` is 403: no web page may call it;
  `Authorization: Bearer <token>` (`hmac.compare_digest`). `allow_reuse_address = False`: on Windows "reuse" lets
  two programs listen on one port. Port 47311-47320, the one used last first (`ai.json`).
- **The level is read at every call** (`Server._call`); `tools/list` is the same at every level, and a tool above
  the level answers an `isError` result that says which level it needs and that only the owner can change it (so
  the assistant can tell its user). Tool errors are results (`isError`), not JSON-RPC errors; a tool that raises
  answers "failed" and the server lives on.
- **The tools** (`AiBridge._tools`, 25): look = `library` (query, kind, pages of 50), `video`, `now_playing`,
  `search_tracks` (songs by title / artist / album, one album per GUI call), `playlists`, `playlist`; play = `play` (id, `file` = an episode's or track's file index), `pause`, `resume`,
  `seek`, `next`, `previous`, `set_volume` (**at most 100**; the player goes to 200), `stop`, `play_playlist`,
  `playlist_create / rename / add / remove / move / delete` (owner "pc": the lists the Playlists page shows);
  manage = `downloads`, `pause_downloads`, `set_speed_limits`, `add_video` (a magnet link only).
  **Not there on purpose:** removing a video or files, storage, phones and roles, Link, the live room, updates,
  quitting, this switch (the test checks the names). **An answer never holds** a path, a magnet link, a tracker's
  or a peer's address: an assistant is somebody else's computer (PRIVACY says so; change both together).
- **The player is QML's**: `PlayerPage.mediaTick` calls `ai.report(...)` every second (what `now_playing` answers)
  and a `Connections` on `ai` does `pauseAsked` / `seekAsked` / `stepAsked` / `volumeAsked` / `episodeAsked` /
  `stopAsked`, as it does for the media keys. Server threads reach the library through `deckbridge._Gui`
  (`ai.stop()` closes it when quitting, before `deck.stop()`).
- **`play` / `play_playlist` answer when the sound runs** (`_started`, up to `START_WAIT` 12 s, waiting on the server's
  thread), else with the `state` it got to and `why` (`_state_now`: also "blocked" = downloading is paused or the storage
  is full while the file still needs parts). mpv's own error words are not passed on (they can hold an address).
- **The token** (32 random bytes, `<data>/ai.json`, DPAPI'd with `deck.phones.protect`) never reaches QML: the
  dialog's Copy buttons call `ai.copy("command" | "config")`, which puts `claude mcp add --transport http p2pstream
  <address> --header "Authorization: Bearer …"` (or the `mcpServers` JSON) on the clipboard. `newToken` = everyone
  out. Never log it, a call's arguments or an answer: the log has tool names only.
- The test calls from a thread while the test's thread runs `processEvents` (a tool waits for the GUI thread).
  Dev: `P2PSTREAM_DEV_OPEN=ai` / `ai:on` (a scratch profile: it saves `aiOn`). A real client to try it with: the
  `mcp` package's `streamablehttp_client` (dev only; it asked for 2025-11-25).

## Updates (`app/p2pstream/updater.py`)
The app checks `api.github.com/repos/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/releases/latest` 20 s after start and then
once a day (setting `checkUpdates`, on by default). PRIVACY.md describes exactly this request: change both together.
- A release needs its `-windows-x64-setup.exe` asset: the app downloads it, checks the SHA-256 GitHub lists for it
  (`digest`) and its size, and on **Restart to update** quits, lets go of the mutex, then runs it with
  `/SILENT … /relaunch=1`. `installer.iss` starts the app again only when it sees `/relaunch=1`.
- **Always offer the latest, never the next one.** A check from "available" or "ready" is quiet (`Updater.busy`,
  the offer stays up) and moves on to a newer release, deleting a Setup downloaded for an older one. Opening the
  Updates dialog checks again in every state but checking/downloading, the daily check runs in "ready" too, and
  **Restart to update** looks once more first (offline: installs what it has). An offer that never re-checked made
  people install 1.6.2 and then 1.7.0. `test_updater_offers_the_latest_not_the_next`.
- **The app must be gone within ~3 s of starting Setup**, or Setup (silent, `/CLOSEAPPLICATIONS`) finds it running,
  can't close it, takes "Abort" and rolls back (`update-setup.log` in the data folder says so). 1.29 - 1.31 failed
  that way with a phone connected: a deck worker thread waited 10 s (`GUI_WAIT`) for a GUI thread that had quit, and
  Python waits for its threads. Now `DeckBridge.stop` closes `_Gui` (waiters are cancelled, later calls refused),
  `app.py` leaves with `os._exit` once Setup is started, and `installer.iss InitializeSetup` waits up to 30 s for the
  exe to be free when `/relaunch=1` is given (that helps the older versions: the waiting Setup is the new one).
- Only an installed copy (`unins000.exe` next to the exe) updates itself. Portable and dev runs open the release page.
- The release body is shown as the notes, cut at `## Download`. **What's new** after an update reads the bundled
  `CHANGELOG.md` (added to the exe in `p2pstream.spec`), so every release needs its CHANGELOG section.
- Dev: `P2PSTREAM_UPDATE_URL=<url>` points the check at a fake release; `P2PSTREAM_DEV_OPEN=updates` or
  `whatsnew:<old version>` opens the dialog for a screenshot.
- Tests that run the Qt event loop must delete the Qt objects they made (`shiboken6.delete`): a leftover
  listener or mpv view crashed later tests.

## Casting (`app/p2pstream/cast/`)
`CastManager` (plain Python, threads) finds TVs and runs one session per cast on a worker thread; `caster.py`
is the QObject the player polls. The TV pulls the video from `Streamer.serve_lan()`, a second server on the
LAN address that routes to the TV (same random token, closed when casting stops), so piece rushing works for
the TV's reads too. DLNA is our own SSDP + SOAP code (`dlna.py`); Chromecast uses pychromecast; AirPlay uses pyatv.
- **Send SSDP from every local IPv4.** On Windows with Hyper-V/VPN adapters, a plain multicast M-SEARCH goes out
  on the wrong adapter and finds nothing.
- Chromecast: pass `stream_type=BUFFERED`, or the receiver treats the video as live and can't seek.
- pyatv `play_url()` only returns when playback ends, so it runs as a task. Samsung TVs need AirPlay pairing (PIN).
- A DLNA TV that reaches the end just reports `STOPPED`: after it has played, idle means ended.
- Test casting against `tests/test_cast.py`'s fake TV. A real TV is only for a final check: don't change its volume.

## The prototype (`POC/`)
This is the first Tk prototype, kept for reference (see `POC/README.md`). The app never imports from `POC/`;
copy ideas across instead. `cd POC && python test_stream.py` must print `ALL TESTS PASSED`.

## Roadmap ideas
- **TMSP Deck**, beyond phase 1 (see its section above): watching from outside the home (relay + WebRTC, reusing
  Desktop Deck's desk_rtc; it plugs in under the HLS proxy), pairing links, a Live room (4 seats + broadcast), engine
  partners. Text subtitles as WebVTT and burned-in ASS / PGS when transcoding.
- **A cluster hub** (เฮีย, 2026-12-16): the user's PCs linked to one another and working as one hub (the "engine
  partners" above); not designed yet
- Publish from the app
- A signed catalog (a JSON list of magnets)
- Code signing
- A macOS build
- Browser viewers via WebTorrent (WebRTC hybrid)
- Per-file encryption for paid content
- A web seed on R2/S3 as an always-on fallback seeder
