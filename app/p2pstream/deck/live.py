"""Live room (TMSP Deck phase 2): one video, every phone at the same moment, over WebRTC.

The PC reads the video once (PyAV, from the Streamer's own localhost URL, so pieces are rushed as for the player) and
encodes it once (h264_nvenc, else libx264; Opus for the sound). Every phone's sender gets the same packets: aiortc's
`RTCRtpSender` packs an `av.Packet` it is handed instead of encoding a frame (`pack()`), so ten phones cost one encode.

The room's clock is the wall clock: packets are stamped with the time they go out, not the file's time, so a pause,
a seek or a new phone never makes timestamps jump back (receivers' jitter buffers and lip sync follow RTCP SR, which
aiortc derives from these stamps). Seats (4) connect straight to the PC; the broadcast for a bigger audience (WHIP to
the relay's media server) is later and needs the server.
"""
from __future__ import annotations

import fractions
import logging
import threading
import time
from typing import Callable

import av

log = logging.getLogger("p2pstream.deck.live")

SEATS = 4
VIDEO_TB = fractions.Fraction(1, 90000)
AUDIO_RATE = 48000
AUDIO_TB = fractions.Fraction(1, AUDIO_RATE)
MAX_H = 720            # one ladder for the room: 720p is clear on a phone and fits a TURN path
VIDEO_KBPS = 3500
AUDIO_KBPS = 128
GOP_S = 2              # a phone that joins (or lost a packet) waits at most this for a picture without a PLI
MAX_FPS = 30


def even(n: float) -> int:
    return max(2, int(n) // 2 * 2)


def out_size(w: int, h: int, max_h: int = MAX_H) -> tuple[int, int]:
    """The room's picture size: the video's, scaled down to max_h tall, both sides even (H.264 4:2:0)."""
    if h <= max_h:
        return even(w), even(h)
    return even(w * max_h / h), even(max_h)


def video_encoder(w: int, h: int, fps: int) -> av.CodecContext:
    """h264_nvenc on an NVIDIA card, else libx264. Constrained baseline (every phone decodes it in hardware), no
    B-frames, a keyframe every GOP_S and on request (forced-idr), SPS/PPS before each keyframe for late joiners."""
    last = None
    for name, opts in (("h264_nvenc", {"preset": "p4", "tune": "ll", "rc": "cbr", "zerolatency": "1", "forced-idr": "1",
                                        "profile": "baseline", "repeat-headers": "1"}),
                       ("libx264", {"preset": "veryfast", "tune": "zerolatency", "profile": "baseline",
                                    "x264-params": "repeat-headers=1:scenecut=0"})):
        try:
            c = av.CodecContext.create(name, "w")
            c.width, c.height, c.pix_fmt = w, h, "yuv420p"
            c.time_base = VIDEO_TB
            c.framerate = fps
            c.bit_rate = VIDEO_KBPS * 1000
            c.gop_size = fps * GOP_S
            c.max_b_frames = 0
            c.options = opts
            c.open()
            return c
        except Exception as e:   # no NVIDIA card / driver: the next one
            last = e
    raise RuntimeError(f"no H.264 encoder: {last}")


def audio_encoder() -> av.CodecContext:
    c = av.CodecContext.create("libopus", "w")
    c.sample_rate = AUDIO_RATE
    c.layout = "stereo"
    c.format = "s16"
    c.time_base = AUDIO_TB
    c.bit_rate = AUDIO_KBPS * 1000
    c.options = {"application": "audio", "frame_duration": "20"}
    c.open()
    return c


class Feed:
    """Reads one video in a worker thread at its own speed and hands encoded packets to `on_packet(kind, packet)`
    (kind "video" | "audio"; called on the worker thread). play / pause / seek are for everyone."""

    def __init__(self, url: str, on_packet: Callable[[str, av.Packet], None], *, start: float = 0.0,
                 on_end: Callable[[], None] = lambda: None, max_h: int = MAX_H):
        self.url = url
        self.on_packet = on_packet
        self.on_end = on_end
        self.max_h = max_h
        self._lock = threading.Condition()
        self._paused = False
        self._seek: float | None = start if start > 0 else None
        self._stop = False
        self._idr = False
        self.position = start      # seconds into the video of the last frame sent
        self.duration = 0.0
        self.size = (0, 0)
        self.encoder = ""
        self.error = ""
        self.ended = False
        self._t0 = time.monotonic()  # the room's clock starts here
        self._thread = threading.Thread(target=self._run, name="live-feed", daemon=True)

    # -- control (any thread) ------------------------------------------------------------------------------------------
    def start(self) -> "Feed":
        self._thread.start()
        return self

    def stop(self) -> None:
        with self._lock:
            self._stop = True
            self._lock.notify_all()

    def join(self, timeout: float | None = None) -> None:
        self._thread.join(timeout)

    def pause(self, paused: bool = True) -> None:
        with self._lock:
            self._paused = paused
            self._lock.notify_all()

    @property
    def paused(self) -> bool:
        return self._paused

    def seek(self, seconds: float) -> None:
        with self._lock:
            self._seek = max(0.0, seconds)
            self._lock.notify_all()

    def keyframe(self) -> None:
        """The next picture is a keyframe (a phone joined, or asked with a PLI)."""
        self._idr = True

    def clock(self) -> float:
        return time.monotonic() - self._t0

    # -- worker ---------------------------------------------------------------------------------------------------------
    def _run(self) -> None:
        try:
            self._play()
        except Exception as e:   # a broken file or a stream that went away: the room shows it
            if not self._stop:
                log.warning("live feed stopped: %s", e)
                self.error = str(e) or type(e).__name__
        finally:
            self.ended = True
            if not self._stop:
                self.on_end()

    def _play(self) -> None:
        box = av.open(self.url, options={"rw_timeout": "30000000"}, timeout=30)
        try:
            vs = next((s for s in box.streams.video if not s.disposition & av.stream.Disposition.attached_pic), None)
            if vs is None:
                raise RuntimeError("no picture in this video")
            aus = box.streams.audio[0] if box.streams.audio else None
            vs.thread_type = "AUTO"
            if box.duration:
                self.duration = box.duration / av.time_base
            rate = vs.average_rate or vs.guessed_rate or 30
            fps = max(1, min(MAX_FPS, round(float(rate))))
            w, h = out_size(vs.codec_context.width, vs.codec_context.height, self.max_h)
            self.size = (w, h)
            venc = video_encoder(w, h, fps)
            self.encoder = venc.name
            aenc = audio_encoder() if aus is not None else None
            resampler = av.AudioResampler(format="s16", layout="stereo", rate=AUDIO_RATE, frame_size=960) if aus else None
            step = 1.0 / fps

            # media time t (seconds into the video) goes out at room time base_out + (t - base_media)
            base_media = base_out = None
            next_video = -1.0          # media time of the next frame to keep (drops to the room's fps)
            last_vpts = -1
            apts = None                # audio samples sent, on the room's clock
            skip_until = -1.0          # after a seek: frames decoded from the keyframe before it are not shown

            streams = [s for s in (vs, aus) if s is not None]
            packets = box.demux(*streams)
            while True:
                with self._lock:
                    if self._stop:
                        return
                    seek = self._seek
                    self._seek = None
                if seek is not None:
                    box.seek(int(seek / vs.time_base), stream=vs, backward=True, any_frame=False)
                    packets = box.demux(*streams)
                    for s in streams:
                        s.codec_context.flush_buffers()
                    base_media = None
                    next_video = seek
                    skip_until = seek - 0.05
                    self._idr = True
                    if resampler:
                        resampler = av.AudioResampler(format="s16", layout="stereo", rate=AUDIO_RATE, frame_size=960)
                    apts = None
                try:
                    packet = next(packets)
                except StopIteration:
                    return
                if packet.dts is None:     # the demuxer's flush packet at the end
                    continue
                for frame in packet.decode():
                    if frame.time is None:
                        continue
                    t = float(frame.time)
                    if t < skip_until:
                        continue            # decoded from the keyframe before the seek point
                    if not self._wait(t, base_media, base_out):
                        return
                    if self._seek is not None:
                        break
                    if base_media is None or self._resumed:
                        self._resumed = False
                        base_media, base_out = t, self.clock()
                    out = base_out + (t - base_media)
                    if isinstance(frame, av.VideoFrame):
                        if t + 1e-6 < next_video:
                            continue
                        next_video = max(next_video + step, t + step / 2) if next_video >= 0 else t + step
                        pic = frame.reformat(width=w, height=h, format="yuv420p")
                        vpts = max(last_vpts + 1, int(out * 90000))
                        last_vpts = vpts
                        pic.pts, pic.time_base = vpts, VIDEO_TB
                        if self._idr:
                            self._idr = False
                            pic.pict_type = av.video.frame.PictureType.I
                        for p in venc.encode(pic):
                            self.on_packet("video", p)
                        self.position = t
                    elif aenc is not None:
                        for chunk in resampler.resample(frame):
                            if apts is None:
                                apts = int(out * AUDIO_RATE)
                            chunk.pts, chunk.time_base = apts, AUDIO_TB
                            apts += chunk.samples
                            for p in aenc.encode(chunk):
                                self.on_packet("audio", p)
        finally:
            box.close()

    _resumed = False

    def _wait(self, t: float, base_media: float | None, base_out: float | None) -> bool:
        """Sleep until media time t is due on the room's clock; hold while paused. False = stop."""
        with self._lock:
            while self._paused and not self._stop and self._seek is None:
                self._lock.wait(0.25)
                self._resumed = True   # after a pause the room's clock went on: start a new base
            if self._stop:
                return False
            if self._seek is not None or base_media is None or self._resumed:
                return True
            due = base_out + (t - base_media) - self.clock()
            if due > 0.002:
                self._lock.wait(min(due, 0.5))
                if self._paused or self._seek is not None:
                    return self._wait(t, base_media, base_out)
                due = base_out + (t - base_media) - self.clock()
                if due > 0.002:
                    return self._wait(t, base_media, base_out)
            return not self._stop


# -- handing the packets to every phone ---------------------------------------------------------------------------------
try:
    from aiortc import MediaStreamTrack
    from aiortc.mediastreams import MediaStreamError
except ImportError:            # aiortc is only needed once a room is open (and is in the build)
    MediaStreamTrack = object  # type: ignore[assignment,misc]
    MediaStreamError = Exception  # type: ignore[assignment,misc]

BACKLOG = 90                   # packets a slow phone may fall behind before it skips to the next keyframe


class PacketTrack(MediaStreamTrack):
    """One phone's video or audio: the room's encoded packets, which its RTCRtpSender packs as they are."""

    def __init__(self, kind: str, room: "Fanout"):
        super().__init__()
        self.kind = kind
        self.room = room
        self.queue: "asyncio.Queue" = __import__("asyncio").Queue()
        self.skipping = kind == "video"   # a video starts at a keyframe

    def put(self, p) -> None:      # on the room's loop
        if p is None:
            self.queue.put_nowait(None)
            return
        if self.kind == "video":
            if self.queue.qsize() > BACKLOG:   # this phone can't keep up: drop what waits, go on from a keyframe
                while not self.queue.empty():
                    self.queue.get_nowait()
                self.skipping = True
                self.room.keyframe()
            if self.skipping:
                if not p.is_keyframe:
                    return
                self.skipping = False
        elif self.queue.qsize() > BACKLOG * 3:
            self.queue.get_nowait()
        self.queue.put_nowait(p)

    async def recv(self):
        p = await self.queue.get()
        if p is None:
            self.stop()
            raise MediaStreamError
        return p

    def stop(self) -> None:
        self.room.drop(self)
        super().stop()


class Fanout:
    """The room's packets to every subscribed track, on one asyncio loop (the deck server's)."""

    def __init__(self):
        self.loop = None
        self.feed: Feed | None = None
        self.subs: list[PacketTrack] = []
        self.has_audio = True

    def attach(self, loop, feed: Feed) -> None:
        self.loop, self.feed = loop, feed

    def tracks(self) -> list[PacketTrack]:
        """A new phone's video and audio tracks; it gets a keyframe at once rather than at the next GOP."""
        ts = [PacketTrack("video", self), PacketTrack("audio", self)]
        self.subs += ts
        self.keyframe()
        return ts

    def add_to(self, pc) -> list[PacketTrack]:
        """Adds a phone's two tracks to its RTCPeerConnection, H.264 only (the packets are H.264: VP8 would be chosen
        first otherwise and every frame would fail to decode)."""
        from aiortc import RTCRtpSender
        ts = self.tracks()
        for t in ts:
            tr = pc.addTransceiver(t, direction="sendonly")
            if t.kind == "video":
                tr.setCodecPreferences([c for c in RTCRtpSender.getCapabilities("video").codecs
                                        if c.mimeType in ("video/H264", "video/rtx")])
        return ts

    def keyframe(self) -> None:
        if self.feed is not None:
            self.feed.keyframe()

    def drop(self, t: PacketTrack) -> None:
        if t in self.subs:
            self.subs.remove(t)

    def put(self, kind: str, p) -> None:     # the feed's thread
        if self.loop is not None and not self.loop.is_closed():
            self.loop.call_soon_threadsafe(self._put, kind, p)

    def _put(self, kind: str, p) -> None:
        for t in list(self.subs):
            if t.kind == kind:
                t.put(p)

    def end(self) -> None:                   # the feed's thread: the video ended
        if self.loop is not None and not self.loop.is_closed():
            self.loop.call_soon_threadsafe(lambda: [t.put(None) for t in list(self.subs)])
