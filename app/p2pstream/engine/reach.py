"""Can other computers on the internet connect to us? The Online card says so when they can't.

When nobody can reach us, we only share with peers we connect to ourselves, and in a swarm of seeders nobody we
reach wants anything: upload stays at 0. libtorrent has no "reachable" flag of its own, so we watch the peers:
one that connected to us from the internet means we are reachable. Many peers over a long time and none of them
coming in means we are not. Then we ask the router (UPnP, on the local network only, once) what address the
internet gives it: a private or shared (CGNAT) address means the internet provider shares one address between
many homes, and no setting on this computer can fix that.
"""
from __future__ import annotations

import ipaddress
import re
import socket
import threading
import time
import urllib.request

BLOCKED_PEERS = 30          # this many public peers, all connected by us ...
BLOCKED_SECONDS = 600       # ... over this long, and none came in: others can't reach us
SSDP = ("239.255.255.250", 1900)


def is_public(host: str) -> bool:
    """An address on the internet: not private, not loopback/link-local, not the ISP-shared 100.64.0.0/10."""
    try:
        ip = ipaddress.ip_address(host.strip("[]"))
    except ValueError:
        return False
    if ip.version == 6 and ip.ipv4_mapped:
        ip = ip.ipv4_mapped
    return ip.is_global


class Reach:
    """state(): "" (not sharing with anyone yet), "checking", "ok" or "blocked"; why(): for "blocked",
    "cgnat" (the provider shares the address), "router" (the router didn't open the port) or "blocked" (something
    else in between: a firewall, a second router)."""

    def __init__(self, clock=time.monotonic, ask_router=None):
        self.clock = clock
        self.ask_router = ask_router or router_wan_kind
        self.portmap = ""               # "ok" / "error": libtorrent's UPnP / NAT-PMP results
        self.router = None              # None: not asked; "asking"; then "public", "shared" or "" (no answer)
        self._incoming_at: float | None = None
        self._seen: set[str] = set()    # public peers we connected to, since the last one that came in
        self._since: float | None = None
        self._lock = threading.Lock()

    def observe(self, host: str, incoming: bool) -> None:
        if not is_public(host):
            return
        now = self.clock()
        with self._lock:
            if incoming:
                self._incoming_at = now
                self._seen.clear()
                self._since = None
                return
            if self._since is None:
                self._since = now
            if len(self._seen) < 4 * BLOCKED_PEERS:
                self._seen.add(host)

    def port_mapped(self, ok: bool) -> None:
        if ok or self.portmap != "ok":
            self.portmap = "ok" if ok else "error"

    def state(self) -> str:
        with self._lock:
            if self._since is not None and len(self._seen) >= BLOCKED_PEERS \
                    and self.clock() - self._since >= BLOCKED_SECONDS:
                blocked = True
            else:
                blocked = False
            if blocked:
                if self.router is None:
                    self.router = "asking"
                    threading.Thread(target=self._ask, name="reach-router", daemon=True).start()
                return "blocked"
            if self._incoming_at is not None:
                return "ok"
            return "checking" if self._since is not None else ""

    def why(self) -> str:
        if self.router == "shared":
            return "cgnat"
        if self.portmap != "ok":
            return "router"
        return "blocked"

    def _ask(self) -> None:
        try:
            kind = self.ask_router()
        except Exception:
            kind = ""
        self.router = kind


def wan_kind(address: str) -> str:
    """"public" or "shared" (a private or CGNAT address: someone else's NAT is in front of the router)."""
    return "public" if is_public(address) else "shared"


def router_wan_kind(timeout: float = 2.5) -> str:
    """Ask the router (UPnP IGD, on the local network) for the address the internet gives it: "public", "shared"
    or "" (no UPnP router answered). Sent from every local IPv4: a plain multicast leaves by the wrong adapter
    when there are VPN or Hyper-V adapters (as for casting)."""
    from ..cast.net import local_ipv4s
    msg = ("M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\n"
           "ST: urn:schemas-upnp-org:device:InternetGatewayDevice:1\r\n\r\n").encode()
    locations: list[str] = []
    for ip in local_ipv4s():
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            s.bind((ip, 0))
            s.settimeout(timeout)
            s.sendto(msg, SSDP)
            end = time.monotonic() + timeout
            while time.monotonic() < end:
                try:
                    data, _ = s.recvfrom(4096)
                except socket.timeout:
                    break
                m = re.search(rb"(?im)^location:\s*(\S+)", data)
                if m and m.group(1).decode("ascii", "replace") not in locations:
                    locations.append(m.group(1).decode("ascii", "replace"))
        except OSError:
            pass
        finally:
            s.close()
    for loc in locations:
        if not re.match(r"https?://(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)", loc):
            continue                    # only a router on the local network
        try:
            address = _external_address(loc, timeout)
        except Exception:
            continue
        if address:
            return wan_kind(address)
    return ""


def _external_address(location: str, timeout: float) -> str:
    desc = urllib.request.urlopen(location, timeout=timeout).read(256 * 1024).decode("utf-8", "replace")
    base = re.match(r"(https?://[^/]+)", location).group(1)
    for service, control in re.findall(
            r"<serviceType>(urn:[^<]*:WAN(?:IP|PPP)Connection:\d)</serviceType>.*?<controlURL>([^<]*)</controlURL>",
            desc, re.S):
        url = control if control.startswith("http") else base + ("" if control.startswith("/") else "/") + control
        body = ('<?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
                's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body>'
                f'<u:GetExternalIPAddress xmlns:u="{service}"/></s:Body></s:Envelope>').encode()
        req = urllib.request.Request(url, body, {"Content-Type": 'text/xml; charset="utf-8"',
                                                 "SOAPAction": f'"{service}#GetExternalIPAddress"'})
        reply = urllib.request.urlopen(req, timeout=timeout).read(64 * 1024).decode("utf-8", "replace")
        m = re.search(r"<NewExternalIPAddress>\s*([^<\s]*)\s*<", reply)
        if m and m.group(1):
            return m.group(1)
    return ""
