"""The Peers page's Trackers list: each tracker of a video, its state, what it said, and secrets hidden in its URL.
Uses a file and torrent made here, a local seeder and fake HTTP trackers (see the scope note in CLAUDE.md)."""
from __future__ import annotations

import http.server
import os
import socket
import struct
import threading
import urllib.parse

import libtorrent as lt
import pytest

from p2pstream.engine.library import HIDDEN, hide_secrets
from test_engine import TEACHER_PORT, student_library, teacher, wait  # noqa: F401 (teacher: fixture)

MB = 1024 * 1024
PASSKEY = "0123456789abcdef0123456789abcdef"


@pytest.fixture
def trackers():
    """Starts fake trackers. Yields a function (kind) -> announce URL: "good" hands out the seeder and answers
    scrapes, "bad" fails every announce with a message."""
    servers = []

    class Good(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path.startswith("/scrape"):
                raw = self.path.split("info_hash=", 1)[1].split("&", 1)[0]
                ih = urllib.parse.unquote_to_bytes(raw)
                body = lt.bencode({b"files": {ih: {b"complete": 1, b"incomplete": 2, b"downloaded": 7}}})
            else:
                body = lt.bencode({b"interval": 1800, b"warning message": b"be nice",
                                   b"peers": socket.inet_aton("127.0.0.1") + struct.pack(">H", TEACHER_PORT)})
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *a):
            pass

    class Bad(Good):
        def do_GET(self):
            body = lt.bencode({b"failure reason": b"unregistered torrent"})
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    def start(kind: str) -> str:
        srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Good if kind == "good" else Bad)
        srv.handle_error = lambda *a: None      # libtorrent hangs up mid-request when it stops: not a failure
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        servers.append(srv)
        port = srv.server_address[1]
        # the passkey goes in the query: libtorrent's SSRF mitigation asks a tracker on localhost only at /announce
        return f"http://127.0.0.1:{port}/announce" + ("" if kind == "good" else f"?passkey={PASSKEY}")

    yield start
    for srv in servers:
        srv.shutdown()
        srv.server_close()


def test_hide_secrets():
    assert hide_secrets("udp://tracker.opentrackr.org:1337/announce") == "udp://tracker.opentrackr.org:1337/announce"
    assert hide_secrets(f"https://t.example/announce/{PASSKEY}") == f"https://t.example/announce/{HIDDEN}"
    assert hide_secrets("http://t.example/announce.php?passkey=abc&x=1") == f"http://t.example/announce.php?passkey={HIDDEN}&x=1"
    assert hide_secrets("http://me:pw@t.example/a?uk=0123456789abcdefgh") == f"http://{HIDDEN}@t.example/a?uk={HIDDEN}"


def test_trackers_of_a_video(tmp_path, teacher, trackers):
    src = tmp_path / "Own Film.mp4"
    src.write_bytes(os.urandom(4 * MB + 3))
    good, bad, refused = trackers("good"), trackers("bad"), "http://127.0.0.1:1/announce"
    magnet = teacher(str(src)) + "".join("&tr=" + urllib.parse.quote(u, safe="") for u in (good, bad, refused))

    lib = student_library(tmp_path, limit=512 * 1024)        # ~8 s: the seeder stays connected for a while
    # libtorrent's SSRF mitigation asks trackers on localhost only at /announce: no scrape. Off for the fakes here
    lib.ses.apply_settings({"ssrf_mitigation": False})
    lesson, _ = lib.add(magnet)
    lid = lesson.id
    h = lib.handles[lid]
    seen = {"found": 0, "sources": []}

    def downloading():                  # two seeds drop each other: look at the peer while it sends
        lib.poll()
        g = lib.trackers(lid)
        seen["found"] = max(seen["found"], g[0]["fromTrackers"] if g else 0)
        rows = lib.peers(lid)[0]["rows"]
        if rows:
            seen["sources"] = rows[0]["sources"]
        return h.status().is_seeding
    # no connect_peer: the only way to the seeder is the good tracker (DHT and local discovery are off)
    wait(downloading, 60, "the download, from the peer the tracker gave")
    assert seen["found"] == 1 and "tracker" in seen["sources"]

    def rows():
        lib.poll()
        g = lib.trackers(lid)[0]
        return {r["address"]: r for r in g["rows"]}, g
    wait(lambda: all(r["state"] in ("working", "error") for r in rows()[0].values()), 30, "every tracker answering")
    by, group = rows()
    assert group["title"] == "Own Film" and not group["private"]
    ok = by[good]
    assert ok["state"] == "working" and ok["peers"] == 1 and ok["kind"] == "HTTP" and ok["message"] == "be nice"
    assert ok["ago"] >= 0 and ok["nextIn"] > 0 and ok["error"] == ""
    hidden = bad.replace(PASSKEY, HIDDEN)
    assert PASSKEY not in str(group) and by[hidden]["state"] == "error" and by[hidden]["error"] == "unregistered torrent"
    assert by[refused]["state"] == "error" and by[refused]["error"]          # the network's words, in any language
    assert [r["tier"] for r in group["rows"]] == [0, 1, 2]

    h.scrape_tracker(0)
    wait(lambda: rows()[0][good]["seeds"] == 1, 15, "the scrape")
    assert rows()[0][good]["leechers"] == 2 and rows()[0][good]["done"] == 7
    assert lib.trackers() == lib.trackers(lid)          # every video that has trackers: just this one

    # Save .torrent keeps the trackers, whole (it is the user's own file), in their tiers
    out = tmp_path / "out.torrent"
    ev = lib.export_torrent(lid, str(out))
    events = [ev] if ev else []
    wait(lambda: (events.extend(lib.poll()), any(e[0] == "exported" for e in events))[1], 15, "the export")
    saved = lt.bdecode(out.read_bytes())
    assert saved[b"announce-list"] == [[good.encode()], [bad.encode()], [refused.encode()]]
    lib.remove(lid, True)
    assert lid not in lib.tracker_log
    lib.shutdown()


def test_an_error_in_the_systems_own_language_does_not_stop_the_poll():
    """Windows words its errors in the system's language and code page (Thai: cp874); the bindings read them
    as UTF-8 and `message()` raised. One tracker that could not be reached stopped every poll it was in."""
    from p2pstream.engine.library import _error_text, _words

    def thai():
        raise UnicodeDecodeError("utf-8", b"\xa4", 0, 1, "invalid start byte")

    class Code:
        message = staticmethod(thai)
        def value(self): return 10060
        def category(self): return type("C", (), {"name": staticmethod(lambda: "system")})()

    assert _words(thai) == "" and _words(lambda: "unregistered torrent") == "unregistered torrent"
    text = _error_text(Code())
    assert text and "�" not in text
    Code.category = lambda self: type("C", (), {"name": staticmethod(lambda: "libtorrent")})()
    assert _error_text(Code()) == "error 10060"
