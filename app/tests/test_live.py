"""Live room (deck/live.py): one decode and one encode, the same packets to every phone, play / pause / seek for all."""
import asyncio
import base64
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
        sent = [t for t, _ in got["video"] if t <= t0 + 1.0]
        gaps = [b - a for a, b in zip(sent, sent[1:])]
        assert max(gaps) < 0.09, gaps               # evenly, not in bursts behind runs of sound
        assert len(got["audio"]) >= 50              # 20 ms Opus packets
        assert feed.size == (640, 360) and feed.encoder in ("h264_nvenc", "libx264")
        n, t1 = len(got["video"]), time.monotonic()
        feed.hold(0.2)                              # ahead of the host: slower for a while, never a freeze
        time.sleep(1.0)
        sent = [t for t, _ in got["video"] if t >= t1]
        gaps = [b - a for a, b in zip(sent, sent[1:])]
        assert max(gaps) < 0.09, gaps
        assert 18 <= len(sent) <= 25, len(sent)       # ~10 % fewer pictures than 25 in that second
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


def test_a_run_stopped_midway_lets_its_encoder_quit(tmp_path):
    """A seek, other tracks or End live stop a run while mpv still has most of the video to write: it quits only
    while somebody reads on (Feed drains the connection). Left unread, or closed, mpv never quit: every such run
    stayed in memory with its threads, and a host that ran live rooms grew to 1.5 GB."""
    import threading
    clip = make_clip(tmp_path / "clip.mp4", secs=30)
    got = []
    feed = live.Feed(str(clip), lambda k, p: got.append(k)).start()
    try:
        for at in (8.0, 16.0):
            end, n = time.monotonic() + 10, len(got)
            while len(got) < n + 20 and time.monotonic() < end:
                time.sleep(0.02)
            assert len(got) >= n + 20
            feed.seek(at)
    finally:
        feed.stop()
        feed.join(5)
    end = time.monotonic() + 8

    def left():
        return [t.name for t in threading.enumerate() if t.name.startswith(("live-run", "MPVEvent"))]
    while left() and time.monotonic() < end:
        time.sleep(0.1)
    assert not left()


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
        assert a.cmd("live.profile", name=" Tum\n the  Host ", face="🍿", color=11)["ok"]   # its own name and face
        assert [p for p in srv.live.public("phone-b")["people"] if p["name"] == "Tum the Host"][0]["face"] == "🍿"
        assert a.cmd("live.heart")["ok"]
        got = b.wait("event")
        while got["e"] != "liveHeart":
            got = b.wait("event")
        assert got["who"] == "Tum the Host" and got["face"] == "🍿" and got["color"] == 3 and not got["mine"]
        srv.live.heart()                                          # the host's own heart reaches the phones too
        got = a.wait("event")
        while got["e"] != "liveHeart":
            got = a.wait("event")
        assert got["host"] and got["count"] == 2
        assert srv.live.summary()["hearts"] == 2 and srv.live.summary()["messages"] == 1

        # a picture: phones get its key on seats and chat, and the picture itself once, from live.pic
        jpeg = base64.b64encode(b"\xff\xd8\xff\xe0" + bytes(range(256)) * 8).decode()
        assert a.cmd("live.profile", name="Tum the Host", face="🍿", color=3, pic=jpeg)["ok"]
        key = [p for p in srv.live.public("phone-b")["people"] if p["name"] == "Tum the Host"][0]["pic"]
        assert len(key) == 12 and b.cmd("live.pic", key=key)["r"]["pic"] == jpeg
        assert srv.live.summary()["pics"][key] == jpeg
        assert a.cmd("live.profile", name="Tum", face="", color=1)["ok"]      # no "pic": the picture stays
        assert [p for p in srv.live.public("phone-b")["people"] if p["name"] == "Tum"][0]["pic"] == key
        assert a.cmd("live.chat", text="pic")["ok"]
        got = b.wait("event")
        while got["e"] != "liveChat":
            got = b.wait("event")
        assert got["pic"] == key
        assert b.cmd("live.pic", key="nope")["err"] == "not_found"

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
        assert done and done[0]["messages"] == 2 and done[0]["joined"] >= 2
    finally:
        for v in viewers:
            v.close()
        for p in phones:
            p.close()
        srv.stop()


def test_the_room_follows_the_hosts_player():
    class FakeFeed:
        ended = False
        settling = False
        startup = 1.5
        def __init__(self):
            self.position, self.paused, self.seeks, self.holds = 10.3, False, [], []
        def pause(self, p=True):
            self.paused = p
        def seek(self, s):
            self.seeks.append(s)
        def hold(self, s):
            self.holds.append(s)
    room = live.Room(lambda: [])
    room.feed = f = FakeFeed()
    room.follow(10.0, False)                    # LEAD (0.3) ahead of the host: as it should be
    assert f.seeks == [] and f.holds == []
    f.position = 10.9
    room.follow(10.0, False)                    # 0.6 s too far ahead: hold that long, no new run
    assert f.seeks == [] and abs(f.holds[0] - 0.6) < 1e-6
    f.position = 9.0
    room.follow(10.0, False)                    # behind: a run where the host will be once it is up
    assert f.seeks == [10.0 + live.LEAD + 1.5]
    f.settling = True
    room.follow(20.0, False)                    # the run is starting: not asked again (that looped forever)
    assert len(f.seeks) == 1
    f.settling = False
    room.follow(10.0, True)                     # the host paused
    assert f.paused and len(f.seeks) == 1
    f.position = 60.0
    room.follow(10.0, False)                    # far ahead (the host went back): a new run, not a long freeze
    assert not f.paused and len(f.seeks) == 2
    f.ended = True
    room.follow(99.0, True)                     # a room whose video ended stays as it is
    assert len(f.seeks) == 2 and not f.paused


def test_the_phones_hear_when_the_host_changes_the_subtitle():
    class FakeFeed:
        ended = False
        def __init__(self):
            self.tracks = live.clean_tracks({})
        def retrack(self, t):
            t = live.clean_tracks(t)
            changed, self.tracks = t != self.tracks, t
            return changed
    room = live.Room(lambda: [])
    room.feed = f = FakeFeed()
    told = []
    room._soon = lambda: told.append(1)
    room.retrack({"aid": 1, "sid": 1})                      # a text subtitle: each phone draws it
    assert len(told) == 1 and live.text_subs(f.tracks) and not live.burned_subs(f.tracks)
    room.retrack({"aid": 1, "sid": 1})                      # the same again: nothing to tell
    assert len(told) == 1
    room.retrack({"aid": 1, "sid": 1, "image": True})       # a picture subtitle: burned into the room's picture
    assert len(told) == 2 and live.burned_subs(f.tracks) and not live.text_subs(f.tracks)
    room.retrack({"aid": 1})                                # off
    assert len(told) == 3 and not live.burned_subs(f.tracks) and not live.text_subs(f.tracks)


def test_end_live_does_not_wait_for_a_phone_that_went_silent(monkeypatch):
    """A phone that left without a word (its WebRTC never closing, its line never taking the news) kept End live
    waiting for ever, with the room still on air on the PC."""
    monkeypatch.setattr(live, "DROP", 0.3)
    monkeypatch.setattr(live, "TELL", 0.3)

    class DeadPc:
        connectionState = "connected"
        async def close(self):
            await asyncio.sleep(3600)

    class DeadLine:
        ready, device = True, "phone-1"
        async def event(self, e, **data):
            await asyncio.sleep(3600)

    class FakeFeed:
        ended = paused = False
        position = duration = 0.0
        size, encoder, tracks = (0, 0), "", live.clean_tracks({})
        stopped = False
        def stop(self):
            self.stopped = True
        def join(self, timeout=None):
            pass

    changes, freed = [], []
    room = live.Room(lambda: [DeadLine()], on_change=lambda: changes.append(room.on))
    room.on, room.feed, room._cleanup = True, FakeFeed(), lambda: freed.append(1)
    feed = room.feed
    room.seats["phone-1"] = live.Seat("phone-1", "Phone", DeadPc())
    loop = asyncio.new_event_loop()
    try:
        t0 = time.monotonic()
        out = loop.run_until_complete(asyncio.wait_for(room.close(), 10))
        took = time.monotonic() - t0
    finally:
        loop.close()
    assert out["on"] is True and len(out["people"]) == 1     # the end screen's numbers: the room as it was
    assert not room.on and not room.seats and feed.stopped and freed == [1]
    assert changes and changes[0] is False                   # the PC's screens heard first
    assert took < 3


def test_the_room_moves_to_the_episode_the_host_plays(tmp_path):
    """The host's player went to the next episode: the room follows on the same clock, the old video is let go."""
    ep1, ep2 = make_clip(tmp_path / "ep1.mp4", secs=4), make_clip(tmp_path / "ep2.mp4", secs=6, w=480, h=272)
    loop = asyncio.new_event_loop()
    got, freed = [], []
    room = live.Room(lambda: [])
    try:
        loop.run_until_complete(room.open(str(ep1), name="Series night", title="Ep 1", lid="show", episode=0,
                                          cleanup=lambda: freed.append(1)))
        room.fan.put = lambda kind, p: got.append((kind, p))
        room.feed.on_packet = room.fan.put
        async def wait(cond, secs=10):
            end = time.monotonic() + secs
            while not cond() and time.monotonic() < end:
                await asyncio.sleep(0.02)
        loop.run_until_complete(wait(lambda: any(k == "video" for k, _ in got)))
        loop.run_until_complete(wait(lambda: False, 0.5))
        last = max(float(p.pts * p.time_base) for k, p in got if k == "video")
        old = room.feed
        loop.run_until_complete(room.switch(str(ep2), title="Ep 2", episode=1, start=1.0,
                                            cleanup=lambda: freed.append(2)))
        assert room.episode == 1 and room.title == "Ep 2" and freed == [1] and old.ended
        n = len(got)
        room.fan.put = lambda kind, p: got.append((kind, p))
        room.feed.on_packet = room.fan.put
        loop.run_until_complete(wait(lambda: room.feed.size != (0, 0) and len(got) > n + 10))
        assert room.feed.size == (480, 272)
        times = [float(p.pts * p.time_base) for k, p in got[n:] if k == "video"]
        assert times and min(times) > last          # the room's clock went on: no packet time went back
        assert room.feed.position >= 1.0            # the new episode from where the host was
    finally:
        loop.run_until_complete(room.close())
        loop.close()
    assert freed == [1, 2]


def make_two_track_clip(path, secs=5):
    """A dark picture with two sound tracks (440 Hz, then 880 Hz) in MKV."""
    box = av.open(str(path), "w")
    vs = box.add_stream("libx264", rate=25)
    vs.width, vs.height, vs.pix_fmt = 640, 360, "yuv420p"
    tracks = []
    for _ in range(2):
        a = box.add_stream("aac", rate=48000)
        a.layout = "stereo"
        tracks.append(a)
    for i in range(secs * 25):
        f = av.VideoFrame.from_ndarray(np.full((360, 640, 3), 30, np.uint8), format="rgb24")
        f.pts = i
        for p in vs.encode(f):
            box.mux(p)
    t = np.arange(secs * 48000) / 48000
    for st, hz in zip(tracks, (440, 880)):
        tone = (np.sin(2 * np.pi * hz * t) * 8000).astype(np.int16)
        for k in range(0, len(tone), 1024):
            a = tone[k:k + 1024]
            fr = av.AudioFrame.from_ndarray(np.stack([a, a]).reshape(1, -1), format="s16", layout="stereo")
            fr.sample_rate = 48000
            fr.pts = k
            fr.time_base = fractions.Fraction(1, 48000)
            for p in st.encode(fr):
                box.mux(p)
    for s in (vs, *tracks):
        for p in s.encode():
            box.mux(p)
    box.close()
    return path


def test_a_text_subtitle_goes_to_the_phones_as_text_on_the_rooms_clock(tmp_path):
    """Each phone draws a text subtitle in its own style (a phone's screen is small), so it is not burned in."""
    clip = make_clip(tmp_path / "clip.mp4", secs=5)
    srt = tmp_path / "clip.srt"
    srt.write_text("1\n00:00:01,000 --> 00:00:02,000\nFIRST <i>line</i>\n\n2\n00:00:03,000 --> 00:00:03,800\nsecond\n",
                   encoding="utf-8")
    lines, t0 = [], []
    feed = live.Feed(str(clip), lambda k, p: t0.append(time.monotonic()) if not t0 else None,
                     on_sub=lambda text: lines.append((time.monotonic(), text)),
                     tracks={"file": str(srt), "subs": 0, "style": {}}).start()
    try:
        end = time.monotonic() + 15
        while not feed.ended and time.monotonic() < end:
            time.sleep(0.05)
        assert not feed.error, feed.error
    finally:
        feed.stop()
        feed.join(5)
    said = [t for _, t in lines]
    assert said == ["FIRST line", "", "second", ""], said
    first = lines[0][0] - t0[0]
    assert 0.8 < first < 1.4, first                 # shown when its picture goes out, not when mpv read it
    assert not live.Feed("x", lambda k, p: None, tracks={"sid": 3}).retrack({"sid": 3, "style": {"size": 60}})


def test_the_room_plays_the_hosts_sound_track_and_burns_in_its_subtitle(tmp_path):
    clip = make_two_track_clip(tmp_path / "two.mkv")
    srt = tmp_path / "two.srt"
    srt.write_text("1\n00:00:00,000 --> 00:00:05,000\nHELLO ROOM\n", encoding="utf-8")
    got = {"video": [], "audio": []}
    feed = live.Feed(str(clip), lambda k, p: got[k].append(p),
                     tracks={"aid": 2, "file": str(srt), "subs": 0, "image": True, "style": {}}).start()
    try:
        end = time.monotonic() + 20
        while (len(got["video"]) < 40 or len(got["audio"]) < 60) and time.monotonic() < end:
            time.sleep(0.05)
        assert not feed.error, feed.error
        dec = av.CodecContext.create("libopus", "r")
        pcm = np.concatenate([f.to_ndarray()[0] for p in got["audio"][10:60] for f in dec.decode(p)]).astype(float)
        hz = np.argmax(np.abs(np.fft.rfft(pcm))) * 48000 / len(pcm)
        assert 860 < hz < 900, hz                   # the host's track (the second), not the first (440 Hz)
        vdec = av.CodecContext.create("h264", "r")
        pics = [f.to_ndarray(format="gray") for p in got["video"][:40] for f in vdec.decode(p)]
        assert pics and max(int((g > 200).sum()) for g in pics) > 100   # white letters on the dark picture
    finally:
        feed.stop()
        feed.join(5)


def test_a_profile_picture_must_be_a_small_jpeg_or_png():
    small = base64.b64encode(b"\xff\xd8\xff" + b"x" * 100).decode()
    key, pic = live.clean_pic(small)
    assert len(key) == 12 and pic == small
    assert live.clean_pic(base64.b64encode(b"\x89PNG\r\n\x1a\n" + b"x" * 10).decode())
    assert live.clean_pic(base64.b64encode(b"GIF89a" + b"x" * 10).decode()) is None             # not a JPEG or PNG
    assert live.clean_pic(base64.b64encode(b"\xff\xd8\xff" + b"x" * live.PIC_MAX).decode()) is None  # too big
    assert live.clean_pic("not base64!") is None and live.clean_pic("") is None and live.clean_pic(5) is None


def make_song(path, secs=6, hz=440):
    """A song with no picture: a 440 Hz tone (FLAC)."""
    box = av.open(str(path), "w")
    aus = box.add_stream("flac", rate=48000)
    aus.layout = "stereo"
    t = np.arange(secs * 48000) / 48000
    tone = (np.sin(2 * np.pi * hz * t) * 8000).astype(np.int16)
    for k in range(0, len(tone), 4096):
        a = tone[k:k + 4096]
        fr = av.AudioFrame.from_ndarray(np.stack([a, a]).T.reshape(1, -1).copy(), format="s16", layout="stereo")
        fr.sample_rate = 48000
        fr.pts = k
        fr.time_base = fractions.Fraction(1, 48000)
        for p in aus.encode(fr):
            box.mux(p)
    for p in aus.encode():
        box.mux(p)
    box.close()
    return path


def _pictures(packets):
    """The pictures in a run of H.264 packets, decoded."""
    dec = av.CodecContext.create("h264", "r")
    out = []
    for _when, p in packets:
        out += dec.decode(av.Packet(bytes(p)))
    return out


@pytest.mark.parametrize("with_cover", [True, False])
def test_a_song_goes_live_with_a_picture_made_for_it(tmp_path, with_cover, monkeypatch):
    # a song has no picture, and every phone and browser shows the room as a video: the feed draws one (the cover in
    # the middle over itself blurred, the sound's bars under it) and paces on it as on a video's. This is the picture
    # made by filters: what is left when the host's own drawing can't start (songpic.py, the test after the next)
    monkeypatch.setattr(live, "PAINT", False)
    song = make_song(tmp_path / "song.flac")
    cover = tmp_path / "cover.png"
    if with_cover:
        img = np.zeros((300, 300, 3), np.uint8)
        img[:, :] = (230, 30, 30)
        av.VideoFrame.from_ndarray(img, format="rgb24").to_image().save(cover)
    got = {"video": [], "audio": []}
    feed = live.Feed(str(song), lambda k, p: got[k].append((time.monotonic(), p)),
                     cover=str(cover) if with_cover else "").start()
    try:
        end = time.monotonic() + 15
        while not got["video"] and time.monotonic() < end:
            time.sleep(0.02)
        assert got["video"], feed.error
        t0 = got["video"][0][0]
        time.sleep(2.0)
        n = len([1 for when, _p in got["video"] if when - t0 <= 2.0])
        assert 40 <= n <= 60, n                      # 25 pictures a second, at real time
        assert got["audio"]
        assert feed.music and feed.size == live.MUSIC_SIZE and abs(feed.duration - 6) < 0.5
        assert 1.5 <= feed.position <= 3.0
        pics = _pictures(got["video"][:30])
        assert pics and (pics[0].width, pics[0].height) == live.MUSIC_SIZE
        r, g, b = pics[-1].to_ndarray(format="rgb24")[250, 640].astype(int)   # the middle of where the cover sits
        if with_cover:
            assert r > 150 and g < 90 and b < 90, (r, g, b)
        else:
            assert max(r, g, b) < 70, (r, g, b)
        feed.seek(4.0)                               # the host jumped: a new run there
        end = time.monotonic() + 10
        while not 3.9 <= feed.position <= 5.5 and time.monotonic() < end:
            time.sleep(0.05)
        assert 3.9 <= feed.position <= 5.5, feed.position
    finally:
        feed.stop()
        feed.join(10)


@pytest.mark.parametrize("look", ["waveform", "sine", "ring", "terrain"])
def test_a_songs_picture_has_the_look_of_the_hosts_visualizer(tmp_path, look, monkeypatch):
    monkeypatch.setattr(live, "PAINT", False)
    # the host picked another visualizer: the room's picture is drawn that way (each look is its own filter graph,
    # and a graph mpv refuses gives no picture at all), and picking another one while on air is a new run
    song = make_song(tmp_path / "song.flac")
    cover = tmp_path / "cover.png"
    img = np.zeros((300, 300, 3), np.uint8)
    img[:, :] = (230, 30, 30)
    av.VideoFrame.from_ndarray(img, format="rgb24").to_image().save(cover)
    got = []
    feed = live.Feed(str(song), lambda k, p: got.append((time.monotonic(), p)) if k == "video" else None,
                     cover=str(cover), tracks={"viz": look}).start()
    try:
        end = time.monotonic() + 15
        while len(got) < 20 and time.monotonic() < end:
            time.sleep(0.02)
        assert len(got) >= 20, feed.error
        pic = _pictures(got[:20])[-1]
        assert (pic.width, pic.height) == live.MUSIC_SIZE
        y = 360 if look == "ring" else 250            # ring: the cover is a circle in the very middle
        r, g, b = pic.to_ndarray(format="rgb24")[y, 640].astype(int)
        assert r > 150 and g < 90 and b < 90, (r, g, b)
        assert not feed.retrack({"viz": look})
        assert feed.retrack({"viz": "spectrum"})
        assert live.clean_tracks({"viz": "nonsense"})["viz"] == "spectrum"
    finally:
        feed.stop()
        feed.join(10)


@pytest.mark.parametrize("look", ["spectrum", "waveform", "sine", "ring", "terrain"])
def test_a_song_goes_live_drawn_as_the_hosts_visualizer_draws_it(tmp_path, look):
    # the room's picture of a song is the host's visualizer itself (vizpaint.py = MusicVisualizer.qml), drawn 25 times
    # a second and sent with the song's own sound packets as one stream to the encoder (songpic.py)
    song = make_song(tmp_path / "song.flac")
    cover = tmp_path / "cover.png"
    img = np.zeros((300, 300, 3), np.uint8)
    img[:, :] = (230, 30, 30)
    av.VideoFrame.from_ndarray(img, format="rgb24").to_image().save(cover)
    got = {"video": [], "audio": []}
    feed = live.Feed(str(song), lambda k, p: got[k].append((time.monotonic(), p)), cover=str(cover),
                     tracks={"viz": look}).start()
    try:
        end = time.monotonic() + 15
        while not got["video"] and time.monotonic() < end:
            time.sleep(0.02)
        assert got["video"], feed.error
        t0 = got["video"][0][0]
        time.sleep(2.0)
        n = len([1 for when, _p in got["video"] if when - t0 <= 2.0])
        assert 40 <= n <= 60, n                      # 25 pictures a second, at real time
        assert got["audio"] and feed._paint and feed._levels is not None
        assert feed.music and feed.size == live.MUSIC_SIZE and abs(feed.duration - 6) < 0.5
        assert 1.5 <= feed.position <= 3.0
        pic = _pictures(got["video"][:45])[-1].to_ndarray(format="rgb24").astype(int)
        assert pic.shape[:2] == (720, 1280)
        assert pic[8, 8].max() < 40                  # the stage: nearly black in the corner
        assert pic.max() > 150                       # and the sound drawn on it
        r, g, b = pic[378, 640]                      # the heart of the ring: the cover, only there
        assert (r > 120 and g < 90 and b < 110) == (look == "ring"), (r, g, b)
        assert feed._levels.get(1.0) and max(feed._levels.get(1.0)) > 0.2     # the song's levels are there
        feed.seek(4.0)                               # the host jumped: a new run there
        end = time.monotonic() + 10
        while not 3.9 <= feed.position <= 5.5 and time.monotonic() < end:
            time.sleep(0.05)
        assert 3.9 <= feed.position <= 5.5, feed.position
    finally:
        feed.stop()
        feed.join(10)


def test_a_crossfade_reaches_the_room(tmp_path):
    # the host's playlist fades one song into the next (crossfade.py): the room's new feed gets the old song's file
    # and mixes its end under the new song's start, one going down as the other comes up
    old = make_song(tmp_path / "old.flac", hz=440)
    new = make_song(tmp_path / "new.flac", hz=1320)
    got = []
    feed = live.Feed(str(new), lambda k, p: got.append(p) if k == "audio" else None,
                     tail=(str(old), 6.0, 4.0)).start()
    try:
        end = time.monotonic() + 20
        while feed.position < 5.0 and time.monotonic() < end:
            time.sleep(0.05)
        assert feed.position >= 5.0, feed.error
    finally:
        feed.stop()
        feed.join(10)
    dec = av.CodecContext.create("opus", "r")
    rs = av.AudioResampler(format="s16", layout="mono", rate=48000)
    pcm = np.concatenate([r.to_ndarray()[0] for p in got for f in dec.decode(p) for r in rs.resample(f)])
    rate = 48000

    def tone(at, hz):                            # how loud `hz` is in the half second from `at`
        part = pcm[int(at * rate):int((at + 0.5) * rate)].astype(float)
        spec = np.abs(np.fft.rfft(part * np.hanning(len(part))))
        return spec[int(hz * len(part) / rate) - 3:int(hz * len(part) / rate) + 4].max()
    old0, old2, old45 = tone(0.2, 440), tone(2.0, 440), tone(4.4, 440)
    new0, new2, new45 = tone(0.2, 1320), tone(2.0, 1320), tone(4.4, 1320)
    assert old0 > 4 * new0, (old0, new0)         # it begins as the old song
    assert old0 > old2 > 6 * old45, (old0, old2, old45)      # which goes down and is gone after the 4 seconds
    assert new45 > new2 > 2 * new0 and new45 > 6 * old45, (new0, new2, new45)   # while the new one comes up
