"""
Playlists: named, ordered lists of things to play, each owner's own.

An owner is this PC ("pc"), a paired phone or a Link member (its device id). Everyone sees and plays everyone's lists
(`others`, `look`); only the owner changes or deletes one: every change looks in the owner's own lists alone (`_find`),
so another's is "not_found" there. The phones' and browsers' lists are kept here on the PC, as their watch positions are, so a phone that installs the app
again finds them; unpairing a phone or removing a member drops its lists (`drop_owner`).

An item is one file of one video: `[lid, file index]`. A series or an album put in whole is put in file by file
(`expand`), so playing a list is always "play this file", and its tracks can be mixed with other albums' and moved one
by one. A video that has left the library stays in the list (it may come back) and is shown as gone (`rows`).

The file: `<data>/playlists.json` = {"owners": {owner: [{"id", "name", "made", "items": [[lid, file], ...]}]}}.
"""
from __future__ import annotations

import json
import logging
import os
import secrets
import threading
import time

log = logging.getLogger("p2pstream.playlists")

PC = "pc"              # this PC's own lists
MAX_LISTS = 50         # per owner
MAX_ITEMS = 500        # per list
NAME_MAX = 60


class Refused(Exception):
    """A change that can't be made: `code` is what the phone is told (not_found, full, bad_args)."""

    def __init__(self, code: str):
        super().__init__(code)
        self.code = code


def clean_name(name) -> str:
    """One printable line of at most NAME_MAX characters ("" = no name)."""
    s = " ".join("".join(c for c in " ".join(str(name or "").split()) if c.isprintable()).split())
    return s[:NAME_MAX].strip()


def clean_items(items) -> list[tuple[str, int]]:
    """[(lid, file index)] from what a phone sent: [[lid, file], ...] or [{"id", "file"}, ...]. Raises Refused."""
    out = []
    if not isinstance(items, (list, tuple)):
        raise Refused("bad_args")
    for it in items:
        try:
            lid, file = (it.get("id"), it.get("file", -1)) if isinstance(it, dict) else (it[0], it[1])
            lid, file = str(lid), int(file)
        except (TypeError, ValueError, IndexError, KeyError):
            raise Refused("bad_args") from None
        if not lid or len(lid) > 80 or file < -1 or file > 1_000_000:
            raise Refused("bad_args")
        out.append((lid, file))
    return out


class Playlists:
    def __init__(self, path: str):
        self.path = path
        self._lock = threading.RLock()
        self._data: dict = {"owners": {}}
        self.on_change = lambda owner: None       # called after every change, with the owner whose lists changed
        self.name_of = lambda owner: ""           # an owner's name as others see it (DeckBridge), "" = it gave none
        try:
            with open(path, encoding="utf-8") as f:
                d = json.load(f)
            if isinstance(d, dict) and isinstance(d.get("owners"), dict):
                self._data = d
        except FileNotFoundError:
            pass
        except (OSError, ValueError) as e:
            log.warning("playlists: can't read %s: %s", path, e)

    def _save(self, owner: str) -> None:
        folder = os.path.dirname(self.path)
        if folder:
            os.makedirs(folder, exist_ok=True)
        tmp = self.path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(self._data, f, ensure_ascii=False, indent=1)
        os.replace(tmp, self.path)
        try:
            self.on_change(owner)
        except Exception:
            log.exception("playlists: on_change")

    def _of(self, owner: str) -> list[dict]:
        return self._data["owners"].setdefault(str(owner), [])

    def _find(self, owner: str, pid: str) -> dict:
        for p in self._data["owners"].get(str(owner), []):
            if p["id"] == pid:
                return p
        raise Refused("not_found")

    # -- reading --------------------------------------------------------------------------------------------------------
    def lists(self, owner: str) -> list[dict]:
        """The owner's lists, newest first: id, name, how many items, and the first items (for a cover)."""
        with self._lock:
            rows = [{"id": p["id"], "name": p["name"], "count": len(p["items"]), "made": p.get("made", 0),
                     "first": [list(i) for i in p["items"][:4]]}
                    for p in self._data["owners"].get(str(owner), [])]
        return sorted(rows, key=lambda r: -r["made"])

    def get(self, owner: str, pid: str) -> dict:
        with self._lock:
            p = self._find(owner, pid)
            return {"id": p["id"], "name": p["name"], "made": p.get("made", 0), "items": [tuple(i) for i in p["items"]]}

    def others(self, owner: str) -> list[dict]:
        """Everyone else's lists as `lists` gives them, with `by` (whose it is), newest first. Empty ones are left out."""
        with self._lock:
            rows = [dict(r, by=self.name_of(o)) for o in self._data["owners"] if o != str(owner)
                    for r in self.lists(o) if r["count"]]
        return sorted(rows, key=lambda r: -r["made"])

    def look(self, owner: str, pid: str) -> dict:
        """Any list, to show or play it: as `get`, with `mine` (this owner may change it) and `by` ("" when it is)."""
        with self._lock:
            for o, ps in self._data["owners"].items():
                if any(p["id"] == pid for p in ps):
                    mine = o == str(owner)
                    return dict(self.get(o, pid), mine=mine, by="" if mine else self.name_of(o))
        raise Refused("not_found")

    # -- changing -------------------------------------------------------------------------------------------------------
    def create(self, owner: str, name) -> str:
        name = clean_name(name)
        if not name:
            raise Refused("bad_args")
        with self._lock:
            mine = self._of(owner)
            if len(mine) >= MAX_LISTS:
                raise Refused("full")
            pid = secrets.token_hex(6)
            mine.append({"id": pid, "name": name, "made": round(time.time(), 3), "items": []})
            self._save(owner)
            return pid

    def rename(self, owner: str, pid: str, name) -> None:
        name = clean_name(name)
        if not name:
            raise Refused("bad_args")
        with self._lock:
            self._find(owner, pid)["name"] = name
            self._save(owner)

    def delete(self, owner: str, pid: str) -> None:
        with self._lock:
            p = self._find(owner, pid)
            self._data["owners"][str(owner)].remove(p)
            self._save(owner)

    def add(self, owner: str, pid: str, items) -> int:
        """Puts the items at the end, leaving out what the list already has. Returns how many went in."""
        items = clean_items(items)
        with self._lock:
            p = self._find(owner, pid)
            have = {tuple(i) for i in p["items"]}
            new = []
            for it in items:
                if it not in have:
                    have.add(it)
                    new.append(list(it))
            if len(p["items"]) + len(new) > MAX_ITEMS:
                raise Refused("full")
            if new:
                p["items"] += new
                self._save(owner)
            return len(new)

    def remove(self, owner: str, pid: str, at: int) -> None:
        with self._lock:
            p = self._find(owner, pid)
            if not 0 <= at < len(p["items"]):
                raise Refused("bad_args")
            del p["items"][at]
            self._save(owner)

    def move(self, owner: str, pid: str, src: int, dst: int) -> None:
        """The item at `src` goes to place `dst` (its place in the list once it is there)."""
        with self._lock:
            p = self._find(owner, pid)
            n = len(p["items"])
            if not (0 <= src < n and 0 <= dst < n):
                raise Refused("bad_args")
            if src != dst:
                p["items"].insert(dst, p["items"].pop(src))
                self._save(owner)

    def drop_owner(self, owner: str) -> None:
        """A phone was unpaired, a Link member removed: its lists go too."""
        with self._lock:
            if self._data["owners"].pop(str(owner), None) is not None:
                self._save(owner)

    def keep_owners(self, owners) -> None:
        """Drops the lists of everyone but the PC and these owners (a new Link address removes every member)."""
        keep = {str(o) for o in owners} | {PC}
        with self._lock:
            gone = [o for o in self._data["owners"] if o not in keep]
            for o in gone:
                del self._data["owners"][o]
            if gone:
                self._save("")


# -- what an item is, from the library ---------------------------------------------------------------------------------
def expand(lib, lid: str, file: int = -2) -> list[tuple[str, int]]:
    """The items one pick stands for. file -2 = the whole video: a single video is (lid, -1), a series or an album
    is each of its files in order. A file index = that file alone (it must be one of the video's)."""
    if lid not in lib.lessons:
        raise Refused("not_found")
    videos = list(lib._videos(lid))
    if file == -2:
        return [(lid, -1)] if len(videos) < 2 else [(lid, i) for i in videos]
    if file == -1 or len(videos) < 2:
        return [(lid, -1)] if len(videos) < 2 else [(lid, videos[0])]
    if file not in videos:
        raise Refused("not_found")
    return [(lid, file)]


def rows(lib, items) -> list[dict]:
    """Each item as a list shows it: lid, file, title, sub (the artist, or the show), music, ready (all of it is on
    this PC), cover (a file URL or ""), length in seconds (0 = unknown), gone (not in the library any more)."""
    eps: dict[str, dict[int, dict]] = {}
    out = []
    for lid, file in items:
        row = {"lid": lid, "file": file, "title": "", "sub": "", "music": False, "ready": False, "cover": "",
               "length": 0.0, "gone": True, "_e": None}       # _e: the library's own row of that file, if it has one
        if lid in lib.lessons:
            if lid not in eps:
                try:
                    eps[lid] = {e["index"]: e for e in lib.episodes(lid)}
                except Exception:        # no metadata yet
                    eps[lid] = {}
            s = lib.status(lid)
            e = eps[lid].get(file) if file >= 0 else None
            if file >= 0 and len(eps[lid]) >= 2:
                if e is not None:
                    row.update(_e=e, gone=False, title=e.get("title") or e["name"], sub=e.get("artist") or (s.get("title") or s["name"]),
                               music=bool(e.get("music")), ready=e["progress"] >= 1.0, cover=e.get("cover") or "",
                               length=float(e.get("length") or 0))
            else:
                row.update(gone=False, title=s.get("title") or s["name"], music=lib.is_music(lid),
                           ready=s["progress"] >= 1.0 or s["state"] == "seeding", length=float(s.get("duration") or 0))
                if len(eps[lid]) == 1:      # an album of one track, a single video: its only file's details
                    only = next(iter(eps[lid].values()))
                    row.update(_e=only if only.get("music") else None,
                               sub=only.get("artist") or "" if only.get("music") else "",
                               title=(only.get("title") or row["title"]) if only.get("music") else row["title"],
                               cover=only.get("cover") or "" if only.get("music") else "",
                               length=float(only.get("length") or row["length"]))
        out.append(row)
    return out


# -- playing a list: the order ------------------------------------------------------------------------------------------
REPEAT = ("off", "all", "one")


def play_order(count: int, start: int, shuffle: bool, rnd=None) -> list[int]:
    """The order a list of `count` items plays in, beginning with `start`: as listed from there (earlier ones are
    behind it, for Previous), or shuffled with `start` first."""
    if count <= 0:
        return []
    start = max(0, min(count - 1, start))
    if not shuffle:
        return list(range(count))
    import random
    rest = [i for i in range(count) if i != start]
    (rnd or random).shuffle(rest)
    return [start] + rest


def step(order: list[int], at: int, by: int, repeat: str) -> int:
    """The place in `order` after `at` moved `by` (+1 next, -1 previous), or -1 = the list is over. Repeat "one"
    only matters when a file ends by itself: the caller plays the same one again; Next still moves on."""
    n = len(order)
    if n == 0:
        return -1
    to = at + by
    if 0 <= to < n:
        return to
    if repeat == "all":
        return to % n
    return -1 if by > 0 else 0
