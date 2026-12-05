"""
Offline engine tests (no internet). A "teacher" session seeds a file it made
itself; the student library joins by magnet only, over localhost.

    cd app
    python -m pytest -q
"""
from __future__ import annotations

import os
import shutil
import subprocess
import time
import urllib.request

import libtorrent as lt
import pytest

from p2pstream.engine import Library, SourceError, make_session, parse_source
from p2pstream.engine.session import set_local_download_limit

OFF = dict(enable_dht=False, enable_lsd=False, enable_upnp=False, enable_natpmp=False)
TEACHER_PORT = 46893


def make_torrent(src: str) -> lt.torrent_info:
    t = lt.create_torrent(lt.list_files(src))
    t.set_creator("P2P Stream Play tests")
    lt.set_piece_hashes(t, os.path.dirname(src))
    return lt.torrent_info(t.generate())


def wait(pred, timeout, what):
    end = time.time() + timeout
    while not pred():
        assert time.time() < end, f"timeout: {what}"
        time.sleep(0.1)


@pytest.fixture
def teacher(tmp_path):
    """Seeds a given file. Yields a function src -> magnet."""
    ses = make_session(TEACHER_PORT, **OFF)
    handles = []

    def share(src: str) -> str:
        ti = make_torrent(src)
        p = lt.add_torrent_params()
        p.ti = ti
        p.save_path = os.path.dirname(src)
        h = ses.add_torrent(p)
        handles.append(h)
        wait(lambda: h.status().is_seeding, 60, "teacher seeding")
        return lt.make_magnet_uri(ti)

    yield share
    for h in handles:
        ses.remove_torrent(h)
    del ses


def student_library(tmp_path, port=46894, limit=2 * 1024 * 1024):
    ses = make_session(port, **OFF)
    if limit:
        set_local_download_limit(ses, limit)
    lib = Library(ses, str(tmp_path / "data"), str(tmp_path / "Videos"))
    return lib


def fetch(url, start, end):
    req = urllib.request.Request(url, headers={"Range": f"bytes={start}-{end}"})
    with urllib.request.urlopen(req, timeout=60) as r:
        assert r.status == 206, r.status
        return r.read()


# ---------------------------------------------------------------------------

def test_parse_source_errors(tmp_path):
    for src, code in [("", "empty"), ("   ", "empty"), ("hello", "not_magnet"),
                      ("https://example.com/x", "not_magnet"),
                      (str(tmp_path / "missing.torrent"), "not_found")]:
        with pytest.raises(SourceError) as e:
            parse_source(src)
        assert e.value.code == code, (src, e.value.code)
    bad = tmp_path / "bad.torrent"
    bad.write_bytes(b"not bencode")
    with pytest.raises(SourceError) as e:
        parse_source(str(bad))
    assert e.value.code == "bad_torrent"
    atp = parse_source("  magnet:?xt=urn:btih:dd8255ecdc7ca55fb0bbf81323d87062db1f6d1c&dn=Big+Buck+Bunny ")
    assert atp.name == "Big Buck Bunny"


def test_stream_by_magnet_while_downloading(tmp_path, teacher):
    src_dir = tmp_path / "teacher"
    src_dir.mkdir()
    src = src_dir / "lesson.mp4"
    data = os.urandom(40 * 1024 * 1024 + 12345)  # odd size -> partial last piece
    src.write_bytes(data)
    magnet = teacher(str(src))

    lib = student_library(tmp_path)
    lesson, new = lib.add(magnet)
    assert new
    assert lib.add(magnet) == (lesson, False)       # same lesson twice -> no duplicate
    v1_only = "magnet:?xt=" + magnet.split("xt=")[1].split("&")[0]   # btih only
    assert lib.add(v1_only) == (lesson, False)
    lib.handles[lesson.id].connect_peer(("127.0.0.1", TEACHER_PORT))
    st = lib.start_stream(lesson.id)
    wait(st.has_metadata, 30, "metadata via magnet")
    st.setup()
    url = st.serve()
    assert "/v/" in url and st.token in url
    wait(st.head_ready, 60, "head + tail")
    h = lib.handles[lesson.id]
    # The tail must be rushed, not reached by sequential download at the very end.
    assert h.status().progress < 0.5, f"head + tail only after {h.status().progress:.0%} downloaded"

    checks = [(0, 65535), (len(data) - 50000, len(data) - 1),
              (25_000_000, 25_300_000), (10_000_000, 10_000_999)]
    seen_partial = False
    for a, b in checks:
        seen_partial |= h.status().progress < 0.9
        assert fetch(url, a, b) == data[a:b + 1], f"mismatch at {a}-{b}"
    assert seen_partial, "the download finished before the range checks; nothing was streamed"

    req = urllib.request.Request(url, headers={"Range": "bytes=-1000"})
    assert urllib.request.urlopen(req).read() == data[-1000:]
    req = urllib.request.Request(url, headers={"Range": f"bytes={len(data)}-"})
    with pytest.raises(urllib.error.HTTPError) as e:
        urllib.request.urlopen(req)
    assert e.value.code == 416
    bad = url.replace(st.token, "wrong-token")
    with pytest.raises(urllib.error.HTTPError) as e:
        urllib.request.urlopen(bad)
    assert e.value.code == 404

    segs = st.segments()
    assert segs and all(0 <= a < b <= 1 for a, b in segs)
    assert len(st.cells(100)) == 100

    s = lib.status(lesson.id)
    assert s["state"] in ("downloading", "seeding") and s["video"] == "lesson.mp4"
    lib.stop_stream()


def test_tail_is_rushed_from_a_slow_seeder(tmp_path):
    """head_ready needs the last piece, and it must be rushed. Before the 1.0.1 fix, when the torrent was
    already downloading before the player opened it, the tail's one-time deadlines were lost, so with a
    slow seeder playback waited for sequential download to reach the end of the file."""
    src_dir = tmp_path / "teacher"
    src_dir.mkdir()
    src = src_dir / "big.mov"
    src.write_bytes(os.urandom(48 * 1024 * 1024))
    t = lt.create_torrent(lt.list_files(str(src)), 256 * 1024)
    lt.set_piece_hashes(t, str(src_dir))
    ti = lt.torrent_info(t.generate())
    seeder = make_session(TEACHER_PORT, **OFF)
    pc = seeder.get_peer_class(lt.session.local_peer_class_id)
    pc["upload_limit"] = 600 * 1024          # ~80 s for the whole file
    seeder.set_peer_class(lt.session.local_peer_class_id, pc)
    p = lt.add_torrent_params()
    p.ti = ti
    p.save_path = str(src_dir)
    sh = seeder.add_torrent(p)
    wait(lambda: sh.status().is_seeding, 60, "seeder ready")

    lib = student_library(tmp_path, limit=0)
    lesson, _ = lib.add(lt.make_magnet_uri(ti))
    h = lib.handles[lesson.id]
    h.connect_peer(("127.0.0.1", TEACHER_PORT))
    wait(lambda: h.status().has_metadata, 30, "metadata")
    time.sleep(5)                              # downloading for a while before the player opens it
    st = lib.start_stream(lesson.id)
    st.setup()
    wait(st.head_ready, 30, "head + tail from a slow seeder")
    assert h.status().progress < 0.5, f"head + tail only after {h.status().progress:.0%} downloaded"
    lib.stop_stream()
    seeder.remove_torrent(sh)


def test_resume_data_survives_restart(tmp_path, teacher):
    src_dir = tmp_path / "teacher"
    src_dir.mkdir()
    src = src_dir / "short.mp4"
    src.write_bytes(os.urandom(3 * 1024 * 1024))
    magnet = teacher(str(src))

    lib = student_library(tmp_path, port=46895, limit=0)
    lesson, _ = lib.add(magnet)
    h = lib.handles[lesson.id]
    h.connect_peer(("127.0.0.1", TEACHER_PORT))

    def done():
        lib.poll()
        return h.status().is_seeding
    wait(done, 60, "student finished")
    lib.set_position(lesson.id, 30.0, 100.0)
    lib.shutdown()
    assert os.path.exists(lib._resume_path(lesson.id))
    # Keep the old session object alive: comparing id()s fails at random once it is freed,
    # because Python can give the new session the same address.
    old_ses = lib.ses
    del lib

    # Fresh session: comes back with metadata (no peers needed) and seeds again.
    lib2 = student_library(tmp_path, port=46896, limit=0)
    assert lib2.ses is not old_ses
    del old_ses
    lib2.load()
    assert list(lib2.lessons) == [lesson.id]
    h2 = lib2.handles[lesson.id]
    wait(lambda: h2.status().has_metadata, 5, "metadata from resume data")
    wait(lambda: lib2.status(lesson.id)["state"] == "seeding", 30, "seeding after restart")
    assert lib2.lessons[lesson.id].position == 30.0
    assert lib2.lessons[lesson.id].name == "short.mp4"

    # Thumbnail: none until the player saves one; a file: URL with a cache-busting stamp after.
    assert lib2.status(lesson.id)["thumb"] == ""
    thumb = lib2.thumb_path(lesson.id)
    with open(thumb, "wb") as f:
        f.write(b"\xff\xd8 not really a jpeg")
    url = lib2.status(lesson.id)["thumb"]
    assert url.startswith("file:///") and "?v=" in url and url.split("?")[0].endswith(lesson.id + ".jpg")

    lib2.remove(lesson.id, delete_files=True)
    assert not lib2.lessons and not os.path.exists(lib2._resume_path(lesson.id))
    assert not os.path.exists(thumb)


def test_files_skip_and_speed_limits(tmp_path, teacher):
    """Details dialog: list the files, skip one, and set speed limits."""
    folder = tmp_path / "teacher" / "Lesson 2"
    folder.mkdir(parents=True)
    (folder / "lesson2.mp4").write_bytes(os.urandom(2 * 1024 * 1024))
    (folder / "lesson2.th.srt").write_bytes(b"1\n00:00:01,000 --> 00:00:02,000\nhi\n")
    (folder / "handout.pdf").write_bytes(os.urandom(1024 * 1024))
    magnet = teacher(str(folder))

    lib = student_library(tmp_path, port=46898, limit=256 * 1024)   # slow, so the skip lands first
    lesson, _ = lib.add(magnet)
    h = lib.handles[lesson.id]
    h.connect_peer(("127.0.0.1", TEACHER_PORT))
    wait(lambda: h.status().has_metadata, 30, "metadata")

    files = {os.path.basename(f["path"]): f for f in lib.files(lesson.id)}
    assert set(files) == {"lesson2.mp4", "lesson2.th.srt", "handout.pdf"}   # no .pad files
    assert files["lesson2.mp4"]["video"] and not files["handout.pdf"]["video"]
    assert all(f["wanted"] for f in files.values())
    assert lib.status(lesson.id)["files"] == 3

    # the video can't be skipped; the handout can
    lib.set_file_wanted(lesson.id, files["lesson2.mp4"]["index"], False)
    lib.set_file_wanted(lesson.id, files["handout.pdf"]["index"], False)
    files = {os.path.basename(f["path"]): f for f in lib.files(lesson.id)}
    assert files["lesson2.mp4"]["wanted"] and not files["handout.pdf"]["wanted"]

    def finished():
        lib.poll()
        return h.status().is_finished
    wait(finished, 60, "finished without the skipped file")
    st = lib.status(lesson.id)
    assert st["size"] < 2 * 1024 * 1024 + 1024 * 1024        # total_wanted leaves the handout out
    files = {os.path.basename(f["path"]): f for f in lib.files(lesson.id)}
    assert files["lesson2.mp4"]["progress"] == 1.0 and files["lesson2.th.srt"]["progress"] == 1.0

    lib.set_rate_limits(5 * 1024 * 1024, 512 * 1024)
    t = lib.totals()
    assert (t["downLimit"], t["upLimit"]) == (5 * 1024 * 1024, 512 * 1024)
    lib.set_rate_limits(0, 0)
    assert lib.rate_limits() == (0, 0)
    lib.set_rate_limits(0, -1)                                  # don't upload
    assert lib.rate_limits() == (0, -1) and lib.totals()["upLimit"] == -1
    lib.set_rate_limits(0, 0)
    assert lib.rate_limits() == (0, 0)
    lib.remove(lesson.id, delete_files=True)


def test_dont_upload_stops_lan_peers(tmp_path):
    """"Don't upload" (up < 0) must stop uploads to LAN peers too, which skip libtorrent's rate limits and
    unchoke slots by default, and uploads must start again when it is switched off."""
    seed_dir = tmp_path / "seeder"
    (seed_dir / "Videos").mkdir(parents=True)
    src = seed_dir / "Videos" / "film.mp4"
    src.write_bytes(os.urandom(64 * 1024 * 1024))
    t = lt.create_torrent(lt.list_files(str(src)), 256 * 1024)
    lt.set_piece_hashes(t, str(src.parent))
    torrent = tmp_path / "film.torrent"
    torrent.write_bytes(lt.bencode(t.generate()))
    seeder = Library(make_session(46895, **OFF), str(seed_dir / "data"), str(seed_dir / "Videos"))
    sl, _ = seeder.add(str(torrent))
    sh = seeder.handles[sl.id]
    wait(lambda: sh.status().is_seeding, 60, "seeder ready")

    lib = student_library(tmp_path)                           # 2 MB/s, about 32 s for the whole file
    lesson, _ = lib.add(str(torrent))
    h = lib.handles[lesson.id]
    h.connect_peer(("127.0.0.1", 46895))
    got = lambda: h.status().total_wanted_done                  # noqa: E731
    wait(lambda: got() > 0, 30, "download starts")

    seeder.set_rate_limits(0, -1)
    time.sleep(3)                                               # let requests already in flight land
    stalled = got()
    time.sleep(5)
    assert got() == stalled, "the seeder still uploads to a LAN peer"
    assert h.status().progress < 0.5

    seeder.set_rate_limits(0, 0)
    wait(lambda: got() > stalled, 20, "uploads start again")
    lib.remove(lesson.id, delete_files=True)
    seeder.remove(sl.id, delete_files=False)


FFMPEG = shutil.which("ffmpeg")


@pytest.mark.skipif(FFMPEG is None, reason="ffmpeg is needed to make a real test video")
def test_mpv_plays_and_seeks_the_stream(tmp_path, teacher):
    import mpv

    src_dir = tmp_path / "teacher"
    src_dir.mkdir()
    src = src_dir / "lesson.mp4"
    subprocess.run([FFMPEG, "-v", "error", "-y",
                    "-f", "lavfi", "-i", "testsrc2=size=640x360:rate=25:duration=60",
                    "-f", "lavfi", "-i", "sine=frequency=440:duration=60",
                    "-c:v", "libx264", "-preset", "veryfast", "-b:v", "2M", "-pix_fmt", "yuv420p",
                    "-c:a", "aac", "-shortest", str(src)], check=True)  # moov at the end on purpose
    magnet = teacher(str(src))

    lib = student_library(tmp_path, port=46897, limit=400 * 1024)
    lesson, _ = lib.add(magnet)
    lib.handles[lesson.id].connect_peer(("127.0.0.1", TEACHER_PORT))
    st = lib.start_stream(lesson.id)
    wait(st.has_metadata, 30, "metadata")
    st.setup()
    url = st.serve()
    wait(st.head_ready, 60, "head + tail")

    p = mpv.MPV(vo="null", ao="null", network_timeout=120, keep_open="yes")
    try:
        p.play(url)
        p.wait_until_playing(timeout=60) if hasattr(p, "wait_until_playing") else None
        wait(lambda: (p.duration or 0) > 55, 60, "mpv read the duration")
        target = st.first + int((st.last - st.first) * 46 / 60)   # piece around 0:46
        assert not st._have(target), "the seek target is already downloaded; nothing to test"
        p.seek(45, "absolute")
        wait(lambda: (p.time_pos or 0) > 45.5, 90, "playback after seeking ahead")
    finally:
        p.terminate()
        lib.stop_stream()
