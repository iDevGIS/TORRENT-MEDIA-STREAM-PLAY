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
