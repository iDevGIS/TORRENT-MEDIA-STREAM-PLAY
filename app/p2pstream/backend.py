"""
Backend: the one QObject the QML talks to. Wraps the engine Library, keeps UI state
(page, player phase, theme, language) and polls libtorrent on a timer.
"""
from __future__ import annotations

import json
import logging
import os
import sys

from PySide6.QtCore import (Property, QObject, QSettings, Qt, QTimer, QUrl, Signal, Slot)
from PySide6.QtGui import QDesktopServices, QGuiApplication

from . import __version__, audio, crossfade, geo, playlists, snapshots, subtitles, video
from .engine import Library, SourceError
from .engine.local import MEDIA_EXT
from .names import pretty_title
from .mpvitem import upscalers_available

log = logging.getLogger("p2pstream")

LANGUAGES = [
    {"code": "th", "name": "ไทย", "short": "TH"},
    {"code": "en", "name": "English", "short": "EN"},
    {"code": "ja", "name": "日本語", "short": "JA"},
    {"code": "ko", "name": "한국어", "short": "KO"},
    {"code": "zh", "name": "简体中文", "short": "简"},
    {"code": "zh_TW", "name": "繁體中文", "short": "繁"},
    {"code": "vi", "name": "Tiếng Việt", "short": "VI"},
    {"code": "id", "name": "Bahasa Indonesia", "short": "ID"},
]
LANG_CODES = [l["code"] for l in LANGUAGES]


class Backend(QObject):
    lessonsChanged = Signal()
    totalsChanged = Signal()
    pageChanged = Signal()
    playerChanged = Signal()
    playerRaised = Signal()          # the video that plays was asked for again: show its player (Main.miniPlayer)
    themeChanged = Signal()
    langChanged = Signal()
    settingsChanged = Signal()
    toast = Signal(str, str)                 # kind (info|error), text key or message
    folderRead = Signal(str, int)            # a media folder was read for the first time: its name, how many videos
    lessonFinished = Signal(str)             # name (tray notification)
    showWindowRequested = Signal()
    quitRequested = Signal()
    playlistsChanged = Signal()      # someone's playlists changed (the page and the menus read them again)
    _listsTouched = Signal()         # a phone's or a browser's did, told from a deck thread: queued to the GUI thread
    queueMoved = Signal(str, str)    # the playlist went on from one video (its id) to another
    queueReplay = Signal()           # the playlist's next item is the file that plays: start it again
    queueChanged = Signal()          # the playlist that plays: another item, shuffle, repeat, or it is over
    _lists = None                    # playlists.Playlists (DeckBridge's store; app.py: use_playlists)
    _queue = None                    # {"id", "name", "items": [(lid, file)], "order": [item index], "pos": place in order}
    _queue_step = False              # play() called by the queue itself: any other play() ends the queue

    def __init__(self, library: Library, settings: QSettings, set_language, parent=None):
        super().__init__(parent)
        self.lib = library
        self.settings = settings
        self._set_language = set_language
        self._lessons: list[dict] = []
        self._lessons_json: tuple = (None, "[]")
        self._totals: dict = {"down": 0, "up": 0, "peers": 0, "paused": False}
        self._page = "library"
        self._lesson_id = ""
        self._phase = "idle"         # idle | metadata | buffering | ready | error
        self._stream_url = ""
        self._segments: list = []
        self._cells: list = []
        self._current: dict = {}
        self._resume_at = 0.0
        self._subs_sent: set[str] = set()
        self._theme = str(settings.value("theme", "system"))
        self._lang = str(settings.value("lang", "")) or self._system_lang()
        if self._lang not in LANG_CODES:
            self._lang = "en"
        self.lib.set_rate_limits(int(settings.value("downLimit", 0)), int(settings.value("upLimit", 0)))
        self.lib.set_peer_limit(int(settings.value("peerLimit", 0)))
        self.lib.set_storage_limit(int(settings.value("storageLimit", 0) or 0))
        hints = QGuiApplication.styleHints()
        hints.colorSchemeChanged.connect(lambda *_: self.themeChanged.emit())

        self._timer = QTimer(self)
        self._timer.setInterval(500)
        self._timer.timeout.connect(self._tick)
        self._timer.start()
        self._tick()

    @staticmethod
    def _system_lang() -> str:
        from PySide6.QtCore import QLocale
        name = QLocale.system().name()                  # zh_TW, zh_HK, zh_MO: Traditional; zh_CN, zh_SG: Simplified
        if name.startswith("zh") and (name[3:] in ("TW", "HK", "MO") or "Hant" in QLocale.system().bcp47Name()):
            return "zh_TW"
        return name.split("_")[0].lower()

    # -- polling ----------------------------------------------------------------
    def _tick(self):
        for kind, lid, detail in self.lib.poll():
            if kind == "finished" and lid in self.lib.lessons:
                self.lessonFinished.emit(pretty_title(self.lib.lessons[lid].name))
            elif kind == "error":
                self.toast.emit("error", detail)
            elif kind == "moved" and not self.lib.moving:
                self.toast.emit("info", "moved")
            elif kind == "folder":
                self.folderRead.emit(os.path.basename(lid.rstrip("\\/")) or lid, int(detail))
            elif kind in ("exported", "export_failed"):
                self._export_done(kind)
        lessons = self.lib.snapshot()
        if lessons != self._lessons:            # nothing moved: the whole library's bindings stay as they are
            self._lessons = lessons
            self.lessonsChanged.emit()
        self._totals = self.lib.totals()
        self.totalsChanged.emit()
        if self._page == "player":
            self._tick_player()

    def _tick_player(self):
        st = self.lib.streamer
        lid = self._lesson_id
        if st is None or lid not in self.lib.lessons:
            return
        changed = False
        if not st.ready:
            if st.has_metadata():
                try:
                    st.setup()
                    self.lib.note_priorities(lid, st.priorities)
                    st.serve()
                    self._phase = "buffering"
                except Exception as e:  # noqa: BLE001 - show any engine failure to the user
                    self._phase = "error"
                    self.toast.emit("error", str(e))
            else:
                self._phase = "metadata"
            changed = True
        elif not self._stream_url and st.head_ready():
            if self._resume_at < 0:
                self._resume_at = self.lib.episode_resume(lid)
            self._stream_url = st.url or ""
            self._phase = "ready"
            changed = True
        self._current = self.lib.status(lid)
        if st.ready:
            self._segments = st.segments()
            self._cells = st.cells(100)
            self._current["rushing"] = st.rush_piece >= 0
        self.playerChanged.emit()

    # -- properties ---------------------------------------------------------------
    @Property(str, constant=True)
    def version(self):
        return __version__

    @property
    def lessons(self) -> list[dict]:
        return self._lessons

    @Property(str, notify=lessonsChanged)
    def lessonsJson(self):
        """The library for QML, which reads it through Lessons.qml only (see there for why it is text)."""
        if self._lessons_json[0] is not self._lessons:
            self._lessons_json = (self._lessons, json.dumps(self._lessons))
        return self._lessons_json[1]

    @Property("QVariantMap", notify=totalsChanged)
    def totals(self):
        return self._totals

    @Property(str, notify=pageChanged)
    def page(self):
        return self._page

    @Property(str, notify=playerChanged)
    def lessonId(self):
        return self._lesson_id

    @Property(str, notify=playerChanged)
    def phase(self):
        return self._phase

    @Property(str, notify=playerChanged)
    def streamUrl(self):
        return self._stream_url

    @Property("QVariantList", notify=playerChanged)
    def segments(self):
        return self._segments

    @Property("QVariantList", notify=playerChanged)
    def cells(self):
        return self._cells

    @Property("QVariantMap", notify=playerChanged)
    def current(self):
        return self._current

    @Property(float, notify=playerChanged)
    def resumeAt(self):
        return self._resume_at

    @Property("QVariantList", constant=True)
    def languages(self):
        return LANGUAGES

    def _get_theme(self):
        return self._theme

    def _set_theme(self, v):
        if v in ("light", "dark", "system") and v != self._theme:
            self._theme = v
            self.settings.setValue("theme", v)
            self.themeChanged.emit()

    theme = Property(str, _get_theme, _set_theme, notify=themeChanged)

    @Property(bool, notify=themeChanged)
    def dark(self):
        if self._theme == "system":
            return QGuiApplication.styleHints().colorScheme() == Qt.ColorScheme.Dark
        return self._theme == "dark"

    def _get_lang(self):
        return self._lang

    def _set_lang(self, v):
        if v in LANG_CODES and v != self._lang:
            self._lang = v
            self.settings.setValue("lang", v)
            self._set_language(v)
            self.langChanged.emit()

    lang = Property(str, _get_lang, _set_lang, notify=langChanged)

    def _get_close_to_tray(self):
        return self.settings.value("closeToTray", True, type=bool)

    def _set_close_to_tray(self, v):
        self.settings.setValue("closeToTray", bool(v))
        self.settingsChanged.emit()

    closeToTray = Property(bool, _get_close_to_tray, _set_close_to_tray, notify=settingsChanged)

    # -- picture quality (applied by MpvVideo, remembered here) ----------------------
    @Property("QVariantList", constant=True)
    def upscalers(self):
        return upscalers_available()

    def _get_upscale(self):
        v = str(self.settings.value("upscale", "standard"))
        return v if v in upscalers_available() else "standard"

    def _set_upscale(self, v):
        self.settings.setValue("upscale", str(v))
        self.settingsChanged.emit()

    upscale = Property(str, _get_upscale, _set_upscale, notify=settingsChanged)

    def _get_smooth(self):
        return self.settings.value("smoothMotion", False, type=bool)

    def _set_smooth(self, v):
        self.settings.setValue("smoothMotion", bool(v))
        self.settingsChanged.emit()

    smoothMotion = Property(bool, _get_smooth, _set_smooth, notify=settingsChanged)

    def _get_on_top(self):
        return self.settings.value("alwaysOnTop", False, type=bool)

    def _set_on_top(self, v):
        self.settings.setValue("alwaysOnTop", bool(v))
        self.settingsChanged.emit()

    # the app's window stays over other windows (Main.applyOnTop); picture in picture is on top whatever this says
    alwaysOnTop = Property(bool, _get_on_top, _set_on_top, notify=settingsChanged)

    def _get_side_folds(self):
        return str(self.settings.value("sideFolds", "[]"))

    def _set_side_folds(self, v):
        self.settings.setValue("sideFolds", str(v)[:200])
        self.settingsChanged.emit()

    # the sidebar's folded groups: a JSON list of their ids (Sidebar.folds)
    sideFolds = Property(str, _get_side_folds, _set_side_folds, notify=settingsChanged)

    def _get_library_view(self):
        v = str(self.settings.value("libraryView", "grid"))
        return v if v in ("grid", "tiles", "list", "details", "tree") else "grid"

    def _set_library_view(self, v):
        self.settings.setValue("libraryView", str(v)[:16])
        self.settingsChanged.emit()

    # how the library shows its videos: grid (cards) | tiles (small pictures) | list | details (a table) | tree
    libraryView = Property(str, _get_library_view, _set_library_view, notify=settingsChanged)

    def _get_library_groups(self):
        return self.settings.value("libraryGroups", False, type=bool)

    def _set_library_groups(self, v):
        self.settings.setValue("libraryGroups", bool(v))
        self.settingsChanged.emit()

    # the library under headings by kind: series, movies, music
    libraryGroups = Property(bool, _get_library_groups, _set_library_groups, notify=settingsChanged)

    @Slot(QObject, bool)
    def keepOnTop(self, window, on):
        """Put `window` over other windows, or back among them. On Windows this asks Windows itself: changing
        Qt's WindowStaysOnTopHint on a shown window made it 1 x 25 px bigger each time (Qt works the frame out
        again), and hiding it first, as PiP does, would blink."""
        if window is None:
            return
        if sys.platform == "win32":
            import ctypes
            from ctypes import wintypes
            swp = ctypes.windll.user32.SetWindowPos
            swp.argtypes = [wintypes.HWND, wintypes.HWND, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int, wintypes.UINT]
            # HWND_TOPMOST -1 / HWND_NOTOPMOST -2; SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE
            swp(int(window.winId()), -1 if on else -2, 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010)
        else:
            window.setFlag(Qt.WindowStaysOnTopHint, bool(on))

    def _get_fit_mode(self):
        v = str(self.settings.value("pictureSize", "fit"))
        return v if v in video.FIT_MODES else "fit"

    def _set_fit_mode(self, v):
        self.settings.setValue("pictureSize", str(v))
        self.settingsChanged.emit()

    # picture size: fit | fill | stretch | original | crop (black bars), MpvVideo.fitMode
    pictureSize = Property(str, _get_fit_mode, _set_fit_mode, notify=settingsChanged)

    VISUALIZERS = ("spectrum", "waveform", "sine", "ring", "terrain")

    def _get_visualizer(self):
        v = str(self.settings.value("visualizer", "spectrum"))
        return v if v in self.VISUALIZERS else "spectrum"

    def _set_visualizer(self, v):
        self.settings.setValue("visualizer", str(v))
        self.settingsChanged.emit()

    # the look of the music visualizer (a file with no picture): spectrum | waveform | sine | ring | terrain
    visualizer = Property(str, _get_visualizer, _set_visualizer, notify=settingsChanged)

    def _get_player_sidebar(self):
        return self.settings.value("playerSidebar", False, type=bool)

    def _set_player_sidebar(self, v):
        self.settings.setValue("playerSidebar", bool(v))
        self.settingsChanged.emit()

    def _get_auto_volume(self):
        v = str(self.settings.value("autoVolume", "off"))
        return v if v in ("off", "even", "night") else "off"

    def _set_auto_volume(self, v):
        self.settings.setValue("autoVolume", str(v))
        self.settingsChanged.emit()

    # Auto volume in the player's Audio menu: off | even | night (audio.leveling_filter)
    autoVolume = Property(str, _get_auto_volume, _set_auto_volume, notify=settingsChanged)

    # -- Effects panel: the equalizer and the picture adjustments (kept for every video until reset) --------------
    def _get_eq_on(self):
        return self.settings.value("eqOn", False, type=bool)

    def _set_eq_on(self, v):
        self.settings.setValue("eqOn", bool(v))
        self.settingsChanged.emit()

    eqOn = Property(bool, _get_eq_on, _set_eq_on, notify=settingsChanged)

    def _get_eq_gains(self):
        raw = str(self.settings.value("eqGains", "") or "")
        return audio.eq_gains(raw.split(",") if raw else [])

    def _set_eq_gains(self, v):
        self.settings.setValue("eqGains", ",".join(f"{g:g}" for g in audio.eq_gains(list(v or []))))
        self.settingsChanged.emit()

    # ten gains in dB (audio.EQ_BANDS); MpvVideo.equalizer gets them while eqOn
    eqGains = Property("QVariantList", _get_eq_gains, _set_eq_gains, notify=settingsChanged)

    def _get_eq_preset(self):
        return audio.eq_preset_of(self._get_eq_gains())

    # the preset the gains match, or "custom"
    eqPreset = Property(str, _get_eq_preset, notify=settingsChanged)

    @Slot(str)
    def setEqPreset(self, name):
        if name in audio.EQ_PRESETS:
            self._set_eq_gains(list(audio.EQ_PRESETS[name]))

    @Slot(result="QVariantList")
    def eqPresetGains(self):
        """{name: gains} as a list of [name, gains], in the panel's order."""
        return [[n, list(g)] for n, g in audio.EQ_PRESETS.items()]

    def _get_sound_space(self):
        return audio.space_id(str(self.settings.value("soundSpace", "") or ""))

    def _set_sound_space(self, v):
        self.settings.setValue("soundSpace", audio.space_id(v))
        self.settingsChanged.emit()

    # the room the sound plays in: "" (off) or an id of audio.SPACES; MpvVideo.soundSpace
    soundSpace = Property(str, _get_sound_space, _set_sound_space, notify=settingsChanged)

    def _get_space_amount(self):
        return audio.space_amount(self.settings.value("soundSpaceAmount", audio.SPACE_AMOUNT))

    def _set_space_amount(self, v):
        self.settings.setValue("soundSpaceAmount", audio.space_amount(v))
        self.settingsChanged.emit()

    # how much of the space, 0-100
    soundSpaceAmount = Property(int, _get_space_amount, _set_space_amount, notify=settingsChanged)

    @Slot(result="QStringList")
    def soundSpaces(self):
        """The spaces' ids, in the panel's order (small to big)."""
        return list(audio.SPACES)

    # -- playlists: this PC's own (owner "pc" in the store phones and browsers keep theirs in) --------------------------
    def use_playlists(self, store) -> None:
        self._lists = store
        store.on_change = lambda owner: self._lists_changed() if owner == playlists.PC else self._listsTouched.emit()
        self._listsTouched.connect(self._lists_changed, Qt.ConnectionType.QueuedConnection)

    def _lists_changed(self) -> None:
        q = self._queue
        if q is not None:                 # the list that plays was edited: play on in its new order
            try:
                p = self._lists.look(playlists.PC, q["id"])
                items = p["items"]
                now = q["items"][q["order"][q["pos"]]]
                if now in items:
                    at = items.index(now)
                    q.update(items=items, order=playlists.play_order(len(items), at, self.queueShuffle),
                             pos=0 if self.queueShuffle else at, name=p["name"])
            except playlists.Refused:     # the list was deleted: what plays goes on, with what it had
                pass
            self.queueChanged.emit()
        self.playlistsChanged.emit()

    def _row_cover(self, r: dict) -> str:
        return r["cover"] or ("" if r["gone"] else self.lib.thumb_url(r["lid"]))

    def _pl_row(self, r: dict) -> dict:
        return {"lid": r["lid"], "file": r["file"], "title": r["title"], "sub": r["sub"], "music": r["music"],
                "ready": r["ready"], "cover": self._row_cover(r), "length": r["length"], "gone": r["gone"]}

    @Slot(result="QVariantList")
    def playlists(self):
        """This PC's playlists, newest first: id, name, count, covers (of its first items, at most 4)."""
        if self._lists is None:
            return []
        return [self._pl_head(p) for p in self._lists.lists(playlists.PC)]

    @Slot(result="QVariantList")
    def sharedPlaylists(self):
        """The phones' and browsers' playlists, to see and play: as `playlists`, with `by` (whose) and `other`."""
        if self._lists is None:
            return []
        return [dict(self._pl_head(p), by=p["by"], other=True) for p in self._lists.others(playlists.PC)]

    def _pl_head(self, p: dict) -> dict:
        firsts = playlists.rows(self.lib, [tuple(i) for i in p["first"]])
        return {"id": p["id"], "name": p["name"], "count": p["count"],
                "covers": [c for c in (self._row_cover(r) for r in firsts) if c]}

    @Slot(str, result="QVariantList")
    def playlistItems(self, pid: str):
        try:
            return [self._pl_row(r) for r in playlists.rows(self.lib, self._lists.look(playlists.PC, pid)["items"])]
        except (playlists.Refused, AttributeError):
            return []

    @Slot(str, result=str)
    def newPlaylist(self, name: str) -> str:
        """The new list's id, or "" (no name, or there are MAX_LISTS already)."""
        try:
            return self._lists.create(playlists.PC, name)
        except (playlists.Refused, AttributeError):
            return ""

    @Slot(str, str)
    def renamePlaylist(self, pid: str, name: str):
        try:
            self._lists.rename(playlists.PC, pid, name)
        except (playlists.Refused, AttributeError):
            pass

    @Slot(str)
    def deletePlaylist(self, pid: str):
        try:
            self._lists.delete(playlists.PC, pid)
        except (playlists.Refused, AttributeError):
            pass

    @Slot(str, str, int, result=int)
    def addToPlaylist(self, pid: str, lid: str, file: int) -> int:
        """Puts a video in a list: file -2 = all of it (a series' episodes, an album's tracks), else that file alone.
        Returns how many went in (0 = it has them already), -1 = the list is full, -2 = it can't be done."""
        try:
            return self._lists.add(playlists.PC, pid, playlists.expand(self.lib, lid, file))
        except playlists.Refused as e:
            return -1 if e.code == "full" else -2
        except AttributeError:
            return -2

    @Slot(str, int)
    def removeFromPlaylist(self, pid: str, at: int):
        try:
            self._lists.remove(playlists.PC, pid, at)
        except (playlists.Refused, AttributeError):
            pass

    @Slot(str, int, int)
    def movePlaylistItem(self, pid: str, src: int, dst: int):
        try:
            self._lists.move(playlists.PC, pid, src, dst)
        except (playlists.Refused, AttributeError):
            pass

    # the playlist that plays: the player asks for the next item when one ends (PlayerPage), and its buttons step
    def _get_queue_shuffle(self) -> bool:
        return str(self.settings.value("queueShuffle", "false")).lower() == "true"

    def _set_queue_shuffle(self, on: bool):
        if bool(on) == self._get_queue_shuffle():
            return
        self.settings.setValue("queueShuffle", "true" if on else "false")
        q = self._queue
        if q is not None:                 # from what plays now: the rest shuffled, or back in the list's order
            at = q["order"][q["pos"]]
            q["order"] = playlists.play_order(len(q["items"]), at, bool(on))
            q["pos"] = 0 if on else at
        self.settingsChanged.emit()
        self.queueChanged.emit()

    queueShuffle = Property(bool, _get_queue_shuffle, _set_queue_shuffle, notify=settingsChanged)

    def _get_queue_repeat(self) -> str:
        v = str(self.settings.value("queueRepeat", "off"))
        return v if v in playlists.REPEAT else "off"

    def _set_queue_repeat(self, v: str):
        if v not in playlists.REPEAT or v == self._get_queue_repeat():
            return
        self.settings.setValue("queueRepeat", v)
        self.settingsChanged.emit()
        self.queueChanged.emit()

    queueRepeat = Property(str, _get_queue_repeat, _set_queue_repeat, notify=settingsChanged)

    @Property("QVariantMap", notify=queueChanged)
    def queue(self):
        """The playlist that plays: id, name, count, at (the item's place in the list), no (how many played so far,
        from 1), next / prev (there is one to step to). Empty when none plays."""
        q = self._queue
        if q is None:
            return {}
        rep = self.queueRepeat
        return {"id": q["id"], "name": q["name"], "count": len(q["items"]), "at": q["order"][q["pos"]],
                "no": q["pos"] + 1, "next": playlists.step(q["order"], q["pos"], 1, rep) >= 0,
                "prev": q["pos"] > 0 or rep == "all", "nextMusic": self._next_is_music(q, rep)}

    def _next_is_music(self, q: dict, rep: str) -> bool:
        """The item after the one that plays is a song (the player crossfades from a song into a song)."""
        to = playlists.step(q["order"], q["pos"], 1, rep)
        if to < 0 or to == q["pos"]:
            return False
        lid = q["items"][q["order"][to]][0]
        return lid in self.lib.lessons and self.lib.is_music(lid)

    def _get_crossfade(self) -> int:
        return crossfade.clean_seconds(self.settings.value("crossfade", crossfade.SECONDS))

    def _set_crossfade(self, v: int):
        v = crossfade.clean_seconds(v)
        if v != self._get_crossfade():
            self.settings.setValue("crossfade", v)
            if v > 0:
                self.settings.setValue("crossfadeLast", v)       # what "on" goes back to (FadeStepper)
            self.settingsChanged.emit()

    # seconds one song of a playlist fades into the next (0 = off, at most crossfade.LONGEST)
    crossfade = Property(int, _get_crossfade, _set_crossfade, notify=settingsChanged)
    crossfadeLast = Property(int, lambda self: crossfade.clean_seconds(self.settings.value("crossfadeLast", crossfade.SECONDS))
                             or crossfade.SECONDS, notify=settingsChanged)

    @Slot(result=str)
    def queueFilePath(self) -> str:
        """The playing file's path when all of it is on this PC ("" = it can't be crossfaded: crossfade.py)."""
        return self.lib.file_on_disk(self._lesson_id) if self._queue is not None and self._lesson_id else ""

    @Slot(result="QVariantList")
    def queueItems(self):
        """The playing list's items in the order they play, each with `at` (its place in the list)."""
        q = self._queue
        if q is None:
            return []
        rows = [self._pl_row(r) for r in playlists.rows(self.lib, q["items"])]
        return [dict(rows[i], at=i) for i in q["order"]]

    def _end_queue(self) -> None:
        if self._queue is not None:
            self._queue = None
            self.queueChanged.emit()

    def _queue_play(self, pos: int, by: int = 1) -> bool:
        """Plays the item at place `pos` of the order; one that can't play (its video left the library) is stepped
        over in the direction `by`. False = nothing there to play."""
        q = self._queue
        while 0 <= pos < len(q["order"]):
            lid, file = q["items"][q["order"][pos]]
            videos = self.lib._videos(lid) if lid in self.lib.lessons else None
            if videos is None or (file >= 0 and len(videos) >= 2 and file not in videos):
                pos += by
                continue
            q["pos"] = pos
            playing = lid == self._lesson_id and self._page == "player"
            one = file < 0 or len(videos) < 2
            if playing and self._stream_url and (one or self.lib.current_video(lid) == file):
                self.queueChanged.emit()
                self.queueReplay.emit()       # the same file again (a list of one, the same song twice): from its start
                return True
            was = self._lesson_id if self._page == "player" else ""
            self._queue_step = True
            try:
                if not one:
                    self.lib.set_episode(lid, file)
                    if playing:
                        self._stream_url = ""
                self.play(lid)
            finally:
                self._queue_step = False
            self.queueChanged.emit()
            if was and was != lid:
                self.queueMoved.emit(was, lid)     # a live room on the video before goes along (deckbridge.liveMove)
            return True
        return False

    @Slot(str, int, result=bool)
    def playPlaylist(self, pid: str, at: int) -> bool:
        """Plays a list from its item `at` (-1 = from the top, or anywhere when shuffle is on)."""
        try:
            p = self._lists.look(playlists.PC, pid)
        except (playlists.Refused, AttributeError):
            return False
        items = p["items"]
        if not items:
            return False
        shuffle = self.queueShuffle
        if at < 0:
            import random
            at = random.randrange(len(items)) if shuffle else 0
        at = max(0, min(len(items) - 1, at))
        self._queue = {"id": p["id"], "name": p["name"], "items": items,
                       "order": playlists.play_order(len(items), at, shuffle), "pos": 0}
        if not self._queue_play(0 if shuffle else at):
            self._end_queue()
            return False
        return True

    @Slot(int, float, float, result=bool)
    def queueStep(self, by: int, position: float = 0.0, duration: float = 0.0) -> bool:
        """Next (+1) or previous (-1) of the playing list. False = there is none (the list is over).
        position/duration: where the item that plays was left."""
        q = self._queue
        if q is None:
            return False
        if duration > 0:
            self.savePosition(position, duration)
        to = playlists.step(q["order"], q["pos"], 1 if by > 0 else -1, self.queueRepeat)
        return to >= 0 and self._queue_play(to, 1 if by > 0 else -1)

    @Slot(int, result=bool)
    def queueJump(self, at: int) -> bool:
        """Plays the list's item `at` (a row picked in the queue panel)."""
        q = self._queue
        if q is None or at not in q["order"]:
            return False
        return self._queue_play(q["order"].index(at))

    @Slot()
    def queueStop(self):
        """Forget the playlist; what plays goes on."""
        self._end_queue()

    def _get_pic_adjust(self):
        raw = str(self.settings.value("pictureAdjust", "") or "")
        vals = []
        for x in (raw.split(",") if raw else []):
            try:
                vals.append(max(-100, min(100, int(float(x)))))
            except ValueError:
                vals.append(0)
        return (vals + [0] * 5)[:5]

    def _set_pic_adjust(self, v):
        vals = [max(-100, min(100, int(round(float(x))))) for x in (list(v or []) + [0] * 5)[:5]]
        self.settings.setValue("pictureAdjust", ",".join(str(x) for x in vals))
        self.settingsChanged.emit()

    # brightness, contrast, saturation, gamma, hue (-100..100); MpvVideo.imageAdjust
    pictureAdjust = Property("QVariantList", _get_pic_adjust, _set_pic_adjust, notify=settingsChanged)

    # -- how subtitles look (SubtitleStylePanel.qml, subtitles.py): the style in use and the user's own presets --------
    def _get_sub_style(self):
        return subtitles.clean(str(self.settings.value("subStyle", "") or ""))

    def _set_sub_style(self, v):
        self.settings.setValue("subStyle", json.dumps(subtitles.clean(dict(v) if v else {})))
        self.settingsChanged.emit()

    subStyle = Property("QVariantMap", _get_sub_style, _set_sub_style, notify=settingsChanged)

    def _get_sub_presets(self):
        return subtitles.clean_presets(str(self.settings.value("subPresets", "") or ""))

    # the user's own: [{name, style}]
    subPresets = Property("QVariantList", _get_sub_presets, notify=settingsChanged)

    @Slot(result="QVariantList")
    def subBuiltinPresets(self):
        """[[id, style]] in the panel's order (the names are translated in QML)."""
        return [[pid, subtitles.preset(pid)] for pid, _ in subtitles.PRESETS]

    @Slot(str)
    def saveSubPreset(self, name):
        """Keep the style in use under a name (the same name replaces it)."""
        name = (name or "").strip()
        if name:
            self.settings.setValue("subPresets", json.dumps(subtitles.clean_presets(
                self._get_sub_presets() + [{"name": name, "style": self._get_sub_style()}])))
            self.settingsChanged.emit()

    @Slot(str)
    def deleteSubPreset(self, name):
        self.settings.setValue("subPresets", json.dumps([p for p in self._get_sub_presets() if p["name"] != name]))
        self.settingsChanged.emit()

    def _get_audio_device(self):
        return str(self.settings.value("audioDevice", "auto") or "auto")

    def _set_audio_device(self, v):
        self.settings.setValue("audioDevice", str(v or "auto"))
        self.settingsChanged.emit()

    # Sound output in the player's Audio menu: "auto" (the system default) or an mpv audio-device id such as
    # "wasapi/{guid}". Kept while that device is unplugged; MpvVideo plays through the default meanwhile.
    audioDevice = Property(str, _get_audio_device, _set_audio_device, notify=settingsChanged)

    # HDR / RTX mode (the Picture menu): mpv draws in a window of its own, so HDR10 reaches an HDR screen,
    # and the RTX Video options (NVIDIA RTX only) work. See mpvitem.MpvVideo.nativeOutput.
    def _flag(name):
        def get(self):
            return self.settings.value(name, False, type=bool)

        def put(self, v):
            self.settings.setValue(name, bool(v))
            self.settingsChanged.emit()
        return get, put

    hdrOutput = Property(bool, *_flag("hdrOutput"), notify=settingsChanged)
    rtxUpscale = Property(bool, *_flag("rtxUpscale"), notify=settingsChanged)
    rtxHdr = Property(bool, *_flag("rtxHdr"), notify=settingsChanged)
    del _flag

    # the library's sidebar next to the player (the button left of "My videos")
    playerSidebar = Property(bool, _get_player_sidebar, _set_player_sidebar, notify=settingsChanged)

    @Property(str, notify=settingsChanged)
    def downloadDir(self):
        return os.path.normpath(self.lib.download_dir)

    @Slot(result=str)
    def filmStrip(self):
        """Where the seek bar gets its small pictures of the video that plays ("" = none: music, not all here)."""
        from . import filmstrip
        return filmstrip.source(self.lib, self._lesson_id)

    @Slot(str, float, result=str)
    def snapshotPath(self, title, seconds):
        """Where the player saves a snapshot (Shift+S): Pictures/P2P Stream Play/<title> 00-12-34.png."""
        try:
            return snapshots.file_path(title, seconds)
        except OSError as e:
            log.warning("snapshot folder: %s", e)
            return ""

    # -- storage: drive, folder and space limit ---------------------------------------
    @Slot(result="QVariantList")
    def drives(self):
        """Drives a video folder can go on: name, root, free and total bytes."""
        from PySide6.QtCore import QStorageInfo
        out = []
        for v in QStorageInfo.mountedVolumes():
            if not (v.isValid() and v.isReady()) or v.isReadOnly() or v.bytesTotal() <= 0:
                continue
            root = os.path.normpath(v.rootPath())
            out.append({"root": root, "name": v.displayName() if v.displayName() != v.rootPath() else "",
                        "free": int(v.bytesAvailable()), "total": int(v.bytesTotal())})
        return sorted(out, key=lambda d: d["root"].lower())

    @Slot(str, result=str)
    def folderOnDrive(self, root: str) -> str:
        """Suggested video folder on a drive: the current one if it is there, the default on the system
        drive, else <drive>/P2P Stream Play."""
        from . import APP_NAME
        from PySide6.QtCore import QStandardPaths
        def drive(p):
            return os.path.splitdrive(os.path.abspath(p))[0].lower() or "/"
        if drive(self.lib.download_dir) == drive(root):
            return os.path.normpath(self.lib.download_dir)
        videos = QStandardPaths.writableLocation(QStandardPaths.MoviesLocation)
        if videos and drive(videos) == drive(root):
            return os.path.normpath(os.path.join(videos, APP_NAME))
        return os.path.normpath(os.path.join(root, APP_NAME))

    @Slot(str, result="QVariantMap")
    def folderInfo(self, path: str):
        """Free space on the drive of `path` (which may not exist yet) and how much the library keeps in
        the current folder (what a move would carry)."""
        from .engine.library import free_space
        probe = os.path.abspath(path or ".")
        while probe and not os.path.exists(probe) and os.path.dirname(probe) != probe:
            probe = os.path.dirname(probe)
        here = os.path.normcase(os.path.abspath(self.lib.download_dir))
        to_move = sum(int(h.status().total_done) for lid, h in self.lib.handles.items()
                      if h.is_valid() and os.path.normcase(os.path.abspath(self.lib.lessons[lid].save_path)) == here)
        return {"free": free_space(probe) if probe else -1, "toMove": to_move,
                "same": os.path.normcase(os.path.abspath(path or "")) == here}

    @Slot(str, bool, float, result=str)
    def setStorage(self, path: str, move: bool, limit: float) -> str:
        """Save the video folder and the space limit (bytes, 0 = no limit). Returns an error code or ''."""
        path = (path or "").strip().strip('"')
        if path.startswith("file:"):
            path = QUrl(path).toLocalFile()
        if not path or not os.path.isabs(path):
            return "bad_path"
        if os.path.normcase(os.path.abspath(path)) != os.path.normcase(os.path.abspath(self.lib.download_dir)):
            try:
                self.lib.set_download_dir(path, move)
            except OSError:
                return "not_writable"
            self.settings.setValue("downloadDir", os.path.normpath(path))
        self.settings.setValue("storageLimit", int(limit))
        self.lib.set_storage_limit(int(limit))
        self.settingsChanged.emit()
        self._tick()
        return ""

    # -- opening lessons -----------------------------------------------------------
    @Slot(str, result=str)
    def openSource(self, text: str) -> str:
        """Add a magnet / .torrent, or a video, song or folder on this PC, and start watching (a folder is only
        added). Returns an error code or ''."""
        src = text.strip()
        if src.startswith("file:"):
            src = QUrl(src).toLocalFile()
        path = src.strip('"')
        try:
            if os.path.isabs(path) and os.path.isdir(path):
                return self.lib.add_folder(path)
            if os.path.isabs(path) and path.lower().endswith(MEDIA_EXT):
                lesson, _new = self.lib.add_file(path)
            else:
                lesson, _new = self.lib.add(src)
        except SourceError as e:
            return e.code
        except Exception:  # noqa: BLE001
            return "bad_torrent"
        self.play(lesson.id)
        return ""

    @Slot("QVariantList", result=str)
    def addFiles(self, urls) -> str:
        """Videos, songs and folders on this PC into the library (no torrent), without opening the player. Returns
        the last error code or ''."""
        err = ""
        for u in urls:
            u = u.toString() if isinstance(u, QUrl) else str(u)
            path = QUrl(u).toLocalFile() if u.startswith("file:") else u
            try:
                if os.path.isdir(path):
                    err = self.lib.add_folder(path) or err
                else:
                    self.lib.add_file(path)
            except SourceError as e:
                err = e.code
        self._tick()
        return err

    @Property(str, constant=True)
    def mediaPatterns(self):
        """For the file dialog: "*.mp4 *.mkv ..."."""
        return " ".join("*" + e for e in MEDIA_EXT)

    @Slot(result="QVariantList")
    def mediaFolders(self):
        """The media folders the library follows: path, name, count, state ("", looking, away)."""
        return self.lib.media_folders()

    @Slot(str)
    def removeMediaFolder(self, path: str):
        self.lib.remove_folder(path)
        self._tick()

    @Slot()
    def lookAgain(self):
        """Look through the media folders now (a button; it happens every two minutes by itself)."""
        self.lib.rescan()

    @Slot(result=str)
    def clipboardText(self) -> str:
        return QGuiApplication.clipboard().text() or ""

    @Slot(str)
    def play(self, lid: str):
        if lid not in self.lib.lessons:
            return
        if lid == self._lesson_id and self._page == "player" and self._stream_url:
            self.playerRaised.emit()      # it plays already (the mini player): don't start its stream again
            return
        if self._queue is not None and not self._queue_step:
            self._end_queue()             # a video picked by hand: the playlist is over
        st = self.lib.start_stream(lid)
        lesson = self.lib.lessons[lid]
        self._lesson_id = lid
        self._stream_url = st.url if st.ready and st.head_ready() else ""
        self._phase = "ready" if self._stream_url else "metadata"
        self._resume_at = self.lib.episode_resume(lid) if st.ready else -1.0   # -1: decide once set up
        self._segments, self._cells = [], []
        self._current = self.lib.status(lid)
        self._page = "player"
        self.pageChanged.emit()
        self.playerChanged.emit()
        self._tick_player()

    @Slot(str, int, float, float)
    def playEpisode(self, lid: str, index: int, position: float = 0.0, duration: float = 0.0):
        """Switch to another episode of a series. position/duration: where the current one was left."""
        if lid not in self.lib.lessons:
            return
        if lid == self._lesson_id and duration > 0:
            self.savePosition(position, duration)
        if self._queue is not None and not self._queue_step:
            self._end_queue()             # another episode or track picked by hand: the playlist is over
        if self.lib.set_episode(lid, index):
            self._stream_url = ""
            self.play(lid)

    @Slot(str, result="QVariantList")
    def episodes(self, lid: str):
        return self.lib.episodes(lid) if lid in self.lib.lessons else []

    @Slot(float, float)
    def savePosition(self, position: float, duration: float):
        if self._lesson_id:
            self.lib.set_position(self._lesson_id, position, duration)

    @Slot(QObject, bool)
    def captureThumb(self, video, replace: bool):
        """Save the player's current frame as the card thumbnail of the playing video.
        replace=False keeps an existing one (the first grab); True updates it (when leaving the player).
        A series' episode also keeps the first grab as its own picture (the Episodes panel), never replaced: a frame
        from where you stopped would give the story away."""
        lid = self._lesson_id
        if not lid or video is None:
            return
        path = self.lib.thumb_path(lid)
        card = path if replace or not os.path.exists(path) else ""
        ep = ""
        if not replace and len(self.lib._videos(lid)) > 1 and not self.lib.is_music(lid):
            ep = self.lib.episode_thumb_path(lid, self.lib.current_video(lid))
            ep = "" if os.path.exists(ep) else ep
        if card or ep:
            video.thumbnail(card or ep, ep if card else "")      # saved on a worker thread (thumb_url's time reloads it)

    @Slot(float, float)
    def leavePlayer(self, position: float, duration: float):
        self.savePosition(position, duration)
        self._end_queue()
        self.lib.stop_stream()
        self.lib.save_index()
        self._lesson_id = ""
        self._stream_url = ""
        self._phase = "idle"
        self._page = "library"
        self.pageChanged.emit()
        self.playerChanged.emit()

    @Slot(result="QVariantList")
    def subtitleFiles(self):
        st = self.lib.streamer
        return st.subtitle_paths() if st is not None else []

    # -- lesson actions ------------------------------------------------------------
    @Slot(str, bool)
    def setPaused(self, lid: str, paused: bool):
        self.lib.set_paused(lid, paused)
        self._tick()

    @Slot(str, bool)
    def remove(self, lid: str, delete_files: bool):
        self.lib.remove(lid, delete_files)
        self._tick()

    # -- lesson details: files and speed limits ---------------------------------------
    @Slot(str, result="QVariantList")
    def lessonFiles(self, lid: str):
        return self.lib.files(lid) if lid in self.lib.lessons else []

    @Slot(str, int, bool)
    def setFileWanted(self, lid: str, index: int, wanted: bool):
        self.lib.set_file_wanted(lid, index, wanted)
        self._tick()

    @Slot(int, int)
    def setRateLimits(self, down: int, up: int):
        """Bytes per second, 0 = no limit. Remembered across restarts."""
        self.settings.setValue("downLimit", int(down))
        self.settings.setValue("upLimit", int(up))
        self.lib.set_rate_limits(down, up)
        self._tick()

    @Slot(str, int, int)
    def setVideoLimits(self, lid: str, down: int, up: int):
        """One video's own speed limits, bytes/s; 0 = the limits for all videos. Kept in library.json."""
        self.lib.set_lesson_limits(lid, down, up)
        self._tick()

    @Slot(int)
    def setPeerLimit(self, peers: int):
        """The most peers at once over every video; 0 = the standard number. Remembered across restarts."""
        self.settings.setValue("peerLimit", max(0, int(peers)))
        self.lib.set_peer_limit(peers)
        self._tick()

    @Slot(str, int)
    def setVideoPeerLimit(self, lid: str, peers: int):
        """One video's own number of peers; 0 = only the number for all videos. Kept in library.json."""
        self.lib.set_lesson_peer_limit(lid, peers)
        self._tick()

    @Slot(str, result="QVariantList")
    def peers(self, lid: str):
        """Connected peers grouped by video ("" = every video with peers); see Library.peers."""
        return self.lib.peers(lid)

    @Slot(result=str)
    def worldMap(self):
        """The World view's map (shapes, places, country names in the app's language) as JSON: see geo.world."""
        return geo.world(self._lang)

    @Slot(result=str)
    def countryNames(self):
        """Country names in the app's language as JSON {code: name} (see geo.names)."""
        return geo.names(self._lang)

    @Slot(int, result=str)
    def worldDots(self, level: int):
        """The World view's land dots, smaller for a deeper zoom level (see geo.dot_size), as JSON."""
        return geo.world_dots(level)

    @Slot(result=str)
    def homeCountry(self):
        """Our country, from our public address as libtorrent heard it ("" until then). Looked up here, not online."""
        return geo.country(self.lib.external_ip) if self.lib.external_ip else ""

    @Slot(str, result="QVariantList")
    def trackers(self, lid: str):
        """Each video's trackers ("" = every video that has any), secrets in their URLs hidden; see Library.trackers."""
        return self.lib.trackers(lid)

    @Slot(str, result="QVariantList")
    def webSeeds(self, lid: str):
        return self.lib.web_seeds(lid)

    @Slot(str, str, result=str)
    def addWebSeed(self, lid: str, url: str):
        """Add a web seed URL to a video. Returns "" or an error code: bad_url, exists."""
        err = self.lib.add_web_seed(lid, url)
        self._tick()
        return err

    @Slot(str, str, result=str)
    def setTorrentUrl(self, lid: str, url: str):
        """Where the video's .torrent file is on the web ("" = none). Returns "" or bad_url."""
        err = self.lib.set_torrent_url(lid, url)
        self._tick()
        return err

    @Slot(str)
    def checkTorrentUrl(self, lid: str):
        self.lib.check_torrent_url(lid)

    @Slot(str, result="QVariantMap")
    def torrentCheck(self, lid: str):
        return self.lib.torrent_check(lid)

    @Slot(str, str)
    def exportTorrent(self, lid: str, file_url: str):
        """Save the video's .torrent file (with its web seeds) where the user picked (a file: URL)."""
        path = QUrl(file_url).toLocalFile() or file_url
        ev = self.lib.export_torrent(lid, path)
        if ev is not None:                      # else poll() reports it once libtorrent has the resume data
            self._export_done(ev[0])

    def _export_done(self, kind: str):
        self.toast.emit("info" if kind == "exported" else "error", kind)

    @Slot(str, str)
    def checkWebSeed(self, lid: str, url: str):
        """Check a web seed again (on a worker thread); webSeeds() shows the answer."""
        self.lib.check_web_seed(lid, url)

    @Slot(str, str)
    def removeWebSeed(self, lid: str, url: str):
        self.lib.remove_web_seed(lid, url)
        self._tick()

    @Slot(str)
    def openFolder(self, lid: str):
        if lid in self.lib.lessons:
            QDesktopServices.openUrl(QUrl.fromLocalFile(self.lib.folder_of(lid)))

    @Slot(str)
    def copyLink(self, lid: str):
        link = self.lib.magnet_link(lid)     # with its web seeds (ws=), so viewers get them too
        if link:
            QGuiApplication.clipboard().setText(link)
            self.toast.emit("info", "copied")

    @Property(bool, notify=totalsChanged)
    def allPaused(self):
        return self.lib.all_paused

    @Slot(bool)
    def setAllPaused(self, paused: bool):
        self.lib.set_all_paused(paused)
        self._tick()

    @Slot()
    def openDownloads(self):
        QDesktopServices.openUrl(QUrl.fromLocalFile(self.lib.download_dir))

    @Slot()
    def requestQuit(self):
        self.quitRequested.emit()

    @Slot()
    def requestShow(self):
        self.showWindowRequested.emit()
