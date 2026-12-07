"""A magnet's xs= (the address of its .torrent file): the app fetches it, so a magnet with a web seed starts with
no peer at all; the .torrent address a creator gives goes into Copy magnet link; Save .torrent writes one with
the web seeds in it. Files, torrents and the web server are made here (see the scope note in CLAUDE.md)."""
from __future__ import annotations

import os
import time
import urllib.parse

import libtorrent as lt

from p2pstream.engine.library import exact_sources, fetch_torrent, same_torrent
from test_engine import fetch, student_library, wait
from test_webseed import web_server  # noqa: F401 (fixture)

MB = 1024 * 1024
q = lambda u: urllib.parse.quote(u, safe="")      # noqa: E731


def publish(folder, name: str, size: int, v1_only: bool = False):
    """A video and its .torrent in `folder` (what a creator uploads). Returns (data, torrent_info)."""
    src = folder / name
    data = os.urandom(size)
    src.write_bytes(data)
    t = lt.create_torrent(lt.list_files(str(src)), 256 * 1024, lt.create_torrent.v1_only if v1_only else 0)
    lt.set_piece_hashes(t, str(folder))
    e = t.generate()
    (folder / (name + ".torrent")).write_bytes(lt.bencode(e))
    return data, lt.torrent_info(e)


def test_xs_and_hashes():
    m = "magnet:?xt=urn:btih:dd8255ecdc7ca55fb0bbf81323d87062db1f6d1c&xs=https%3A%2F%2Fcdn.example%2Fa.torrent" \
        "&xs=ftp%3A%2F%2Fx%2Fb.torrent&ws=https%3A%2F%2Fcdn.example%2Fa.mp4"
    assert exact_sources(m) == ["https://cdn.example/a.torrent"]
    assert exact_sources("not a magnet&xs=https://a/b") == []
    v1 = lt.parse_magnet_uri("magnet:?xt=urn:btih:dd8255ecdc7ca55fb0bbf81323d87062db1f6d1c").info_hashes
    other = lt.parse_magnet_uri("magnet:?xt=urn:btih:0000000000000000000000000000000000000001").info_hashes
    assert same_torrent(v1, v1) and not same_torrent(v1, other)


def test_a_magnet_with_xs_and_a_web_seed_plays_with_no_peer(tmp_path, web_server):
    cdn = tmp_path / "cdn"
    cdn.mkdir()
    data, ti = publish(cdn, "Open Movie.mp4", 12 * MB + 99)
    base = web_server(str(cdn), rate=3 * MB)
    magnet = lt.make_magnet_uri(ti) + "&ws=" + q(base + "Open%20Movie.mp4") + "&xs=" + q(base + "Open%20Movie.mp4.torrent")

    lib = student_library(tmp_path, limit=0)
    lesson, _ = lib.add(magnet)
    h = lib.handles[lesson.id]
    events = []
    wait(lambda: (events.extend(lib.poll()), h.status().has_metadata)[1], 20, "the metadata from xs=")
    st = lib.start_stream(lesson.id)
    wait(st.has_metadata, 5, "the streamer to see it")
    st.setup()
    url = st.serve()
    wait(st.head_ready, 30, "head + tail from the web seed")
    assert fetch(url, len(data) - 1000, len(data) - 1) == data[-1000:]
    assert h.status().num_peers <= 1                 # the web seed; nobody else
    lib.stop_stream()
    wait(lambda: (events.extend(lib.poll()), h.status().is_seeding)[1], 40, "the rest from the web seed")
    assert ("metadata", lesson.id, "") in events
    assert lib.lessons[lesson.id].name == "Open Movie.mp4"
    assert (tmp_path / "Videos" / "Open Movie.mp4").read_bytes() == data
    lib.shutdown()


def test_xs_of_another_video_is_not_used(tmp_path, web_server):
    cdn = tmp_path / "cdn"
    cdn.mkdir()
    _, mine = publish(cdn, "Mine.mp4", 300_000)
    _, other = publish(cdn, "Other.mp4", 300_000)
    (cdn / "junk.torrent").write_bytes(b"<html>not a torrent</html>")
    base = web_server(str(cdn))
    assert fetch_torrent(base + "Mine.mp4.torrent", mine.info_hashes())[0] == "ok"
    assert fetch_torrent(base + "Other.mp4.torrent", mine.info_hashes()) == ("other", "")
    assert fetch_torrent(base + "junk.torrent") == ("not_torrent", "")
    assert fetch_torrent(base + "none.torrent") == ("not_found", "")

    lib = student_library(tmp_path, limit=0)
    lesson, _ = lib.add(lt.make_magnet_uri(mine) + "&xs=" + q(base + "Other.mp4.torrent"))
    h = lib.handles[lesson.id]
    wait(lambda: lesson.id not in lib.xs_fetching, 15, "the fetch")
    time.sleep(0.5)
    lib.poll()
    assert not h.status().has_metadata
    lib.shutdown()


def test_torrent_address_goes_into_the_magnet_link(tmp_path, web_server):
    cdn = tmp_path / "cdn"
    cdn.mkdir()
    _, ti = publish(cdn, "Talk.mp4", 500_000)
    publish(cdn, "Else.mp4", 500_000)
    base = web_server(str(cdn))
    lib = student_library(tmp_path, limit=0)
    lesson, _ = lib.add(str(cdn / "Talk.mp4.torrent"))
    lid = lesson.id
    assert lib.set_torrent_url(lid, "nope") == "bad_url"
    assert lib.set_torrent_url(lid, base + "Talk.mp4.torrent") == ""
    wait(lambda: lib.torrent_check(lid)["code"] not in ("", "checking"), 15, "the check")
    assert lib.torrent_check(lid) == dict(url=base + "Talk.mp4.torrent", code="ok", detail="")
    assert exact_sources(lib.magnet_link(lid)) == [base + "Talk.mp4.torrent"]
    assert lib.set_torrent_url(lid, base + "Else.mp4.torrent") == ""
    wait(lambda: lib.torrent_check(lid)["code"] not in ("", "checking"), 15, "the check")
    assert lib.torrent_check(lid)["code"] == "other"
    assert lib.set_torrent_url(lid, "") == ""
    assert lib.torrent_check(lid) == dict(url="", code="", detail="") and "xs=" not in lib.magnet_link(lid)
    lib.shutdown()


def test_save_the_torrent_with_its_web_seeds(tmp_path, web_server):
    """A hybrid torrent added by magnet has no v2 piece layers in its info: the file is written from the resume
    data. One added from a .torrent file is written at once. Both keep the hash and carry the web seeds."""
    cdn = tmp_path / "cdn"
    cdn.mkdir()
    _, ti = publish(cdn, "Clip.mp4", 2 * MB + 5)
    base = web_server(str(cdn))
    lib = student_library(tmp_path, limit=0)
    lesson, _ = lib.add(lt.make_magnet_uri(ti) + "&xs=" + q(base + "Clip.mp4.torrent"))
    lid = lesson.id
    out = tmp_path / "out.torrent"
    h = lib.handles[lid]
    wait(lambda: (lib.poll(), h.status().has_metadata)[1], 20, "metadata")
    assert lib.add_web_seed(lid, base + "Clip.mp4") == ""
    wait(lambda: (lib.poll(), h.status().is_seeding)[1], 30, "download")
    ev = lib.export_torrent(lid, str(out))
    events = [ev] if ev else []
    wait(lambda: (events.extend(lib.poll()), any(e[0] == "exported" for e in events))[1], 15, "the export")
    saved = lt.torrent_info(str(out))
    assert same_torrent(saved.info_hashes(), ti.info_hashes()) and saved.info_hashes().has_v2()
    assert lt.bdecode(out.read_bytes())[b"url-list"] in ([(base + "Clip.mp4").encode()], (base + "Clip.mp4").encode())

    _, v1 = publish(cdn, "Old.mp4", 400_000, v1_only=True)
    one, _ = lib.add(str(cdn / "Old.mp4.torrent"))
    out1 = tmp_path / "old.torrent"
    assert lib.export_torrent(one.id, str(out1)) == ("exported", one.id, str(out1))
    assert same_torrent(lt.torrent_info(str(out1)).info_hashes(), v1.info_hashes())
    lib.shutdown()
