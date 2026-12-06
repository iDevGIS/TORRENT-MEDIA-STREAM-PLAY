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
