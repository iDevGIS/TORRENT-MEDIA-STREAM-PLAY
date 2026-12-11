"""Live room (deck/live.py): one decode and one encode, the same packets to every phone, play / pause / seek for all."""
import asyncio
import fractions
import time

import av
import numpy as np
import pytest

from p2pstream.deck import live


def make_clip(path, secs=6, w=640, h=360, fps=25):
    """A clip with a moving bar and a 440 Hz tone (H.264 + AAC in MP4)."""
    box = av.open(str(path), "w")
    vs = box.add_stream("libx264", rate=fps)
    vs.width, vs.height, vs.pix_fmt = w, h, "yuv420p"
    aus = box.add_stream("aac", rate=48000)
    aus.layout = "stereo"
    for i in range(secs * fps):
        img = np.zeros((h, w, 3), np.uint8)
        img[:, (i * 8) % w:(i * 8) % w + 20] = 255
        f = av.VideoFrame.from_ndarray(img, format="rgb24")
        f.pts = i
        for p in vs.encode(f):
            box.mux(p)
    t = np.arange(secs * 48000) / 48000
    tone = (np.sin(2 * np.pi * 440 * t) * 8000).astype(np.int16)
    for k in range(0, len(tone), 1024):
        a = tone[k:k + 1024]
        fr = av.AudioFrame.from_ndarray(np.stack([a, a]).reshape(1, -1), format="s16", layout="stereo")
        fr.sample_rate = 48000
        fr.pts = k
        fr.time_base = fractions.Fraction(1, 48000)
        for p in aus.encode(fr):
            box.mux(p)
    for s in (vs, aus):
        for p in s.encode():
            box.mux(p)
    box.close()
    return path


def test_out_size_keeps_the_shape_and_even_sides():
    assert live.out_size(1920, 1080) == (1280, 720)
    assert live.out_size(3840, 1600) == (1728, 720)
    assert live.out_size(640, 360) == (640, 360)
    assert live.out_size(853, 479) == (852, 478)


def test_feed_paces_to_real_time_and_pauses_and_seeks(tmp_path):
    clip = make_clip(tmp_path / "clip.mp4")
    got = {"video": [], "audio": []}
    feed = live.Feed(str(clip), lambda k, p: got[k].append((time.monotonic(), p))).start()
    try:
        end = time.monotonic() + 10
        while not got["video"] and time.monotonic() < end:   # opening and the encoder's start take a moment
            time.sleep(0.02)
        t0 = got["video"][0][0]
        time.sleep(1.2)
        n = sum(1 for t, _ in got["video"] if t <= t0 + 1.0)
        assert 20 <= n <= 32, n                     # ~25 fps in real time, not as fast as it decodes
        assert len(got["audio"]) >= 50              # 20 ms Opus packets
        assert feed.size == (640, 360) and feed.encoder in ("h264_nvenc", "libx264")
        feed.pause()
        time.sleep(0.4)
        n = len(got["video"])
        time.sleep(0.6)
        assert len(got["video"]) <= n + 2           # paused: nothing more goes out
        before = got["video"][-1][1].pts
        feed.seek(4.0)
        feed.pause(False)
        time.sleep(1.5)   # the clip's only keyframe is at 0: it decodes up to 4 s first
        assert feed.position >= 4.0
        after = [p.pts for _, p in got["video"]]
        assert after == sorted(after) and after[-1] > before   # the room's clock never goes back
        feed.join(5)
        assert feed.ended and not feed.error
    finally:
        feed.stop()
        feed.join(5)


def test_two_phones_get_the_same_encode(tmp_path):
    pytest.importorskip("aiortc")
    from aiortc import RTCPeerConnection
    from aiortc.mediastreams import MediaStreamError
    clip = make_clip(tmp_path / "clip.mp4", secs=4)

    async def run():
        room = live.Fanout()
        feed = live.Feed(str(clip), room.put, on_end=room.end)
        room.attach(asyncio.get_running_loop(), feed)
        frames, sound = [0, 0], [0, 0]
        pcs = []
        for i in range(2):
            tx, rx = RTCPeerConnection(), RTCPeerConnection()
            room.add_to(tx)

            def on_track(track, i=i):
                async def pull():
                    try:
                        while True:
                            f = await track.recv()
                            if track.kind == "video":
                                frames[i] += 1
                            else:
                                sound[i] += 1
                    except MediaStreamError:
                        pass
                asyncio.ensure_future(pull())
            rx.on("track", on_track)
            await tx.setLocalDescription(await tx.createOffer())
            await rx.setRemoteDescription(tx.localDescription)
            await rx.setLocalDescription(await rx.createAnswer())
            await tx.setRemoteDescription(rx.localDescription)
            pcs += [tx, rx]
        feed.start()
        await asyncio.sleep(3)
        feed.stop()
        for pc in pcs:
            await pc.close()
        return frames, sound

    frames, sound = asyncio.run(run())
    assert all(f >= 40 for f in frames), frames      # ~3 s at 25 fps, decoded on both phones
    assert all(s >= 50 for s in sound), sound


# -- the room through the deck server: phones join with live.join / live.answer --------------------------------------------
class RtcViewer:
    """A phone's receiving side, on its own loop: answers the PC's offer and counts what arrives."""

    def __init__(self):
        import threading
        self.loop = asyncio.new_event_loop()
        threading.Thread(target=self.loop.run_forever, daemon=True).start()
        self.frames = self.sound = 0
        self.size = None

    def _run(self, coro, timeout=30):
        return asyncio.run_coroutine_threadsafe(coro, self.loop).result(timeout)

    def answer(self, offer):
        return self._run(self._answer(offer))

    async def _answer(self, offer):
        from aiortc import RTCPeerConnection, RTCSessionDescription
        from aiortc.mediastreams import MediaStreamError
        self.pc = RTCPeerConnection()

        @self.pc.on("track")
        def on_track(track):
            async def pull():
                try:
                    while True:
                        f = await track.recv()
                        if track.kind == "video":
                            self.frames += 1
                            self.size = (f.width, f.height)
                        else:
                            self.sound += 1
                except MediaStreamError:
                    pass
            asyncio.ensure_future(pull())
        await self.pc.setRemoteDescription(RTCSessionDescription(sdp=offer, type="offer"))
        await self.pc.setLocalDescription(await self.pc.createAnswer())
        return self.pc.localDescription.sdp

    def close(self):
        self._run(self.pc.close())
        self.loop.call_soon_threadsafe(self.loop.stop)


def _live_event(phone, on, timeout=15):
    end = time.time() + timeout
    while time.time() < end:
        for e in list(phone.events):
            if e["e"] == "live" and e.get("on") == on:
                phone.events.remove(e)
                return e
        try:
            m = phone.recv(0.5)
        except Exception:
            continue
        if m["t"] == "event":
            phone.events.append(m)
    raise AssertionError(f"no live event on={on}")


def test_phones_join_the_room_chat_and_see_it_end(tmp_path, monkeypatch):
    pytest.importorskip("aiortc")
    from p2pstream.deck.phones import PhoneBook
    from p2pstream.deck.server import DeckServer
    from p2pstream.deck.session import Info
    from test_deck import FakeHost, Phone

    clip = make_clip(tmp_path / "clip.mp4", secs=8)
    srv = DeckServer(PhoneBook(str(tmp_path / "data")), Info("Test PC", "1.30.0", 13000), FakeHost(), port=0,
                     bind="127.0.0.1")
    assert srv.start(), srv.error
    phones, viewers = [], []
    try:
        for name in ("phone-a", "phone-b", "phone-c"):
            o = srv.new_offer()
            p = Phone(srv.port, device=name)
            assert p.pair(o.code, o.k)["t"] == "paired"
            assert p.wait("state")["live"] == {"on": False}
            phones.append(p)
        a, b, c = phones
        assert a.cmd("live.join")["err"] == "not_found"            # no room yet

        monkeypatch.setattr(live, "MAX_DIRECT", 2)
        srv.live_open(str(clip), name="Movie night", title="Clip", lid="clip", allowed=["phone-a", "phone-b"],
                      who="chosen")
        room = _live_event(a, True)
        assert room["name"] == "Movie night" and room["title"] == "Clip" and room["watching"] == 0
        assert c.cmd("live.state")["r"] == {"on": False}           # not one of the phones it is for
        assert c.cmd("live.join")["err"] == "not_found"

        for p in (a, b):
            r = p.cmd("live.join")
            assert r["ok"], r
            v = RtcViewer()
            viewers.append(v)
            assert p.cmd("live.answer", sdp=v.answer(r["r"]["sdp"]))["ok"]
        end = time.time() + 15
        while time.time() < end and not all(v.frames > 20 and v.sound > 20 for v in viewers):
            time.sleep(0.2)
        assert all(v.frames > 20 and v.sound > 20 for v in viewers), [(v.frames, v.sound) for v in viewers]
        assert viewers[0].size == (640, 360)
        assert srv.live.public("phone-a")["watching"] == 2 and srv.live.public("phone-a")["full"]
        srv.live.who = "all"                                      # now every phone may: no seat is left for c
        assert c.cmd("live.join")["err"] == "full"

        assert a.cmd("live.chat", text="  hello   room ")["ok"]
        got = b.wait("event")
        while got["e"] != "liveChat":
            got = b.wait("event")
        assert got["text"] == "hello room" and got["who"] == "Test phone" and not got["mine"]
        assert a.cmd("live.heart")["ok"]
        assert srv.live.summary()["hearts"] == 1 and srv.live.summary()["messages"] == 1

        srv.live.pause(True)
        time.sleep(0.8)
        n = viewers[0].frames
        time.sleep(1.0)
        assert viewers[0].frames <= n + 3                         # paused for everyone
        srv.live.pause(False)

        done = []
        srv.live_close(done.append)
        _live_event(b, False)
        end = time.time() + 10
        while not done and time.time() < end:
            time.sleep(0.1)
        assert done and done[0]["messages"] == 1 and done[0]["joined"] >= 2
    finally:
        for v in viewers:
            v.close()
        for p in phones:
            p.close()
        srv.stop()
