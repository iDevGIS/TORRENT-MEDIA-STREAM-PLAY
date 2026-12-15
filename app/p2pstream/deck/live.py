"""Live room (TMSP Deck phase 2): the host watches a video as usual and phones join it like a live stream, over WebRTC.

The host's player leads (PlayerPage calls `deck.liveFollow` / `deck.liveTracks`): the room pauses, seeks and changes
its sound track and subtitle with it. The picture and sound phones get are made by a second libmpv in encoding mode,
as for HLS (deck/hls.py): it reads the Streamer's own localhost URL (pieces are rushed as for the player), plays the
host's sound track, burns the host's subtitle in with the host's subtitle style, tone-maps HDR, and encodes once
(h264_nvenc, else libx264; Opus) into MPEG-TS over a loopback TCP connection. `Feed` reads that at real time (mpv
waits while it is not read) and every phone's sender gets the same packets: aiortc's `RTCRtpSender` packs an
`av.Packet` it is handed instead of encoding a frame (`pack()`), so ten phones cost one encode.

The room's clock is the wall clock: packets are stamped with the time they go out, not the file's time, so a pause,
a seek or a new phone never makes timestamps jump back (receivers' jitter buffers and lip sync follow RTCP SR, which
aiortc derives from these stamps). Seats (4) connect straight to the PC; the broadcast for a bigger audience (WHIP to
the relay's media server) is later and needs the server.
"""
from __future__ import annotations

import base64
import binascii
import collections
import fractions
import hashlib
import logging
import os
import socket
import threading
import time
from typing import Callable

import av

from .. import subtitles

log = logging.getLogger("p2pstream.deck.live")

SEATS = 4
VIDEO_TB = fractions.Fraction(1, 90000)
AUDIO_RATE = 48000
AUDIO_TB = fractions.Fraction(1, AUDIO_RATE)
MAX_H = 720            # one ladder for the room: 720p is clear on a phone and fits a TURN path
VIDEO_KBPS = 3500
AUDIO_KBPS = 128
MAX_FPS = 30
MUSIC_SIZE = (1280, 720)   # a song has no picture: the room draws one (its cover and the sound's bars, music_graph)
MUSIC_FPS = 25
MUSIC_KBPS = 900           # that picture hardly moves
MUSIC_PAINT_KBPS = 1800    # the host's visualizer drawn for the room (songpic.py): thin lines that move all over
PAINT = True               # False: the picture made by ffmpeg filters (music_graph), which is also what is left when
#                            the drawing can't start
# Keeping the room on the host's second: the phones show a picture ~LEAD after the PC sends it (network, jitter
# buffer), so the room runs LEAD ahead of the player. Ahead by more than AHEAD_SLACK, it slows down a little
# (SLEW: each picture comes that much later) until it is back: the player's clock runs ~0.7 % slower than the room's
# (its sound card), and holding still for the whole gap froze the phones for 0.3 s every 40 s. Behind by more than BEHIND_SLACK (or far ahead), it starts a run where the player will be
# once the run is up (Feed.startup, measured). While a run starts (`settling`) it is left alone: asking again each
# second restarted it forever and the room never caught up.
LEAD = 0.3
AHEAD_SLACK = 0.08
SLEW = 0.004        # seconds added per picture while the room is ahead: 10 % slower at 25 fps, never a freeze
BEHIND_SLACK = 0.5
HOLD_MAX = 3.0
STATS = bool(os.environ.get("P2PSTREAM_LIVE_STATS"))   # dev: log the pictures sent every 5 s and the longest gap
RUN_SETUP = 30.0       # seconds a new run may take to send its first packet (the head over the network, the probe)
DRAIN_QUIET = 30.0     # seconds a stopped run may be silent before its connection is dropped (see _drain)


def even(n: float) -> int:
    return max(2, int(n) // 2 * 2)


def out_size(w: int, h: int, max_h: int = MAX_H) -> tuple[int, int]:
    """The room's picture size: the video's, scaled down to max_h tall, both sides even (H.264 4:2:0)."""
    if h <= max_h:
        return even(w), even(h)
    return even(w * max_h / h), even(max_h)


def clean_tracks(t: dict | None) -> dict:
    """What the host plays: {"aid": sound track id (0 = mpv's choice), "sid": subtitle id (0 = none), "file": an
    external subtitle's path (it then gets the id after the file's own subtitles: "subs" of them), "style": the
    host's subtitle style (subtitles.py), "viz": the look of the host's music visualizer (a song's picture follows it)}."""
    t = dict(t or {})
    return {"aid": int(t.get("aid") or 0), "sid": int(t.get("sid") or 0), "file": str(t.get("file") or ""),
            "subs": int(t.get("subs") or 0), "image": bool(t.get("image")),
            "style": subtitles.clean(dict(t.get("style") or {})),
            "viz": t.get("viz") if t.get("viz") in VIZ else "spectrum"}


def text_subs(t: dict) -> bool:
    """A text subtitle (SRT, ASS, WebVTT...) goes to the phones as text, each drawn in its own style (a phone's
    screen is small: the host's size is unreadable there); a picture subtitle (PGS, VobSub) is burned in."""
    return bool(t["sid"] or t["file"]) and not t["image"]


def burned_subs(t: dict) -> bool:
    """A picture subtitle (PGS, VobSub) is on: it is drawn into the room's picture, so a phone can't restyle or hide it."""
    return bool(t["sid"] or t["file"]) and bool(t["image"])


VIZ = ("spectrum", "waveform", "sine", "ring", "terrain")     # MusicVisualizer.modes


def _ramp(ch, t):
    """One colour channel of the host's ramp along t (0..1), as a geq expression."""
    stops = [(0, (139, 92, 255)), (0.34, (91, 140, 255)), (0.68, (34, 211, 238)), (1, (61, 220, 132))]
    e = str(stops[-1][1][ch])
    for (t0, c0), (t1, c1) in reversed(list(zip(stops, stops[1:]))):
        e = f"if(lt({t},{t1}),{c0[ch]}+({c1[ch] - c0[ch]})*({t}-{t0})/{t1 - t0},{e})"
    return e


def _tint(src, out, w, h, fade=False):
    """`src` (a white shape, its alpha the shape) in the host's colours, low to high from the left -> `out`.
    The colours are worked out once (one frame, repeated). fade: faint towards the foot and the two ends."""
    once = "trim=end_frame=1,loop=-1:1"
    mask = f"[{src}]alphaextract[{out}m]"
    if fade:
        mask = (f"[{src}]alphaextract[{out}a];color=c=black:s={w}x{h}:r={MUSIC_FPS},format=gray,"
                f"geq=lum='255*clip(1.75-1.35*Y/H,0.3,1)*clip(min(X,W-X)/80,0,1)',{once}[{out}f];"
                f"[{out}a][{out}f]blend=all_mode=multiply:shortest=1[{out}m]")
    return (f"color=c=black:s={w}x{h}:r={MUSIC_FPS},format=gbrp,geq=r='{_ramp(0, 'X/W')}':g='{_ramp(1, 'X/W')}':"
            f"b='{_ramp(2, 'X/W')}',{once},format=rgba[{out}g];"
            f"{mask};[{out}g][{out}m]alphamerge=shortest=1[{out}]")


def music_graph(aid: int, cover: bool, mode: str = "spectrum") -> str:
    """mpv's lavfi-complex for a song: the picture the room sends is made here, so every phone and browser shows it
    as it shows a video. The cover (vid1: the file's own picture, or the cover file given to mpv) soft behind, and
    whole in the middle with round corners and a shadow; under it the sound, **in the look the host's own
    visualizer has** (`mode`, MusicVisualizer's ids) and in its colours: bars (spectrum), the wave itself
    (waveform), its low notes as one smooth line (sine), a ridge that leaves a fading trail (terrain); ring puts
    the cover in a circle and the bars around it (the strip of bars bent round by `remap`, whose two maps are
    worked out once). They are ffmpeg's drawings, like the host's, not the same. The sound's drawing leads: it ends
    with the song, and the cover's one frame is repeated under it (overlay's own way with a stream that ended)."""
    w, h = MUSIC_SIZE
    fps = MUSIC_FPS
    head = f"[aid{aid}]asplit[ao][a];color=c=0x0A0C16:s={w}x{h}:r={fps}[base]"
    loud = "aformat=channel_layouts=mono,highshelf=f=700:g=12,volume=10dB"
    ring = mode == "ring"
    if ring:
        n, bw, bh, side, r0, r1 = 40, 8, 150, 700, 168, 346
        sw = n * bw
        fig = (f"[a]{loud},showfreqs=s={n + 8}x{bh}:rate={fps}:mode=bar:fscale=log:ascale=cbrt:win_size=2048:"
               f"averaging=2:colors=white,crop={n}:{bh}:0:0,scale={sw}:{bh}:flags=neighbor,format=rgba,"
               f"drawgrid=w={bw}:h=ih*2:x=0:y=ih:t=4:c=black@0:replace=1[f0];"
               + _tint("f0", "f1", sw, bh) +
               # low at the top, going round both ways: the strip and its mirror, one clear row above (what lies
               # outside the ring reads that row)
               f";[f1]split[f2][f3];[f3]hflip[f4];[f2][f4]hstack,pad=iw:ih+1:0:1:color=black@0,format=gbrap[strip];"
               f"color=c=black:s={side}x{side}:r={fps},format=gray16le,split[m1][m2];"
               f"[m1]geq=lum='mod(atan2(X-{side / 2},{side / 2}-Y)/(2*PI)+1,1)*{2 * sw - 1}',trim=end_frame=1,loop=-1:1[xm];"
               f"[m2]geq=lum='between(hypot(X-{side / 2},Y-{side / 2}),{r0},{r1})*(1+max(0,{bh - 1}-(hypot(X-{side / 2},Y-{side / 2})-{r0})/{r1 - r0}*{bh - 1}*0.62))',"
               f"trim=end_frame=1,loop=-1:1[ym];[strip][xm][ym]remap[fig]")
        fx, fy = (w - side) // 2, (h - side) // 2
    elif mode in ("waveform", "sine"):
        fw, fh = 1040, 170
        pre = "aformat=channel_layouts=mono,lowpass=f=160,lowpass=f=160,volume=8dB,alimiter=limit=0.9" if mode == "sine" else "aformat=channel_layouts=mono,volume=3dB"
        draw = "mode=p2p:draw=full" if mode == "sine" else "mode=cline:draw=full"
        thick = ",format=gbrap,dilation,dilation,format=rgba" if mode == "sine" else ""
        fig = (f"[a]{pre},showwaves=s={fw}x{fh}:rate={fps}:{draw}:colors=white,format=rgba{thick}[f0];"
               + _tint("f0", "fig", fw, fh))
        fx, fy = (w - fw) // 2, 500
    elif mode == "terrain":
        # the bars made wide and smooth are a ridge; what it was a moment ago stays behind it, fading
        fw, fh, n = 1040, 170, 40
        fig = (f"[a]{loud},showfreqs=s={n + 8}x{fh}:rate={fps}:mode=bar:fscale=log:ascale=cbrt:win_size=2048:"
               f"averaging=2:colors=white,crop={n}:{fh}:0:0,format=rgba,scale={fw}:{fh}:flags=neighbor,format=gbrap,gblur=sigma=12:sigmaV=1.5,"
               f"lagfun=decay=0.94,format=rgba[f0];" + _tint("f0", "fig", fw, fh, fade=True))
        fx, fy = (w - fw) // 2, 500
    else:
        n, bw, gap, bh, mirror = 40, 25, 9, 110, 40
        fig = (f"[a]{loud},showfreqs=s={n + 8}x{bh}:rate={fps}:mode=bar:fscale=log:ascale=cbrt:win_size=2048:"
               f"averaging=2:colors=white,crop={n}:{bh}:0:0,scale={n * bw}:{bh}:flags=neighbor,format=rgba,"
               f"drawgrid=w={bw}:h=ih*2:x=0:y=ih:t={gap}:c=black@0:replace=1[f0];" + _tint("f0", "b0", n * bw, bh) +
               f";[b0]split[b1][b2];[b2]vflip,crop={n * bw}:{mirror}:0:0,colorchannelmixer=aa=0.2[b3];[b1][b3]vstack[fig]")
        fx, fy = (w - n * bw + gap) // 2, 505
    if not cover:
        if not ring:
            fy -= 175
        return f"{head};{fig};[base][fig]overlay={fx}:{fy}:shortest=1,format=yuv420p[vo]"
    side_c, r = (2 * 158, 158) if ring else (400, 28)
    cy = (h - side_c) // 2 if ring else 60
    corner = (f"geq=r='r(X,Y)':g='g(X,Y)':b='b(X,Y)':a='255*clip({r}+0.5-hypot(max(abs(X-W/2)-(W/2-{r}),0),"
              f"max(abs(Y-H/2)-(H/2-{r}),0)),0,1)'")
    fit = "increase,crop={0}:{0}".format(side_c) if ring else "decrease"
    return (f"{head};{fig};[vid1]split[c1][c2];"
            f"[c1]scale={w}:{h}:force_original_aspect_ratio=increase,crop={w}:{h},scale=160:90,gblur=sigma=9,"
            f"scale={w}:{h}:flags=bicubic,eq=brightness=-0.22:saturation=1.25,vignette=angle=PI/3.2[bg];"
            f"[c2]scale={side_c}:{side_c}:force_original_aspect_ratio={fit},format=rgba,{corner},split[cov][s1];"
            f"[s1]colorchannelmixer=rr=0:gg=0:bb=0:aa=0.75,pad=iw+120:ih+120:60:60:color=black@0,gblur=sigma=22[shade];"
            f"[base][bg]overlay[x1];[x1][shade]overlay=(W-w)/2:{cy}+({side_c}+120-h)/2-60+16[x2];"
            f"[x2][cov]overlay=(W-w)/2:{cy}+({side_c}-h)/2[x3];"
            f"[x3][fig]overlay={fx}:{fy}:shortest=1,format=yuv420p[vo]")


def encode_options(encoder: str, fps: int, kbps: int = VIDEO_KBPS) -> str:
    """Every phone decodes it in hardware: constrained baseline, no B-frames, a keyframe each second (a phone that
    joins waits at most that: an encode run by mpv can't be asked for one), constant bit rate for the TURN path."""
    bps = kbps * 1000
    common = f"b={bps},maxrate={bps},bufsize={bps},g={fps},bf=0,profile=baseline"
    if encoder == "h264_nvenc":
        return f"preset=p4,tune=ll,rc=cbr,zerolatency=1,forced-idr=1,no-scenecut=1,{common}"
    return f"preset=veryfast,tune=zerolatency,{common},keyint_min={fps},sc_threshold=0"


class Feed:
    """The live stream of one video, on a worker thread: hands encoded packets to `on_packet(kind, packet)` (kind
    "video" | "audio"; called on the worker thread) at real time. pause / seek / retrack follow the host's player:
    a seek or other tracks start a new encode run there."""

    def __init__(self, url: str, on_packet: Callable[[str, av.Packet], None], *, start: float = 0.0,
                 on_end: Callable[[], None] = lambda: None, max_h: int = MAX_H, tracks: dict | None = None,
                 t0: float | None = None, on_sub: Callable[[str], None] = lambda text: None, cover: str = "",
                 tail: tuple | None = None):
        self.url = url
        self.tail = tail             # (file, its length, seconds): the song before, faded out under this one's start
        self._fade_from: float | None = None    # where in this song that fade began (later runs go on along it)
        self.cover = cover           # a song's cover file, for one that has no picture of its own
        self._art = cover            # the same, kept for the drawn picture (songpic.py)
        self._levels = None          # songpic.LiveBands: the song's levels, for the whole feed
        self._paint = PAINT
        self.music = False           # no picture in the file: the room draws one (music_graph)
        self.on_packet = on_packet
        self.on_end = on_end
        self.on_sub = on_sub         # (text) on the room's clock: a text subtitle line shows ("" = it went)
        self._cues: list = []        # (media time, text) not yet due, in time order (the encoder runs ahead)
        self._said = ""              # the line last handed on
        self.max_h = max_h
        self.tracks = clean_tracks(tracks)
        self._lock = threading.Condition()
        self._paused = False
        self._seek: float | None = None
        self._start = max(0.0, start)
        self._stop = False
        self.position = self._start  # seconds into the video of the last picture sent
        self.duration = 0.0
        self.size = (0, 0)
        self.encoder = ""
        self.error = ""
        self.ended = False
        self.sent_n = 0              # pictures sent, and the longest wait between two (P2PSTREAM_LIVE_STATS)
        self.gap_max = 0.0
        self._sent_at = 0.0
        self._stat_at, self._stat_n = time.monotonic(), 0
        self._t0 = time.monotonic() if t0 is None else t0   # the room's clock starts here (a new episode keeps it)
        self._resumed = False
        self.startup = 1.0           # seconds from asking a run to its first picture (measured, smoothed)
        self._settle_from: float | None = 0.0   # the clock when a run was asked; None once its first picture went
        self._shift = 0.0            # seconds to add to the room's clock base
        self._owed = 0.0             # hold(): seconds still to add, SLEW per picture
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
            self._settle_from = self.clock()
            self._owed = 0.0
            self._lock.notify_all()

    @property
    def settling(self) -> bool:
        """A run is starting (a seek, other tracks, the first one): its position is the old one until it sends."""
        return self._seek is not None or self._settle_from is not None

    def hold(self, seconds: float) -> None:
        """The room is `seconds` ahead of the host: slow down until it is back (cheaper than a new run, and no
        freeze). It replaces what is still owed: `seconds` is measured afresh each time."""
        with self._lock:
            self._owed = max(0.0, seconds)

    def retrack(self, tracks: dict | None) -> bool:
        """The host picked another sound track or subtitle (or restyled it): a new run from here. False: the same."""
        t = clean_tracks(tracks)
        with self._lock:
            if self.music and not t["aid"] and self.tracks["aid"] in (0, 1):
                t["aid"] = self.tracks["aid"]      # a song's one sound track, named or not: not a reason to start again
            elif self.music and t["aid"] == 1 and not self.tracks["aid"]:
                self.tracks["aid"] = 1
            same = {k: v for k, v in t.items() if k != "style"} == {k: v for k, v in self.tracks.items() if k != "style"}
            if same and (text_subs(t) or t["style"] == self.tracks["style"]):
                self.tracks = t        # a text subtitle's style is each phone's own: no new run for it
                return False
            self.tracks = t
            self._seek = self.position + self.startup
            self._settle_from = self.clock()
            self._lock.notify_all()
        return True

    def keyframe(self) -> None:
        """A phone joined or asked (PLI): the encode makes one each second anyway."""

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
            if self._levels is not None:
                self._levels.stop()
            if not self._stop:
                self.on_end()

    def _play(self) -> None:
        from . import hls
        info = hls.probe(self.url)
        if not info or not (info["video"] or info["audio"]):
            raise RuntimeError("nothing to play in this file")
        self.duration = info["duration"]
        self.music = not info["video"]
        if self.music:
            fps, self.size = fractions.Fraction(MUSIC_FPS), MUSIC_SIZE
            if info.get("cover") or not os.path.isfile(self.cover):
                self.cover = ""      # its own picture is vid1 already (or there is none at all)
            info = dict(info, width=self.size[0], height=self.size[1], hdr=False, cover=bool(info.get("cover") or self.cover))
        else:
            fps = hls.frame_rate(info["fps"])
            if fps > MAX_FPS:
                fps = fps / 2 if fps / 2 >= 23 else fractions.Fraction(MAX_FPS)
            self.size = out_size(info["width"], info["height"], self.max_h)
        self.encoder = hls.encoder()
        log.info("live: %dx%d -> %dx%d %.3g fps on %s, sound %s%s", info["width"], info["height"], *self.size,
                 float(fps), self.encoder, "yes" if info["audio"] else "no", ", HDR" if info["hdr"] else "")
        at, placebo = self._start, True
        while True:
            why = self._one_run(info, fps, at, placebo)
            if why == "placebo":           # libplacebo couldn't start (no Vulkan): zscale + tonemap
                placebo = False
                continue
            if why != "seek":
                return
            with self._lock:
                at, self._seek = self._seek if self._seek is not None else self.position, None

    def _one_run(self, info: dict, fps: fractions.Fraction, at: float, placebo: bool) -> str:
        """One encode from `at` on. Returns "seek" (a seek or other tracks), "end", "stop" or "placebo"."""
        from . import hls
        mpv = hls._mpv()
        tracks = self.tracks
        srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        srv.bind(("127.0.0.1", 0))
        srv.listen(1)
        srv.settimeout(RUN_SETUP)
        port = srv.getsockname()[1]
        failed = threading.Event()
        w, h = self.size
        o = dict(o=f"tcp://127.0.0.1:{port}", of="mpegts", vo="lavc", ao="lavc",
                 ovc=self.encoder, ovcopts=encode_options(self.encoder, max(1, round(float(fps)))),
                 vf=hls.video_filter(w, h, fps, info["hdr"], placebo),
                 oac="libopus", oacopts=f"b={AUDIO_KBPS * 1000}", audio_samplerate=AUDIO_RATE, audio_channels="stereo",
                 start=f"{at:.3f}", hr_seek="yes", hwdec="no", network_timeout=600, demuxer_max_bytes="64MiB",
                 aid=str(tracks["aid"]) if tracks["aid"] else "auto", ytdl=False, load_scripts=False, terminal=False)
        # the host's subtitle: a text one is hidden from the picture and its lines go out as text (on_sub); a picture
        # one is burned in, as the host's player draws it (its style)
        text = text_subs(tracks)
        with self._lock:
            self._cues = []    # a new run: the last one's lines are not due any more
        if self._said:
            self._said = ""
            self.on_sub("")
        if tracks["file"]:
            o.update(sub_files=[tracks["file"]], sid=str(tracks["subs"] + 1))
        else:
            o["sid"] = str(tracks["sid"]) if tracks["sid"] else "no"
        if text:
            o["sub_visibility"] = "no"
        elif tracks["sid"] or tracks["file"]:
            o.update({k.replace("-", "_"): v for k, v in subtitles.mpv_options(tracks["style"]).items()})
        if not info["audio"]:
            o["audio"] = "no"
        url, song = self.url, None
        if self.music and self._paint:
            # the host's visualizer, drawn here and sent with the song as one stream the encoder reads like a video
            from . import songpic
            try:
                if self._levels is None:
                    self._levels = songpic.LiveBands(self.url, tracks["aid"])
                fade = None
                if self.tail is not None and at < self.tail[2] - 1 and os.path.isfile(self.tail[0]):
                    if self._fade_from is None:
                        self._fade_from = at
                        log.info("live: crossfade, %.0f s from %.1f", self.tail[2] - at, at)
                    fade = (*self.tail, self._fade_from)
                song = songpic.SongStream(self.url, at, self.duration, tracks["viz"], self._art, self._levels,
                                          tracks["aid"], fade=fade)
                at, url = song.start, f"tcp://127.0.0.1:{song.port}"
                for k in ("start", "hr_seek", "aid", "sub_visibility", "sub_files"):
                    o.pop(k, None)
                o.update(sid="no", vf=hls.video_filter(w, h, fps, False),
                         ovcopts=encode_options(self.encoder, MUSIC_FPS, MUSIC_PAINT_KBPS))
                text = False
            except Exception as e:  # noqa: BLE001 - PySide or the file said no: the filters' picture instead
                log.warning("live: the song's picture can't be drawn (%s): the plain one instead", e)
                self._paint, song = False, None
        if self.music and song is None:
            # the picture comes from the sound: lavfi-complex names its own tracks, so no vf, aid or subtitles
            for k in ("vf", "aid", "sub_visibility", "sub_files"):
                o.pop(k, None)
            o.update(sid="no", ovcopts=encode_options(self.encoder, MUSIC_FPS, MUSIC_KBPS),
                     lavfi_complex=music_graph(tracks["aid"] or 1, info["cover"], tracks["viz"]))
            if self.cover:
                o["cover_art_files"] = self.cover
            text = False

        def on_log(lvl, comp, msg):
            if lvl in ("fatal", "error") and ("filter" in comp or "lavfi" in comp or "Creating filter" in msg):
                failed.set()
        p = mpv.MPV(log_handler=on_log, loglevel="error", **o)
        ending = threading.Lock()

        def quit_once(name: str) -> None:
            # once only: two terminate() calls at once (the file's end and the run's end) hung both for good
            if ending.acquire(blocking=False):
                threading.Thread(target=lambda: _quiet(p.terminate), daemon=True, name=name).start()
        # the output is only finished (and the connection closed) when mpv quits: at the file's end, quit
        p.event_callback("end-file")(lambda _e: quit_once("live-run-end"))
        if text:
            def on_text(_name, value):
                if not value:
                    return
                try:
                    start, end = p._get_property("sub-start"), p._get_property("sub-end")
                except Exception:
                    return
                if start is None:
                    return
                with self._lock:
                    self._cues += [(float(start), str(value)), (float(end if end is not None else start + 4), "")]
                    self._cues.sort(key=lambda c: c[0])
            p.observe_property("sub-text", on_text)
        conn = box = None
        try:
            p.play(url)
            try:
                conn, _ = srv.accept()
            except socket.timeout:
                if failed.is_set() and info["hdr"] and placebo:
                    return "placebo"
                raise RuntimeError("the encoder did not start")
            conn.settimeout(None)
            box = av.open(conn.makefile("rb"), format="mpegts")
            return self._send(box, at)
        finally:
            srv.close()
            if song is not None:
                song.stop()
            if box is not None:
                try:
                    box.close()
                except Exception:
                    pass
            if conn is not None:
                # mpv quits only while somebody reads what it still writes: stopped mid-run (a seek, other tracks,
                # End live) with the connection left open it waits in that write for ever, and with it closed it
                # logs "Writing packet failed" and never quits either. Each such run's mpv stayed in memory with
                # its threads. Reading on to the end lets it quit in ~0.03 s
                threading.Thread(target=_drain, args=(conn,), daemon=True, name="live-run-drain").start()
            quit_once("live-run-quit")

    def _subs(self, base_media, base_out, everything: bool = False) -> None:
        """Hands on the subtitle lines that are due on the room's clock."""
        if not self._cues or base_media is None:
            return
        now = self.clock() + 0.02
        while True:
            with self._lock:
                if not self._cues or not (everything or base_out + (self._cues[0][0] - base_media) <= now):
                    return
                _t, text = self._cues.pop(0)
            if text != self._said:
                self._said = text
                self.on_sub(text)

    def _send(self, box, at: float) -> str:
        """Hands the run's packets on at real time. Only the picture is paced: sound comes in runs ahead of it, and
        waits in `held` for its time on the room's clock (waiting on it held the picture back and sent it in bursts)."""
        held: collections.deque = collections.deque()
        first = None                 # the run's first timestamp (its stream time for `at`)
        base_media = base_out = None # media time t goes out at room time base_out + (t - base_media)
        last_vpts = -1
        for pkt in box.demux():
            with self._lock:
                if self._stop:
                    return "stop"
                if self._seek is not None:
                    return "seek"
            if pkt.dts is None or pkt.size == 0:
                continue
            ts = pkt.pts if pkt.pts is not None else pkt.dts
            t = float(ts * pkt.time_base)
            if first is None:
                first = t
            media = at + (t - first)
            video = pkt.stream.type == "video"
            if video:
                if not self._wait(media, base_media, base_out):
                    return "stop"
                with self._lock:
                    if self._seek is not None:
                        return "seek"
            if base_media is None or self._resumed:
                self._resumed = False
                base_media, base_out = media, self.clock()
                held.clear()         # sound timed on the clock before a pause
            if video and self._owed > 0:
                with self._lock:
                    step = min(self._owed, SLEW)
                    self._owed -= step
                    self._shift += step
            if self._shift:
                with self._lock:
                    base_out += self._shift
                    self._shift = 0.0
            out = base_out + (media - base_media)
            if video:
                vpts = max(last_vpts + 1, int(out * 90000))
                last_vpts = vpts
                pkt.pts = pkt.dts = vpts
                pkt.time_base = VIDEO_TB
                self.on_packet("video", pkt)
                self.position = media
                if self._settle_from is not None:
                    took = self.clock() - self._settle_from
                    self._settle_from = None
                    if took < 10:
                        self.startup = 0.6 * self.startup + 0.4 * took
                now = time.monotonic()
                if self._sent_at:
                    self.gap_max = max(self.gap_max, now - self._sent_at)
                self._sent_at = now
                self.sent_n += 1
                if STATS and now - self._stat_at >= 5:
                    log.info("live stats: %d pictures in %.1f s, longest gap %d ms", self.sent_n - self._stat_n,
                             now - self._stat_at, self.gap_max * 1000)
                    self._stat_at, self._stat_n, self.gap_max = now, self.sent_n, 0.0
            elif pkt.stream.type == "audio":
                apts = int(out * AUDIO_RATE)
                pkt.pts = pkt.dts = apts
                pkt.time_base = AUDIO_TB
                held.append((out, pkt))
            self._release(held)
            self._subs(base_media, base_out)
        self._release(held, everything=True)
        self._subs(base_media, base_out, everything=True)
        return "end"

    def _release(self, held, everything: bool = False) -> None:
        """Hands on the sound that is due on the room's clock (all of it at the end of the video)."""
        now = self.clock() + 0.02
        while held and (everything or held[0][0] <= now):
            self.on_packet("audio", held.popleft()[1])

    def _wait(self, t: float, base_media: float | None, base_out: float | None) -> bool:
        """Sleep until media time t is due on the room's clock; hold while paused (mpv waits for us). False = stop."""
        with self._lock:
            while self._paused and not self._stop and self._seek is None:
                self._lock.wait(0.25)
                self._resumed = True   # after a pause the room's clock went on: start a new base
            if self._stop:
                return False
            if self._seek is not None or base_media is None or self._resumed:
                return True
            due = base_out + self._shift + (t - base_media) - self.clock()
            if due > 0.002:
                self._lock.wait(min(due, 0.5))
                if self._paused or self._seek is not None:
                    return self._wait(t, base_media, base_out)
                due = base_out + self._shift + (t - base_media) - self.clock()
                if due > 0.002:
                    return self._wait(t, base_media, base_out)
            return not self._stop


def _drain(conn, quiet: float = DRAIN_QUIET) -> None:
    """Reads a stopped run's connection to its end (mpv closes it as it quits), then closes it."""
    try:
        conn.settimeout(quiet)   # nothing for this long: mpv is gone or stuck some other way; let go
        while conn.recv(1 << 16):
            pass
    except OSError:
        pass
    finally:
        try:
            conn.close()
        except OSError:
            pass


def _quiet(fn) -> None:
    try:
        fn()
    except Exception:
        pass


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
NAME_MAX = 24          # a phone's name in the room
FACE_MAX = 16          # its face: one emoji (a flag or a family is several code points)
COLORS = 8             # its colour: an index into the same 8 colours on the phone (live_screen.dart) and the PC
PIC_MAX = 6 * 1024     # its picture: a small JPEG (base64 in one frame: 11 KB of JSON at most)
PICS_KEEP = 32         # pictures kept for the room (seats, and the chat of phones that left)


def clean_pic(v) -> tuple[str, str] | None:
    """A phone's picture as (key, base64): a JPEG or PNG of at most PIC_MAX bytes, else None. The key (a hash) is
    what seats, chat and hearts carry; the picture itself goes once to each phone that asks (live.pic)."""
    if not isinstance(v, str) or not v or len(v) > PIC_MAX * 4 // 3 + 8:
        return None
    try:
        raw = base64.b64decode(v, validate=True)
    except (ValueError, binascii.Error):
        return None
    if len(raw) > PIC_MAX or not (raw.startswith(b"\xff\xd8\xff") or raw.startswith(b"\x89PNG\r\n\x1a\n")):
        return None
    return hashlib.sha256(raw).hexdigest()[:12], base64.b64encode(raw).decode()


def clean_profile(v: dict) -> dict:
    """What a phone calls itself in the room: {"name", "face" (an emoji or ""), "color" (0..COLORS-1)}. Its picture
    is clean_pic's (Room.run keeps it apart)."""
    name = " ".join("".join(c for c in str(v.get("name") or "") if c.isprintable()).split())[:NAME_MAX]
    face = "".join(c for c in str(v.get("face") or "") if c.isprintable() and not c.isspace())[:FACE_MAX]
    try:
        color = int(v.get("color") or 0) % COLORS
    except (TypeError, ValueError):
        color = 0
    return {"name": name, "face": face, "color": color}
SETUP = 20.0           # seconds for a phone's WebRTC to come up
DROP = 3.0             # seconds a seat's connection gets to close
TELL = 3.0             # seconds a phone gets to take the room's news


class Refused(Exception):
    def __init__(self, code: str):
        super().__init__(code)
        self.code = code


class Seat:
    def __init__(self, device: str, name: str, pc):
        self.device, self.name, self.pc = device, name, pc
        self.face, self.color, self.pic = "", 0, ""
        self.since = time.time()
        self.tracks: list[PacketTrack] = []
        self.up = False

    def set(self, p: dict) -> None:
        self.name, self.face, self.color, self.pic = p["name"], p["face"], p["color"], p.get("pic", "")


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
        self.faces: dict[str, dict] = {}     # device -> clean_profile, as the phone set it (+ "pic": its key)
        self.pics: dict[str, str] = {}       # picture key -> base64 JPEG/PNG (live.pic hands them out)
        self.sub_now = ""                    # the text subtitle line on screen now
        self.last_heart: dict = {}           # the console's overlay floats hearts in their sender's colour
        self.peak = self.messages = self.joined = 0
        self.feed: Feed | None = None
        self.fan: Fanout | None = None
        self._cleanup = lambda: None
        self.error = ""

    # -- the PC ---------------------------------------------------------------------------------------------------------
    async def open(self, url: str, *, name: str, title: str, lid: str, episode: int = -1, who: str = "all",
                   allowed=(), chat: bool = True, hearts: bool = True, start: float = 0.0,
                   cleanup=lambda: None, cover: str = "") -> None:
        if self.on:
            await self.close()
        self.reset()
        self.loop = asyncio.get_running_loop()
        self.name, self.title, self.lid, self.episode = name.strip()[:60] or "Live", title, lid, episode
        self.who, self.allowed = ("chosen" if who == "chosen" else "all"), set(allowed)
        self.chat_on, self.hearts_on = chat, hearts
        self._cleanup = cleanup
        self.fan = Fanout()
        self.feed = Feed(url, self.fan.put, start=start, on_end=self._ended, on_sub=self._sub, cover=cover)
        self.fan.attach(self.loop, self.feed)
        self.feed.start()
        self.on = True
        self.started = time.time()
        await self.tell()

    async def switch(self, url: str, *, title: str, episode: int, start: float = 0.0, cleanup=lambda: None,
                     cover: str = "", tail: tuple | None = None) -> None:
        """Another video for the same room (the host's player went to another episode): the phones stay seated and
        their tracks go on, the new feed keeps the room's clock so packet times never go back."""
        if not self.on:
            await asyncio.to_thread(cleanup)
            return
        old, old_cleanup = self.feed, self._cleanup
        tracks = dict(old.tracks) if old is not None else None
        if tracks is not None:          # the new file's own tracks: the player sends them again once it has them
            tracks.update(aid=0, sid=0, file="", subs=0)
        self.title, self.episode, self.error = title, episode, ""
        self._cleanup = cleanup
        if old is not None and not old.paused:
            # where the player will be when the new feed's first picture goes out (it started 1 s behind each time,
            # and a second run to catch up followed: a gap of a second at every song)
            start += LEAD + old.startup
        self.feed = Feed(url, self.fan.put, start=start, on_end=self._ended, tracks=tracks,
                         t0=old._t0 if old is not None else None, on_sub=self._sub, cover=cover, tail=tail)
        self.fan.attach(self.loop, self.feed)
        if old is not None:
            old.stop()
            await asyncio.to_thread(old.join, 5)
        self.feed.start()
        try:
            await asyncio.to_thread(old_cleanup)
        except Exception:
            log.exception("live: cleanup")
        log.info("live: the room moved to episode %d", episode)
        await self.tell()

    def _sub(self, text: str) -> None:   # the feed's thread: a text subtitle line, on the room's clock
        async def go():
            self.sub_now = text
            for o in list(self._sessions()):
                if o.ready and o.device and o.device in self.seats:
                    try:
                        await o.event("liveSub", text=text)
                    except Exception:
                        pass
        if self.loop is not None and not self.loop.is_closed():
            self.loop.call_soon_threadsafe(lambda: asyncio.ensure_future(go()))

    def profile(self, device: str, book=None) -> dict:
        """A phone as the room shows it: its own name, face and colour, else its paired name."""
        p = dict(self.faces.get(device) or {})
        if not p.get("name"):
            p["name"] = (book.name_of(device) if book is not None else "") or "Phone"
        return {"name": p["name"], "face": p.get("face", ""), "color": p.get("color", 0), "pic": p.get("pic", "")}

    def _set_profile(self, device: str, v: dict) -> None:
        """live.profile / live.join's profile. A "pic" sets the picture ("" takes it away); none keeps the one set."""
        old = self.faces.get(device) or {}
        p = clean_profile(v)
        p["pic"] = old.get("pic", "")
        if "pic" in v:
            got = clean_pic(v["pic"])
            p["pic"] = got[0] if got else ""
            if got:
                self.pics[got[0]] = got[1]
                while len(self.pics) > PICS_KEEP:
                    del self.pics[next(iter(self.pics))]
        self.faces[device] = p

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
        self.on_change()               # the PC's own screens first: nothing below may keep the room "on" there
        seats = list(self.seats.values())
        self.seats.clear()
        try:
            # every step is bounded: a phone that went away without a word (its WebRTC or its socket never
            # answering) left End live waiting for ever, with the room still shown on air
            await asyncio.gather(*(self._drop(seat) for seat in seats), return_exceptions=True)
            if self.feed is not None:
                self.feed.stop()
                await asyncio.to_thread(self.feed.join, 5)
            try:
                await asyncio.wait_for(asyncio.to_thread(self._cleanup), 15)
            except Exception:
                log.exception("live: cleanup")
            await self.tell()
        except Exception:
            log.exception("live: close")
        self.feed = self.fan = None
        log.info("live: ended")
        return out

    def pause(self, paused: bool) -> None:
        if self.feed is not None:
            self.feed.pause(paused)
            self._soon()

    def seek(self, seconds: float) -> None:
        if self.feed is not None:
            self.feed.seek(seconds)
            self._soon()

    def follow(self, position: float, paused: bool) -> None:
        """The host's player leads (like a live stream): the room pauses with it, holds when it is ahead and starts
        a run where the player will be when it is behind (see LEAD). Both run on real time otherwise."""
        f = self.feed
        if f is None or f.ended:
            return
        if paused != f.paused:
            self.pause(paused)
        if paused or f.settling:
            return
        ahead = f.position - (position + LEAD)
        if STATS and time.monotonic() - getattr(self, "_sync_at", 0) >= 5:
            self._sync_at = time.monotonic()
            log.info("live sync: room %+.2f s from the player (+LEAD %.1f), startup %.2f s", ahead, LEAD, f.startup)
        if AHEAD_SLACK < ahead <= HOLD_MAX:
            if STATS:
                log.info("live: room %.2f s ahead of the player, slowing down", ahead)
            f.hold(ahead)
        elif ahead < -BEHIND_SLACK or ahead > HOLD_MAX:
            log.info("live: room %+.2f s from the player, starting again at %.1f", ahead, position + LEAD + f.startup)
            self.seek(position + LEAD + f.startup)

    def retrack(self, tracks: dict) -> None:
        """The host's sound track, subtitle and subtitle style: the room's picture and sound change with them."""
        f = self.feed
        if f is not None and not f.ended and f.retrack(tracks):
            log.info("live: tracks changed (sound %s, subtitle %s)", f.tracks["aid"] or "auto",
                     "file" if f.tracks["file"] else (f.tracks["sid"] or "off"))
            self._soon()       # "subs" / "burned" changed for the phones: their subtitle button follows the host's pick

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
            asyncio.run_coroutine_threadsafe(self._chat("", {"name": "Host", "face": "", "color": 0}, text), self.loop)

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
                "here": device in self.seats,
                "people": [{"name": s.name, "face": s.face, "color": s.color, "pic": s.pic, "you": s.device == device}
                           for s in self.seats.values()],
                "chat": self.chat_on, "hearts": self.hearts_on, "count": self.hearts,
                "subs": bool(f and not f.music and text_subs(f.tracks)),
                "burned": bool(f and not f.music and burned_subs(f.tracks)),
                "sub": self.sub_now, "music": bool(f and f.music)}

    def summary(self) -> dict:
        """The PC's console."""
        f = self.feed
        return {"on": self.on, "name": self.name, "title": self.title, "id": self.lid, "since": self.started,
                "paused": bool(f and f.paused), "pos": f.position if f else 0.0, "dur": f.duration if f else 0.0,
                "ended": bool(f and f.ended), "error": self.error, "size": list(f.size) if f else [0, 0],
                "encoder": f.encoder if f else "",
                "people": [{"device": s.device, "name": s.name, "face": s.face, "color": s.color, "pic": s.pic, "up": s.up,
                            "since": s.since} for s in self.seats.values()],
                "seats": MAX_DIRECT, "chat": self.chat[-CHAT_KEEP:], "hearts": self.hearts, "peak": self.peak,
                "messages": self.messages, "joined": self.joined, "who": self.who, "allowed": sorted(self.allowed),
                "chatOn": self.chat_on, "heartsOn": self.hearts_on, "lastHeart": self.last_heart, "pics": dict(self.pics)}

    async def tell(self) -> None:
        async def one(s):
            try:
                await asyncio.wait_for(s.event("live", **self.public(s.device)), TELL)
            except Exception:           # a dead line: its own connection notices and closes it
                pass
        self.on_change()                # the PC's screens don't wait for the phones
        await asyncio.gather(*(one(s) for s in list(self._sessions()) if s.ready and s.device))

    # -- phones ---------------------------------------------------------------------------------------------------------
    async def run(self, s, action: str, v: dict) -> dict:
        device = s.device or ""
        if action == "live.state":
            return self.public(device)
        if not self.may(device):
            raise Refused("not_found")
        if action == "live.pic":
            pic = self.pics.get(str(v.get("key") or ""))
            if pic is None:
                raise Refused("not_found")
            return {"pic": pic}
        if action == "live.profile":
            self._set_profile(device, v)
            seat = self.seats.get(device)
            if seat is not None:
                seat.set(self.profile(device, s.book))
                await self.tell()
            return {}
        if action == "live.join":
            if isinstance(v.get("profile"), dict):
                self._set_profile(device, v["profile"])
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
            await self._chat(device, self.profile(device, s.book), text)
            return {}
        if action == "live.heart":
            if not self.hearts_on:
                raise Refused("off")
            await self._heart(device, self.profile(device, s.book))
            return {}
        raise Refused("unknown_action")

    async def _heart(self, device: str, who: dict) -> None:
        """A heart: every phone in the room and the PC see it float up, in the colour of whoever sent it."""
        self.hearts += 1
        self.last_heart = {"n": self.hearts, "color": who["color"], "face": who["face"], "pic": who.get("pic", ""),
                           "host": device == ""}
        for o in list(self._sessions()):
            if o.ready and o.device and self.may(o.device):
                try:
                    await o.event("liveHeart", who=who["name"], face=who["face"], color=who["color"], pic=who.get("pic", ""),
                                  host=device == "", mine=o.device == device, count=self.hearts)
                except Exception:
                    pass
        self.on_change()

    def heart(self) -> None:
        """The host's own heart (the PC's overlay)."""
        if self.loop is not None and not self.loop.is_closed() and self.on and self.hearts_on:
            asyncio.run_coroutine_threadsafe(self._heart("", {"name": "Host", "face": "", "color": 0}), self.loop)

    async def _chat(self, device: str, who: dict, text: str) -> None:
        text = " ".join(text.split())[:CHAT_MAX]
        if not text:
            return
        m = {"who": who["name"] or "Phone", "face": who["face"], "color": who["color"], "pic": who.get("pic", ""), "text": text,
             "at": int(time.time()), "host": device == ""}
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
        seat = Seat(device, "", pc)
        seat.set(self.profile(device, s.book))
        self.seats[device] = seat
        seat.tracks = self.fan.add_to(pc)

        @pc.on("connectionstatechange")
        async def on_state():
            if pc.connectionState == "connected" and not seat.up:
                seat.up = True
                log.info("live: a seat is up (%d watching)", sum(1 for x in self.seats.values() if x.up))
                self.fan.keyframe()
                await self.tell()
            elif pc.connectionState in ("failed", "closed") and self.seats.get(device) is seat:
                log.info("live: a seat's connection %s%s", pc.connectionState, "" if seat.up else " before its picture was up")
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
            log.info("live: a seat's picture never came up in %d s (no way through to the phone), dropped", SETUP)
            await self._drop(seat)
            await self.tell()

    async def _drop(self, seat: Seat) -> None:
        if self.seats.get(seat.device) is seat:
            del self.seats[seat.device]
        for t in seat.tracks:
            t.stop()
        try:
            await asyncio.wait_for(seat.pc.close(), DROP)    # aiortc's close can wait on a peer that is gone
        except Exception:
            pass

    def phone_gone(self, device: str) -> None:
        self.kick(device)
