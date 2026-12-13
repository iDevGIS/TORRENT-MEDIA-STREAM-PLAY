"""A torrent with several videos (a series, a course): episode order, what gets downloaded, and
per-episode watch positions. Uses a torrent made here (see the scope note in CLAUDE.md)."""
from __future__ import annotations

import os

import libtorrent as lt

from p2pstream.engine.streamer import pick_video, plan_priorities, video_files
from p2pstream.engine import make_session
from test_engine import OFF, TEACHER_PORT, make_torrent, student_library, teacher, wait  # noqa: F401 (teacher: fixture)

MB = 1024 * 1024


def _series(root, sizes: dict[str, int]):
    show = root / "My Course"
    show.mkdir(parents=True)
    for name, size in sizes.items():
        (show / name).write_bytes(os.urandom(size))
    return show


def _index(fs, name):
    return next(i for i in range(fs.num_files()) if fs.file_path(i).replace("\\", "/").endswith("/" + name))


def test_episode_order_and_default_pick(tmp_path):
    show = _series(tmp_path, {"Part 10.mp4": 3 * MB, "Part 2.mp4": 3 * MB, "Part 1.mp4": 3 * MB,
                              "sample.mp4": 200_000, "Part 1.srt": 2_000, "notes.txt": 1_000})
    fs = make_torrent(str(show)).layout()
    names = [os.path.basename(fs.file_path(i)) for i in video_files(fs)]
    assert names == ["Part 1.mp4", "Part 2.mp4", "Part 10.mp4"]      # natural order, no sample
    e1, e2, e10 = (_index(fs, n) for n in names)
    assert pick_video(fs) == e1                                      # a series starts at episode 1
    assert pick_video(fs, e10) == e10
    assert pick_video(fs, _index(fs, "notes.txt")) == e1             # not a video: ignored

    prios = plan_priorities(fs, e1, [4] * fs.num_files())
    assert (prios[e1], prios[e2], prios[e10]) == (4, 1, 0)           # this one, the next one, not the rest
    assert prios[_index(fs, "Part 1.srt")] == 7
    assert plan_priorities(fs, e10, prios, wanted=[e1])[e1] == 1     # ticked in the details dialog
    assert plan_priorities(fs, e10, prios)[e2] == 0

    # a film with a short extra is not a series: the film plays
    film = tmp_path / "film"
    film.mkdir()
    (film / "A Extra.mp4").write_bytes(os.urandom(1 * MB))
    (film / "Film.mp4").write_bytes(os.urandom(6 * MB))
    ffs = make_torrent(str(film)).layout()
    assert os.path.basename(ffs.file_path(pick_video(ffs))) == "Film.mp4"

    # an album (music, no video): the tracks are the episodes, in name order, from track 1 whatever its size
    album = tmp_path / "album"
    album.mkdir()
    for name, size in {"10. Ten.flac": 3 * MB, "2. Two.flac": 1 * MB, "1. One.flac": 400_000,
                       "cover.jpg": 50_000}.items():
        (album / name).write_bytes(os.urandom(size))
    afs = make_torrent(str(album)).layout()
    assert [os.path.basename(afs.file_path(i)) for i in video_files(afs)] == ["1. One.flac", "2. Two.flac", "10. Ten.flac"]
    assert os.path.basename(afs.file_path(pick_video(afs))) == "1. One.flac"


def test_series_downloads_only_what_you_watch(tmp_path, teacher):
    show = _series(tmp_path / "teacher", {"Ep 1.mp4": 4 * MB + 111, "Ep 2.mp4": 4 * MB + 222,
                                          "Ep 3.mp4": 4 * MB + 333, "Ep 4.mp4": 4 * MB + 444})
    magnet = teacher(str(show))
    lib = student_library(tmp_path)        # 2 MB/s: the plan lands before much else arrives
    lesson, _ = lib.add(magnet)
    h = lib.handles[lesson.id]
    h.connect_peer(("127.0.0.1", TEACHER_PORT))
    wait(lambda: (lib.poll(), h.status().has_metadata)[1], 30, "metadata")
    fs = h.torrent_file().layout()
    e1, e2, e3, e4 = video_files(fs)

    # Without playing: episode 1 and 2 only
    wait(lambda: (lib.poll(), h.status().is_finished)[1], 60, "first two episodes")
    got = h.file_progress()
    assert got[e1] == fs.file_size(e1) and got[e2] == fs.file_size(e2)
    assert got[e3] < fs.file_size(e3) / 2 and got[e4] < fs.file_size(e4) / 2
    st = lib.status(lesson.id)
    assert (st["episodes"], st["episodeNo"], st["nextEpisode"], st["prevEpisode"]) == (4, 1, e2, -1)

    # Watch half of episode 1, then switch to episode 3: its own position starts at 0
    lib.set_position(lesson.id, 30.0, 100.0)
    assert lib.set_episode(lesson.id, e3)
    assert lib.lessons[lesson.id].position == 0.0
    wait(lambda: (lib.poll(), h.file_progress()[e3] == fs.file_size(e3))[1], 60, "episode 3")
    wait(lambda: (lib.poll(), h.file_progress()[e4] == fs.file_size(e4))[1], 60, "episode 4 (the next one)")
    st = lib.status(lesson.id)
    assert (st["episodeNo"], st["nextEpisode"], st["prevEpisode"]) == (3, e4, e2)

    # Episode 3 watched to the end; episode 1 kept its own position
    lib.set_position(lesson.id, 99.0, 100.0)
    eps = {e["index"]: e for e in lib.episodes(lesson.id)}
    assert eps[e3]["watched"] and eps[e3]["current"] and not eps[e1]["watched"]
    assert eps[e1]["position"] == 30.0
    assert not lib.lessons[lesson.id].watched                        # the series isn't finished
    lib.set_episode(lesson.id, e1)
    assert lib.episode_resume(lesson.id) == 30.0

    # Tick episode 4 while on episode 1: remembered (survives a restart through library.json)
    lib.set_file_wanted(lesson.id, e4, True)
    assert lib.lessons[lesson.id].wanted == [e4]
    lib.save_index()
    lib.shutdown()


def test_the_episode_you_watch_comes_first(tmp_path):
    """With a slow seeder, the episode being watched gets the bandwidth before the next one and before
    episodes ticked in the details dialog. Sequential download alone goes by piece order, so a ticked
    episode 1 used to be fetched before the episode 3 you were watching."""
    show = _series(tmp_path / "teacher", {f"Ep {n}.mp4": 6 * MB + n for n in range(1, 5)})
    t = lt.create_torrent(lt.list_files(str(show)), 256 * 1024)
    lt.set_piece_hashes(t, str(show.parent))
    ti = lt.torrent_info(t.generate())
    seeder = make_session(TEACHER_PORT, **OFF)
    pc = seeder.get_peer_class(lt.session.local_peer_class_id)
    pc["upload_limit"] = 1024 * 1024          # ~24 s for all four
    seeder.set_peer_class(lt.session.local_peer_class_id, pc)
    p = lt.add_torrent_params()
    p.ti = ti
    p.save_path = str(show.parent)
    sh = seeder.add_torrent(p)
    wait(lambda: sh.status().is_seeding, 60, "seeder ready")

    lib = student_library(tmp_path, limit=0)
    lesson, _ = lib.add(lt.make_magnet_uri(ti))
    h = lib.handles[lesson.id]
    h.connect_peer(("127.0.0.1", TEACHER_PORT))
    wait(lambda: (lib.poll(), h.status().has_metadata)[1], 30, "metadata")
    fs = h.torrent_file().layout()
    e1, e2, e3, e4 = video_files(fs)
    lib.set_file_wanted(lesson.id, e1, True)
    lib.set_episode(lesson.id, e3)
    st = lib.start_stream(lesson.id)
    st.setup()
    wait(lambda: (lib.poll(), h.file_progress()[e3] == fs.file_size(e3))[1], 60, "episode 3")
    got = h.file_progress()
    assert got[e1] < fs.file_size(e1) / 2, f"ticked episode 1 had {got[e1] / fs.file_size(e1):.0%} already"
    assert got[e2] <= 512 * 1024           # (a piece or two from before episode 3 was picked)
    lib.stop_stream()
    lib.shutdown()
    seeder.remove_torrent(sh)


def test_a_track_plays_when_its_neighbours_are_not_downloaded(tmp_path):
    """An older (v1) torrent has no padding: a track's first and last pieces also hold the end of the track
    before it and the start of the one after. libtorrent keeps the bytes of files that are not downloaded in
    its own .parts file, not in theirs, so reading the whole piece back to check it found nothing there and
    the track never played (an album in three folders, opened at a track in the middle)."""
    import threading
    album = tmp_path / "teacher" / "VA - Songs 1-3"
    data = {}
    for a in (1, 2, 3):
        d = album / f"VA - Songs {a} (2010)"
        d.mkdir(parents=True)
        (d / "cover.jpg").write_bytes(os.urandom(300_011))
        for n in range(1, 5):
            data[(a, n)] = os.urandom(900_000 + 1013 * (4 * a + n))
            (d / f"{n:02d}. เพลงที่ {n}.flac").write_bytes(data[(a, n)])
    t = lt.create_torrent(lt.list_files(str(album)), 256 * 1024, lt.create_torrent.v1_only)
    lt.set_piece_hashes(t, str(album.parent))
    ti = lt.torrent_info(t.generate())
    seeder = make_session(TEACHER_PORT, **OFF)
    pc = seeder.get_peer_class(lt.session.local_peer_class_id)
    pc["upload_limit"] = 1024 * 1024          # slow: the plan lands before the other tracks arrive
    seeder.set_peer_class(lt.session.local_peer_class_id, pc)
    p = lt.add_torrent_params()
    p.ti = ti
    p.save_path = str(album.parent)
    sh = seeder.add_torrent(p)
    wait(lambda: sh.status().is_seeding, 60, "seeder ready")

    lib = student_library(tmp_path, limit=0)
    lesson, _ = lib.add(lt.make_magnet_uri(ti))
    h = lib.handles[lesson.id]
    h.connect_peer(("127.0.0.1", TEACHER_PORT))
    wait(lambda: (lib.poll(), h.status().has_metadata)[1], 30, "metadata")
    fs = h.torrent_file().layout()
    tracks = video_files(fs)
    assert len(tracks) == 12
    pick = tracks[6]                                   # album 2, track 3: nothing around it is wanted yet
    assert fs.file_offset(pick) % (256 * 1024) and (fs.file_offset(pick) + fs.file_size(pick)) % (256 * 1024)
    lib.set_episode(lesson.id, pick)
    st = lib.start_stream(lesson.id)
    st.setup()
    got = bytearray()
    reader = threading.Thread(target=lambda: [got.extend(c) for c in st.read(0, st.size - 1)], daemon=True)
    reader.start()
    wait(lambda: (lib.poll(), not reader.is_alive())[1], 40, "the track read to its end")
    assert bytes(got) == data[(2, 3)]
    assert h.file_progress()[tracks[5]] < fs.file_size(tracks[5])      # the track before it was not fetched
    lib.stop_stream()
    lib.shutdown()
    seeder.remove_torrent(sh)


def test_tracks_open_after_the_tracks_around_them(tmp_path):
    """A track opened after its neighbours: the pieces it shares with them are here already, its part of them
    kept in libtorrent's .parts file. Moving that part into the track's own file read past the end of the
    .parts file when the piece's slot was the last one and not full: "file too short", the torrent stopped
    with an error, the track's file stayed empty and nothing played (about every second time here)."""
    import threading
    album = tmp_path / "teacher" / "VA - Songs 1-3"
    data = {}
    for a in (1, 2, 3):
        d = album / f"VA - Songs {a} (2010)"
        d.mkdir(parents=True)
        (d / "cover.jpg").write_bytes(os.urandom(300_011))
        for n in range(1, 9):
            data[(a, n)] = os.urandom(900_000 + 1013 * (4 * a + n))
            (d / f"{n:02d}. เพลงที่ {n}.flac").write_bytes(data[(a, n)])
    t = lt.create_torrent(lt.list_files(str(album)), 256 * 1024, lt.create_torrent.v1_only)
    lt.set_piece_hashes(t, str(album.parent))
    ti = lt.torrent_info(t.generate())
    seeder = make_session(TEACHER_PORT, **OFF)
    pc = seeder.get_peer_class(lt.session.local_peer_class_id)
    pc["upload_limit"] = 1024 * 1024          # slow: pieces are still on their way when the next track opens
    seeder.set_peer_class(lt.session.local_peer_class_id, pc)
    p = lt.add_torrent_params()
    p.ti = ti
    p.save_path = str(album.parent)
    sh = seeder.add_torrent(p)
    wait(lambda: sh.status().is_seeding, 60, "seeder ready")

    lib = student_library(tmp_path, limit=0)
    lesson, _ = lib.add(lt.make_magnet_uri(ti))
    h = lib.handles[lesson.id]
    h.connect_peer(("127.0.0.1", TEACHER_PORT))
    wait(lambda: (lib.poll(), h.status().has_metadata)[1], 30, "metadata")
    tracks = video_files(h.torrent_file().layout())
    assert len(tracks) == 24
    for k, name in ((10, (2, 3)), (14, (2, 7)), (12, (2, 5))):     # track 5 comes after 3 (and 4, the next one) and 7
        lib.set_episode(lesson.id, tracks[k])
        st = lib.start_stream(lesson.id)
        st.setup()
        got = bytearray()
        reader = threading.Thread(target=lambda: [got.extend(c) for c in st.read(0, st.size - 1)], daemon=True)
        reader.start()
        wait(lambda: (lib.poll(), not reader.is_alive())[1], 30, f"track {name} read to its end")
        assert bytes(got) == data[name]
        assert not lib.errors
        lib.stop_stream()
    lib.shutdown()
    seeder.remove_torrent(sh)
