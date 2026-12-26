# Privacy

**P2P Stream Play** (the desktop app TORRENT-MEDIA-STREAM-PLAY) · Effective 2026-12-08 · applies to version 1.0.0 and later

**The short version:** there is no account, no server of ours, no analytics, no ads and no crash reporting.
Everything the app keeps stays on your computer. However, BitTorrent is a public network: while you download or share a video,
other computers can see **your IP address** and **which video you are downloading or sharing**.

## 1. What we collect

Nothing. The developers of P2P Stream Play do not run any server, and the app never sends data to us.
It does not report crashes or count usage. From version 1.4.0 it checks GitHub for updates once a day
(see section 4, **Updates**); you can turn that off.

## 2. What the app stores on your computer

| What | Where (Windows) | Contents |
|---|---|---|
| Library | `%APPDATA%\P2P Stream Play\P2P Stream Play\library.json` | For each video: its name, the magnet link or the path of the `.torrent` file you opened, the save folder, when you added and last opened it, how far you watched, whether you finished it, whether you paused it, its own speed limits if you set any, the web seeds you added to it, and the web address of its `.torrent` file if you gave one. For your own files added without a torrent: their paths. Also the media folders you added, and which of their videos you removed from the library |
| Thumbnails | `…\P2P Stream Play\thumbs\<id>.jpg` | One frame from each video you have played or added from this PC (or the cover picture beside it), shown on its library card. Deleted when you remove the video |
| Resume data | `…\P2P Stream Play\resume\<id>.resume` | Download progress and the torrent's metadata, so a video restarts without the original `.torrent` file. It may also list the addresses of peers seen recently |
| Log | `…\P2P Stream Play\p2pstream.log` | When the app starts, its version, and warnings and errors. These can include file paths and video names |
| Settings | Registry: `HKEY_CURRENT_USER\Software\P2P Stream Play\P2P Stream Play` | Theme, language, picture modes, the equalizer and picture adjustments, speed limits, the downloads folder and its space limit, whether closing the window keeps the app in the tray, whether to check for updates (with when it last checked, the last version it told you about and the version that ran last, for "What's new"), and the pairing keys of AirPlay TVs you paired with (so they don't ask for a code again) |
| Updates | `…\P2P Stream Play\updates\` and `…\P2P Stream Play\update-setup.log` | The Setup file of a new version while it downloads and until it is installed (deleted at the next start), and the log Setup wrote during the last update (file paths and what it installed) |
| Phones (TMSP Deck) | `…\P2P Stream Play\deck\phones.json` | Only once you pair a phone: an id for this PC and its home, and for each paired phone its name, model, system, TMSP Deck version, role (Viewer or Remote), when it was paired and last seen, its key (encrypted for your Windows account) and how far it watched each video. Unpairing a phone deletes its row |
| Playlists | `…\P2P Stream Play\playlists.json` | Only once a playlist is made: each playlist's name and which videos and files are in it, for this PC and for each paired phone and Link member (its own lists; this PC and every paired phone and Link member can see and play them, with the name of the device they belong to, and only the owner can change them). Unpairing a phone or removing a member deletes its lists |
| Link | `…\P2P Stream Play\deck\links.json` | Only once you turn Link on: the secret behind this PC's web address, invites that still wait (each for a day at most), and for each Link member the name it gave, its browser and system, when it joined and was last seen, whether you blocked it, how far it watched each video, and its key. The secret, the invites and the keys are encrypted for your Windows account. **New address** empties it |
| Shader cache | `%LOCALAPPDATA%\P2P Stream Play\P2P Stream Play\cache\shaders\` | Graphics shaders the video player compiled for your graphics card, so the next video starts sooner. Nothing about your videos. Safe to delete |
| Videos | `Videos\P2P Stream Play\` by default, or the folder you choose | The downloaded files |
| Snapshots | `Pictures\P2P Stream Play\` | Pictures you take in the player (Shift+S), named after the video and the moment in it (`<title> 00-12-34.png`). Only when you take one |
| Installed app (Setup only) | `%LOCALAPPDATA%\Programs\TORRENT-MEDIA-STREAM-PLAY\` (or `Program Files` when installed for all users), a Start menu shortcut, and, if you keep that option, registry keys under `HKEY_CURRENT_USER\Software\Classes` that open `.torrent` files and magnet links with the app | The app itself. Uninstalling removes these, and only these |

macOS is coming soon. On macOS the same files will be in the standard Application Support folder and preferences.

Nothing is encrypted by the app except the paired phones' keys and Link's secret, invites and keys; anyone with access to your user account can read these files.
**To delete everything:** remove each video in the app (choose to delete its files), then delete the folder
`%APPDATA%\P2P Stream Play`, the shader cache `%LOCALAPPDATA%\P2P Stream Play`, and the registry key `HKEY_CURRENT_USER\Software\P2P Stream Play`.
Uninstalling or deleting the app folder alone does not remove them, so a reinstall finds your library again.

## 3. What the app can access, and when

- **Files:** only what you open (a `.torrent` file, a subtitle file), the files and media folders you add, and the
  downloads folder. When a video plays, the player also looks for subtitle files with a matching name in that
  video's folder. A **media folder** is read again about every two minutes while the app runs, with its subfolders:
  file names, sizes and dates, to find new videos. The app never changes, moves or deletes files you added this way,
  and never shares them over BitTorrent. **Phones you paired and Link members can watch them**, like everything in
  your library, so add only folders you want them to see.
- **Clipboard:** read only when you press **Open** with the link box empty, to paste a magnet link.
  The app writes to the clipboard only when you choose **Copy magnet link**.
- **Network:** see the next section. While it runs, the app also listens on a local named pipe that only your
  user account on this computer can reach: a second start of the app uses it to hand over a magnet link or
  `.torrent` file and then exits.
- **Windows media controls:** while something plays, its title (and for music the artist, album and cover) is
  handed to Windows, which shows it in the media flyout and **on the lock screen**, and lets the media keys control
  it. It stays on this computer, but anyone who looks at the locked screen sees what is playing.
- **Peers' countries (the Peers page's World view):** the app finds which country each connected peer's IP
  address belongs to in a table that comes with the app (DB-IP's IP to Country Lite). The lookup happens on your
  computer: no address is sent anywhere for it. You are shown in the country of your public IP address, as
  peers and trackers report it to the app, or else in your system's region setting. Nothing of this is stored.
- The app does **not** use your camera, microphone, location or contacts, does not start with Windows,
  and does not run in the background after you choose **Quit**.

## 4. What the network can see

P2P Stream Play uses BitTorrent through [libtorrent](https://libtorrent.org). When a video is downloading or
being shared (until you pause or remove it, or quit the app):

- **Peers** (other computers in the same swarm) connect to you directly. They see your IP address, the video
  you are downloading or sharing, which parts of it you have, and the app's name and version
  (for example `BudToZai-P2P Stream Play/1.22.0`). Your peer ID, which peers and trackers also see, starts with
  `-BZ` and the version (for example `-BZ1M00-`); the rest of it is random and new each time the app starts.
- **Trackers** named in the torrent or link, if any, receive your IP address, your port and the video's ID (the
  info-hash), plus how much you have downloaded and uploaded. The app asks every one of them, not only the first
  that answers.
- **The DHT** (a shared, public directory of peers) records that your IP address has this video.
- **Your local network:** Local Service Discovery announces the videos you share to other computers on the same
  LAN or Wi-Fi, so they can share at LAN speed.
- **Your router:** the app asks it to open port 6881 (UPnP and NAT-PMP), so peers can reach you.
  If many peers connect and none of them can reach you, the app also asks the router (UPnP, on your own
  network) which address the internet gives it, to tell you why on the Online card. That answer stays on your
  computer.
  Windows may ask you to allow the app through the firewall the first time.
- **Web seeds:** if a torrent or magnet link lists a web address for its file, or you add one to a video, the app
  downloads from that server as well. That server sees your IP address and which parts of the file you ask for.
  When you add a web seed, press **Check again**, or a web seed fails, the app asks the server for the file's first
  byte to say what is wrong (sending `BudToZai-P2P Stream Play/<version>`). **Copy magnet link** puts the video's web seeds
  in the link.
- **The .torrent file's address (`xs=`):** when a magnet link you open names the web address of its `.torrent`
  file, the app downloads that file once (that server sees your IP address) and uses it only if it is the same
  video. When you give a video's `.torrent` address yourself, the app downloads it to check it, and **Copy
  magnet link** puts it in the link.

When a video is playing, the player reads it from a server on `127.0.0.1` (this computer only), behind a random,
one-time address. It cannot be reached from other computers.

**Cast to TV** (only when you open the Cast menu or cast):

- **Looking for TVs:** the app sends discovery messages on your local network (SSDP for DLNA TVs, mDNS/Bonjour
  for Chromecast and AirPlay). Every device on the same network can see that this computer is looking.
  It reads each TV's name and model from the TV itself.
- **While casting:** the app opens a second server on this computer's address on your local network, so the TV
  can pull the video (and the subtitle file you picked, for Chromecast and DLNA). Its address has the same random,
  one-time part, and it closes when you stop casting. The TV gets the video's file name as its title.
  Anyone on your network who has that address could play the video while you cast.
- **AirPlay pairing:** the first time, the TV shows a code that you type into the app. The pairing key the TV
  returns is stored in the settings (see section 2).
- Nothing is sent to Google, Apple or any other service by the app; the TV talks to its maker as it always does.

**Phones (TMSP Deck)** (only after you pair a phone; nothing listens before that):

- **Pairing:** **Phones › Pair a phone** shows a QR code (and a 6-digit code) that works once, for 5 minutes. It holds
  this PC's addresses on your local network, a port, this computer's name and a one-time key. Anyone who sees the code
  in that time could pair; the phone then appears on the Phones page, where you can unpair it. With **Reach from
  anywhere** on, the code (and the **Copy link** you can send someone) also holds this PC's room on the relay (below).
  The link holds no addresses of your network, only the relay, the room, the code and the key.
  A phone that pairs through the relay waits until you press **Allow** on this PC: you see the name it gives and three
  words both screens show, so you can check with the person it is their phone.
- **While a phone is paired:** the app listens on your local network (port 47295, or the next free one up to 47304) for your
  phones only. The connection is encrypted (ChaCha20-Poly1305) and each phone proves itself with its own key.
  A phone tells the PC its name, model, system and TMSP Deck version; the PC tells it this computer's name, the
  videos in your library and their progress. A Remote phone also gets speeds, peers and storage, as on the Online card.
  **A Remote can do what you do on the Phones and Link pages**: add a video (a magnet link or a .torrent file it
  sends), send the PC live, pair another phone (it gets the pairing code and link, and answers yes or no for a phone
  that asks from outside), block or unpair phones, turn Link on or off, make and cancel invites, and block or remove
  Link members. It sees the other phones' names, models and when they were seen, and the members' names. It can
  never make a phone a Remote: only you can, on the PC. Make a phone a Remote only if you trust who holds it.
  For an album, the phone also gets each track's tags (title, artist), its cover, what the sound is (format, bit rate)
  and, for the player's spectrum, a summary of how loud each pitch is over time, worked out on this PC from the file
  and kept with the covers in the app's data folder. For a video that is all on this PC, the phone's seek bar gets
  small pictures of moments it asks for, cut on this PC from the file and kept in memory only (this PC's own
  player shows the same pictures along its seek bar).
- **Watching on a phone:** the app opens a server on this computer's address on your local network, under a random,
  one-time address, and the phone's player reads the video from it, as a TV does when casting. The video itself is
  not encrypted on your network. Anyone on your network who has that address could play the video while the phone
  watches. With a quality other than Original, the app also makes smaller copies of the part being watched on this
  computer (a temporary folder, deleted when the phone stops) and serves them the same way.
- **Reach from anywhere** (on by default; the switch is in **Phones › Pair a phone**). While a phone is paired (or the
  Pair dialog is open), the app keeps one connection to our relay, `link.idevgis.com` (the same server as Desktop Deck's relay; versions up to 1.33.2 call it
  `link.desktop-deck.com`),
  so your phones can reach this PC from outside your home. The relay sees your IP address and a secret this PC made
  for it (stored in `phones.json`, encrypted for your Windows account), from which it works out the PC's room. A phone
  outside your home connects to that room and the relay passes the messages between them: everything after the
  pairing handshake is encrypted end to end (ChaCha20-Poly1305) and the relay can't read or change it. During
  pairing it passes the phone's name, model, system and version, and the 6-digit code, but never the key that
  protects the phone's secret. It keeps nothing and logs only that a PC or phone came and went. Turn the switch off
  and the app closes the connection and phones reach it only on your network.
- **Peer to peer from outside your home:** a phone that reached this PC through the relay then asks for a direct
  connection (WebRTC). The two exchange, through the relay and encrypted as above, the addresses each can be reached
  at. To learn its public address and, when no direct way works, to pass the traffic along, each side uses our
  STUN/TURN server (on the same service as the relay) with a short-lived login the relay hands out. The connection is
  encrypted (DTLS; the library and the controls also keep their own ChaCha20-Poly1305); a TURN server passing it
  along can't read it and keeps nothing. Covers, the spectrum and videos (including the smaller copies) go through it,
  so a phone can watch from anywhere. Without it (the switch off, or no way through), a phone outside your home gets
  only the library and, for a Remote, the controls.
- **A live room** (**Go live**): only phones you allowed can see it and join. The PC sends each phone that joins the
  picture and sound straight (WebRTC, encrypted with DTLS) on your network; a phone outside your home gets it peer to
  peer as above, or through the TURN server when no direct way gets through (it can't read it and keeps nothing).
  The room's chat and hearts go over the phones' encrypted connections, are shown on every phone in the room, and
  are not kept anywhere after the room ends. The phones in the room see each other's names (the name and emoji face
  each phone picked for live rooms, else the name it gave when it paired); that choice stays on the phone. A phone can
  also pick a photo from its gallery: it is shrunk on the phone to a small picture (at most 6 KB), sent to the PC only
  while the phone is in a room, shown to the phones in that room, and dropped when the room ends. A text
  subtitle goes to the phones in the room as text, line by line, over the same encrypted connections.
  **Link members** (browsers, below) you allowed can join the same room: a browser gets the same picture, sound,
  chat, hearts and subtitle text the same way (WebRTC straight to the PC, or through the TURN server when it must),
  and shows in the room under the name typed on the web page. A browser sends no photo, camera or microphone.
- Otherwise nothing goes through our servers or anyone else's: the phone and the PC talk directly on your network.

**Link (watching in a browser)** (off until you turn **Link** on; nothing of it runs before that):

- **This PC's address:** turning Link on makes a secret on this PC (stored in `links.json` in the app's data folder,
  encrypted for your Windows account) and keeps one more connection to our relay, `link.idevgis.com`. The relay
  sees your IP address and that secret, from which it works out the address `link.idevgis.com/<22 characters>`.
  The address stays the same until you press **New address**; then the old one stops, and every Link member and
  waiting invite is removed. Turning Link off closes the connection.
- **The page:** a browser that opens the address gets the web page from the same server (static files; it is not told
  who you are, and the server keeps no log of it). The page loads nothing from anywhere else. The part of an invite
  link after `#` never leaves the browser.
- **Invites:** knowing the address is not enough. A browser becomes a Link member with an invite link (one use, one
  day) or an invite key you tell someone (one use, one day); you make both on this PC. Neither is sent anywhere: the
  browser proves it has one, and the relay can't work it out or read what follows. Ten wrong tries in ten minutes,
  from anyone, and no invite key is taken for ten minutes.
- **A Link member:** the browser tells the PC the name the person typed, and which browser and system it is; the PC
  keeps these with the member's key (encrypted for your Windows account), when it joined and was last seen, and how
  far it watched each video. The browser keeps its key, the name and the theme in its own storage for that address.
  The PC tells it this computer's name and picture, the videos in your library and whether each is ready: never
  peers, speeds, limits or files. A member can only watch. **Remove** or **Block** on the Link page ends it.
- **Watching:** everything between the browser and this PC is encrypted end to end (ChaCha20-Poly1305); the relay
  passes it on and can't read it. Video never goes through the relay: the browser asks for a direct connection
  (WebRTC, as a phone outside your home does, with the same STUN/TURN server and short-lived login), and covers and
  video go through that, encrypted (DTLS). The PC makes smaller copies of the part being watched (a temporary folder,
  deleted when the browser stops), as for a phone. A video that is all on this PC also gets the small pictures
  along its seek bar, cut on this PC and sent the same way.

**AI control** (off until you turn it on under **This PC › AI control**; nothing of it runs before that):

- **What listens:** a small server on this computer only (`127.0.0.1`, port 47311 or the next free one up to 47320),
  never on your local network or the internet. It speaks MCP, the protocol AI assistants use for tools. A program
  must send a key (32 random bytes, kept in `ai.json` in the app's data folder, encrypted for your Windows account);
  a web page cannot call it.
- **What an assistant gets:** what you allow, at one of three levels. **Look only**: the titles in your library, a
  video's episodes or tracks, what plays and your playlists. **Play**: also the player and this PC's playlists.
  **Manage**: also speeds, pausing downloads, speed limits and adding a video by a magnet link. It never gets a
  folder path, a magnet link, a tracker's or a peer's address, and no level lets it remove a video or its files,
  or reach phones, Link, the live room or these settings.
- **Where that goes:** the app sends it only to the program on this computer that asked. An assistant is usually run
  by a company (Anthropic for Claude, for example): what it reads from the app (titles, playlists) goes to that
  company as part of your conversation, under its privacy policy. Connect only an assistant you trust, and choose
  **New key** to shut out every one you connected.
- **The log** keeps the name of each tool an assistant called (not what it asked for or got).

**Updates** (on by default; turn off **Check for updates automatically** under **Version · Updates** in the sidebar):

- About 20 seconds after the app starts, and then once a day, it asks GitHub for the latest release
  (`https://api.github.com/repos/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/releases/latest`). GitHub sees your IP address
  and the app's name and version (`TORRENT-MEDIA-STREAM-PLAY/1.22.0`). Nothing about your videos or library is sent.
- Only when you choose **Update now** does it download the new Setup file from GitHub. It is checked against the size and
  SHA-256 that GitHub lists for it, then run when you choose **Restart to update**.
  [GitHub's privacy statement](https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement) applies to these requests.
- **Check now** in the same place does one check by hand, even with the daily check turned off. Opening
  **Version · Updates** and choosing **Restart to update** also ask GitHub once more (the same request), so that a
  release that came out in the meantime is the one you get.

If you do not want your IP address to be seen by others, use a VPN, or do not use BitTorrent.

## 5. Third parties

The trackers, peers, DHT nodes and web seeds above are run by other people, not by us. GitHub (updates) is run by GitHub, Inc. They have their own
practices, and we cannot control what they log. The app's components (libtorrent, libmpv, Qt, pychromecast, pyatv) and its country table run on your
computer and do not send data anywhere other than what is described above.

## 6. Children

The app has no accounts and collects no data from anyone, including children.

## 7. Changes

If a future version changes what the app stores or sends, this page and the [CHANGELOG](CHANGELOG.md) will say so
before that version is released.

## 8. Contact

Questions: open an issue on the project's GitHub repository.
