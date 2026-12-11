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
            log.info("live: %dx%d %d fps on %s, sound %s", w, h, fps, venc.name, "yes" if aus is not None else "no")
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


# -- the room ----------------------------------------------------------------------------------------------------------
import asyncio  # noqa: E402

MAX_DIRECT = SEATS     # phones straight to this PC; a bigger audience needs the broadcast (the relay's media server)
CHAT_KEEP = 30         # messages a phone that joins late is shown
CHAT_MAX = 300         # characters in one message
SETUP = 20.0           # seconds for a phone's WebRTC to come up


class Refused(Exception):
    def __init__(self, code: str):
        super().__init__(code)
        self.code = code


class Seat:
    def __init__(self, device: str, name: str, pc):
        self.device, self.name, self.pc = device, name, pc
        self.since = time.time()
        self.tracks: list[PacketTrack] = []
        self.up = False


class Room:
    """One live room on the deck server's loop. The PC opens, pauses, seeks and ends it; phones join, chat and send
    hearts. `notify()` (any thread) tells every phone and the PC's console what changed."""

    def __init__(self, sessions, ice=lambda: [], on_change=lambda: None):
        self._sessions = sessions        # () -> the deck server's live sessions
        self._ice = ice                  # () -> ICE servers (the relay's TURN, for phones away from home)
        self.on_change = on_change       # () -> None, any thread: the PC's console redraws
        self.loop: asyncio.AbstractEventLoop | None = None
        self.on = False
        self.reset()

    def reset(self) -> None:
        self.name = self.title = self.lid = ""
        self.episode = -1
        self.who = "all"
        self.allowed: set[str] = set()
        self.chat_on = self.hearts_on = True
        self.started = 0.0
        self.seats: dict[str, Seat] = {}
        self.chat: list[dict] = []
        self.hearts = 0
        self.peak = self.messages = self.joined = 0
        self.feed: Feed | None = None
        self.fan: Fanout | None = None
        self._cleanup = lambda: None
        self.error = ""

    # -- the PC ---------------------------------------------------------------------------------------------------------
    async def open(self, url: str, *, name: str, title: str, lid: str, episode: int = -1, who: str = "all",
                   allowed=(), chat: bool = True, hearts: bool = True, start: float = 0.0,
                   cleanup=lambda: None) -> None:
        if self.on:
            await self.close()
        self.reset()
        self.loop = asyncio.get_running_loop()
        self.name, self.title, self.lid, self.episode = name.strip()[:60] or "Live", title, lid, episode
        self.who, self.allowed = ("chosen" if who == "chosen" else "all"), set(allowed)
        self.chat_on, self.hearts_on = chat, hearts
        self._cleanup = cleanup
        self.fan = Fanout()
        self.feed = Feed(url, self.fan.put, start=start, on_end=self._ended)
        self.fan.attach(self.loop, self.feed)
        self.feed.start()
        self.on = True
        self.started = time.time()
        await self.tell()

    def _ended(self) -> None:          # the feed's thread: the video ran out (or broke)
        if self.loop is not None and not self.loop.is_closed():
            self.loop.call_soon_threadsafe(lambda: asyncio.ensure_future(self._after_end()))

    async def _after_end(self) -> None:
        if self.feed is not None:
            self.error = self.feed.error
        await self.tell()

    async def close(self) -> dict:
        """Ends the room for everyone; returns what the end screen shows."""
        if not self.on:
            return {}
        out = self.summary()
        self.on = False
        for seat in list(self.seats.values()):
            await self._drop(seat)
        if self.feed is not None:
            self.feed.stop()
            await asyncio.to_thread(self.feed.join, 5)
        try:
            await asyncio.to_thread(self._cleanup)
        except Exception:
            log.exception("live: cleanup")
        await self.tell()
        self.feed = self.fan = None
        return out

    def pause(self, paused: bool) -> None:
        if self.feed is not None:
            self.feed.pause(paused)
            self._soon()

    def seek(self, seconds: float) -> None:
        if self.feed is not None:
            self.feed.seek(seconds)
            self._soon()

    def _soon(self) -> None:
        if self.loop is not None and not self.loop.is_closed():
            self.loop.call_soon_threadsafe(lambda: asyncio.ensure_future(self.tell()))

    def kick(self, device: str) -> None:
        async def go():
            seat = self.seats.get(device)
            if seat is not None:
                await self._drop(seat)
                await self.tell()
        if self.loop is not None and not self.loop.is_closed():
            asyncio.run_coroutine_threadsafe(go(), self.loop)

    def say(self, text: str) -> None:
        """The host's own message (the PC's console)."""
        if self.loop is not None and not self.loop.is_closed():
            asyncio.run_coroutine_threadsafe(self._chat("", "Host", text), self.loop)

    # -- what everyone sees ----------------------------------------------------------------------------------------------
    def may(self, device: str) -> bool:
        return self.on and (self.who == "all" or device in self.allowed)

    def public(self, device: str) -> dict:
        """The room as one phone sees it ({"on": false} when it is closed or not for this phone)."""
        if not self.may(device):
            return {"on": False}
        f = self.feed
        return {"on": True, "name": self.name, "title": self.title, "id": self.lid, "since": int(self.started),
                "paused": bool(f and f.paused), "pos": round(f.position, 1) if f else 0.0,
                "dur": round(f.duration, 1) if f else 0.0, "ended": bool(f and f.ended),
                "watching": len(self.seats), "seats": MAX_DIRECT, "full": len(self.seats) >= MAX_DIRECT,
                "here": device in self.seats, "people": [{"name": s.name, "you": s.device == device}
                                                         for s in self.seats.values()],
                "chat": self.chat_on, "hearts": self.hearts_on}

    def summary(self) -> dict:
        """The PC's console."""
        f = self.feed
        return {"on": self.on, "name": self.name, "title": self.title, "id": self.lid, "since": self.started,
                "paused": bool(f and f.paused), "pos": f.position if f else 0.0, "dur": f.duration if f else 0.0,
                "ended": bool(f and f.ended), "error": self.error, "size": list(f.size) if f else [0, 0],
                "encoder": f.encoder if f else "",
                "people": [{"device": s.device, "name": s.name, "up": s.up, "since": s.since}
                           for s in self.seats.values()],
                "seats": MAX_DIRECT, "chat": self.chat[-CHAT_KEEP:], "hearts": self.hearts, "peak": self.peak,
                "messages": self.messages, "joined": self.joined, "who": self.who, "allowed": sorted(self.allowed),
                "chatOn": self.chat_on, "heartsOn": self.hearts_on}

    async def tell(self) -> None:
        for s in list(self._sessions()):
            if s.ready and s.device:
                try:
                    await s.event("live", **self.public(s.device))
                except Exception:
                    pass
        self.on_change()

    # -- phones ---------------------------------------------------------------------------------------------------------
    async def run(self, s, action: str, v: dict) -> dict:
        device = s.device or ""
        if action == "live.state":
            return self.public(device)
        if not self.may(device):
            raise Refused("not_found")
        if action == "live.join":
            return await self._join(s)
        if action == "live.answer":
            return await self._answer(device, v.get("sdp"))
        if action == "live.leave":
            seat = self.seats.get(device)
            if seat is not None:
                await self._drop(seat)
                await self.tell()
            return {}
        if action == "live.chat":
            if not self.chat_on:
                raise Refused("off")
            text = v.get("text")
            if not isinstance(text, str) or not text.strip():
                raise Refused("bad_args")
            await self._chat(device, s.book.name_of(device), text)
            return {}
        if action == "live.heart":
            if not self.hearts_on:
                raise Refused("off")
            self.hearts += 1
            for o in list(self._sessions()):
                if o.ready and o.device and self.may(o.device):
                    await o.event("liveHeart")
            self.on_change()
            return {}
        raise Refused("unknown_action")

    async def _chat(self, device: str, who: str, text: str) -> None:
        text = " ".join(text.split())[:CHAT_MAX]
        if not text:
            return
        m = {"who": who or "Phone", "text": text, "at": int(time.time()), "host": device == ""}
        self.chat.append(m)
        del self.chat[:-CHAT_KEEP]
        self.messages += 1
        for o in list(self._sessions()):
            if o.ready and o.device and self.may(o.device):
                await o.event("liveChat", **m, mine=o.device == device)
        self.on_change()

    async def _join(self, s) -> dict:
        device = s.device
        old = self.seats.get(device)
        if old is not None:            # the same phone again (it reconnected): its new connection replaces the old
            await self._drop(old)
        if len(self.seats) >= MAX_DIRECT:
            raise Refused("full")
        if self.fan is None or (self.feed is not None and self.feed.ended):
            raise Refused("ended")
        from aiortc import RTCConfiguration, RTCIceServer, RTCPeerConnection
        servers = [RTCIceServer(urls=i["urls"], username=i.get("username"), credential=i.get("credential"))
                   for i in self._ice()]
        pc = RTCPeerConnection(RTCConfiguration(iceServers=servers) if servers else None)
        seat = Seat(device, s.book.name_of(device) or "Phone", pc)
        self.seats[device] = seat
        seat.tracks = self.fan.add_to(pc)

        @pc.on("connectionstatechange")
        async def on_state():
            if pc.connectionState == "connected" and not seat.up:
                seat.up = True
                self.fan.keyframe()
                await self.tell()
            elif pc.connectionState in ("failed", "closed") and self.seats.get(device) is seat:
                await self._drop(seat)
                await self.tell()

        try:
            await pc.setLocalDescription(await pc.createOffer())   # aiortc gathers every candidate first
        except Exception:
            await self._drop(seat)
            raise Refused("failed")
        self.joined += 1
        self.peak = max(self.peak, len(self.seats))
        asyncio.ensure_future(self._deadline(seat))
        await self.tell()
        return {"sdp": pc.localDescription.sdp, "room": self.public(device)}

    async def _answer(self, device: str, sdp) -> dict:
        from aiortc import RTCSessionDescription
        seat = self.seats.get(device)
        if seat is None:
            raise Refused("not_found")
        if not isinstance(sdp, str) or not sdp.startswith("v=0") or len(sdp) > 64_000:
            raise Refused("bad_args")
        try:
            await seat.pc.setRemoteDescription(RTCSessionDescription(sdp=sdp, type="answer"))
        except Exception:
            await self._drop(seat)
            raise Refused("failed")
        return {}

    async def _deadline(self, seat: Seat) -> None:
        await asyncio.sleep(SETUP)
        if not seat.up and self.seats.get(seat.device) is seat:
            await self._drop(seat)
            await self.tell()

    async def _drop(self, seat: Seat) -> None:
        if self.seats.get(seat.device) is seat:
            del self.seats[seat.device]
        for t in seat.tracks:
            t.stop()
        try:
            await seat.pc.close()
        except Exception:
            pass

    def phone_gone(self, device: str) -> None:
        self.kick(device)
