"""
AI control (context property `ai`, `AiDialog.qml`, `aiserver.py`, `tests/test_ai.py`): the tools an AI assistant on
this computer gets over MCP, and the switch the owner keeps on them.

Off until the owner turns it on (setting `aiOn`). Three levels (setting `aiAccess`), each with everything under it:
- **look**: the library, one video's episodes or tracks, what plays, this PC's playlists;
- **play** (the first pick): the player (play, pause, seek, next, previous, volume up to 100, stop) and this PC's
  playlists (make, name, fill, order, delete, play, shuffle / repeat);
- **manage**: download and upload speeds, pausing them, speed limits, and adding a video by its magnet link.

**Not there at any level:** removing a video or its files, the storage folder, phones and roles, Link and its
invites, the live room, updates, quitting, and this switch itself. An answer never holds a path on this PC, a
tracker's address, a peer's address or a magnet link: an assistant is somebody else's computer.

The server's threads reach the library and the player through `_Gui` (as the deck's do). **The player is QML's**:
`PlayerPage` tells what plays every second (`report`, with `mediaTick`) and does what is asked through the signals
(`pauseAsked`…), exactly as it does for Windows' media keys (`smtc.py`).

The token is in `<data>/ai.json`, DPAPI'd as the phones' are; QML never gets it (the Copy buttons put the whole
command on the clipboard from here).
"""
from __future__ import annotations

import json
import logging
import os
import secrets
import time
import unicodedata

from PySide6.QtCore import Property, QObject, Signal, Slot
from PySide6.QtGui import QGuiApplication

from . import __version__, aiserver, playlists
from .aiserver import LOOK, MANAGE, PLAY, Refused, Tool
from .deck.phones import protect, unprotect
from .deckbridge import _Gui

log = logging.getLogger("p2pstream.ai")

NAME = "p2pstream"
PAGE = 50                  # rows an answer holds at most
VOLUME_MAX = 100           # the player goes to 200: an assistant does not
START_WAIT = 12.0          # seconds `play` waits for the sound to run before it says "still loading"
KEPT = 40                  # calls the dialog remembers
ABOUT = ("P2P Stream Play on this PC: a library of the owner's videos and music, a player and playlists. Find a "
         "video's id with `library`, a series' episodes or an album's tracks (their `file` numbers) with `video`, "
         "a song by its name or artist with `search_tracks`. "
         "A video plays while it still downloads. What you may do is set by the owner in the app (AI control): a "
         "tool that answers not_allowed needs them to raise the level; you cannot.")

_STR = {"type": "string"}
_INT = {"type": "integer"}
_BOOL = {"type": "boolean"}


def _int(v, low: int, high: int) -> int:
    if isinstance(v, bool) or not isinstance(v, (int, float)) or v != v:
        raise ValueError
    return max(low, min(high, int(v)))


def _plain(s) -> str:
    """For comparing titles: one form of the same letters (Thai vowels, full width), no case, one apostrophe."""
    return unicodedata.normalize("NFKC", str(s)).casefold().replace("\u2019", "'").replace("\u2018", "'")


class AiBridge(QObject):
    changed = Signal()               # on / access / the address / the state
    activityChanged = Signal()
    # the player page does these (PlayerPage's Connections on `ai`)
    playAsked = Signal()
    pauseAsked = Signal()
    seekAsked = Signal(float)
    stepAsked = Signal(int)
    volumeAsked = Signal(int)
    stopAsked = Signal()
    episodeAsked = Signal(int)

    def __init__(self, library, backend, settings, data_dir: str, parent=None):
        super().__init__(parent)
        self.lib, self.backend, self.settings = library, backend, settings
        self._path = os.path.join(data_dir, "ai.json")
        self._gui = _Gui()
        self._now: dict = {}             # what the player page said last
        self._activity: list[dict] = []
        self._calls = 0
        self._token, self._port = "", 0
        self._load()
        self.server = aiserver.Server(self._tools(), self._token, access=lambda: self.access,
                                      on_call=self._called, name=NAME, version=__version__, about=ABOUT)
        self._state = "off"
        if self.on:
            self._start()

    # -- the token and the port ---------------------------------------------------------------------------------------
    def _load(self) -> None:
        try:
            with open(self._path, encoding="utf-8") as f:
                d = json.load(f)
            self._token, self._port = unprotect(str(d["token"])), int(d.get("port") or 0)
        except Exception:                # noqa: BLE001 (none yet, or another account's: a new one)
            self._token = ""
        if len(self._token) < 32 or not self._token.isascii():
            self._token = secrets.token_urlsafe(32)
            self._save()

    def _save(self) -> None:
        try:
            tmp = self._path + ".tmp"
            with open(tmp, "w", encoding="utf-8") as f:
                json.dump({"token": protect(self._token), "port": self._port}, f)
            os.replace(tmp, self._path)
        except OSError:
            log.exception("ai: the token could not be saved")

    def _start(self) -> None:
        first = [self._port] if self._port else []
        span = [p for p in range(aiserver.PORT, aiserver.PORT + aiserver.PORT_SPAN) if p not in first]
        port = self.server.start(first + span)
        self._state = "on" if port else "busy"
        if port and port != self._port:
            self._port = port
            self._save()
        log.info("ai: %s", f"listening on 127.0.0.1:{port} (access: {self.access})" if port else "no free port")

    def stop(self) -> None:
        """The app is quitting."""
        self._gui.close()
        self.server.stop()

    # -- for QML ---------------------------------------------------------------------------------------------------------
    def _get_on(self) -> bool:
        return str(self.settings.value("aiOn", "false")).lower() == "true"

    def _set_on(self, on: bool) -> None:
        on = bool(on)
        if on == self._get_on():
            return
        self.settings.setValue("aiOn", "true" if on else "false")
        if on:
            self._start()
        else:
            self.server.stop()
            self._state = "off"
            log.info("ai: off")
        self.changed.emit()

    on = Property(bool, _get_on, _set_on, notify=changed)

    def _get_access(self) -> str:
        v = str(self.settings.value("aiAccess", PLAY))
        return v if v in aiserver.LEVELS else PLAY

    def _set_access(self, v: str) -> None:
        if v in aiserver.LEVELS and v != self._get_access():
            self.settings.setValue("aiAccess", v)
            log.info("ai: access is %s", v)
            self.changed.emit()

    access = Property(str, _get_access, _set_access, notify=changed)

    @Property(str, notify=changed)
    def state(self) -> str:              # off | on | busy (no port was free)
        return self._state

    @Property(str, notify=changed)
    def address(self) -> str:
        return f"http://127.0.0.1:{self.server.port}{aiserver.PATH}" if self.server.port else ""

    @Property("QVariantList", notify=activityChanged)
    def activity(self) -> list:
        return list(self._activity)

    @Property(int, notify=activityChanged)
    def calls(self) -> int:
        return self._calls

    def command(self) -> str:
        return (f'claude mcp add --transport http {NAME} {self.address} '
                f'--header "Authorization: Bearer {self._token}"')

    def config(self) -> str:
        return json.dumps({"mcpServers": {NAME: {"type": "http", "url": self.address,
                                                 "headers": {"Authorization": f"Bearer {self._token}"}}}}, indent=2)

    @Slot(str)
    def copy(self, what: str) -> None:
        """command = the line for Claude Code's terminal, config = the JSON other programs take, address = no token."""
        text = self.command() if what == "command" else self.config() if what == "config" else self.address
        if self.address:
            QGuiApplication.clipboard().setText(text)

    @Slot()
    def newToken(self) -> None:
        """Every assistant that was given the old one is out until it gets the new one."""
        self._token = self.server.token = secrets.token_urlsafe(32)
        self._save()
        log.info("ai: a new token")
        self.changed.emit()

    @Slot(str, str, str, bool, float, float, int, bool, bool, str, str)
    def report(self, title, artist, album, paused, position, duration, volume, can_next, can_prev, state, error) -> None:
        self._now = {"title": title, "artist": artist, "album": album, "paused": bool(paused),
                     "position": round(float(position), 1), "duration": round(float(duration), 1),
                     "volume": int(volume), "next": bool(can_next), "prev": bool(can_prev),
                     "state": state, "error": error}

    @Slot()
    def gone(self) -> None:
        self._now = {}

    def _called(self, name: str, ok: bool) -> None:      # on a server thread
        log.info("ai: %s%s", name, "" if ok else " (refused)")

        def note():
            self._calls += 1
            self._activity.insert(0, {"tool": name, "ok": ok, "at": int(time.time() * 1000)})
            del self._activity[KEPT:]
            self.activityChanged.emit()
        try:
            self._gui.call.emit((note, _Done()))
        except RuntimeError:
            pass

    # -- the tools -------------------------------------------------------------------------------------------------------
    def _tools(self) -> list[Tool]:
        vid = {"id": {**_STR, "description": "a video's id, from `library`"}}
        lst = {"id": {**_STR, "description": "a playlist's id, from `playlists`"}}
        page = {"offset": {**_INT, "description": "rows to skip (an answer's `next`)"}}
        return [
            Tool("library", LOOK, "The videos, series and albums on this PC, newest first: id, title, kind (video / "
                 "series / music), how much is downloaded, how many episodes or tracks. `state` away = its drive is not "
                 "connected. `next` >= 0 = more rows: ask "
                 "again with it as `offset`.", self.t_library, reads=True,
                 args={"query": {**_STR, "description": "only titles that hold these words"},
                       "kind": {"type": "string", "enum": ["video", "series", "music"]}, **page}),
            Tool("video", LOOK, "One video: its episodes or tracks with their `file` number (what `play` and "
                 "`playlist_add` take), title, artist, length in seconds, whether it is watched and how much of it is "
                 "downloaded.", self.t_video, args={**vid, **page}, need=("id",), reads=True),
            Tool("now_playing", LOOK, "What the player plays now: title, position and duration in seconds, paused, "
                 "volume, and the playlist it is in. `state`: playing (the sound runs) / paused / loading (opening it, "
                 "or its first parts are still coming) / buffering (it waits for more of the file) / blocked (it "
                 "can't go on until the owner does something) / error / closed; `why` says more. `playing` is true "
                 "only while it really plays.", self.t_now, reads=True),
            Tool("search_tracks", LOOK, "Finds songs in the whole library by title, artist or album (every word must "
                 "match, any language): id and `file` as `play` and `playlist_add` take them, title, artist, album, "
                 "length. The closest titles come first.", self.t_search, reads=True,
                 args={"query": {**_STR, "description": "words of a song's title, its artist or album"},
                       "offset": page["offset"]}, need=("query",)),
            Tool("playlists", LOOK, "This PC's playlists: id, name, how many items.", self.t_lists, reads=True),
            Tool("playlist", LOOK, "A playlist's items in order: `at` (its place), the video's id, `file`, title, "
                 "artist or show, length.", self.t_list, args={**lst, **page}, need=("id",), reads=True),

            Tool("play", PLAY, "Plays a video in the PC's player, from where it was left. `file` = one episode or "
                 "track (from `video`); without it a series goes on with the episode it was at. "
                 "Answers once it really plays (`state` playing) or, after some seconds, says how far it got and "
                 "`why`, as `now_playing` does.", self.t_play,
                 args={**vid, "file": {**_INT, "description": "an episode's or a track's `file` number"}},
                 need=("id",)),
            Tool("pause", PLAY, "Pauses the player.", lambda v: self._ask(self.pauseAsked)),
            Tool("resume", PLAY, "Plays on after a pause.", lambda v: self._ask(self.playAsked)),
            Tool("seek", PLAY, "Jumps to a second of what plays.", self.t_seek,
                 args={"position": {"type": "number", "description": "seconds from the start"}}, need=("position",)),
            Tool("next", PLAY, "The next item of the playlist, or the next episode or track.",
                 lambda v: self._step(1)),
            Tool("previous", PLAY, "The item, episode or track before.", lambda v: self._step(-1)),
            Tool("set_volume", PLAY, "The player's volume, 0-100.", self.t_volume,
                 args={"volume": {"type": "integer", "minimum": 0, "maximum": VOLUME_MAX}}, need=("volume",)),
            Tool("stop", PLAY, "Closes the player (where it was is kept).", lambda v: self._ask(self.stopAsked)),
            Tool("play_playlist", PLAY, "Plays a playlist. `at` = start from that item; `shuffle` and `repeat` "
                 "(off / all / one) set how every playlist plays from now on. Answers when it plays, as "
                 "`play` does.", self.t_play_list,
                 args={**lst, "at": _INT, "shuffle": _BOOL, "repeat": {"type": "string", "enum": ["off", "all", "one"]}},
                 need=("id",)),
            Tool("playlist_create", PLAY, "Makes a new, empty playlist; answers its id.", self.t_list_new,
                 args={"name": _STR}, need=("name",)),
            Tool("playlist_rename", PLAY, "Names a playlist again.", self.t_list_rename,
                 args={**lst, "name": _STR}, need=("id", "name")),
            Tool("playlist_add", PLAY, "Puts items at the end of a playlist. An item is a video's id and, for one "
                 "episode or track, its `file`; without `file` a series or an album goes in whole, file by file. "
                 "What is in the list already is not added twice.", self.t_list_add,
                 args={**lst, "items": {"type": "array", "maxItems": 100, "items": {
                     "type": "object", "properties": {"id": _STR, "file": _INT}, "required": ["id"]}}},
                 need=("id", "items")),
            Tool("playlist_remove", PLAY, "Takes the item at place `at` out of a playlist (the video itself stays in "
                 "the library).", self.t_list_remove, args={**lst, "at": _INT}, need=("id", "at")),
            Tool("playlist_move", PLAY, "Moves the item at place `from` to place `to`.", self.t_list_move,
                 args={**lst, "from": _INT, "to": _INT}, need=("id", "from", "to")),
            Tool("playlist_delete", PLAY, "Deletes a playlist (its videos stay in the library). Ask the user first.",
                 self.t_list_delete, args=lst, need=("id",)),

            Tool("downloads", MANAGE, "Download and upload speed now (bytes a second), the limits, whether everything "
                 "is paused, peers, and the space used and free.", self.t_downloads, reads=True),
            Tool("pause_downloads", MANAGE, "Pauses or resumes downloading and uploading: of one video (`id`), or "
                 "of everything.", self.t_pause, args={"paused": _BOOL, "id": _STR}, need=("paused",)),
            Tool("set_speed_limits", MANAGE, "The download and upload limits in KB/s, 0 = no limit.", self.t_limits,
                 args={"down": {"type": "integer", "minimum": 0}, "up": {"type": "integer", "minimum": 0}},
                 need=("down", "up")),
            Tool("add_video", MANAGE, "Adds a video to the library by its magnet link and starts downloading it. Only "
                 "a link the user gave you, for content they own or may share.", self.t_add,
                 args={"magnet": _STR}, need=("magnet",), outside=True),
        ]

    # ---- look
    @staticmethod
    def _kind(s: dict) -> str:
        return "music" if s.get("music") else "series" if (s.get("episodes") or 0) > 1 else "video"

    def _row(self, s: dict) -> dict:
        row = {"id": s["id"], "title": s.get("title") or s["name"], "kind": self._kind(s),
               "state": s["state"], "downloaded": round(float(s.get("progress") or 0) * 100)}
        if (s.get("episodes") or 0) > 1:
            row["tracks" if row["kind"] == "music" else "episodes"] = s["episodes"]
        return row

    def t_library(self, v: dict) -> dict:
        words = str(v.get("query") or "").lower().split()
        kind, start = v.get("kind"), _int(v.get("offset", 0), 0, 1 << 30)

        def get():
            rows = [self._row(s) for s in self.lib.snapshot()
                    if all(w in f"{s.get('title', '')} {s['name']}".lower() for w in words)]
            return [r for r in rows if not kind or r["kind"] == kind]
        rows = self._gui(get)
        return {"videos": rows[start:start + PAGE], "total": len(rows),
                "next": start + PAGE if start + PAGE < len(rows) else -1}

    def _known(self, lid) -> str:
        lid = str(lid)
        if lid not in self.lib.lessons:
            raise Refused("not_found", "no video has this id: see `library`")
        return lid

    def t_video(self, v: dict) -> dict:
        start = _int(v.get("offset", 0), 0, 1 << 30)

        def get():
            lid = self._known(v["id"])
            row = self._row(self.lib.status(lid))
            try:
                eps = self.lib.episodes(lid)
            except Exception:            # noqa: BLE001 (a magnet whose details have not come yet)
                eps = []
            files = []
            for e in eps:
                f = {"file": e["index"], "no": e["no"], "title": e.get("title") or e["name"],
                     "length": round(float(e.get("length") or 0)), "downloaded": round(float(e["progress"]) * 100),
                     "watched": bool(e.get("watched")), "position": round(float(e.get("position") or 0))}
                if e.get("artist"):
                    f["artist"] = e["artist"]
                if e.get("current"):
                    f["current"] = True
                files.append(f)
            return row, files
        row, files = self._gui(get)
        row.update(files=files[start:start + PAGE], total=len(files),
                   next=start + PAGE if start + PAGE < len(files) else -1)
        return row

    def t_now(self, v: dict) -> dict:
        def get():
            b = self.backend
            if b.page != "player" or not b.lessonId:
                return {"playing": False, "state": "closed"}
            cur = b.current or {}
            state, why = self._state_now(cur)
            out = {"playing": state == "playing", "state": state, "id": b.lessonId,
                   "title": cur.get("title") or cur.get("name") or "", "kind": self._kind(cur)}
            if why:
                out["why"] = why
            if (cur.get("episodes") or 0) > 1:
                out["file"] = self.lib.current_video(b.lessonId)
            if self._now:
                out.update({k: x for k, x in self._now.items() if x != "" and k not in ("state", "error")})
            q = b.queue
            if q:
                out["playlist"] = {"id": q["id"], "name": q["name"], "at": q["at"], "count": q["count"],
                                   "shuffle": bool(b.queueShuffle), "repeat": b.queueRepeat}
            return out
        return self._gui(get)

    def _state_now(self, cur: dict) -> tuple[str, str]:
        """What the player really does, and why it does not play. On the GUI thread, the player open."""
        phase, state = self.backend.phase, self._now.get("state") or "loading"
        if phase == "error":
            return "error", "the video could not be opened"
        if phase == "ready" and state == "error":
            return "error", "the player can't open this file"          # mpv's own words can hold an address
        waits = phase != "ready" or state == "buffering"                # for parts of the file, not for the player
        if waits and float(cur.get("progress") or 0) < 1:
            if cur.get("state") == "full":
                return "blocked", "the storage limit is reached: this video can't download"
            if self.lib.totals()["paused"] or cur.get("state") == "paused":
                return "blocked", "downloading is paused on this PC"
        if phase == "metadata":
            return "loading", "waiting for the video's details"
        if phase != "ready":
            return "loading", "waiting for the first parts of the file"
        if state == "buffering":
            return state, "waiting for more of the file"
        return state, "opening the file" if state == "loading" else ""

    def _started(self, out: dict) -> dict:
        """After a play command, on the server's thread: waits until it plays, or can't, and says which."""
        t0 = time.monotonic()
        stuck = 0.0                          # since when it is blocked: a paused video is resumed for its viewing
        while True:
            now, t = self.t_now({}), time.monotonic()
            stuck = (stuck or t) if now["state"] == "blocked" else 0.0
            if now["state"] in ("playing", "error", "closed") or (stuck and t - stuck >= 2) or t - t0 >= START_WAIT:
                break
            time.sleep(0.2)
        out.update({k: now[k] for k in ("state", "why", "title", "artist", "file") if k in now})
        return out

    def t_search(self, v: dict) -> dict:
        query, start = " ".join(_plain(v["query"]).split()), _int(v.get("offset", 0), 0, 1 << 30)
        if not query:
            raise ValueError
        words, found = query.split(), []
        albums = self._gui(lambda: [(s["id"], s.get("title") or s["name"]) for s in self.lib.snapshot() if s.get("music")])
        for lid, album in albums:            # one album at a time: the window goes on in between
            try:
                rows = self._gui(lambda lid=lid: self.lib.episodes(lid) if lid in self.lib.lessons else [])
            except Exception:                # noqa: BLE001 (a magnet whose details have not come yet)
                continue
            for e in rows:
                title, artist = e.get("title") or e["name"], e.get("artist") or ""
                name = _plain(title)
                text = _plain(f"{title} {artist} {album} {e.get('album') or ''} {e['name']}")
                if not all(w in text for w in words):
                    continue
                rank = (0 if name == query else 1 if name.startswith(query) else 2 if query in name
                        else 3 if query in _plain(artist) else 4)
                row = {"id": lid, "file": e["index"], "title": title, "artist": artist, "album": album,
                       "length": round(float(e.get("length") or 0)), "downloaded": round(float(e["progress"]) * 100)}
                if len(rows) < 2:
                    del row["file"]          # a song of its own: the id is enough
                found.append((rank, row))
        found.sort(key=lambda f: f[0])
        return {"tracks": [r for _, r in found[start:start + PAGE]], "total": len(found),
                "next": start + PAGE if start + PAGE < len(found) else -1}

    def _lists(self):
        lists = self.backend._lists
        if lists is None:
            raise Refused("failed")
        return lists

    def _pl(self, fn):
        """A playlist command on the GUI thread, its refusals worded."""
        def go():
            try:
                return fn(self._lists())
            except playlists.Refused as e:
                raise Refused(e.code, {"not_found": "no playlist has this id (or no item is at that place)",
                                       "full": "the playlist, or the number of playlists, is at its limit",
                                       "bad_name": "a playlist needs a name"}.get(e.code, "")) from None
        return self._gui(go)

    def t_lists(self, v: dict) -> dict:
        return {"playlists": self._pl(lambda L: [{"id": p["id"], "name": p["name"], "count": p["count"]}
                                                 for p in L.lists(playlists.PC)])}

    def t_list(self, v: dict) -> dict:
        start = _int(v.get("offset", 0), 0, 1 << 30)

        def get(L):
            p = L.get(playlists.PC, str(v["id"]))
            part = p["items"][start:start + PAGE]
            items = []
            for k, r in enumerate(playlists.rows(self.lib, [tuple(i) for i in part])):
                it = {"at": start + k, "id": r["lid"], "title": r["title"], "length": round(r["length"])}
                if r["file"] >= 0:
                    it["file"] = r["file"]
                if r["sub"]:
                    it["by"] = r["sub"]
                if r["gone"]:
                    it["gone"] = True        # its video left the library: it is stepped over
                items.append(it)
            n = len(p["items"])
            return {"id": p["id"], "name": p["name"], "count": n, "items": items,
                    "next": start + PAGE if start + PAGE < n else -1}
        return self._pl(get)

    # ---- play
    def _open(self) -> None:
        if self.backend.page != "player" or not self.backend.lessonId:
            raise Refused("nothing_plays", "the player is closed: `play` a video first")

    def _ask(self, signal, *args) -> dict:
        def go():
            self._open()
            signal.emit(*args)
        self._gui(go)
        return {}

    def _step(self, by: int) -> dict:
        def go():
            self._open()
            if by > 0 and self._now and not self._now["next"]:
                raise Refused("no_more", "nothing comes after this")
            self.stepAsked.emit(by)
            self._now = {}                   # it was about the one before; the player tells again within a second
        self._gui(go)
        return {}

    def t_seek(self, v: dict) -> dict:
        pos = float(v["position"])
        if not 0 <= pos < 1e7:
            raise ValueError
        return self._ask(self.seekAsked, pos)

    def t_volume(self, v: dict) -> dict:
        return self._ask(self.volumeAsked, _int(v["volume"], 0, VOLUME_MAX))

    def t_play(self, v: dict) -> dict:
        file = _int(v["file"], 0, 1 << 20) if "file" in v else -1

        def go():
            b, lid = self.backend, self._known(v["id"])
            was = b.streamUrl
            videos = list(self.lib._videos(lid))
            if file >= 0 and len(videos) >= 2:
                if file not in videos:
                    raise Refused("not_found", "this video has no such file: see `video`")
                here = b.page == "player" and b.lessonId == lid
                if here and self.lib.current_video(lid) != file:
                    self.episodeAsked.emit(file)         # the player page's own way (it keeps where this one was)
                elif not here:
                    self.lib.set_episode(lid, file)
                    b.play(lid)
                else:
                    b.play(lid)
            else:
                b.play(lid)
            if was and b.streamUrl == was:
                self.playAsked.emit()        # it was open already, maybe paused: it plays on
            self._now = {}
            s = self.lib.status(lid)
            return {"title": s.get("title") or s["name"], "downloaded": round(float(s.get("progress") or 0) * 100)}
        return self._started(self._gui(go))

    def t_play_list(self, v: dict) -> dict:
        at = _int(v["at"], 0, playlists.MAX_ITEMS) if "at" in v else -1
        if "repeat" in v and v["repeat"] not in playlists.REPEAT:
            raise ValueError

        def go():
            b = self.backend
            was = b.streamUrl
            if "shuffle" in v:
                b.queueShuffle = bool(v["shuffle"])
            if "repeat" in v:
                b.queueRepeat = v["repeat"]
            try:
                self._lists().get(playlists.PC, str(v["id"]))
            except playlists.Refused:
                raise Refused("not_found", "no playlist has this id: see `playlists`") from None
            if not b.playPlaylist(str(v["id"]), at):
                raise Refused("empty", "nothing in this playlist can play")
            if was and b.streamUrl == was:
                self.playAsked.emit()
            self._now = {}
            q = b.queue
            return {"name": q.get("name", ""), "count": q.get("count", 0), "at": q.get("at", 0)}
        return self._started(self._gui(go))

    def t_list_new(self, v: dict) -> dict:
        return {"id": self._pl(lambda L: L.create(playlists.PC, str(v["name"])))}

    def t_list_rename(self, v: dict) -> dict:
        self._pl(lambda L: L.rename(playlists.PC, str(v["id"]), str(v["name"])))
        return {}

    def t_list_delete(self, v: dict) -> dict:
        self._pl(lambda L: L.delete(playlists.PC, str(v["id"])))
        return {}

    def t_list_add(self, v: dict) -> dict:
        picks = v["items"]
        if not isinstance(picks, list) or not 0 < len(picks) <= 100:
            raise ValueError

        def go(L):
            items = []
            for p in picks:
                lid = self._known(p["id"])
                items += playlists.expand(self.lib, lid, _int(p["file"], 0, 1 << 20) if "file" in p else -2)
            added = L.add(playlists.PC, str(v["id"]), items)
            return {"added": added, "count": len(L.get(playlists.PC, str(v["id"]))["items"])}
        return self._pl(go)

    def t_list_remove(self, v: dict) -> dict:
        self._pl(lambda L: L.remove(playlists.PC, str(v["id"]), _int(v["at"], 0, playlists.MAX_ITEMS)))
        return {}

    def t_list_move(self, v: dict) -> dict:
        self._pl(lambda L: L.move(playlists.PC, str(v["id"]), _int(v["from"], 0, playlists.MAX_ITEMS),
                                  _int(v["to"], 0, playlists.MAX_ITEMS)))
        return {}

    # ---- manage
    def t_downloads(self, v: dict) -> dict:
        def get():
            t = self.lib.totals()
            return {"down": t["down"], "up": t["up"], "peers": t["peers"], "paused": bool(t["paused"]),
                    "downLimit": t["downLimit"], "upLimit": t["upLimit"], "used": t["used"], "free": t["free"],
                    "storageLimit": t["storageLimit"], "full": bool(t["full"])}
        return self._gui(get)

    def t_pause(self, v: dict) -> dict:
        paused = bool(v["paused"])

        def go():
            if "id" in v:
                self.backend.setPaused(self._known(v["id"]), paused)
            else:
                self.backend.setAllPaused(paused)
        self._gui(go)
        return {}

    def t_limits(self, v: dict) -> dict:
        down, up = _int(v["down"], 0, 1 << 21) * 1024, _int(v["up"], 0, 1 << 21) * 1024
        self._gui(lambda: self.backend.setRateLimits(down, up))
        return {}

    def t_add(self, v: dict) -> dict:
        link = str(v["magnet"]).strip()
        if not link.lower().startswith("magnet:") or len(link) > 8192:
            raise Refused("not_magnet", "only a magnet link")

        def go():
            try:
                lesson, new = self.lib.add(link)
            except Exception:            # noqa: BLE001 (SourceError and what libtorrent raises)
                raise Refused("bad_magnet", "this link can't be read") from None
            return {"id": lesson.id, "new": bool(new)}
        return self._gui(go)


class _Done:
    """A Future for `_Gui` when nobody waits for the answer."""

    def set_running_or_notify_cancel(self) -> bool:
        return True

    def set_result(self, _):
        pass

    def set_exception(self, e):
        log.error("ai: %r", e)
