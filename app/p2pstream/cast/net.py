"""Network helpers for casting: which local address a TV can reach us on."""
from __future__ import annotations

import socket


def local_ip_for(host: str) -> str:
    """The local IPv4 address the system routes to `host` from (no packet is sent)."""
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect((host, 9))
        return s.getsockname()[0]
    finally:
        s.close()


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
