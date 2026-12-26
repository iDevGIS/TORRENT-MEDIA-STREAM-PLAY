"""The user's own files in the library with no torrent (engine/local.py): what a media folder is read as, playing
from it, and that the files are never touched."""
from __future__ import annotations

import json
import os
import urllib.request

import libtorrent as lt
import pytest

from p2pstream.engine import local
from p2pstream.engine.library import Library, SourceError
from test_engine import wait

BIG = 200 * 1024


def put(root, *names, size=BIG):
    for n in names:
        p = root / n
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(os.urandom(size))


def library(tmp_path, monkeypatch=None) -> Library:
    ses = lt.session({"listen_interfaces": "127.0.0.1:0", "enable_dht": False, "enable_lsd": False,
                      "enable_upnp": False, "enable_natpmp": False})
    lib = Library(ses, str(tmp_path / "data"), str(tmp_path / "downloads"))
    lib._want_card = lambda lid: None           # these files are noise: no pictures to take
    lib._want_frame = lambda *a: None
    return lib


def looked(lib, times=1):
    """Until the scan under way has been taken in; its events."""
    events = []
    wait(lambda: (events.extend(lib.poll()), not lib._scanning and not lib._scans)[1], 20, "the folder to be read")
    return events


def names(root, skip=frozenset()):
    return {i.name: sorted(p.replace("\\", "/") for p, _ in i.files) for i in local.scan(str(root), skip)[0]}


def test_what_a_folder_is_read_as(tmp_path):
    m = tmp_path / "Media"
    put(m, "Big Buck Bunny.mp4", "Sintel.mkv", "12 Angry Men.mkv", "21 Jump Street.mkv",         # films side by side
        "The Show S01E01.mkv", "The Show S01E02.mkv",                                       # a show among them
        "Avatar (2009)/movie.mkv", "Avatar (2009)/Extras/making of.mkv",
        "Long Show/Season 1/Ep 1.mkv", "Long Show/Season 1/Ep 2.mkv", "Long Show/Season 2/Ep 1.mkv",
        "Course/01 Intro.mp4", "Course/02 Basics.mp4", "Course/10 End.mp4",
        "Films/One (2001).mkv", "Films/Two (2002).mkv",
        "Artist/Album/01 A.flac", "Artist/Album/02 B.flac", "Artist/Album/cover.jpg",
        ".hidden/no.mkv", "notes/readme.txt")
    put(m, "Sintel.th.srt", "code/app.ts", size=100)
    got = names(m)
    assert got == {
        "Big Buck Bunny.mp4": ["Big Buck Bunny.mp4"], "Sintel.mkv": ["Sintel.mkv", "Sintel.th.srt"],
        "12 Angry Men.mkv": ["12 Angry Men.mkv"], "21 Jump Street.mkv": ["21 Jump Street.mkv"],
        "The Show": ["The Show S01E01.mkv", "The Show S01E02.mkv"],
        "Avatar (2009)": ["movie.mkv"],
        "Long Show": ["Season 1/Ep 1.mkv", "Season 1/Ep 2.mkv", "Season 2/Ep 1.mkv"],
        "Course": ["01 Intro.mp4", "02 Basics.mp4", "10 End.mp4"],
        "One (2001).mkv": ["One (2001).mkv"], "Two (2002).mkv": ["Two (2002).mkv"],
        "Album": ["01 A.flac", "02 B.flac", "cover.jpg"]}
    skip = {os.path.normcase(str(m / "Sintel.mkv"))}
    assert "Sintel.mkv" not in names(m, skip)               # a torrent's own download
    assert local.scan(str(tmp_path / "nothing")) is None


def test_a_file_plays_from_where_it_is_and_is_never_deleted(tmp_path):
    put(tmp_path, "Home Video.mp4")
    put(tmp_path, "Home Video.en.srt", "Other.srt", "text.txt", size=50)
    src = tmp_path / "Home Video.mp4"
    lib = library(tmp_path)
    with pytest.raises(SourceError) as e:
        lib.add_file(str(tmp_path / "text.txt"))
    assert e.value.code == "not_media"
    lesson, new = lib.add_file(str(src))
    assert new and lib.add_file(str(src)) == (lesson, False)
    s = lib.status(lesson.id)
    assert (s["state"], s["progress"], s["title"], s["files"], s["size"]) == ("local", 1.0, "Home Video", 2, BIG)
    json.dumps(s)
    assert lib.used_bytes() == 0 and lib.magnet_link(lesson.id) == "" and lib.peers(lesson.id)[0]["rows"] == []
    assert lib.file_on_disk(lesson.id) == str(src)
    lib.set_paused(lesson.id, True)
    lib.set_rate_limits(1000, -1), lib.set_rate_limits(0, 0), lib.set_lesson_limits(lesson.id, 5, 5)
    assert lib.status(lesson.id)["state"] == "local"

    st = lib.start_stream(lesson.id)
    st.setup()
    assert st.head_ready() and st.segments() == [[0, 1]] and st.cells(4) == [2] * 4
    assert [os.path.basename(p) for p in st.subtitle_paths()] == ["Home Video.en.srt"]
    data = src.read_bytes()
    url = st.serve()
    assert urllib.request.urlopen(url).read() == data
    part = urllib.request.urlopen(urllib.request.Request(url, headers={"Range": "bytes=70000-150000"}))
    assert part.status == 206 and part.read() == data[70000:150001]
    lib.set_position(lesson.id, 42, 100)
    lib.shutdown()

    again = library(tmp_path)               # kept across a restart, with its position
    again.load()
    assert again.lessons[lesson.id].position == 42 and again.status(lesson.id)["state"] == "local"
    os.rename(src, tmp_path / "x.bak")
    again.rescan(), looked(again)
    assert again.status(lesson.id)["state"] == "away"
    with pytest.raises(FileNotFoundError):
        again.start_stream(lesson.id).setup()
    os.rename(tmp_path / "x.bak", src)
    again.rescan(), looked(again)
    assert again.status(lesson.id)["state"] == "local"
    again.remove(lesson.id, delete_files=True)
    assert src.read_bytes() == data and not again.lessons
    again.shutdown()


def test_a_media_folder_is_followed(tmp_path):
    m = tmp_path / "Media"
    put(m, "Show/Show S01E02.mkv", "Show/Show S01E03.mkv", "Film.mkv", "Other.mkv")
    lib = library(tmp_path)
    assert lib.add_folder(str(tmp_path / "no")) == "folder_gone"
    assert lib.add_folder(str(m)) == ""
    assert ("folder", str(m), "3") in looked(lib)
    by = {l.name: l.id for l in lib.lessons.values()}
    show, film = by["Show"], by["Film.mkv"]
    lib.set_episode(show, 1)
    lib.set_position(show, 30, 100)

    put(m, "Show/Show S01E01.mkv", "New.mkv")              # new files come in; an episode keeps its number
    os.remove(m / "Film.mkv")
    lib.remove(by["Other.mkv"])
    lib.rescan(), looked(lib)
    assert {l.name for l in lib.lessons.values()} == {"Show", "New.mkv"} and (m / "Other.mkv").exists()
    eps = lib.episodes(show)
    assert [(e["index"], e["title"], e["position"]) for e in eps] == [(2, "S01E01", 0), (0, "S01E02", 0), (1, "S01E03", 30)]
    assert lib.current_video(show) == 1
    os.remove(m / "Show" / "Show S01E02.mkv")
    lib.rescan(), looked(lib)
    assert [e["index"] for e in lib.episodes(show)] == [2, 1]

    os.rename(m, tmp_path / "off")          # the drive is unplugged: the videos wait, with their positions
    lib.rescan(), looked(lib)
    assert lib.media_folders()[0]["state"] == "away" and lib.status(show)["state"] == "away"
    os.rename(tmp_path / "off", m)
    lib.rescan(), looked(lib)
    assert lib.status(show)["state"] == "local" and lib.lessons[show].episodes["1"]["p"] == 30
    lib.save_index()

    again = library(tmp_path)
    again.load()
    assert again.media_folders()[0]["count"] == 2
    again.rescan(), looked(again)
    assert len(again.lessons) == 2          # what was removed by hand stays out
    again.add_folder(str(m)), looked(again)
    assert len(again.lessons) == 3          # until the folder is asked for again
    again.remove_folder(str(m)), looked(again)
    assert not again.lessons and not again.folders and (m / "New.mkv").exists()
    again.shutdown()
    lib.shutdown()


def test_a_phone_plays_an_episode_from_a_media_folder(tmp_path):
    from p2pstream.deck.host import LibraryHost
    from p2pstream.deck.phones import PhoneBook
    from p2pstream.deck.session import Refused
    m = tmp_path / "Media"
    put(m, "Show/Show S01E01.mkv", "Show/Show S01E02.mkv")
    put(m, "Show/Show S01E02.th.srt", size=40)
    lib = library(tmp_path)
    lib.add_folder(str(m)), looked(lib)
    lid = next(iter(lib.lessons))
    host = LibraryHost(lib, PhoneBook(str(tmp_path / "book")), work_dir=str(tmp_path / "work"))
    phone = type("S", (), {"local_ip": "127.0.0.1"})()
    row = host.run("d", "viewer", "library", {}, phone)["videos"][0]
    assert (row["state"], row["episodes"], row["title"]) == ("ready", 2, "Show")
    assert str(tmp_path) not in json.dumps(row) and "Media" not in json.dumps(row)      # no path leaves this PC
    v = host.run("d", "viewer", "video", {"id": lid}, phone)
    assert [e["title"] for e in v["list"]] == ["S01E01", "S01E02"]
    got = host.run("d", "viewer", "play", {"id": lid, "episode": 1}, phone)
    assert urllib.request.urlopen(got["url"]).read() == (m / "Show" / "Show S01E02.mkv").read_bytes()
    assert [f["name"] for f in got["subFiles"]] == ["Show S01E02.th.srt"]
    host.run("d", "viewer", "stop", {}, phone)
    os.rename(m, tmp_path / "off")
    with pytest.raises(Refused) as e:
        host.run("d", "viewer", "play", {"id": lid, "episode": 0}, phone)
    assert e.value.code == "not_found"
    host.stop_all()
    lib.shutdown()
