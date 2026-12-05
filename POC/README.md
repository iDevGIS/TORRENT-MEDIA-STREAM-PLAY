# POC — the first prototype (historical)

> This prototype comes from when the project was called **P2P Edu** and was aimed at teaching videos.
> The project is now **P2P Stream Play**; the real app lives in `../app/` (see the root `README.md`).
> The prototype is kept as a reference and is not developed further.


Share lesson videos over BitTorrent with no central server. Students can **watch while downloading**,
and once they finish they keep sharing with other students.

## Files
| File | What |
|---|---|
| `p2p_core.py` | engine: create torrent, seed, sequential download + local HTTP stream (Range) |
| `p2p_edu.py` | GUI (tkinter): **▶ Watch** tab + **📤 Publish lesson** tab |
| `P2P Edu.bat` | double-click launcher |
| `test_stream.py` | offline end-to-end test (teacher seeds → student streams by magnet) |

## Setup
```
pip install libtorrent
```
VLC is optional. Without it, the stream opens in the browser (MP4/WebM only).

## Flow
1. **Teacher:** Publish tab → pick a video or a whole course folder → *Create torrent & share*
   → send the magnet or `.torrent` to students. **Keep the app open**: you are the first seeder.
2. **Student:** Watch tab → paste the magnet → *Watch now* → the player opens as soon as the
   start and end of the file are buffered. You can seek anywhere; those pieces get priority.
3. With *Keep sharing* on, every student who has finished becomes another seeder.

## How streaming works
- The chosen video file's pieces download **sequentially**, and the head and tail pieces get
  deadlines first (MP4 `moov` and MKV cues live there).
- `Streamer` serves `http://127.0.0.1:<port>/video` with HTTP Range support. Each request waits for
  the pieces it needs and sets deadlines on the next 16 pieces, so seeking works.

## Tips for teachers
- Encode MP4 with the index at the front for a faster start:
  `ffmpeg -i in.mp4 -c copy -movflags +faststart out.mp4`
- **Always keep one seeder online** (a cheap always-on PC or NAS). Pure P2P dies when nobody shares.
- *Web seed*: put the same file on any static host (S3, R2, GitHub Releases…) and enter its URL.
  It acts as a fallback seeder that never goes offline.
- LAN discovery (LSD) is on, so a classroom on one Wi-Fi shares between students at LAN speed.
- The first run triggers a Windows Firewall prompt. Allow it, and forward port 6881 if possible.

## Ideas to build on
- Course catalog: a signed JSON list of magnets, so students see all lessons in one place
- Remember seeding jobs across restarts (save resume data)
- Browser students via WebTorrent (WebRTC); needs hybrid peers
- Package as `.exe` with PyInstaller
- Private/paid courses: encrypt files and hand out keys separately (torrent ≠ access control)
