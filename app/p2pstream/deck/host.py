"""TMSP Deck commands on top of the Library: what a phone may see and do (deck.server.DeckHost).

Runs in the deck server's worker threads; everything that touches the Library goes through `gui(fn)`, which runs fn
on the GUI thread and returns its result (the app passes a Qt bridge; tests pass a plain call).

Viewer vs Remote (docs/tmsp-deck-concept.md): a Viewer sees each video's state as "ready" or "downloading xx %", never
peers, speeds or limits; a Remote phone also gets those and may pause, limit and watch the swarm. **A Viewer may open a
video that is paused on the PC**: the PC resumes it for that viewing and pauses it again when the phone stops, unless
everything is paused or the disk is full, which still win (the phone then watches what is already there).
"""
from __future__ import annotations

import base64
import binascii
import collections
import hashlib
import json
import logging
import os
import shutil
import tempfile
import threading
import urllib.parse
import urllib.request
import time

from ..engine.local import open_stream
from ..engine.streamer import Streamer
from .. import playlists
from ..names import pretty_title
from . import crypto, hls
from .bands import Bands
from . import strip as strip_mod
from .phones import REMOTE, PhoneBook
from .server import DeckHost
from .session import Refused

log = logging.getLogger("p2pstream.deck")

KEEP_MAX = 20.0            # a crossfade: the song that ends may be read this long after the next one was asked for
READY_WAIT = 25.0          # play waits this long for the head and tail pieces, then says not_ready (the phone retries)
RATE_WINDOW = 5.0          # the "now" rate to a phone is averaged over this long: players read in bursts


def _setup(st: Streamer) -> None:
    try:
        st.setup()
    except FileNotFoundError:       # one of the user's own files, moved or on a drive that is off
        raise Refused("not_found") from None


class _PhoneStream:
    def __init__(self, lid: str, streamer: Streamer, repause: bool):
        self.lid = lid
        self.streamer = streamer
        self.repause = repause          # the video was paused on the PC: pause it again when the phone stops
        self.hls: hls.HlsServer | None = None     # the transcoded segments, when the phone asked for a quality
        self.samples: collections.deque[tuple[float, int]] = collections.deque()   # (monotonic, bytes sent)


PAGE_BYTES = crypto.MAX_INNER_BYTES - 1024        # room for the ack around the result


def _size(o) -> int:
    return len(json.dumps(o, separators=(",", ":"), ensure_ascii=False).encode("utf-8"))


def _page(rows: list, start: int, budget: int) -> tuple[list, int]:
    """The rows from `start` that fit in `budget` bytes (at least one), and where the next page starts (-1: done)."""
    if start < 0:
        raise ValueError("from")
    out, used = [], 2
    for i in range(start, len(rows)):
        n = _size(rows[i]) + 1
        if out and used + n > budget:
            return out, i
        out.append(rows[i])
        used += n
    return out, -1

TORRENT_MAX = 8 * 1024 * 1024    # a .torrent file a Remote phone sends (addFile)


def _file_path(uri: str) -> str:
    """The path of a file: address ("" for anything else)."""
    return urllib.request.url2pathname(urllib.parse.urlparse(uri).path) if uri.startswith("file:") else ""


class LibraryHost(DeckHost):
    def __init__(self, library, book: PhoneBook, gui=lambda fn: fn(), work_dir: str = ""):
        self.lib = library
        # transcoded segments live here while a phone watches (deck/hls.py); whatever a crash left is cleared now
        self.work_dir = work_dir or os.path.join(tempfile.gettempdir(), "p2pstream-hls")
        shutil.rmtree(self.work_dir, ignore_errors=True)
        self.book = book
        self.links = None                   # links.LinkBook: Link members (browsers) keep their positions there
        self.gui = gui
        self._streams: dict[str, _PhoneStream] = {}
        self._lock = threading.Lock()
        self._tails: dict[str, tuple[_PhoneStream, threading.Timer]] = {}      # crossfade: the stream before, for a moment
        self._art: dict[str, str] = {}      # "<lid>:<file index>" -> an album track's cover on disk (from `video`)
        self._src: dict[str, str] = {}      # "<lid>:<file index>" -> a downloaded album track (from `video`), for its bands
        self._bands = Bands()
        self._strips = strip_mod.Strips()
        self._uploads: dict[str, tuple[str, int, bytearray]] = {}   # device -> (upload id, next seq, a .torrent so far)
        # the live room belongs to the GUI (DeckBridge sets these): (lid) -> "" or an error code; () -> None
        self.go_live = lambda lid: "failed"
        self.end_live = lambda: None
        self.manage = None                  # (device, action, v) -> dict: the mg.* commands (DeckBridge._manage)
        self.lists = None                   # playlists.Playlists: every owner's lists (DeckBridge)

    def _book(self, device: str):
        """Where this device's watch positions are kept: the phones' book, or the Link members'."""
        return self.links if self.links is not None and self.links.has(device) else self.book

    # -- state --------------------------------------------------------------------------------------------------------
    def state_for(self, device: str, role: str) -> dict:
        def get():
            t = self.lib.totals()
            d = {"videos": len(self.lib.lessons), "allPaused": bool(t["paused"]), "full": bool(t["full"])}
            if role == REMOTE:
                d["online"] = self._online(t)
            return d
        return self.gui(get)

    @staticmethod
    def _online(t: dict) -> dict:
        return {k: t[k] for k in ("down", "up", "peers", "sending", "receiving", "reach", "paused", "downLimit",
                                  "upLimit", "used", "storageLimit", "full", "free")}

    def cover(self, lid: str) -> str | None:
        if ":" in lid:                     # an album track's own cover, known once `video` listed the album
            p = self._art.get(lid)
            return p if p and p.lower().endswith((".jpg", ".jpeg", ".png")) and os.path.isfile(p) else None
        if lid not in self.lib.lessons:
            return None
        p = self.lib.thumb_path(lid)
        return p if os.path.isfile(p) else None

    def bands(self, key: str) -> str | None:
        """An album track's sound bands for the phone's visualizer (deck/bands.py): known once `video` listed it whole;
        None while the PC is still working them out (the phone asks again)."""
        lid, _, idx = key.partition(":")
        if not idx.isdigit() or key not in self._src:
            return None
        return self._bands.get(self._src[key], os.path.join(self.lib.cover_dir, lid, f"{int(idx)}.bands"))

    def strip(self, key: str, spec: str) -> bytes | None:
        """Small pictures along a video for a phone's seek bar (deck/strip.py): `key` is "<video>" or
        "<video>:<file index>", `spec` "<at>-<step>-<n>" in ms. Only a file that is all on this PC, and not music."""
        lid, _, idx = key.partition(":")
        q = strip_mod.parse(spec)
        if q is None or lid not in self.lib.lessons or (idx and not (idx.isdigit() and len(idx) <= 6)):
            return None
        try:
            if self.lib.is_music(lid):
                return None
            path = self.lib.file_on_disk(lid, int(idx) if idx else -1)
        except Exception:
            return None
        return self._strips.get(path, *q) if path else None

    # -- rows ---------------------------------------------------------------------------------------------------------
    # A frame holds 11 KB of JSON (crypto.MAX_INNER_BYTES), so `library` and `video` (an album's 100 tracks) come in
    # pages: the phone asks again `from` the answer's `next` until it is -1.
    def _row(self, device: str, role: str, s: dict) -> dict:
        state = s["state"]
        ready = s["progress"] >= 1.0 or state == "seeding"
        row = {"id": s["id"], "title": s.get("title") or s["name"], "name": s["name"],
               "state": "ready" if ready else ("waiting" if state in ("metadata", "checking", "moving") else
                                                "paused" if state in ("paused", "full") else
                                                "error" if state in ("error", "away") else "downloading"),
               "progress": round(float(s["progress"]), 4), "size": int(s["size"]), "added": s["added"],
               "opened": s["last_opened"], "episodes": int(s["episodes"]), "episodeNo": int(s["episodeNo"]),
               "cover": bool(self.cover(s["id"])), "music": self.lib.is_music(s["id"]),
               "pc": {"p": s["position"], "d": s["duration"], "w": bool(s["watched"])},
               "me": self._book(device).position(device, s["id"])}
        if role == REMOTE:
            row["pcState"] = state
            row.update({k: s[k] for k in ("down", "up", "peers", "seeds", "done", "eta", "error")})
        return row

    def _video(self, device: str, role: str, lid: str) -> dict:
        if lid not in self.lib.lessons:
            raise Refused("not_found")
        row = self._row(device, role, self.lib.status(lid))
        eps = []
        for e in self.lib.episodes(lid):
            eps.append({"index": e["index"], "no": e["no"], "name": e["name"], "size": e["size"],
                        "progress": round(e["progress"], 4), "current": e["current"],
                        "pc": {"p": e["position"], "d": e["duration"], "w": e["watched"]},
                        "me": self._book(device).position(device, f"{lid}:{e['index']}"),
                        # an album track: tags, cover, sound; an episode: "S01E01" under the show (pretty_title)
                        **(self._track(lid, e) if e.get("music") else {"title": e.get("title", ""), "artist": e.get("artist", ""),
                                                                         "art": self._track_art(lid, e)})})
        row["list"] = eps
        return row

    def _track(self, lid: str, e: dict) -> dict:
        """An album track's own fields: tags, cover, and what the sound is (tags.py reads it from the file)."""
        if e["progress"] >= 1.0 and e.get("file") and lid in self.lib.lessons:
            self._src[f"{lid}:{e['index']}"] = os.path.join(self.lib.lessons[lid].save_path, e["file"])
        return {"title": e["title"], "artist": e["artist"], "art": self._track_art(lid, e),
                "sound": {"codec": e.get("codec") or "", "rate": int(e.get("rate") or 0), "bits": int(e.get("bits") or 0),
                          "channels": int(e.get("channels") or 0), "bitrate": int(e.get("bitrate") or 0),
                          "length": round(float(e.get("length") or 0), 1)}}

    def _track_art(self, lid: str, e: dict) -> bool:
        """Remember an album track's cover (its tags' picture, or the folder's cover.jpg) for the cover server."""
        path = _file_path(e.get("cover") or "")
        if path and os.path.isfile(path):
            self._art[f"{lid}:{e['index']}"] = path
            return True
        return False

    # -- commands -----------------------------------------------------------------------------------------------------
    def run(self, device: str, role: str, action: str, v: dict, session) -> dict:
        if action == "library":
            rows = self.gui(lambda: [self._row(device, role, s) for s in self.lib.snapshot()])
            page, nxt = _page(rows, int(v.get("from", 0)), PAGE_BYTES)
            return {"videos": page, "next": nxt}
        if action == "video":
            lid = str(v["id"])
            row = self.gui(lambda: self._video(device, role, lid))
            eps = row.pop("list")
            row["list"], row["next"] = _page(eps, int(v.get("from", 0)), PAGE_BYTES - _size(row))
            return row
        if action == "play":
            # audio / sub: the file's own track ids picked in the phone's Sound & subtitles sheet (0 = none picked);
            # alang / slang: the languages it liked last time ("tha,th"), used when nothing was picked
            pick = {k: int(v.get(k) or 0) for k in ("audio", "sub")}
            pick.update({k: str(v.get(k) or "")[:40] for k in ("alang", "slang")})
            pick["style"] = v.get("style") if isinstance(v.get("style"), dict) else {}     # the phone's subtitle style
            return self._play(device, str(v["id"]), int(v.get("episode", -1)), session.local_ip,
                              str(v.get("quality") or "original"), pick, self._keep(v.get("keep")))
        if action == "stop":
            self._stop(device)
            return {}
        if action == "position":
            lid, ep = str(v["id"]), int(v.get("episode", -1))
            pos, dur = float(v["position"]), float(v["duration"])
            if pos < 0 or dur < 0:
                raise ValueError
            # per episode only for a series: a single video's file index (0) must land on the video itself
            multi = ep >= 0 and lid in self.lib.lessons and len(self.gui(lambda: self.lib._videos(lid))) >= 2
            self._book(device).set_position(device, f"{lid}:{ep}" if multi else lid, pos, dur)
            return {}
        if action == "phones":
            return {"phones": self._phones(device, role, session)}
        if action.startswith("pl."):
            return self._playlist(device, action, v)
        if role != REMOTE:              # the session checked already; this is the second lock on the door
            raise Refused("not_allowed")
        if action == "pause":
            lid, paused = str(v["id"]), bool(v["paused"])

            def go():
                if lid not in self.lib.lessons:
                    raise Refused("not_found")
                self.lib.set_paused(lid, paused)
            self.gui(go)
            return {}
        if action == "pauseAll":
            paused = bool(v["paused"])
            self.gui(lambda: self.lib.set_all_paused(paused))
            return {}
        if action == "limits":
            down, up = int(v["down"]), int(v["up"])
            if down < 0 or up < -1:          # up -1 = don't upload (Library.set_rate_limits)
                raise ValueError
            self.gui(lambda: self.lib.set_rate_limits(down, up))
            return {}
        if action == "online":
            return self.gui(lambda: self._online(self.lib.totals()))
        if action == "peers":
            lid = str(v["id"])

            def get():
                if lid not in self.lib.lessons:
                    raise Refused("not_found")
                groups = self.lib.peers(lid)
                return groups[0]["rows"] if groups else []
            rows = self.gui(get)
            # one frame holds ~11 KB: the busiest 40, with only what the phone's list shows
            keep = ("address", "client", "web", "down", "up", "progress", "seed", "transport", "lan", "country")
            return {"peers": [{k: r[k] for k in keep} for r in rows[:40]], "total": len(rows)}
        if action == "add":             # a magnet link, as pasted into the PC's own Add box
            link = str(v["magnet"]).strip()
            if not link.lower().startswith("magnet:") or len(link) > 8192:
                raise Refused("not_magnet")
            return self._add(link)
        if action == "addFile":         # a .torrent file, in pieces that fit a frame
            up, seq, last = str(v["up"]), int(v["seq"]), bool(v.get("last"))
            try:
                part = base64.b64decode(str(v["data"]), validate=True)
            except (binascii.Error, ValueError):
                raise Refused("bad_args") from None
            if seq == 0:
                self._uploads[device] = (up, 0, bytearray())
            got = self._uploads.get(device)
            if got is None or got[0] != up or got[1] != seq:
                self._uploads.pop(device, None)
                raise Refused("bad_args")
            buf = got[2]
            buf += part
            if len(buf) > TORRENT_MAX:
                self._uploads.pop(device, None)
                raise Refused("too_large")
            if not last:
                self._uploads[device] = (up, seq + 1, buf)
                return {}
            self._uploads.pop(device, None)
            folder = os.path.join(os.path.dirname(self.book.path), "added")
            os.makedirs(folder, exist_ok=True)
            path = os.path.join(folder, hashlib.sha1(buf).hexdigest() + ".torrent")
            with open(path, "wb") as f:
                f.write(buf)
            return self._add(path)
        if action == "goLive":
            lid = str(v["id"])
            code = self.go_live(lid)
            if code:
                raise Refused(code)
            return {}
        if action == "endLive":
            self.end_live()
            return {}
        if action.startswith("mg."):
            if self.manage is None:
                raise Refused("failed")
            return self.manage(device, action, v)
        raise Refused("unknown_action")

    # -- playlists (playlists.py): this device's own to change, everyone's to see and play -------------------------------
    def _playlist(self, device: str, action: str, v: dict) -> dict:
        lists = self.lists
        if lists is None:
            raise Refused("failed")
        try:
            if action in ("pl.lists", "pl.shared"):
                def get():
                    out = []
                    for p in lists.lists(device) if action == "pl.lists" else lists.others(device):
                        firsts = playlists.rows(self.lib, [tuple(i) for i in p["first"]])
                        row = {"id": p["id"], "name": p["name"], "count": p["count"],
                               "art": [k for k in (self._item_art(r) for r in firsts) if k]}
                        if action == "pl.shared":
                            row["by"] = p["by"]
                        out.append(row)
                    return out
                page, nxt = _page(self.gui(get), int(v.get("from", 0)), PAGE_BYTES)
                return {"lists": page, "next": nxt, "keep": KEEP_MAX}
            pid = str(v.get("id") or "")
            if action == "pl.get":
                p = lists.look(device, pid)
                items = self.gui(lambda: [self._item(r) for r in playlists.rows(self.lib, p["items"])])
                head = {"id": p["id"], "name": p["name"], "count": len(items), "mine": p["mine"], "by": p["by"]}
                head["items"], head["next"] = _page(items, int(v.get("from", 0)), PAGE_BYTES - _size(head))
                return head
            if action == "pl.new":
                return {"id": lists.create(device, v.get("name"))}
            if action == "pl.rename":
                lists.rename(device, pid, v.get("name"))
                return {}
            if action == "pl.delete":
                lists.delete(device, pid)
                return {}
            if action == "pl.add":
                picks = self._picks(v.get("items"))
                items = self.gui(lambda: [it for lid, file in picks for it in playlists.expand(self.lib, lid, file)])
                added = lists.add(device, pid, items)
                return {"added": added, "count": len(lists.get(device, pid)["items"])}
            if action == "pl.remove":
                lists.remove(device, pid, int(v["at"]))
                return {}
            if action == "pl.move":
                lists.move(device, pid, int(v["from"]), int(v["to"]))
                return {}
        except playlists.Refused as e:
            raise Refused(e.code) from None
        raise Refused("unknown_action")

    @staticmethod
    def _picks(items) -> list[tuple[str, int]]:
        """What pl.add was given: [[video id, file], ...] with file -2 = everything of that video. At most 100 a call."""
        if not isinstance(items, list) or not items or len(items) > 100:
            raise Refused("bad_args")
        out = []
        for it in items:
            try:
                lid, file = str(it[0]), int(it[1])
            except (TypeError, ValueError, IndexError, KeyError):
                raise Refused("bad_args") from None
            if not lid or len(lid) > 80 or file < -2:
                raise Refused("bad_args")
            out.append((lid, file))
        return out

    def _item_art(self, r: dict) -> str:
        """The cover key the phone asks the cover server for: "<lid>:<file>" (a track's or an episode's own picture),
        the video's "<lid>", or "" for none."""
        e = r.get("_e")
        if e is not None and self._track_art(r["lid"], e):
            return f"{r['lid']}:{e['index']}"
        return r["lid"] if not r["gone"] and self.cover(r["lid"]) else ""

    def _item(self, r: dict) -> dict:
        e = r.get("_e")
        if e is not None and e.get("music"):
            self._track(r["lid"], e)          # its sound bands can be asked for (the visualizer)
        return {"id": r["lid"], "file": r["file"], "title": r["title"], "sub": r["sub"], "music": r["music"],
                "ready": r["ready"], "art": self._item_art(r), "length": round(r["length"], 1), "gone": r["gone"]}

    def _phones(self, device: str, role: str, session) -> list[dict]:
        """The Phones on this PC screen. A Viewer sees its own phone only; a Remote every phone (never a token)."""
        online = session.online() if hasattr(session, "online") else set()
        watching = self.watching()
        out = []
        for p in self.book.phones():
            if role != REMOTE and p["id"] != device:
                continue
            out.append({"you": p["id"] == device, **({"id": p["id"]} if role == REMOTE else {}), "name": p["name"], "kind": p["kind"], "model": p["model"],
                        "os": p["os"], "app": p["app"], "build": p["build"], "role": p["role"],
                        "online": p["id"] in online or p["id"] == device, "watching": watching.get(p["id"], ""),
                        "paired": p["paired"], "seen": p["seen"], "blocked": bool(p.get("block"))})
        return out

    def _play(self, device: str, lid: str, episode: int, ip: str, quality: str = "original",
              pick: dict | None = None, keep: float = 0.0) -> dict:
        handed = self._stop(device, keep, lid, tail=False)

        def start():
            lesson = self.lib.lessons.get(lid)
            h = self.lib.handles.get(lid)
            if lesson is None or h is None or not h.is_valid():
                raise Refused("not_found")
            repause = False
            if lesson.paused and not self.lib.all_paused and lid not in self.lib.full_paused:
                self.lib.set_paused(lid, False)          # a Viewer may watch a paused video (rule 5)
                repause = True
            # host: the localhost server is the transcoder's (serve() below); the phone gets serve_lan's
            st = open_stream(h, lesson.save_path, host="127.0.0.1", file_index=episode if episode >= 0 else lesson.episode)
            return lesson, st, repause

        lesson, st, repause = self.gui(start)
        ps = _PhoneStream(lid, st, repause or handed)
        with self._lock:
            self._streams[device] = ps
        until = time.monotonic() + READY_WAIT
        while not st.ready:
            if st.has_metadata():
                _setup(st)
                self.gui(lambda: self.lib.note_priorities(lid, st.priorities))
                st.serve_lan(ip)
                break
            if time.monotonic() > until or st.stopped:
                raise Refused("not_ready")
            time.sleep(0.25)
        while not st.head_ready():
            if time.monotonic() > until or st.stopped:
                raise Refused("not_ready")
            time.sleep(0.25)
        multi = len(self.gui(lambda: self.lib._videos(lid))) >= 2      # a series: positions per episode
        me = self._book(device).position(device, f"{lid}:{st.file_index}" if multi else lid)
        out = {"url": st.lan_url, "mime": st.mime, "name": st.name, "size": st.size, "episode": st.file_index,
               "resume": me.get("p", 0.0) if not me.get("w") else 0.0,
               "pc": self.gui(lambda: self.lib.episode_resume(lid))}
        # the torrent's subtitle files: the phone loads them over the picture itself (any quality)
        origin = st.lan_url.split("/v/", 1)[0]
        out["subFiles"] = [{"k": f["k"], "name": f["name"], "url": origin + f["path"]} for f in st.sub_files()]
        if quality != "original" and not self.lib.is_music(lid):
            hs = self._transcode(st, ip, pick or {})
            if hs is not None and not st.stopped:
                ps.hls = hs
                out["hls"] = hs.hls.describe(hs.base)
                if self._streams.get(device) is not ps:            # stopped while it was starting
                    hs.stop()
                    raise Refused("not_ready")
        return out

    def _transcode(self, st: Streamer, ip: str, pick: dict) -> hls.HlsServer | None:
        """Segments of this video for the phone (deck/hls.py), read from the Streamer's localhost server.
        None: it isn't a video libmpv could open (the phone then plays the original)."""
        try:
            url = st.url or st.serve()
            info = hls.probe(url)
            if not info or not info["video"] or info["duration"] <= 0:
                return None
            tracks = info.get("tracks") or {"audio": [], "subs": []}
            aid = hls.pick_track(tracks["audio"], pick.get("audio", 0), pick.get("alang", ""))
            # a subtitle is burned in only when one was picked, or the language liked has one ("off" stays off)
            sid = pick.get("sub", 0)
            sid = hls.pick_track(tracks["subs"], sid, "" if sid < 0 else pick.get("slang", "")) if sid >= 0 else 0
            return hls.HlsServer(hls.Hls(url, info, self.work_dir, aid=aid, sid=sid, style=pick.get("style")), ip)
        except Exception:
            log.exception("deck: transcode")
            return None

    @staticmethod
    def _keep(v) -> float:
        try:
            return min(max(float(v or 0), 0.0), KEEP_MAX)
        except (TypeError, ValueError):
            return 0.0

    def _stop(self, device: str, keep: float = 0.0, lid: str = "", tail: bool = True) -> bool:
        """Ends what this device plays. keep > 0 (a crossfade, `play`'s `keep`): the file as it is (not HLS) can be
        read for that many seconds more, while the next song starts. True: the stream kept was of the video `lid`
        and had resumed it from a pause, so the stream that follows has to pause it again when it ends.
        tail False (a `play`): a stream kept before lives out its seconds, unless another takes its place: a phone
        whose faded `play` was not ready asks again, and that must not cut the song that is still fading."""
        with self._lock:
            ps = self._streams.pop(device, None)
            fresh = keep > 0 and ps is not None and ps.hls is None and not ps.streamer.stopped
            old = self._tails.pop(device, None) if tail or fresh else None
        if old is not None:
            old[1].cancel()
            self._end(old[0])
        if ps is None:
            return False
        if not fresh:
            self._end(ps)
            return False
        handed = ps.repause and ps.lid == lid
        if handed:
            ps.repause = False

        def over():
            with self._lock:
                mine = self._tails.get(device)
                if mine is None or mine[0] is not ps:
                    return
                del self._tails[device]
            self._end(ps)
        t = threading.Timer(keep, over)
        t.daemon = True
        with self._lock:
            self._tails[device] = (ps, t)
        t.start()
        return handed

    def _end(self, ps: _PhoneStream) -> None:
        if ps.hls is not None:
            ps.hls.stop()
        ps.streamer.stop()
        if ps.repause:
            still = any(o.lid == ps.lid for o in self._streams.values())

            def back():
                if not still and ps.lid in self.lib.lessons and self.lib.streaming_id != ps.lid:
                    self.lib.set_paused(ps.lid, True)
            self.gui(back)

    def watching(self) -> dict[str, str]:
        """device -> the title it is watching now (the Phones page)."""
        with self._lock:
            streams = dict(self._streams)
        out = {}
        for d, ps in streams.items():
            lesson = self.lib.lessons.get(ps.lid)
            if lesson is not None:
                out[d] = pretty_title(getattr(ps.streamer, "name", "") or lesson.name)
        return out

    def traffic(self) -> dict[str, dict]:
        """device -> what its viewing costs now, for the Phones page (GUI thread, once a second):
        rate = bytes/s this PC sends to the phone (over RATE_WINDOW), sent = bytes this viewing,
        progress / down = how much of the video this PC has, and how fast it is still getting it from peers."""
        with self._lock:
            streams = dict(self._streams)
        now = time.monotonic()
        out = {}
        for d, ps in streams.items():
            sent = ps.streamer.lan_sent + (ps.hls.hls.sent if ps.hls else 0)
            ps.samples.append((now, sent))
            while len(ps.samples) > 2 and now - ps.samples[0][0] > RATE_WINDOW:
                ps.samples.popleft()
            t0, b0 = ps.samples[0]
            rate = (sent - b0) / (now - t0) if now - t0 >= 0.5 else 0.0
            row = {"rate": int(rate), "sent": int(sent), "progress": 0.0, "down": 0,
                   "level": ps.hls.hls.level_now if ps.hls else ""}    # "720", "audio"; "" = the original
            if ps.lid in self.lib.lessons:
                try:
                    st = self.lib.status(ps.lid)
                    row["progress"] = float(st["progress"])
                    row["down"] = int(st["down"])
                except Exception:
                    pass
            out[d] = row
        return out

    def live_source(self, lid: str, episode: int = -1) -> tuple[str, str, object, int, str]:
        """A video for the live room (deck/live.py), on a worker thread: (localhost URL, title, cleanup, file index,
        cover). An album's track: its title and artist from its tags, and its cover file ("" for a video).
        The room reads it from the Streamer's own server, so pieces are rushed for it as for the player. A paused
        video is resumed for the room and paused again when it ends, as for a phone (unless Pause all / full)."""
        def start():
            lesson = self.lib.lessons.get(lid)
            h = self.lib.handles.get(lid)
            if lesson is None or h is None or not h.is_valid():
                raise Refused("not_found")
            repause = False
            if lesson.paused and not self.lib.all_paused and lid not in self.lib.full_paused:
                self.lib.set_paused(lid, False)
                repause = True
            st = open_stream(h, lesson.save_path, host="127.0.0.1", file_index=episode if episode >= 0 else lesson.episode)
            return lesson, st, repause

        lesson, st, repause = self.gui(start)

        def cleanup():
            st.stop()
            if repause:
                def back():
                    if lid in self.lib.lessons and self.lib.streaming_id != lid and \
                            not any(o.lid == lid for o in self._streams.values()):
                        self.lib.set_paused(lid, True)
                self.gui(back)

        try:
            until = time.monotonic() + READY_WAIT
            while not st.ready:
                if st.has_metadata():
                    _setup(st)
                    self.gui(lambda: self.lib.note_priorities(lid, st.priorities))
                    break
                if time.monotonic() > until or st.stopped:
                    raise Refused("not_ready")
                time.sleep(0.25)
            while not st.head_ready():
                if time.monotonic() > until or st.stopped:
                    raise Refused("not_ready")
                time.sleep(0.25)
            url = st.url or st.serve()
            title, cover = pretty_title(getattr(st, "name", "") or lesson.name), ""
            if self.gui(lambda: self.lib.is_music(lid)):
                row = next((e for e in self.gui(lambda: self.lib.episodes(lid)) if e.get("index") == st.file_index), None)
                if row:
                    title = " · ".join(x for x in (row.get("title"), row.get("artist")) if x) or title
                    cover = _file_path(row.get("cover") or "")
            return url, title, cleanup, st.file_index, cover
        except BaseException:
            cleanup()
            raise

    def _add(self, src: str) -> dict:
        """A magnet link or a .torrent path into the library, as the PC's own Add does (without opening the player)."""
        from ..engine.library import SourceError

        def go():
            try:
                lesson, new = self.lib.add(src)
            except SourceError as e:
                raise Refused(e.code) from None
            except Exception:
                raise Refused("bad_torrent") from None
            return {"id": lesson.id, "new": bool(new)}
        return self.gui(go)

    def phone_gone(self, device: str) -> None:
        self._uploads.pop(device, None)
        self._stop(device)

    def stop_all(self) -> None:
        for d in list(self._streams) + list(self._tails):
            self._stop(d)
