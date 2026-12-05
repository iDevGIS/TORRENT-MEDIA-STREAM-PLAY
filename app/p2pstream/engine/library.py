"""
Library: the lessons this computer has, kept across restarts.

- library.json lists the lessons (source, save path, watch position, paused).
- resume/<id>.resume holds libtorrent resume data with the info dict, so a lesson
  added by magnet comes back without asking peers for metadata, and finished
  lessons start seeding again without re-hashing.
- thumbs/<id>.jpg is a frame from the video, taken by the player (see thumb_path).

No Qt here: the UI polls `poll()` and `snapshot()` on a timer.
"""
from __future__ import annotations

import json
import os
import pathlib
import shutil
import time
from dataclasses import asdict, dataclass, field

import libtorrent as lt

from .session import set_upload_off, upload_is_off
from .streamer import SUB_EXT, Streamer, pick_video

SAVE_EVERY = 60.0  # seconds between periodic resume-data saves


class SourceError(ValueError):
    """Bad input. `code` is one of: empty, not_magnet, bad_magnet, bad_torrent, not_found."""

    def __init__(self, code: str, detail: str = ""):
        super().__init__(detail or code)
        self.code = code


def parse_source(src: str) -> lt.add_torrent_params:
    src = (src or "").strip().strip('"').strip()
    if not src:
        raise SourceError("empty")
    if src.lower().startswith("magnet:"):
        try:
            return lt.parse_magnet_uri(src)
        except Exception as e:
            raise SourceError("bad_magnet", str(e)) from e
    if src.lower().startswith("file:///"):
        src = src[8:] if os.name == "nt" else src[7:]
    if src.lower().endswith(".torrent") or os.path.isfile(src):
        if not os.path.isfile(src):
            raise SourceError("not_found", src)
        try:
            atp = lt.add_torrent_params()
            atp.ti = lt.torrent_info(src)
            return atp
        except Exception as e:
            raise SourceError("bad_torrent", str(e)) from e
    raise SourceError("not_magnet", src)


def hash_id(atp: lt.add_torrent_params) -> str:
    ih = atp.ti.info_hashes() if atp.ti is not None else atp.info_hashes
    return str(ih.get_best())


@dataclass
class Lesson:
    id: str
    name: str
    source: str
    save_path: str
    added: float = field(default_factory=time.time)
    last_opened: float = 0.0
    position: float = 0.0       # seconds watched
    duration: float = 0.0
    watched: bool = False
    paused: bool = False        # paused by the user (not auto-managed)

    def record(self) -> dict:
        return asdict(self)


class Library:
    def __init__(self, ses: lt.session, data_dir: str, download_dir: str):
        self.ses = ses
        self.data_dir = data_dir
        self.download_dir = download_dir
        self.resume_dir = os.path.join(data_dir, "resume")
        self.index_path = os.path.join(data_dir, "library.json")
        self.thumb_dir = os.path.join(data_dir, "thumbs")
        os.makedirs(self.resume_dir, exist_ok=True)
        os.makedirs(self.thumb_dir, exist_ok=True)
        os.makedirs(download_dir, exist_ok=True)
        self.lessons: dict[str, Lesson] = {}
        self.handles: dict[str, lt.torrent_handle] = {}
        self.errors: dict[str, str] = {}
        self.streamer: Streamer | None = None
        self.streaming_id: str | None = None
        self._pending_resume = 0
        self._last_save = time.monotonic()
        self.all_paused = False
        self._prio_pending: dict[str, list[int]] = {}

    # -- persistence ----------------------------------------------------------
    def load(self) -> None:
        try:
            with open(self.index_path, encoding="utf-8") as f:
                records = json.load(f).get("lessons", [])
        except FileNotFoundError:
            records = []
        except (OSError, ValueError):
            records = []
        for r in records:
            try:
                lesson = Lesson(**{k: v for k, v in r.items() if k in Lesson.__dataclass_fields__})
            except TypeError:
                continue
            atp = self._resume_params(lesson.id)
            if atp is None:
                try:
                    atp = parse_source(lesson.source)
                except SourceError:
                    continue
            self._add_handle(lesson, atp)

    def save_index(self) -> None:
        tmp = self.index_path + ".tmp"
        data = {"version": 1, "lessons": [l.record() for l in self.lessons.values()]}
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=1)
        os.replace(tmp, self.index_path)

    def thumb_path(self, lid: str) -> str:
        return os.path.join(self.thumb_dir, lid + ".jpg")

    def thumb_url(self, lid: str) -> str:
        """file: URL of the thumbnail, with its time as a query so the UI reloads a new one. "" if none."""
        path = self.thumb_path(lid)
        try:
            stamp = int(os.path.getmtime(path) * 1000)
        except OSError:
            return ""
        return pathlib.Path(path).as_uri() + f"?v={stamp}"

    def _resume_path(self, lid: str) -> str:
        return os.path.join(self.resume_dir, lid + ".resume")

    def _resume_params(self, lid: str) -> lt.add_torrent_params | None:
        try:
            with open(self._resume_path(lid), "rb") as f:
                return lt.read_resume_data(f.read())
        except Exception:
            return None

    def request_resume(self, lid: str | None = None) -> None:
        ids = [lid] if lid else list(self.handles)
        for i in ids:
            h = self.handles.get(i)
            if h is None or not h.is_valid():
                continue
            try:
                h.save_resume_data(lt.save_resume_flags_t.save_info_dict)
                self._pending_resume += 1
            except Exception:
                pass

    def shutdown(self, timeout: float = 5.0) -> None:
        """Stop streaming, write resume data for every lesson, save the index."""
        self.stop_stream()
        self.ses.pause()
        self.request_resume()
        end = time.monotonic() + timeout
        while self._pending_resume > 0 and time.monotonic() < end:
            self.ses.wait_for_alert(200)
            self.poll()
        self.save_index()

    # -- adding / removing ----------------------------------------------------
    def _add_handle(self, lesson: Lesson, atp: lt.add_torrent_params) -> lt.torrent_handle:
        atp.save_path = lesson.save_path or self.download_dir
        if lesson.paused or self.all_paused:
            atp.flags |= lt.torrent_flags.paused
            atp.flags &= ~lt.torrent_flags.auto_managed
        h = self.ses.add_torrent(atp)
        self.lessons[lesson.id] = lesson
        self.handles[lesson.id] = h
        return h

    def add(self, src: str) -> tuple[Lesson, bool]:
        """Add a magnet or .torrent path. Returns (lesson, is_new)."""
        atp = parse_source(src)
        lid = hash_id(atp)
        if lid in self.lessons:
            return self.lessons[lid], False
        if atp.ti is not None:
            name = atp.ti.name()
            stored = os.path.abspath(src.strip().strip('"'))
            source = stored
        else:
            name = atp.name or lid[:12]
            source = src.strip()
        # The same lesson may arrive under another hash (v1-only vs hybrid magnet).
        for ih in (atp.ti.info_hashes() if atp.ti is not None else atp.info_hashes,):
            for known_id, h in self.handles.items():
                try:
                    kh = h.info_hashes()
                except Exception:
                    continue
                if (ih.has_v1() and kh.has_v1() and ih.v1 == kh.v1) or                    (ih.has_v2() and kh.has_v2() and ih.v2 == kh.v2):
                    return self.lessons[known_id], False
        lesson = Lesson(id=lid, name=name, source=source, save_path=self.download_dir)
        self._add_handle(lesson, atp)
        self.save_index()
        if atp.ti is not None:
            self.request_resume(lid)   # keep the info dict even if the .torrent moves
        return lesson, True

    def remove(self, lid: str, delete_files: bool = False) -> None:
        if self.streaming_id == lid:
            self.stop_stream()
        h = self.handles.pop(lid, None)
        lesson = self.lessons.pop(lid, None)
        if h is not None and h.is_valid():
            flags = lt.session.delete_files if delete_files else 0
            self.ses.remove_torrent(h, flags)
        for path in (self._resume_path(lid), self.thumb_path(lid)):
            try:
                os.remove(path)
            except OSError:
                pass
        self.errors.pop(lid, None)
        self._prio_pending.pop(lid, None)
        self.save_index()

    # -- pause / resume -----------------------------------------------------
    def set_paused(self, lid: str, paused: bool) -> None:
        h, lesson = self.handles.get(lid), self.lessons.get(lid)
        if h is None or lesson is None:
            return
        lesson.paused = paused
        if paused:
            h.unset_flags(lt.torrent_flags.auto_managed)
            h.pause()
        else:
            h.set_flags(lt.torrent_flags.auto_managed)
            h.resume()
        self.save_index()

    def set_all_paused(self, paused: bool) -> None:
        """Tray: pause all sharing (and downloading) without touching per-lesson choices."""
        self.all_paused = paused
        if paused:
            self.ses.pause()
        else:
            self.ses.resume()

    # -- watching -------------------------------------------------------------
    def start_stream(self, lid: str) -> Streamer:
        if self.streaming_id == lid and self.streamer is not None:
            return self.streamer
        self.stop_stream()
        h = self.handles[lid]
        lesson = self.lessons[lid]
        if lesson.paused:
            self.set_paused(lid, False)
        if self.all_paused:
            self.set_all_paused(False)
        lesson.last_opened = time.time()
        self.streamer = Streamer(h, lesson.save_path)
        self.streaming_id = lid
        self.save_index()
        return self.streamer

    def stop_stream(self) -> None:
        if self.streamer is not None:
            self.streamer.stop()
            h = self.handles.get(self.streaming_id or "")
            if h is not None and h.is_valid():
                try:
                    h.unset_flags(lt.torrent_flags.sequential_download)
                    h.clear_piece_deadlines()
                except Exception:
                    pass
        self.streamer = None
        self.streaming_id = None

    def set_position(self, lid: str, position: float, duration: float) -> None:
        lesson = self.lessons.get(lid)
        if lesson is None:
            return
        lesson.position = max(0.0, position)
        if duration > 0:
            lesson.duration = duration
            if position >= duration * 0.95:
                lesson.watched = True

    # -- polling ----------------------------------------------------------------
    def _id_of(self, h: lt.torrent_handle) -> str | None:
        for lid, hh in self.handles.items():
            if hh == h:
                return lid
        return None

    def poll(self) -> list[tuple[str, str, str]]:
        """Handle alerts. Returns events as (kind, lesson_id, detail)."""
        events = []
        for a in self.ses.pop_alerts():
            if isinstance(a, lt.save_resume_data_alert):
                self._pending_resume = max(0, self._pending_resume - 1)
                lid = self._id_of(a.handle)
                if lid:
                    try:
                        buf = lt.write_resume_data_buf(a.params)
                        tmp = self._resume_path(lid) + ".tmp"
                        with open(tmp, "wb") as f:
                            f.write(buf)
                        os.replace(tmp, self._resume_path(lid))
                    except OSError:
                        pass
            elif isinstance(a, lt.save_resume_data_failed_alert):
                self._pending_resume = max(0, self._pending_resume - 1)
            elif isinstance(a, lt.metadata_received_alert):
                lid = self._id_of(a.handle)
                if lid:
                    try:
                        self.lessons[lid].name = a.handle.torrent_file().name()
                    except Exception:
                        pass
                    self.request_resume(lid)
                    self.save_index()
                    events.append(("metadata", lid, ""))
            elif isinstance(a, lt.torrent_finished_alert):
                lid = self._id_of(a.handle)
                if lid:
                    self.request_resume(lid)
                    events.append(("finished", lid, ""))
            elif isinstance(a, (lt.torrent_error_alert, lt.file_error_alert)):
                lid = self._id_of(a.handle)
                if lid:
                    self.errors[lid] = a.message()
                    events.append(("error", lid, a.message()))
        if time.monotonic() - self._last_save > SAVE_EVERY:
            self._last_save = time.monotonic()
            for lid, h in self.handles.items():
                try:
                    if h.status().need_save_resume:
                        self.request_resume(lid)
                except Exception:
                    pass
            self.save_index()
        return events

    def status(self, lid: str) -> dict:
        lesson = self.lessons[lid]
        h = self.handles.get(lid)
        d = lesson.record()
        d.update(state="missing", progress=0.0, down=0, up=0, peers=0, seeds=0,
                 size=0, done=0, uploaded=0, downloaded=0, total=0, eta=-1, files=0,
                 location=os.path.normpath(lesson.save_path), error=self.errors.get(lid, ""), video="",
                 thumb=self.thumb_url(lid))
        if h is None or not h.is_valid():
            return d
        s = h.status()
        paused = bool(s.flags & lt.torrent_flags.paused) or self.all_paused
        if d["error"]:
            state = "error"
        elif not s.has_metadata:
            state = "paused" if paused else "metadata"
        elif s.state in (lt.torrent_status.checking_files, lt.torrent_status.checking_resume_data):
            state = "checking"
        elif paused:
            state = "paused"
        elif s.is_seeding or s.is_finished:
            state = "seeding"
        else:
            state = "downloading"
        d.update(state=state, progress=float(s.progress), down=int(s.download_payload_rate),
                 up=int(s.upload_payload_rate), peers=int(s.num_peers), seeds=int(s.num_seeds),
                 size=int(s.total_wanted), done=int(s.total_wanted_done),
                 uploaded=int(s.all_time_upload), downloaded=int(s.all_time_download),
                 total=int(s.total_wanted), eta=int((s.total_wanted - s.total_wanted_done) / s.download_payload_rate)
                 if s.download_payload_rate > 0 and s.total_wanted > s.total_wanted_done else -1,
                 files=0, location=os.path.normpath(lesson.save_path))
        if s.has_metadata:
            try:
                ti = h.torrent_file()
                fs = ti.layout()
                d["video"] = os.path.basename(fs.file_path(pick_video(fs)))
                d["files"] = sum(1 for i in range(fs.num_files()) if not fs.file_flags(i) & lt.file_storage.flag_pad_file)
            except Exception:
                pass
        return d

    def snapshot(self) -> list[dict]:
        """All lessons, most recently opened/added first."""
        order = sorted(self.lessons.values(), key=lambda l: max(l.last_opened, l.added), reverse=True)
        return [self.status(l.id) for l in order]

    def totals(self) -> dict:
        s = self.ses.status()
        peers = sum(h.status().num_peers for h in self.handles.values() if h.is_valid())
        down_limit, up_limit = self.rate_limits()
        return {"down": int(s.payload_download_rate), "up": int(s.payload_upload_rate), "peers": peers,
                "paused": self.all_paused, "downLimit": down_limit, "upLimit": up_limit}

    # -- files of one lesson ----------------------------------------------------
    def files(self, lid: str) -> list[dict]:
        """Real files of a lesson (no pad files): path, size, bytes done, wanted, is the video."""
        h = self.handles.get(lid)
        if h is None or not h.is_valid():
            return []
        ti = h.torrent_file()
        if ti is None:
            return []
        fs = ti.layout()
        done = h.file_progress(flags=lt.torrent_handle.piece_granularity)
        prios = self._priorities(lid, h)
        video = pick_video(fs)
        out = []
        for i in range(fs.num_files()):
            if fs.file_flags(i) & lt.file_storage.flag_pad_file:
                continue
            size = fs.file_size(i)
            got = min(int(done[i]) if i < len(done) else 0, size)
            out.append({"index": i, "path": fs.file_path(i).replace("\\", "/"), "size": size, "done": got,
                        "progress": (got / size) if size else 1.0,
                        "wanted": (prios[i] if i < len(prios) else 4) > 0, "video": i == video})
        return out

    def set_file_wanted(self, lid: str, index: int, wanted: bool) -> None:
        """Skip (priority 0) or download a file. The video itself can't be skipped."""
        h = self.handles.get(lid)
        if h is None or not h.is_valid() or h.torrent_file() is None:
            return
        fs = h.torrent_file().layout()
        if not 0 <= index < fs.num_files() or index == pick_video(fs):
            return
        prios = self._priorities(lid, h)
        prios[index] = (7 if fs.file_path(index).lower().endswith(SUB_EXT) else 1) if wanted else 0
        h.prioritize_files(prios)
        self._prio_pending[lid] = prios
        self.request_resume(lid)

    def _priorities(self, lid: str, h: lt.torrent_handle) -> list[int]:
        # prioritize_files() is applied asynchronously: until libtorrent reports the new
        # priorities, answer with the ones we just set so the UI doesn't flicker back.
        actual = list(h.get_file_priorities())
        pending = self._prio_pending.get(lid)
        if pending is None:
            return actual
        if [p > 0 for p in actual] == [p > 0 for p in pending]:
            del self._prio_pending[lid]
            return actual
        return list(pending)

    # -- speed limits (bytes/s, 0 = no limit, up < 0 = don't upload) ----------------
    def set_rate_limits(self, down: int, up: int) -> None:
        """Limits internet traffic. Peers on the same LAN are not limited (libtorrent's local peer class),
        but up < 0 (don't upload) stops uploads to everyone."""
        was_off = upload_is_off(self.ses)
        self.ses.apply_settings({"download_rate_limit": max(0, int(down)), "upload_rate_limit": max(0, int(up))})
        set_upload_off(self.ses, int(up) < 0)
        if was_off and int(up) >= 0:
            # libtorrent never unchokes the peers it choked while uploads were off, so reconnect them
            for h in self.handles.values():
                if h.is_valid() and not h.status().flags & lt.torrent_flags.paused:
                    h.pause()
                    h.resume()

    def rate_limits(self) -> tuple[int, int]:
        s = self.ses.get_settings()
        up = -1 if upload_is_off(self.ses) else int(s["upload_rate_limit"])
        return int(s["download_rate_limit"]), up

    def folder_of(self, lid: str) -> str:
        lesson = self.lessons[lid]
        h = self.handles.get(lid)
        try:
            ti = h.torrent_file()
            if ti is not None:
                fs = ti.layout()
                first = fs.file_path(pick_video(fs))
                top = first.replace("\\", "/").split("/")[0]
                path = os.path.join(lesson.save_path, top)
                return path if os.path.isdir(path) else lesson.save_path
        except Exception:
            pass
        return lesson.save_path


def free_space(path: str) -> int:
    try:
        return shutil.disk_usage(path).free
    except OSError:
        return -1
