"""The Peers panel's data: each connected peer and web seed of a video, and the Online card's counts.
Uses a file and torrent made here, a local seeder and a local web server (see the scope note in CLAUDE.md)."""
from __future__ import annotations

import os

import libtorrent as lt

from p2pstream import __version__
from p2pstream.engine.library import peer_sort_key
from p2pstream.engine.session import CLIENT_NAME, peer_fingerprint
from test_engine import TEACHER_PORT, student_library, teacher, wait  # noqa: F401 (teacher: fixture)
from test_webseed import web_server  # noqa: F401 (fixture)

MB = 1024 * 1024


def test_peers_of_a_video(tmp_path, teacher, web_server):
    src_dir = tmp_path / "teacher"
    src_dir.mkdir()
    src = src_dir / "Open Movie.mp4"
    src.write_bytes(os.urandom(8 * MB + 7))
    magnet = teacher(str(src))
    base = web_server(str(src_dir), rate=256 * 1024)

    lib = student_library(tmp_path, limit=512 * 1024)
    assert lib.peers() == [] and lib.totals()["sending"] == 0
    lesson, _ = lib.add(magnet)
    lid = lesson.id
    assert lib.peers(lid) == [dict(id=lid, title=lib.peers(lid)[0]["title"], rows=[], sending=0, receiving=0)]
    h = lib.handles[lid]
    h.connect_peer(("127.0.0.1", TEACHER_PORT))
    wait(lambda: (lib.poll(), h.status().has_metadata)[1], 30, "metadata")
    assert lib.add_web_seed(lid, base + "Open%20Movie.mp4") == ""

    seen = {}

    def busy():                     # the student's 512 KB/s limit keeps the download going ~16 s
        lib.poll()
        seen["rows"] = rows = lib.peers()[0]["rows"] if lib.peers() else []
        seen["ids"] = [p.pid.to_bytes() for p in h.get_peer_info()
                       if p.connection_type == lt.peer_info.standard_bittorrent] or seen.get("ids", [])
        return any(r["web"] for r in rows) and any(not r["web"] and r["down"] > 0 for r in rows)
    wait(busy, 30, "a peer and the web seed sending")
    rows = seen["rows"]
    groups = lib.peers()
    assert [g["id"] for g in groups] == [lid] and groups[0]["title"] == "Open Movie"
    peer = next(r for r in rows if not r["web"])
    assert peer["address"] == f"127.0.0.1:{TEACHER_PORT}"
    assert peer["seed"] and peer["progress"] == 1.0 and peer["lan"] and peer["country"] == ""          # no country for a local address
    assert peer["transport"] in ("tcp", "utp") and not peer["incoming"]       # we connected to it
    assert peer["client"].startswith(f"{CLIENT_NAME}/{__version__} ")      # the name in our handshake
    assert seen["ids"] and all(i.startswith(peer_fingerprint().encode()) and len(i) == 20 for i in seen["ids"])
    assert peer_fingerprint("1.11.0") == "-BZ1B00-" and peer_fingerprint("2.0") == "-BZ2000-"   # base 36 digits
    web = next(r for r in rows if r["web"])
    assert web["address"] == base + "Open%20Movie.mp4" and web["transport"] == "http" and web["client"] == ""
    assert rows == sorted(rows, key=peer_sort_key)
    t = lib.totals()
    assert t["sending"] >= 1 and t["receiving"] == 0
    lib.shutdown()
