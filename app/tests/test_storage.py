"""Storage: the space limit pauses downloads (and lets them go on when raised), and a new folder can take
the videos you already have. Uses a torrent made here (see the scope note in CLAUDE.md)."""
from __future__ import annotations

import os

from test_engine import TEACHER_PORT, student_library, teacher, wait  # noqa: F401 (teacher: fixture)

MB = 1024 * 1024


def test_space_limit_pauses_and_resumes(tmp_path, teacher):
    src = tmp_path / "teacher" / "Big Video.mp4"
    src.parent.mkdir(parents=True)
    src.write_bytes(os.urandom(12 * MB + 123))
    magnet = teacher(str(src))
    lib = student_library(tmp_path)          # 2 MB/s
    lib.set_storage_limit(3 * MB)
    lesson, _ = lib.add(magnet)
    h = lib.handles[lesson.id]
    h.connect_peer(("127.0.0.1", TEACHER_PORT))

    wait(lambda: (lib.poll(), lib.status(lesson.id)["state"] == "full")[1], 30, "the limit to pause it")
    assert lib.totals()["full"] and lib.totals()["storageLimit"] == 3 * MB
    got = lib.used_bytes()
    assert 3 * MB <= got < 12 * MB
    for _ in range(10):                      # it stays paused
        lib.poll()
    assert lib.status(lesson.id)["state"] == "full"

    lib.set_storage_limit(0)                 # no limit: it goes on and finishes
    wait(lambda: (lib.poll(), h.status().is_seeding)[1], 60, "the rest after lifting the limit")
    assert lib.status(lesson.id)["state"] != "full"

    lib.set_storage_limit(1 * MB)            # finished videos keep sharing under a limit
    lib.poll()
    assert lib.status(lesson.id)["state"] != "full" and not lib.full_paused
    lib.shutdown()


def test_move_to_another_folder(tmp_path, teacher):
    src = tmp_path / "teacher" / "Clip.mp4"
    src.parent.mkdir(parents=True)
    src.write_bytes(os.urandom(2 * MB + 77))
    magnet = teacher(str(src))
    lib = student_library(tmp_path)
    lesson, _ = lib.add(magnet)
    h = lib.handles[lesson.id]
    h.connect_peer(("127.0.0.1", TEACHER_PORT))
    wait(lambda: (lib.poll(), h.status().is_seeding)[1], 30, "download")
    old = lib.lessons[lesson.id].save_path

    with_bad = tmp_path / "a-file"
    with_bad.write_text("x")
    try:
        lib.set_download_dir(str(with_bad / "videos"))
        raise AssertionError("a folder inside a file can't be used")
    except OSError:
        pass

    new = tmp_path / "Other Drive" / "Videos"
    assert lib.set_download_dir(str(new), move=True) == 1
    assert lib.status(lesson.id)["state"] == "moving"
    wait(lambda: (lib.poll(), lesson.id not in lib.moving)[1], 30, "the move")
    assert os.path.normcase(lib.lessons[lesson.id].save_path) == os.path.normcase(str(new))
    assert (new / "Clip.mp4").stat().st_size == 2 * MB + 77
    assert not os.path.exists(os.path.join(old, "Clip.mp4"))
    assert lib.download_dir == str(new)
    lib.shutdown()


def test_one_video_has_its_own_speed_limit(tmp_path, teacher):
    """A video's own limit holds it back, LAN peers included (the limits for all videos skip those); 0 sets it
    back to the limits for all videos. It is kept in library.json."""
    import json
    import time

    src = tmp_path / "teacher" / "Lecture.mp4"
    src.parent.mkdir(parents=True)
    src.write_bytes(os.urandom(6 * MB + 5))
    magnet = teacher(str(src))
    lib = student_library(tmp_path, limit=0)          # no limit for all videos, LAN speed
    lesson, _ = lib.add(magnet)
    lib.set_lesson_limits(lesson.id, 256 * 1024, 128 * 1024)
    h = lib.handles[lesson.id]
    assert h.download_limit() == 256 * 1024 and h.upload_limit() == 128 * 1024
    rec = json.load(open(lib.index_path, encoding="utf-8"))["lessons"][0]
    assert (rec["down_limit"], rec["up_limit"]) == (256 * 1024, 128 * 1024)
    assert lib.status(lesson.id)["down_limit"] == 256 * 1024

    h.connect_peer(("127.0.0.1", TEACHER_PORT))
    wait(lambda: (lib.poll(), h.status().total_done > 0)[1], 30, "the first bytes")
    t0, d0 = time.monotonic(), h.status().total_done
    time.sleep(3)
    rate = (h.status().total_done - d0) / (time.monotonic() - t0)
    assert rate < 256 * 1024 * 1.6, rate                 # held back (a LAN peer is never held by the overall limit)
    assert not h.status().is_seeding

    lib.set_lesson_limits(lesson.id, 0, 0)               # back to the limits for all videos: none here
    assert h.download_limit() <= 0 and h.upload_limit() <= 0
    wait(lambda: (lib.poll(), h.status().is_seeding)[1], 20, "the rest at LAN speed")
    lib.shutdown()


def test_the_number_of_peers_is_limited_for_all_videos_and_for_one(tmp_path, teacher):
    """The most peers at once: libtorrent's connections_limit for every video, max_connections for one
    (kept in library.json and set again when the library is opened)."""
    import json

    from p2pstream.engine.library import PEERS_STANDARD
    src = tmp_path / "teacher" / "Lecture.mp4"
    src.parent.mkdir(parents=True)
    src.write_bytes(os.urandom(MB + 5))
    magnet = teacher(str(src))
    lib = student_library(tmp_path, limit=0)
    assert lib.peer_limit() == 0 and lib.totals()["peerLimit"] == 0            # nothing set: libtorrent's own number
    assert lib.ses.get_settings()["connections_limit"] == PEERS_STANDARD == lib.totals()["peerStandard"]
    lib.set_peer_limit(50)
    assert lib.ses.get_settings()["connections_limit"] == 50 and lib.totals()["peerLimit"] == 50
    lib.set_peer_limit(1)                                                       # libtorrent takes no fewer than 2
    assert lib.peer_limit() == 2
    lib.set_peer_limit(0)
    assert lib.ses.get_settings()["connections_limit"] == PEERS_STANDARD and lib.peer_limit() == 0

    lesson, _ = lib.add(magnet)
    h = lib.handles[lesson.id]
    free = h.max_connections()                                                  # no number of its own
    assert free > 100000 and lib.status(lesson.id)["peer_limit"] == 0
    lib.set_lesson_peer_limit(lesson.id, 10)
    assert h.max_connections() == 10 and lib.status(lesson.id)["peer_limit"] == 10
    assert json.load(open(lib.index_path, encoding="utf-8"))["lessons"][0]["peer_limit"] == 10
    lib.set_lesson_limits(lesson.id, 64 * 1024, 0)                              # a speed limit leaves it alone
    assert h.max_connections() == 10
    lib.set_lesson_peer_limit(lesson.id, 1)
    assert h.max_connections() == 2
    lib.set_lesson_peer_limit(lesson.id, 10)

    h.connect_peer(("127.0.0.1", TEACHER_PORT))                                 # and it still downloads
    wait(lambda: (lib.poll(), h.status().is_seeding)[1], 30, "the video with a limit of 10 peers")
    lib.shutdown()

    again = student_library(tmp_path, limit=0)                                  # opened again: the video's number is back
    again.load()
    assert again.lessons[lesson.id].peer_limit == 10
    wait(lambda: lesson.id in again.handles and again.handles[lesson.id].is_valid(), 10, "the video again")
    assert again.handles[lesson.id].max_connections() == 10
    again.set_lesson_peer_limit(lesson.id, 0)
    assert again.handles[lesson.id].max_connections() == free
    again.shutdown()


def test_start_one_while_everything_is_paused(tmp_path, teacher):
    """Pause everything, then start one video from its card: that one runs, the others stay paused (one by one),
    and a video paused by hand before stays paused too."""
    mags = []
    for name in ("One.mp4", "Two.mp4", "Three.mp4"):
        src = tmp_path / "teacher" / name
        src.parent.mkdir(parents=True, exist_ok=True)
        src.write_bytes(os.urandom(MB + 11))
        mags.append(teacher(str(src)))
    lib = student_library(tmp_path)
    one, two, three = (lib.add(m)[0].id for m in mags)
    lib.set_paused(three, True)               # paused by hand before
    lib.set_all_paused(True)
    lib.poll()
    assert all(lib.status(i)["state"] == "paused" for i in (one, two, three))

    lib.set_paused(one, False)                # its card's play button
    lib.poll()
    assert not lib.all_paused
    assert not lib.lessons[one].paused and lib.status(one)["state"] != "paused"
    assert lib.lessons[two].paused and lib.status(two)["state"] == "paused"
    assert lib.lessons[three].paused and lib.status(three)["state"] == "paused"
    lib.shutdown()
