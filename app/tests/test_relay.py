"""TMSP Deck from outside the home (deck/relay.py): a fake relay that forwards like PC-WRAP-LINK's `class Relay`,
the PC registered on it, and phones that pair and connect through it."""
import asyncio
import hashlib
import json
import threading
import time

import pytest
from websockets.sync.client import connect

from p2pstream.deck import crypto, relay, words
from p2pstream.deck.phones import PhoneBook
from p2pstream.deck.server import DeckServer
from p2pstream.deck.session import Info

from test_deck import FakeHost, Phone, _until

KEY = "test-relay-key"


class FakeRelay:
    """The relay's rules that matter here: key, rid from rs, open/msg/close, 4404 for a PC that is not there."""

    def __init__(self):
        self.hosts = {}          # rid -> (ws, phones {c: ws}, [next c])
        self.port = 0
        self._loop = None
        ready = threading.Event()
        threading.Thread(target=self._run, args=(ready,), daemon=True).start()
        ready.wait(5)

    def _run(self, ready):
        from websockets.asyncio.server import serve
        self._loop = asyncio.new_event_loop()

        async def main():
            self._srv = await serve(self._handle, "127.0.0.1", 0)
            self.port = self._srv.sockets[0].getsockname()[1]
            ready.set()
            await self._srv.serve_forever()
        try:
            self._loop.run_until_complete(main())
        except Exception:
            pass

    def stop(self):
        if self._loop is not None:
            self._loop.call_soon_threadsafe(self._srv.close)

    @property
    def url(self):
        return f"ws://127.0.0.1:{self.port}"

    async def _handle(self, ws):
        path = ws.request.path
        if path == relay.HOST_PATH:
            return await self._host(ws)
        if path.startswith(relay.PHONE_PATH):
            return await self._phone(ws, path[len(relay.PHONE_PATH):])

    async def _host(self, ws):
        hello = json.loads(await ws.recv())
        if hello.get("type") != "tmsp-hello" or hello.get("key") != KEY:
            return await ws.send(json.dumps({"type": "error", "error": "unauthorized"}))
        rid = crypto.b64e(hashlib.sha256(b"tmsp-rid" + crypto.b64d(hello["rs"])).digest()[:16])
        entry = (ws, {}, [1])
        self.hosts[rid] = entry
        await ws.send(json.dumps({"type": "tmsp-ready", "turn": {}}))
        try:
            async for raw in ws:
                m = json.loads(raw)
                phone = entry[1].get(m.get("c"))
                if phone is None:
                    continue
                if m["type"] == "msg":
                    await phone.send(m["d"])
                elif m["type"] == "close":
                    entry[1].pop(m["c"], None)
                    await phone.close(1000)
        finally:
            if self.hosts.get(rid) is entry:
                del self.hosts[rid]
            for p in list(entry[1].values()):
                await p.close(4410)

    async def _phone(self, ws, rid):
        entry = self.hosts.get(rid)
        if entry is None:
            return await ws.close(4404)
        host, phones, nxt = entry
        c = nxt[0]
        nxt[0] += 1
        phones[c] = ws
        await host.send(json.dumps({"type": "open", "c": c}))
        try:
            async for raw in ws:
                await host.send(json.dumps({"type": "msg", "c": c, "d": raw}))
        except Exception:
            pass
        finally:
            if phones.pop(c, None) is not None:
                await host.send(json.dumps({"type": "close", "c": c}))


class RelayPhone(Phone):
    def __init__(self, url, device="phone-r", token=None):
        self._cm = connect(url, open_timeout=5)
        self.ws = self._cm.__enter__()
        self.hello = json.loads(self.ws.recv(5))
        self.device = device
        self.token = token
        self.ch = None
        self.next_id = 1
        self.events = []

    def pair_asking(self, code, k, **intro):
        """Sends pair; returns (the cnonce, the first reply): "asking" over the relay."""
        cn = crypto.random_b64(16)
        self.ws.send(json.dumps({"t": "pair", "code": code, "device": self.device, "cnonce": cn, **intro}))
        return cn, json.loads(self.ws.recv(5))

    def finish_pair(self, cn, k):
        r = json.loads(self.ws.recv(10))
        if r["t"] == "paired":
            self.token = crypto.mask_token(r["tokenx"], k, self.hello["nonce"], cn)
            assert crypto.mac_equals(r["smac"], crypto.server_mac(self.token, self.hello["nonce"], cn))
            self._open(cn)
        return r


@pytest.fixture
def setup(tmp_path):
    fake = FakeRelay()
    host = FakeHost()
    srv = DeckServer(PhoneBook(str(tmp_path)), Info("Test PC", "1.28.0", 12800), host, port=0, bind="127.0.0.1")
    assert srv.start(), srv.error
    srv.start_relay(fake.url, KEY)
    _until(lambda: srv.relay_state == relay.ONLINE)
    yield srv, host, fake
    srv.stop()
    fake.stop()


def test_rid_comes_from_the_pcs_secret_with_tmsps_own_label():
    rs = bytes(range(0x40, 0x60))
    assert relay.rid_of(rs) == crypto.b64e(hashlib.sha256(b"tmsp-rid" + rs).digest()[:16])
    assert relay.rid_of(rs) != "uveYYyoGzSF8xEj-QA4GFQ"          # PC-WRAP's rid for the same rs (wrapdeck-rid)


def test_the_check_words_match_the_phones():
    # mobile/test/words_test.dart checks the same vector
    assert words.check_words(bytes(range(0xa0, 0xb0)), "AAECAwQFBgcICQoLDA0ODw", "EBESExQVFhcYGRobHB0eHw") == \
        ["clover", "quartz", "star"]


def test_a_friend_pairs_through_the_relay_only_when_the_pc_allows(setup):
    srv, host, fake = setup
    offer = srv.new_offer()
    uri = srv.pair_uri(offer, ["192.168.1.20"])
    assert f"&r={srv.relay.rid}&w=" in uri                        # the link carries the way in
    url = f"{fake.url}{relay.PHONE_PATH}{srv.relay.rid}"

    p = RelayPhone(url)
    assert p.hello["via"] == "relay"
    cn, r = p.pair_asking(offer.code, offer.k, name="Ken's iPhone", kind="ios", model="iPhone 16")
    assert r == {"t": "asking"}
    _until(lambda: srv.ask_req is not None)
    req = srv.ask_req
    assert req["name"] == "Ken's iPhone" and req["via"] == "relay"
    assert req["words"] == words.check_words(offer.k, p.hello["nonce"], cn)     # both ends show the same words
    assert srv.book.token(p.device) is None                                     # nothing saved before the yes
    srv.answer(True)
    assert p.finish_pair(cn, offer.k)["t"] == "paired"
    state = p.wait("state")
    assert state["via"] == "relay" and state["covers"] == ""
    assert state["relay"] == {"r": srv.relay.rid, "w": fake.url}
    assert srv.book.role(p.device) == "viewer"
    assert p.cmd("library")["ok"]
    assert p.cmd("play", id="x")["err"] == "away"                 # videos play at home for now
    p.close()

    # it comes back through the relay with its token
    p2 = RelayPhone(url, token=p.token)
    assert p2.auth()["t"] == "authed"
    assert p2.cmd("library")["ok"]
    p2.close()
    _until(lambda: srv.book.phones()[0].get("via") == "relay")


def test_the_pc_refuses_and_a_typed_code_cant_pair_through_the_relay(setup):
    srv, host, fake = setup
    url = f"{fake.url}{relay.PHONE_PATH}{srv.relay.rid}"
    offer = srv.new_offer()
    p = RelayPhone(url)
    p.ws.send(json.dumps({"t": "pair", "code": offer.code, "device": "typed", "cnonce": crypto.random_b64(16),
                          "manual": True}))
    assert json.loads(p.ws.recv(5)) == {"t": "error", "code": "scan_required"}

    offer = srv.new_offer()
    p = RelayPhone(url)
    cn, r = p.pair_asking(offer.code, offer.k, name="Stranger")
    assert r["t"] == "asking"
    _until(lambda: srv.ask_req is not None)
    srv.answer(False)
    assert p.finish_pair(cn, offer.k) == {"t": "error", "code": "refused"}
    assert srv.book.phones() == []
    assert not offer.alive                                        # the code is spent


def test_a_phone_that_leaves_takes_the_question_away(setup):
    srv, host, fake = setup
    offer = srv.new_offer()
    p = RelayPhone(f"{fake.url}{relay.PHONE_PATH}{srv.relay.rid}")
    p.pair_asking(offer.code, offer.k, name="Gone")
    _until(lambda: srv.ask_req is not None)
    p.close()
    _until(lambda: srv.ask_req is None)


def test_a_phone_paired_at_home_learns_the_way_in(setup):
    srv, host, fake = setup
    offer = srv.new_offer()
    p = Phone(srv.port)
    assert p.pair(offer.code, offer.k)["t"] == "paired"           # LAN: no question
    state = p.wait("state")
    assert state["via"] == "lan" and state["relay"]["r"] == srv.relay.rid
    p.close()
    away = RelayPhone(f"{fake.url}{relay.PHONE_PATH}{state['relay']['r']}", device=p.device, token=p.token)
    assert away.auth()["t"] == "authed"
    away.close()


def test_a_wrong_key_is_refused_and_not_tried_again(tmp_path):
    fake = FakeRelay()
    srv = DeckServer(PhoneBook(str(tmp_path)), Info("Test PC", "1.28.0", 12800), FakeHost(), port=0, bind="127.0.0.1")
    assert srv.start()
    try:
        srv.start_relay(fake.url, "wrong")
        _until(lambda: srv.relay_state == relay.REFUSED)
        offer = srv.new_offer()
        assert "&r=" not in srv.pair_uri(offer, ["192.168.1.20"])
    finally:
        srv.stop()
        fake.stop()


def test_nobody_home_on_the_relay_is_4404(setup):
    srv, host, fake = setup
    with pytest.raises(Exception):
        with connect(f"{fake.url}{relay.PHONE_PATH}{'A' * 22}", open_timeout=5) as ws:
            ws.recv(5)
