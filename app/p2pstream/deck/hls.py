"""HLS for TMSP Deck phones: the PC transcodes the video into small segments, only around where the phone watches.

The concept (docs/tmsp-deck-concept.md, "Transcode") in short: a phone that can't play the original well (a 4K HDR
remux over a weak Wi-Fi, a codec it lacks) gets H.264 + AAC in MPEG-TS segments at 1080p / 720p / 480p / 360p, or
the sound alone, and **the phone picks the level for each segment** from the throughput it measures (its HLS proxy,
mobile/lib/deck/hls_proxy.dart). This side only makes segments when they are asked for.

How a segment is made: a libmpv in encoding mode (no ffmpeg.exe: the app's libmpv has the encoders, h264_nvenc on
an NVIDIA card, else libx264) reads the video from the Streamer's own localhost server, so piece rushing works for
it as for the player, and writes the `segment` muxer's files. Every level and every run cuts at the same times:
the picture is made constant frame rate (`fps`), each GOP is exactly one segment (`g`, no scene-cut keyframes), and
a run started at segment n seeks to n * SEG and shifts its timestamps there (`output_ts_offset`). So segment n is
the same span of the film whatever level and whichever run made it, and the phone can mix levels freely.
Asked for a segment the running encode won't reach soon (a seek, another level), it starts over at that segment.
It runs at most AHEAD segments past the last one asked for, then pauses (no transcoding the whole film).
HDR10 / HLG become SDR with libplacebo's tone mapping (zscale + tonemap if libplacebo can't start).
"""
from __future__ import annotations

import logging
import math
import os
import secrets
import shutil
import tempfile
import threading
import time
from fractions import Fraction
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from .. import subtitles

log = logging.getLogger("p2pstream.deck")

SEG = 4.0                 # target seconds per segment (the real length is a whole number of frames: Hls.seg)
AHEAD = 5                 # segments an encode may run past the last one asked for, then it pauses
REACH = 2                 # asked for one up to this far past the encode's next segment: wait; farther: start there
KEEP_BEHIND = 12          # segments kept behind the last one asked for (a short seek back costs nothing)
SEG_WAIT = 45.0           # how long a request waits for its segment (the pieces may still be coming from peers)
AUDIO_BPS = 128_000
# id, box width, box height, video bits/s. The phone's Quality sheet shows the same names and rates.
LEVELS = (("1080", 1920, 1080, 8_000_000), ("720", 1280, 720, 4_000_000),
          ("480", 854, 480, 1_500_000), ("360", 640, 360, 800_000))
AUDIO = "audio"


def ladder(width: int, height: int) -> list[tuple[str, int, int, int]]:
    """The levels worth making for a picture this size: none bigger than it (a 1920x800 film is still 1080p)."""
    out = [lv for lv in LEVELS if lv[2] <= height * 1.05 or lv[1] <= width * 1.05]
    return out or [LEVELS[-1]]


def fit(w: int, h: int, box_w: int, box_h: int) -> tuple[int, int]:
    """The size `scale=...:force_original_aspect_ratio=decrease:force_divisible_by=2` gives a w x h picture."""
    if w <= 0 or h <= 0:
        return box_w, box_h
    k = min(box_w / w, box_h / h)
    return max(2, int(w * k) // 2 * 2), max(2, int(h * k) // 2 * 2)


_RATES = tuple(Fraction(n, d) for n, d in ((24000, 1001), (24, 1), (25, 1), (30000, 1001), (30, 1), (48, 1), (50, 1),
                                         (60000, 1001), (60, 1)))


def frame_rate(fps: float | None) -> Fraction:
    """The output's constant frame rate: the film's own (23.976 = 24000/1001), at most 60, 24 if unknown."""
    if not fps or fps != fps or fps <= 1:
        return Fraction(24)
    fps = min(fps, 60.0)
    std = min(_RATES, key=lambda r: abs(fps - float(r)))  # container-fps is often an average (24.0094 for 23.976)
    if abs(fps - float(std)) <= float(std) * 0.005:
        return std
    return Fraction(round(fps * 1000), 1000)


def _esc(path: str) -> str:
    """A value inside mpv's key=value lists (ofopts): %length% quoting keeps the C: and commas of a path."""
    return f"%{len(path)}%{path}"


# -- MPEG-TS: one PID per kind of stream in every segment ------------------------------------------------------------
# mpv's encoder adds its streams in the order their encoders open: a run from the start has the video first (PID
# 0x100), a run that seeks has the sound ready first, and then the sound is 0x100. A phone's HLS demuxer reads all
# segments as one stream, so the picture of one run arrived as the sound of the next ("No start code is found").
# Each segment is served with the video on 0x100 and the sound on 0x101 (its PMT rewritten, CRC and all).
VIDEO_PID, AUDIO_PID = 0x100, 0x101
_VIDEO_TYPES = {0x01, 0x02, 0x10, 0x1B, 0x24, 0x42, 0xEA}


def _crc32_mpeg(data: bytes) -> int:
    crc = 0xFFFFFFFF
    for b in data:
        crc ^= b << 24
        for _ in range(8):
            crc = ((crc << 1) ^ 0x04C11DB7) & 0xFFFFFFFF if crc & 0x80000000 else (crc << 1) & 0xFFFFFFFF
    return crc


def _pid(pkt, i: int = 0) -> int:
    return ((pkt[i + 1] & 0x1F) << 8) | pkt[i + 2]


def fix_pids(data: bytes) -> bytes:
    """`data` (a whole TS segment) with its video on VIDEO_PID and its sound on AUDIO_PID."""
    n = len(data) // 188
    if n == 0 or data[0] != 0x47:
        return data
    buf = bytearray(data)
    pmt_pid = -1
    for k in range(n):                                     # the PAT names the PMT's PID
        i = k * 188
        if _pid(buf, i) == 0 and buf[i + 1] & 0x40:
            p = i + 4
            if buf[i + 3] & 0x20:
                p += 1 + buf[p]
            p += 1 + buf[p]                                # pointer field
            if buf[p] == 0x00:
                section_len = ((buf[p + 1] & 0x0F) << 8) | buf[p + 2]
                q, end = p + 8, p + 3 + section_len - 4
                while q + 4 <= end:
                    if (buf[q] << 8 | buf[q + 1]) != 0:
                        pmt_pid = ((buf[q + 2] & 0x1F) << 8) | buf[q + 3]
                        break
                    q += 4
            break
    if pmt_pid < 0:
        return data
    remap: dict[int, int] | None = None
    for k in range(n):
        i = k * 188
        if _pid(buf, i) != pmt_pid or not buf[i + 1] & 0x40:
            continue
        p = i + 4
        if buf[i + 3] & 0x20:
            p += 1 + buf[p]
        p += 1 + buf[p]
        if buf[p] != 0x02:
            continue
        section_len = ((buf[p + 1] & 0x0F) << 8) | buf[p + 2]
        end = p + 3 + section_len - 4                     # before the CRC
        if end + 4 > i + 188:
            return data                                    # a PMT over two packets: ours never are
        if remap is None:
            q = p + 12 + (((buf[p + 10] & 0x0F) << 8) | buf[p + 11])
            video = audio = -1
            while q + 5 <= end:
                kind, es = buf[q], ((buf[q + 1] & 0x1F) << 8) | buf[q + 2]
                if kind in _VIDEO_TYPES and video < 0:
                    video = es
                elif kind not in _VIDEO_TYPES and audio < 0:
                    audio = es
                q += 5 + (((buf[q + 3] & 0x0F) << 8) | buf[q + 4])
            if video < 0 or video == VIDEO_PID:
                return data                                # sound only, or already in order
            remap = {video: VIDEO_PID}
            if audio >= 0:
                remap[audio] = AUDIO_PID
        pcr = ((buf[p + 8] & 0x1F) << 8) | buf[p + 9]
        if pcr in remap:
            buf[p + 8] = (buf[p + 8] & 0xE0) | (remap[pcr] >> 8)
            buf[p + 9] = remap[pcr] & 0xFF
        q = p + 12 + (((buf[p + 10] & 0x0F) << 8) | buf[p + 11])
        while q + 5 <= end:
            es = ((buf[q + 1] & 0x1F) << 8) | buf[q + 2]
            if es in remap:
                buf[q + 1] = (buf[q + 1] & 0xE0) | (remap[es] >> 8)
                buf[q + 2] = remap[es] & 0xFF
            q += 5 + (((buf[q + 3] & 0x0F) << 8) | buf[q + 4])
        buf[end:end + 4] = _crc32_mpeg(bytes(buf[p:end])).to_bytes(4, "big")
    if remap is None:
        return data
    for k in range(n):
        i = k * 188
        pid = _pid(buf, i)
        if pid in remap:
            buf[i + 1] = (buf[i + 1] & 0xE0) | (remap[pid] >> 8)
            buf[i + 2] = remap[pid] & 0xFF
    return bytes(buf)


def _mpv():
    import mpv                                       # the app has put libmpv on the path (platform.prepare_libmpv)
    return mpv


# -- what the video is ----------------------------------------------------------------------------------------------
def probe(url: str, timeout: float = 25.0) -> dict | None:
    """Duration, picture size, frame rate, HDR and tracks of the video at `url`, from a paused libmpv. None: no luck."""
    mpv = _mpv()
    p = None
    try:
        p = mpv.MPV(vo="null", ao="null", pause=True, sub="no", network_timeout=60, ytdl=False,
                    load_scripts=False, terminal=False)
        gone = threading.Event()                   # not a video mpv can open: it says so at once
        p.event_callback("end-file")(lambda _e: gone.set())
        p.play(url)
        until = time.monotonic() + timeout
        while time.monotonic() < until and not gone.is_set():
            time.sleep(0.05)
            try:
                tracks = p.track_list or []
                dur = p.duration
            except Exception:
                continue
            if not tracks or not dur:
                continue
            has_video = any(t.get("type") == "video" and not t.get("albumart") and not t.get("image") for t in tracks)
            vp = None
            if has_video:
                try:
                    vp = p.video_params
                except Exception:
                    vp = None
                if not vp or not vp.get("w"):
                    continue
            fps = None
            for name in ("container_fps", "estimated_vf_fps"):
                try:
                    fps = fps or getattr(p, name)
                except Exception:
                    pass
            return {"duration": float(dur), "video": has_video, "tracks": tracks_of(tracks),
                    "cover": any(t.get("type") == "video" and (t.get("albumart") or t.get("image")) for t in tracks),
                    "audio": any(t.get("type") == "audio" for t in tracks),
                    "width": int(vp["w"]) if vp else 0, "height": int(vp["h"]) if vp else 0,
                    "fps": float(fps) if fps else 0.0,
                    "hdr": bool(vp and vp.get("gamma") in ("pq", "hlg"))}
        return None
    except Exception:
        log.exception("hls probe")
        return None
    finally:
        if p is not None:
            threading.Thread(target=p.terminate, daemon=True, name="hls-probe-quit").start()


def tracks_of(tracks: list) -> dict:
    """The file's own sound tracks and subtitles (mpv's track-list), for the phone's Sound & subtitles sheet."""
    def row(t: dict) -> dict:
        r = {"id": int(t.get("id") or 0), "lang": str(t.get("lang") or ""), "title": str(t.get("title") or ""),
             "codec": str(t.get("codec") or ""), "default": bool(t.get("default"))}
        if t.get("type") == "audio":
            r["channels"] = int(t.get("demux-channel-count") or 0)
        else:
            r["forced"] = bool(t.get("forced"))
        return r
    own = [t for t in tracks if not t.get("external")]
    return {"audio": [row(t) for t in own if t.get("type") == "audio"],
            "subs": [row(t) for t in own if t.get("type") == "sub"]}


def pick_track(rows: list[dict], want: int, lang: str) -> int:
    """The track to use: the one asked for if the file has it, else the first in the language liked, else 0 (mpv's
    own choice for sound, none for subtitles)."""
    if want and any(r["id"] == want for r in rows):
        return want
    langs = [x.strip().lower() for x in lang.split(",") if x.strip()]
    for code in langs:
        for r in rows:
            if r["lang"].lower() == code:
                return r["id"]
    return 0


_ENCODER: str | None = None
_ENC_LOCK = threading.Lock()


def encoder() -> str:
    """h264_nvenc when this PC's card can (tried once on a 1 s test picture), else libx264."""
    global _ENCODER
    with _ENC_LOCK:
        if _ENCODER is None:
            _ENCODER = "h264_nvenc" if _try_encoder("h264_nvenc") else "libx264"
            log.info("hls encoder: %s", _ENCODER)
        return _ENCODER


def _try_encoder(name: str) -> bool:
    mpv = _mpv()
    out = os.path.join(tempfile.gettempdir(), f"p2pstream-enc-{secrets.token_hex(4)}.ts")
    p = None
    try:
        p = mpv.MPV(o=out, of="mpegts", ovc=name, vo="lavc", ao="null", audio="no", ytdl=False, load_scripts=False,
                    terminal=False)
        p.play("av://lavfi:testsrc2=size=640x360:rate=24:duration=1")
        p.wait_for_playback(timeout=20)
        p.terminate()
        p = None
        return os.path.isfile(out) and os.path.getsize(out) > 1000
    except Exception:
        return False
    finally:
        if p is not None:
            try:
                p.terminate()
            except Exception:
                pass
        try:
            os.remove(out)
        except OSError:
            pass


def video_filter(box_w: int, box_h: int, fps: Fraction, hdr: bool, placebo: bool = True) -> str:
    """mpv's vf for one level: constant frame rate, fit in the box, SDR yuv420p (HDR tone-mapped)."""
    rate = f"{fps.numerator}/{fps.denominator}"
    fit = f"w={box_w}:h={box_h}:force_original_aspect_ratio=decrease:force_divisible_by=2"
    if not hdr:
        return f"lavfi=[fps={rate},scale={fit},format=yuv420p]"
    if placebo:
        return (f"lavfi=[fps={rate},libplacebo={fit}:colorspace=bt709:color_primaries=bt709:color_trc=bt709:"
                f"range=tv:tonemapping=auto:format=yuv420p]")
    return (f"lavfi=[fps={rate},zscale=t=linear:npl=100,format=gbrpf32le,zscale=p=bt709,tonemap=hable:desat=0,"
            f"zscale=t=bt709:m=bt709:r=tv,format=yuv420p,scale={fit}]")


def sub_options(hls: "Hls") -> dict:
    """A subtitle burned into the picture is drawn the way the phone set its subtitle style (subtitles.py)."""
    return {k.replace("-", "_"): v for k, v in subtitles.mpv_options(hls.style).items()} if hls.sid else {}


class _Run:
    """One libmpv encode of one level, from segment `start` on, into `<dir>/<run>-<n>.ts`."""

    def __init__(self, hls: "Hls", level: str, start: int, placebo: bool = True):
        self.level, self.start, self.placebo = level, start, placebo
        self.id = secrets.token_hex(3)
        self.dir = os.path.join(hls.dir, level)
        os.makedirs(self.dir, exist_ok=True)
        self.list = os.path.join(self.dir, f"{self.id}.csv")
        self.made: list[int] = []           # segments finished, in order
        self.ended = False                  # the encode stopped (the film's end, an error, or terminate)
        self.failed = False                 # it stopped with nothing made, or a filter that wouldn't start
        self.paused = False
        self._seen = 0
        mpv = _mpv()
        o = dict(o=os.path.join(self.dir, f"{self.id}-%d.ts"), of="segment",
                 ofopts=(f"segment_time={hls.seg:.6f},segment_start_number={start},segment_format=mpegts,"
                         f"output_ts_offset={start * hls.seg:.6f},segment_list={_esc(self.list)},"
                         f"segment_list_type=csv,segment_format_options={_esc('mpegts_flags=+initial_discontinuity')}"),
                 oac="aac", oacopts=f"b={AUDIO_BPS}", audio_samplerate=48000, audio_channels="stereo",
                 vo="lavc", ao="lavc", start=f"{start * hls.seg:.6f}", hr_seek="yes", hwdec="no",
                 # the sound track picked on the phone, and its subtitle burned into the picture (vo_lavc draws it)
                 aid=str(hls.aid) if hls.aid else "auto", sid=str(hls.sid) if hls.sid else "no",
                 network_timeout=600, demuxer_max_bytes="64MiB", ytdl=False, load_scripts=False, terminal=False)
        o.update(sub_options(hls))
        if level == AUDIO or not hls.info["video"]:
            o.update(video="no", ovc="libx264")
        else:
            box = next(lv for lv in LEVELS if lv[0] == level)
            bps = box[3]
            o["vf"] = video_filter(box[1], box[2], hls.fps, hls.info["hdr"], placebo)
            o["ovc"] = hls.encoder
            common = f"b={bps},maxrate={bps * 3 // 2},bufsize={bps * 2},g={hls.gop}"
            if hls.encoder == "h264_nvenc":
                o["ovcopts"] = f"preset=p5,profile=high,rc=vbr,{common},forced-idr=1,no-scenecut=1"
            else:
                o["ovcopts"] = f"preset=veryfast,profile=high,{common},keyint_min={hls.gop},sc_threshold=0"
        if not hls.info["audio"]:
            o["audio"] = "no"

        def on_log(lvl, comp, msg):
            if lvl in ("fatal", "error") and ("filter" in comp or "lavfi" in comp or "Creating filter" in msg):
                self.failed = True
        self.p = mpv.MPV(log_handler=on_log, loglevel="error", **o)
        self.p.event_callback("end-file")(lambda _e: self._end())
        self.p.play(hls.src)

    def _end(self) -> None:
        # the muxer closes (and lists) the last segment only when the encoder quits: quit first, then say so
        def finish():
            _quiet(self.p.terminate)
            self.ended = True
        threading.Thread(target=finish, daemon=True, name="hls-run-end").start()

    def poll(self) -> list[int]:
        """Segments finished since the last look (the muxer lists one only once it is closed)."""
        try:
            with open(self.list, encoding="utf-8", errors="replace") as f:
                lines = [ln for ln in f.read().splitlines() if ln.strip()]
        except OSError:
            return []
        new = []
        for ln in lines[self._seen:]:
            name = ln.split(",", 1)[0]
            try:
                new.append(int(os.path.splitext(name)[0].rsplit("-", 1)[1]))
            except (ValueError, IndexError):
                pass
        self._seen = len(lines)
        self.made += new
        if self.ended and not self.made:
            self.failed = True
        return new

    @property
    def next(self) -> int:
        """The segment this encode is making now."""
        return (self.made[-1] + 1) if self.made else self.start

    def path(self, n: int) -> str:
        return os.path.join(self.dir, f"{self.id}-{n}.ts")

    def set_paused(self, on: bool) -> None:
        if on != self.paused:
            self.paused = on
            try:
                self.p.pause = on
            except Exception:
                pass

    def stop(self) -> None:
        p = self.p
        threading.Thread(target=lambda: _quiet(p.terminate), daemon=True, name="hls-run-quit").start()


def _quiet(fn) -> None:
    try:
        fn()
    except Exception:
        pass


class Hls:
    """One phone's transcoded viewing of one video (read from `src`, the Streamer's localhost URL)."""

    def __init__(self, src: str, info: dict, work_dir: str, enc: str | None = None, aid: int = 0, sid: int = 0,
                 style: dict | None = None):
        self.src = src
        self.info = info
        self.aid, self.sid = aid, sid       # the file's sound track (0 = mpv's choice) and a subtitle to burn in (0 = none)
        self.style = subtitles.clean(style or {})       # how that subtitle looks (the phone's subtitle style)
        self.dir = os.path.join(work_dir, secrets.token_hex(6))
        os.makedirs(self.dir, exist_ok=True)
        self.encoder = enc or (encoder() if info["video"] else "libx264")
        self.fps = frame_rate(info.get("fps"))
        self.gop = max(1, round(SEG * self.fps))
        self.seg = float(self.gop / self.fps)
        self.count = max(1, math.ceil(info["duration"] / self.seg - 0.01))
        self.levels = ladder(info["width"], info["height"]) if info["video"] else []
        self.placebo = True
        self.run: _Run | None = None
        self.ready: dict[tuple[str, int], str] = {}
        self.last = 0                     # the last segment asked for
        self._asks = 0                    # requests so far: only the newest may move the encode elsewhere
        self.sent = 0                     # bytes sent to the phone (the Phones page)
        self.level_now = ""               # the level of the last segment sent ("" before the first)
        self.stopped = False
        self._lock = threading.Lock()
        threading.Thread(target=self._tick, daemon=True, name="hls-tick").start()

    def describe(self, base: str) -> dict:
        """What the phone needs to build its playlist and pick levels."""
        return {"base": base, "seg": round(self.seg, 6), "count": self.count, "duration": self.info["duration"],
                "video": self.info["video"], "hdr": self.info["hdr"], "encoder": self.encoder,
                "tracks": self.info.get("tracks") or {"audio": [], "subs": []}, "aid": self.aid, "sid": self.sid,
                "levels": [{"id": lv[0], "height": lv[2], "bps": lv[3] + AUDIO_BPS} for lv in self.levels]
                          + ([{"id": AUDIO, "height": 0, "bps": AUDIO_BPS}] if self.info["audio"] else [])}

    def level_ids(self) -> set[str]:
        return {lv[0] for lv in self.levels} | ({AUDIO} if self.info["audio"] else set())

    def duration_of(self, n: int) -> float:
        return self.seg if n < self.count - 1 else max(0.1, self.info["duration"] - self.seg * (self.count - 1))

    def playlist(self, level: str) -> str:
        """A plain VOD playlist of one level (the phone makes its own; this one is for any other HLS player)."""
        lines = ["#EXTM3U", "#EXT-X-VERSION:3", f"#EXT-X-TARGETDURATION:{math.ceil(self.seg)}",
                 "#EXT-X-PLAYLIST-TYPE:VOD", "#EXT-X-MEDIA-SEQUENCE:0"]
        for n in range(self.count):
            lines += [f"#EXTINF:{self.duration_of(n):.6f},", f"{level}/{n}.ts"]
        lines.append("#EXT-X-ENDLIST")
        return "\n".join(lines) + "\n"

    def master(self) -> str:
        lines = ["#EXTM3U"]
        for lv in self.levels:
            w, h = fit(self.info["width"], self.info["height"], lv[1], lv[2])
            lines += [f"#EXT-X-STREAM-INF:BANDWIDTH={lv[3] + AUDIO_BPS},RESOLUTION={w}x{h}", f"{lv[0]}.m3u8"]
        return "\n".join(lines) + "\n"

    # -- segments ---------------------------------------------------------------------------------------------------
    def segment(self, level: str, n: int, timeout: float = SEG_WAIT) -> str | None:
        """The file of segment n at `level`, made now if it must be. None: no such segment, or it never came."""
        if level not in self.level_ids() or not 0 <= n < self.count:
            return None
        until = time.monotonic() + timeout
        with self._lock:
            self.last = n
            self._asks += 1
            mine = self._asks

        def start(lv: str, at: int) -> bool:
            # Two requests waiting for different levels (the player's segment again a level down, the next one
            # fetched ahead at the level before) restarted the encode for each other every poll and neither came.
            # The newest wins; an older one that would move the encode gives up (404: the phone asks again).
            if mine != self._asks:
                return False
            self._start(lv, at)
            return True

        while not self.stopped:
            with self._lock:
                run = self.run
                ended = run is not None and run.ended        # before the poll: then the poll has all it made
                self._poll()
                path = self.ready.get((level, n))
                if path:
                    return path
                if run is not None and run.level == level and run.start <= n:
                    if ended and n >= run.next:
                        if run.start == n or run.failed:          # it started right there and made nothing more
                            if run.failed and run.placebo and self.info["hdr"] and level != AUDIO:
                                self.placebo = False               # libplacebo couldn't start (no Vulkan): zscale
                                if not start(level, n):
                                    return None
                                continue
                            return None
                        if not start(level, n):
                            return None
                    elif n > run.next + REACH:
                        if not start(level, n):
                            return None
                    else:
                        run.set_paused(False)
                elif not start(level, n):
                    return None
            if time.monotonic() > until:
                return None
            time.sleep(0.04)
        return None

    def _start(self, level: str, n: int) -> None:
        """Start encoding `level` from segment n (the lock is held). The previous encode stops."""
        if self.run is not None:
            self.run.stop()
        self.run = _Run(self, level, n, self.placebo)
        log.info("hls: %s from segment %d", level, n)

    def _poll(self) -> None:
        run = self.run
        if run is None:
            return
        for m in run.poll():
            self.ready[(run.level, m)] = run.path(m)

    def _tick(self) -> None:
        """Pause an encode that ran AHEAD past the last request; forget segments far behind it."""
        while not self.stopped:
            time.sleep(0.1)
            with self._lock:
                self._poll()
                run = self.run
                if run is not None and not run.ended:
                    ahead = run.next - self.last
                    if ahead > AHEAD:
                        run.set_paused(True)
                    elif ahead <= AHEAD - 2:
                        run.set_paused(False)
                old = [k for k in self.ready if k[1] < self.last - KEEP_BEHIND or k[1] > self.last + 4 * AHEAD]
                for k in old:
                    _quiet(lambda p=self.ready.pop(k): os.remove(p))

    def stop(self) -> None:
        self.stopped = True
        with self._lock:
            run, self.run = self.run, None
        if run is not None:
            run.stop()
        d = self.dir

        def clean():
            for _ in range(40):                    # the encode lets go of its files once it has quit
                shutil.rmtree(d, ignore_errors=True)
                if not os.path.exists(d):
                    return
                time.sleep(0.25)
        threading.Thread(target=clean, daemon=True, name="hls-clean").start()


class _QuietServer(ThreadingHTTPServer):
    daemon_threads = True

    def handle_error(self, request, client_address):
        pass


class HlsServer:
    """Serves one Hls on the LAN address the phone connected to, under a random path (like the Streamer's)."""

    def __init__(self, hls: Hls, ip: str, port: int = 0):
        self.hls = hls
        self.token = secrets.token_urlsafe(12)
        prefix = f"/h/{self.token}/"
        h = hls

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, *a):
                pass

            def do_GET(self):
                path = self.path.split("?")[0]
                if not path.startswith(prefix):
                    self.send_error(404)
                    return
                rest = path[len(prefix):]
                if rest == "index.m3u8":
                    return self._text(h.master())
                if rest.endswith(".m3u8") and rest[:-5] in h.level_ids():
                    return self._text(h.playlist(rest[:-5]))
                level, _, name = rest.partition("/")
                stem, ext = os.path.splitext(name)
                if ext != ".ts" or not stem.isdigit():
                    self.send_error(404)
                    return
                seg = h.segment(level, int(stem))
                if seg is None:
                    self.send_error(404)
                    return
                try:
                    with open(seg, "rb") as f:
                        data = fix_pids(f.read())
                except OSError:
                    self.send_error(404)
                    return
                self.send_response(200)
                self.send_header("Content-Type", "video/mp2t")
                self.send_header("Content-Length", str(len(data)))
                self.send_header("Cache-Control", "no-store")
                self.end_headers()
                h.level_now = level
                try:
                    for i in range(0, len(data), 64 * 1024):
                        chunk = data[i:i + 64 * 1024]
                        self.wfile.write(chunk)
                        h.sent += len(chunk)
                except (ConnectionError, OSError):
                    pass

            def _text(self, body: str):
                b = body.encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "application/vnd.apple.mpegurl")
                self.send_header("Content-Length", str(len(b)))
                self.end_headers()
                self.wfile.write(b)

        self.httpd = _QuietServer((ip, port), Handler)
        threading.Thread(target=self.httpd.serve_forever, kwargs={"poll_interval": 0.05}, daemon=True,
                         name="hls-http").start()
        host = f"[{ip}]" if ":" in ip else ip
        self.base = f"http://{host}:{self.httpd.server_address[1]}{prefix}".rstrip("/")

    def stop(self) -> None:
        self.httpd.shutdown()
        self.httpd.server_close()
        self.hls.stop()
