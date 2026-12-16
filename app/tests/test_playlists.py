"""Playlists (playlists.py): each owner's own lists, kept on the PC; the phones' and browsers' commands (pl.*)."""
import random

import pytest

from p2pstream import playlists
from p2pstream.deck.host import LibraryHost
from p2pstream.deck.phones import PhoneBook
from p2pstream.deck.server import DeckServer
from p2pstream.deck.session import ACTIONS, Info
from p2pstream.playlists import PC, Playlists, Refused

from test_deck import Phone


class FakeLib:
    """A library of a film (one file), an album (3 tracks) and a series (2 episodes; files 1 and 3 of its torrent)."""

    def __init__(self):
        self.lessons = {"film": object(), "album": object(), "show": object()}
        self.cover_dir = ""

    def _videos(self, lid):
        return {"film": [0], "album": [0, 1, 2], "show": [1, 3]}[lid]

    def is_music(self, lid):
        return lid == "album"

    def thumb_path(self, lid):
        return "nothing-here.jpg"

    def status(self, lid):
        return {"id": lid, "name": lid + ".2024.1080p", "title": lid.title(), "progress": 1.0 if lid != "show" else 0.5,
                "state": "seeding" if lid != "show" else "downloading", "duration": 5400.0 if lid == "film" else 0.0}

    def episodes(self, lid):
        if lid == "album":
            return [{"index": i, "no": i + 1, "name": f"0{i + 1}.flac", "title": f"Song {i + 1}", "artist": "The Band",
                     "music": True, "progress": 1.0, "cover": "", "length": 200.0 + i} for i in range(3)]
        if lid == "show":
            return [{"index": i, "no": n, "name": f"show.s01e0{n}.mkv", "title": f"S01E0{n}", "artist": "Show",
                     "music": False, "progress": 1.0 if n == 1 else 0.0, "cover": "", "length": 0.0}
                    for n, i in ((1, 1), (2, 3))]
        return [{"index": 0, "no": 1, "name": "film.mkv", "title": "film.mkv", "artist": "", "music": False,
                 "progress": 1.0, "cover": "", "length": 5400.0}]

    def totals(self):
        return {"paused": False, "full": False}

    def snapshot(self):
        return []


def test_each_owner_has_its_own_lists_and_they_are_kept(tmp_path):
    path = str(tmp_path / "playlists.json")
    pl = Playlists(path)
    changed = []
    pl.on_change = changed.append
    a = pl.create(PC, "  Road\ttrip \n mix  ")
    assert pl.lists(PC)[0]["name"] == "Road trip mix" and changed == [PC]
    assert pl.add(PC, a, [("album", 0), ("album", 1), ("film", -1)]) == 3
    assert pl.add(PC, a, [("album", 1), ("album", 2)]) == 1                 # what it has already is left out
    assert pl.get(PC, a)["items"] == [("album", 0), ("album", 1), ("film", -1), ("album", 2)]
    pl.move(PC, a, 3, 0)
    pl.remove(PC, a, 2)
    assert pl.get(PC, a)["items"] == [("album", 2), ("album", 0), ("film", -1)]
    b = pl.create("phone-a", "Mine")
    pl.add("phone-a", b, [["show", 1]])
    assert [p["id"] for p in pl.lists("phone-a")] == [b] and [p["id"] for p in pl.lists(PC)] == [a]
    with pytest.raises(Refused, match="not_found"):
        pl.get("phone-a", a)                                                # never another owner's list
    # everyone sees and plays everyone's, and only the owner changes one
    pl.name_of = {PC: "Den", "phone-a": "Ann"}.get
    pl.create("phone-a", "Empty")                                           # nothing in it: nobody else is shown it
    assert [(p["id"], p["by"]) for p in pl.others(PC)] == [(b, "Ann")] and [p["by"] for p in pl.others("phone-a")] == ["Den"]
    assert pl.look("phone-a", a)["items"] == pl.get(PC, a)["items"]
    assert (pl.look("phone-a", a)["mine"], pl.look("phone-a", a)["by"]) == (False, "Den")
    assert (pl.look(PC, a)["mine"], pl.look(PC, a)["by"]) == (True, "")
    for no in (lambda: pl.delete("phone-a", a), lambda: pl.rename("phone-a", a, "x"), lambda: pl.remove("phone-a", a, 0),
               lambda: pl.move("phone-a", a, 0, 1), lambda: pl.add("phone-a", a, [("film", 0)]),
               lambda: pl.delete(PC, b), lambda: pl.look(PC, "none")):
        with pytest.raises(Refused, match="not_found"):
            no()
    for bad in (lambda: pl.create(PC, " \n "), lambda: pl.remove(PC, a, 9), lambda: pl.move(PC, a, 0, 3),
                lambda: pl.add(PC, a, [["", 0]]), lambda: pl.add(PC, a, "x")):
        with pytest.raises(Refused, match="bad_args"):
            bad()

    again = Playlists(path)                                                 # the next start
    assert again.get(PC, a)["items"] == [("album", 2), ("album", 0), ("film", -1)]
    assert again.lists(PC)[0]["first"] == [["album", 2], ["album", 0], ["film", -1]]
    again.rename(PC, a, "Evening")
    again.keep_owners([])                                                   # the phone was unpaired
    assert again.lists("phone-a") == [] and again.lists(PC)[0]["name"] == "Evening"
    again.delete(PC, a)
    assert again.lists(PC) == []


def test_a_list_and_an_owner_have_their_limits(tmp_path, monkeypatch):
    monkeypatch.setattr(playlists, "MAX_LISTS", 2)
    monkeypatch.setattr(playlists, "MAX_ITEMS", 3)
    pl = Playlists(str(tmp_path / "p.json"))
    a = pl.create(PC, "a")
    pl.create(PC, "b")
    with pytest.raises(Refused, match="full"):
        pl.create(PC, "c")
    pl.add(PC, a, [("x", 0), ("x", 1)])
    with pytest.raises(Refused, match="full"):
        pl.add(PC, a, [("x", 2), ("x", 3)])
    assert len(pl.get(PC, a)["items"]) == 2                                 # all or nothing


def test_a_whole_series_goes_in_file_by_file_and_rows_say_what_each_is():
    lib = FakeLib()
    assert playlists.expand(lib, "film") == [("film", -1)]
    assert playlists.expand(lib, "album") == [("album", 0), ("album", 1), ("album", 2)]
    assert playlists.expand(lib, "show", 3) == [("show", 3)]
    assert playlists.expand(lib, "film", 0) == [("film", -1)]               # a film's only file is the film
    for bad in (lambda: playlists.expand(lib, "show", 2), lambda: playlists.expand(lib, "gone")):
        with pytest.raises(Refused, match="not_found"):
            bad()
    rows = playlists.rows(lib, [("film", -1), ("album", 1), ("show", 3), ("gone", 0), ("show", 2)])
    film, song, ep, gone, lost = rows
    assert (film["title"], film["ready"], film["music"], film["length"], film["gone"]) == ("Film", True, False, 5400.0, False)
    assert (song["title"], song["sub"], song["music"], song["ready"], song["length"]) == ("Song 2", "The Band", True, True, 201.0)
    assert (ep["title"], ep["sub"], ep["ready"]) == ("S01E02", "Show", False)   # that episode is not on the PC yet
    assert gone["gone"] and lost["gone"]                                    # the video left; the file is not one of it


def test_the_order_a_list_plays_in():
    assert playlists.play_order(4, 2, False) == [0, 1, 2, 3]
    order = playlists.play_order(6, 4, True, random.Random(1))
    assert order[0] == 4 and sorted(order) == list(range(6)) and order != [4, 0, 1, 2, 3, 5]
    assert playlists.play_order(0, 0, True) == []
    assert playlists.step([0, 1, 2], 1, +1, "off") == 2
    assert playlists.step([0, 1, 2], 2, +1, "off") == -1                    # the list is over
    assert playlists.step([0, 1, 2], 2, +1, "all") == 0
    assert playlists.step([0, 1, 2], 0, -1, "off") == 0 and playlists.step([0, 1, 2], 0, -1, "all") == 2
    assert playlists.step([0, 1, 2], 2, +1, "one") == -1                    # Next still moves on; the end is the end
    assert playlists.step([], 0, +1, "all") == -1


def test_a_phone_keeps_its_own_playlists_on_the_pc(tmp_path):
    """pl.*: every phone is a Viewer and may make lists; another phone's can be seen, never changed; unpairing drops them."""
    assert all(ACTIONS[a] == "viewer" for a in ACTIONS if a.startswith("pl."))
    book = PhoneBook(str(tmp_path / "deck"))
    host = LibraryHost(FakeLib(), book)
    host.lists = Playlists(str(tmp_path / "playlists.json"))
    srv = DeckServer(book, Info("Test PC", "1.33.16", 13316), host, port=0, bind="127.0.0.1")
    assert srv.start()
    try:
        def phone(name):
            offer = srv.new_offer()
            ph = Phone(srv.port, device=name)
            ph.pair(offer.code, offer.k)
            ph.wait("state")
            return ph
        a, b = phone("phone-a"), phone("phone-b")
        assert a.cmd("pl.lists")["r"] == {"lists": [], "next": -1, "keep": 20.0}     # keep: a crossfade's reach
        pid = a.cmd("pl.new", name="Night drive")["r"]["id"]
        assert a.cmd("pl.new", name="  ")["err"] == "bad_args"
        r = a.cmd("pl.add", id=pid, items=[["album", -2], ["film", -2], ["show", 3]])["r"]
        assert r == {"added": 5, "count": 5}                                # the album came in as its three tracks
        assert a.cmd("pl.add", id=pid, items=[["album", 1]])["r"] == {"added": 0, "count": 5}
        assert a.cmd("pl.add", id=pid, items=[["nope", -2]])["err"] == "not_found"
        assert a.cmd("pl.add", id=pid, items=[])["err"] == "bad_args"
        got = a.cmd("pl.get", id=pid)["r"]
        assert got["name"] == "Night drive" and got["count"] == 5 and got["next"] == -1
        assert [(i["id"], i["file"]) for i in got["items"]] == [("album", 0), ("album", 1), ("album", 2), ("film", -1), ("show", 3)]
        assert got["items"][0] == {"id": "album", "file": 0, "title": "Song 1", "sub": "The Band", "music": True,
                                   "ready": True, "art": "", "length": 200.0, "gone": False}
        assert a.cmd("pl.move", **{"id": pid, "from": 4, "to": 0})["ok"] and a.cmd("pl.remove", id=pid, at=1)["ok"]
        assert [(i["id"], i["file"]) for i in a.cmd("pl.get", id=pid)["r"]["items"]] == [
            ("show", 3), ("album", 1), ("album", 2), ("film", -1)]
        assert a.cmd("pl.rename", id=pid, name="Morning")["ok"]
        assert a.cmd("pl.lists")["r"]["lists"] == [{"id": pid, "name": "Morning", "count": 4, "art": []}]

        # the other phone has none of its own; it sees and reads this one, and can't touch it
        host.lists.name_of = lambda owner: owner.title()
        assert b.cmd("pl.lists")["r"]["lists"] == [] and a.cmd("pl.shared")["r"]["lists"] == []
        assert b.cmd("pl.shared")["r"] == {"lists": [{"id": pid, "name": "Morning", "count": 4, "art": [], "by": "Phone-A"}],
                                           "next": -1, "keep": 20.0}
        got = b.cmd("pl.get", id=pid)["r"]
        assert len(got["items"]) == 4 and got["mine"] is False and got["by"] == "Phone-A"
        assert a.cmd("pl.get", id=pid)["r"]["mine"] is True
        for action, args in (("pl.rename", {"name": "x"}), ("pl.delete", {}), ("pl.remove", {"at": 0}),
                             ("pl.move", {"from": 0, "to": 1}), ("pl.add", {"items": [["film", -2]]})):
            assert b.cmd(action, id=pid, **args)["err"] == "not_found"
        assert len(a.cmd("pl.get", id=pid)["r"]["items"]) == 4
        assert a.cmd("pl.delete", id=pid)["ok"] and a.cmd("pl.lists")["r"]["lists"] == []

        keep = b.cmd("pl.new", name="B's")["r"]["id"]
        host.lists.keep_owners(["phone-a"])                                 # phone-b was unpaired
        assert host.lists.lists("phone-b") == [] and keep
    finally:
        srv.stop()


# -- this PC's own lists and the list that plays (Backend) -------------------------------------------------------------
class PlayLib(FakeLib):
    """FakeLib that "plays": the Backend's calls, with what played written down in `played`."""

    class St:
        ready, url, rush_piece = True, "http://127.0.0.1:1/x", -1

        def head_ready(self):
            return True

        def has_metadata(self):
            return True

        def segments(self):
            return []

        def cells(self, n):
            return []

    def __init__(self):
        super().__init__()
        self.current = {"film": 0, "album": 0, "show": 1}
        self.played = []
        self.streamer = None
        self.streaming_id = ""
        self.moving = False

    def set_rate_limits(self, *a): pass
    def set_peer_limit(self, *a): pass
    def set_storage_limit(self, *a): pass
    def poll(self): return []
    def save_index(self): pass
    def set_position(self, *a): pass
    def thumb_url(self, lid): return "file:///" + lid + ".jpg"
    def episode_resume(self, lid): return 0.0
    def current_video(self, lid): return self.current[lid]
    def note_priorities(self, *a): pass

    def set_episode(self, lid, index):
        if index not in self._videos(lid):
            return False
        self.current[lid] = index
        return True

    def start_stream(self, lid):
        self.streamer, self.streaming_id = self.St(), lid
        self.played.append((lid, self.current[lid]))
        return self.streamer

    def stop_stream(self):
        self.streamer, self.streaming_id = None, ""


def test_the_pc_plays_its_list_in_order_shuffled_and_again(tmp_path):
    import shiboken6
    from PySide6.QtCore import QSettings
    from PySide6.QtGui import QGuiApplication

    from p2pstream.backend import Backend
    app = QGuiApplication.instance() or QGuiApplication([])
    lib = PlayLib()
    settings = QSettings(str(tmp_path / "s.ini"), QSettings.Format.IniFormat)
    b = Backend(lib, settings, lambda lang: None)
    try:
        b._timer.stop()
        b.use_playlists(Playlists(str(tmp_path / "playlists.json")))
        changes, replays = [], []
        b.playlistsChanged.connect(lambda: changes.append(1))
        b.queueReplay.connect(lambda: replays.append(1))
        moved = []
        b.queueMoved.connect(lambda was, to: moved.append((was, to)))
        pid = b.newPlaylist("Mix")
        assert pid and b.newPlaylist("  ") == "" and changes
        assert b.addToPlaylist(pid, "album", -2) == 3 and b.addToPlaylist(pid, "film", -2) == 1
        assert b.addToPlaylist(pid, "show", 3) == 1 and b.addToPlaylist(pid, "album", 1) == 0
        assert b.addToPlaylist(pid, "nothing", -2) == -2 and b.addToPlaylist("no-list", "film", -2) == -2
        assert b.playlists()[0]["count"] == 5 and b.playlists()[0]["covers"] == ["file:///album.jpg"] * 3 + ["file:///film.jpg"]
        rows = b.playlistItems(pid)
        assert [(r["lid"], r["file"]) for r in rows] == [("album", 0), ("album", 1), ("album", 2), ("film", -1), ("show", 3)]
        assert rows[0]["title"] == "Song 1" and rows[0]["sub"] == "The Band" and rows[3]["title"] == "Film"

        # in order, from the third item; Next and Previous; the end of the list
        assert b.playPlaylist(pid, 2) and lib.played[-1] == ("album", 2) and b.page == "player"
        assert b.queue["at"] == 2 and b.queue["no"] == 3 and b.queue["count"] == 5 and b.queue["next"] and b.queue["prev"]
        assert not moved
        assert b.queueStep(1) and lib.played[-1] == ("film", 0) and b.lessonId == "film"
        assert moved == [("album", "film")]       # on to another video: a live room goes along (deckbridge.liveMove)
        assert b.queueStep(1) and lib.played[-1] == ("show", 3) and not b.queue["next"]
        assert not b.queueStep(1) and b.queue["at"] == 4          # over: the last one stays
        assert b.queueStep(-1) and lib.played[-1] == ("film", 0)
        # repeat all goes round; a row picked in the queue panel
        b.queueRepeat = "all"
        assert b.queueJump(4) and b.queueStep(1) and lib.played[-1] == ("album", 0) and b.queue["no"] == 1
        assert b.queueStep(-1) and lib.played[-1] == ("show", 3)
        b.queueRepeat = "off"

        # the list is edited while it plays: what plays stays, the order follows the list
        b.movePlaylistItem(pid, 4, 0)
        assert b.queue["at"] == 0 and b.queue["no"] == 1
        assert b.queueStep(1) and lib.played[-1] == ("album", 0)
        b.removeFromPlaylist(pid, 0)                                # the one that played before goes
        assert b.queue["at"] == 0 and b.queue["count"] == 4

        # shuffle: what plays is first, then every other item once
        b.queueShuffle = True
        assert b.queue["no"] == 1 and b.queue["at"] == 0
        seen = [0]
        while b.queueStep(1):
            seen.append(b.queue["at"])
        assert sorted(seen) == [0, 1, 2, 3] and len(seen) == 4
        assert [r["at"] for r in b.queueItems()] == seen
        b.queueShuffle = False

        # a video picked by hand ends the list; so does leaving the player
        b.play("film") if b.lessonId != "film" else b.play("show")
        assert b.queue == {}
        assert b.playPlaylist(pid, 0) and b.queue["id"] == pid
        b.leavePlayer(0, 0)
        assert b.queue == {} and b.page == "library"

        # a list of one item with repeat all: the same file from its start, its stream is not opened again
        one = b.newPlaylist("One")
        b.addToPlaylist(one, "film", -2)
        b.queueRepeat = "all"
        assert b.playPlaylist(one, -1)
        n = len(lib.played)
        assert b.queueStep(1) and replays == [1] and len(lib.played) == n
        # a video that left the library is stepped over; nothing left = the list does not start
        del lib.lessons["film"]
        assert not b.playPlaylist(one, 0) and b.queue == {}
        assert b.playlistItems(one)[0]["gone"]
        b.deletePlaylist(one)
        assert [p["name"] for p in b.playlists()] == ["Mix"]

        # a phone's list: it shows and plays here, this PC can't change it, and it is followed as its owner edits it
        import threading
        store = b._lists
        store.name_of = lambda owner: "Ann"
        theirs = store.create("phone-a", "Hers")
        store.add("phone-a", theirs, [("album", 0), ("album", 1)])
        assert [(p["id"], p["by"], p["other"]) for p in b.sharedPlaylists()] == [(theirs, "Ann", True)]
        b.queueRepeat = "off"
        assert b.playPlaylist(theirs, 0) and lib.played[-1] == ("album", 0) and b.queue["count"] == 2
        b.deletePlaylist(theirs); b.renamePlaylist(theirs, "x"); b.removeFromPlaylist(theirs, 0)
        assert b.addToPlaylist(theirs, "show", 3) == -2 and store.get("phone-a", theirs)["name"] == "Hers"
        app.processEvents()
        n = len(changes)
        t = threading.Thread(target=lambda: store.add("phone-a", theirs, [("album", 2)]))     # from a deck thread
        t.start(); t.join()
        assert len(changes) == n                                    # not on that thread
        app.processEvents()
        assert len(changes) == n + 1 and b.queue["count"] == 3
    finally:
        b._timer.stop()
        shiboken6.delete(b)


# -- crossfade: the end of a song on a second libmpv (crossfade.py) ----------------------------------------------------
def test_a_songs_tail_fades_out_and_the_next_one_comes_up(tmp_path):
    import math
    import struct
    import time
    import wave

    from p2pstream import crossfade

    # the fade-in's curve: silent, then up, and with the tail's fade-out the same loudness all the way
    assert crossfade.gain_db(0, 5) == crossfade.FLOOR_DB and crossfade.gain_db(5, 5) == 0.0 and crossfade.gain_db(9, 5) == 0.0
    assert -3.2 < crossfade.gain_db(2.5, 5) < -2.9
    assert crossfade.clean_seconds("7") == 7 and crossfade.clean_seconds(99) == 15 and crossfade.clean_seconds(-1) == 0
    assert crossfade.clean_seconds("x") == crossfade.SECONDS

    # a 10 s tone; its last 4 s played by a Tail into a WAV file
    src, out = str(tmp_path / "song.wav"), str(tmp_path / "tail.wav")
    with wave.open(src, "wb") as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(48000)
        w.writeframes(b"".join(struct.pack("<hh", v, v) for v in
                               (int(12000 * math.sin(2 * math.pi * 440 * i / 48000)) for i in range(480000))))
    tail = crossfade.Tail()
    said = []                                    # mpv's own words, shown if the tail never ends (it did not, now and then)
    assert tail.prepare(src, 6.0, 4.0, 100.0, False, "", "", ao="pcm", ao_pcm_file=out.replace("\\", "/"),
                        audio_format="s16", audio_samplerate=48000, audio_channels="stereo", loglevel="v",
                        log_handler=lambda lvl, part, text: said.append(f"{part}: {text.strip()}")) and tail.ready
    time.sleep(0.5)
    assert not tail.started and tail.go() and tail.started
    for _ in range(100):                     # it stops itself at the end of the file
        if not tail.ready:
            break
        time.sleep(0.1)
    assert not tail.ready and crossfade._tails == [], "\n".join(said[-40:])
    with wave.open(out, "rb") as w:
        n, rate = w.getnframes(), w.getframerate()
        data = struct.unpack("<%dh" % (n * 2), w.readframes(n))
    assert 3.6 < n / rate < 4.4              # from 6 s to the end

    def rms(a, b):
        part = data[int(a * rate) * 2:int(b * rate) * 2]
        return math.sqrt(sum(v * v for v in part) / max(1, len(part)))
    first, mid, last = rms(0.0, 0.3), rms(1.9, 2.1), rms(n / rate - 0.3, n / rate - 0.05)
    assert first > 7000 and 0.55 < mid / first < 0.85 and last < first * 0.2    # full, about -3 dB half way, then gone
    assert not tail.go()                     # nothing to play any more
    crossfade.stop_all()
