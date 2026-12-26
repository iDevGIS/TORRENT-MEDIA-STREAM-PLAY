# Changelog

All notable changes to TORRENT-MEDIA-STREAM-PLAY, the **P2P Stream Play** app (formerly "P2P Edu"), are listed here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.39.0] - 2026-12-27

### Added
- **Your own files and folders, without a torrent.** The + by **My library** has **Files** and **Folder** (or drop them
  on the window): films, series and albums on this PC, an external drive or a network drive play from where they are.
  Nothing is copied, nothing is shared over BitTorrent, and removing one from the library never deletes a file.
- **Media folders:** the app sorts a folder into films, series (S01E02, Season folders) and albums, finds subtitles
  and cover pictures beside them, and looks again every two minutes, so new files show up by themselves. When the
  drive is not connected its videos say **Not there now** and come back with it.
- Phones, Link members, playlists, the live room, casting and AI control take these videos like any other.

### Changed
- **A library of many hundreds of videos opens and scrolls quickly.** Only the cards near what you see are made.

## [1.38.0] - 2026-12-27

### Added
- **AI control: `search_tracks`** finds songs in the whole library by title, artist or album, in any language, ready
  to be played or put in a playlist.

### Changed
- **AI control: `play` and `play_playlist` answer once the sound really runs**, or say how far it got and why.
  `now_playing` has a `state` (playing, paused, loading, buffering, blocked, error, closed) with the reason, in place
  of `ready`; `playing` is true only while it really plays.

### Fixed
- **AI control:** `play` on what is open and paused now plays on.

## [1.37.1] - 2026-12-26

### Fixed
- **A song or video started while the app's window was minimised or in the tray did not play until the window was
  opened** (for example a playlist started by an AI assistant). It now starts at once with its sound, and the picture
  joins, without starting over, when the window is shown.
- **AI control:** `now_playing` said `ready` while the file was still opening. It now says so only once it is open.

## [1.37.0] - 2026-12-17

### Added
- **Playlists are seen by everyone who is connected to the PC.** This PC, its phones and its Link members each see
  the others' playlists under their own (**From others**, with whose each one is) and can play them. Only the owner
  can rename, reorder, add to, take out of or delete a playlist. Names of phones and browsers are shown with their
  playlists; empty playlists are not shown to others.

## [1.36.2] - 2026-12-16

### Changed
- **The QR codes carry the app's logo in the middle**: pairing a phone and inviting a browser, on the PC and in
  TMSP Deck (also in the picture **Share the QR** sends). The codes work as before.

## [1.36.1] - 2026-12-16

### Fixed
- **Closing the window to the tray from the player in HDR mode left a piece of the player on the desktop.** The
  layer drawn over the picture is a window of its own; it stayed shown, frameless, with nothing to close it with,
  until the app was opened again from the tray. It now hides and comes back with the app's window.

## [1.36.0] - 2026-12-16

### Added
- **Peer limit: how many peers the app connects to at once** (**Peers** page › **Peer limit**). For all videos
  together (200 as standard; 20, 50, 100, 300, 500 or your own number), and, when the page shows one video, a number
  of its own for that video, which can be lower than the one for all videos, never higher. Fewer peers is lighter on
  a home router and on this PC; videos may start and download slower.

### Changed
- About: two more fields on the founder's card.

## [1.35.0] - 2026-12-15

### Added
- **AI control: an AI assistant on this PC can run the app** (**This PC › AI control** in the sidebar; off until you
  turn it on). The app becomes an MCP server on this computer only (`127.0.0.1`, with a key): tell Claude, or any
  assistant that knows MCP, "play the next episode", "make a playlist of the quiet songs", "what is playing?".
  You pick what it may do: **Look only** (the library, what plays, playlists), **Play** (also the player and this
  PC's playlists) or **Manage** (also pausing downloads, speed limits and adding a video by magnet link). No level
  lets it remove a video or its files, or reach phones, Link, the live room or these settings. **Copy the command
  for Claude Code** connects it in one paste; **New key** shuts every assistant out. PRIVACY.md says what an
  assistant gets.

## [1.34.9] - 2026-12-15

### Changed
- **A live room goes along when a playlist moves on to another album or video.** It used to stay on the one it
  was opened on, which had ended. Songs crossfade there too: from one album's song into another album's, on the
  PC and in the room alike.

## [1.34.8] - 2026-12-15

### Changed
- **A crossfade now also happens while you are live.** Playing a playlist of an album's songs in a live room, one
  song used to stop and the next begin at once, on the PC and for everyone watching. Now the song that ends goes
  down slowly while the next one comes up, over the seconds you set, on the PC and in the room alike.
- **A live room no longer skips for a second each time the next song or episode starts.**

## [1.34.7] - 2026-12-15

### Changed
- **A song in a live room is drawn exactly as the host's visualizer draws it.** In 1.34.6 the room's picture was only
  something like the look picked on the PC. Now it is the same drawing: the 32 bars with their falling caps, the
  three strings over the neon floor, the ring of rays around the cover, the ridges going into the distance, the last
  three seconds of loudness. It moves in step with the sound, to the picture.

### Fixed
- **A video whose name starts with the releaser's name in curly brackets shows its title**, not the raw file name
  (`{Group}_Title.(2023).1080p…` is now "Title (2023)"), on the PC, the phone and the web page.

## [1.34.6] - 2026-12-15

### Changed
- **A song in a live room looks the way the host's visualizer does.** Phones and browsers in the room now see the
  sound drawn in the look picked on the PC (Spectrum, Waveform, Sine wave, Ring with the cover in its middle, or
  Terrain) and in the same colours, violet through blue and cyan to mint. Picking another look while on air
  changes the room's picture too.

## [1.34.5] - 2026-12-15

### Changed
- **The line you type in during a live room looks alive.** A rim of light that flows from indigo through pink to
  cyan, a glow that comes up as you point at it or type, a send button in the same colours once there is
  something to send, and a heart that beats. The line grows wider while you write.

### Fixed
- **A long chat message no longer lies across the subtitles in a live room.** On the PC the chat over the picture
  now rises above the subtitles while a subtitle is on.

## [1.34.4] - 2026-12-15

### Changed
- **The picture of the moment on the PC's seek bar looks better.** Round corners, a soft shadow and a thin edge
  in place of the white frame; the time stands in a pill under it with a small pointer to the spot, and the
  picture is a little bigger and fades in.
- **A song in a live room looks better on phones and in browsers.** The picture the PC draws for a song has a
  smooth background from the cover, a bigger cover with round corners and a shadow, and the sound as 40 separate
  bars with a faint reflection; the bars no longer sit low on the left.

## [1.34.3] - 2026-12-15

### Fixed
- **Subtitles stay clear of the fullscreen controls.** While the controls float over the picture in fullscreen,
  subtitles move up above them and go back down when the controls hide. The strip of pictures made the controls
  taller, and they sat on the lower line. In a live room the line the host types in stands clear of the taller
  controls too.

## [1.34.2] - 2026-12-15

### Added
- **Pictures along the seek bar in the PC's own player.** Over the seek bar, a strip of small pictures of the whole
  video; pointing at the bar (or the strip) shows the picture of that moment with its time, and a click goes there.
  In the window and in fullscreen. For a video that is all on the PC (one still downloading gets them when it is
  whole); not for music or while casting.

## [1.34.1] - 2026-12-15

### Added
- **Link page: pictures along the seek bar.** As in TMSP Deck: a strip of small pictures of the whole video over the
  seek bar, and the picture of the moment with its time while you drag; with a mouse, pointing at the bar shows it
  too. For a video that is all on the PC, not for music or the live room. The PC must run 1.34.0 or later.

### Fixed
- **TMSP Deck: the seek bar and its pictures span the whole width.** They stopped short of the right edge, leaving a
  gap over the full screen button; that button now sits in the row of times.
- **Link page: a series opened from the library starts playing by itself again.** Since crossfade came to the page,
  opening a series (its tile, Play on the hero, Continue watching) showed the player but did not start an episode.

## [1.34.0] - 2026-12-15

### Added
- **TMSP Deck: pictures along the seek bar.** A video's seek bar on the phone has a strip of small pictures of the
  whole video, and while you drag, the picture of the moment under your finger follows it with its time: you see
  where you are going before you let go. The PC cuts the pictures from the file when the phone asks; at home and
  away from home (peer to peer). For a video that is all on the PC; not for music, a live room, or a phone reaching
  the PC through the relay only.

## [1.33.25] - 2026-12-15

### Fixed
- **A share link sent in LINE opens in TMSP Deck.** LINE opens links in its own browser, so the phone never offered
  the app and the link landed on the Link page. Links made now (on the PC, in TMSP Deck and on the Link page) carry
  `?openExternalBrowser=1` before the `#`: LINE hands such a link to the phone itself, which opens it in the app.
  Older links still work as before.

### Added
- **Open in TMSP Deck on the Link page.** A share link opened in a chat program's own browser (LINE, Facebook,
  Instagram and the like) shows a bar on top with that button; it opens the same video, track and second in the
  app. Not shown in Safari or Chrome, where the phone opens the app by itself.

## [1.33.24] - 2026-12-14

### Fixed
- **TMSP Deck: a stopped video's swarm page says so.** Under its name it read "All on the PC · sharing it" while
  the video was stopped on the PC; now "All on the PC · stopped" (or "42% on the PC · stopped").

## [1.33.23] - 2026-12-14

### Added
- **Copy share link on the PC.** A video's menu copies a link to it, and the player's menu a link to what plays
  (the episode or the track, at the second you are at): the same link TMSP Deck and the Link page make. It opens
  in TMSP Deck on a phone paired with this PC, else on the PC's Link page. The row shows while Link is on.

### Changed
- **The round stop / start button shows two arrows, up and down, when a video's transfers are stopped**, not a
  play triangle: next to the play button on the picture it read as "watch this". On every view's rows and cards, on
  the Online card, and on the Remote's buttons in TMSP Deck. The mini player's own play / pause is unchanged.

## [1.33.22] - 2026-12-14

### Fixed
- **TMSP Deck: a shared link opened while something played showed a black picture.** The player page that was
  open told the PC to stop as it closed, after the new page had asked for its video, and the PC stopped the new
  one. After half a minute of black the phone took the episode for watched and went on to the next.
- **TMSP Deck: a shared link to an episode began at 0**, not at its second. The file now begins where the link
  (or where you stopped) says by the player's own start time, not by a seek sent as it opens.

## [1.33.21] - 2026-12-14

### Added
- **Share a video or a song from TMSP Deck.** A Share button on a video's page and in the player (a film, an
  episode, a track) hands the phone's share sheet a link to it, at the second you are at: the same link the Link
  web page makes. It needs Link turned on on the PC, since the link is the PC's Link address.
- **A shared link opens in the app when the phone has it, else on the web.** On a phone with TMSP Deck paired
  with that PC, the link opens the player there, on that track and second (and switches to that PC if another one
  was current). On any other device it opens the PC's Link page in the browser, as before. A link to a PC the
  phone is not paired with is handed on to the phone's browser.

## [1.33.20] - 2026-12-14

### Changed
- **The crossfade's length is yours to set, from 0 (off) to 15 seconds**, on the PC, in TMSP Deck and on the Link
  page (each remembers its own). It was 5 seconds, on or off. The **Crossfade** control by Shuffle and Repeat has
  − and + for a second less or more; its middle switches between off and the length used last.

## [1.33.19] - 2026-12-14

### Added
- **The mini player shows a song's sound**: over the cover in the sidebar's Now playing card, bars rise with the
  music in the big visualizer's colours, each with a cap that falls and a reflection under it, and the cover
  moves a little with the bass.

### Fixed
- **Next and Previous in the mini player follow the playlist.** They stepped to the album's next track, which also
  ended the playlist that was playing.

## [1.33.18] - 2026-12-14

### Added
- **Crossfade in TMSP Deck and on the Link web page**, as on the PC: in a playlist a song fades into the next one
  over 5 seconds. **Crossfade songs**, by Shuffle and Repeat, turns it off. The phone app needs this version on the PC
  (the PC keeps the song that ends readable for a few seconds after the next one is asked for); the page works
  with any. Not in Safari on an iPhone, where a page can't set the volume; the TMSP Deck app on an iPhone has it.
- **One track or one episode into a playlist from the library**: in the Tree view every track and episode row has
  its own **Add to playlist** button. Before, that was only in the player's list, and the library could only put
  in the whole album or series.

## [1.33.17] - 2026-12-14

### Added
- **Playlists**, on the PC, in TMSP Deck and on the Link web page, each its own. A playlist takes anything that
  plays: a whole video, one episode, one song, mixed from any series and album, in the order you like. Put things
  in from a video's menu (**Add to playlist…**; a series or an album goes in episode by episode, track by track) or
  from one episode's or track's card. **Play** runs through the list by itself with Next and Previous, **Shuffle**,
  and **Repeat** (all, or the one that plays); drag a row by its handle to move it. On the PC they are under
  **My library ▸ Playlists**, and the list that plays shows in the player (the playlist button) and goes on in the
  mini player. A phone's and a browser's playlists are kept on the PC, as their watch positions are, so they are
  still there after the app is installed again; nobody sees another's, and unpairing a phone or removing a Link
  member deletes its lists.
- **Crossfade** (PC): in a playlist, a song fades into the next song over 5 seconds, the old one going down as the
  new one comes up, at the same loudness all the way. **Crossfade songs** in the playlist's panel and on the
  Playlists page turns it off. It works for songs that are all downloaded; a video starts as it is.

## [1.33.16] - 2026-12-14

### Added
- **Sound space**: the sound as it would ring in a place. Seven of them, small to big: Studio, Room, Club, Concert
  hall, Church, Stadium and Cave, with an Amount slider (double-click for 50 %). It is under the equalizer's presets
  in **Sound effects** (Audio menu ▸ Sound space…, or Ctrl+E), works for videos and music, and is kept for every
  video. In stereo the place is all around you: each side has echoes of its own, as your two ears would hear them. Only this PC hears it: phones, browsers and a TV you cast to get the sound as it was
  made.

### Changed
- **Sound effects is tidier.** The equalizer's presets and the sound spaces are tiles in even rows: a preset shows
  its curve, a space its picture.

## [1.33.15] - 2026-12-14

### Fixed
- **The app's memory grew with every live room, to 1.5 GB and more.** Each time a room started its picture again
  (the host jumped in the video, picked another sound track or subtitle, moved to the next episode, or ended the
  room), the encoder of the part before never quit: it stayed in memory with a dozen threads, for as long as the app
  ran. It quits now, in a few hundredths of a second.

## [1.33.14] - 2026-12-14

### Fixed
- **Subtitles sat under the line the host types in during a live room.** The line is at the foot of the picture,
  where subtitles are: while it shows, subtitles on the PC stand just above it. Phones and browsers are not changed
  (they draw subtitles themselves).
- **A hang that stops every thread now leaves a trace.** The watchdog of 1.33.12 is a thread of the app: when the
  window's thread hung inside Qt or mpv without letting the other threads run, the watchdog stood still too and
  the log stayed empty. A second timer that needs none of that now writes where every thread stood to `hang.txt`
  in the data folder, and the next start copies it into the log ("the last run stopped answering"). A stall that
  ends by itself is logged at once.

## [1.33.13] - 2026-12-13

### Fixed
- TMSP Deck's **Settings ▸ Phones on this PC** told a Remote that blocking and unpairing are done on the PC. A
  Remote does both from **Phones and Link** since 1.33.9: the note says so now.

## [1.33.12] - 2026-12-13

### Added
- When the window stops answering for 10 seconds, the app's log says where every thread stands (and when the
  window answers again). A hung window wrote nothing before, so a hang could not be traced afterwards.

## [1.33.11] - 2026-12-13

### Fixed
- Away from home, a phone's library showed drawn posters in place of some covers, and a video opened right after
  the app connected could be refused. The phone asks for every cover at once and the PC answered only eight
  requests at a time, refusing the rest (429). Now the rest wait their turn, and a video's requests go ahead of
  covers. The fix is on the PC, so phones already installed get it too.

## [1.33.10] - 2026-12-13

### Changed
- **Who can watch (TMSP Deck, a Remote phone) is now Phones and Link, laid out in parts.** It has the names of the
  PC's two pages, since it also invites. Two tiles at the top are the tabs, **Phones**
  and **Link**, each with how many are online. Phones are grouped into Remotes and Viewers; browsers into the
  PC's address with **Invite someone**, waiting invites and members. A group's lines share one card, each with a
  state dot on its picture, and Link is turned off with a switch at the end.

## [1.33.9] - 2026-12-13

### Added
- **A Remote phone manages who can watch.** The control room in TMSP Deck has **Who can watch**, for a phone the PC
  made a Remote: what the PC's Phones and Link pages do, from anywhere.
  - **Pair another phone:** the QR to scan and the code, a pairing link for a friend, and **Share** for the link
    or for the QR as a picture. A phone that pairs from outside the home asks first: its name and three words
    show on the Remote, which allows or refuses it. The new phone is a Viewer.
  - **Phones:** block one for 15 minutes, an hour, a day or until unblocked; unblock; unpair.
  - **Browsers (Link):** turn Link on or off, share the PC's address, make an **invite link** (with its QR) or an
    **invite key** and share them, open a waiting invite again or cancel it, and block or remove a member.
  - Roles stay on the PC: no phone can make another a Remote. A Viewer can do none of this.

### Changed
- **A Link address pasted into a chat looks like an invitation.** The card has a picture of its own ("Come watch
  with me", 1200 x 630) in place of the small icon, and the title says the same. LINE showed the page's fallback
  sentence about JavaScript as the text: that sentence is gone. A chat app keeps the card it made for an address
  for a while, so an address shared before may show the old one for some days.

## [1.33.8] - 2026-12-13

### Fixed
- **Joining a live room from outside the home.** A phone or a browser away from home showed a black picture and
  was put out of the room after 20 seconds. Once it had its direct line to the PC, the PC refused it the relay's
  TURN login, so the room's own connection had only the phone's private addresses to offer and nothing got
  through. The PC answers that request on the direct line too: nothing to update on the phone.

## [1.33.7] - 2026-12-13

### Added
- **A mini player.** **My videos** (or the sidebar) while something plays no longer stops it: it plays on in a
  **Now playing** card at the bottom of the sidebar while you browse the library. A video keeps its picture there,
  music shows its cover; under it the title, a progress line, play / pause, previous and next for a series or an
  album, back to the player (the picture does that too) and close. Opening another video takes over. When the
  video was paused, **My videos** closes the player as before.
- **Go live with music.** The live room takes an album now, not only a movie or a series. A song has no picture, so
  the room makes one: its cover, the same cover blurred behind it, and bars that move with the sound. Phones and
  browsers show it as they show a video (no update needed on their side), with the song's title and artist, and
  the room goes on to the next track with the player.
- **Go live from a video, or while it plays.** A video's menu has **Go live**, and the player has a **Go live**
  button beside the status: the room opens at once for everyone you let in, named after the video, and follows
  the player from where it is. The Go live page is still where you choose who may join.
- **A Remote phone adds videos and goes live.** In TMSP Deck, a phone the PC made a Remote has **Add a video** in its
  control room: paste a magnet link or choose a .torrent file on the phone, and the PC adds it to its library and
  starts downloading, from home or from anywhere. A video's page has **Go live on the PC**: the PC opens it in its
  player and the room, exactly as its own Go live does, and **End live** ends it. A Viewer can do none of this:
  the PC checks the role on every command.

### Changed
- **Only the videos scroll.** In the library, Continue watching and the "Videos on this computer" line (the count,
  Groups, the views) stay where they are and the videos scroll under them. In a short window the Continue watching
  card is smaller, so the list keeps its room.

## [1.33.6] - 2026-12-13

### Fixed
- **A track opened after the tracks around it plays.** In an older torrent without padding, the app had already
  fetched part of such a track along with its neighbours. Moving that part into the track's own file could fail
  with "file too short": the video showed **Problem**, the track's file stayed empty and nothing played. Seen
  on an album played track by track out of order.

### Added
- **The library in five views.** Next to "Videos on this computer": **Grid** (the cards), **Icons** (small
  pictures), **List** (a row for each video), **Details** (a table: status, progress, size, files, peers, speed,
  shared, added; a click on a heading sorts by it) and **Tree** (a series or an album opens to show its episodes
  or tracks, each one a click away). **Groups** puts the videos under Series, Movies and Music. The app remembers
  both choices.
- **A link pasted into a chat says what it is.** LINE, Messenger and the like now show "Come watch with me on TMSP
  Link" and a line about it under a Link address, in place of the page's "needs JavaScript" note.

## [1.33.5] - 2026-12-12

### Fixed
- **A track or an episode opened out of order plays.** In an older torrent without padding (many albums, some
  series) a file's first and last pieces also hold the end of the file before it and the start of the one after.
  When those were not downloaded, the app could not check such a piece and waited for ever: the player opened and
  nothing played. Seen with an album of three folders opened at a track in the middle.
- **An error message in Windows' own language no longer stops the app's updates.** A tracker that could not be
  reached gave a message in Thai that the app failed to read; everything else in that update was dropped.

### Added
- **Share what you are watching.** The player has a **Share** button: it copies a link to this video, this track
  and this second (a phone opens its share sheet). A member who opens it lands there and plays on from that second.
  The address bar shows the same link while something plays, so copying the address works too. The link looks like
  `link.idevgis.com/<address>#/<video>/<track>/<seconds>`: the part after `#` never leaves the browser, so the
  server does not learn what anyone watches. Someone who is not a member yet still needs an invite first.

### Changed
- **A clear way back.** The player and the live room have a **Library** button at the top left in place of the small
  arrow; over an album's cover it stays on screen.
- **The library's groups are easy to tell apart.** Continue watching, Getting ready, Series, Movies and Music each
  have a heading with their own picture and colour, a bigger name, how many, and a line to the edge.
- **On a phone the whole player scrolls.** The picture stays at the top and the title, the route card and the
  track or episode list scroll under it; the list used to scroll alone in the little room left at the bottom.
  A long title takes two lines at most.
- **Hearts in the live room on a phone.** Tapping the heart fast no longer zooms the page (a phone's browser took
  two quick taps for a zoom), and two taps on the picture send a heart too, one more for each tap that follows.
- **The music picture** is new: 72 mirrored bars (bass in the middle) in a cyan-violet-pink sweep with a glow, caps
  that hang and fall, two slow waves behind them, and the cover breathes with the bass.
- **The route card** shows the line as a beam with light running from the PC to you, a lock on it, rings around
  both ends and a lit border; amber when the line goes through the relay.

## [1.33.4] - 2026-12-12

### Changed
- **The sidebar's name and foot stay put.** The app's name at the top and the theme, pin, language and version at the
  bottom no longer scroll away: only the groups between them scroll when the window is short. The update card sits
  with the foot.
- **Groups fold.** Click a group's name (My library, Phones, Link, Watch together, This PC, Network) to fold it or
  open it; the app remembers.
- **Link is a group of its own**, next to Phones, with who is here now of its members; **Watch together** keeps
  **Go live**.

## [1.33.3] - 2026-12-12

### Changed
- **Link has a new address: `link.idevgis.com/…`** in place of `link.desktop-deck.com/…`. The part after the slash is
  the same, and the old address keeps working: people who joined there stay members there, and invites already sent
  still open. A browser that opens the new address for the first time needs an invite, as any new browser does.
  Phones away from home use the new name too (they learn it from the PC).

## [1.33.2] - 2026-12-12

### Added
- **Link: music has its visualizer in the web page.** While a track plays, its sound rises as bars over the cover,
  as in the phone app (the PC works each finished track out once; the page plays that along with the track). The
  sides of the cover are dimmed so the bars show.
- **Link: previous and next track.** An album's player has the two buttons beside pause (Previous goes back to the
  start of the track first).

## [1.33.1] - 2026-12-12

### Changed
- **Link: the web page looks like the phone app.** The library has the phone's hero (its slides change by themselves
  and fill story bars; swipe or tap a bar to move), a Viewer chip, the **LIVE NOW** card and the floating bar at the
  bottom (Library, the live room while it is on, you). The player has the video's own picture blurred behind the
  page, quality and CC chips, back and forward 10 seconds beside the pause button, a route card (the PC, the line,
  this browser, the bit rate) and compact episode rows with their number, what plays now and what is watched. The
  live room shows the room's name, the host and every seat (free ones too), glass chat bubbles with each person's
  colour, and the phone's message bar.

### Fixed
- **Link: the page blinked while it sat open.** The library is asked from the PC every few seconds, and the page was
  built again each time: pictures loaded again and every animation started over. Now only what changed is touched;
  the player's and the room's parts that update while playing are changed in place too.

## [1.33.0] - 2026-12-12

### Added
- **Link members can join the live room.** While this PC is live, the web page shows a LIVE card; one tap takes a
  seat, like a phone: the PC's picture and sound, the chat, hearts, who is in the room, sound off for this browser
  only, full screen. A text subtitle is drawn by the browser (it can be hidden there). In **Go live**, "Everyone"
  now means paired phones and Link members, and **Choose who** lists both. The room still has 4 seats.
- **Link: the system's media controls.** What plays in the web page shows in Windows' media panel, on a phone's
  lock screen and on headset buttons, with its title and cover; the media keys pause, seek and go to the next or
  previous episode or track.

### Fixed
- **End live could do nothing.** When a phone in the room had gone away without a word (out of Wi-Fi, the app
  killed), ending the room waited for that phone for ever and the room stayed on air. Ending no longer waits for
  anyone: the room closes on the PC at once and each phone gets a few seconds at most.
- **Closing the app could leave a frozen picture on the screen.** The player's picture stayed up, with nothing
  behind it, while the app finished closing (and for good if something in it was stuck). Every window goes off the
  screen at once now, and the app leaves within a few seconds whatever happens.
- **Live: phones didn't hear when the host changed the subtitle.** A phone that had joined kept its subtitle
  button (or the lack of one) from when it came in. Now the room tells every phone at once.
- **Live: no way to see why a subtitle can't be restyled.** A picture subtitle (PGS, VobSub) is drawn into the
  room's picture, so a phone can't hide or restyle it; the phone hid its subtitle button without a word. The
  button now stays and says so.
- **A blocked or removed phone could keep its seat in a live room** while its picture was up. It leaves the room
  at once now, and so does a blocked or removed Link member.

## [1.32.0] - 2026-12-12

### Added
- **Link: watch this PC's videos in a browser.** Turn **Link** on (sidebar) and this PC gets a web address,
  `link.desktop-deck.com/…`, that stays the same until you make a new one. Make an invite link and send it to one
  person: the first browser that opens it becomes a Link member, on a phone, an iPad or a computer, with nothing to
  install. A browser that opens the bare address, or a link already used, is asked for an invite key you can tell
  them. Invites work once and last a day. Link members only watch: the library, a player with quality (Auto, 1080p
  to 360p), sound tracks and subtitles, episodes that play on, and their place in each video. Up to 4 watch at once.
  Everything is encrypted from the browser to this PC, and video goes straight between the two, never through the
  relay. The Link page lists the members (here now, what they watch, how much went to that browser), with Block and
  Remove; **New address** stops the old one and removes everyone. In English and Thai.
- **Always on top.** The window stays over other windows: the pin by the language button, **Always on top** in the
  player's menu and the tray menu, or Ctrl+T.

### Changed
- **Sidebar: Link and Go live share a card**, "Watch together", like Storage and Online.

## [1.31.1] - 2026-12-12

### Fixed
- **"Restart to update" failed while a phone was connected.** The app took up to 10 seconds to leave after it had
  started Setup, Setup found it still running and gave up, and the old version came back. The app now leaves at once,
  and Setup waits for an older version that is still closing, so updating from 1.29 - 1.31 works too. If the update
  keeps failing on one of those versions, close TMSP Deck on your phones first, or run the Setup file yourself.

## [1.31.0] - 2026-12-11

### Added
- **TMSP Deck Live: a profile photo.** Besides an emoji face, a phone can pick a photo from its gallery to show as
  itself in a live room. The phone shrinks it to a small picture before sending it; it shows round in the seats, the
  chat and the hearts, on the PC and on every phone in the room, and is dropped when the room ends.

### Changed
- **The Live panel in the player, made over.** A header card with the room's viewers, hearts and time on air, seats
  as tiles with a ring and a state dot, chat bubbles grouped by sender (yours on the right, emoji-only messages drawn
  large), an emoji picker, a heart button that bursts, and End live at the bottom. It no longer runs off the right
  edge.
- **TMSP Deck: a new home screen.** The header is a sharp picture you can swipe, drawing slowly closer while bars under
  it fill and turn to the next one; Resume shows how far you got. A LIVE NOW card shows while the PC's room is open.
  Continue watching is a big card with a play button, and the library comes in rows by kind (still getting ready,
  series, movies, music) as wide frames instead of cropped posters, with a badge only when a video isn't ready yet or
  is new. The filters moved to See all.

### Fixed
- TMSP Deck: an album's track count showed "›" instead of a note.

## [1.30.0] - 2026-12-11

### Added
- **TMSP Deck Live: watch one video together.** **Go live** in the sidebar opens a live room: pick a video, name the
  room, and choose who may watch (every paired phone, or the ones you tick), with chat and hearts on or off. Up to
  4 phones join from their new **Live** tab and see the same second at once. Play, pause and seek on the PC move
  everyone together. The picture is made once on this PC (on the graphics card when it can), however many watch.
  The console shows the phones watching, with a button to move one out, and the room's chat; **End live** asks
  first and shows the room's numbers. While the console is closed, a LIVE bar sits over every page.
- **Live follows your player, like a live stream.** Go live opens the video in the player and the room follows it:
  phones join whenever they like and see the same second, within a few hundredths of a second of your picture.
  Your sound track is what the phones hear; a text subtitle reaches each phone as text, drawn in that phone's own
  style and size (a picture subtitle such as Blu-ray PGS is drawn into the picture). Moving to another episode, or the next
  one starting on its own, moves the room too; nobody has to join again. In the player a LIVE chip shows who
  watches, the Live panel holds the seats, the chat and End live, and the room's chat and hearts float over the
  picture, where you can write too. Leaving the player asks before it ends the room.
- **Chat and hearts, like a live stream app.** Everyone's messages show with their face and colour, with a row of
  emoji to add, on the PC (over the picture and in the Live panel) and on the phones. Hearts float up on every
  screen in the colour of whoever sent them, and the host can send them too.
- **TMSP Deck: the Live tab** shows while your PC has a room open for this phone: join, then watch with the room's
  chat and hearts. Pick how you show in the room (a name, an emoji face and a colour), turn the room's sound off on
  your phone only, and show its subtitles in your own style and size. Needs TMSP Deck 1.30.0 on the phone.

## [1.29.1] - 2026-12-11

### Fixed
- **Phones page: a long connection fits.** "Peer to peer, straight to this PC" (and the relay's wording) was cut short in a phone's details; it now takes a second line.
- **TMSP Deck: a sheet as tall as the screen closes on iPhone.** The Subtitle style sheet filled the screen, so a swipe down only scrolled it and an iPhone had no way out (Android has its back button). Pulling down past the top now closes every sheet.

## [1.29.0] - 2026-12-11

### Added
- **TMSP Deck: watch from anywhere.** A phone outside your home now plays your videos too, not only the library.
  Once it reaches this PC through the relay it opens a direct, encrypted connection to it (peer to peer, WebRTC),
  and the top bar says **P2P**. Quality, Auto, Original with seeking, album covers and the spectrum all work as at
  home. When no direct way gets through (some mobile networks), the connection goes through our TURN server
  instead, still encrypted. Needs TMSP Deck 1.29.0 on the phone.
- The Phones page shows a phone connected this way as **Peer to peer, straight to this PC**.

### Changed
- **The pairing link you send a friend no longer holds your home's addresses** (they mean nothing outside your
  network). The QR code leaves out virtual network adapters (Hyper-V, WSL, VPN switches), so phones at home find
  the PC at the first try. A phone needs TMSP Deck 1.29.0 to use a link without addresses.

### Fixed
- **TMSP Deck: switching quality while a video loads no longer stalls.** Two requests at two sizes made this PC
  start the copy over for each other again and again.
- A phone pairing again keeps its watch positions.

## [1.28.0] - 2026-12-10

### Added
- **TMSP Deck from outside your home.** A paired phone now reaches this PC from anywhere, through our relay
  (`link.desktop-deck.com`): the library, and for a Remote the PC's controls (pause, limits, peers). The phone tries
  your Wi-Fi first and the relay a moment later, and its top bar says **Relay** instead of **Direct**. Everything
  after pairing stays encrypted end to end; the relay only passes it along. Phones paired before learn the way in
  on their own. Videos still play on your home Wi-Fi for now (from outside, Play says so; back home it plays).
- **Pair a friend's phone with a link.** Phones ▸ Pair a phone ▸ **Copy link**, then send it (LINE, mail). The link
  works once, for 5 minutes, from anywhere, and the phone joins only when you press **Allow as Viewer**: the dialog
  shows its name and three words, and the phone shows the same three words, so you can check it is your friend's.
  On the phone: Pair ▸ **Paste pairing link**.
- **Reach from anywhere** switch in the Pair dialog (on by default). Off, phones reach this PC on your Wi-Fi only.

## [1.27.1] - 2026-12-10

### Fixed
- **TMSP Deck: the lock screen shows the song's own cover.** An album track sent the album's folder cover to the
  lock screen and notification, so an album without one (each song with its own picture) showed an empty square.

## [1.27.0] - 2026-12-10

### Changed
- **Snapshots go to Pictures.** Take a snapshot (Shift+S) now saves to `Pictures\P2P Stream Play`, not among the
  downloaded videos, and names the picture after the video and the moment in it (`Sintel 00-12-34.png`, an episode
  by its SxxEyy title) instead of `snapshot-<UTC time>.png`.

## [1.26.0] - 2026-12-10

### Added
- **TMSP Deck: a picture and a colour for your PC.** Phones ▸ Edit (it was Rename) picks one of eight pictures
  (computer, TV, laptop, home, film, music, games, star) and eight colours, as the PC's logo next to its name, like a
  channel. Phones show it on the PC chip, in Your PCs and in Settings, at once, and remember each PC's own, so a phone
  paired with several PCs tells them apart at a glance. A PC from before keeps the app's logo.

## [1.25.0] - 2026-12-10

### Added
- **TMSP Deck: name your PC for phones.** Phones used to see the computer's name (DESKTOP-7Q2KD4M). Phones ▸ Rename
  gives it a name of your own, like a channel name: "Living-room PC". Every connected phone shows the new name at
  once, a newly paired phone gets it from the QR code, and **Use the computer's name** goes back.

## [1.24.0] - 2026-12-10

### Added
- **Subtitle style, on the PC and the phone.** Subtitles ▸ Subtitle style… (on the phone: CC ▸ Subtitle style) sets
  the font, size, colour, bold, an outline, a shadow or a box behind the text with its colour and opacity, and how high
  on the picture subtitles sit. Six ready-made looks (Default, Large, Yellow, Box, Soft shadow, Cinema), and **Save as
  preset** keeps your own. The PC can also restyle anime and karaoke subtitles that bring their own look. On the phone
  with Auto or a size, a subtitle the PC draws into the picture uses the phone's style.

## [1.23.0] - 2026-12-10

### Added
- **TMSP Deck: sound and subtitles on the phone.** The CC button on the picture lists the video's soundtracks and
  subtitles: pick a language, a dub, an embedded subtitle, a subtitle file that came with the video, or none. Works in
  every quality: with Original the phone switches by itself; with Auto or a size the PC makes the picture again with
  that sound (and draws an embedded subtitle into it), carrying on where you were. The languages you pick are
  remembered and chosen first next time.
- **A picture of every episode.** A series' episodes on the right of the player, and under the player on your phone,
  each show a still of that episode with its number in the corner. An episode you have watched keeps the first good
  frame you saw; one already downloaded gets a frame taken a little way in (dark frames are skipped).
- **The sound behind the equalizer.** Sound effects shows the sound's spectrum faintly behind the ten bands, moving
  with what you hear, so a boost shows as you make it.

## [1.22.0] - 2026-12-10

### Added
- **TMSP Deck: Quality on the phone.** Tap the quality on the picture (or Settings ▸ Default quality): **Auto**,
  1080p, 720p, 480p, 360p, the sound alone, or the original file. Anything but Original is made on your PC just for that
  phone and only around where it watches (on an NVIDIA card with its video encoder), so a 4K HDR film plays smoothly
  on a weak Wi-Fi, and HDR becomes normal colours on a phone screen. Auto starts at 720p and follows how fast your
  Wi-Fi brings each 4-second piece, up when it can and down at once when it slows. Auto is the new default.

### Changed
- **A series' episodes open on the right of the player**, like an album's tracks, instead of a pop-up over the picture:
  each episode's number with how much you have watched, its length and size, and a details card to play or download
  it. Long series get a search box. Fullscreen still shows the pop-up.
- **TMSP Deck: a series on the phone lists every episode under the player**, like an album's tracks: the playing one
  lit, the episode's number on the show's picture with how far you watched, a tick once watched, and a tap plays it
  (it was a row of the next few episodes).

## [1.21.0] - 2026-12-09

### Added
- **TMSP Deck: several PCs on one phone.** Pair the phone with more than one PC and switch between them from the
  PC name at the top of the library (or Settings ▸ Switch PC). The phone watches one PC at a time, and each PC still
  sets its own role for the phone. Forgetting a PC moves on to the next one. A phone paired before keeps its PC.

### Fixed
- **Phones lost the PC when another app held its port.** If something else was on port 47295 when the app started
  (another copy of the app, say), TMSP Deck took a random port each time, and paired phones kept saying "Can't
  reach". The PC now keeps the port it used and otherwise takes the next free one up to 47304, and the phone app
  looks through those ports for its own PC when the saved one doesn't answer.

## [1.20.0] - 2026-12-09

### Added
- **Watch on your phone with TMSP Deck** (Android for now; iPhone later). Pair a phone on your home Wi-Fi by scanning
  the QR code under **Phones** in the sidebar. The phone shows this PC's library and plays videos and albums straight
  from the PC, even ones still downloading, and remembers where each phone stopped. Nothing goes through the internet.
- **Each phone's role is set on the PC.** A new phone is a **Viewer**: it watches. Make it a **Remote** on the Phones
  page and it also sees speeds, peers and storage, and can pause, start and limit downloads. Block a phone for
  15 minutes, an hour, a day or until you unblock it, or unpair it.
- **Phones page and card**: every paired phone, whether it is online, its role, what it is watching and how much the
  PC is sending to it.
- **Music on the phone**: an album opens on its player with each track's cover, title and artist, a live spectrum
  (worked out on the PC), the track's format, bit rate and sample rate, and keeps playing with the screen off or in
  another app, with controls in the notification.

### Changed
- **Sidebar headings**: the cards sit under Phones, This PC and Network. Publish is hidden until publishing exists.

### Fixed
- **No sound, or a song that never starts, when the sound device fails.** If the sound output won't start (a broken
  driver), the sound moves to the next speakers or headphones, the video carries on where it was, and a message
  says where the sound went.

## [1.19.0] - 2026-12-09

### Added
- **Stop and start each video from its card**: the same round button as on the Online card, next to the video's
  title. While everything is paused, the play button on a card starts that video only; the others stay paused.

### Changed
- **Add a video with the + next to My library**: the magnet field and **Open .torrent** moved from the top of the
  library into a panel that slides open under the + in the sidebar (the + turns into ×), so the videos get the room.
  A magnet link you copied is filled in when it opens; the arrow opens what you typed, or what you copied when the
  field is empty. Ctrl+V and dropping a .torrent file still work anywhere.

### Fixed
- **The sidebar scrolls when the window is short.** At the smallest window size its last cards ran off the bottom.

## [1.18.0] - 2026-12-09

### Added
- **Stop and start everything from the Online card**: a round pause button in the card's top corner stops every
  video's download and upload at once. While everything waits, the card says so in amber, the peers and speeds
  step back, and the button turns into a glowing play button that starts it all again (videos you paused
  yourself stay paused).

## [1.17.2] - 2026-12-08

### Added
- **128 KB/s and 256 KB/s** in the speed limits menu, for both download and upload.

## [1.17.1] - 2026-12-08

### Changed
- **A new look for the Online card**: a full-width peers row (how many, who is sending and getting) that opens the
  Peers page, then two equal tiles for the download and upload speeds, each with its own limit under it; click one
  for the speed limits.
- **The peer map looks grown, not drawn**: a video's peers make a cloud with depth instead of a perfect ball, busy
  peers sit closer, and peers using the same program gather in lobes of their colour.

### Fixed
- **The traffic dots no longer blink in time.** Every second, when the speeds updated, every dot on the map jumped
  at once. Now each link's dots glide and change speed smoothly, fade in and out at the ends, and trail a short
  comet tail.

## [1.17.0] - 2026-12-08

### Changed
- **No more tooltips.** The small hover labels are gone everywhere; they got in the way.
- **The Online card has clear parts**: the peers chip opens the Peers page, the speeds and limits open the speed
  limits. The card itself no longer opens anything.

## [1.16.1] - 2026-12-08

### Changed
- **The peer count opens the Peers page**: in the player's status pill (on the video you are watching; the rest of
  the pill still opens the download details), and on the Online card the count now looks like the link it is.

## [1.16.0] - 2026-12-08

### Added
- **"Others can't connect to you"** on the Online card. When many peers connect and none of them can reach you, the
  card says so; click it for why (your internet provider shares one address between many homes, your router didn't
  open the port, or a firewall) and what to do. That is why upload can sit at 0: you share only with peers you
  reach yourself, and in a swarm of seeders none of them needs anything.

### Changed
- **Each peer's program shows its own icon** on the Peers page: qBittorrent, Transmission, Deluge and BiglyBT
  have their real icons (open source, from their own projects), the others a mark of their own, all in tiles of
  the same size in the program's colour.

## [1.15.0] - 2026-12-08

### Added
- **Flags on the Peers page.** Each peer in the list shows its country's flag, with the country's name on the line
  under the address; the World map's countries, the selected country and the LIVE feed show them too. Search
  finds peers by country ("japan", "jp"). Like the map, the country is worked out on your computer.

### Changed
- **The World map's countries glow.** A country with peers lights up from its middle, brighter with more peers,
  over calm dark land; the grid of land dots looked grainy, and zoomed in it grew into big squares.

## [1.14.0] - 2026-12-08

### Changed
- **The World map looks like a live network map.** The land is a grid of glowing dots with neon coasts over a
  faint grid of meridians and parallels; comets with glowing tails run along the lines with the traffic, busy
  peers send out ripples, and a peer that just connected gets its line shot out from you. A HUD sums up the
  countries, peers and both speeds, and a LIVE feed lists who joins and leaves and the busiest flows.

### Fixed
- **Country names no longer overlap** on the World map: each one goes where it fits (under, over or beside its
  place, clear of the panels and of other countries' dots, with room between names side by side), the countries
  with the most peers first. The map's credit line has a backing, so the land never shows through it.

## [1.13.0] - 2026-12-08

### Added
- **A world map of your peers.** The Peers page has a World view (or W) next to the graph: every country is drawn,
  tinted by how many of your peers are in it, with a curved line from you to each peer in the colour of its program
  and dots moving along it for the traffic. The list of countries shows how many peers and how fast; click a country
  to zoom to it and see its peers (click one to find it on the graph). Countries are worked out on your computer
  from a table that comes with the app (IP geolocation by DB-IP): no address is sent anywhere.

### Changed
- The Peers page's **Map** view is now called **Graph**, so it isn't mixed up with the World map.

## [1.12.0] - 2026-12-08

### Added
- **The app has its own name on the network.** Other programs now see "BudToZai-P2P Stream Play" and the version,
  and its peer ID starts with -BZ (for example -BZ1C00-) instead of plain libtorrent's -LT, so it can be told apart
  from other programs even where only the peer ID is read. Copies of the app that only send that peer ID are still
  listed as this app on the Peers page.
- **Program badges on the Peers page:** the map's Programs list and each peer in the List show a small badge for the
  program (this app's own logo, a letter mark in the program's colour for the others).

### Fixed
- **Name every peer** turned off did nothing when a video had only a few peers: the map counted the zoom that fits
  them as zooming in and named them anyway. Now only zooming in past the fit yourself names every peer.

## [1.11.0] - 2026-12-08

### Added
- **Trackers on the Peers page.** A third view next to Map and List (or T) lists each video's trackers: whether
  it works, how many peers its last answer gave and when, what it said, how many seeds and downloaders its last
  count found, and when it is asked next. A passkey in a tracker's address is hidden (••••). Each video also says
  how many connected peers came from a tracker, and "Private: trackers only" when it may use nothing else.

### Changed
- **Every tracker is asked**, not just the first one that answers, as qBittorrent does: more peers, sooner.
- **No one connected yet:** the map sends slow rings out from you while it looks, and says what it is looking
  through (how many trackers, DHT, peer exchange) under you instead of on top of you, with a way to the trackers.

### Fixed
- **Save .torrent** failed for a video with trackers; it now keeps them, in their tiers.

## [1.10.1] - 2026-12-08

### Changed
- **The peer map in 3D: a ball of peers around each video**, like a dandelion, instead of a fan pointing away
  from you, and the map turns about its middle (one video's ball sits in the middle, not off to the side).
  It now starts with every peer named, a softer glow, smaller nodes, fewer traffic dots and a slower turn;
  Reset in the gear goes back to these. Naming every peer no longer slows the map down.

## [1.10.0] - 2026-12-08

### Added
- **A map of your peers.** Peers is now a page of its own, like the player (Back or Esc returns, F for full
  screen), with two views. **Map**: you in the middle, your videos around you, and every peer linked to the videos
  it shares with you, in 3D that turns slowly (drag to turn it, right-drag to move it, scroll to zoom) or laid flat
  in 2D. Colour is the program a peer runs (click one in the legend to hide it), size is its speed, and dots run
  along the links: violet toward you, green from you. Click a peer for its card: each video it shares with you, how
  much it has, how you are connected, what went each way. A gear sets the glow, the size, the dots and the turn.
  **List**: every peer with what it got and sent since connecting; click a row to find it on the map. A search box
  finds an address, a program or a video in both. The video keeps playing under the page.

## [1.9.1] - 2026-12-08

### Added
- **See your peers.** Click the Online card in the sidebar, or the Peers tile in a video's details, for every
  peer you are connected to, grouped by video: its address and program, how much of the video it has, the speed
  both ways, and how you are connected (TCP or uTP, encrypted, who connected to whom, and whether it was found by
  DHT, a tracker, peer exchange or the local network). Web seeds are listed with their address. The card also says
  how many peers are sending to you and getting from you. The speed-limit menu moved to the button in the
  card's corner.

## [1.9.0] - 2026-12-08

### Added
- **Web seeds: a web server as an always-on source.** Put your video on your own web or cloud storage (R2, S3, any
  server that can send parts of a file), then add its address to the video: details dialog → **Web seed**. When no
  peer has the part a viewer needs, it comes from there, and the player still gets the start and the end of the
  file first. **Copy magnet link** takes the web seeds along, and web seeds that come in a `.torrent` or a magnet
  link are used as before. Each address is checked when you add it, and the panel says what is wrong: not found,
  a different size, no support for sending parts, or no server at that address.
- **A magnet link that starts with no peer at all.** A magnet link has no list of what is in the video, and a web
  seed can't send one. Upload the `.torrent` file next to the video and give its address in the same panel:
  **Copy magnet link** adds it (`xs=`), and the app that opens the link downloads that file, checks that it is
  this video's, and starts playing from the web seed. The address is checked when you set it.
- **Save .torrent…** in the same panel writes the video's `.torrent` file with its web seeds in it, ready to upload.

### Fixed
- Videos from a web seed started only when the whole file was in: libtorrent asked the server for up to 16 MB at a
  time, in order, so the end of the file came last. It now asks for 2 MB at a time, and the player starts at
  about a tenth of the file.

## [1.8.8] - 2026-12-08

### Added
- **Any speed for one video.** The menu for one video's limits has a Custom row for download and for upload:
  type a speed in KB/s and press Enter or Set. The list of ready-made speeds is shorter, so the menu fits a small
  window.

## [1.8.7] - 2026-12-08

### Added
- **Speed limits for one video.** Set a download and an upload limit for a single video from its details dialog
  (Speed limits) or from the player's download panel (Limits for this video). "Same as all videos" (the default,
  and what a reset goes back to) follows the limits you set for all videos. A video's own limit can only hold it
  back: it can't make it faster than the limit for all videos. Unlike that one, it also applies to computers on
  your local network.

### Changed
- **Cleaner video titles.** A release name such as `Sintel.2010.2160p.UHD.BluRay.x265-GROUP` shows as
  **Sintel (2010)**: the name, the year, and the season and episode of a series. The format is already on the
  picture and sound badges. The details dialog still shows the full name under the title.

### Fixed
- In fullscreen, the Video info panel (V) covered the title. It now starts below it.

## [1.8.6] - 2026-12-07

### Changed
- **Videos open faster, most of all in HDR mode.** The window no longer freezes while a video starts: in HDR mode
  it used to stop for about 0.9 s in all, and now for about 0.3 s. The player stops waiting on mpv for things it
  already knows, and it starts the file and sets the sound filters without waiting for them to finish.
- **The first picture comes sooner.** mpv now keeps the shaders it compiles in the app's cache folder, so it
  doesn't compile them again for every video. In HDR mode the first frame appears about 0.16 s sooner.

## [1.8.5] - 2026-12-07

### Added
- **Picture in picture** (Ctrl+P, or the button next to fullscreen): the player becomes a small window that stays
  on top in the corner of the screen, sized to the video. Hover it for play/pause, back and forward 10 s, the
  progress and a button back to the app; drag it anywhere and resize it from its corners. Double-click or Esc
  brings the full window back as it was.
- **Traditional Chinese (繁體中文)**, with Taiwan wording (影片, 設定, 螢幕, 資料夾). The app picks it when Windows is
  set to Chinese (Taiwan, Hong Kong or Macau).

### Changed
- **The Audio menu has a fixed order:** Audio track, then Sound (Equalizer…, reset volume, and an Audio sync row
  with − and + that moves the sound 0.1 s at a time), then Auto volume, then Sound output.
- **Adjust picture… opens a panel of its own** from the Picture quality menu, and Equalizer… (Ctrl+E) from the
  Audio menu: the Effects panel no longer has Sound and Picture tabs.

### Fixed
- Audio tracks and sound outputs no longer land under the wrong heading in the Audio menu.

## [1.8.4] - 2026-12-07

### Added
- **Effects panel** (Ctrl+E, or Equalizer… in the Audio menu and Adjust picture… in the Picture menu), on the right
  of the player:
  - **Sound:** a ten-band equalizer (31 Hz to 16 kHz, ±12 dB) with presets: Flat, Bass boost, Treble boost, Vocal,
    Speech, Rock, Pop, Jazz, Classical, Electronic, Hip-hop and Acoustic. Bands move while the sound plays, without
    a gap, and the whole sound is turned down by the biggest boost so it never clips.
  - **Picture:** brightness, contrast, saturation, gamma and hue, each with its own reset and a Reset all.
  - Both are kept for every video until you change them back. While you cast, the TV plays the file as it is.

## [1.8.3] - 2026-12-07

### Changed
- **Ring shows the cover.** In the Ring visualizer the playing track's cover fills the circle in the middle and
  beats with the bass; a file with no cover keeps the glowing circle.

## [1.8.2] - 2026-12-07

### Added
- **Windows media controls.** What is playing (title, artist, album and cover for music; the title for a video)
  shows in Windows' media flyout and on the lock screen, and the keyboard's media keys and the flyout's buttons
  play, pause, skip to the next or previous track or episode, and seek.
- **Track details in the Tracks panel.** Every track shows whether it is here (a tick), downloading (a ring and a
  percentage), queued or not downloaded, with what the sound is: FLAC 24/96, MP3 320k, its length and size. The
  ⌄ button opens a card with the format, sample rate, bit depth, channels, bit rate, album and file, and buttons
  to play it or download it now. The top of the panel shows how much of the album is downloaded.

### Changed
- **The app responds faster.** Measured on a 4K HDR video: leaving fullscreen took 0.5-0.8 s and now takes about
  0.05 s; going back to My videos took 1.0-1.2 s and now takes 0.05-0.15 s (the frame for the card is saved in the
  background, the player closes in the background, and the stream stops at once).

### Fixed
- The Tracks panel jumped back to the playing track every second, so a long album could not be scrolled.
- Warnings in the log when the library list changed, and when the player switched layout.

## [1.8.1] - 2026-12-07

### Changed
- **Tracks panel for albums.** The track list is now a panel on the right of the player (E, or the list button),
  open by default when an album starts in a wide window. Each track shows its cover picture (from the file's own
  tags, or a cover.jpg in its folder), its title and artist on two lines instead of a cut-off file name, and how
  much of it has downloaded; the playing track has a moving equalizer on its cover. Long albums get a search box.

### Fixed
- The Spectrum view logged errors for its first frame.

## [1.8.0] - 2026-12-07

### Added
- **Music visualizer.** A file with no picture (music, or music with only a cover image) shows its sound live
  instead of a black screen, five ways: Spectrum, Waveform, Sine wave, Ring and Terrain. Pick one at the top of
  the stage; the player remembers it. The levels are 16 bands (40 Hz to 16 kHz) measured inside the player, in step
  with what you hear; the sound itself is not changed.
- **Albums play as tracks.** A torrent with no video but music files plays its tracks in name order from track 1,
  goes straight on to the next one when a track ends, and lists them under Tracks (E). Only the track you play and
  the next one download.

## [1.7.1] - 2026-12-07

### Fixed
- **Updates offer the latest version, not the next one.** If the app had already found or downloaded an update, it
  kept offering that one for up to a day even after a newer release came out, so you had to update twice (1.6.2,
  then 1.7.0). Now opening **Version · Updates** always asks GitHub again, and **Restart to update** looks once more
  first: if something newer came out, that is the one downloaded and installed.
- **Menu ticks always match the setting.** Clicking the row that was already on (Standard upscaling, a speed, a
  language…) took its tick away while nothing changed, so the menus looked as if a mode could not be picked.
- The Picture menu says why a choice seems to do nothing: the upscalers only work while a video is enlarged (a 4K
  video in a smaller window is shrunk, so a note says so), and the RTX rows say **needs HDR** while HDR output is off.

## [1.7.0] - 2026-12-07

### Added
- The **AMD FSR**, **NVIDIA Image Scaling** and **AI super resolution** (FSRCNNX) upscalers in the Picture menu now
  work out of the box: the app ships their shaders (`app/vendor/shaders/`, MIT, MIT and LGPL-3.0 with the license
  text) instead of showing "not installed". They run on any GPU and only while a video is being enlarged.
- **Sound output** in the Audio menu: pick the device the sound plays through (speakers, headphones, the TV or
  monitor over HDMI, a USB DAC…) instead of always the Windows default. It switches while the video plays, the list
  follows devices you plug in or out, and if the device you picked is unplugged the system default plays until it
  is back. The choice is remembered.

## [1.6.2] - 2026-12-07

### Fixed
- With **HDR output** on, the Storage card and the Online card in the sidebar next to the player seemed dead: the
  Storage window opened hidden under the video (and blocked everything else), and the speed-limit menu was cut off
  where it crossed the video. Menus now open over the video, and a dialog briefly switches the player out of HDR
  output until you close it. The Updates and About windows and the language menu had the same problem.
- In the download and sharing panel, the icons of "Download this video" and "Share with peers" now sit in the middle
  of their cards, level with the switch, instead of above the title.

## [1.6.1] - 2026-12-06

### Added
- **Picture size** (Picture menu, or <kbd>Z</kbd> to cycle): fit to screen, fill screen, stretch, original size (1:1), and
  **crop black bars**. Crop finds the black bars burned into a video (a 2.39 film inside a 16:9 or IMAX 1.90 frame) and
  zooms them away. When the picture opens up again, like an IMAX scene going full frame, it shows all of it at once.
  Narrowing waits a few seconds, so a dark scene is never cut. Your choice is remembered.

### Changed
- Every row of the **Picture** menu has an icon, and options you can turn on show a tick at the end. Shortcut hints
  no longer touch the menu's edge.
- **When the player is narrow** (the library sidebar open, or a small window), the speed, picture, subtitle, audio,
  episode and cast buttons fold into the **⋯** menu, so the time, the picture badge and the sound panel keep their room.
- The **Video info** panel is a little more see-through, so more of the picture shows behind it.

### Fixed
- In the download and sharing panel, the icons of "Share this video" and "Share with peers" sat in the top-left corner
  instead of next to their titles.

## [1.6.0] - 2026-12-06

### Added
- **HDR output** (<kbd>H</kbd>, or the Picture menu): HDR10 and Dolby Vision videos now reach an HDR screen in real HDR
  instead of being tone-mapped to SDR. Turn on HDR in Windows display settings first. The player switches to it while
  the video plays, and back.
- **RTX Video Super Resolution** and **RTX Video HDR** (Picture menu, NVIDIA RTX cards, with HDR output on): AI
  upscaling of lower-resolution video to your screen, and SDR video turned into HDR.
- In HDR output the space around the picture is true black, for OLED screens.

### Changed
- **Video info** is now a HUD: the signal path from the file to your screen (source, decoder, scaling, screen), live
  tiles for frame rate, dropped frames, buffer and bitrate, a glowing bitrate graph, and the picture's brightness on a
  scale of nits next to what reaches your screen.

### Fixed
- The quick actions in the tray panel had their icons and labels stuck to the top of each tile.
- About: Soda's photo was cut off at the chin.

## [1.5.2] - 2026-12-06

### Added
- **The picture at a glance.** Next to the sound panel the player now shows the video's resolution (4K, 1440p,
  1080p…) with an **HDR10**, **Dolby Vision** or **HLG** chip, its codec, bit depth and frame rate.
- **Video info** (<kbd>V</kbd>, the picture badge or the Picture menu): a live panel over the video with the format,
  the size it is shown at, the frame rate and your screen's refresh rate, the HDR format and mastering peak, what
  reaches your screen, the decoder, the upscaler, dropped frames, the buffer and a bitrate graph.

## [1.5.1] - 2026-12-06

### Changed
- **A new look for the sound panel.** The speaker map is now a round scope: each channel is a beam at its place around
  you that grows with its level, the subwoofer pulses in the middle, and a radar sweep turns while sound plays. The
  wave became a neon ribbon with the left side above the line and the right side below, scaled to the last few seconds
  so it moves even when a film stays loud. The channel layout (5.1, STEREO…) sits in its own tag.
- **The My videos button** is now a pill with a round arrow badge, and the sidebar button is round to match.

### Fixed
- Icon-only buttons drew their icon off-centre (the sidebar button in the player).

## [1.5.0] - 2026-12-06

### Added
- **A sound panel in the player bar.** It names the audio system of the playing track (Dolby Digital, Dolby Digital
  Plus, Dolby TrueHD, DTS, DTS-HD MA, AAC, FLAC, PCM…) with an **Atmos** or **DTS:X** chip for object audio, its
  channels (2.0, 5.1, 7.1, 5.1.2…) and rate, and draws a speaker map whose dots light up with each channel's level,
  next to a live sound wave. The levels are the film's own, so they don't move with the volume slider. When the bar
  is narrow it keeps the map and the channels.
- **Control downloading and sharing from the player.** The panel (now "Download & sharing") has a switch to pause or
  resume this video's download or sharing, a switch to share all your videos or none, and the speed limits.
- **The library sidebar in the player.** The new sidebar button (or <kbd>B</kbd>) keeps the sidebar open while you
  watch. Pick another list and the video stops and the library opens.
- **Auto volume** in the Audio menu, so you stop reaching for the volume:
  - **Same level for every video**: loudness normalization (EBU R128, −16 LUFS, like streaming services). A quiet
    video and a loud one now play at the same level, and the film keeps its own ups and downs.
  - **Night mode: clear speech**: speech comes up and explosions come down, and 5.1/7.1 is folded to stereo with the
    centre channel (the dialogue) at full level. For laptop speakers, headphones and TVs.
  - The choice is remembered for every video.
- **About.** Meet the team behind the app: from **About** at the bottom of the sidebar, or the tray menu.

### Fixed
- The audio and subtitle menus listed the tracks in the wrong place (between "Audio earlier" and "Audio later").
- **My videos** now stops the video. Before, the sound went on playing after the player closed and only quitting the
  app stopped it.

## [1.4.3] - 2026-12-06

### Changed
- **The Start menu shortcut is now "TORRENT-MEDIA-STREAM-PLAY (P2P Stream Play)"**, so searching the Start menu for
  "P2P" finds the app too. Updating renames the old shortcut (and the desktop one, if you have it) instead of adding
  a second one.

## [1.4.2] - 2026-12-06

### Added
- **A progress bar while an update downloads**, on the sidebar's update card and on the tray panel's banner, so you
  can follow it without opening the Updates dialog.

### Fixed
- Quitting while an update was still downloading printed an error. The download now stops quietly, and the
  half-done file is cleaned up the next time the app starts.

## [1.4.1] - 2026-12-06

### Added
- **The tray panel shows a new version** at the top ("Version 1.4.2 is available" · **Update now**), so you see it
  without opening the window. It opens the Updates dialog.

## [1.4.0] - 2026-12-06

### Added
- **Updates.** The app asks GitHub once a day whether there is a new version. When there is, an
  **Update available** card shows in the sidebar (and in the tray menu, with a notification). **Update now**
  downloads it, checks it against the file on GitHub (its size and SHA-256), and **Restart to update** installs it
  and opens the app again. Your library, settings and watch positions stay as they are.
  - The copy you unzipped (portable) isn't updated in place: it links to the release on GitHub instead.
  - Turn the daily check off under **Version · Updates** at the bottom of the sidebar. You can also check by hand there.
- **What's new.** The first time a new version opens, it shows what changed since the one you had.

### Changed
- **Library cards are smaller and all the same height**, however long a video's name is or whether it has finished.

## [1.3.3] - 2026-12-06

### Changed
- **The right-click tray menu looks like the design** (board 03b): a header with the logo and live speeds,
  an icon on every row, a tick for sharing, and Quit in red. It was the plain Windows menu before
  (`TrayMenu.qml`).

## [1.3.2] - 2026-12-06

### Added
- **Tray panel.** A left-click on the tray icon opens a panel (design board 03): status, download/upload speed
  and peers; Open video, Paste link, Folder and Storage; what is downloading (with **Watch**) and what you share;
  **Pause sharing**, Help, and **Close to tray**. A double-click opens the window.
- The right-click menu follows design board 03b: Continue (the last video), Open a video…, Open magnet link from
  clipboard, Share videos with peers (a tick), Storage…, Open downloads folder and Quit.
- Test: the episode you watch is downloaded before the next one and before ticked ones (`test_episodes.py`).

### Changed
- **Flat primary buttons.** Open, Resume, Watch and the play buttons are one solid colour, without the gradient
  and glow.

## [1.3.1] - 2026-12-06

### Fixed
- **Library cards blinked** every second while a video downloaded, and their **…** menu closed before you could
  pick anything. The cards, the file list in **Details and files** and the **Episodes** menu were rebuilt on every
  update (thumbnails reloaded, long lists jumped back to the top). They now stay put and only their numbers change
  (`KeptModel.qml`).

### Changed
- The player's top bar: **My videos** is a bordered button like the status pill, and a series shows
  "Episode 2 of 4" as a small chip next to the file name.

## [1.3.0] - 2026-12-06

### Added
- **Series and courses.** A torrent with several videos of similar size is now treated as episodes in name order
  ("Ep 2" before "Ep 10"). Before, the app picked the largest file (a random middle episode) and downloaded the
  whole torrent.
  - It starts at the first episode. Only the episode you watch and the next one download; tick others in
    **Details and files** to fetch them in the background. Each episode row there also has a play button.
  - In the player: a next-episode button (`N`, `P` for the previous one), an **Episodes** menu (`E`) with what
    you watched and downloaded, and **Up next** with an 8-second countdown when an episode ends.
  - Each episode remembers its own watch position. Cards and the top bar say "Episode 3 of 12".
  - Samples and trailers are left out of the list. A film with a short extra still plays the film.
  - New test: `tests/test_episodes.py` (a 4-episode torrent made by the test).
- **Storage.** A new **Storage** card in the sidebar opens a dialog to choose where videos go and how much space
  they may use.
  - Pick a drive (each shows its free space) or any folder with **Browse…**. Moving the videos you already have
    is optional and runs in the background ("Moving to the new folder…"); a folder that can't be written to is refused.
  - **Space limit**, default **No limit**. When your videos reach the limit, downloads pause ("Paused · Storage
    limit reached") and pick up again when you remove videos or raise the limit. Finished videos keep sharing,
    and the player explains why a video can't load, with a button to the Storage settings.
  - New test: `tests/test_storage.py` (the limit pauses and resumes a download; moving to a new folder).

## [1.2.1] - 2026-12-06

### Added
- **Windows installer** (`…-windows-x64-setup.exe`, Inno Setup). It installs for your user only (no admin prompt),
  adds a Start menu shortcut (and a desktop one if you tick it) and can open `.torrent` files and magnet links with
  the app. It only becomes the default for them when no other app has claimed them. Updating closes the running app
  first and keeps your library; uninstalling keeps your library, settings and downloaded videos.
  The portable zip is still published. `tools/package.py` makes both.
- **One app at a time.** Starting the app again (from the Start menu, a `.torrent` file or a magnet link in the
  browser) brings the running window forward and opens that video there, instead of starting a second copy that
  would share the same library and port. New test: `tests/test_single.py`.

## [1.2.0] - 2026-12-06

### Added
- **Cast to TV.** A Cast button in the player (or press C) finds TVs on the same Wi-Fi and plays the video on one,
  while this computer stays the remote: play, pause, skip and seek, with the seek bar following the TV.
  The TV pulls the video from this computer, so skipping ahead on the TV still loads that part first.
  - **DLNA smart TVs** (most Samsung, LG, Sony, Panasonic and Philips TVs). Tested on a Samsung Q60 (2020).
    A subtitle file you picked is offered to the TV (it shows on the Samsung); other TVs may ignore it.
  - **Chromecast** (Default Media Receiver), with the picked SRT/VTT subtitle sent as WebVTT. Not yet tested on a real device.
  - **AirPlay** (Apple TV and AirPlay 2 TVs) with one-time pairing: type the code the TV shows. No subtitles. Not yet tested on a real device.
  - "Stop casting and play here" carries on in the app from where the TV was. A TV that never fetches the video
    (usually Windows Firewall) is reported after 20 seconds.
- New dependencies: pychromecast 14.1 and pyatv 0.18 (MIT). New tests: `tests/test_cast.py` (a fake DLNA TV).

## [1.1.0] - 2026-12-06

### Added
- **Don't upload (0 B/s).** A new choice at the bottom of the upload limits stops sharing with everyone,
  computers on the same LAN included, while downloads carry on. The cards then say "Not sharing". libtorrent has
  no upload limit of 0 (0 means no limit), so the app keeps every peer choked instead. New test:
  `test_dont_upload_stops_lan_peers`.
- **Real video thumbnails on the library cards.** The player saves a frame of the video (about 10% in, at most
  one minute) the first time you watch it, and refreshes it with the frame you stopped on when you leave the player.
  Dark frames are skipped. Thumbnails are JPEGs in `thumbs\<id>.jpg` and are deleted with the video. Videos you
  have not played yet keep the drawn placeholder.

## [1.0.1] - 2026-12-06

### Fixed
- **Playback could wait for the whole download.** The player starts once the first pieces and the last piece are in,
  but when a video was already downloading before you pressed play, the last pieces lost their priority. With a slow
  seeder, playback then waited until the download reached the end of the file. The head and the last 2 MB are now
  rushed again while the player waits. New test: `test_tail_is_rushed_from_a_slow_seeder`.

### Added
- More README screenshots: streaming while downloading, subtitles, picture modes, audio, details, speed limits,
  and the light theme in Thai. `P2PSTREAM_DEV_SHOW=subs|audio|picture|speed|more|info` opens a player menu for a screenshot.

## [1.0.0] - 2026-12-06

The first stable release, as **P2P Stream Play**, for Windows 10/11 (64-bit). macOS is coming soon.
Download `TORRENT-MEDIA-STREAM-PLAY-1.0.0-windows-x64.zip` from the GitHub release, unzip it and run the exe.

### Changed
- The project concept is now **P2P Stream Play**: watch any video you own or are licensed to share
  over BitTorrent while it downloads, then keep sharing it. Before, it was "P2P Edu" for teaching videos.
- New root `README.md` with the concept, features, how it works, getting started and the roadmap.
  The old prototype guide moved to `POC/README.md` and is marked as historical.
- `app/README.md`, `CLAUDE.md` and `DESIGN/README.md` now describe the new concept. `CLAUDE.md` was rewritten
  for contributors, and private notes moved to `CLAUDE.local.md`, which is not in git.
- **Everything in the app now uses the new name.**
  - The Python package `p2pedu` is now `p2pstream`.
  - The data folder is now `%APPDATA%\P2P Stream Play`, the settings live under the `P2P Stream Play` registry key,
    and the default downloads folder is `Videos\P2P Stream Play`.
  - The env vars are now `P2PSTREAM_*`, the log is `p2pstream.log`, and the icon, spec and launcher files were renamed to match.
  - The BitTorrent user agent is now `P2P Stream Play/<version>`.

### Added
- Screenshots in the README (`docs/screenshots/`), made with Blender open movies.
- `P2PSTREAM_DEV_OPEN=play` (with `P2PSTREAM_DEV_PLAY=<part of a name>`) opens the player for a screenshot.
- `PRIVACY.md`: what the app stores, where, what it can access, and what other people on the network can see.
  The app has no account, no server and no analytics.
- `TERMS.md`: terms of use (your own or licensed content only, sharing is part of how it works, no warranty).
- `LICENSE`: GPL-3.0, which matches the GPL build of libmpv that the app ships.
- **An offline design canvas viewer.** Open `DESIGN/index.html` to see all the design boards on one canvas:
  drag to move, Ctrl + wheel to zoom, click a board to use it, and pick boards from the side list.
  It works straight from disk. `DESIGN/viewer/dc-lite.js` is a small GPL renderer for the board format,
  and `DESIGN/tools/build_viewer.py` bundles the boards into `DESIGN/project/support.js`.
- The design boards and canvas notes are now in English, with the new name and the video/peer wording.
  English is the default language of the mockups; Thai stays as one of the 7 language showcases.
- **Automatic move from the old name** (`p2pstream/migrate.py`). On the first start, the app moves:
  - the data folder
  - the settings
  - the default downloads folder, rewriting the save path in `library.json` and in every resume file.

  It never overwrites a library that already exists and keeps a downloads folder the user chose.
  If a folder is in use, it copies the data instead. Two new tests cover this, so the suite now has 8.

### Fixed
- `test_resume_data_survives_restart` failed at random: it compared `id()`s of the old and new session,
  and Python can reuse the address once the old one is freed. It now keeps the old session and compares with `is`.

## [0.2.0] - 2026-12-06

The app gets a new name, a details-and-files window, speed limits and a new icon.

### Added
- **Video details window** (`LessonDetails.qml`). Open it from the ⓘ button on a card, from the card menu, or from the hero. It shows:
  - the percentage done, "x of y" and the time left
  - eight stat tiles: download speed, upload speed, peers, shared with others, size, files, date added, watched
  - where the files are saved, with an *Open folder* button
- **File management.** The details window lists every file in the torrent with its own progress bar.
  - Untick a file to skip it. The video file cannot be skipped.
  - Copy the magnet link, pause or continue, or remove the video and choose whether to keep or delete its files. Deleting asks for confirmation.
- **Speed limits** for download and upload, set separately. Click the *Online* card to choose a limit: none, 512 KB/s, or 1, 2, 5, 10 or 20 MB/s.
  - The choice is remembered.
  - When a limit is set, the card shows a "Limit ↓ … ↑ …" line.
  - Computers on the same local network are never limited.
- More detail on library cards: "21 MB of 44 MB · x left" while downloading, and "size · n files · shared x" when done.
- Engine: `files()`, `set_file_wanted()`, `set_rate_limits()` / `rate_limits()`. The status now also reports downloaded bytes, ETA, files and location.
- Test `test_files_skip_and_speed_limits`. The suite now has 6 tests.
- Dev hooks: `P2PEDU_SCREENSHOT_WINDOW=1` grabs only the app window, and `P2PEDU_DEV_OPEN=details|limits` opens those panels at start.
- Git repository, with `libmpv-2.dll` stored in Git LFS. `*.torrent` files and build output are ignored.

### Changed
- **New name.** The app is now shown as **TORRENT-MEDIA-STREAM-PLAY**, with the tagline *P2P Media Stream*. This applies to:
  - the window title, sidebar and tray
  - the `.exe` name and its version info
  - The data and settings folder keeps the name `P2P Edu`, so existing libraries are not lost.
- **Neutral wording everywhere.** 25 strings changed in all 7 languages:
  - "lessons" became "videos"
  - "classmates" became "peers"
  - "For teachers" became "Publish"
- **New app icon.** A ring of arriving pieces surrounds a raised violet glass play button whose three corners are peers. It is used for:
  - the `.exe`, the window and the tray
  - the sidebar header and the empty library screen
  - The single source file is `app/p2pedu/qml/logo.svg`. Design options are on board 06 of the design canvas.
- The status pill in the player was redesigned:
  - a status dot with a halo
  - speed and peer icons
  - tabular figures, with a fixed width so the pill does not jump when the speed changes
  - a softer border while the drawer is open

### Fixed
- Unticking a file no longer flips back for a moment. libtorrent applies file priorities asynchronously, so the engine now caches pending priorities.
- The streamer no longer re-enables files that the user chose to skip.
- The tick in the file list is now centred. The location path now uses consistent slashes.

## [0.1.1] - 2026-12-05

The first version of the real app, in `app/`. It is built with Python 3.12, PySide6 (QML), libtorrent 2.1.3 and libmpv.

### Added
- **Library**
  - Open a video by pasting a magnet link, or by opening or dragging in a `.torrent` file.
  - Live status cards, filters and a "Continue watching" hero.
  - A right-click menu on each card: watch, open folder, copy magnet, pause, remove.
- **Player** (libmpv inside QML)
  - Starts playing while the video downloads, and seeking jumps to parts not downloaded yet.
  - Play/pause, ±10 s, volume boost up to 200 % and playback speed.
  - Subtitles: found inside the torrent or added from `.srt`, with adjustable size and delay.
  - Audio track choice and audio delay.
  - Screenshot, fullscreen with auto-hiding controls, and VLC-style shortcuts.
  - Remembers where you stopped.
  - A download panel with a piece map. The seek bar shows the parts already downloaded.
- **Picture quality** (shortcut U):
  - Sharp (`ewa_lanczossharp`)
  - Smooth motion (interpolation synced to the display refresh rate)
  - Hooks for FSR, NIS and FSRCNNX shaders, which load from `vendor/shaders/` when present
- **Tray**
  - Closing the window keeps sharing in the background.
  - Tray menu: open, downloads folder, pause all sharing, quit.
  - A notification when a download finishes.
- **Resume data.** Videos come back after a restart and keep sharing, without re-hashing.
- **Languages and themes.** 7 languages (en, th, ja, ko, zh, vi, id) and light, dark or system theme.
- A Windows build with PyInstaller (onedir, about 284 MB), plus a log file in the data folder.
- Tests (`pytest`):
  - joining by magnet only
  - byte-exact Range reads while downloading
  - resume after a restart
  - mpv playback and seeking over HTTP
  - picture-quality modes

### Fixed
- libtorrent 2.x can report a piece as done before its data reaches the disk. The streamer now checks each piece's SHA-1 before serving it.
- Several crashes and black screens in the libmpv/QML bridge:
  - PySide objects being garbage-collected
  - no render context set before `loadfile`
  - the video drawn upside down
  - errors at shutdown
- A noisy "of null" log at exit, fixed by deleting the QML engine right after `app.exec()`.
- "Continue watching" did not seek, because it waited for mpv to know the duration.

## POC - 2026-12-05

A prototype in `POC/` that proves streaming over BitTorrent works.
- `p2p_core.py` is the engine: sequential download, head and tail piece deadlines, and a local HTTP server with Range support.
- `p2p_edu.py` is a Tk GUI with a *Watch* tab and a *Publish* tab.
- `test_stream.py` is an offline end-to-end test: seeks at 3 % downloaded return the right bytes.

[Unreleased]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.30.0...HEAD
[1.30.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.29.1...v1.30.0
[1.29.1]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.29.0...v1.29.1
[1.29.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.28.0...v1.29.0
[1.28.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.27.1...v1.28.0
[1.27.1]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.27.0...v1.27.1
[1.27.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.26.0...v1.27.0
[1.26.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.25.0...v1.26.0
[1.25.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.24.0...v1.25.0
[1.24.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.23.0...v1.24.0
[1.23.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.22.0...v1.23.0
[1.22.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.21.0...v1.22.0
[1.21.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.20.0...v1.21.0
[1.20.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.19.0...v1.20.0
[1.19.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.18.0...v1.19.0
[1.18.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.17.2...v1.18.0
[1.17.2]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.17.1...v1.17.2
[1.17.1]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.17.0...v1.17.1
[1.17.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.16.1...v1.17.0
[1.16.1]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.16.0...v1.16.1
[1.16.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.15.0...v1.16.0
[1.15.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.14.0...v1.15.0
[1.14.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.13.0...v1.14.0
[1.13.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.12.0...v1.13.0
[1.12.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.11.0...v1.12.0
[1.11.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.10.1...v1.11.0
[1.10.1]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.10.0...v1.10.1
[1.10.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.9.1...v1.10.0
[1.9.1]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.9.0...v1.9.1
[1.9.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.8.8...v1.9.0
[1.8.8]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.8.7...v1.8.8
[1.8.7]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.8.6...v1.8.7
[1.8.6]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.8.5...v1.8.6
[1.8.5]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.8.4...v1.8.5
[1.8.4]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.8.3...v1.8.4
[1.8.3]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.8.2...v1.8.3
[1.8.2]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.8.1...v1.8.2
[1.8.1]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.8.0...v1.8.1
[1.8.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.7.1...v1.8.0
[1.7.1]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.7.0...v1.7.1
[1.7.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.6.2...v1.7.0
[1.6.2]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.6.1...v1.6.2
[1.6.1]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.6.0...v1.6.1
[1.6.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.5.2...v1.6.0
[1.5.2]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.5.1...v1.5.2
[1.5.1]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.5.0...v1.5.1
[1.5.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.4.3...v1.5.0
[1.4.3]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.4.2...v1.4.3
[1.4.2]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.4.1...v1.4.2
[1.4.1]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.4.0...v1.4.1
[1.4.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.3.3...v1.4.0
[1.3.3]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.3.2...v1.3.3
[1.3.2]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.3.1...v1.3.2
[1.3.1]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.3.0...v1.3.1
[1.3.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.2.1...v1.3.0
[1.2.1]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.2.0...v1.2.1
[1.2.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.0.1...v1.1.0
[1.0.1]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v1.0.0...v1.0.1
[1.0.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/compare/v0.2.0...v1.0.0
[0.2.0]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/releases/tag/v0.2.0
[0.1.1]: https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/commits/main
