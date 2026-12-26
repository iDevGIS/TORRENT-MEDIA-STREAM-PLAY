"""
The user's own files in the library, with no torrent: a video or song picked by hand, or a whole folder of them.

They are played from where they are: nothing is copied, nothing is shared with peers, and the app never deletes them.

- `scan(root)` reads a media folder and says which videos, series and albums are in it (`Item`).
- `LocalHandle` stands where a torrent's handle does in `Library.handles`: it answers the questions the library asks
  about files (`torrent_file().layout()`, `file_progress()`, ...) for files that are all here, so episodes, tags,
  playlists, phones and the live room work as they do for a finished torrent.
- `LocalStreamer` is the Streamer for them: the same servers and addresses, read straight from the file.

No Qt here, and no libtorrent call: `scan` runs on a worker thread (a network drive can take its time).
"""
from __future__ import annotations

import hashlib
import mimetypes
import os
import re
import stat
from dataclasses import dataclass, field

from ..names import pretty_title
from .streamer import _SAMPLE, AUDIO_EXT, CHUNK, SUB_EXT, VIDEO_EXT, Streamer, _natural

IMAGE_EXT = (".jpg", ".jpeg", ".png", ".webp")
POSTERS = ("poster", "folder", "cover", "movie", "show")
MEDIA_EXT = VIDEO_EXT + AUDIO_EXT
MAX_DEPTH = 8                  # folders inside folders
MAX_ITEMS = 5000               # videos, series and albums from one folder
SMALLEST = 64 * 1024           # a video under this isn't one (".ts" is also a program's source file)

# a folder that is a part of the one it is in: a season, a disc
_PART = re.compile(r"(?i)^(season|series|s|disc|disk|cd|dvd|vol(ume)?|part|ซีซั่น|ซีซัน|ภาค|แผ่น)[\s._-]*\d{1,3}\b|^specials?$")
_EXTRA = re.compile(r"(?i)^(samples?|trailers?|extras?|featurettes?|behind the scenes|deleted scenes|bonus)$")
_SYSTEM = {"$recycle.bin", "system volume information", "@eadir", "#recycle", "lost+found"}
# "Show Ep 3", "Show - 03", "ตอนที่ 3 ..."; and a name that only starts with its number: "01 Intro"
_NUMBERED = re.compile(r"(?i)^(?P<show>.*?)(?:\b(?:episode|ep|e|part|lesson|chapter)|ตอนที่|ตอน|บทที่|บท|\s-|#)[\s._-]*(?P<no>\d{1,4})(?!\d|p\b)")
_LEADING = re.compile(r"^(?P<no>\d{1,3})(?:[\s._)\]-]|$)")
_GENERIC = re.compile(r"(?i)^(movie|video|film|main|title|index|\d+)$")
_YEARED = re.compile(r"\((?:19|20)\d\d\)")


def item_id(key: str) -> str:
    """The id of a local video: 40 hex digits like a torrent's, made from its place on this PC, so the same file
    found again is the same video."""
    return hashlib.sha1(("tmsp-local:" + os.path.normcase(os.path.abspath(key))).encode("utf-8", "surrogatepass")).hexdigest()


@dataclass
class Item:
    """One thing for the library: a film, a series, an album. `files` are (path under `base`, size)."""
    key: str
    name: str
    base: str
    files: list = field(default_factory=list)
    poster: str = ""
    added: float = 0.0          # when its newest file came to this PC

    @property
    def id(self) -> str:
        return item_id(self.key)


@dataclass
class _Dir:
    path: str
    videos: list = field(default_factory=list)      # (name, size, time)
    audio: list = field(default_factory=list)
    subs: list = field(default_factory=list)
    images: list = field(default_factory=list)
    dirs: list = field(default_factory=list)

    @property
    def name(self) -> str:
        return os.path.basename(self.path.rstrip("\\/")) or self.path

    def has_media(self) -> bool:
        return bool(self.videos or self.audio) or any(d.has_media() for d in self.dirs)

    def walk(self):
        yield self
        for d in self.dirs:
            yield from d.walk()


class _Scan:
    def __init__(self, skip):
        self.skip = skip
        self.whole = True           # False: some folder could not be read, so a file not seen may still be there

    def read(self, path: str, depth: int = 0) -> _Dir:
        d = _Dir(path)
        try:
            with os.scandir(path) as it:
                entries = list(it)
        except OSError:
            self.whole = False
            return d
        for e in entries:
            low = e.name.lower()
            if low.startswith(".") or low in _SYSTEM:
                continue
            try:
                if e.is_symlink() or e.is_junction():       # it may lead back up
                    continue
                if e.is_dir():
                    if depth < MAX_DEPTH:
                        d.dirs.append(self.read(e.path, depth + 1))
                    continue
                ext = os.path.splitext(low)[1]
                kind = (d.videos if ext in VIDEO_EXT else d.audio if ext in AUDIO_EXT else d.subs if ext in SUB_EXT
                        else d.images if ext in IMAGE_EXT else None)
                if kind is None or os.path.normcase(e.path) in self.skip:
                    continue
                st = e.stat()
                if st.st_size <= 0 or (kind is d.videos and st.st_size < SMALLEST) \
                        or getattr(st, "st_file_attributes", 0) & getattr(stat, "FILE_ATTRIBUTE_HIDDEN", 0):
                    continue
                kind.append((e.name, st.st_size, st.st_ctime))
            except OSError:
                self.whole = False
        for kind in (d.videos, d.audio, d.subs, d.images):
            kind.sort(key=lambda f: _natural(f[0]))
        d.dirs.sort(key=lambda x: _natural(x.name))
        return d


def _stem(name: str) -> str:
    return os.path.splitext(name)[0]


def _poster(d: _Dir, stem: str = "", folder: bool = True) -> str:
    """The picture the user keeps beside a video: "<its name>.jpg" or "-poster.jpg", else the folder's poster.jpg."""
    names = {_stem(n).lower(): n for n, _, _ in d.images}
    want = [stem.lower(), stem.lower() + "-poster"] if stem else []
    for w in want + (list(POSTERS) if folder else []):
        if w in names:
            return os.path.join(d.path, names[w])
    return ""


def _shows(videos: list) -> tuple[dict, list]:
    """(show -> its episodes, the videos that are no episode). A show has two episodes or more."""
    groups: dict[tuple, list] = {}
    for f in videos:
        stem = _stem(f[0])
        show, _, ep = pretty_title(f[0]).rpartition(" · ")
        m = None if show else _NUMBERED.match(stem)
        if show and re.match(r"(?i)^s\d|^\d+x\d", ep):
            key = ("show", show)
        elif m:
            key = ("show", re.sub(r"[\s._-]+", " ", m["show"]).strip(" -–([#"))
        elif _LEADING.match(stem):
            key = ("lead", "")
        else:
            continue
        groups.setdefault((key[0], key[1].lower()), []).append((f, key[1]))
    out, used = {}, set()
    for (kind, _), eps in groups.items():
        if len(eps) < 2:
            continue
        # names that only start with a number: a course is 01, 02, 03; "12 Angry Men" and "21 Jump Street" are films
        if kind == "lead" and min(int(_LEADING.match(f[0])["no"]) for f, _ in eps) > 1:
            continue
        show = eps[0][1]
        name = show if show not in out else show + " "
        out[name] = [f for f, _ in eps]
        used.update(f[0] for f, _ in eps)
    return out, [f for f in videos if f[0] not in used]


def _item(key: str, name: str, d: _Dir, files: list, poster: str = "") -> Item:
    """`files`: (folder, (name, size, time)); their paths are kept under `d`."""
    rel = [(os.path.relpath(os.path.join(at.path, f[0]), d.path), f[1]) for at, f in files]
    return Item(key, name, d.path, rel, poster, max((f[2] for _, f in files), default=0.0))


def _single(d: _Dir, f: tuple, top: bool, alone: bool) -> Item:
    stem = _stem(f[0])
    name = f[0]
    if alone and not top and (_GENERIC.match(stem) or
                              (_YEARED.search(pretty_title(d.name + ".mkv")) and not _YEARED.search(pretty_title(f[0])))):
        name = d.name               # "Avatar (2009)/movie.mkv": the folder says more than the file
    subs = [(at, s) for at in ([d] if top else [d, *(x for x in d.dirs if not x.has_media())]) for s in at.subs
            if (alone and not top) or _stem(s[0]).lower().startswith(stem.lower())]
    return _item(os.path.join(d.path, f[0]), name, d, [(d, f), *subs], _poster(d, stem, folder=alone and not top))


def _loose(d: _Dir, top: bool) -> list[Item]:
    """The videos and songs right in a folder. `top`: the folder the user added, where films lie side by side."""
    out = []
    videos = [f for f in d.videos if not _SAMPLE.search(f[0])] or d.videos
    subs = [(at, s) for at in [d, *(x for x in d.dirs if not x.has_media())] for s in at.subs]
    shows, rest = _shows(videos)
    whole = len(shows) == 1 and not rest
    for show, eps in shows.items():
        stems = tuple(_stem(f[0]).lower() for f in eps)
        its = subs if whole and not top else [x for x in subs if x[1][0].lower().startswith(stems)]
        name = show.strip() or d.name
        out.append(_item(os.path.join(d.path, "|" + show.lower()), name, d, [(d, f) for f in eps] + its,
                         _poster(d, folder=whole)))
    if len(rest) >= 2 and not top and sum(bool(_YEARED.search(pretty_title(f[0]))) for f in rest) < 2:
        out.append(_item(os.path.join(d.path, "|"), d.name, d, [(d, f) for f in rest] + subs, _poster(d)))   # a course
    else:
        out += [_single(d, f, top, alone=len(rest) == 1 and not shows) for f in rest]
    if d.audio and (top or not d.videos):
        if len(d.audio) == 1:
            f = d.audio[0]
            out.append(_item(os.path.join(d.path, f[0]), f[0], d, [(d, f), *((d, i) for i in d.images)], _poster(d, _stem(f[0]))))
        else:
            out.append(_item(os.path.join(d.path, "|music"), d.name, d,
                             [(d, f) for f in d.audio] + [(d, i) for i in d.images], _poster(d)))
    return out


def _items(d: _Dir, top: bool) -> list[Item]:
    kids = [c for c in d.dirs if c.has_media()]
    parts = [c for c in kids if _PART.match(c.name)]
    out = []
    if parts:                       # seasons, discs: one series or album with everything in them
        own = [] if top and d.videos else [d]
        inside = own + [x for p in parts for x in p.walk() if not _EXTRA.match(x.name)]
        media = [(x, f) for x in inside for f in x.videos] or [(x, f) for x in inside for f in x.audio]
        more = [(x, f) for x in inside for f in x.subs + x.images]
        out.append(_item(os.path.join(d.path, "|parts"), d.name, d, media + more, _poster(d)))
        if not own:
            out += _loose(d, top)
    else:
        out += _loose(d, top)
    for c in kids:
        if c not in parts and not (_EXTRA.match(c.name) and (d.videos or parts)):
            out += _items(c, False)
    return out


def scan(root: str, skip=frozenset()) -> tuple[list[Item], bool] | None:
    """What a media folder holds, and whether all of it could be read. None = the folder isn't there now (a drive
    that is unplugged). `skip`: files left out, as os.path.normcase gives them (the torrents' own downloads)."""
    if not os.path.isdir(root):
        return None
    s = _Scan(skip)
    items = _items(s.read(os.path.abspath(root)), True)
    return items[:MAX_ITEMS], s.whole and len(items) <= MAX_ITEMS


def file_item(path: str) -> Item | None:
    """One file picked by hand, with the subtitles named after it. None: it isn't a video or a song, or it is gone."""
    path = os.path.abspath(path)
    if not path.lower().endswith(MEDIA_EXT):
        return None
    folder, name = os.path.split(path)
    d = _Dir(folder)
    try:
        st = os.stat(path)
        if not stat.S_ISREG(st.st_mode) or st.st_size <= 0:
            return None
        stem = _stem(name).lower()
        with os.scandir(folder) as it:
            for e in it:
                low = e.name.lower()
                if low.startswith(stem) and low.endswith(SUB_EXT + IMAGE_EXT):
                    (d.subs if low.endswith(SUB_EXT) else d.images).append((e.name, e.stat().st_size, 0.0))
    except OSError:
        return None
    return _single(d, (name, st.st_size, st.st_ctime), True, True)


# -- in the place of a torrent's handle ----------------------------------------------------------------------------------
class _Status:
    """What Library asks of torrent_handle.status(): all here, nobody connected, none of the app's storage used."""
    has_metadata = is_seeding = is_finished = True
    need_save_resume = False
    flags = num_peers = num_seeds = total_done = 0


class LocalFiles:
    """The files of a local video, with file_storage's and torrent_info's questions. A file keeps its number for
    good (watch positions and playlists go by it): one that is gone stays in the list with size 0, which
    `video_files` leaves out, and new files are added at the end."""

    def __init__(self, files):
        self.files = [(str(p), int(s)) for p, s in files]

    def layout(self):
        return self

    def num_files(self) -> int:
        return len(self.files)

    def file_path(self, i: int) -> str:
        return self.files[i][0]

    def file_size(self, i: int) -> int:
        return self.files[i][1]

    def file_flags(self, i: int) -> int:
        return 0

    def file_offset(self, i: int) -> int:
        return 0

    def piece_length(self) -> int:
        return 1 << 20

    def priv(self) -> bool:
        return False


class LocalHandle:
    def __init__(self, files, away: bool = False):
        self.info = LocalFiles(files)
        self.away = away            # its files can't be reached now (a drive unplugged, a file moved)

    def update(self, files) -> bool:
        """The files as they are now. True if anything changed."""
        now = dict(files)
        merged = [(p, now.pop(p, 0)) for p, _ in self.info.files]
        merged += [(p, s) for p, s in files if p in now]
        if merged == self.info.files:
            return False
        self.info = LocalFiles(merged)
        return True

    def is_valid(self) -> bool:
        return True

    def torrent_file(self) -> LocalFiles:
        return self.info

    def status(self, *_) -> _Status:
        return _Status()

    def file_progress(self, *_, **__) -> list[int]:
        return [0 if self.away else s for _, s in self.info.files]

    def get_file_priorities(self) -> list[int]:
        return [4] * len(self.info.files)

    def have_piece(self, _p: int) -> bool:
        return not self.away

    def get_peer_info(self) -> list:
        return []

    url_seeds = trackers = get_peer_info


class LocalStreamer(Streamer):
    """Serves a file that is all here. The servers, addresses and subtitles are the Streamer's."""

    def has_metadata(self) -> bool:
        return True

    def setup(self) -> None:
        from .streamer import pick_video
        fs = self.h.torrent_file()
        self.file_index = pick_video(fs, self.want_index)
        self.rel_path = fs.file_path(self.file_index)
        self.name = os.path.basename(self.rel_path)
        self.path = os.path.join(self.save_path, self.rel_path)
        try:
            self.size = os.path.getsize(self.path)          # as it is now: it may have grown since the last look
        except OSError:
            self.size = 0
        if self.size <= 0:
            raise FileNotFoundError("file_gone")            # Main.qml words it
        self.mime = mimetypes.guess_type(self.path)[0] or "application/octet-stream"
        self.first = 0
        self.priorities = self.h.get_file_priorities()
        self.ready = True

    def head_ready(self, pieces: int = 3) -> bool:
        return self.ready

    def subtitle_paths(self) -> list[str]:
        """The episode's own subtitles when there are any ("Show E01.th.srt"), else all of the video's."""
        paths = [os.path.join(self.save_path, p) for p, s in self.h.torrent_file().files if s and p.lower().endswith(SUB_EXT)]
        stem = _stem(getattr(self, "name", "")).lower()
        own = [p for p in paths if stem and os.path.basename(p).lower().startswith(stem)]
        return own or paths

    def piece_bits(self) -> list[bool]:
        return [True] if self.ready else []

    def read(self, start: int, end: int):
        try:
            with open(self.path, "rb") as f:
                f.seek(start)
                left = end + 1 - start
                while left > 0 and not self.stopped:
                    data = f.read(min(CHUNK, left))
                    if not data:
                        return
                    left -= len(data)
                    yield data
        except OSError:
            return                  # the drive went away: the player's connection ends


def open_stream(handle, save_path: str, **kw) -> Streamer:
    """The right Streamer for a video of the library."""
    return (LocalStreamer if isinstance(handle, LocalHandle) else Streamer)(handle, save_path, **kw)
