"""Link members (deck/links.py): browsers that watch this PC at its own address on the relay. They get in with an
invite link or an invite key (one use each), are always Viewers, and all go when the address is made anew."""
import hashlib
import json
import time

import pytest
from websockets.exceptions import ConnectionClosed
from websockets.sync.client import connect

from p2pstream.deck import crypto, links, relay
from p2pstream.deck.host import LibraryHost
from p2pstream.deck.links import LinkBook
from p2pstream.deck.phones import PhoneBook
from p2pstream.deck.server import DeckServer
from p2pstream.deck.session import Info

from test_deck import FakeHost, Phone, _until
from test_relay import KEY, FakeRelay


class Browser(Phone):
    """The web client's side: `join` with an invite, later `auth` with the token it got."""

    def __init__(self, url, device="", token=None):
        self._cm = connect(url, open_timeout=5)
        self.ws = self._cm.__enter__()
        self.hello = json.loads(self.ws.recv(5))
        self.device = device
        self.token = token
        self.ch = None
        self.next_id = 1
        self.events = []

    def join(self, kind, secret, rid, **intro):
        iid, k = links.invite_keys(kind, secret, rid)
        cn = crypto.random_b64(16)
        self.ws.send(json.dumps({"t": "join", "invite": iid, "cnonce": cn, **intro}))
        r = json.loads(self.ws.recv(5))
        if r["t"] == "joined":
            self.device = r["device"]
            self.token = crypto.mask_token(r["tokenx"], k, self.hello["nonce"], cn)
            assert crypto.mac_equals(r["smac"], crypto.server_mac(self.token, self.hello["nonce"], cn))
            self._open(cn)
        return r

    def _open(self, cn):
        self.ch = crypto.Channel(crypto.session_key(self.token, self.hello["nonce"], cn), out=crypto.CLIENT)
        self.send({"t": "intro", "name": "Ploy", "browser": "Safari", "os": "iPad", "app": "1.32.0", "build": 13200})


@pytest.fixture
def setup(tmp_path):
    fake = FakeRelay()
    host = FakeHost()
    phones = PhoneBook(str(tmp_path))
    srv = DeckServer(phones, Info("Test PC", "1.32.0", 13200, {"look": {"icon": "tv", "color": "mint"}}), host,
                     port=0, bind="127.0.0.1")
    assert srv.start(), srv.error
    book = LinkBook(str(tmp_path), phones.agent_id)
    gate = srv.link_gate(book)
    gate.start(fake.url, KEY)
    _until(lambda: gate.state == relay.ONLINE)
    yield srv, gate, book, host, fake
    srv.stop()
    fake.stop()


def _url(fake, book):
    return f"{fake.url}{relay.PHONE_PATH}{book.rid}"


def test_an_invite_gives_an_id_and_a_key_and_neither_is_the_invite():
    rid = "Zr4wLc8nHy3DpQ0aBcDeFg"
    secret = crypto.b64e(bytes(range(16)))
    iid, k = links.invite_keys(links.LINK, secret, rid)
    salt = b"tmsp-link/1:" + rid.encode()
    assert iid == crypto.b64e(crypto.hkdf(bytes(range(16)), salt, b"id", 12)) and len(k) == 16
    assert secret not in iid and links.invite_keys(links.LINK, secret, rid + "x")[0] != iid     # per address
    # a key is stretched first (it is short), and reads the same however it was typed
    kid, kk = links.invite_keys(links.KEY, "K7QM-3XPA", rid)
    ikm = hashlib.pbkdf2_hmac("sha256", b"K7QM3XPA", salt, links.KEY_ROUNDS, 32)
    assert kid == crypto.b64e(crypto.hkdf(ikm, salt, b"id", 12)) and kk == crypto.hkdf(ikm, salt, b"k", 16)
    assert links.invite_keys(links.KEY, " k7qm 3xpa ", rid) == (kid, kk)
    assert links.clean_key("K7QM-3XP") == "" and links.clean_key("K7QM-3XP0") == ""            # 0, 1, I, O: not used
    with pytest.raises(ValueError):
        links.invite_keys(links.KEY, "nope", rid)
    assert links.link_url("link.idevgis.com", rid) == f"https://link.idevgis.com/{rid}"
    assert links.link_url("ws://127.0.0.1:8797", rid) == f"http://127.0.0.1:8797/{rid}"


def test_the_first_browser_on_an_invite_link_is_the_member_and_the_next_needs_a_key(setup):
    srv, gate, book, host, fake = setup
    assert book.rid != srv.book.relay_secret and book.rid != relay.rid_of(srv.book.relay_secret)   # its own address
    inv = book.new_invite(links.LINK)
    assert [(v["state"], v["kind"]) for v in book.invites()] == [("waiting", "link")]
    assert book.invite_secret(inv["id"]) == inv["secret"] and inv["secret"] not in json.dumps(book.invites())

    a = Browser(_url(fake, book))
    assert a.hello["link"] is True and a.hello["via"] == "relay" and "home" not in a.hello
    r = a.join(links.LINK, inv["secret"], book.rid, name="Ploy", browser="Safari", os="iPad")
    assert r["t"] == "joined" and r["device"].startswith("web-")
    state = a.wait("state")
    assert state["role"] == "viewer" and state["link"] is True and state["name"] == "Test PC"
    assert state["look"] == {"icon": "tv", "color": "mint"} and "relay" not in state
    assert state["live"] == {"on": False}                          # no live room is open
    assert a.cmd("library")["ok"] and host.ran[-1] == (a.device, "viewer", "library")
    assert a.cmd("play", id="x")["err"] == "away"                  # video goes straight (p2p), not through the relay
    assert a.cmd("pauseAll", paused=True)["err"] == "not_allowed"  # never a Remote
    # the live room takes a Link member as it takes a phone: while one is open for it, it sees it and may come in
    assert a.cmd("live.state")["r"] == {"on": False} and a.cmd("live.join")["err"] == "not_found"
    room = srv.live
    room.on, room.who, room.name = True, "all", "Movie night"
    seen = a.cmd("live.state")["r"]
    assert seen["on"] and seen["name"] == "Movie night" and not seen["here"] and seen["people"] == []
    assert a.cmd("live.join")["err"] == "ended"                    # in, but this test's room has no video running
    assert a.cmd("live.chat", text="hi")["ok"] and room.messages == 1
    room.who, room.allowed = "chosen", {"some-phone"}              # a room for chosen ones: not this browser
    assert a.cmd("live.state")["r"] == {"on": False} and a.cmd("live.chat", text="hi")["err"] == "not_found"
    room.allowed = {a.device}
    assert a.cmd("live.state")["r"]["on"]
    room.on = False
    [m] = book.members()
    assert (m["id"], m["name"], m["browser"], m["os"], m["block"]) == (a.device, "Ploy", "Safari", "iPad", False)
    assert "token" not in m and gate.online() == {a.device} and gate.links() == {a.device: "relay"}
    assert srv.online() == set() and srv.book.phones() == []       # not a phone
    [v] = book.invites()
    assert v["state"] == "used" and v["who"] == "Ploy" and book.invite_secret(inv["id"]) == ""

    b = Browser(_url(fake, book))                                  # the same link in another browser: spent
    assert b.join(links.LINK, inv["secret"], book.rid) == {"t": "error", "code": "used"}
    key = book.new_invite(links.KEY)
    assert links.clean_key(key["secret"]) and key["secret"][4] == "-"
    b = Browser(_url(fake, book))
    assert b.join(links.KEY, key["secret"].lower(), book.rid, name="Ken")["t"] == "joined"
    b.wait("state")
    assert gate.online() == {a.device, b.device} and len(book.members()) == 2
    c = Browser(_url(fake, book))                                  # and the key worked once
    assert c.join(links.KEY, key["secret"], book.rid) == {"t": "error", "code": "used"}

    # the member comes back with its token; nobody signs in as a phone here, or pairs
    a.close()
    _until(lambda: gate.online() == {b.device})
    _until(lambda: host.gone == [a.device])
    a2 = Browser(_url(fake, book), a.device, a.token)
    assert a2.auth()["t"] == "authed"
    assert a2.wait("state")["role"] == "viewer"
    p = Browser(_url(fake, book))
    p.ws.send(json.dumps({"t": "pair", "code": "000000", "device": "phone-x", "cnonce": crypto.random_b64(16)}))
    assert json.loads(p.ws.recv(5)) == {"t": "error", "code": "auth_required"}
    a2.close()
    b.close()


def test_everyone_hears_the_pcs_news(setup):
    srv, gate, book, host, fake = setup
    a = Browser(_url(fake, book))
    assert a.join(links.LINK, book.new_invite(links.LINK)["secret"], book.rid)["t"] == "joined"
    a.wait("state")
    srv.set_name("Movie room")
    assert a.wait("state")["name"] == "Movie room"
    srv.event("library")
    assert a.wait("event")["e"] == "library"
    a.close()


def test_invites_run_out_are_cancelled_and_wrong_ones_lock_the_keys(setup, monkeypatch):
    srv, gate, book, host, fake = setup
    old = book.new_invite(links.LINK)
    cancelled = book.new_invite(links.KEY)
    assert book.revoke(cancelled["id"]) and not book.revoke(cancelled["id"])
    b = Browser(_url(fake, book))
    assert b.join(links.KEY, cancelled["secret"], book.rid) == {"t": "error", "code": "bad_invite"}
    with pytest.raises(ConnectionClosed):                          # a wrong invite ends the connection
        b.ws.recv(5)

    real = time.time
    monkeypatch.setattr(links.time, "time", lambda: real() + links.INVITE_TTL + 1)
    b = Browser(_url(fake, book))
    assert b.join(links.LINK, old["secret"], book.rid) == {"t": "error", "code": "expired"}
    assert book.invites()[0]["state"] == "expired" and book.invite_secret(old["id"]) == ""
    monkeypatch.setattr(links.time, "time", real)

    key, link = book.new_invite(links.KEY), book.new_invite(links.LINK)
    for _ in range(links.FAIL_MAX - 1):                            # one wrong try was made above
        b = Browser(_url(fake, book))
        assert b.join(links.KEY, "ZZZZ-ZZZZ", book.rid)["code"] == "bad_invite"
    b = Browser(_url(fake, book))                                  # now even the right key waits...
    r = b.join(links.KEY, key["secret"], book.rid)
    assert r["code"] == "locked" and r["until"] > time.time() and book.invites()[0]["state"] == "waiting"
    b = Browser(_url(fake, book))                                  # ...but a link (which can't be guessed) works
    assert b.join(links.LINK, link["secret"], book.rid)["t"] == "joined"
    gate._locked = 0.0
    b2 = Browser(_url(fake, book))
    assert b2.join(links.KEY, key["secret"], book.rid)["t"] == "joined"
    for _ in range(links.INVITES_MAX - 1):                         # `old` waits again: the clock went back
        assert book.new_invite(links.KEY) is not None
    assert book.new_invite(links.LINK) is None                     # enough wait already
    b.close()
    b2.close()


def test_block_and_remove_a_link_member(setup):
    srv, gate, book, host, fake = setup
    a = Browser(_url(fake, book))
    assert a.join(links.LINK, book.new_invite(links.LINK)["secret"], book.rid)["t"] == "joined"
    a.wait("state")
    assert gate.block(a.device, True) and not gate.block(a.device, True)
    with pytest.raises(ConnectionClosed):
        a.recv(5)
    _until(lambda: gate.online() == set())
    assert a.device in host.gone and book.members()[0]["block"] is True
    a = Browser(_url(fake, book), a.device, a.token)
    assert a.auth() == {"t": "error", "code": "blocked", "until": 0}
    assert gate.block(a.device, False)
    a = Browser(_url(fake, book), a.device, a.token)
    assert a.auth()["t"] == "authed"
    a.wait("state")

    gate.remove(a.device)
    with pytest.raises(ConnectionClosed):
        a.recv(5)
    assert book.members() == []
    a = Browser(_url(fake, book), a.device, a.token)
    assert a.auth() == {"t": "error", "code": "auth_failed"}       # that browser needs a new invite


def test_a_new_address_drops_every_member_and_invite_and_leaves_the_phones(setup):
    srv, gate, book, host, fake = setup
    phone = Phone(srv.port)
    assert phone.pair(srv.new_offer().code, srv.offer.k)["t"] == "paired"
    a = Browser(_url(fake, book))
    assert a.join(links.LINK, book.new_invite(links.LINK)["secret"], book.rid)["t"] == "joined"
    a.wait("state")
    waiting = book.new_invite(links.KEY)
    old = book.rid

    gate.regenerate()
    with pytest.raises(ConnectionClosed):
        a.recv(5)
    assert book.rid != old and book.members() == [] and book.invites() == [] and a.device in host.gone
    _until(lambda: gate.state == relay.ONLINE and book.rid in fake.hosts and old not in fake.hosts)
    with pytest.raises(Exception):                                 # the old address: nobody home (4404)
        Browser(f"{fake.url}{relay.PHONE_PATH}{old}").ws.recv(5)
    b = Browser(_url(fake, book), a.device, a.token)
    assert b.auth() == {"t": "error", "code": "auth_failed"}
    b = Browser(_url(fake, book))
    assert b.join(links.KEY, waiting["secret"], book.rid)["code"] == "bad_invite"
    assert LinkBook(book.folder).rid == book.rid                   # the new address is the saved one
    assert [p["id"] for p in srv.book.phones()] == [phone.device] and srv.online() == {phone.device}
    phone.close()

    gate.stop()                                                    # Link turned off: the address answers nobody
    _until(lambda: gate.state == relay.OFF and book.rid not in fake.hosts)


def test_a_link_member_keeps_its_own_watch_positions(tmp_path):
    phones, book = PhoneBook(str(tmp_path)), LinkBook(str(tmp_path))
    host = LibraryHost(None, phones, work_dir=str(tmp_path / "hls"))
    host.links = book
    _, device, _, _ = book.take_invite(book.new_invite(links.LINK)["id"], {"name": "Ploy"})
    phones.add("phone-a", crypto.random_b64(32))
    assert host._book(device) is book and host._book("phone-a") is phones and host._book("nobody") is phones
    host._book(device).set_position(device, "movie", 95.0, 100.0)
    assert book.position(device, "movie")["w"] is True and phones.position(device, "movie") == {}
    assert LinkBook(str(tmp_path)).position(device, "movie")["p"] == 95.0


def test_a_browser_goes_straight_to_the_pc(setup):
    """Video for a Link member: the same WebRTC channels as a phone away from home (deck/p2p.py)."""
    pytest.importorskip("aiortc")
    from test_p2p import P2pPhone, RtcPhone
    srv, gate, book, host, fake = setup
    a = Browser(_url(fake, book))
    assert a.join(links.LINK, book.new_invite(links.LINK)["secret"], book.rid)["t"] == "joined"
    a.wait("state")
    assert a.cmd("p2p.ice")["r"] == {"ice": []}
    rtc = RtcPhone()
    r = a.cmd("p2p.offer", sdp=rtc.offer)
    assert r["ok"], r
    rtc.accept(r["r"]["sdp"])

    class P2pBrowser(P2pPhone):
        _open = Browser._open

    p = P2pBrowser(rtc, a.device, a.token)
    assert p.hello["via"] == "p2p" and p.hello["link"] is True
    assert p.auth()["t"] == "authed"
    state = p.wait("state")
    assert state["via"] == "p2p" and state["covers"].startswith("http://pc.p2p:") and state["role"] == "viewer"
    assert p.cmd("play", id="x")["ok"]                              # not "away"
    assert gate.links() == {a.device: "p2p"} and not srv._peers and len(gate._peers) == 1
    a.close()                                                       # the relay line is no longer needed
    time.sleep(0.3)
    assert gate.online() == {a.device} and host.gone == []          # still here, on the straight line
    rtc.send(json.dumps({"t": "join", "invite": "x", "cnonce": crypto.random_b64(16)}))    # sealed frames only now
    rtc.close()
    _until(lambda: not gate._peers and gate.online() == set() and host.gone == [a.device])


def test_the_link_page_turns_it_on_invites_and_makes_a_new_address(tmp_path, monkeypatch):
    """DeckBridge, as LinksPage.qml drives it: the server listens only while Link (or a phone) needs it."""
    import shiboken6
    from PySide6.QtCore import QCoreApplication
    from p2pstream.deckbridge import DeckBridge
    app = QCoreApplication.instance() or QCoreApplication([])
    fake = FakeRelay()
    monkeypatch.setenv("P2PSTREAM_RELAY_HOST", fake.url)
    monkeypatch.setenv("P2PSTREAM_RELAY_KEY", KEY)
    deck = DeckBridge(None, str(tmp_path))

    def pump(fn):
        """Runs fn on another thread while this one (the GUI thread) serves the bridge's calls, as the app does."""
        import concurrent.futures
        with concurrent.futures.ThreadPoolExecutor(1) as pool:
            fut = pool.submit(fn)
            while not fut.done():
                app.processEvents()
                time.sleep(0.01)
            return fut.result()

    class Lib:                                                         # what LibraryHost.state_for reads
        lessons = {}

        @staticmethod
        def totals():
            return {"paused": False, "full": False}

    deck.lib = deck.host.lib = Lib()
    try:
        assert not deck.linkOn and deck.linkState == relay.OFF and deck.linkKey == "" and deck.server is None
        assert deck.linkInvite("link") == {}                           # off: nothing to invite to
        assert deck.setLinkOn(True) and deck.linkOn and deck.server is not None
        _until(lambda: deck.linkState == relay.ONLINE)
        key = deck.linkKey
        assert key in fake.hosts and deck.linkBase == f"127.0.0.1:{fake.port}/"
        inv = deck.linkInvite("link")
        assert inv["text"].startswith(f"http://127.0.0.1:{fake.port}/{key}#i=") and inv["qr"].startswith("data:image/svg")
        assert links.clean_key(deck.linkInvite("key")["text"]) and len(deck.linkInvites) == 2
        b = Browser(f"{fake.url}{relay.PHONE_PATH}{key}")
        assert b.join(links.LINK, inv["text"].split("#i=")[1], key, name="Ken")["t"] == "joined"
        assert pump(lambda: b.wait("state"))["videos"] == 0
        _until(lambda: [(m["online"], m["link"]) for m in deck.linkMembers] == [(True, "relay")])
        deck.linkBlock(b.device, True)
        assert deck.linkMembers[0]["block"] is True
        deck.linkNewAddress()
        assert deck.linkKey != key and deck.linkMembers == [] and deck.linkInvites == []
        _until(lambda: deck.linkState == relay.ONLINE and deck.linkKey in fake.hosts and key not in fake.hosts)

        assert deck.setLinkOn(False) and not deck.linkOn and deck.server is None      # nothing needs the port now
        _until(lambda: not fake.hosts)
        again = DeckBridge(None, str(tmp_path))                          # off stays off; the address is kept for later
        assert not again.linkOn and again.server is None and again.links.rid == deck.links.rid
        again.stop()
        shiboken6.delete(again)
    finally:
        deck.stop()
        shiboken6.delete(deck)
        fake.stop()
        app.processEvents()


def test_a_remote_phone_runs_the_phones_and_link_pages(tmp_path, monkeypatch):
    """The mg.* commands (DeckBridge._manage, on the GUI thread): what a Remote phone does from far away."""
    import shiboken6
    from PySide6.QtCore import QCoreApplication
    from p2pstream.deck.session import ACTIONS, Refused
    from p2pstream.deck.phones import REMOTE
    from p2pstream.deckbridge import DeckBridge
    app = QCoreApplication.instance() or QCoreApplication([])
    fake = FakeRelay()
    monkeypatch.setenv("P2PSTREAM_RELAY_HOST", fake.url)
    monkeypatch.setenv("P2PSTREAM_RELAY_KEY", KEY)
    deck = DeckBridge(None, str(tmp_path))
    mg = lambda action, **v: deck._manage("me", action, v)      # noqa: E731

    def refused(action, **v):
        with pytest.raises(Refused) as e:
            mg(action, **v)
        return e.value.code
    try:
        assert all(need == REMOTE for a, need in ACTIONS.items() if a.startswith("mg."))   # never a Viewer
        assert not any("role" in a.lower() for a in ACTIONS)                               # roles stay the PC's
        assert mg("mg.link") == {"on": False, "state": relay.OFF, "members": 0, "invites": [], "address": ""}
        assert refused("mg.invite", kind="link") == "off"
        assert mg("mg.linkOn", on=True) == {} and deck.linkOn
        _until(lambda: deck.linkState == relay.ONLINE)
        key = deck.linkKey
        inv = mg("mg.invite", kind="link")
        assert inv["text"].startswith(f"http://127.0.0.1:{fake.port}/{key}#i=") and inv["expires"] > time.time()
        code = mg("mg.invite", kind="key")
        assert links.clean_key(code["text"])
        st = mg("mg.link")
        assert st["on"] and st["address"].endswith("/" + key) and {i["id"] for i in st["invites"]} == {inv["id"], code["id"]}
        assert not any("secret" in i or "text" in i for i in st["invites"])               # the list has no secrets
        assert mg("mg.inviteText", id=inv["id"]) == {"kind": "link", "text": inv["text"]}
        assert mg("mg.revoke", id=code["id"]) == {} and len(mg("mg.link")["invites"]) == 1
        assert refused("mg.inviteText", id=code["id"]) == "not_found"
        assert mg("mg.members") == {"members": [], "next": -1}
        assert refused("mg.memberRemove", id="nobody") == "not_found"

        p = mg("mg.pair")                                              # a code for another phone: the QR's text
        assert p["uri"].startswith("tmsp://pair?") and len(p["code"]) == 6 and p["expires"] > time.time()
        assert p["ask"] == {} and p["done"] == ""
        assert mg("mg.pairing")["code"] == p["code"]
        assert mg("mg.pairStop") == {} and mg("mg.pairing")["uri"] == ""
        assert refused("mg.unpair", id="me") == "not_allowed"          # never itself
        assert refused("mg.block", id="nobody", minutes=15) == "not_found"
        assert mg("mg.linkOn", on=False) == {} and not deck.linkOn
    finally:
        deck.stop()
        shiboken6.delete(deck)
        fake.stop()
        app.processEvents()


def test_a_share_link_is_the_one_the_page_and_the_phone_make():
    """link/_/share.js targetHash and the phone's shareUrl: the video after the #, a track, a second (which needs a
    track before it: 0 for a single file); no second at 0."""
    a = "https://link.idevgis.com/" + "k" * 22
    assert links.share_url(a, "ab12cd34") == a + links.SHARE_OUT + "#/ab12cd34"
    assert links.share_url(a, "ab12cd34", 3) == a + links.SHARE_OUT + "#/ab12cd34/3"
    assert links.share_url(a, "ab12cd34", 3, 45.9) == a + links.SHARE_OUT + "#/ab12cd34/3/45"
    assert links.share_url(a, "ab12cd34", -1, 20) == a + links.SHARE_OUT + "#/ab12cd34/0/20"
    assert links.share_url(a, "ab12cd34", 2, 0.4) == a + links.SHARE_OUT + "#/ab12cd34/2/0"      # as the page: floor of a part second
    assert links.share_url(a, "ab12cd34", -1, 0) == a + links.SHARE_OUT + "#/ab12cd34"
