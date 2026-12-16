"""The Link page's own JavaScript (link/_/core) against the real PC code: Node runs its connection code, so the
handshake, the invite maths and the sealed frames are checked end to end. Skipped where Node is not installed.
Its unit tests (the vectors) are `node --test "link/test/*.test.mjs"`, run here too."""
import json
import os
import shutil
import subprocess

import pytest

from p2pstream.deck import links
from p2pstream.deck.host import LibraryHost
from p2pstream.playlists import Playlists

from test_links import setup  # noqa: F401  (the relay, the PC and its Link gate)
from test_playlists import FakeLib

NODE = shutil.which("node")
LINK = os.path.join(os.path.dirname(__file__), "..", "..", "link")
pytestmark = pytest.mark.skipif(NODE is None or not os.path.isdir(LINK), reason="needs Node and link/")


def test_the_pages_crypto_matches_the_vectors():
    r = subprocess.run([NODE, "--test", "test/crypto.test.mjs"], cwd=LINK, capture_output=True, text=True, timeout=60)
    assert r.returncode == 0, r.stdout + r.stderr


def test_the_pages_connection_code_joins_comes_back_and_is_refused(setup, tmp_path, monkeypatch):  # noqa: F811
    srv, gate, book, host, fake = setup
    real = LibraryHost(FakeLib(), srv.book)          # the playlists' commands answered by the real host
    real.lists = Playlists(str(tmp_path / "playlists.json"))
    run = host.run
    monkeypatch.setattr(host, "run", lambda device, role, action, v, session:
                        (real.run if action.startswith("pl.") else run)(device, role, action, v, session))
    link, key = book.new_invite(links.LINK), book.new_invite(links.KEY)
    r = subprocess.run([NODE, "test/e2e.mjs", fake.url, book.rid, link["secret"], links.show_key(key["secret"])],
                       cwd=LINK, capture_output=True, text=True, timeout=90)
    assert r.returncode == 0, r.stdout + r.stderr
    out = json.loads(r.stdout.strip().splitlines()[-1])
    assert out["first"] == "join" and out["pc"] == {"name": "Test PC", "look": {"icon": "tv", "color": "mint"}}
    assert out["join"] == "" and out["status"] == "online" and out["device"].startswith("web-")
    assert out["state"] == {"role": "viewer", "link": True, "name": "Test PC"}
    assert out["library"]["ok"] and out["library"]["r"]["videos"] == []
    assert out["play"] == "away" and out["remote"] == "not_allowed" and out["ping"] is True
    assert out["back"] == "online" and out["backDevice"] == out["device"]          # the token it kept
    # another browser on the same link: asked for an invite key; a wrong one is refused, the real one works once
    assert out["second"] == "join" and out["secondJoin"] == "used" and out["secondStatus"] == ["key", "used"]
    assert out["wrongKey"] == "bad_invite" and out["keyJoin"] == "" and out["keyStatus"] == "online"
    assert out["keyDevice"].startswith("web-") and out["keyDevice"] != out["device"]
    # playlists: the first browser's own; the second reads it and can't delete it
    assert out["pl"]["made"] is True and out["pl"]["name"] == "Mix"
    assert out["plOther"] == 0 and out["plOtherGet"] == ["Mix", False] and out["plOtherDelete"] == "not_found"
    assert out["stale"] == "gone" and out["staleKept"] is False                    # a wrong token: forgotten
    assert out["nobody"] == "offline"                                              # no PC behind that address
    names = sorted(m["name"] for m in book.members())
    assert names == ["Nan", "Ploy"] and all(m["browser"] == "Node" for m in book.members())
