# TMSP Deck: concept

Status: **concept agreed 2026-12-09.** Built: phase 1 (LAN pairing by QR, Viewer / Remote roles checked on the PC,
the library and direct play, HLS with ABR, one version and build for Windows, Android and iOS) and watching from
outside the home (2a relay + pairing links, 1.28.0; 2b peer to peer over WebRTC with TURN, 1.29.0).
Code: `app/p2pstream/deck/` (PC), `mobile/` (phone). Not built yet: Live's stage (voice, camera, raised hands) and its broadcast for rooms over 4 phones, partners.

> **Scope stays the same as the app's:** only content you own or are licensed to share. TMSP Deck watches,
> controls and broadcasts the library that is already on your own PC. It has no search and no way to fetch
> torrents from outside, and Live is for content you have the right to show to others.

## The idea in one line

Your PC running TORRENT-MEDIA-STREAM-PLAY becomes **your own video station**. It downloads and seeds over BitTorrent,
and phones (yours and your friends') watch from it anywhere, while the download is still running, alone or
together in a live room. Later, several PCs in different places form one **home** and share the load.

Every viewer is still a source: the swarm keeps the files in step between PCs, and phones in a live room can
help pass video on to each other.

## Connecting

- Same stack as our other Deck apps (PC-WRAP Deck, PS-WRAP Deck, Desktop Deck): **scan a QR** once, then the
  phone reaches the PC through the relay (signaling only), STUN, TURN and a direct P2P (WebRTC) connection.
  Reuse Desktop Deck's `desk_core` (pairing URI, crypto, relay, P2P) and `desk_rtc`.
- **Every phone is one mobile client**, a friend's too. A friend who can't see the PC's screen gets a
  **pairing link** (one use, expires in 5 minutes).
- **Pair to a home, not to one PC.** The pairing carries a `homeId` from day one. A home has one PC for now;
  when partners arrive, nobody has to scan again.

## Two roles per phone

Set and switched **only on the PC** (the desktop app). A change takes effect at once, without pairing again.

| | Remote | Viewer |
|---|---|---|
| Browse the library, watch | yes | yes |
| Live peers, seeds, speeds, map (as at the PC) | yes | no (only "ready" / "downloading xx %") |
| Start, stop, pause all, speed limits, storage | yes | no |
| Add a magnet, remove a video, pick episodes | yes | no |
| Control the PC's player | yes | no |
| Run a live room (seats, mute, remove) | yes | no |
| Manage phones, roles, partners, stream settings | **no, PC only** | no |

Rules:
1. **The PC checks every command.** Hiding buttons on the phone is only for looks.
2. **A Remote phone can't change anyone's role, its own included**, so a lost phone can't promote itself or
   throw others out.
3. **Every new phone or friend pairs as Viewer.** Making one Remote is a choice on the PC (with a confirm).
4. Lowering a phone to Viewer cuts its control streams at once; a video it is watching keeps playing.
5. **A Viewer can open a video that is paused on the PC.** The PC downloads only what that viewing needs, and
   the torrent goes back to paused when the Viewer stops. Pause all and a full disk still win: the Viewer
   then watches what is already there, and the phone says why it can't go further.
6. Viewers see every video by default (limiting a phone to chosen videos can come later).
7. Watch positions are kept per phone, with "Continue from the PC".

## Two ways to watch

### Watch (VOD): each phone on its own
- **Direct play** when the phone can decode the original file and the connection is fast enough: the original
  bytes over Range, the same `Streamer` that rushes pieces for the player and for TVs.
- **Transcode** otherwise: the PC's libmpv (NVENC on RTX, else x264) makes **HLS (MPEG-TS, 4 s segments)** at
  Auto / 1080p / 720p / 480p / audio only, **only around what is being watched**, not the whole film. The phone picks
  the level for each segment from the throughput it measures (adaptive bitrate), in a proxy between its player and
  the PC. The phone picks the quality (Original = direct play); Auto is the default.
- Seeking past what is downloaded waits for pieces: the phone shows "getting it from peers", not a spinner.
- Text subtitles go as WebVTT; ASS / PGS are burned in when transcoding.
- **VOD never goes through our servers**: LAN or P2P only. A phone that only gets through TURN is held to a low level.

### Live: everyone at the same moment
- The admin opens a **live channel on the PC**. Every phone sees the same picture at the same second.
- **WebRTC, not HLS**, so the delay is low and the same for everyone.
- **Stage: 4 seats** with camera, voice and chat, connected directly. **Everyone else is the audience**
  (chat and reactions) through the **Stage broadcast**: the PC sends once (WHIP) to the media server, which
  passes it on (WHEP), so the PC's upload stays flat however many watch. This is the model PS-WRAP Link already
  runs (Direct P2P up to 4, Stage broadcast, or Both).
- The audience can **raise a hand** for a seat; once allowed, that phone moves to a direct connection.
- The film's sound **ducks** when someone on stage speaks.
- One shared transcode ladder for the whole room, never one encode per viewer.
- Host side in Python: try ffmpeg's WHIP output (NVENC) for the broadcast and aiortc for the 4 seats (spike first).
- **Built (Live A):** a room for up to 4 phones straight to the PC (`deck/live.py`): PyAV encodes once (h264_nvenc,
  else libx264; Opus) and every phone's aiortc sender gets the same packets; the PC moves everyone (play, pause, seek);
  chat and hearts. The spike: one 720p nvenc encode fed 4 phones at ~47 % of one CPU core.
- **Not yet:** the stage (voice, camera, raised hands, ducking) and the broadcast (audience up to 30). The broadcast
  needs a media server on the relay host and waits for the owner's OK to change the server.

## Engine partners (a cluster, later)

Several PCs in different places make one home and share the load.
- **Files copy themselves**: partners join the same swarms and seed each other. Only the **list of videos** is
  synced, as a signed catalog (already on the roadmap).
- **Load spreading**: a phone pulls from the partner that is nearest, least busy and has the file. Transcoding
  is spread by each PC's GPU.
- **Failover mid-film**: every partner transcodes with the same settings (fixed GOP, same segment cuts), so a
  phone can switch PC at a segment boundary without a jump.
- **Live edges**: the origin sends to partners once; each partner serves the viewers near it.
- Roles live at home level. **Only the main admin PC adds a partner** (an engine-to-engine pairing).
- The Remote role sees the whole home: every partner's load, state and peers, each controllable on its own.

## Phases

1. **One-PC home** with cluster-ready data (`homeId`): pairing, roles, library, VOD with ABR, Remote dashboard.
2. **Live**: channel, 4 seats, audience, chat, voice, camera, raise hand.
3. **Partners**: engine pairing, catalog sync, routing, failover, Live edges.

## Design boards (next)

English boards, a Light row and a Dark row. The mobile boards (03-06) are drawn: `DESIGN/tmsp-deck/` (open `index.html`).

| # | Board | Canvas |
|---|---|---|
| 01 | Desktop: Phones (list, Remote/Viewer, unpair) + Pair (QR, pairing link) | P2P Stream Play |
| 02 | Desktop: Go live console (channel, 4 seats, raised hands, audience, chat) | P2P Stream Play |
| 03 | Mobile: Pair (scan) → Library | TMSP Deck (new) |
| 04 | Mobile: Player (VOD, Auto/1080/720/480, route LAN/P2P/TURN) | TMSP Deck |
| 05 | Mobile: Remote dashboard (Online, peers, limits) | TMSP Deck |
| 06 | Mobile: Live room (stage, audience, chat, raise hand) | TMSP Deck |
| 07 | Desktop: Partners (PCs in the home, load, who has which video): future | P2P Stream Play |

## Open for later

- Where the relay / stage paths and keys for TMSP live on the servers (server changes need the owner's go-ahead each time).
- Shipping ffmpeg (a GPL build, about 100 MB) next to libmpv.
- How many people a live room should take (Stage today: 15 in beta, 30 for the owner).
- Limiting a Viewer to chosen videos.
