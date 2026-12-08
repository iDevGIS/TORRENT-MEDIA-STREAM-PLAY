"""The Online card's "Others can't connect to you" (engine/reach.py): when peers say we are reachable or not, and why."""
import time

from p2pstream.engine import reach as R


class Clock:
    def __init__(self):
        self.t = 1000.0

    def __call__(self):
        return self.t


def wait_router(r):
    end = time.monotonic() + 2
    while r.router == "asking" and time.monotonic() < end:
        time.sleep(0.01)


def public(i):
    return f"8.{i // 250}.{i % 250}.{1 + i % 7}"


def test_only_internet_addresses_count():
    assert R.is_public("8.8.8.8") and R.is_public("2606:4700::1111") and R.is_public("[2001:4860::8888]")
    for host in ("192.168.1.5", "10.0.0.2", "127.0.0.1", "100.73.250.50", "fe80::1", "::ffff:192.168.1.9", "nope"):
        assert not R.is_public(host), host
    assert R.wan_kind("100.64.3.4") == "shared" and R.wan_kind("192.168.0.2") == "shared"
    assert R.wan_kind("1.1.1.1") == "public"


def test_reachable_once_a_peer_comes_in():
    c = Clock()
    r = R.Reach(clock=c, ask_router=lambda: "public")
    assert r.state() == ""                              # nobody yet
    r.observe("192.168.1.7", incoming=True)             # a LAN peer says nothing about the internet
    assert r.state() == ""
    r.observe(public(1), incoming=False)
    assert r.state() == "checking"
    r.observe(public(2), incoming=True)
    assert r.state() == "ok"


def test_blocked_after_many_peers_and_none_came_in():
    c = Clock()
    asked = []
    r = R.Reach(clock=c, ask_router=lambda: asked.append(1) or "shared")
    for i in range(R.BLOCKED_PEERS):
        r.observe(public(i), incoming=False)
    assert r.state() == "checking"                      # enough peers, not long enough
    c.t += R.BLOCKED_SECONDS
    assert r.state() == "blocked"
    wait_router(r)
    assert r.why() == "cgnat" and asked == [1]
    r.state(); wait_router(r)
    assert asked == [1]                                 # the router is asked once
    r.observe(public(999), incoming=True)               # one came in after all
    assert r.state() == "ok"


def test_the_same_peer_many_times_is_not_many_peers():
    c = Clock()
    r = R.Reach(clock=c, ask_router=lambda: "")
    for _ in range(100):
        r.observe("8.8.8.8", incoming=False)
    c.t += 2 * R.BLOCKED_SECONDS
    assert r.state() == "checking"


def test_why_router_or_something_else():
    c = Clock()
    r = R.Reach(clock=c, ask_router=lambda: "public")
    for i in range(R.BLOCKED_PEERS):
        r.observe(public(i), incoming=False)
    c.t += R.BLOCKED_SECONDS
    assert r.state() == "blocked"
    wait_router(r)
    assert r.why() == "router"                          # UPnP / NAT-PMP never mapped the port
    r.port_mapped(False)
    assert r.why() == "router"
    r.port_mapped(True)
    r.port_mapped(False)                                # a later failure (the other protocol) keeps the success
    assert r.why() == "blocked"                         # mapped, public address, still nobody: a firewall
