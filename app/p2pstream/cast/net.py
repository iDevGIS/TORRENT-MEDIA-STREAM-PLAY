"""Network helpers for casting: which local address a TV can reach us on."""
from __future__ import annotations

import os
import socket


def local_ip_for(host: str) -> str:
    """The local IPv4 address the system routes to `host` from (no packet is sent)."""
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect((host, 9))
        return s.getsockname()[0]
    finally:
        s.close()


def _routed_windows() -> set[str] | None:
    """Windows: the IPv4 addresses whose network adapter has a default route (a router), from the system's own
    tables. None when they can't be read."""
    import ctypes
    import ctypes.wintypes as w
    iphlp = ctypes.windll.iphlpapi
    D = w.DWORD

    class Row(ctypes.Structure):          # MIB_IPFORWARDROW
        _fields_ = [(n, D) for n in ("dest", "mask", "policy", "hop", "if_index", "type", "proto", "age",
                                     "next_as", "m1", "m2", "m3", "m4", "m5")]

    class Addr(ctypes.Structure):         # MIB_IPADDRROW
        _fields_ = [("addr", D), ("index", D), ("mask", D), ("bcast", D), ("reasm", D),
                    ("unused", ctypes.c_ushort), ("type", ctypes.c_ushort)]

    def table(fn, row):
        size = D(0)
        fn(None, ctypes.byref(size), False)
        for _ in range(3):
            buf = ctypes.create_string_buffer(size.value or 4)
            if fn(buf, ctypes.byref(size), False) == 0:
                n = D.from_buffer(buf).value
                off = ctypes.sizeof(D)
                return [row.from_buffer_copy(buf, off + i * ctypes.sizeof(row)) for i in range(n)]
        return None

    routes = table(iphlp.GetIpForwardTable, Row)
    addrs = table(iphlp.GetIpAddrTable, Addr)
    if routes is None or addrs is None:
        return None
    gated = {r.if_index for r in routes if r.dest == 0 and r.mask == 0}
    return {socket.inet_ntoa(a.addr.to_bytes(4, "little")) for a in addrs if a.index in gated}


def routed_ipv4s() -> set[str] | None:
    """The IPv4 addresses whose adapter has a router (Windows); None when that can't be told."""
    if os.name != "nt":
        return None
    try:
        return _routed_windows()
    except (OSError, AttributeError, ValueError):
        return None


def _cgnat(ip: str) -> bool:
    """100.64.0.0/10: Tailscale's addresses (and a carrier's NAT)."""
    parts = ip.split(".")
    return len(parts) == 4 and parts[0] == "100" and 64 <= int(parts[1]) <= 127


def lan_ipv4s() -> list[str]:
    """The addresses a phone in the house may reach this computer at: local_ipv4s() without the virtual switches
    no phone sits behind (Hyper-V / WSL / VirtualBox host-only adapters have no router), keeping Tailscale's.
    The default route's address always stays; anywhere else than Windows it is local_ipv4s()."""
    ips = local_ipv4s()
    routed = routed_ipv4s()
    if routed is None:
        return ips
    try:
        main = local_ip_for("192.0.2.1")
    except OSError:
        main = ""
    return [ip for ip in ips if ip in routed or ip == main or _cgnat(ip)] or ips


def local_ipv4s() -> list[str]:
    """This computer's IPv4 addresses, without loopback and link-local ones."""
    ips: list[str] = []
    try:
        for info in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET):
            ip = info[4][0]
            if ip not in ips and not ip.startswith(("127.", "169.254.")):
                ips.append(ip)
    except OSError:
        pass
    try:   # the address of the default route, in case the host name doesn't list it
        ip = local_ip_for("192.0.2.1")
        if ip not in ips and not ip.startswith("127."):
            ips.insert(0, ip)
    except OSError:
        pass
    return ips
