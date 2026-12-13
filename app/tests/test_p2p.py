"""TMSP Deck straight to the phone (deck/p2p.py, 2b): a phone made with aiortc sets up WebRTC through its sealed
session (p2p.ice / p2p.offer), signs in again on the "deck" channel and fetches through the "http" tunnel."""
import asyncio
import json
import queue
import threading
import time

import pytest

from p2pstream.deck import p2p
from p2pstream.deck.phones import PhoneBook
from p2pstream.deck.server import DeckServer
from p2pstream.deck.session import Info

from test_deck import FakeHost, Phone, _until

pytest.importorskip("aiortc")


class CoverHost(FakeHost):
    def __init__(self, path):
        super().__init__()
        self.path = path

    def cover(self, lid):
        return self.path if lid == "movie" else None


class RtcPhone:
    """The phone's side of the channels, on its own asyncio loop: "deck" looks like a websocket to test_deck.Phone."""

    def __init__(self):
        self.loop = asyncio.new_event_loop()
        threading.Thread(target=self.loop.run_forever, daemon=True).start()
        self.deck_in: queue.Queue = queue.Queue()
        self.http_in: queue.Queue = queue.Queue()
        self.opened = threading.Event()
        self.offer = self._run(self._offer())

    def _run(self, coro, timeout=30):
        return asyncio.run_coroutine_threadsafe(coro, self.loop).result(timeout)

    async def _offer(self):
        from aiortc import RTCPeerConnection
        self.pc = RTCPeerConnection()
        self.deck = self.pc.createDataChannel("deck", ordered=True)
        self.http = self.pc.createDataChannel("http", ordered=True)
        self.deck.on("message", self.deck_in.put)
        self.http.on("message", self.http_in.put)
        left = [2]

        def opened():
            left[0] -= 1
            if left[0] == 0:
                self.opened.set()
        self.deck.on("open", opened)
        self.http.on("open", opened)
        await self.pc.setLocalDescription(await self.pc.createOffer())
        return self.pc.localDescription.sdp

    def accept(self, sdp):
        from aiortc import RTCSessionDescription
        self._run(self.pc.setRemoteDescription(RTCSessionDescription(sdp=sdp, type="answer")))
        assert self.opened.wait(15)

    # the websocket face, for test_deck.Phone
    def send(self, text):
        self.loop.call_soon_threadsafe(self.deck.send, text)

    def recv(self, timeout=10):
        return self.deck_in.get(timeout=timeout)

    def close(self):
        self._run(self.pc.close())
        self.loop.call_soon_threadsafe(self.loop.stop)

    def get(self, i, port, path, rng=None):
        """One request through the tunnel: (status, headers, body)."""
        self.loop.call_soon_threadsafe(self.http.send, json.dumps({"i": i, "p": port, "u": path,
                                                                   **({"r": rng} if rng else {})}))
        status, head, body = None, {}, b""
        while True:
            m = self.http_in.get(timeout=10)
            if isinstance(m, bytes):
                assert int.from_bytes(m[:4], "big") == i
                body += m[4:]
                continue
            r = json.loads(m)
            assert r["i"] == i
            if "s" in r:
                status, head = r["s"], r["h"]
            if r.get("e"):
                return status, head, body


class P2pPhone(Phone):
    def __init__(self, rtc: RtcPhone, device, token):
        self.ws = rtc
        self.hello = json.loads(rtc.recv(10))
        self.device = device
        self.token = token
        self.ch = None
        self.next_id = 1
        self.events = []


@pytest.fixture
def deck(tmp_path):
    cover = tmp_path / "cover.jpg"
    cover.write_bytes(b"\xff\xd8" + bytes(range(256)) * 600)       # ~150 KB: more than one chunk
    host = CoverHost(str(cover))
    srv = DeckServer(PhoneBook(str(tmp_path / "data")), Info("Test PC", "1.29.0", 12900), host, port=0, bind="127.0.0.1")
    assert srv.start(), srv.error
    yield srv, host, cover.read_bytes()
    srv.stop()


def _straight(srv, home: Phone) -> RtcPhone:
    assert home.cmd("p2p.ice")["r"] == {"ice": []}                  # no relay here: no TURN
    rtc = RtcPhone()
    r = home.cmd("p2p.offer", sdp=rtc.offer)
    assert r["ok"] and r["r"]["sdp"].startswith("v=0")
    rtc.accept(r["r"]["sdp"])
    return rtc


def test_a_phone_goes_straight_to_the_pc_and_plays_through_the_tunnel(deck):
    srv, host, cover = deck
    offer = srv.new_offer()
    home = Phone(srv.port)
    assert home.pair(offer.code, offer.k)["t"] == "paired"
    home.wait("state")

    rtc = _straight(srv, home)
    p = P2pPhone(rtc, home.device, home.token)
    assert p.hello["via"] == "p2p"
    assert p.auth()["t"] == "authed"
    state = p.wait("state")
    assert state["via"] == "p2p" and state["covers"].startswith("http://pc.p2p:")   # the PC's loopback, renamed
    assert p.cmd("library")["ok"]
    assert p.cmd("play", id="x")["ok"]                              # not "away": the video comes through the tunnel
    assert p.cmd("p2p.offer", sdp="v=0")["err"] == "not_found"      # no channel inside the channel
    assert p.cmd("p2p.ice")["r"] == {"ice": []}                      # but the TURN login, for the live room's seat

    base = state["covers"][len("http://pc.p2p:"):]
    port, _, path = base.partition("/")
    status, head, body = rtc.get(1, int(port), "/" + path + "movie")
    assert status == 200 and body == cover and head["content-type"] == "image/jpeg"
    assert rtc.get(2, int(port), "/" + path + "nothing")[0] == 404
    assert rtc.get(3, srv.port, "/")[0] == 403                     # a port the phone was never given
    assert rtc.get(4, int(port), "/../x")[0] == 403
    assert any(s.via == "p2p" and s.ready for s in srv._sessions)
    rtc.close()
    _until(lambda: not srv._peers)
    home.close()


def test_requests_the_phone_gave_up_on_free_their_slots(deck):
    """An HLS segment still being made keeps its request waiting; the phone cancels it (a seek, a timeout). Those
    held all eight slots: every other request got 429 and the phone's retries made the encode jump levels."""
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

    class Slow(BaseHTTPRequestHandler):
        def do_GET(self):
            time.sleep(20)
            self.send_response(200)
            self.end_headers()

        def log_message(self, *a):
            pass

    slow = ThreadingHTTPServer(("127.0.0.1", 0), Slow)
    slow.daemon_threads = True
    threading.Thread(target=slow.serve_forever, daemon=True).start()
    srv, host, cover = deck
    offer = srv.new_offer()
    home = Phone(srv.port)
    assert home.pair(offer.code, offer.k)["t"] == "paired"
    home.wait("state")
    rtc = _straight(srv, home)
    p = P2pPhone(rtc, home.device, home.token)
    assert p.auth()["t"] == "authed"
    state = p.wait("state")
    s = next(x for x in srv._sessions if x.via == "p2p")
    s.ports.add(slow.server_address[1])
    try:
        for i in range(1, p2p.MAX_OPEN + 1):              # every slot waits for the slow server...
            rtc.loop.call_soon_threadsafe(rtc.http.send, json.dumps({"i": i, "p": slow.server_address[1], "u": "/s"}))
        time.sleep(0.5)
        for i in range(1, p2p.MAX_OPEN + 1):              # ...and the phone gives up on all of them
            rtc.loop.call_soon_threadsafe(rtc.http.send, json.dumps({"i": i, "x": 1}))
        time.sleep(0.5)
        base = state["covers"][len("http://pc.p2p:"):]
        port, _, path = base.partition("/")
        status, _, body = rtc.get(100, int(port), "/" + path + "movie")
        assert status == 200 and body == cover          # before: 429
    finally:
        rtc.close()
        _until(lambda: not srv._peers)
        home.close()
        slow.shutdown()


def test_more_requests_than_slots_wait_their_turn(deck):
    """The phone's home page asks for every cover at once. Past the eight slots they got 429 (the posters stayed
    drawn ones, and a video opened in that moment was refused too): 138 times in one day in the owner's log."""
    srv, host, cover = deck
    offer = srv.new_offer()
    home = Phone(srv.port)
    assert home.pair(offer.code, offer.k)["t"] == "paired"
    home.wait("state")
    rtc = _straight(srv, home)
    p = P2pPhone(rtc, home.device, home.token)
    assert p.auth()["t"] == "authed"
    state = p.wait("state")
    base = state["covers"][len("http://pc.p2p:"):]
    port, _, path = base.partition("/")
    n = p2p.MAX_OPEN * 4
    try:
        for i in range(1, n + 1):                         # all at once
            rtc.loop.call_soon_threadsafe(rtc.http.send, json.dumps({"i": i, "p": int(port), "u": "/" + path + "movie"}))
        status, body, ended = {}, {i: b"" for i in range(1, n + 1)}, set()
        while len(ended) < n:
            m = rtc.http_in.get(timeout=10)
            if isinstance(m, bytes):
                body[int.from_bytes(m[:4], "big")] += m[4:]
                continue
            r = json.loads(m)
            if "s" in r:
                status[r["i"]] = r["s"]
            if r.get("e"):
                ended.add(r["i"])
        assert set(status.values()) == {200} and all(b == cover for b in body.values())
        tunnel = next(iter(srv._peers)).tunnel
        _until(lambda: not tunnel.open and not tunnel.waiting)
    finally:
        rtc.close()
        _until(lambda: not srv._peers)
        home.close()


def test_only_the_phone_that_asked_signs_in_on_its_channel(deck):
    srv, host, _ = deck
    a = Phone(srv.port, device="phone-a")
    assert a.pair(srv.new_offer().code, srv.offer.k)["t"] == "paired"
    b = Phone(srv.port, device="phone-b")
    assert b.pair(srv.new_offer().code, srv.offer.k)["t"] == "paired"
    a.wait("state")
    rtc = _straight(srv, a)
    other = P2pPhone(rtc, b.device, b.token)                      # b's token on a's channel
    assert other.auth() == {"t": "error", "code": "auth_failed"}
    rtc.close()

    rtc = _straight(srv, a)                                       # nor can a channel be used to pair
    json.loads(rtc.recv(10))
    rtc.send(json.dumps({"t": "pair", "code": "000000", "device": "phone-c", "cnonce": "x"}))
    assert json.loads(rtc.recv(10)) == {"t": "error", "code": "auth_required"}
    rtc.close()
    a.close()
    b.close()


def test_the_relays_turn_becomes_ice_servers():
    turn = {"urls": ["stun:turn.example:3478", "turn:turn.example:3478?transport=udp"], "username": "1:m-ab",
            "credential": "c2VjcmV0", "ttl": 14400}
    assert p2p.ice_from_turn(turn) == [{"urls": turn["urls"], "username": "1:m-ab", "credential": "c2VjcmV0"}]
    assert p2p.ice_from_turn({}) == [] and p2p.ice_from_turn(None) == []
    ports = set()
    assert p2p.to_p2p('{"url":"http://127.0.0.1:5123/v/x"}', ports) == '{"url":"http://pc.p2p:5123/v/x"}'
    assert ports == {5123}
    assert not p2p.sdp_ok("x") and not p2p.sdp_ok("v=0" + "a" * p2p.MAX_SDP) and p2p.sdp_ok("v=0\r\n")
