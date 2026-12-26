# P2P Stream Play

### Your own enterprise-grade media streaming server

**Watch videos over BitTorrent while they download, then keep sharing them. There is no central server.**

The desktop app is **TORRENT-MEDIA-STREAM-PLAY** (v1.39.0 for Windows · **macOS coming soon**).
Paste a magnet link or open a `.torrent` file. The video starts playing within seconds, long before
the download finishes. When it is done, the app keeps sharing it from the tray. Each viewer is also
a source, so the more people watch a video, the faster it reaches the next person.

> **Only for content you own or are licensed to share.** For example: your own recordings, courses
> and events, a creator's own releases, or open-licensed films such as the Blender open movies.
> This project does not support fetching or streaming pirated material.

https://github.com/user-attachments/assets/53b03ffa-4867-43a0-b1c5-df60533a54c0

The app in 44 seconds, with sound (also [on the site](https://tmsp.idevgis.com/#clip)). Films in it: *Sintel*, *Big Buck Bunny* and
*Tears of Steel* © Blender Foundation, CC BY 3.0.

![The library: continue watching, and videos that are downloading, shared or watched](docs/screenshots/library.png)

## Who it is for

- **Creators and organisations** who publish their own videos without paying for a streaming
  server or CDN. A cheap always-on seeder (a PC, a NAS, or a web seed on static hosting) is enough.
- **Viewers** who want to start watching immediately and seek anywhere while the video is still downloading.
- **Local networks.** Peers on the same Wi-Fi or LAN find each other and share at LAN speed.
  This makes it a good fit for offices, schools and events.

## Features

- **Stream while downloading.** Pieces arrive in playback order, and a seek downloads the piece you jumped to first.
- **Watch on your phone (TMSP Deck, Android).** Pair a phone on your home Wi-Fi with a QR code from **Phones** in the
  sidebar; it shows the PC's library and plays videos and albums straight from the PC, even mid-download. Each phone
  is a Viewer (watch only) or a Remote (also speeds, peers, pause and limits), set on the PC; block or unpair any time.
  A Remote can also add a video (a magnet link or a `.torrent` file from the phone), send the PC live, and look after
  who can watch: pair another phone, block or unpair one, turn Link on or off and invite people. Roles stay the PC's.
  Albums play with their covers, a live spectrum and the sound's details, and keep playing with the screen off.
  A phone can be paired with several PCs and switch between them. Give the PC a name of your own, like a channel
  name ("Living-room PC"), with a picture and a colour as its logo, and every phone shows them.
  Pick the quality on the phone (Auto, 1080p to 360p, sound only, or the original file): the PC makes a smaller copy
  just around where the phone watches, so a 4K HDR film plays smoothly on a weak Wi-Fi.
  Pick the soundtrack (a dub) and subtitles on the phone too, at any quality.
  Away from home, a paired phone still reaches the PC and plays from it, peer to peer (WebRTC, encrypted; through our
  TURN server when no direct way gets through), and a friend can pair with a link you send: it works once, and only
  after you allow that phone on the PC.
- **Watch in a browser (Link).** Turn **Link** on and the PC gets a web address, `link.idevgis.com/…`. Send an
  invite link to one person: the first browser that opens it becomes a Link member, on a phone, an iPad or a
  computer, with nothing to install. Invites work once and last a day; Link members only watch, never control the PC.
  Everything is encrypted from the browser to the PC, and video goes straight between the two (WebRTC).
  The page has the library, episodes and albums (with the cover and a live spectrum), the live room, the system's
  media controls, and **Share**: a link that opens a video, an episode or a moment for another member.
- **VLC-style player**, built on libmpv:
  - subtitles (found in the torrent or added from `.srt`) and audio tracks, each with its own delay
  - **subtitle style** (Subtitles ▸ Subtitle style…): font, size, colour and bold, an outline, a soft shadow or a box
    behind the text with its own colour and opacity, and how high on the picture they sit. Six ready-made looks
    (Default, Large, Yellow, Box, Soft shadow, Cinema), and **Save as preset** keeps your own. It can restyle anime and
    karaoke subtitles (.ass) that bring their own look too. The phone uses the same style
  - volume boost up to 200 %, playback speed, fullscreen, and snapshots (<kbd>Shift</kbd>+<kbd>S</kbd>) saved to
    Pictures with the title and the time in the video
  - **always on top** (<kbd>Ctrl</kbd>+<kbd>T</kbd>, the pin in the sidebar)
  - resume where you stopped
  - **series and courses**: a torrent with several videos becomes a list of episodes in order, with a next-episode
    button, an Episodes menu and "Up next". Only the episode you watch and the next one download.
  - **music and albums**: an album plays its tracks in order, one after another, with a Tracks panel (covers,
    titles and artists from the files' tags, search); while music plays, the screen shows the sound live
    (Spectrum, Waveform, Sine wave, Ring or Terrain). Each track shows whether it's downloaded, and its format
    (FLAC 24/96, MP3 320k), length and size
  - Windows media controls: what's playing shows in the media flyout and on the lock screen, and the media keys
    play, pause and skip
  - **sound effects** (Audio ▸ Equalizer…, <kbd>Ctrl</kbd>+<kbd>E</kbd>): a ten-band equalizer from 31 Hz to 16 kHz
    with twelve presets (Bass boost, Treble boost, Vocal, Speech, Rock, Jazz, Classical…). Drag a band and you hear it
    at once, with no gap in the sound; the whole sound is turned down by the biggest boost, so it never clips. The live
    spectrum of what is playing shows faintly behind the bands, so you can see what you are boosting
    - **sound space**: under the presets, the sound as it would ring in a place: Studio, Room, Club, Concert hall,
      Church, Stadium or Cave, with an Amount slider. For videos and music, stereo and surround; heard on this PC only
  - **picture effects** (Picture quality ▸ Adjust picture…): brightness, contrast, saturation, gamma and hue, each
    with its own reset, shown on the video as you drag. Both effects are kept for every video
  - **picture in picture** (<kbd>Ctrl</kbd>+<kbd>P</kbd>): a small always-on-top window in the corner
  - picture modes: Sharp upscaling and Smooth motion
  - **picture size** (<kbd>Z</kbd>): fit, fill, stretch, 1:1, or **crop black bars**: it finds the bars burned into the
    video and zooms them away, and when an IMAX scene opens up to the full frame it shows all of it at once
  - **the picture at a glance**: resolution (4K, 1080p…) with an **HDR10**, **Dolby Vision** or **HLG** chip, codec,
    bit depth and frame rate next to the sound panel, and a live **Video info** panel (<kbd>V</kbd>): size shown,
    screen refresh, mastering peak, decoder, upscaler, dropped frames, buffer and a bitrate graph
  - **upscaling** for small videos: Sharp, **AMD FSR**, **NVIDIA Image Scaling** or **AI super resolution** (FSRCNNX,
    best for slides and text), on any GPU
  - **HDR output** (<kbd>H</kbd>): HDR10 and Dolby Vision videos reach an HDR screen in real HDR (Windows HDR on), and
    on an NVIDIA RTX card **RTX Video Super Resolution** (AI upscaling to your screen) and **RTX Video HDR** (SDR made HDR)
  - **sound panel**: the track's audio system (Dolby Digital Plus, TrueHD, Atmos, DTS-HD MA, DTS:X, AAC, FLAC…),
    its channels (2.0, 5.1, 7.1, 5.1.2…) and rate, a round speaker scope where each channel's beam grows with its level (the sub pulses in the middle), and a live ribbon of the sound with the left side above the line and the right below
  - **Auto volume**: every video at the same loudness (EBU R128, −16 LUFS), or **Night mode** for speech you can
    follow: dialogue up, explosions down, and surround folded to stereo with the centre channel up front
  - **Sound output**: play through the device you pick (speakers, headphones, the TV or monitor over HDMI, a USB DAC),
    switched mid-play; if it is unplugged the system default plays until it is back, and if it won't start (a broken
    driver) the sound moves to the next speakers or headphones
  - **control downloading and sharing while you watch**, and keep the library sidebar open next to the video (<kbd>B</kbd>)
- **AI control (MCP).** Let an AI assistant on this PC run the app: "what is playing?", "play the next episode",
  "make a playlist of these albums". Off until you turn it on under **This PC › AI control**; it listens on this
  computer only, with a key, and you pick what it may do: look only, play, or manage. It can never remove a video.
- **Library.** Cards with real video thumbnails, live progress and a "Continue watching" hero, in five views:
  Grid, Icons, List, Details (a table you can sort) and Tree (a series or an album opens to its episodes or tracks),
  with Groups to put them under Series, Movies and Music. **Playlists** of your own: whole videos, single episodes
  and single songs mixed as you like, played through with shuffle and repeat, on the PC, the phone and the web page
  alike (each keeps its own), and one song crossfades into the next. A **mini player** in the sidebar keeps what plays going
  while you browse. The sidebar's groups fold away, and one button on the Online card stops and starts every
  download and upload.
  - A details window shows size, speed, peers, amount shared and the files in the torrent.
  - Skip the files you don't need, then pause, continue or remove a video (keeping or deleting its files).
- **Go live.** Watch one video together, at the same second on every phone and browser you let in, with chat and
  hearts. Up to 4 at once, straight from this PC; music goes live too, with a picture made from its cover.
  Start it from a video's menu or the player; your player leads (pause, seek, the next episode, the soundtrack and
  subtitles), and everyone shows with a name, a face and a colour of their own.
- **Storage**: choose the drive and folder for your videos, move the ones you have, and set a space limit (default: no limit).
- **Speed limits** for download and upload, set separately. Computers on the same LAN are never limited. **Don’t upload (0 B/s)** turns sharing off for everyone, LAN included. A single video can have limits of its own (details dialog → Speed limits), which hold back LAN peers too.
- **Peer limit**: the most peers connected at once, for all videos (200 as standard) or a number of its own for one video (Peers page → Peer limit). Fewer peers is lighter on a home router.
- **See your peers**: click the Online card (or the Peers tile in a video's details) for the Peers page: a 3D graph
  (or flat, 2D) of you, your videos and every peer linked to them, coloured by program and marked with its icon, with the traffic flowing
  along the links; a live world map with a curved line from you to every peer's country, comets running with
  the traffic and a feed of who joins and leaves (countries are worked out on your computer, nothing is sent); or a list with each peer's flag and country, address, program, how much of the video it has, the speed both ways, and how you
  are connected; or its trackers: which work, how many peers each gave, seeds and downloaders, the next ask
  (passkeys hidden). The app introduces itself as **BudToZai-P2P Stream Play** (peer ID `-BZ…`), so other programs
  can tell it apart.
- **Know when others can't reach you**: if many peers connect and none of them can connect to you, the Online card
  says so and why (your internet provider shares one address, your router, or a firewall), and what to do about it.
- **Your own files, no torrent**: add files or whole folders from this PC, an external drive or a network drive. They play from where they are, sorted into films, series and albums; new files in a folder show up by themselves. They are never copied, shared over BitTorrent or deleted.
- **Web seeds**: add the address of your own copy on a web or cloud server (details dialog → Web seed), and viewers get the parts no peer has from there. The app checks the address and says what is wrong; **Copy magnet link** takes it along. Give the address of the `.torrent` file too (`xs=`), and a magnet link starts with no peer online at all; **Save .torrent…** writes one with the web seeds in it.
- **Cast to TV**: DLNA smart TVs, Chromecast and AirPlay on the same Wi-Fi. The TV pulls the video from your computer
  while it downloads, and the player becomes the remote. Picked subtitles go along to DLNA TVs and Chromecast.
- **Keeps sharing from the tray** after you close the window, and picks everything up again after a restart. A click on the tray icon opens a panel with speeds, what is downloading and sharing, and quick actions.
- **Updates itself**: checks GitHub once a day (you can turn it off), downloads and checks the new installer, and
  restarts into the new version. After an update, **What's new** shows what changed.
- **8 languages** (English, Thai, Japanese, Korean, Simplified and Traditional Chinese, Vietnamese, Indonesian), with light, dark and system themes.

### Screenshots

<table>
<tr>
<td colspan="2" valign="top"><img src="docs/screenshots/phones.jpg" alt="Phones page"><br><b>Watch on your phones (TMSP Deck).</b> Pair a phone with the QR code under <b>Phones</b> in the sidebar and it plays this PC's videos and albums over your Wi-Fi. The Phones page lists every paired phone and sets each one's role here, never on the phone: a <b>Viewer</b> watches, a <b>Remote</b> also stops and starts videos, sets speed limits, adds videos, goes live and looks after who can watch. It shows how each phone is connected (same Wi-Fi, peer to peer from outside the home, or the relay) and what it is watching. Block a phone for a while, or unpair it. <b>Phones see this PC as</b> a name, a picture and a colour you pick here (Edit), like a channel's name and logo.</td>
</tr>
<tr>
<td colspan="2" valign="top"><img src="docs/screenshots/deck.jpg" alt="TMSP Deck on a phone"><br><b>The phone app.</b> TMSP Deck shows what is on your PC and how much of it is there, and plays a video or a whole album straight from it, at home or from anywhere, with watch positions kept per phone. Albums get their tags, the sound quality (Hi-Res, FLAC, 24-bit and so on) and a spectrum the PC works out, since the phone can't. A <b>Remote</b> phone also has the <b>Control room</b>: speeds, peers, Stop everything, limits, <b>Add a video</b>, and <b>Phones and Link</b>, where it pairs another phone, blocks or unpairs one, turns Link on or off and makes invites. The PC shows with the name, picture and colour set on it. Android for now.</td>
</tr>
<tr>
<td colspan="2" valign="top"><img src="docs/screenshots/link.jpg" alt="Link page"><br><b>Watch in a browser (Link).</b> Turn Link on and this PC gets an address of its own. An address alone lets nobody in: you send an <b>invite link</b> (or read out an <b>invite key</b>), it works once and lasts a day, and the first browser that opens it becomes a Link member, with nothing to install. The page lists every member, who is here now and what they watch; block or remove one any time, or make a <b>New address</b> to start over. Link members only watch.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/views.jpg" alt="The library as a tree, in groups"><br><b>The library your way.</b> Five views next to "Videos on this computer". Here Tree with Groups on: a series opens to its episodes, an album to its tracks, each one a click away.</td>
<td width="50%" valign="top"><img src="docs/screenshots/table.jpg" alt="The library as a table"><br><b>Details view.</b> A table of every video: status, progress, size and files, and more columns in a wider window (peers, speed, shared, added). Click a heading to sort by it.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/mini.jpg" alt="Mini player in the sidebar"><br><b>Mini player.</b> Go back to the library and what plays goes on in a Now playing card in the sidebar: the picture, or for a song its cover with the sound drawn over it; play / pause, previous and next, back to the player.</td>
<td width="50%" valign="top"><img src="docs/screenshots/golive.jpg" alt="Go live"><br><b>Go live.</b> Pick a video, name the room and choose who may join: every paired phone and Link member, or only the ones you tick. They see the same second you do, and can chat and send hearts.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/live.jpg" alt="A live room in the player"><br><b>On air.</b> Your player leads: everyone in the room sees the second you see, through pauses, seeks and the next episode. The LIVE chip counts who watches; the Live panel has the seats (up to 4, straight to this PC), hearts, the chat and <b>End live</b>. New messages and hearts also float over the picture.</td>
<td width="50%" valign="top"><img src="docs/screenshots/live-web.jpg" alt="The live room in a browser"><br><b>The room in a browser.</b> A Link member (here) or a paired phone joins from the LIVE card in its library and gets the picture and the sound in step with the host, the seats, the chat and hearts. Nothing to install, and nothing to allow: the page only receives.</td>
</tr>
<tr>
<td colspan="2" valign="top"><img src="docs/screenshots/strip.jpg" alt="Pictures along the seek bar"><br><b>Pictures along the seek bar.</b> Over the seek bar, a strip of small pictures of the whole video; point at the bar and the picture of that moment comes up with its time, and a click goes there. The same strip is in TMSP Deck on your phone and on the Link page in a browser, where it follows a dragging finger. For a video that is all on the PC.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/stream.jpg" alt="Stream while downloading"><br><b>Stream while downloading.</b> Playing at 4 % downloaded. The panel shows the speed, the peers and the file pieces (the piece the player needs next is rushed, in orange), and switches to pause this download or sharing, or to set speed limits, without leaving the video.</td>
<td width="50%" valign="top"><img src="docs/screenshots/substyle.jpg" alt="Subtitles and their style"><br><b>Subtitles and their style.</b> Found in the torrent, or added from your own <code>.srt</code>, shown earlier or later as you need. Subtitle style sets the font, size, colour, an outline, a shadow or a box behind, and the height on the picture, with six ready-made looks and your own presets. The subtitle on the video follows every change, and the phone uses the same style.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/picture.jpg" alt="Picture modes"><br><b>Picture modes.</b> Picture size (<kbd>Z</kbd>): fit, fill, stretch, 1:1, or crop the black bars burned into a film. Sharp upscaling, <b>HDR output</b> (<kbd>H</kbd>) with RTX Video Super Resolution and RTX Video HDR on NVIDIA RTX cards, and Smooth motion, which matches the video to your screen's refresh rate.</td>
<td width="50%" valign="top"><img src="docs/screenshots/audio.jpg" alt="Audio"><br><b>Audio.</b> Pick the audio track, shift it earlier or later, and turn on Auto volume: the same level for every video, or Night mode for clear speech.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/details.png" alt="Details and files"><br><b>Details and files.</b> Size, speed, peers, how much you shared, and the files in the torrent. Untick the ones you don't need.</td>
<td width="50%" valign="top"><img src="docs/screenshots/limits.png" alt="Speed limits"><br><b>Speed limits.</b> Separate download and upload limits, or don’t upload at all. Computers on the same LAN are never limited.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/equalizer.jpg" alt="Sound effects"><br><b>Sound effects.</b> A ten-band equalizer with presets (<kbd>Ctrl</kbd>+<kbd>E</kbd>). Changes are heard as you drag, with no gap, and nothing clips. Behind the bands, faintly, the live spectrum of what is playing.</td>
<td width="50%" valign="top"><img src="docs/screenshots/adjust.jpg" alt="Adjust picture"><br><b>Adjust picture.</b> Brightness, contrast, saturation, gamma and hue, in the Picture quality menu. The video changes as you drag; double-click a slider to set it back.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/sound.jpg" alt="Sound panel"><br><b>Sound panel.</b> The audio system of the playing track (Dolby Digital Plus, Atmos, DTS:X, AAC…), its channels and rate, a speaker scope with a beam per channel, and a live ribbon of the left and right sides.</td>
<td width="50%" valign="top"><img src="docs/screenshots/sidebar.jpg" alt="Sidebar in the player"><br><b>Sidebar in the player.</b> Press <kbd>B</kbd> or the sidebar button to keep your library in view while you watch. Pick another list and the video stops.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/video.jpg" alt="Video info"><br><b>Video info.</b> Press <kbd>V</kbd> or click the picture badge: a live HUD with the signal path from the file to your screen (source, decoder, scaling, HDR or SDR out), frame rate, dropped frames, buffer, bitrate and the picture's brightness in nits.</td>
<td width="50%" valign="top"><img src="docs/screenshots/about.jpg" alt="About"><br><b>About.</b> The team behind the app, from the bottom of the sidebar or the tray menu.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/cast.jpg" alt="Cast to TV"><br><b>Cast to TV.</b> Finds DLNA TVs, Chromecast and AirPlay on your Wi-Fi. The TV pulls the video from your computer, and the player becomes its remote.</td>
<td width="50%" valign="top"><img src="docs/screenshots/light-th.png" alt="8 languages, light and dark"><br><b>8 languages, light and dark.</b> Here in Thai with the light theme. It follows your system's language and theme until you pick one.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/playlists.jpg" alt="Playlists"><br><b>Playlists.</b> Lists of your own, under My library: whole videos, single episodes and single songs mixed, in the order you drag them into. Add from a video's menu, or one track or episode from its row in the Tree view. Phones and browsers keep their own too; everyone sees and plays everyone's, and only its owner changes one.</td>
<td width="50%" valign="top"><img src="docs/screenshots/queue.jpg" alt="A playlist playing"><br><b>A playlist playing.</b> The list goes on by itself, with Next and Previous, Shuffle and Repeat; the playlist button shows it beside the picture. Songs crossfade into each other, over as many seconds as you set (0 to 15), on the PC, in TMSP Deck and on the Link page.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/music.jpg" alt="Music visualizer"><br><b>Music visualizer.</b> Music doesn't play over a black screen: the sound is drawn live as Spectrum, Waveform, Sine wave, Ring or Terrain, in step with what you hear. Pick one at the top; the player remembers it.</td>
<td width="50%" valign="top"><img src="docs/screenshots/tracks.jpg" alt="Album tracks"><br><b>Albums play as tracks.</b> A torrent of music starts at track 1 and goes straight on to the next one. The Tracks panel (<kbd>E</kbd>) shows each track's cover, title and artist, with a search box for long albums; only the track you play and the next one download.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/peers.jpg" alt="Peers graph"><br><b>See your peers.</b> Click the Online card: a 3D graph of you, your videos and every peer sharing them, coloured by program, with the traffic flowing along the links. Drag to turn it, or switch to 2D, a list, or the trackers.</td>
<td width="50%" valign="top"><img src="docs/screenshots/world.jpg" alt="World view"><br><b>World view.</b> A live map of where your peers are (<kbd>W</kbd>): a line from you to every peer's country, comets running with the traffic, and a feed of who joins and leaves. Countries are worked out on your computer; nothing is sent.</td>
</tr>
</table>

<sub>Videos in the screenshots: *Tears of Steel* and the *Sintel* and *Big Buck Bunny* trailers, © Blender Foundation, [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/), shared to the app over a local test swarm. The subtitle text is ours. The album *Night Signals* is synthesized by us for the screenshots. The peers on the Peers page, the phones on the Phones page and the Link members are made up.</sub>

## How it works

1. The app joins the swarm with libtorrent and downloads the video's pieces **in order**.
   The first and last pieces come first, because the MP4 index (`moov`) and the MKV cues live there.
2. A local HTTP server (`127.0.0.1`) serves the video to the player with **Range** support.
   Each read waits only for the pieces it needs and moves the next pieces to the front of the queue.
   This is why seeking works mid-download.
3. Each piece is checked against its hash before it is played. When the download finishes, the
   video is shared with the swarm until you pause or remove it.

## Download

- **Windows 10/11 (64-bit):** from the [Releases](https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/releases) page get
  - `TORRENT-MEDIA-STREAM-PLAY-1.39.0-windows-x64-setup.exe`, the installer. It installs for your user only (no admin
    prompt), adds a Start menu shortcut and can open `.torrent` files and magnet links. Updating keeps your library,
    and uninstalling (Settings → Apps) keeps your library and downloaded videos.
  - or `TORRENT-MEDIA-STREAM-PLAY-1.39.0-windows-x64.zip`, the portable version: unzip it anywhere and run
    `TORRENT-MEDIA-STREAM-PLAY.exe`, keeping it next to its `_internal` folder.
- **Android phone (TMSP Deck):** `TMSP-Deck-1.39.0-android.apk` from the same release. Allow installing from your
  browser or file manager when Android asks, then pair it from **Phones › Pair a phone** on the PC.

  The build is not code-signed yet, so Windows SmartScreen may ask you to confirm (More info → Run anyway). Allow it
  through the firewall when asked, so peers (and TVs you cast to) can reach you.
- **macOS:** coming soon.

## Build from source

```
git lfs install                     # libmpv (123 MB) is stored in Git LFS
git clone https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY.git
cd TORRENT-MEDIA-STREAM-PLAY/app
pip install -r requirements.txt
python -m p2pstream                    # run the app
python -m pytest -q                 # offline tests: must print 43 passed
```

To build the Windows `.exe` (PyInstaller, one folder of about 284 MB), see [app/README.md](app/README.md).

## Tips for publishing your own videos

- Encode MP4 with the index at the front so playback starts faster:
  `ffmpeg -i in.mp4 -c copy -movflags +faststart out.mp4`
- Keep **one seeder always online**, such as a small PC or a NAS. Pure P2P stops working when nobody is sharing.
- Add a **web seed**: the same file on any static host (S3, R2, GitHub Releases…) acts as a seeder that never goes offline.
- H.264 + AAC in MP4 plays everywhere. That matters if you later cast to TVs.

## Repository layout

| Folder | What |
|---|---|
| [`app/`](app/) | The real app: Python 3.12, PySide6 (QML), libtorrent 2.1.3, libmpv. Read [app/README.md](app/README.md) first |
| [`DESIGN/`](DESIGN/) | UI and icon design sources for the live design canvas (see [DESIGN/README.md](DESIGN/README.md)) |
| [`POC/`](POC/) | The first prototype (Tk GUI), kept for reference |
| [`CHANGELOG.md`](CHANGELOG.md) | What changed in each version |
| [`PRIVACY.md`](PRIVACY.md) · [`TERMS.md`](TERMS.md) | What the app stores and sends · terms of use |

## Roadmap

- A cluster hub: your PCs linked to one another, working as one hub for every screen
- Publish from the app: create a torrent from your own video and start sharing it
- A signed catalog: a JSON list of magnets that a publisher can update
- **macOS build (coming soon)** and code signing
- Web seeds and browser viewers (WebTorrent / WebRTC hybrid peers)

## Privacy and terms

No account, no server of ours, no analytics. Everything the app keeps stays on your computer, but BitTorrent is
public: other people can see your IP address and which video you share. Read [PRIVACY.md](PRIVACY.md) for exactly
what is stored where and what the network sees, and [TERMS.md](TERMS.md) for the terms of use.

## License

P2P Stream Play is free software under the **GNU General Public License v3.0**. See [LICENSE](LICENSE).

The app ships `app/vendor/mpv/libmpv-2.dll`, a GPL build of libmpv from shinchiro/mpv-winbuild-cmake, and it uses
libtorrent (BSD) and Qt for Python / PySide6 (LGPLv3). A closed-source release would need an LGPL build of libmpv
or a switch to libVLC.
