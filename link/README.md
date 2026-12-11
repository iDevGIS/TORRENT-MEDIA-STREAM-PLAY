# TMSP Link: the web viewer

The page a **Link member** opens at `https://link.desktop-deck.com/<the PC's address>`: a browser that was invited
to watch the videos on one PC running TORRENT-MEDIA-STREAM-PLAY. It is a viewer only. It lists what is on the PC and
plays it; it never runs the PC (no pause, no limits, no peers). The PC's side is `app/p2pstream/deck/links.py`, the
PC's page for it is **Link** in the sidebar, and the design is board 10 (`DESIGN/tmsp-deck/project/Web.dc.html`).

Plain files, no build step: ES modules, one stylesheet, the fonts the phone app bundles (OFL).

```
index.html            every /<address> answers this file; everything else is under /_/
_/app.js              the screens: the door (invite, invite key, dead link, PC away), library, player, "you"
_/player.js           a video = the PC's HLS through hls.js with a loader that reads from the tunnel; a track = the file whole
_/art.js              elements, icons, a PC's picture, the drawn posters
_/i18n.js             English in the code as t('…'); Thai here
_/core/chacha.js      ChaCha20-Poly1305 (Web Crypto has none); HMAC, HKDF and PBKDF2 are Web Crypto's
_/core/tmsp.js        tmsp/1: the handshake's MACs, the sealed channel, an invite's id and key
_/core/session.js     join (an invite) or auth (the token it gave), then commands, state, events
_/core/p2p.js         the peer connection: "deck" (sealed frames) and "http" (a tunnel to the PC's own servers)
_/core/deck.js        the connection as a whole: relay first, then straight to the PC; retries; what to show
_/vendor/             hls.js (Apache-2.0), as released: see _/vendor/README.md
tools/serve.mjs       the page on this machine
test/                 node --test "link/test/*.test.mjs"; e2e.mjs is run by app/tests/test_link_web.py
```

## How a browser gets in
- The address is the PC's own room on the relay: `wss://<host>/ws/tmsp/<address>`. The relay only forwards frames.
- **An invite link** ends in `#i=<secret>`: the part after `#` never leaves the browser. The page shows the PC's name
  and a Join button (so a link preview can't spend the invite), then sends `join` with an id made from the secret.
  The PC answers with this browser's token, masked with a key made from the same secret. One use, one day.
- **An invite key** (`K7QM-3XPA`) does the same for a browser that has no link: typed in, stretched with PBKDF2.
  Three wrong keys and this browser waits 5 minutes; the PC itself stops taking keys after 10 wrong ones.
- After that the browser signs in with its token (`localStorage`, per address). Removing the member on the PC, or
  making a new address, ends it: only a new invite brings a browser back. **Leave** forgets the token here.
- Every frame after the handshake is sealed (ChaCha20-Poly1305), on the relay and on the peer connection alike.

## Video
The library works through the relay. Video never does: the page makes a WebRTC connection to the PC (the relay's
TURN server when a direct one can't be made) and reads the PC's HLS segments through its `http` data channel.
hls.js plays them with Media Source Extensions: iPhones need iOS 17.1 (ManagedMediaSource); iPad, Android and
desktop browsers have had it for years. Music is not transcoded: the track is read whole and played from memory.
A subtitle is burned into the picture by the PC, so picking one starts the video again at the same spot.

## Running it here
```
node link/tools/serve.mjs                # http://127.0.0.1:8377/<address>
```
With a relay on this machine (`app/tests/test_relay.py FakeRelay`, and the app started with
`P2PSTREAM_RELAY_HOST=ws://127.0.0.1:<port>`), open
`http://127.0.0.1:8377/<address>?relay=ws://127.0.0.1:<port>#i=<invite>`. `?relay=` is read only on localhost and only
for a relay on localhost.

## Putting it on the server

```
pwsh link/tools/deploy.ps1 -Server <ssh host>      # or set TMSP_LINK_SSH
```

`index.html` and `_/` go to `/opt/tmsp-link/web`, unpacked beside the live folder and swapped in whole. Caddy serves
`/<22-character address>` as `index.html` and the files under `/_/` (`Cache-Control: no-cache`: a browser asks each
time and gets "not changed"). Do it after every version bump: `app/tools/version.py` writes `_/version.js`.

## Rules
- Text from the PC (titles, names) goes into the page as text, never as HTML (`art.js h()`).
- Nothing is loaded from another site: no CDN, no fonts service, no analytics (the CSP in `index.html` says so).
- Never log a token, an invite, a key, SDP or a TURN login.
- `core/tmsp.js` must match `app/p2pstream/deck/crypto.py` and `links.py`: the vectors in `test/data/` are the check
  (`link1.json` is made by `links.invite_keys`; the other two are the PC's and the phone's own).

## Known limits
- On iOS a page added to the Home Screen has its own storage: it is a different browser to the PC and needs its own
  invite. Add it to the Home Screen first, then open the invite there, or use an invite key.
- A new address looks like "the PC isn't online" to a browser that was away when it changed: nobody answers at
  the old one.
- No Live room yet, no Original quality for video, no visualizer.
