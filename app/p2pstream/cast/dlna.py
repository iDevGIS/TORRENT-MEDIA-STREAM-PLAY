"""
DLNA / UPnP AV: find media renderers (smart TVs) with SSDP and drive their AVTransport service with SOAP.
Plain sockets and urllib, no extra packages.

Windows machines often have several network adapters (Hyper-V, VPN, WSL). A multicast M-SEARCH sent
without picking one goes out on whichever Windows chooses, so it is sent from every local IPv4 address.
"""
from __future__ import annotations

import re
import socket
import threading
import time
import urllib.error
import urllib.request
from dataclasses import dataclass, field
from urllib.parse import urljoin
from xml.etree import ElementTree as ET
from xml.sax.saxutils import escape

from .net import local_ipv4s

SSDP = ("239.255.255.250", 1900)
RENDERER = "urn:schemas-upnp-org:device:MediaRenderer:1"
AVT = "urn:schemas-upnp-org:service:AVTransport:1"
RC = "urn:schemas-upnp-org:service:RenderingControl:1"
DEV_NS = "{urn:schemas-upnp-org:device-1-0}"


@dataclass
class Renderer:
    location: str
    name: str
    model: str = ""
    udn: str = ""
    host: str = ""
    controls: dict = field(default_factory=dict)   # service type -> control URL


def search(timeout: float = 3.0, ips: list[str] | None = None) -> list[str]:
    """Description URLs (LOCATION) of the media renderers that answer an M-SEARCH."""
    msg = ("M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\n"
           f"MX: 2\r\nST: {RENDERER}\r\n\r\n").encode()
    found: list[str] = []
    lock = threading.Lock()

    def one(ip: str):
        try:
            s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            s.settimeout(0.5)
            s.bind((ip, 0))
            s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF, socket.inet_aton(ip))
            s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 2)
        except OSError:
            return
        with s:
            end = time.monotonic() + timeout
            sent = 0
            while time.monotonic() < end:
                if sent < 3 and time.monotonic() > end - timeout + sent * 0.6:
                    try:
                        s.sendto(msg, SSDP)
                    except OSError:
                        return
                    sent += 1
                try:
                    data, _ = s.recvfrom(65535)
                except (socket.timeout, OSError):
                    continue
                loc = re.search(rb"(?im)^location:\s*(\S+)", data)
                if loc and re.search(rb"(?im)^st:\s*" + re.escape(RENDERER.encode()), data):
                    url = loc.group(1).decode(errors="replace")
                    with lock:
                        if url not in found:
                            found.append(url)

    threads = [threading.Thread(target=one, args=(ip,), daemon=True) for ip in (ips or local_ipv4s())]
    for t in threads:
        t.start()
    for t in threads:
        t.join(timeout + 1)
    return found


def describe(location: str, timeout: float = 4.0) -> Renderer | None:
    """Read a renderer's description: its name and the control URLs of AVTransport and RenderingControl."""
    try:
        with urllib.request.urlopen(location, timeout=timeout) as r:
            root = ET.fromstring(r.read())
    except Exception:
        return None
    base = root.findtext(f"{DEV_NS}URLBase") or location
    dev = root.find(f"{DEV_NS}device")
    if dev is None:
        return None
    controls = {}
    for svc in root.iter(f"{DEV_NS}service"):
        st = svc.findtext(f"{DEV_NS}serviceType") or ""
        ctl = svc.findtext(f"{DEV_NS}controlURL") or ""
        for want in (AVT, RC):
            if st.startswith(want[:-1]) and ctl:
                controls[want] = urljoin(base, ctl)
    if AVT not in controls:
        return None
    host = re.sub(r"^\w+://([^/:]+).*$", r"\1", location)
    return Renderer(location=location, name=(dev.findtext(f"{DEV_NS}friendlyName") or host).strip(),
                    model=(dev.findtext(f"{DEV_NS}modelName") or "").strip(),
                    udn=(dev.findtext(f"{DEV_NS}UDN") or location).strip(), host=host, controls=controls)


def discover(timeout: float = 3.0) -> list[Renderer]:
    out = []
    for loc in search(timeout):
        r = describe(loc)
        if r is not None and all(x.udn != r.udn for x in out):
            out.append(r)
    return out


def hms(sec: float) -> str:
    sec = max(0, int(sec))
    return f"{sec // 3600}:{sec // 60 % 60:02d}:{sec % 60:02d}"


def parse_hms(text: str | None) -> float:
    """'1:02:03', '01:02:03.500' or 'NOT_IMPLEMENTED' -> seconds (0 when unknown)."""
    m = re.match(r"^\s*(\d+):(\d{1,2}):(\d{1,2}(?:\.\d+)?)", text or "")
    return int(m.group(1)) * 3600 + int(m.group(2)) * 60 + float(m.group(3)) if m else 0.0


def didl(url: str, title: str, mime: str, size: int = 0, sub_srt: str = "") -> str:
    """DIDL-Lite metadata for SetAVTransportURI. Samsung TVs read the subtitle from sec:CaptionInfoEx."""
    res_size = f' size="{size}"' if size else ""
    sub = ""
    if sub_srt:
        sub = (f'<sec:CaptionInfoEx sec:type="srt">{escape(sub_srt)}</sec:CaptionInfoEx>'
               f'<sec:CaptionInfo sec:type="srt">{escape(sub_srt)}</sec:CaptionInfo>'
               f'<res protocolInfo="http-get:*:text/srt:*">{escape(sub_srt)}</res>')
    return ('<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" '
            'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" '
            'xmlns:dlna="urn:schemas-dlna-org:metadata-1-0/" xmlns:sec="http://www.sec.co.kr/">'
            '<item id="0" parentID="-1" restricted="1">'
            f'<dc:title>{escape(title)}</dc:title><upnp:class>object.item.videoItem</upnp:class>'
            f'<res protocolInfo="http-get:*:{mime}:DLNA.ORG_OP=01;DLNA.ORG_CI=0;'
            f'DLNA.ORG_FLAGS=01700000000000000000000000000000"{res_size}>{escape(url)}</res>'
            f'{sub}</item></DIDL-Lite>')


class SoapError(Exception):
    pass


class DlnaSession:
    """Plays one URL on a renderer and acts as its remote."""
    kind = "dlna"

    def __init__(self, renderer: Renderer):
        self.r = renderer

    def _soap(self, service: str, action: str, args: dict, timeout: float = 6.0) -> dict:
        url = self.r.controls.get(service)
        if not url:
            raise SoapError(f"no {service.split(':')[-2]} service")
        body = "".join(f"<{k}>{escape(str(v))}</{k}>" for k, v in args.items())
        envelope = ('<?xml version="1.0" encoding="utf-8"?>'
                    '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
                    's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body>'
                    f'<u:{action} xmlns:u="{service}">{body}</u:{action}></s:Body></s:Envelope>').encode("utf-8")
        req = urllib.request.Request(url, data=envelope, method="POST", headers={
            "Content-Type": 'text/xml; charset="utf-8"', "SOAPAction": f'"{service}#{action}"'})
        try:
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                xml = resp.read()
        except urllib.error.HTTPError as e:
            detail = e.read().decode("utf-8", "replace")
            code = re.search(r"<errorDescription>(.*?)</errorDescription>", detail) or \
                re.search(r"<errorCode>(.*?)</errorCode>", detail)
            raise SoapError(f"{action}: {code.group(1) if code else e.code}") from None
        except OSError as e:
            raise SoapError(f"{action}: {e}") from None
        out = {}
        for el in ET.fromstring(xml).iter():
            tag = el.tag.split("}")[-1]
            if len(el) == 0 and el.text is not None:
                out[tag] = el.text
        return out

    # -- remote -------------------------------------------------------------------
    def start(self, url: str, mime: str, title: str, size: int = 0, subs: dict | None = None,
              position: float = 0.0) -> None:
        try:
            self._soap(AVT, "Stop", {"InstanceID": 0}, timeout=3)
        except SoapError:
            pass   # nothing was playing
        meta = didl(url, title, mime, size, (subs or {}).get("srt", ""))
        self._soap(AVT, "SetAVTransportURI", {"InstanceID": 0, "CurrentURI": url, "CurrentURIMetaData": meta})
        self._soap(AVT, "Play", {"InstanceID": 0, "Speed": 1})
        if position > 5:
            # Most TVs refuse a seek until the video is playing
            end = time.monotonic() + 25
            while time.monotonic() < end:
                if self.status()["state"] == "playing":
                    break
                time.sleep(0.5)
            try:
                self.seek(position)
            except SoapError:
                pass

    def play(self) -> None:
        self._soap(AVT, "Play", {"InstanceID": 0, "Speed": 1})

    def pause(self) -> None:
        self._soap(AVT, "Pause", {"InstanceID": 0})

    def seek(self, sec: float) -> None:
        self._soap(AVT, "Seek", {"InstanceID": 0, "Unit": "REL_TIME", "Target": hms(sec)})

    def set_volume(self, pct: int) -> None:
        self._soap(RC, "SetVolume", {"InstanceID": 0, "Channel": "Master",
                                     "DesiredVolume": max(0, min(100, int(pct)))})

    def stop(self) -> None:
        try:
            self._soap(AVT, "Stop", {"InstanceID": 0}, timeout=3)
        except SoapError:
            pass

    def close(self) -> None:
        pass

    def status(self) -> dict:
        info = self._soap(AVT, "GetTransportInfo", {"InstanceID": 0}, timeout=4)
        pos = self._soap(AVT, "GetPositionInfo", {"InstanceID": 0}, timeout=4)
        state = {"PLAYING": "playing", "PAUSED_PLAYBACK": "paused", "TRANSITIONING": "buffering",
                 "STOPPED": "idle", "NO_MEDIA_PRESENT": "idle"}.get(info.get("CurrentTransportState", ""), "buffering")
        return {"state": state, "position": parse_hms(pos.get("RelTime")),
                "duration": parse_hms(pos.get("TrackDuration"))}
