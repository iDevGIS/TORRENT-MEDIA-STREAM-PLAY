# CLAUDE.md — P2P Stream Play (TORRENT-MEDIA-STREAM-PLAY)

**P2P Stream Play**: watch videos over BitTorrent while they download, then keep sharing them. There is no central server.
Viewers are also sources. The app is TORRENT-MEDIA-STREAM-PLAY. Owner: เฮีย (จารย์ตั้ม). It is a base to build other work on.
The project was called "P2P Edu" (teaching videos) until 2026-12-06. Everything in `app/` was renamed:
the `p2pstream` package, the `P2P Stream Play` data, settings and downloads folders, and the `P2PSTREAM_*` env vars.
`p2pstream/migrate.py` moves an old install on first start. The old name only survives in `POC/` and in code names
such as `Lesson`. In docs and UI text, say "videos" and "peers", not "lessons", "teachers" or "students".

> Scope: only for the owner's own or licensed content. Do not use or extend it to fetch or stream
> pirated material. This was raised at the start of the project and the answer stays no.
> `POC/test.torrent` is a third-party movie release from a private tracker, and it contains a personal
> passkey. Never use it as test data and never commit it. Test with self-made torrents (`test_stream.py`)
> or legal ones (Ubuntu ISO, Blender open movies such as Big Buck Bunny or Sintel).

> **Work log:** every session, append what was done, decided and learned to `บันทึกการทำงาน.md`
> (local only: it is in `.gitignore`, because the repo is going open source)
> (one `## YYYY-MM-DD` section per day, newest at the bottom). Design source lives in `DESIGN/` (see its README).

## The app (`app/`, v0.2.0 — 2026-12-06; see `CHANGELOG.md`)
The real product: **Python 3.12 + PySide6 6.12 (QML) + libtorrent 2.1.3 + libmpv** (python-mpv 1.0.8,
`app/vendor/mpv/libmpv-2.dll`, a GPL build). Read `app/README.md` first (layout, commands, gotchas).
```
cd app
python -m p2pstream                 # run (P2PSTREAM_PROFILE=<dir> for a throwaway profile)
python -m pytest -q              # must print 8 passed
python tools/i18n.py --check     # after changing any qsTr()/translate() text
```
UI text: English source strings in QML `qsTr()`; translations live in `app/tools/translations.py`.
Test ports 46893–46898 (keep dev seeders such as `tools/seed_lesson.py` on 6893 away from them).

## Stack (POC)
- Python 3.12 (Windows, ROG box) · `libtorrent` 2.1.3 (pip) · tkinter GUI · stdlib `http.server`
- VLC at `C:\Program Files\VideoLAN\VLC\vlc.exe` (optional; falls back to the browser)

## Files
The prototype lives in `POC/` (moved there on 2026-12-05). The real product will be built separately and must not import from `POC/`; copy ideas across instead.

| File (`POC/`) | Role |
|---|---|
| `p2p_core.py` | Engine with no UI: `make_session`, `create_torrent`, `seed`, `add_source`, `Streamer`, `open_player` |
| `p2p_edu.py` | GUI: **▶ Watch** tab (stream) and **📤 Publish lesson** tab (create + seed, magnet, seeding table) |
| `P2P Edu.bat` | Launcher (`pythonw p2p_edu.py`) |
| `test_stream.py` | Offline E2E test: teacher seeds a random 40 MB "lesson.mp4"; the student joins **by magnet only**; byte-exact Range checks mid-download |
| `README.md` | Guide to the prototype (historical; the project overview is the root `README.md`) |

## Commands
```
pip install libtorrent
cd POC
python test_stream.py          # must print ALL TESTS PASSED
pythonw p2p_edu.py             # run GUI
```

## How streaming works (Streamer)
1. Wait for metadata, then pick the largest video file (ignore `.pad/` files from v2/hybrid torrents).
   Every other file gets priority 0, and `sequential_download` is set.
2. Head pieces (6) and tail pieces (2) get deadlines first, because the MP4 `moov` / MKV cues live there.
   `head_ready()` gates the player launch.
3. Local HTTP at `127.0.0.1:<random>`: `/` is an HTML5 `<video>` page and `/video` is the raw stream with
   Range (`a-b`, `a-`, `-n`, 416). Each read maps file offset to piece via `file_offset()` /
   `piece_length()`, sets deadlines on the next `WINDOW=16` pieces, waits for `have_piece`, then reads from disk.
4. Once seeding, `Streamer.complete = True` (skips the piece checks). If "Keep sharing" is off,
   the handle is **paused, not removed**, so the HTTP stream keeps working.

## Gotchas (learned the hard way)
- **Localhost and LAN peers ignore `download_rate_limit`.** To throttle in tests, change
  `lt.session.local_peer_class_id` via `get_peer_class` / `set_peer_class`.
- `create_torrent` makes **hybrid v1+v2** torrents (libtorrent 2.x default), so pad files appear in the file list.
- `seed()` doesn't use `seed_mode`: libtorrent re-checks the data on add. That is safer, but slow for huge files.
- The GUI uses `root.after(1000)` polling. Worker threads (hashing) report back through `queue.Queue`,
  never by touching Tk directly.
- One libtorrent session per app, on port **6881**. The first run triggers a Windows Firewall prompt.

## Status (2026-12-05)
- ✅ The offline E2E test passes (seeks at 3% downloaded return the right bytes) and the GUI smoke test passes
- ⏳ Not tested yet: real playback in VLC, and over the internet between two NATed homes
- ⏳ Seeding jobs aren't persisted across restarts (no resume data yet)

## Roadmap ideas
Publish from the app · signed catalog (a JSON of magnets) · cast to TV · installer and signing · macOS build ·
browser viewers via WebTorrent (WebRTC hybrid) · per-file encryption for paid content ·
web seed on R2/S3 as an always-on fallback seeder.
