"""TMSP Deck on the PC: the tmsp/1 crypto (checked against Desktop Deck's wrapdesk/1 vectors), pairing, roles that
only the PC sets and checks on every command, and a phone playing a video over the LAN."""
import json
import os
import sys
import time
import urllib.request

import libtorrent as lt
import pytest
from websockets.sync.client import connect

from p2pstream.deck import crypto
from p2pstream.deck.host import PAGE_BYTES, LibraryHost, _page, _size
from p2pstream.deck.phones import REMOTE, VIEWER, PhoneBook
from p2pstream.deck.server import DeckHost, DeckServer, clean_look, clean_name, pair_uri
from p2pstream.deck.session import Info
from p2pstream.engine import Library
from p2pstream.engine.session import make_session

VECTORS = os.path.join(os.path.dirname(__file__), "data", "wrapdesk1.json")
OFF = dict(enable_dht=False, enable_lsd=False, enable_upnp=False, enable_natpmp=False)


# -- crypto ---------------------------------------------------------------------------------------------------------------
def test_crypto_matches_wrapdesk1_vectors():
    v = json.load(open(VECTORS, encoding="utf-8"))
    i, hs, ses = v["inputs"], v["handshake"], v["session"]
    t, n, c = i["token"], i["nonce"], i["cnonce"]
    assert crypto.auth_mac(t, n, c) == hs["auth_mac"]
    assert crypto.server_mac(t, n, c) == hs["smac"]
    assert crypto.mask_token(t, crypto.b64d(i["k"]), n, c) == hs["tokenx"]
    assert crypto.mask_token(t, bytes(16), n, c) == hs["tokenx_manual"]
    k = crypto.session_key(t, n, c)
    assert crypto.b64e(k) == ses["K"]
    c2s, s2c = crypto.frame_keys(k, "wrapdesk/1")
    assert (crypto.b64e(c2s), crypto.b64e(s2c)) == (ses["key_c2s"], ses["key_s2c"])
    for f in v["frames"]:
        key = c2s if f["dir"] == "C" else s2c
        assert crypto.seal_frame(key, f["dir"].encode(), f["q"], f["inner"], "wrapdesk/1") == f["x"]
        assert crypto.open_frame(key, f["dir"].encode(), f["q"], f["x"], "wrapdesk/1") == f["inner"]


def test_tmsp_frames_are_not_wrapdesk_frames():
    k = os.urandom(32)
    phone, pc = crypto.Channel(k, out=crypto.CLIENT), crypto.Channel(k, out=crypto.SERVER)
    first = json.loads(phone.seal('{"t":"ping"}'))
    assert json.loads(pc.open(first))["t"] == "ping"
    with pytest.raises(crypto.SealError):
        pc.open(first)                                   # the same frame again: replay
    desk = crypto.Channel(k, out=crypto.CLIENT, label="wrapdesk/1")
    with pytest.raises(crypto.SealError):
        crypto.Channel(k, out=crypto.SERVER).open(json.loads(desk.seal('{"t":"ping"}')))
    tampered = json.loads(crypto.Channel(k, out=crypto.CLIENT).seal("{}"))
    tampered["x"] = tampered["x"][:-2] + ("A" if tampered["x"][-2] != "A" else "B") + tampered["x"][-1]
    with pytest.raises(crypto.SealError):
        crypto.Channel(k, out=crypto.SERVER).open(tampered)


def test_phone_book_keeps_tokens_secret_and_roles(tmp_path):
    book = PhoneBook(str(tmp_path))
    tok = crypto.random_b64(32)
    book.add("phone-1", tok)
    raw = open(book.path, encoding="utf-8").read()
    if sys.platform == "win32":
        assert tok not in raw                       # DPAPI
    again = PhoneBook(str(tmp_path))
    assert again.token("phone-1") == tok and again.role("phone-1") == VIEWER
    assert again.home_id == book.home_id and again.agent_id == book.agent_id
    assert again.set_role("phone-1", REMOTE) and not again.set_role("phone-1", REMOTE)
    assert "token" not in again.phones()[0]
    with pytest.raises(ValueError):
        again.set_role("phone-1", "admin")


def test_pairing_a_phone_again_keeps_where_it_stopped(tmp_path):
    """An iPhone paired before the relay was paired again by link from outside: its 8 positions were wiped."""
    book = PhoneBook(str(tmp_path))
    book.add("phone-1", crypto.random_b64(32))
    book.set_role("phone-1", REMOTE)
    book.set_position("phone-1", "abc:3", 120.0, 1500.0)
    tok = crypto.random_b64(32)
    book.add("phone-1", tok)
    assert book.token("phone-1") == tok and book.role("phone-1") == VIEWER   # starts over as a Viewer
    assert book.position("phone-1", "abc:3")["p"] == 120.0                  # but keeps its place


def test_long_lists_come_in_pages_that_fit_a_frame():
    """An album of 100 tracks with Thai names was bigger than one frame: the phone got too_large and no list."""
    rows = [{"index": i, "no": i + 1, "name": f"{i:03d}. เพลงยอดนิยม อันดับที่ {i} - ศิลปินคนไทย.mp3", "size": 9_000_000,
             "progress": 1.0, "current": False, "pc": {"p": 0, "d": 0, "w": False}, "me": None} for i in range(100)]
    got, start, pages = [], 0, 0
    while start != -1:
        page, start = _page(rows, start, PAGE_BYTES)
        assert page and _size({"t": "ack", "id": 1, "ok": True, "r": {"list": page, "next": start}}) <= crypto.MAX_INNER_BYTES
        got += page
        pages += 1
    assert got == rows and pages > 1
    assert _page(rows, 100, PAGE_BYTES) == ([], -1)
    big = [{"name": "x" * 20_000}]
    assert _page(big, 0, 100) == (big, -1)          # one row always goes, even if it is too big (too_large then)
    with pytest.raises(ValueError):
        _page(rows, -1, PAGE_BYTES)


def test_album_track_covers_are_served_only_as_pictures(tmp_path):
    """`video` remembers each track's cover (tags or cover.jpg); the cover server asks for "<lid>:<index>"."""
    pic, other = tmp_path / "cover.jpg", tmp_path / "notes.txt"
    pic.write_bytes(bytes([0xFF, 0xD8])), other.write_text("x")
    host = LibraryHost(type("L", (), {"lessons": {}})(), None)
    assert host._track_art("a", {"index": 3, "cover": pic.as_uri()}) is True
    assert host._track_art("a", {"index": 4, "cover": ""}) is False
    host._art["a:5"] = str(other)                     # never anything but a picture
    assert host.cover("a:3") == str(pic) and host.cover("a:4") is None and host.cover("a:5") is None



def test_album_track_bands_are_worked_out_on_the_pc(tmp_path):
    """The phone's ffmpeg can't measure sound: the PC decodes a finished track into 16 bands, 20 frames a second."""
    import math
    import struct
    import time
    import wave
    from p2pstream.audio import BANDS
    from p2pstream.deck import bands
    src = tmp_path / "tone.wav"
    with wave.open(str(src), "wb") as w:              # 2 s of 1 kHz, then 1 s of silence
        w.setnchannels(2), w.setsampwidth(2), w.setframerate(44100)
        w.writeframes(b"".join(struct.pack("<hh", v, v) for v in
                               (int(12000 * math.sin(2 * math.pi * 1000 * i / 44100)) if i < 88200 else 0
                                for i in range(132300))))
    lib = type("L", (), {"lessons": {"a": type("Ls", (), {"save_path": str(tmp_path)})()},
                         "cover_dir": str(tmp_path / "covers")})()
    host = LibraryHost(lib, None)
    assert host.bands("a:0") is None                  # not listed whole yet: unknown
    row = host._track("a", {"index": 0, "progress": 1.0, "file": "tone.wav", "title": "Tone", "artist": "",
                            "codec": "WAV", "rate": 44100, "bits": 16, "channels": 2, "length": 3.0})
    assert row["sound"] == {"codec": "WAV", "rate": 44100, "bits": 16, "channels": 2, "bitrate": 0, "length": 3.0}
    deadline = time.time() + 60
    while (path := host.bands("a:0")) is None and time.time() < deadline:
        time.sleep(0.2)
    assert path and path.endswith("0.bands")
    data = open(path, "rb").read()
    n = len(BANDS)
    assert len(data) % n == 0 and 55 <= len(data) // n <= 62
    tone = [data[f * n:(f + 1) * n] for f in range(5, 35)]
    loud = max(range(n), key=lambda i: sum(fr[i] for fr in tone))
    assert abs(BANDS[loud] - 1000) == min(abs(b - 1000) for b in BANDS)
    assert max(data[48 * n:]) < 40                     # the silence is quiet
    assert bands.parse("frame:0 pts:0 pts_time:0.06\nlavfi.astats.2.RMS_level=-6\nlavfi.astats.3.RMS_level=-inf\n") == \
        bytes([0] * n) + bytes([0, 255] + [0] * (n - 2))

def test_pair_uri():
    u = pair_uri(["192.168.1.20", "10.0.0.5"], 47295, "123456", "Living room PC", "pc-x", "home-y", bytes(range(16)))
    assert u.startswith("tmsp://pair?v=1&h=192.168.1.20%2C10.0.0.5&p=47295&c=123456&n=Living%20room%20PC")
    assert "&k=AAECAwQFBgcICQoLDA0ODw" in u
    link = pair_uri([], 47295, "123456", "PC", "pc-x", "home-y", bytes(range(16)), "r" * 22, "link.example")
    assert link.startswith("tmsp://pair?v=1&p=47295&") and "h=" not in link   # a friend's link: no house addresses


def test_the_qr_leaves_out_virtual_switches(monkeypatch):
    from p2pstream.cast import net
    monkeypatch.setattr(net.os, "name", "nt")
    monkeypatch.setattr(net, "local_ipv4s", lambda: ["192.168.1.187", "100.73.250.50", "172.25.192.1"])
    monkeypatch.setattr(net, "_routed_windows", lambda: {"192.168.1.187"})
    monkeypatch.setattr(net, "local_ip_for", lambda host: "192.168.1.187")
    assert net.lan_ipv4s() == ["192.168.1.187", "100.73.250.50"]      # WSL's switch has no router; Tailscale stays
    monkeypatch.setattr(net, "_routed_windows", lambda: None)
    assert net.lan_ipv4s() == ["192.168.1.187", "100.73.250.50", "172.25.192.1"]   # tables unread: all, as before


def test_ice_asks_stun_only_from_addresses_with_a_router(monkeypatch):
    """aioice waited 5 s for STUN answers that can't come through WSL's switch or Tailscale before the PC answered."""
    from p2pstream.cast import net
    from p2pstream.deck import p2p
    every = lambda v4, v6: ["169.254.9.9", "100.73.250.50", "2405:9800::1", "192.168.1.187", "172.25.192.1"]
    monkeypatch.setattr(net, "routed_ipv4s", lambda: {"192.168.1.187"})
    assert p2p._host_addresses(every)(True, True) == ["2405:9800::1", "192.168.1.187"]
    monkeypatch.setattr(net, "routed_ipv4s", lambda: None)
    assert p2p._host_addresses(every)(True, True) == every(True, True)      # unknown: as aioice found them


# -- a phone, in Python (the Dart client does the same) -------------------------------------------------------------------
class Phone:
    def __init__(self, port: int, device: str = "phone-a", token: str | None = None):
        self._cm = connect(f"ws://127.0.0.1:{port}", open_timeout=5)
        self.ws = self._cm.__enter__()
        self.hello = json.loads(self.ws.recv(5))
        self.device = device
        self.token = token
        self.ch = None
        self.next_id = 1
        self.events = []

    def pair(self, code: str, k: bytes):
        cn = crypto.random_b64(16)
        self.ws.send(json.dumps({"t": "pair", "code": code, "device": self.device, "cnonce": cn}))
        r = json.loads(self.ws.recv(5))
        if r["t"] != "paired":
            return r
        self.token = crypto.mask_token(r["tokenx"], k, self.hello["nonce"], cn)
        assert crypto.mac_equals(r["smac"], crypto.server_mac(self.token, self.hello["nonce"], cn))
        self._open(cn)
        return r

    def auth(self):
        cn = crypto.random_b64(16)
        self.ws.send(json.dumps({"t": "auth", "device": self.device, "cnonce": cn,
                                 "mac": crypto.auth_mac(self.token, self.hello["nonce"], cn)}))
        r = json.loads(self.ws.recv(5))
        if r["t"] == "authed":
            assert crypto.mac_equals(r["smac"], crypto.server_mac(self.token, self.hello["nonce"], cn))
            self._open(cn)
        return r

    def _open(self, cn):
        self.ch = crypto.Channel(crypto.session_key(self.token, self.hello["nonce"], cn), out=crypto.CLIENT)
        self.send({"t": "intro", "name": "Test phone", "kind": "android", "app": "1.19.0", "build": 11900,
                   "model": "Pixel 9", "os": "Android 16"})

    def send(self, m):
        self.ws.send(self.ch.seal(json.dumps(m)))

    def recv(self, timeout=10):
        return json.loads(self.ch.open(json.loads(self.ws.recv(timeout))))

    def wait(self, t, timeout=10):
        end = time.time() + timeout
        while True:
            m = self.recv(max(0.1, end - time.time()))
            if m["t"] == t:
                return m
            if m["t"] == "event":
                self.events.append(m)

    def cmd(self, a, timeout=30, **v):
        cid = self.next_id
        self.next_id += 1
        self.send({"t": "cmd", "id": cid, "a": a, "v": v})
        end = time.time() + timeout
        while True:
            m = self.recv(max(0.1, end - time.time()))
            if m["t"] == "ack" and m["id"] == cid:
                return m

    def close(self):
        self.ws.close()


class FakeHost(DeckHost):
    def __init__(self):
        self.ran = []
        self.gone = []

    def state_for(self, device, role):
        return {"videos": 0}

    def run(self, device, role, action, v, session):
        self.ran.append((device, role, action))
        return {"videos": []} if action == "library" else {}

    def phone_gone(self, device):
        self.gone.append(device)


@pytest.fixture
def deck(tmp_path):
    host = FakeHost()
    srv = DeckServer(PhoneBook(str(tmp_path)), Info("Test PC", "1.19.0", 11900), host, port=0, bind="127.0.0.1")
    assert srv.start(), srv.error
    yield srv, host
    srv.stop()


def _until(cond, timeout=5):
    end = time.time() + timeout
    while not cond():
        assert time.time() < end
        time.sleep(0.02)


def test_pair_then_only_the_pc_makes_a_phone_remote(deck):
    srv, host = deck
    offer = srv.new_offer()
    p = Phone(srv.port)
    assert p.hello["proto"] == "tmsp/1" and p.hello["build"] == 11900 and p.hello["home"] == srv.book.home_id
    assert p.pair(offer.code, offer.k)["t"] == "paired"
    st = p.wait("state")
    assert st["role"] == VIEWER and st["name"] == "Test PC" and st["covers"].startswith("http://127.0.0.1:")
    row = srv.book.phones()[0]
    assert (row["model"], row["os"], row["app"], row["build"]) == ("Pixel 9", "Android 16", "1.19.0", 11900)
    _until(lambda: srv.online() == {"phone-a"})

    assert p.cmd("library")["ok"]
    for a in ("pauseAll", "limits", "online", "pause", "peers"):          # a Viewer runs nothing of the PC's
        assert p.cmd(a, paused=True)["err"] == "not_allowed"
    assert p.cmd("setRole", role="remote")["err"] == "unknown_action"   # no phone changes a role, its own included
    assert all(a == "library" for _, _, a in host.ran)

    assert srv.set_role("phone-a", REMOTE)
    assert p.wait("state")["role"] == REMOTE                              # at once, without pairing again
    assert p.cmd("pauseAll", paused=True)["ok"]
    srv.set_role("phone-a", VIEWER)
    assert p.wait("state")["role"] == VIEWER
    assert p.cmd("pauseAll", paused=False)["err"] == "not_allowed"
    p.close()

    again = Phone(srv.port, token=p.token)                            # reconnecting: auth with the stored token
    assert again.auth()["t"] == "authed"
    assert again.wait("state")["role"] == VIEWER
    srv.unpair("phone-a")
    with pytest.raises(Exception):
        again.cmd("library", timeout=3)
    _until(lambda: "phone-a" in host.gone)
    late = Phone(srv.port, token=p.token)
    assert late.auth() == {"t": "error", "code": "auth_failed"}


def test_the_pc_names_itself_for_phones_and_they_see_it_at_once(deck):
    srv, _ = deck
    assert clean_name("  Living\troom \x00 TV  ") == "Living room TV" and len(clean_name("x" * 99)) == 40
    offer = srv.new_offer()
    p = Phone(srv.port)
    assert p.pair(offer.code, offer.k)["t"] == "paired"
    assert p.wait("state")["name"] == "Test PC"
    srv.book.pc_name = "Movie night"                   # what DeckBridge.setPcName does
    srv.set_name("Movie night")
    assert p.wait("state")["name"] == "Movie night"   # the phone renames it at once, no reconnect
    assert "&n=Movie%20night&" in srv.pair_uri(srv.new_offer(), ["127.0.0.1"])
    p.close()
    again = Phone(srv.port, token=p.token)
    assert again.auth()["t"] == "authed" and again.wait("state")["name"] == "Movie night"
    again.close()
    assert PhoneBook(srv.book.folder).pc_name == "Movie night"   # kept in phones.json


def test_the_pcs_picture_and_colour_reach_every_phone(deck):
    srv, _ = deck
    assert clean_look({"icon": "rocket", "color": 7}) == {"icon": "screen", "color": "violet"}   # unknown: defaults
    offer = srv.new_offer()
    p = Phone(srv.port)
    assert p.pair(offer.code, offer.k)["t"] == "paired"
    p.wait("state")
    srv.book.pc_look = {"icon": "tv", "color": "coral"}     # what DeckBridge.setPcLook does
    srv.set_look({"icon": "tv", "color": "coral"})
    assert p.wait("state")["look"] == {"icon": "tv", "color": "coral"}   # at once, no reconnect
    p.close()
    again = Phone(srv.port, token=p.token)
    assert again.auth()["t"] == "authed" and again.wait("state")["look"] == {"icon": "tv", "color": "coral"}
    again.close()
    assert PhoneBook(srv.book.folder).pc_look == {"icon": "tv", "color": "coral"}


def test_phones_learn_the_pcs_link_address_for_share_links(deck):
    srv, _ = deck
    offer = srv.new_offer()
    p = Phone(srv.port)
    assert p.pair(offer.code, offer.k)["t"] == "paired"
    assert "share" not in p.wait("state")                      # Link is off: nothing to share by
    srv.set_share("https://link.example/AAAAAAAAAAAAAAAAAAAAAA")
    assert p.wait("state")["share"] == "https://link.example/AAAAAAAAAAAAAAAAAAAAAA"
    p.close()
    again = Phone(srv.port, token=p.token)
    assert again.auth()["t"] == "authed" and again.wait("state")["share"].endswith("/AAAAAAAAAAAAAAAAAAAAAA")
    srv.set_share("")                                          # Link turned off
    assert "share" not in again.wait("state")
    again.close()


def test_a_blocked_phone_stays_paired_but_is_turned_away(deck, monkeypatch):
    srv, host = deck
    offer = srv.new_offer()
    p = Phone(srv.port)
    p.pair(offer.code, offer.k)
    p.wait("state")
    srv.set_role("phone-a", REMOTE)
    assert srv.block("phone-a", 3600)                                   # a soft ban: an hour
    with pytest.raises(Exception):
        p.cmd("library", timeout=3)                                     # dropped at once
    _until(lambda: "phone-a" in host.gone)                              # and what it watched stops
    r = Phone(srv.port, token=p.token).auth()
    assert r["code"] == "blocked" and time.time() + 3500 < r["until"] <= time.time() + 3601
    stranger = Phone(srv.port, device="phone-a", token="A" * 43)       # only the phone itself learns of the block
    assert stranger.auth() == {"t": "error", "code": "auth_failed"}

    row = srv.book.phones()[0]
    assert row["role"] == REMOTE and row["block"] > time.time()          # still paired, role kept
    real = time.time
    monkeypatch.setattr(time, "time", lambda: real() + 3700)            # the hour is over
    assert Phone(srv.port, token=p.token).auth()["t"] == "authed"
    monkeypatch.setattr(time, "time", real)

    srv.block("phone-a", None)                                          # until the PC lifts it
    assert Phone(srv.port, token=p.token).auth() == {"t": "error", "code": "blocked", "until": 0}
    assert srv.book.phones()[0]["block"] == -1
    assert srv.unblock("phone-a")
    back = Phone(srv.port, token=p.token)
    assert back.auth()["t"] == "authed" and back.wait("state")["role"] == REMOTE


def test_codes_are_one_use_and_die_after_three_wrong_tries(deck):
    srv, _ = deck
    offer = srv.new_offer()
    for _ in range(2):
        assert Phone(srv.port).pair("000000" if offer.code != "000000" else "111111", offer.k)["code"] == "bad_code"
    assert Phone(srv.port).pair("999999" if offer.code != "999999" else "111111", offer.k)["code"] == "expired"
    assert Phone(srv.port).pair(offer.code, offer.k)["code"] == "expired"      # dead even with the right code
    offer = srv.new_offer()
    assert Phone(srv.port, "phone-b").pair(offer.code, offer.k)["t"] == "paired"
    assert Phone(srv.port, "phone-c").pair(offer.code, offer.k)["code"] == "expired"   # one use


def test_nothing_before_auth_and_a_bad_frame_drops_the_phone(deck):
    srv, host = deck
    p = Phone(srv.port)
    p.ws.send(json.dumps({"t": "cmd", "id": 1, "a": "library", "v": {}}))
    assert json.loads(p.ws.recv(5)) == {"t": "error", "code": "auth_required"}
    offer = srv.new_offer()
    q = Phone(srv.port)
    q.pair(offer.code, offer.k)
    q.wait("state")
    q.ws.send(json.dumps({"t": "s", "q": 1, "x": "AAAA"}))             # wrong sequence and junk
    with pytest.raises(Exception):
        q.ws.recv(3)
        q.ws.recv(3)
    assert host.ran == []


# -- a phone watching a real video ----------------------------------------------------------------------------------------
def test_a_viewer_plays_a_paused_video_and_it_is_paused_again_after(tmp_path):
    src_dir = tmp_path / "src" / "Film"
    src_dir.mkdir(parents=True)
    data = os.urandom(3 * 1024 * 1024)
    (src_dir / "film.mp4").write_bytes(data)
    t = lt.create_torrent(lt.list_files(str(src_dir)))
    lt.set_piece_hashes(t, str(src_dir.parent))
    ti = lt.torrent_info(t.generate())
    seeder = make_session(46896, **OFF)
    p = lt.add_torrent_params()
    p.ti = ti
    p.save_path = str(src_dir.parent)
    sh = seeder.add_torrent(p)
    _until(lambda: sh.status().is_seeding, 60)

    lib = Library(make_session(46897, **OFF), str(tmp_path / "data"), str(tmp_path / "Videos"))
    lesson, _ = lib.add(lt.make_magnet_uri(ti))
    lib.handles[lesson.id].connect_peer(("127.0.0.1", 46896))
    _until(lambda: lib.handles[lesson.id].status().has_metadata, 60)
    lib.set_paused(lesson.id, True)

    book = PhoneBook(str(tmp_path / "deck"))
    host = LibraryHost(lib, book)
    srv = DeckServer(book, Info("Test PC", "1.19.0", 11900), host, port=0, bind="127.0.0.1")
    assert srv.start()
    try:
        offer = srv.new_offer()
        ph = Phone(srv.port)
        ph.pair(offer.code, offer.k)
        ph.wait("state")
        videos = ph.cmd("library")["r"]["videos"]
        assert [v["id"] for v in videos] == [lesson.id] and videos[0]["state"] == "paused"
        assert "peers" not in videos[0] and "down" not in videos[0]          # a Viewer sees no swarm
        r = ph.cmd("play", id=lesson.id)
        assert r["ok"], r
        url = r["r"]["url"]
        assert url.startswith("http://127.0.0.1:") and r["r"]["size"] == len(data)
        assert not lib.lessons[lesson.id].paused                              # resumed for this viewing
        req = urllib.request.Request(url, headers={"Range": "bytes=1000000-1065535"})
        with urllib.request.urlopen(req, timeout=60) as f:
            assert f.status == 206 and f.read() == data[1000000:1065536]
        tr = host.traffic()                                                    # the Phones page's "now" numbers
        assert tr["phone-a"]["sent"] == 65536 and tr["phone-a"]["progress"] == 1.0
        assert ph.cmd("position", id=lesson.id, episode=r["r"]["episode"], position=42.0, duration=600.0)["ok"]
        # a crossfade: the next song is asked for with `keep`, and what played can be read that long after
        r2 = ph.cmd("play", id=lesson.id, keep=2)
        assert r2["ok"], r2
        old, url = url, r2["r"]["url"]
        assert old != url
        for u in (old, url):
            with urllib.request.urlopen(urllib.request.Request(u, headers={"Range": "bytes=0-9"}), timeout=60) as f:
                assert f.read() == data[:10]

        def gone():
            try:
                urllib.request.urlopen(old, timeout=3).close()
            except OSError:
                return True
            return False
        _until(gone, 15)
        assert not lib.lessons[lesson.id].paused                              # the one that plays keeps it going
        assert ph.cmd("stop", id=lesson.id)["ok"]
        assert lib.lessons[lesson.id].paused                                  # and paused again
        with pytest.raises(OSError):
            urllib.request.urlopen(url, timeout=3)
        assert ph.cmd("video", id=lesson.id)["r"]["me"]["p"] == 42.0
        assert ph.cmd("video", id="nope")["err"] == "not_found"
        mine = ph.cmd("phones")["r"]["phones"]                                 # a Viewer sees its own phone only
        assert len(mine) == 1 and mine[0]["you"] and mine[0]["online"] and mine[0]["role"] == "viewer"
        assert "token" not in mine[0]
        assert ph.cmd("peers", id=lesson.id)["err"] == "not_allowed"
        assert srv.set_role("phone-a", REMOTE)
        ph.wait("state")
        swarm = ph.cmd("peers", id=lesson.id)["r"]                            # the Peers screen: slim rows
        assert swarm["total"] >= len(swarm["peers"]) and all(set(r) >= {"address", "client", "down", "up"} for r in swarm["peers"])
        assert ph.cmd("peers", id="nope")["err"] == "not_found"
        assert ph.cmd("limits", down=0, up=-1)["ok"]                         # -1 = don't upload
        assert lib.rate_limits() == (0, -1)
        assert ph.cmd("limits", down=0, up=-2)["ok"] is False
        assert ph.cmd("limits", down=0, up=0)["ok"] and lib.rate_limits() == (0, 0)
        ph.close()
    finally:
        srv.stop()
        host.stop_all()
        seeder.remove_torrent(sh)


def test_deck_port_is_kept_and_moves_on_when_taken(tmp_path, monkeypatch):
    """Another app on the deck port: the server takes the next one in the range the phone searches (not a random
    one) and remembers it, so it comes back there and paired phones find it."""
    import socket
    from p2pstream.deck import server as deck_server
    blocker = socket.socket()
    blocker.bind(("127.0.0.1", 0))
    blocker.listen(1)
    taken = blocker.getsockname()[1]
    monkeypatch.setattr(deck_server, "DEFAULT_PORT", taken)
    monkeypatch.setattr(deck_server, "PORT_SPAN", 3)
    book = PhoneBook(str(tmp_path))
    assert book.port == 0
    srv = DeckServer(book, Info("Test PC", "1.19.0", 11900), DeckHost(), port=taken, bind="127.0.0.1")
    assert srv.ports() == [taken, taken + 1, taken + 2, 0]
    try:
        assert srv.start()
        assert srv.port != taken
        assert book.port == srv.port
    finally:
        srv.stop()
        blocker.close()
    again = DeckServer(PhoneBook(str(tmp_path)), Info("Test PC", "1.19.0", 11900), DeckHost(), port=taken,
                       bind="127.0.0.1")
    assert again.ports()[0] == book.port            # the saved port first, before the default
    assert DeckServer(book, Info("T", "1", 1), DeckHost(), port=0).ports() == [0]   # tests: random only


def test_quitting_lets_go_of_threads_waiting_for_the_gui():
    """A worker thread asks the GUI thread for the library and waits up to 10 s. Once the app quits nobody answers:
    that wait kept the process alive after "Restart to update" started Setup, which gave up on the running app."""
    import concurrent.futures
    import threading

    from PySide6.QtGui import QGuiApplication

    from p2pstream import deckbridge

    # a QGuiApplication, as the tests after this one need (the first one made is the one they all get)
    app = QGuiApplication.instance() or QGuiApplication([])
    gui = deckbridge._Gui()
    assert gui(lambda: 7) == 7                              # on the GUI thread: at once
    got = []

    def ask():
        t0 = time.time()
        try:
            gui(lambda: 1)
        except BaseException as e:
            got.append((type(e), time.time() - t0))

    t = threading.Thread(target=ask)
    t.start()
    time.sleep(0.2)                                         # it waits: the event loop is not running
    gui.close()
    t.join(3)
    assert not t.is_alive() and got and got[0][0] is concurrent.futures.CancelledError and got[0][1] < 2
    with pytest.raises(RuntimeError):                       # and later calls from a worker don't wait at all
        concurrent.futures.ThreadPoolExecutor(1).submit(gui, lambda: 1).result(3)
    import shiboken6
    shiboken6.delete(gui)
    assert app is not None


def test_a_remote_phone_adds_videos_and_sends_the_pc_live(tmp_path):
    # a Remote phone runs the PC from anywhere: a magnet link, a .torrent file (in pieces that fit a frame) and
    # Go live / End live; a Viewer may do none of them
    import base64
    src_dir = tmp_path / "src" / "Film"
    src_dir.mkdir(parents=True)
    (src_dir / "film.mp4").write_bytes(os.urandom(6 * 1024 * 1024))
    t = lt.create_torrent(lt.list_files(str(src_dir)), 16 * 1024)      # small pieces: a .torrent of several frames
    lt.set_piece_hashes(t, str(src_dir.parent))
    blob = lt.bencode(t.generate())
    ti = lt.torrent_info(lt.bdecode(blob))
    assert len(blob) > 3 * 6144

    lib = Library(make_session(46897, **OFF), str(tmp_path / "data"), str(tmp_path / "Videos"))
    book = PhoneBook(str(tmp_path / "deck"))
    host = LibraryHost(lib, book)
    asked = []
    host.go_live = lambda lid: asked.append(lid) or ("" if lid in lib.lessons else "not_found")
    host.end_live = lambda: asked.append("end")
    srv = DeckServer(book, Info("Test PC", "1.19.0", 11900), host, port=0, bind="127.0.0.1")
    assert srv.start()
    try:
        offer = srv.new_offer()
        ph = Phone(srv.port)
        ph.pair(offer.code, offer.k)
        ph.wait("state")
        magnet = lt.make_magnet_uri(ti)
        for action, args in (("add", {"magnet": magnet}), ("goLive", {"id": "x"}), ("endLive", {}),
                             ("addFile", {"up": "a", "seq": 0, "data": "", "last": True})):
            assert ph.cmd(action, **args)["err"] == "not_allowed"            # a Viewer
        assert not lib.lessons and not asked
        assert srv.set_role("phone-a", REMOTE)
        ph.wait("state")

        assert ph.cmd("add", magnet="https://example.com/x.torrent")["err"] == "not_magnet"
        assert ph.cmd("add", magnet="magnet:?xt=urn:btih:nothex")["err"] == "bad_magnet"
        r = ph.cmd("add", magnet=magnet)
        assert r["ok"] and r["r"]["new"] and list(lib.lessons) == [r["r"]["id"]]
        lid = r["r"]["id"]
        assert ph.cmd("add", magnet=magnet)["r"] == {"id": lid, "new": False}     # twice: the same video
        lib.remove(lid, False)
        assert not lib.lessons

        parts = [blob[i:i + 6144] for i in range(0, len(blob), 6144)]
        for n, part in enumerate(parts):
            r = ph.cmd("addFile", up="u1", seq=n, data=base64.b64encode(part).decode(), last=n == len(parts) - 1)
            assert r["ok"], r
        assert r["r"]["new"] and list(lib.lessons) == [r["r"]["id"]]
        assert lib.handles[r["r"]["id"]].status().has_metadata                 # the file itself, not a magnet
        lid = r["r"]["id"]
        assert ph.cmd("addFile", up="u2", seq=1, data="", last=True)["err"] == "bad_args"     # out of step
        assert ph.cmd("addFile", up="u3", seq=0, data=base64.b64encode(b"not a torrent").decode(), last=True)["err"] == "bad_torrent"

        assert ph.cmd("goLive", id="nope")["err"] == "not_found"
        assert ph.cmd("goLive", id=lid)["ok"] and ph.cmd("endLive")["ok"]
        assert asked == ["nope", lid, "end"]
        ph.close()
    finally:
        srv.stop()
        host.stop_all()
