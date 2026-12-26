"""AI control (aiserver.py, aibridge.py): the MCP door's locks, the levels, and the tools against a library."""
import json
import threading
import time
import urllib.error
import urllib.request

import pytest

from p2pstream import aiserver
from p2pstream.aiserver import LOOK, MANAGE, PLAY, Refused, Server, Tool


def post(port, body, token="t" * 43, headers=None, method="POST", path="/mcp"):
    h = {"Content-Type": "application/json", "Accept": "application/json, text/event-stream"}
    if token is not None:
        h["Authorization"] = "Bearer " + token
    h.update(headers or {})
    data = body if isinstance(body, bytes) else json.dumps(body).encode()
    req = urllib.request.Request(f"http://127.0.0.1:{port}{path}", data=data if method == "POST" else None,
                                 headers=h, method=method)
    try:
        with urllib.request.urlopen(req, timeout=10) as r:
            raw = r.read()
            return r.status, json.loads(raw) if raw else None
    except urllib.error.HTTPError as e:
        return e.code, None


def rpc(method, params=None, mid=1):
    m = {"jsonrpc": "2.0", "id": mid, "method": method}
    if params is not None:
        m["params"] = params
    return m


def test_the_door_lets_in_only_this_pc_with_the_token():
    level = {"v": LOOK}
    calls = []

    def boom(v):
        raise Refused("no_more", "nothing comes after this")
    srv = Server([Tool("see", LOOK, "Looks.", lambda v: {"n": v.get("n", 0)}, args={"n": {"type": "integer"}}, reads=True),
                  Tool("do", PLAY, "Does.", lambda v: {}, args={"x": {"type": "string"}}, need=("x",)),
                  Tool("rule", MANAGE, "Rules.", boom),
                  Tool("bug", LOOK, "Breaks.", lambda v: 1 / 0)],
                 "t" * 43, access=lambda: level["v"], on_call=lambda n, ok: calls.append((n, ok)), version="9.9.9")
    port = srv.start([0])
    try:
        assert port
        init = rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {},
                                  "clientInfo": {"name": "t", "version": "1"}})
        # the locks: no token, a wrong one, a web page (Origin), a name of its own (Host), another path
        assert post(port, init, token=None)[0] == 401
        assert post(port, init, token="x" * 43)[0] == 401
        assert post(port, init, headers={"Origin": "https://evil.example"})[0] == 403
        assert post(port, init, headers={"Host": f"evil.example:{port}"})[0] == 403
        assert post(port, init, path="/other")[0] == 404
        assert post(port, init, method="GET")[0] == 405
        assert post(port, init, method="OPTIONS", token=None)[0] == 403
        assert post(port, init, headers={"Origin": f"http://localhost:{port}", "Host": f"localhost:{port}"})[0] == 200
        assert not calls

        code, out = post(port, init)
        assert code == 200 and out["result"]["protocolVersion"] == "2025-06-18"
        assert out["result"]["serverInfo"]["version"] == "9.9.9" and "tools" in out["result"]["capabilities"]
        assert post(port, rpc("initialize", {"protocolVersion": "1999-01-01"}))[1]["result"]["protocolVersion"] \
            == aiserver.PROTOCOLS[0]
        assert post(port, {"jsonrpc": "2.0", "method": "notifications/initialized"}) == (202, None)
        assert post(port, rpc("ping"))[1]["result"] == {}
        assert post(port, b"{nope")[1]["error"]["code"] == -32700
        assert post(port, rpc("resources/list"))[1]["error"]["code"] == -32601
        assert post(port, [rpc("ping", mid=1), rpc("ping", mid=2)])[1] == [
            {"jsonrpc": "2.0", "id": 1, "result": {}}, {"jsonrpc": "2.0", "id": 2, "result": {}}]

        tools = post(port, rpc("tools/list"))[1]["result"]["tools"]
        assert [t["name"] for t in tools] == ["see", "do", "rule", "bug"]          # the same list at every level
        assert tools[0]["annotations"]["readOnlyHint"] and tools[1]["inputSchema"]["required"] == ["x"]

        def call(name, args=None):
            return post(port, rpc("tools/call", {"name": name, "arguments": args or {}}))[1]["result"]
        r = call("see", {"n": 4})
        assert not r["isError"] and r["structuredContent"] == {"n": 4} and json.loads(r["content"][0]["text"]) == {"n": 4}
        # the level is the owner's, read at every call
        r = call("do", {"x": "a"})
        assert r["isError"] and r["content"][0]["text"].startswith("not_allowed") and "'play'" in r["content"][0]["text"]
        level["v"] = PLAY
        assert not call("do", {"x": "a"})["isError"]
        assert call("do")["content"][0]["text"].startswith("bad_args")              # a needed one is missing
        assert call("do", {"x": "a", "y": 1})["content"][0]["text"].startswith("bad_args")   # one it does not take
        assert call("rule")["content"][0]["text"].startswith("not_allowed")
        level["v"] = MANAGE
        assert call("rule")["content"][0]["text"] == "no_more: nothing comes after this"
        assert call("bug") == {"content": [{"type": "text", "text": "failed"}], "isError": True}   # and it lives on
        assert post(port, rpc("tools/call", {"name": "nothing"}))[1]["error"]["code"] == -32602
        assert ("see", True) in calls and ("do", False) in calls and ("bug", False) in calls
    finally:
        srv.stop()
    with pytest.raises(OSError):
        post(port, rpc("ping"))


def test_an_assistant_looks_plays_and_keeps_playlists(tmp_path, monkeypatch):
    import shiboken6
    from PySide6.QtCore import QSettings, QTimer
    from PySide6.QtGui import QGuiApplication
    from test_playlists import PlayLib

    from p2pstream import aibridge
    from p2pstream.aibridge import AiBridge
    from p2pstream.backend import Backend
    from p2pstream.playlists import Playlists
    app = QGuiApplication.instance() or QGuiApplication([])

    monkeypatch.setattr(aibridge, "START_WAIT", 0.0)     # no player page here: nothing ever starts by itself

    class Lib(PlayLib):
        calls = []
        songs = [("ขี้แง (Boys Don’t Cry)", "PROXIE"), ("Proxies", "Nobody"), ("น้ำตา", "The Band")]

        def episodes(self, lid):
            rows = super().episodes(lid)
            if lid == "album":
                for r, (title, artist) in zip(rows, self.songs):
                    r.update(title=title, artist=artist)
            return rows
        all_paused = False

        def status(self, lid):
            if lid == "new":
                return {"id": "new", "name": "new", "title": "New", "progress": 0.0, "state": "metadata"}
            n = len(self._videos(lid))
            return dict(super().status(lid), music=lid == "album", episodes=n if n > 1 else 0,
                        location="C:/secret/place", magnet="magnet:?xt=secret")

        def snapshot(self):
            return [self.status(lid) for lid in ("film", "album", "show")]

        def totals(self):
            return {"down": 1, "up": 2, "peers": 3, "paused": False, "downLimit": 0, "upLimit": 0, "used": 5,
                    "free": 6, "storageLimit": 0, "full": False, "downloadDir": "C:/secret"}

        def set_paused(self, lid, paused): self.calls.append(("paused", lid, paused))
        def set_all_paused(self, paused): self.calls.append(("all_paused", paused))
        def set_rate_limits(self, down, up): self.calls.append(("limits", down, up))
        def set_peer_limit(self, peers): pass

        def add(self, src):
            self.lessons["new"] = object()
            return type("L", (), {"id": "new"})(), True
    lib = Lib()
    settings = QSettings(str(tmp_path / "s.ini"), QSettings.Format.IniFormat)
    b = Backend(lib, settings, lambda lang: None)
    ai = None
    try:
        b._timer.stop()
        b.use_playlists(Playlists(str(tmp_path / "playlists.json")))
        ai = AiBridge(lib, b, settings, str(tmp_path))
        assert not ai.on and ai.state == "off" and ai.address == "" and ai.access == "play"     # off until asked for
        token = ai._token
        saved = (tmp_path / "ai.json").read_text()
        assert len(token) >= 43 and token not in saved                  # kept, but not in the clear (DPAPI)
        ai.on = True
        port = ai.server.port
        assert ai.state == "on" and ai.address == f"http://127.0.0.1:{port}/mcp" and token in ai.command()
        assert json.loads(ai.config())["mcpServers"]["p2pstream"]["url"] == ai.address
        asked = []
        for name in ("playAsked", "pauseAsked", "stopAsked"):
            getattr(ai, name).connect(lambda n=name: asked.append(n))
        ai.seekAsked.connect(lambda s: asked.append(("seek", s)))
        ai.stepAsked.connect(lambda by: asked.append(("step", by)))
        ai.volumeAsked.connect(lambda n: asked.append(("volume", n)))
        ai.episodeAsked.connect(lambda i: asked.append(("episode", i)))

        def call(name, args=None, tok=None):
            """A tool call from a thread, as an assistant's comes, while this thread runs the window's work."""
            box = []
            t = threading.Thread(target=lambda: box.append(post(
                port, rpc("tools/call", {"name": name, "arguments": args or {}}), token=tok or ai._token)))
            t.start()
            end = time.time() + 15
            while t.is_alive() and time.time() < end:
                app.processEvents()
                time.sleep(0.005)
            t.join(1)
            code, out = box[0]
            if code != 200:
                return code
            r = out["result"]
            return r["content"][0]["text"] if r["isError"] else r["structuredContent"]

        # look
        got = call("library")
        assert {v["id"]: v["kind"] for v in got["videos"]} == {"film": "video", "album": "music", "show": "series"}
        assert got["total"] == 3 and got["next"] == -1
        assert [v["id"] for v in call("library", {"kind": "music"})["videos"]] == ["album"]
        assert [v["id"] for v in call("library", {"query": "fil"})["videos"]] == ["film"]
        text = json.dumps(got)
        assert "secret" not in text     # no paths, no links
        v = call("video", {"id": "album"})
        assert [f["file"] for f in v["files"]] == [0, 1, 2] and v["files"][0]["title"] == lib.songs[0][0]
        assert v["files"][0]["artist"] == "PROXIE"
        assert call("video", {"id": "nothing"}).startswith("not_found")
        assert call("now_playing") == {"playing": False, "state": "closed"}
        assert call("pause").startswith("nothing_plays")                 # the player is closed

        # a song by its name or its artist, in any language, ready to be played
        got = call("search_tracks", {"query": "ขี้แง"})
        assert got == {"tracks": [{"id": "album", "file": 0, "title": lib.songs[0][0], "artist": "PROXIE", "album": "Album",
                                   "length": 200, "downloaded": 100}], "total": 1, "next": -1}
        assert [t["file"] for t in call("search_tracks", {"query": "proxie"})["tracks"]] == [1, 0]   # a title comes first
        assert [t["file"] for t in call("search_tracks", {"query": "PROXIE boys don't"})["tracks"]] == [0]
        assert [t["file"] for t in call("search_tracks", {"query": "น้ำตา"})["tracks"]] == [2]
        assert call("search_tracks", {"query": "น\u0e49\u0e4dาตา"})["total"] == 1     # the same word, its vowel in two parts
        assert call("search_tracks", {"query": "S01E01"})["total"] == 0 and call("search_tracks", {"query": " "}) == "bad_args"

        # play: a video, an episode of another, then the player page is asked for the rest
        assert call("play", {"id": "film"})["title"] == "Film" and b.page == "player" and b.lessonId == "film"
        assert call("play", {"id": "show", "file": 3}) and lib.played[-1] == ("show", 3)
        assert call("play", {"id": "show", "file": 9}).startswith("not_found")
        assert call("now_playing")["state"] == "loading" and not call("now_playing")["playing"]    # asked for, silent yet
        ai.report("Ep", "Show", "", False, 12.34, 100.0, 80, True, False, "playing", "")
        now = call("now_playing")
        assert now["playing"] and now["id"] == "show" and now["file"] == 3 and now["position"] == 12.3
        assert now["volume"] == 80 and "playlist" not in now and now["state"] == "playing" and "why" not in now
        for state in ("paused", "buffering", "loading", "error"):
            ai.report("Ep", "Show", "", state == "paused", 12.34, 100.0, 80, True, False, state, "http://127.0.0.1/secret")
            now = call("now_playing")
            assert now["state"] == state and not now["playing"] and ("why" in now) == (state != "paused")
            assert "secret" not in json.dumps(now)
        # it waits for parts of the file while everything is paused: it says so
        monkeypatch.setattr(lib, "totals", lambda: dict(Lib.totals(lib), paused=True))
        ai.report("Ep", "Show", "", False, 12.34, 100.0, 80, True, False, "buffering", "")
        assert call("now_playing")["state"] == "blocked" and "paused" in call("now_playing")["why"]
        monkeypatch.undo()
        monkeypatch.setattr(aibridge, "START_WAIT", 0.0)
        call("play", {"id": "show", "file": 1})                          # another episode of what plays: the page's own way
        assert ("episode", 1) in asked
        asked[:] = [("episode", 1)]                                      # (the fake library has one stream address for all)
        for name, args in (("pause", {}), ("resume", {}), ("seek", {"position": 42.5}), ("next", {}), ("previous", {}),
                           ("set_volume", {"volume": 30}), ("set_volume", {"volume": 500})):
            assert call(name, args) == {}
        assert asked[1:] == ["pauseAsked", "playAsked", ("seek", 42.5), ("step", 1), ("step", -1), ("volume", 30),
                             ("volume", 100)]                            # never louder than 100
        ai.report("Ep", "Show", "", False, 1.0, 100.0, 80, False, True, "playing", "")
        assert call("next").startswith("no_more")
        assert call("seek", {"position": -1}) == "bad_args" and call("seek", {"position": "x"}) == "bad_args"

        # playlists: this PC's own, the ones its Playlists page shows
        pid = call("playlist_create", {"name": "Evening"})["id"]
        assert b.playlists()[0]["name"] == "Evening"
        assert call("playlist_create", {"name": "  "}).startswith("bad_args")
        assert call("playlist_add", {"id": pid, "items": [{"id": "album"}, {"id": "film"}, {"id": "show", "file": 3}]}) \
            == {"added": 5, "count": 5}
        assert call("playlist_add", {"id": pid, "items": [{"id": "nothing"}]}).startswith("not_found")
        assert call("playlist_add", {"id": "no-list", "items": [{"id": "film"}]}).startswith("not_found")
        assert call("playlists")["playlists"] == [{"id": pid, "name": "Evening", "count": 5}]
        items = call("playlist", {"id": pid})["items"]
        assert [(i["id"], i.get("file", -1)) for i in items] == [("album", 0), ("album", 1), ("album", 2), ("film", -1),
                                                                 ("show", 3)]
        assert items[0] == {"at": 0, "id": "album", "file": 0, "title": lib.songs[0][0], "by": "PROXIE",
                            "length": items[0]["length"]}
        assert call("playlist_move", {"id": pid, "from": 4, "to": 0}) == {} and call("playlist_remove", {"id": pid, "at": 1}) == {}
        assert [(i["id"], i.get("file", -1)) for i in call("playlist", {"id": pid})["items"]] == [
            ("show", 3), ("album", 1), ("album", 2), ("film", -1)]
        assert call("playlist_rename", {"id": pid, "name": "Night"}) == {} and b.playlists()[0]["name"] == "Night"
        got = call("play_playlist", {"id": pid, "at": 1, "repeat": "all", "shuffle": False})
        assert (got["name"], got["count"], got["at"], got["state"]) == ("Night", 4, 1, "loading") and lib.played[-1] == ("album", 1) and b.queueRepeat == "all"
        assert call("now_playing")["playlist"] == {"id": pid, "name": "Night", "at": 1, "count": 4, "shuffle": False,
                                                   "repeat": "all"}
        assert call("play_playlist", {"id": "no-list"}).startswith("not_found")
        # play answers when the sound runs, not before
        monkeypatch.setattr(aibridge, "START_WAIT", 10.0)
        QTimer.singleShot(1200, lambda: ai.report("Ep", "", "", False, 0.4, 100.0, 80, True, True, "playing", ""))
        t0 = time.time()
        assert call("play", {"id": "show", "file": 3})["state"] == "playing" and 1.0 < time.time() - t0 < 5
        monkeypatch.setattr(aibridge, "START_WAIT", 0.0)
        assert call("stop") == {} and asked[-1] == "stopAsked"

        # the levels: look only looks; manage is its own step up
        assert call("downloads").startswith("not_allowed") and call("add_video", {"magnet": "magnet:?xt=x"}).startswith("not_allowed")
        ai.access = "look"
        assert call("play", {"id": "film"}).startswith("not_allowed") and call("playlist_delete", {"id": pid}).startswith("not_allowed")
        assert call("library")["total"] == 3
        ai.access = "manage"
        assert call("downloads")["paused"] is False and "downloadDir" not in call("downloads")
        assert call("pause_downloads", {"paused": True}) == {} and lib.calls[-1] == ("all_paused", True)
        assert call("pause_downloads", {"paused": False, "id": "film"}) == {} and lib.calls[-1] == ("paused", "film", False)
        assert call("set_speed_limits", {"down": 500, "up": 0}) == {} and lib.calls[-1] == ("limits", 512000, 0)
        assert call("add_video", {"magnet": "https://example.com/x.torrent"}).startswith("not_magnet")
        assert call("add_video", {"magnet": "magnet:?xt=urn:btih:" + "a" * 40}) == {"id": "new", "new": True}
        assert call("playlist_delete", {"id": pid}) == {} and b.playlists() == []
        # nothing here removes a video, and no tool has such a name
        names = [t.name for t in ai.server.tools.values()]
        assert not [n for n in names if any(w in n for w in ("remove_video", "delete_video", "role", "phone", "quit"))]
        app.processEvents()
        assert [a["tool"] for a in ai.activity][:2] == ["playlist_delete", "add_video"] and ai.calls > 40

        # a new token: the old one is out at once
        old = ai._token
        ai.newToken()
        assert ai._token != old and call("library", tok=old) == 401 and call("library")["total"] == 3
        # off: nobody answers; on again: the same port, so the address an assistant has still works
        ai.on = False
        assert ai.state == "off" and ai.address == ""
        with pytest.raises(OSError):
            post(port, rpc("ping"), token=ai._token)
        ai.on = True
        assert ai.server.port == port
        again = AiBridge(lib, b, settings, str(tmp_path))                 # a second copy: the port is taken, the next one
        try:
            assert again._token == ai._token and again.state == "on" and again.server.port != port
        finally:
            again.stop()
            shiboken6.delete(again)
    finally:
        if ai is not None:
            ai.stop()
            shiboken6.delete(ai)
        shiboken6.delete(b)
