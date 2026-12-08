"""Web seeds (BEP 19): an HTTP server that holds the same file stands in for peers. Uses files and torrents made
here, served by a local HTTP server with Range support (see the scope note in CLAUDE.md)."""
from __future__ import annotations

import http.server
import json
import os
import re
import threading
import time
import urllib.parse

import libtorrent as lt
import pytest

from p2pstream.engine import make_session
from p2pstream.engine.library import Library, check_web_seed, probe_web_seed, seed_file_url, with_web_seeds
from test_engine import OFF, fetch, student_library, wait

MB = 1024 * 1024


@pytest.fixture
def web_server():
    """Serves files from a folder with Range support, at `rate` bytes/s. Yields a function folder, rate -> base URL."""
    servers = []

    def start(folder: str, rate: int = 0) -> str:
        class Handler(http.server.BaseHTTPRequestHandler):
            def log_message(self, *a):
                pass

            def do_GET(self):
                path = os.path.join(folder, urllib.parse.unquote(self.path.split("?")[0]).lstrip("/"))
                if not os.path.isfile(path):
                    self.send_error(404)
                    return
                size = os.path.getsize(path)
                m = re.match(r"bytes=(\d+)-(\d*)", self.headers.get("Range", ""))
                a, b = (int(m.group(1)), int(m.group(2) or size - 1)) if m else (0, size - 1)
                self.send_response(206 if m else 200)
                self.send_header("Content-Length", str(b - a + 1))
                if m:
                    self.send_header("Content-Range", f"bytes {a}-{b}/{size}")
                self.end_headers()
                chunk = 16384
                try:
                    with open(path, "rb") as f:
                        f.seek(a)
                        left = b - a + 1
                        while left > 0:
                            n = min(chunk, left)
                            self.wfile.write(f.read(n))
                            left -= n
                            if rate:
                                time.sleep(n / rate)
                except OSError:
                    pass

        srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        srv.daemon_threads = True
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        servers.append(srv)
        return f"http://127.0.0.1:{srv.server_address[1]}/"

    yield start
    for srv in servers:
        srv.shutdown()
        srv.server_close()


def make_torrent_file(src, out, web_seed: str = "", piece_size: int = 256 * 1024) -> str:
    t = lt.create_torrent(lt.list_files(str(src)), piece_size)
    if web_seed:
        t.add_url_seed(web_seed)
    lt.set_piece_hashes(t, os.path.dirname(str(src)))
    with open(out, "wb") as f:
        f.write(lt.bencode(t.generate()))
    return str(out)


def test_web_seed_urls_and_magnets():
    assert check_web_seed(" https://cdn.example.org/v/clip.mp4 ") == "https://cdn.example.org/v/clip.mp4"
    for bad in ("", "ftp://example.org/a", "example.org/a.mp4", "https://", "http://exa mple.org/a", "javascript:x"):
        assert check_web_seed(bad) == "", bad
    m = "magnet:?xt=urn:btih:dd8255ecdc7ca55fb0bbf81323d87062db1f6d1c&ws=https%3a%2f%2fa.example%2fx.mp4"
    got = with_web_seeds(m, ["https://a.example/x.mp4", "https://b.example/v/x y.mp4"])
    assert got == m + "&ws=https%3A%2F%2Fb.example%2Fv%2Fx%20y.mp4"
    assert lt.parse_magnet_uri(got).url_seeds == ["https://a.example/x.mp4", "https://b.example/v/x y.mp4"]


def test_a_web_seed_alone_streams_the_video(tmp_path, web_server):
    """No peers at all: the .torrent names a web seed, and the player streams from it while it downloads,
    head and tail first."""
    folder = tmp_path / "cdn"
    folder.mkdir()
    src = folder / "Open Movie.mp4"
    data = os.urandom(24 * MB + 4321)
    src.write_bytes(data)
    base = web_server(str(folder), rate=2 * MB)        # ~12 s for the whole file
    torrent = make_torrent_file(src, tmp_path / "movie.torrent", web_seed=base + "Open%20Movie.mp4")

    lib = student_library(tmp_path, limit=0)
    lesson, _ = lib.add(torrent)
    h = lib.handles[lesson.id]
    assert lib.web_seeds(lesson.id) == [dict(url=base + "Open%20Movie.mp4", own=False, check="", detail="")]
    st = lib.start_stream(lesson.id)
    st.setup()
    url = st.serve()
    wait(st.head_ready, 30, "head + tail from the web seed")
    assert h.status().progress < 0.9, f"head + tail only after {h.status().progress:.0%}"
    serving = False
    for a, b in [(0, 65535), (len(data) - 40000, len(data) - 1), (12 * MB, 12 * MB + 99999)]:
        assert fetch(url, a, b) == data[a:b + 1], f"mismatch at {a}-{b}"
        s = lib.status(lesson.id)
        serving |= s["webSeedDown"] > 0
        assert s["webSeeds"] == 1 and s["peers"] >= 0
    # the web seed sends in bursts (one request at a time), so its speed reads 0 between them: watch for a while
    wait(lambda: serving or lib.status(lesson.id)["webSeedDown"] > 0 or h.status().is_seeding, 15,
         "the status showing the web seed sending")
    lib.stop_stream()
    wait(lambda: (lib.poll(), h.status().is_seeding)[1], 60, "the rest from the web seed")
    assert (tmp_path / "Videos" / "Open Movie.mp4").read_bytes() == data
    lib.shutdown()


def test_add_a_web_seed_to_a_video(tmp_path, web_server):
    """A web seed added to a video downloads it, is kept (library.json and resume data), goes into the
    magnet link to share, and can be removed again."""
    folder = tmp_path / "cdn"
    folder.mkdir()
    src = folder / "Talk.mp4"
    data = os.urandom(3 * MB + 17)
    src.write_bytes(data)
    base = web_server(str(folder))
    torrent = make_torrent_file(src, tmp_path / "talk.torrent")   # no web seed in it

    lib = student_library(tmp_path, limit=0)
    lesson, _ = lib.add(torrent)
    lid = lesson.id
    h = lib.handles[lid]
    assert lib.web_seeds(lid) == [] and lib.status(lid)["webSeeds"] == 0
    assert lib.add_web_seed(lid, "not a url") == "bad_url"
    assert lib.add_web_seed(lid, "ftp://127.0.0.1/Talk.mp4") == "bad_url"
    seed = base + "Talk.mp4"
    assert lib.add_web_seed(lid, " " + seed + " ") == ""
    assert lib.add_web_seed(lid, seed) == "exists"
    wait(lambda: lib.web_seeds(lid)[0]["check"] == "ok", 15, "the check of the new web seed")
    assert lib.web_seeds(lid) == [dict(url=seed, own=True, check="ok", detail="")]
    wait(lambda: (lib.poll(), h.status().is_seeding)[1], 30, "download from the added web seed")
    assert (tmp_path / "Videos" / "Talk.mp4").read_bytes() == data

    link = lib.magnet_link(lid)
    assert lt.parse_magnet_uri(link).url_seeds == [seed]
    with open(tmp_path / "data" / "library.json", encoding="utf-8") as f:
        assert json.load(f)["lessons"][0]["web_seeds"] == [seed]

    dead = "http://127.0.0.1:9/nothing.mp4"         # port 9 (discard): nothing listens
    assert lib.add_web_seed(lid, dead) == ""
    wait(lambda: lib.web_seeds(lid)[1]["check"] not in ("", "checking"), 15, "the check of the dead web seed")
    assert lib.web_seeds(lid)[1]["check"] == "refused"
    lib.set_paused(lid, True)
    lib.shutdown()
    del lib, h

    again = Library(make_session(46895, **OFF), str(tmp_path / "data"), str(tmp_path / "Videos"))
    again.load()
    assert {s["url"] for s in again.web_seeds(lid)} == {seed, dead}
    again.remove_web_seed(lid, dead)
    again.remove_web_seed(lid, "http://not-one-of-ours/")      # ignored
    assert again.web_seeds(lid) == [dict(url=seed, own=True, check="", detail="")]
    assert again.lessons[lid].web_seeds == [seed]
    again.shutdown()


def test_web_seed_checks_say_what_is_wrong(tmp_path, web_server):
    """The check asks for the file's first byte the way libtorrent will, and says why a seed can't work."""
    folder = tmp_path / "cdn" / "Course"
    folder.mkdir(parents=True)
    (folder / "Part 1.mp4").write_bytes(os.urandom(300_000))
    (folder / "notes.txt").write_bytes(b"x" * 1000)
    base = web_server(str(tmp_path / "cdn"))
    t = lt.create_torrent(lt.list_files(str(folder)))
    lt.set_piece_hashes(t, str(tmp_path / "cdn"))
    ti = lt.torrent_info(t.generate())
    fs = ti.layout()
    part1 = next(i for i in range(ti.num_files()) if fs.file_path(i).endswith("Part 1.mp4"))
    # several files: the URL is a folder that holds the torrent's own folder
    assert seed_file_url(base[:-1], ti, part1) == base + "Course/Part%201.mp4"
    assert seed_file_url(base, ti, part1) == base + "Course/Part%201.mp4"
    assert probe_web_seed(base + "Course/Part%201.mp4", 300_000) == ("ok", "")
    assert probe_web_seed(base + "Course/Part%201.mp4", 123) == ("size", "300000")
    assert probe_web_seed(base + "Course/missing.mp4", 1) == ("not_found", "")
    assert probe_web_seed("http://127.0.0.1:9/x.mp4", 1, timeout=5) == ("refused", "")
    assert probe_web_seed("https://no-such-host.invalid/x.mp4", 1, timeout=5) == ("no_host", "")

    class NoRanges(http.server.BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def do_GET(self):
            self.send_response(200)
            self.send_header("Content-Length", "4")
            self.end_headers()
            self.wfile.write(b"abcd")

    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), NoRanges)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    try:
        assert probe_web_seed(f"http://127.0.0.1:{srv.server_address[1]}/x", 4) == ("no_ranges", "")
    finally:
        srv.shutdown()
        srv.server_close()
    # one file: a URL to the file itself, or a folder that holds it
    src = tmp_path / "one" / "Clip.mp4"
    src.parent.mkdir()
    src.write_bytes(b"y" * 5000)
    t1 = lt.create_torrent(lt.list_files(str(src)))
    lt.set_piece_hashes(t1, str(src.parent))
    one = lt.torrent_info(t1.generate())
    assert seed_file_url("https://cdn.example/v/Clip.mp4", one, 0) == "https://cdn.example/v/Clip.mp4"
    assert seed_file_url("https://cdn.example/v/", one, 0) == "https://cdn.example/v/Clip.mp4"
