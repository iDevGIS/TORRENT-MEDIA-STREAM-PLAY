"""Casting without a TV: a fake DLNA renderer that behaves like one (it pulls the video from the LAN URL it
is given), the subtitle conversions, and the CastManager session loop."""
import os
import re
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import libtorrent as lt
import pytest

from p2pstream.cast import CastManager, Device
from p2pstream.cast import dlna
from p2pstream.engine import Library
from p2pstream.engine.session import make_session
from p2pstream.engine.streamer import srt_to_vtt, vtt_to_srt

OFF = dict(enable_dht=False, enable_lsd=False, enable_upnp=False, enable_natpmp=False)

DESCRIPTION = """<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0"><device>
<deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>
<friendlyName>[TV] Test TV</friendlyName><modelName>FAKE-1</modelName><UDN>uuid:fake-tv</UDN>
<serviceList>
<service><serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType><controlURL>/ctl/avt</controlURL></service>
<service><serviceType>urn:schemas-upnp-org:service:RenderingControl:1</serviceType><controlURL>/ctl/rc</controlURL></service>
</serviceList></device></root>"""


class FakeTV:
    """Answers AVTransport SOAP calls. On Play it fetches the start of the video and the subtitle, like a TV."""

    def __init__(self):
        self.calls = []
        self.uri = ""
        self.meta = ""
        self.state = "NO_MEDIA_PRESENT"
        self.pos = 0
        self.got = b""
        self.sub = b""
        tv = self

        class H(BaseHTTPRequestHandler):
            def log_message(self, *a):
                pass

            def do_GET(self):
                body = DESCRIPTION.encode()
                self.send_response(200)
                self.send_header("Content-Type", "text/xml")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def do_POST(self):
                data = self.rfile.read(int(self.headers["Content-Length"])).decode()
                action = self.headers["SOAPAction"].strip('"').split("#")[1]
                tv.calls.append(action)
                args = dict(re.findall(r"<(\w+)>([^<]*)</\1>", data))
                out = ""
                if action == "SetAVTransportURI":
                    import html
                    tv.uri = args["CurrentURI"]
                    tv.meta = html.unescape(re.search(r"<CurrentURIMetaData>(.*)</CurrentURIMetaData>", data, re.S).group(1))
                    tv.state = "STOPPED"
                elif action == "Play":
                    tv.state = "PLAYING"
                    threading.Thread(target=tv.pull, daemon=True).start()
                elif action == "Pause":
                    tv.state = "PAUSED_PLAYBACK"
                elif action == "Stop":
                    tv.state = "STOPPED"
                elif action == "Seek":
                    tv.pos = dlna.parse_hms(args["Target"])
                elif action == "GetTransportInfo":
                    out = f"<CurrentTransportState>{tv.state}</CurrentTransportState>"
                elif action == "GetPositionInfo":
                    out = f"<RelTime>{dlna.hms(tv.pos)}</RelTime><TrackDuration>0:10:00</TrackDuration>"
                body = (f'<?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">'
                        f'<s:Body><u:{action}Response xmlns:u="x">{out}</u:{action}Response></s:Body></s:Envelope>').encode()
                self.send_response(200)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

        self.httpd = ThreadingHTTPServer(("127.0.0.1", 0), H)
        threading.Thread(target=self.httpd.serve_forever, daemon=True).start()
        self.location = f"http://127.0.0.1:{self.httpd.server_address[1]}/desc.xml"

    def pull(self):
        req = urllib.request.Request(self.uri, headers={"Range": "bytes=0-65535"})
        with urllib.request.urlopen(req, timeout=30) as r:
            assert r.headers["transferMode.dlna.org"] == "Streaming"
            self.got = r.read()
        sub = re.search(r'type="srt">([^<]+)<', self.meta)
        if sub:
            import html
            with urllib.request.urlopen(html.unescape(sub.group(1)), timeout=10) as r:
                self.sub = r.read()

    def close(self):
        self.httpd.shutdown()


def test_subtitle_conversions():
    srt = "1\r\n00:00:01,000 --> 00:00:02,500\r\nHello\r\n\r\n2\r\n00:01:03,000 --> 00:01:04,000\r\nสวัสดี\r\n"
    vtt = srt_to_vtt(srt)
    assert vtt.startswith("WEBVTT\n\n") and "00:00:01.000 --> 00:00:02.500" in vtt and "สวัสดี" in vtt
    assert vtt_to_srt(vtt).startswith("1\n00:00:01,000 --> 00:00:02,500\nHello")
    assert vtt_to_srt("WEBVTT\n\n00:01.000 --> 00:02.000 align:start\nHi\n") == "1\n00:00:01,000 --> 00:00:02,000\nHi\n"
    assert dlna.parse_hms("1:02:03.5") == 3723.5 and dlna.parse_hms("NOT_IMPLEMENTED") == 0
    assert dlna.hms(3723.9) == "1:02:03"


def test_cast_to_a_dlna_tv(tmp_path):
    """The whole path: describe the renderer, serve the video on the LAN server, the TV pulls it and the
    subtitle, the remote works, and stopping closes the LAN server."""
    src_dir = tmp_path / "src" / "Film"
    src_dir.mkdir(parents=True)
    data = os.urandom(3 * 1024 * 1024)
    (src_dir / "film.mp4").write_bytes(data)
    (src_dir / "film.en.srt").write_text("1\n00:00:01,000 --> 00:00:02,000\nHi there\n", encoding="utf-8")
    t = lt.create_torrent(lt.list_files(str(src_dir)))
    lt.set_piece_hashes(t, str(src_dir.parent))
    ti = lt.torrent_info(t.generate())
    seeder = make_session(46896, **OFF)
    p = lt.add_torrent_params()
    p.ti = ti
    p.save_path = str(src_dir.parent)
    sh = seeder.add_torrent(p)
    deadline = time.time() + 60
    while not sh.status().is_seeding:
        assert time.time() < deadline
        time.sleep(0.1)

    lib = Library(make_session(46897, **OFF), str(tmp_path / "data"), str(tmp_path / "Videos"))
    lesson, _ = lib.add(lt.make_magnet_uri(ti))
    h = lib.handles[lesson.id]
    h.connect_peer(("127.0.0.1", 46896))
    deadline = time.time() + 60
    while not h.status().is_seeding:          # the whole file, so the subtitle is on disk too
        assert time.time() < deadline, "download"
        time.sleep(0.1)
    st = lib.start_stream(lesson.id)
    st.setup()
    st.serve()

    tv = FakeTV()
    try:
        r = dlna.describe(tv.location)
        assert r.name == "[TV] Test TV" and r.controls[dlna.AVT].endswith("/ctl/avt")
        mgr = CastManager()
        mgr._devices["dlna:fake"] = Device("dlna:fake", "Test TV", "dlna", "FAKE-1", "127.0.0.1", False, r)
        sub = [s for s in st.subtitle_paths() if s.endswith(".srt")][0]
        assert mgr.start("dlna:fake", st, "Film", 0.0, sub)

        deadline = time.time() + 20
        while not (tv.got and tv.sub and mgr.state["state"] == "playing"):
            assert time.time() < deadline, f"tv never played: {mgr.state} {tv.calls}"
            time.sleep(0.1)
        assert tv.got == data[:65536]                           # the TV got the right bytes over the LAN URL
        assert tv.uri.startswith("http://127.0.0.1:") and st.lan_url == tv.uri
        assert b"Hi there" in tv.sub and 'protocolInfo="http-get:*:video/mp4:DLNA.ORG_OP=01' in tv.meta
        assert mgr.state["duration"] == 600

        mgr.command("pause")
        mgr.command("seek", 75)
        deadline = time.time() + 10
        while not (tv.state == "PAUSED_PLAYBACK" and tv.pos == 75):
            assert time.time() < deadline, tv.calls
            time.sleep(0.1)
        mgr.command("play")
        deadline = time.time() + 10
        while tv.state != "PLAYING":
            assert time.time() < deadline, tv.calls
            time.sleep(0.1)
        tv.state = "STOPPED"                            # the TV reached the end of the video
        deadline = time.time() + 10
        while mgr.state["state"] != "ended":
            assert time.time() < deadline, mgr.state
            time.sleep(0.1)
        pos = mgr.stop()
        assert pos == 75 and not mgr.active
        assert st.lan_httpd is None
    finally:
        tv.close()
        lib.stop_stream()
        seeder.remove_torrent(sh)


def test_cast_reports_a_tv_that_never_pulls(tmp_path, monkeypatch):
    """A TV that accepts the URL but never fetches it (a firewall in the way) ends with error no_pull."""
    import p2pstream.cast as cast
    monkeypatch.setattr(cast, "NO_PULL_TIMEOUT", 1.0)

    class Silent:
        kind = "dlna"
        def start(self, *a, **k): pass
        def status(self): return {"state": "buffering", "position": 0.0, "duration": 0.0}
        def stop(self): pass
        def close(self): pass

    class FakeStreamer:
        mime, size, lan_seen, cast_sub = "video/mp4", 10, 0.0, None
        def serve_lan(self, ip): return f"http://{ip}:1/v/x/video.mp4"
        def sub_urls(self, base): return {}
        def stop_lan(self): pass

    mgr = CastManager()
    monkeypatch.setattr(mgr, "_connect", lambda dev, q: Silent())
    mgr._devices["dlna:x"] = Device("dlna:x", "TV", "dlna", host="127.0.0.1")
    assert mgr.start("dlna:x", FakeStreamer(), "Film")
    deadline = time.time() + 10
    while mgr.state["state"] != "error":
        assert time.time() < deadline, mgr.state
        time.sleep(0.1)
    assert mgr.state["error"] == "no_pull"
    mgr.stop()
