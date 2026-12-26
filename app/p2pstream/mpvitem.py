"""
MpvVideo: a QML item that draws libmpv video through the OpenGL render API.

QML gets one item with properties (source, paused, position, duration, volume, ...)
and methods (seek, cycle tracks, add subtitle). The video sits under ordinary QML
items, so controls can float over it in fullscreen.

HDR / RTX mode (nativeOutput): the render API can only draw into Qt's 8-bit OpenGL surface, so HDR never reaches
the screen that way. With nativeOutput on, mpv switches to vo=gpu-next on Direct3D 11 in a native child window that
covers this item, and asks Windows for HDR (target-colorspace-hint). Nothing Qt draws can cover a native child
window, so whatever floats over the video moves to `overlay`: a transparent window of its own that this item keeps
over itself (PlayerPage reparents its stage layer into it). The RTX Video filters (d3d11vpp) need that path too.

Needs: QQuickWindow.setGraphicsApi(OpenGL) before the first window is created,
and libmpv on the loader path (see p2pstream.platform.load_libmpv).
"""
from __future__ import annotations

import locale
import logging
import os
import sys
import threading
import time
from collections import deque

from PySide6.QtCore import (Property, QCoreApplication, QEasingCurve, QObject, QPointF, QRect, QRunnable, Qt, QTimer,
                            QUrl, QVariantAnimation, Signal, Slot)
from PySide6.QtGui import QColor, QImage, QOpenGLContext, QWindow
from PySide6.QtOpenGL import QOpenGLFramebufferObject
from PySide6.QtQml import QmlElement
from PySide6.QtQuick import QQuickFramebufferObject, QQuickWindow

import mpv

QML_IMPORT_NAME = "P2PStream.Video"
QML_IMPORT_MAJOR_VERSION = 1

from . import audio, crossfade, subtitles, video
from .platform import rtx_gpu, shader_dir

log = logging.getLogger(__name__)

# Upscaler modes. "standard" and "sharp" use mpv's own scalers; the others are GLSL
# user shaders that must be present in vendor/shaders (see vendor/shaders/README.md).
SHADERS = {
    "fsr": "FSR.glsl",                       # AMD FidelityFX Super Resolution 1 (MIT)
    "nis": "NVScaler.glsl",                  # NVIDIA Image Scaling (MIT)
    "ai": "FSRCNNX_x2_8-0-4-1.glsl",         # FSRCNNX neural-net 2x, good on text (LGPL-3.0)
}
SHARP = {"scale": "ewa_lanczossharp", "cscale": "ewa_lanczossharp", "dscale": "mitchell",
         "correct-downscaling": True, "linear-downscaling": True, "sigmoid-upscaling": True}


def upscalers_available() -> list[str]:
    out = ["standard", "sharp"]
    for mode, name in SHADERS.items():
        if os.path.isfile(os.path.join(shader_dir(), name)):
            out.append(mode)
    return out


# Keep references so ctypes callbacks are never garbage-collected.
_KEEP = []
# sound outputs that failed to start, for every player until the device list changes (a device plugged in or out)
_AUDIO_BAD: dict = {"list": None, "bad": set()}


def _get_proc_address(_ctx, name: bytes) -> int:
    glctx = QOpenGLContext.currentContext()
    if glctx is None:
        return 0
    addr = glctx.getProcAddress(name)
    return int(addr) if addr else 0


def _log(level, prefix, text):
    line = f"[mpv {level}] {prefix}: {text}"
    sys.stderr.buffer.write(line.encode("utf-8", "replace"))
    sys.stderr.flush()


_GPA = mpv.MpvGlGetProcAddressFn(_get_proc_address)
_KEEP.append(_GPA)


def _report_swap(ctx, item):
    if not item._dead and item._render_ctx is ctx:
        try:
            ctx.report_swap()
        except Exception:
            pass


class _Renderer(QQuickFramebufferObject.Renderer):
    """Lives on Qt's render thread. Owns the mpv render context."""

    def __init__(self, item: "MpvVideo"):
        super().__init__()
        self._item = item
        self._ctx: mpv.MpvRenderContext | None = None

    def createFramebufferObject(self, size):
        fmt = QOpenGLFramebufferObject.Attachment.CombinedDepthStencil
        # Same PySide ownership trap as createRenderer: hold the wrapper.
        self._fbo = QOpenGLFramebufferObject(size, fmt)
        return self._fbo

    def render(self):
        item = self._item
        if item is None or item._player is None or item._dead:
            return
        if self._ctx is None:
            self._ctx = mpv.MpvRenderContext(
                item._player, "opengl",
                opengl_init_params={"get_proc_address": _GPA},
            )
            self._ctx.update_cb = item._on_mpv_frame
            item._render_ctx = self._ctx
            item._renderer_ref = self
            # display-sync modes (smooth motion) need to know when frames reach the screen
            win = item.window()
            if win is not None:
                ctx = self._ctx
                win.frameSwapped.connect(lambda: _report_swap(ctx, item), Qt.DirectConnection)
            item._ctxReady.emit()   # queued to the GUI thread: load the pending file
        fbo = self.framebufferObject()
        self._ctx.render(
            flip_y=False,
            opengl_fbo={"w": fbo.width(), "h": fbo.height(), "fbo": fbo.handle()},
        )


# Crop mode grabs a frame every second. vo_libmpv takes screenshots on Qt's render thread while mpv's core waits,
# and the GUI thread waits for the core whenever it reads a property (the meter does, 30 times a second), so the
# render thread waits for the GUI thread: grabs took 0.2-4 s and frames dropped. A software screenshot leaves the
# render thread out, and swscale's fast path converts a 4K HDR frame in ~50 ms (zimg: ~380 ms).
GRAB_OPTS = {"screenshot-sw": True, "sws-allow-zimg": False, "sws-fast": True}


# Where mpv keeps the shaders it compiled (app.py sets it). Without it libmpv compiled them again for every video:
# HDR mode's first frame took ~0.79 s, ~0.38 s with the cache.
SHADER_CACHE = ""

BLIND_MS = 1500     # how long a file waits for the window to draw (the context takes ~0.1-0.3 s in a shown one)

_closing: list[threading.Thread] = []      # players being terminated in the background (MpvVideo.release)


def _terminate(p, host, later: bool = False) -> None:
    try:
        p.terminate()
    except Exception:
        pass
    if host is not None:                # after mpv let go of it
        if later:
            host.deleteLater()          # thread-safe: the window goes on the GUI thread
        else:
            host.destroy()


def wait_released(timeout: float = 3.0) -> None:
    """Before the app quits: let players still terminating in the background finish."""
    end = time.monotonic() + timeout
    for t in list(_closing):
        t.join(max(0.0, end - time.monotonic()))
    _closing.clear()


@QmlElement
class MpvVideo(QQuickFramebufferObject):
    """libmpv player as a QML item."""

    sourceChanged = Signal()
    pausedChanged = Signal()
    positionChanged = Signal()
    durationChanged = Signal()
    volumeChanged = Signal()
    mutedChanged = Signal()
    speedChanged = Signal()
    bufferingChanged = Signal()
    tracksChanged = Signal()
    pictureChanged = Signal()
    subDelayChanged = Signal()
    audioDelayChanged = Signal()
    audioInfoChanged = Signal()
    videoInfoChanged = Signal()
    outputChanged = Signal()
    levelsChanged = Signal()
    bandsChanged = Signal()
    levelingChanged = Signal()
    equalizerChanged = Signal()
    soundSpaceChanged = Signal()
    imageAdjustChanged = Signal()
    subStyleChanged = Signal()
    subRaiseChanged = Signal()
    audioDevicesChanged = Signal()
    endReached = Signal()
    fileLoaded = Signal()
    errorOccurred = Signal(str)
    audioFallback = Signal(str)     # the picked sound output didn't start: now playing through this one (its name)
    _frameReady = Signal()
    _ctxReady = Signal()
    _propChanged = Signal(str, object)
    _cropSample = Signal(object)
    fitModeChanged = Signal()

    def __init__(self, parent=None):
        super().__init__(parent)
        self._render_ctx = None
        self._renderer_ref = None
        self._dead = False
        self._source = ""
        self._paused = False
        self._position = 0.0
        self._duration = 0.0
        self._volume = 100.0
        self._muted = False
        self._speed = 1.0
        self._buffering = False
        self._sub_delay = 0.0
        self._audio_delay = 0.0
        self._tracks: list[dict] = []
        self._upscale = "standard"
        self._smooth = False
        self._scaler_defaults: dict = {}
        self._audio_info: dict = {}
        self._video_info: dict = {}
        # The last value mpv sent for each observed property. The GUI thread reads these, not mpv: a read waits for
        # mpv's core, and while a file opens (most of all as HDR mode's output starts) that froze the app ~0.25 s.
        self._obs: dict = {}
        self._levels: list[float] = []
        self._level = 0.0
        self._meter_on = False
        self._meter_ok = False
        self._spectrum_on = False     # the music visualizer is shown: run audio.bands_filter too
        self._bands: list[float] = []
        self._ch_layout = ("", 0)       # ffmpeg's name of the decoded channel layout, for bands_filter
        self._music = False           # no picture, or only a cover image: an audio file
        self._leveling = "off"      # Auto volume: off | even | night (audio.py)
        self._eq: list[float] | None = None     # the equalizer's ten gains (dB), None = off (audio.eq_filter)
        self._space = ""                        # the sound space (audio.SPACES), "" = off
        self._space_amount = audio.SPACE_AMOUNT # how much of it, 0-100
        self._picture = [0, 0, 0, 0, 0]          # brightness, contrast, saturation, gamma, hue: -100..100
        self._sub_style = subtitles.clean({})    # how subtitles look (subtitles.py, SubtitleStylePanel)
        self._sub_raise = 0.0                    # % of the height: out of the way of something over the picture
        self._audio_device = "auto"     # sound output picked in the Audio menu (mpv audio-device)
        self._audio_devices = [{"id": "auto", "name": ""}]
        self._audio_used = "auto"       # what mpv plays through: the pick, or "auto" while it is unplugged
        self._af = ""
        self._tail = crossfade.Tail()   # the song that ends, while the next one fades in here (crossfade.py)
        self._fade_s = 0.0              # > 0: the next file to load fades in over this many seconds
        self._fade_t0 = 0.0
        self._fade_timer = QTimer(self)
        self._fade_timer.setInterval(40)
        self._fade_timer.timeout.connect(self._fade_step)
        self._pending = deque()          # (time, levels, overall, bands): the filters run ahead of the speakers
        self._meter_ticks = 0
        self._meter = QTimer(self)
        self._meter.setInterval(33)
        self._meter.timeout.connect(self._read_meter)
        # HDR / RTX mode (see the module docstring)
        self._native_want = False
        self._native_on = False
        self._host: QWindow | None = None        # the native child window mpv draws in
        self._overlay: QWindow | None = None     # PlayerPage's transparent window over the video
        self._rtx_up = False
        self._rtx_hdr = False
        self._rtx_gpu = rtx_gpu()
        self._vf = ""
        self._vf_error = ""
        self._placed = (QRect(), QRect())
        # Qt draws nothing in a minimised window or one closed to the tray, so there is no render context there: a
        # file asked for then (AI control, the tray, a playlist) starts without its picture after this long
        self._opened = self._moved = False      # the source's file is open / its position has moved (playState)
        self._first_pos: float | None = None
        self._error = ""                        # why mpv could not open it
        self._no_picture = False                # the file was opened with vid=no; the picture joins in _on_ctx_ready
        self._blind_timer = QTimer(self)
        self._blind_timer.setSingleShot(True)
        self._blind_timer.setInterval(BLIND_MS)
        self._blind_timer.timeout.connect(self._load_blind)
        # picture size (video.fit_options); "crop" zooms onto the picture inside burned-in black bars
        self._fit = "fit"
        self._crop = video.CropTracker()
        self._view = video.FULL               # the box shown now (it moves to a new one smoothly)
        self._view_from = self._view_to = video.FULL
        self._view_set = (0.0, 0.0, 0.0)      # video-zoom, -pan-x, -pan-y as last set
        self._view_anim = QVariantAnimation(self)
        self._view_anim.setDuration(350)
        self._view_anim.setStartValue(0.0)
        self._view_anim.setEndValue(1.0)
        self._view_anim.setEasingCurve(QEasingCurve.Type.OutCubic)
        self._view_anim.valueChanged.connect(self._step_view)
        self._crop_timer = QTimer(self)
        self._crop_timer.setInterval(1000)
        self._crop_timer.timeout.connect(self._sample_crop)
        self._grab_defaults: dict = {}
        self._grabbing = False                  # a grab is running: the GUI thread leaves mpv alone
        self._last_stats: dict = {}
        self._grab_lock = threading.Lock()      # one frame grab at a time, and none while mpv shuts down
        self._cropSample.connect(self._take_crop)
        self.widthChanged.connect(self._apply_view)
        self.heightChanged.connect(self._apply_view)
        self.setMirrorVertically(False)
        self.windowChanged.connect(self._track_screen)
        self.windowChanged.connect(self._track_window)

        # mpv needs the C numeric locale, or it refuses to start.
        locale.setlocale(locale.LC_NUMERIC, "C")
        self._player = mpv.MPV(
            vo="libmpv",
            hwdec="auto-safe",
            keep_open="yes",          # stay on the last frame at the end
            idle="yes",
            volume_max=200,           # VLC-style boost up to 200 %
            cache="yes",
            demuxer_max_bytes="64MiB",
            network_timeout=600,      # the stream blocks while pieces arrive
            sub_auto="fuzzy",
            input_default_bindings=False,
            input_vo_keyboard=False,
            osc=False,
            ytdl=False,
            gpu_shader_cache_dir=SHADER_CACHE,
            log_handler=self._on_log,
            loglevel=os.environ.get("P2PSTREAM_MPV_LOG") or "warn",
        )
        for k in SHARP:
            try:
                self._scaler_defaults[k] = self._player[k]
            except Exception:
                pass
        try:      # live levels of each channel for the player's meter (see audio.py)
            self._player["af"] = self._af = audio.AF_METER
            self._meter_ok = True
            self._lead = float(self._player["audio-buffer"] or 0.2) + 0.03
        except Exception:
            self._lead = 0.23
        self._frameReady.connect(self.update)
        self._ctxReady.connect(self._on_ctx_ready)
        self._propChanged.connect(self._apply_prop)
        # mpv answers observe_property at once, on its own thread. A signal emitted there while this thread was
        # still building the item crashed now and then (an access violation in __init__), so those first values
        # wait in _early and go out from the GUI thread once the item is built.
        self._early: list | None = []
        self._early_lock = threading.Lock()
        for name in ("pause", "time-pos", "duration", "volume", "mute", "speed",
                     "paused-for-cache", "track-list", "sub-delay", "audio-delay",
                     "eof-reached", "audio-params", "current-tracks/audio",
                     "video-params", "current-tracks/video", "audio-device-list", "audio-bitrate"):
            self._player.observe_property(name, self._make_observer(name))

        @self._player.event_callback("file-loaded")
        def _loaded(_ev):
            self._propChanged.emit("__loaded", None)

        @self._player.event_callback("end-file")
        def _ended(ev):
            try:
                reason = ev.data.reason
                err = ev.data.error
            except Exception:
                return
            if reason == mpv.MpvEventEndFile.ERROR:
                self._propChanged.emit("__error", str(err))

        _KEEP.append((_loaded, _ended))
        QTimer.singleShot(0, self._send_early)

    def _send_early(self):
        with self._early_lock:
            early, self._early = self._early or [], None
        for name, value in early:
            self._propChanged.emit(name, value)

    # -- mpv thread -> GUI thread ----------------------------------------------
    def _make_observer(self, name):
        def cb(_n, value):
            with self._early_lock:
                if self._early is not None:      # the item is not built yet: see __init__
                    self._early.append((name, value))
                    return
            if self._dead:          # shutting down: mpv may still report while the item is being deleted
                return
            try:
                self._propChanged.emit(name, value)
            except RuntimeError:    # the item is already gone
                pass
        _KEEP.append(cb)
        return cb

    def _on_mpv_frame(self):
        self._frameReady.emit()

    @Slot(str, object)
    def _apply_prop(self, name, value):
        self._obs[name] = value
        if name == "pause":
            self._paused = bool(value); self.pausedChanged.emit()
        elif name == "time-pos":
            self._position = float(value or 0.0); self.positionChanged.emit()
            if self._opened and not self._moved and value is not None:
                if self._first_pos is None:
                    self._first_pos = float(value)
                self._moved = float(value) > self._first_pos
        elif name == "duration":
            self._duration = float(value or 0.0); self.durationChanged.emit()
        elif name == "volume":
            self._volume = float(value or 0.0); self.volumeChanged.emit()
        elif name == "mute":
            self._muted = bool(value); self.mutedChanged.emit()
        elif name == "speed":
            self._speed = float(value or 1.0); self.speedChanged.emit()
        elif name == "paused-for-cache":
            self._buffering = bool(value); self.bufferingChanged.emit()
        elif name == "sub-delay":
            self._sub_delay = float(value or 0.0); self.subDelayChanged.emit()
        elif name == "audio-delay":
            self._audio_delay = float(value or 0.0); self.audioDelayChanged.emit()
        elif name == "track-list":
            self._tracks = [
                {"id": t.get("id"), "type": t.get("type"), "title": t.get("title") or "",
                 "lang": t.get("lang") or "", "selected": bool(t.get("selected")),
                 "external": bool(t.get("external")), "file": t.get("external-filename") or "",
                 "codec": t.get("codec") or ""}
                for t in (value or [])
            ]
            self.tracksChanged.emit()
        elif name in ("audio-params", "current-tracks/audio"):
            self._update_audio_info()
        elif name == "audio-bitrate":       # often unknown when the track starts: fill it in once
            if value and self._audio_info and not self._audio_info.get("bitrate"):
                self._update_audio_info()
        elif name == "audio-device-list":         # a device plugged in or out (mpv watches for that)
            self._audio_devices = audio.output_devices(value)
            ids = sorted(d["id"] for d in self._audio_devices)
            if ids != _AUDIO_BAD["list"]:            # plugged in or out: every device gets a new try
                _AUDIO_BAD["list"], _AUDIO_BAD["bad"] = ids, set()
            self._apply_audio_device()
        elif name in ("video-params", "current-tracks/video"):
            size = (self._video_info.get("w"), self._video_info.get("h"))
            self._update_video_info()
            self._apply_vf()
            if size != (self._video_info.get("w"), self._video_info.get("h")):    # another video: find its bars again
                self._crop.reset()
                self._move_view(video.FULL, animate=False)
        elif name == "eof-reached":
            if value:
                self.endReached.emit()
        elif name == "__loaded":
            self._opened, self._moved, self._first_pos, self._error = True, False, None, ""
            if self._fit == "crop":          # a new file: its bars are found again
                self._crop.reset()
                self._move_view(video.FULL, animate=False)
            self.fileLoaded.emit()
            if self._fade_s > 0:             # the song a crossfade leads into: up from silence
                log.info("crossfade: the next song is in, %.2f s after the fade began", time.monotonic() - self._fade_t0)
                self._fade_t0 = time.monotonic()
                self._fade_timer.start()
        elif name == "__ao_failed":
            self._audio_fallback()
        elif name == "__af_failed":
            if self._af == value:       # mpv kept the chain it had: try again on the next change
                self._af = None
        elif name == "__error":
            self._error = str(value) or "failed"
            self.errorOccurred.emit(value)

    # -- sound: the track's audio system and live channel levels ------------------
    def _prop(self, name):
        if self._grabbing:      # mpv's core is busy with a frame grab: never wait on it here (see GRAB_OPTS)
            return None
        try:
            return self._player._get_property(name) if self._player is not None else None
        except Exception:
            return None

    def _update_audio_info(self):
        params = self._obs.get("audio-params")
        track = self._obs.get("current-tracks/audio")
        if not isinstance(params, dict) or not isinstance(track, dict):
            info = {}
            self._ch_layout = ("", 0)
        else:
            info = audio.describe(track.get("codec") or "",
                                  track.get("codec-profile") or "",
                                  params.get("channels") or track.get("demux-channels") or "",
                                  int(params.get("channel-count") or 0),
                                  int(track.get("demux-samplerate") or params.get("samplerate") or 0),
                                  float(self._obs.get("audio-bitrate") or 0))
            self._ch_layout = (str(params.get("channels") or ""), int(params.get("channel-count") or 0))
        if info != self._audio_info:
            self._audio_info = info
            self.audioInfoChanged.emit()
            self._apply_af()        # night mode's stereo fold depends on the track's speakers
            self._update_video_info()       # sound with no picture: music (musicOnly)

    # -- picture: what the video is (video.py) and how it is being shown -----------
    def _update_video_info(self):
        track = self._obs.get("current-tracks/video")
        params = self._obs.get("video-params")
        info = video.describe(track if isinstance(track, dict) else {}, params if isinstance(params, dict) else {})
        cover = isinstance(track, dict) and bool(track.get("albumart") or track.get("image"))
        music = (not info or cover) and self._has_sound()
        if info != self._video_info or music != self._music:
            self._video_info = info
            self._music = music
            self.videoInfoChanged.emit()

    def _get_video_info(self):
        return self._video_info

    videoInfo = Property("QVariantMap", _get_video_info, notify=videoInfoChanged)

    def _has_sound(self):
        """A file is open and has sound (before that there is no picture yet either: not music)."""
        return bool(self._audio_info) or bool(self._obs.get("current-tracks/audio"))

    def _get_music(self):
        return self._music

    # Only sound, or sound with a cover image (an album's FLAC): the player shows the music visualizer.
    musicOnly = Property(bool, _get_music, notify=videoInfoChanged)

    @Slot(result="QVariantMap")
    def videoStats(self):
        """Live numbers for the Video info panel (read twice a second while it is open)."""
        out = {"decoder": "", "shownW": 0, "shownH": 0, "hz": 0.0, "smooth": False, "drops": 0,
               "bitrate": 0.0, "buffer": 0.0, "upscale": self._upscale, "scaler": "", "output": "SDR"}
        if self._player is None or self._dead:
            return out
        if self._grabbing and self._last_stats:
            return self._last_stats
        out["decoder"] = video.decoder_name(self._prop("hwdec-current") or "")
        osd = self._prop("osd-dimensions") or {}
        if isinstance(osd, dict) and osd.get("w"):
            out["shownW"] = int(osd["w"] - (osd.get("ml") or 0) - (osd.get("mr") or 0))
            out["shownH"] = int(osd["h"] - (osd.get("mt") or 0) - (osd.get("mb") or 0))
        out["hz"] = float(self._prop("display-fps") or 0.0)
        out["smooth"] = bool(self._prop("display-sync-active"))
        out["drops"] = int(self._prop("frame-drop-count") or 0) + int(self._prop("decoder-frame-drop-count") or 0)
        out["bitrate"] = float(self._prop("video-bitrate") or 0.0)
        out["buffer"] = float(self._prop("demuxer-cache-duration") or 0.0)
        out["scaler"] = str(self._prop("scale") or "")
        # The render API draws into Qt's 8-bit SDR surface (HDR is tone-mapped); HDR mode can send HDR10 out.
        target = self._prop("video-target-params") if self._native_on else None
        gamma = target.get("gamma", "") if isinstance(target, dict) else ""
        out["output"] = video.output_kind(self._native_on, self._video_info.get("family", "sdr"), gamma,
                                          "nvidia-true-hdr" in self._vf)
        out["native"] = self._native_on
        out["rtxScale"] = self._rtx_scale() if "scaling-mode=nvidia" in self._vf else 0.0
        out["rtxError"] = self._vf_error
        self._last_stats = out
        return out

    # -- HDR / RTX mode -----------------------------------------------------------
    def _get_native_want(self):
        return self._native_want

    def _set_native_want(self, on):
        on = bool(on)
        if on != self._native_want:
            self._native_want = on
            self._update_output()

    # HDR mode wanted (backend.hdrOutput, and not while casting). nativeActive says whether it is on.
    nativeOutput = Property(bool, _get_native_want, _set_native_want, notify=outputChanged)

    def _get_native_on(self):
        return self._native_on

    nativeActive = Property(bool, _get_native_on, notify=outputChanged)

    def _get_overlay(self):
        return self._overlay

    def _set_overlay(self, w):
        self._overlay = w if isinstance(w, QWindow) else None
        self._place()

    overlay = Property(QObject, _get_overlay, _set_overlay, notify=outputChanged)

    def _get_rtx(self):
        return self._rtx_gpu

    # the RTX GPU's name, or "": the RTX Video options need an NVIDIA RTX card
    rtxGpu = Property(str, _get_rtx, constant=True)

    def _get_rtx_up(self):
        return self._rtx_up

    def _set_rtx_up(self, on):
        self._rtx_up = bool(on)
        self._apply_vf()
        self.outputChanged.emit()

    rtxUpscale = Property(bool, _get_rtx_up, _set_rtx_up, notify=outputChanged)

    def _get_rtx_hdr(self):
        return self._rtx_hdr

    def _set_rtx_hdr(self, on):
        self._rtx_hdr = bool(on)
        self._apply_vf()
        self.outputChanged.emit()

    rtxHdr = Property(bool, _get_rtx_hdr, _set_rtx_hdr, notify=outputChanged)

    def _update_output(self):
        """Switch mpv between the render API (vo=libmpv, drawn by Qt) and its own HDR window (vo=gpu-next)."""
        p, win = self._player, self.window()
        want = self._native_want and p is not None and not self._dead and win is not None
        if want == self._native_on:
            return
        try:
            if want:
                if self._host is None:
                    self._host = QWindow(win)          # a native child of the app window
                    self._host.setFlags(Qt.FramelessWindowHint | Qt.WindowTransparentForInput)
                self._placed = (QRect(), QRect())
                self._place()
                self._host.show()
                p["wid"] = int(self._host.winId())
                p["gpu-context"] = "d3d11"
                p["target-colorspace-hint"] = "yes"
                p["background-color"] = "#000000"       # true black bars (OLED)
                if self._rtx_gpu:
                    p["d3d11-adapter"] = self._rtx_gpu.split(" Laptop")[0]
                p["hwdec"] = "d3d11va,auto-safe"        # the RTX filters need Direct3D 11 frames
                p["vo"] = "gpu-next"
            else:
                p["vf"] = self._vf = ""
                p["vo"] = "libmpv"
                p["hwdec"] = "auto-safe"
                if self._host is not None:
                    self._host.hide()
        except Exception as e:
            log.warning("switching the video output failed: %s", e)
            return
        self._native_on = want
        if self._overlay is not None:
            self._overlay.setVisible(want)
        self._place()
        self._apply_vf()
        self.outputChanged.emit()
        self.update()

    def _rtx_scale(self) -> float:
        win = self.window()
        if win is None or win.screen() is None:
            return 0.0
        scr = win.screen().size() * win.screen().devicePixelRatio()
        return video.rtx_scale(self._video_info.get("w", 0), self._video_info.get("h", 0), scr.width(), scr.height())

    def _apply_vf(self):
        """The RTX Video filter (d3d11vpp), only in HDR mode on an RTX card."""
        p = self._player
        if p is None or self._dead:
            return
        vf = ""
        if self._native_on and self._rtx_gpu and self._video_info:
            vf = video.rtx_filter(self._rtx_up, self._rtx_hdr, self._rtx_scale(), self._video_info.get("family", "sdr"))
        if vf == self._vf:
            return
        try:
            p["vf"] = vf
            self._vf, self._vf_error = vf, ""
        except Exception as e:            # an older driver: play on without it
            log.warning("RTX Video filter %s failed: %s", vf, e)
            p["vf"] = self._vf = ""
            self._vf_error = str(e) or "failed"
        self.outputChanged.emit()

    @Slot()
    def _track_window(self, *_):
        win = self.window()
        if win is None:
            return
        for sig in (win.xChanged, win.yChanged, win.afterAnimating, win.visibilityChanged):
            sig.connect(self._place)
        self._update_output()

    @Slot()
    def _place(self, *_):
        """Keep the native window and the overlay exactly over this item (they are not Qt Quick items)."""
        win = self.window()
        if win is None or not self._native_on:
            return
        tl = self.mapToScene(QPointF(0, 0))
        local = QRect(round(tl.x()), round(tl.y()), round(self.width()), round(self.height()))
        glob = QRect(win.mapToGlobal(local.topLeft()), local.size())
        # the overlay is a window of its own: closed to the tray, the app window hides without moving, and the
        # overlay stayed on the desktop alone (frameless, nothing to close it with)
        shown = self.isVisible() and win.isVisible() and win.visibility() != QWindow.Visibility.Minimized
        if self._overlay is not None and self._overlay.isVisible() != shown:
            self._overlay.setVisible(shown)
        if (local, glob) == self._placed:
            return
        self._placed = (local, glob)
        if self._host is not None:
            self._host.setGeometry(local)
        if self._overlay is not None:
            self._overlay.setGeometry(glob)

    def _apply_af(self):
        """mpv's audio filters: the meter first (it reads the film's own levels), then Auto volume."""
        if self._player is None or self._dead:
            return
        chain = [audio.eq_filter(self._eq) if self._eq is not None else "",      # first: the rest hears what you hear
                 audio.space_filter(self._space, self._space_amount, self._ch_layout[0]),
                 audio.AF_METER if self._meter_ok else "",
                 audio.bands_filter(*self._ch_layout) if self._spectrum_on else "",
                 audio.leveling_filter(self._leveling, self._audio_info.get("speakers") or [])]
        af = ",".join(c for c in chain if c)
        if af == self._af:
            return
        # async: setting af rebuilds mpv's sound chain and waited for the core (~0.3 s as a file opened)
        self._af = af

        def done(error, _result):       # on mpv's event thread
            if error and not self._dead:    # a filter this ffmpeg lacks: keep playing without it
                log.warning("audio filter %s failed: %s", af, error)
                try:
                    self._propChanged.emit("__af_failed", af)
                except RuntimeError:        # the item is already gone
                    pass

        try:
            self._player.command_async("set", "af", af, callback=done)
        except Exception as e:
            done(e, None)

    def _get_leveling(self):
        return self._leveling

    def _set_leveling(self, mode):
        mode = mode if mode in audio.LEVELING else "off"
        if mode != self._leveling:
            self._leveling = mode
            self._apply_af()
            self.levelingChanged.emit()

    # Auto volume: "off", "even" (every video at the same loudness) or "night" (speech up, booms down)
    leveling = Property(str, _get_leveling, _set_leveling, notify=levelingChanged)

    # -- equalizer and picture adjustments (the Effects panel) ---------------------------------------------------
    def _get_equalizer(self):
        return list(self._eq) if self._eq is not None else []

    def _set_equalizer(self, gains):
        """Ten gains in dB, or an empty list for off. While it stays on, a change moves the bands that changed with
        af-command (rebuilding the filter chain would break the sound for a moment on every slider step)."""
        new = audio.eq_gains(gains) if gains else None
        old = self._eq
        if new == old:
            return
        self._eq = new
        self.equalizerChanged.emit()
        live = (old is not None and new is not None and self._player is not None and not self._dead
                and "@eq:" in (self._af or ""))
        if live:
            try:
                for cmd in audio.eq_commands(old, new):
                    self._player.command(*cmd)
                # what the chain now is, so _apply_af doesn't rebuild it for nothing
                self._af = self._af.replace(audio.eq_filter(old), audio.eq_filter(new))
                return
            except Exception as e:
                log.debug("equalizer af-command: %s", e)
        self._apply_af()

    # [] = off, else ten gains in dB for audio.EQ_BANDS (31 Hz ... 16 kHz)
    equalizer = Property("QVariantList", _get_equalizer, _set_equalizer, notify=equalizerChanged)

    def _get_sound_space(self):
        return self._space

    def _set_sound_space(self, name):
        name = audio.space_id(name)
        if name != self._space:
            self._space = name
            self._apply_af()
            self.soundSpaceChanged.emit()

    # the room the sound plays in: "" (off) or an id of audio.SPACES (studio, room, club, hall, church, stadium, cave)
    soundSpace = Property(str, _get_sound_space, _set_sound_space, notify=soundSpaceChanged)

    def _get_space_amount(self):
        return self._space_amount

    def _set_space_amount(self, v):
        """0-100. While a space plays, af-command moves it (a rebuilt chain is a gap in the sound per slider step)."""
        new, old = audio.space_amount(v), self._space_amount
        if new == old:
            return
        self._space_amount = new
        self.soundSpaceChanged.emit()
        if self._space and self._player is not None and not self._dead and "@space:" in (self._af or ""):
            try:
                for cmd in audio.space_commands(self._space, old, new):
                    self._player.command(*cmd)
                lay = self._ch_layout[0]
                self._af = self._af.replace(audio.space_filter(self._space, old, lay),
                                            audio.space_filter(self._space, new, lay))
                return
            except Exception as e:
                log.debug("sound space af-command: %s", e)
        self._apply_af()

    spaceAmount = Property(int, _get_space_amount, _set_space_amount, notify=soundSpaceChanged)

    PICTURE_PROPS = ("brightness", "contrast", "saturation", "gamma", "hue")

    def _get_image_adjust(self):
        return list(self._picture)

    def _set_image_adjust(self, values):
        vals = []
        for i in range(5):
            try:
                v = int(round(float(values[i])))
            except (TypeError, ValueError, IndexError):
                v = 0
            vals.append(max(-100, min(100, v)))
        if vals == self._picture:
            return
        self._picture = vals
        self._apply_picture()
        self.imageAdjustChanged.emit()

    def _apply_picture(self):
        if self._player is None or self._dead:
            return
        for name, v in zip(self.PICTURE_PROPS, self._picture):
            try:
                self._player[name] = v
            except Exception as e:
                log.debug("picture %s: %s", name, e)

    # brightness, contrast, saturation, gamma, hue (mpv's video equalizer, -100..100, 0 = as filmed)
    imageAdjust = Property("QVariantList", _get_image_adjust, _set_image_adjust, notify=imageAdjustChanged)

    # -- how subtitles look -------------------------------------------------------
    def _get_sub_style(self):
        return dict(self._sub_style)

    def _set_sub_style(self, style):
        s = subtitles.clean(dict(style) if style else {})
        if s == self._sub_style:
            return
        self._sub_style = s
        if self._player is not None and not self._dead:
            for k, v in subtitles.mpv_options(s).items():
                try:
                    self._player[k] = v
                except Exception as e:
                    log.debug("subtitle style %s: %s", k, e)
            self._place_subs()
        self.subStyleChanged.emit()

    def _place_subs(self):
        if self._player is None or self._dead:
            return
        try:
            # never waiting for mpv: this runs as the fullscreen controls come and go, while HDR mode's own window
            # may be changing size
            self._player.command_async("set", "sub-pos",
                                       str(max(40, round(100 - self._sub_style["lift"] - self._sub_raise))))
        except Exception as e:
            log.debug("subtitle place: %s", e)

    def _get_sub_raise(self):
        return self._sub_raise

    def _set_sub_raise(self, v):
        v = max(0.0, min(40.0, float(v or 0)))
        if v == self._sub_raise:
            return
        self._sub_raise = v
        self._place_subs()
        self.subRaiseChanged.emit()

    # Subtitles this much higher than their style says, while something sits over the foot of the picture (the
    # host's line in a live room). Not part of the style: phones get the style, and their screens have no such line.
    subRaise = Property(float, _get_sub_raise, _set_sub_raise, notify=subRaiseChanged)

    # font, size, colours, outline, shadow or box, height (subtitles.DEFAULT); Bigger/Smaller text move `size`
    subStyle = Property("QVariantMap", _get_sub_style, _set_sub_style, notify=subStyleChanged)

    # -- sound output ------------------------------------------------------------
    def _on_log(self, level, prefix, text):
        """mpv's warnings and errors (its own thread). An output that won't start leaves the file with no sound: a
        song then never starts at all, so that one error moves the sound to another device (_audio_fallback)."""
        if os.environ.get("P2PSTREAM_MPV_LOG"):
            _log(level, prefix, text)
        if prefix == "cplayer" and "Could not open/initialize audio device" in text and not self._dead:
            try:
                self._propChanged.emit("__ao_failed", None)
            except RuntimeError:
                pass

    def _audio_fallback(self):
        """The device in use failed: try the next one and open the file again where it was (mpv doesn't take a new
        device for a file whose sound failed). Every device failing ends it: the video plays on without sound."""
        _AUDIO_BAD["bad"].add(self._audio_used)
        nxt = audio.fallback_device(self._audio_devices, _AUDIO_BAD["bad"])
        if not nxt or self._player is None or self._dead:
            return
        try:
            self._player["audio-device"] = nxt
            if self._source:
                self._player.command_async("loadfile", self._source, "replace", "-1",
                                           f"start={self._position:.3f}" + (",vid=no" if self._no_picture else ""))
        except Exception as e:
            log.warning("audio fallback to %s failed: %s", nxt, e)
            return
        log.warning("sound output %s didn't start: playing through %s", self._audio_used, nxt)
        self._audio_used = nxt
        self.audioDevicesChanged.emit()
        self.audioFallback.emit(next((d["name"] for d in self._audio_devices if d["id"] == nxt), nxt))

    def _apply_audio_device(self):
        """Play through the picked device while it is plugged in, else the system default; mpv switches mid-play.
        One that failed to start is skipped until the devices change."""
        used = audio.pick_device(self._audio_device, self._audio_devices)
        if used in _AUDIO_BAD["bad"]:
            used = audio.fallback_device(self._audio_devices, _AUDIO_BAD["bad"]) or used
        if self._player is not None and not self._dead and used != self._audio_used:
            try:
                self._player["audio-device"] = used
            except Exception as e:
                log.warning("audio device %s failed: %s", used, e)
                return
        self._audio_used = used
        self.audioDevicesChanged.emit()

    def _get_audio_device(self):
        return self._audio_device

    def _set_audio_device(self, dev):
        dev = str(dev or "auto")
        if dev != self._audio_device:
            self._audio_device = dev
            _AUDIO_BAD["bad"].discard(dev)      # picked again in the menu: give it another try
            self._apply_audio_device()

    # the device picked in the Audio menu ("auto" = the system default); kept even while it is unplugged
    audioDevice = Property(str, _get_audio_device, _set_audio_device, notify=audioDevicesChanged)
    # [{id, name}]: "auto" first (its name is "", the menu names it), then each device mpv can play through
    audioDevices = Property("QVariantList", lambda self: self._audio_devices, notify=audioDevicesChanged)
    # the device mpv plays through now: the pick, or "auto" while the pick is unplugged
    audioDeviceUsed = Property(str, lambda self: self._audio_used, notify=audioDevicesChanged)

    def _get_audio_info(self):
        return self._audio_info

    audioInfo = Property("QVariantMap", _get_audio_info, notify=audioInfoChanged)

    def _get_levels(self):
        return self._levels

    levels = Property("QVariantList", _get_levels, notify=levelsChanged)

    def _get_level(self):
        return self._level

    level = Property(float, _get_level, notify=levelsChanged)

    def _get_meter_on(self):
        return self._meter_on

    def _set_meter_on(self, on):
        """QML turns the meter on while it is shown: it reads the levels 30 times a second."""
        on = bool(on) and self._meter_ok
        if on == self._meter_on:
            return
        self._meter_on = on
        self._pending.clear()
        if on:
            self._meter.start()
        else:
            if not self._spectrum_on:
                self._meter.stop()
            self._levels, self._level = [], 0.0
            self.levelsChanged.emit()
        self.levelsChanged.emit()

    meterOn = Property(bool, _get_meter_on, _set_meter_on, notify=levelsChanged)

    def _get_spectrum_on(self):
        return self._spectrum_on

    def _set_spectrum_on(self, on):
        """QML turns the spectrum on while the music visualizer is shown (it costs 32 filters on the sound)."""
        on = bool(on) and self._meter_ok
        if on == self._spectrum_on:
            return
        self._spectrum_on = on
        self._pending.clear()
        self._apply_af()
        if on:
            self._meter.start()
        else:
            if not self._meter_on:
                self._meter.stop()
            self._bands = []
        self.bandsChanged.emit()

    spectrumOn = Property(bool, _get_spectrum_on, _set_spectrum_on, notify=bandsChanged)

    def _get_bands(self):
        return self._bands

    # 16 levels (0..1), 40 Hz to 16 kHz (audio.BANDS), in step with what is heard
    bands = Property("QVariantList", _get_bands, notify=bandsChanged)

    @Slot()
    def _read_meter(self):
        if self._player is None or self._dead:
            self._meter.stop()
            return
        now = time.monotonic()
        count = len(self._audio_info.get("speakers") or [])
        live = not self._paused and not self._buffering and count > 0
        if live:
            meta = self._prop("af-metadata/meter") if self._meter_on else None
            per, overall = audio.levels(meta, count) if isinstance(meta, dict) and meta else ([], 0.0)
            bands = None
            if self._spectrum_on:
                bmeta = self._prop("af-metadata/bands")
                if isinstance(bmeta, dict) and bmeta:
                    bands = audio.band_levels(bmeta, self._ch_layout[1])
            if per or bands is not None:
                self._pending.append((now, per, overall, bands))
        # show what the speakers play now: the filter sees each frame ~audio-buffer before it is heard
        shown = None
        while self._pending and self._pending[0][0] <= now - self._lead:
            shown = self._pending.popleft()
        if shown is not None:
            if self._meter_on:
                self._levels, self._level = shown[1], shown[2]
            if shown[3] is not None:
                self._bands = shown[3]
        elif not live:      # paused, buffering: fall back to silence
            self._pending.clear()
            self._levels = [v * 0.8 for v in self._levels] if count else []
            self._level *= 0.8
            self._bands = [v * 0.8 for v in self._bands]
        if self._meter_on:
            self.levelsChanged.emit()
        if self._spectrum_on:
            self.bandsChanged.emit()
        self._meter_ticks += 1
        if self._meter_ticks % 30 == 0 and live:      # the bitrate changes as it plays (VBR)
            self._update_audio_info()

    # -- display refresh -----------------------------------------------------
    @Slot()
    def _track_screen(self, *_):
        win = self.window()
        if win is None:
            return
        win.screenChanged.connect(self._apply_display_fps)
        self._apply_display_fps()

    @Slot()
    def _apply_display_fps(self, *_):
        win = self.window()
        if win is None or self._player is None or win.screen() is None:
            return
        hz = win.screen().refreshRate()
        if hz and hz > 1:
            self._player["display-fps-override"] = float(hz)

    # -- Qt Quick ------------------------------------------------------------
    def createRenderer(self):
        # Keep a Python reference: otherwise the wrapper is collected right after
        # returning and Qt ends up with a dangling renderer (heap corruption).
        self._renderer = _Renderer(self)
        return self._renderer

    def releaseResources(self):
        super().releaseResources()

    @Slot()
    def shutdown(self):
        """Call while the window still exists (on closing / aboutToQuit).

        mpv requires the render context to be freed, with its GL context current,
        before the core is destroyed. That has to happen on Qt's render thread.
        """
        self._shutdown(wait=True)

    @Slot()
    def release(self):
        """Leaving the player: like shutdown, but mpv's core is terminated on a worker thread. terminate() waits for
        mpv to close its stream and sound, and that froze the app for ~1 s on the way back to the library."""
        self._shutdown(wait=False)

    def _shutdown(self, wait: bool):
        if self._player is None:
            return
        self._dead = True
        self._fade_timer.stop()
        self._blind_timer.stop()
        threading.Thread(target=self._tail.stop, daemon=True, name="crossfade-stop").start()
        self._meter.stop()
        self._crop_timer.stop()
        self._view_anim.stop()
        if self._native_on:
            self._native_on = False
            if self._overlay is not None:
                self._overlay.setVisible(False)
            self.outputChanged.emit()
        ctx = self._render_ctx
        freed = ctx is None
        if ctx is not None:
            done = threading.Event()

            def job():
                try:
                    ctx.free()
                finally:
                    done.set()

            win = self.window()
            if win is not None:
                win.scheduleRenderJob(QRunnable.create(job), QQuickWindow.RenderStage.NoStage)
                win.update()
                end = time.monotonic() + 2.0
                while not done.is_set() and time.monotonic() < end:
                    QCoreApplication.processEvents()
                    done.wait(0.01)
            freed = done.is_set()
            self._render_ctx = None
            if self._renderer_ref is not None:
                self._renderer_ref._ctx = None
        grabbing = self._grab_lock.acquire(timeout=2.0)      # let a frame grab finish before mpv goes
        p, self._player = self._player, None
        if grabbing:
            self._grab_lock.release()
        host, self._host = self._host, None
        if not freed:                   # leave the core alone: destroying it with a live render context can hang
            if host is not None:
                host.destroy()
            return
        if wait:
            _terminate(p, host)
            return
        try:                            # silent at once; the rest can take its time
            p.pause = True
            p.mute = True
        except Exception:
            pass
        if host is not None:
            host.setVisible(False)
        t = threading.Thread(target=_terminate, args=(p, host, True), name="mpv-terminate", daemon=True)
        _closing.append(t)
        t.start()
        # else: leave the core alone; destroying it with a live render context
        # can hang, and the process is exiting anyway.

    @Slot()
    def _on_ctx_ready(self):
        self._blind_timer.stop()
        if self._no_picture and self._source and self._player is not None and not self._dead:
            self._no_picture = False            # it plays already: only the picture was missing
            self._player.command_async("set", "vid", "auto")
            return
        self._load_source()

    @Slot()
    def _load_blind(self):
        if self._player is None or self._dead or self._render_ctx is not None or not self._source:
            return
        log.info("the window isn't drawn: playing without the picture until it is")
        self._no_picture = True
        self._player.command_async("loadfile", self._source, "replace", "-1", "vid=no")
        self._player.command_async("set", "pause", "no")

    @Slot()
    def _load_source(self):
        if self._player is None or self._render_ctx is None:
            return
        if self._source:
            # async: a plain command waits for mpv's core, which may still be busy starting HDR mode's output
            self._player.command_async("loadfile", self._source, "replace")
            self._player.command_async("set", "pause", "no")

    # -- properties ----------------------------------------------------------
    def _get_source(self):
        return self._source

    def _set_source(self, url):
        url = url.toString() if isinstance(url, QUrl) else str(url or "")
        if url == self._source:
            return
        self._source = url
        self._opened, self._moved, self._first_pos, self._error = False, False, None, ""
        if self._player is not None:
            if not url:
                self._blind_timer.stop()
                self._no_picture = False
                self._player.command("stop")
            elif self._render_ctx is not None:
                self._load_source()
            else:
                self.update()      # first render creates the context, then loads
                if self._no_picture:
                    self._load_blind()          # the next song, the window still not drawn
                else:
                    self._blind_timer.start()
        self.sourceChanged.emit()

    source = Property(str, _get_source, _set_source, notify=sourceChanged)

    def _get_play_state(self):
        """What really happens to the source: loading until its position moves (a file that is open but silent, its
        sound output still starting, is not playing yet)."""
        if self._error:
            return "error"
        if not self._source or not self._opened:
            return "loading"
        if not self._moved and self._duration <= 0 and self._obs.get("eof-reached"):
            return "error"              # it opened, held nothing to play, and keep-open paused it at its "end"
        if self._paused:
            return "paused"
        if self._buffering:
            return "buffering"
        return "playing" if self._moved else "loading"

    # loading | playing | paused | buffering | error; no signal: PlayerPage.mediaTick reads it every second
    playState = Property(str, _get_play_state)
    playError = Property(str, lambda self: self._error)

    def _get_paused(self):
        return self._paused

    def _set_paused(self, v):
        if self._player is not None:
            self._player.pause = bool(v)

    paused = Property(bool, _get_paused, _set_paused, notify=pausedChanged)

    def _get_position(self):
        return self._position

    position = Property(float, _get_position, notify=positionChanged)

    def _get_duration(self):
        return self._duration

    duration = Property(float, _get_duration, notify=durationChanged)

    def _get_volume(self):
        return self._volume

    def _set_volume(self, v):
        if self._player is not None:
            self._player.volume = max(0.0, min(200.0, float(v)))

    volume = Property(float, _get_volume, _set_volume, notify=volumeChanged)

    def _get_muted(self):
        return self._muted

    def _set_muted(self, v):
        if self._player is not None:
            self._player.mute = bool(v)

    muted = Property(bool, _get_muted, _set_muted, notify=mutedChanged)

    def _get_speed(self):
        return self._speed

    def _set_speed(self, v):
        if self._player is not None:
            self._player.speed = max(0.25, min(4.0, float(v)))

    speed = Property(float, _get_speed, _set_speed, notify=speedChanged)

    def _get_buffering(self):
        return self._buffering

    buffering = Property(bool, _get_buffering, notify=bufferingChanged)

    def _get_sub_delay(self):
        return self._sub_delay

    def _set_sub_delay(self, v):
        if self._player is not None:
            self._player["sub-delay"] = float(v)

    subDelay = Property(float, _get_sub_delay, _set_sub_delay, notify=subDelayChanged)

    def _get_audio_delay(self):
        return self._audio_delay

    def _set_audio_delay(self, v):
        if self._player is not None:
            self._player["audio-delay"] = float(v)

    audioDelay = Property(float, _get_audio_delay, _set_audio_delay, notify=audioDelayChanged)

    def _get_tracks(self):
        return self._tracks

    tracks = Property("QVariantList", _get_tracks, notify=tracksChanged)

    # -- commands --------------------------------------------------------------
    @Slot()
    def stop(self):
        """Stop playing (the sound too). The player page calls this as it goes away."""
        if self._player is not None and not self._dead:
            self._meter.stop()
            try:
                self._player.command("stop")
            except Exception:
                pass

    # -- crossfade: one song of a playlist into the next (crossfade.py; PlayerPage decides when) ----------------------
    @Slot(str, float, result=bool)
    def crossfadePrepare(self, path, seconds):
        """A few seconds before the fade: the tail of the song that plays is opened, paused, where the fade begins.
        It gets this player's volume, device, equalizer and sound space, so it sounds as it did here."""
        if self._player is None or self._dead or not path or seconds <= 0 or self._duration <= seconds * 2:
            return False
        af = ",".join(f for f in (audio.eq_filter(self._eq) if self._eq is not None else "",
                                  audio.space_filter(self._space, self._space_amount, self._ch_layout[0]),
                                  audio.leveling_filter(self._leveling, self._audio_info.get("speakers") or [])) if f)
        return self._tail.prepare(path, self._duration - seconds, seconds, self._volume, self._muted,
                                  self._audio_used, af)

    @Slot(float, result=bool)
    def crossfadeGo(self, seconds):
        """The fade begins: the tail plays the old song out; this player falls silent and the next file to load
        comes up over `seconds`. False = there is no tail (no crossfade: the caller lets the song end)."""
        if self._player is None or self._dead or not self._tail.go():
            return False
        self._fade_s = float(seconds)
        log.info("crossfade: %.0f s, from %.1f of %.1f", seconds, self._position, self._duration)
        self._fade_timer.stop()
        self._fade_t0 = time.monotonic()
        QTimer.singleShot(4000, self._fade_lost)
        try:
            self._player.command_async("set", "volume-gain", f"{crossfade.FLOOR_DB:.1f}")
        except Exception:
            pass
        return True

    @Slot()
    def crossfadeCancel(self):
        """The fade was prepared and is not wanted after all (a seek back, another song picked)."""
        if self._tail.ready and not self._tail.started:
            threading.Thread(target=self._tail.stop, daemon=True, name="crossfade-stop").start()

    def _fade_step(self):
        t = time.monotonic() - self._fade_t0
        db = crossfade.gain_db(t, self._fade_s)
        if t >= self._fade_s:
            self._fade_timer.stop()
            self._fade_s = 0.0
        if self._player is not None and not self._dead:
            try:
                self._player.command_async("set", "volume-gain", f"{db:.2f}")
            except Exception:
                pass

    def _fade_lost(self):
        """The next song never loaded (nothing to play, an error): the sound must not stay down."""
        if self._fade_s > 0 and not self._fade_timer.isActive():
            self._fade_s = 0.0
            self._fade_step()

    @Slot(float)
    def seekTo(self, seconds):
        # No duration check: right after file-loaded mpv may not have reported it yet.
        if self._player is not None:
            self._player.command_async("seek", max(0.0, float(seconds)), "absolute")

    @Slot(float)
    def seekBy(self, seconds):
        if self._player is not None:
            self._player.command_async("seek", float(seconds), "relative")

    @Slot()
    def togglePause(self):
        if self._player is not None:
            self._player.pause = not self._paused

    @Slot(str, "QVariant")
    def setTrack(self, kind, track_id):
        """kind: 'sub' | 'audio'. track_id: int id, or False/'no' to turn off."""
        if self._player is None:
            return
        prop = "sid" if kind == "sub" else "aid"
        self._player[prop] = "no" if track_id in (None, False, "no", 0) else int(track_id)

    @Slot(str)
    def addSubtitle(self, path_or_url):
        if self._player is None or not path_or_url:
            return
        path = QUrl(path_or_url).toLocalFile() if path_or_url.startswith("file:") else path_or_url
        self._player.command_async("sub-add", path, "select")

    # -- picture quality -------------------------------------------------------
    def _get_upscale(self):
        return self._upscale

    def _set_upscale(self, mode):
        mode = str(mode or "standard")
        if mode not in upscalers_available():
            mode = "sharp" if mode in SHADERS else "standard"
        self._upscale = mode
        p = self._player
        if p is not None:
            scalers = SHARP if mode != "standard" else self._scaler_defaults
            for k, v in scalers.items():
                try:
                    p[k] = v
                except Exception:
                    pass
            shader = SHADERS.get(mode)
            p["glsl-shaders"] = [os.path.join(shader_dir(), shader)] if shader else []
        self.pictureChanged.emit()

    upscale = Property(str, _get_upscale, _set_upscale, notify=pictureChanged)

    def _get_smooth(self):
        return self._smooth

    def _set_smooth(self, on):
        """Smooth motion: resample video to the display refresh and blend frames (mpv interpolation).
        Not AI frame generation: it removes judder, it doesn't invent motion."""
        self._smooth = bool(on)
        p = self._player
        if p is not None:
            p["video-sync"] = "display-resample" if on else "audio"
            p["interpolation"] = bool(on)
            p["tscale"] = "oversample"
        self.pictureChanged.emit()

    smoothMotion = Property(bool, _get_smooth, _set_smooth, notify=pictureChanged)

    # -- picture size --------------------------------------------------------------
    def _get_fit(self):
        return self._fit

    def _set_fit(self, mode):
        mode = mode if mode in video.FIT_MODES else "fit"
        if mode == self._fit:
            return
        self._fit = mode
        p = self._player
        if p is not None:
            if not self._grab_defaults:
                for k in GRAB_OPTS:
                    try:
                        self._grab_defaults[k] = p[k]
                    except Exception:
                        pass
            for k, v in (GRAB_OPTS if mode == "crop" else self._grab_defaults).items():
                try:
                    p[k] = v
                except Exception:
                    pass
            for k, v in video.fit_options(mode).items():
                try:
                    p[k] = v
                except Exception as e:
                    log.warning("picture size %s: %s failed: %s", mode, k, e)
        if mode == "crop":
            self._crop.reset()
            self._crop_timer.start()
            QTimer.singleShot(150, self._sample_crop)
        else:
            self._crop_timer.stop()
            self._move_view(video.FULL, animate=False)
        self.fitModeChanged.emit()

    # fit | fill | stretch | original | crop (the black bars burned into the video)
    fitMode = Property(str, _get_fit, _set_fit, notify=fitModeChanged)

    @Slot()
    def _sample_crop(self):
        """Every second in crop mode: grab the frame on a worker thread and find the picture in it."""
        if self._player is None or self._dead or self._paused or self._buffering or not self._video_info:
            return
        if not self._grab_lock.acquire(blocking=False):
            return
        self._grabbing = True
        threading.Thread(target=self._grab_crop, args=(self._player,), daemon=True, name="crop-grab").start()

    def _grab_crop(self, p):
        try:
            if self._dead:
                return
            r = p.command("screenshot-raw", "video")    # the whole decoded frame: zoom and pan don't touch it
            w, h, stride = int(r["w"]), int(r["h"]), int(r["stride"])
            if r.get("format") not in ("bgr0", "bgra") or not w or not h:
                return
            img = QImage(r["data"], w, h, stride, QImage.Format.Format_RGB32)
            sw = 192
            sh = max(8, round(h * sw / w))
            small = img.scaled(sw, sh, Qt.AspectRatioMode.IgnoreAspectRatio,
                               Qt.TransformationMode.SmoothTransformation).convertToFormat(QImage.Format.Format_Grayscale8)
            bpl, raw = small.bytesPerLine(), bytes(small.constBits())
            gray = b"".join(raw[y * bpl:y * bpl + sw] for y in range(sh))
            self._cropSample.emit(video.find_picture(gray, sw, sh))
        except Exception as e:      # no frame yet, or mpv is going away
            log.debug("crop grab: %s", e)
        finally:
            self._grabbing = False
            self._grab_lock.release()

    @Slot(object)
    def _take_crop(self, sample):
        if self._fit != "crop" or self._dead:
            return
        box = self._crop.feed(sample)
        if box is not None:
            self._move_view(box)

    def _move_view(self, box, animate=True):
        self._view_anim.stop()
        if not animate or box == self._view:
            self._view = self._view_from = self._view_to = box
            self._apply_view()
            return
        self._view_from, self._view_to = self._view, box
        self._view_anim.start()

    @Slot("QVariant")
    def _step_view(self, t):
        t = float(t)
        self._view = tuple(a + (b - a) * t for a, b in zip(self._view_from, self._view_to))
        self._apply_view()

    @Slot()
    def _apply_view(self, *_):
        p = self._player
        if p is None or self._dead:
            return
        if self._grabbing:
            QTimer.singleShot(60, self._apply_view)
            return
        zoom = px = py = 0.0
        if self._view != video.FULL:
            vp = self._prop("video-params") or {}
            dw, dh = int(vp.get("dw") or 0), int(vp.get("dh") or 0)
            zoom, px, py = video.crop_view(self._view, dw, dh, self.width(), self.height())
        if (zoom, px, py) == self._view_set:
            return
        try:
            p["video-zoom"], p["video-pan-x"], p["video-pan-y"] = zoom, px, py
            self._view_set = (zoom, px, py)
        except Exception:
            pass

    @Slot(result="QVariantMap")
    def pictureInfo(self):
        """For the menu: source size, output size, display Hz, dropped frames."""
        p = self._player
        info = {"videoH": 0, "videoW": 0, "hz": 0.0, "dropped": 0, "syncing": False}
        if p is None:
            return info
        try:
            vp = self._prop("video-params") or {}
            info["videoW"], info["videoH"] = int(vp.get("w") or 0), int(vp.get("h") or 0)
            info["hz"] = float(self._prop("display-fps") or 0)
            info["dropped"] = int(self._prop("frame-drop-count") or 0)
            info["syncing"] = bool(self._prop("display-sync-active"))
        except Exception:
            pass
        return info

    @Slot(str, result=bool)
    def thumbnail(self, path, also=""):
        """Save the current frame (video only, no subtitles) as a small JPEG for the library card, on a worker
        thread: the file is there a moment later (the card's URL carries its time, so it reloads). A dark frame (a
        fade, a black screen) is not saved, so it never replaces a good one. Returns whether a grab started.
        `also`: a second file for the same frame (a series: the episode's own picture), "" for none.

        It used to be screenshot-to-file on the GUI thread: a 4K frame written as PNG and read back froze the app
        for ~0.66 s, every time you left the player. Now a software raw grab (GRAB_OPTS, ~50 ms) under _grab_lock,
        so shutdown waits for the grab alone, and the scaling and JPEG off the GUI thread."""
        if self._player is None or self._dead:
            return False
        if not self._grab_lock.acquire(blocking=False):
            return False
        self._grabbing = True
        # how to grab: HDR mode's own window (vo=gpu-next) renders it right and fast, away from Qt's render thread;
        # the render API (vo_libmpv) needs Qt's render thread, so a software grab: swscale is ~10 ms but keeps an
        # HDR frame's PQ curve and BT.2020 colours (flat and grey), zimg converts them (~0.35 s at 1080p)
        if self._native_on:
            opts = {"screenshot-sw": False}
        elif self._video_info.get("family", "sdr") != "sdr":
            opts = {"screenshot-sw": True, "sws-allow-zimg": True}
        else:
            opts = GRAB_OPTS
        threading.Thread(target=self._grab_thumb, args=(self._player, [x for x in (path, also) if x], opts), daemon=True, name="thumb-grab").start()
        return True

    def _grab_thumb(self, p, paths, opts):
        img = None
        try:
            old = {}
            for k, v in opts.items():
                try:
                    old[k] = p[k]
                    p[k] = v
                except Exception:
                    pass
            try:
                r = p.command("screenshot-raw", "video")
            finally:
                for k, v in old.items():
                    try:
                        p[k] = v
                    except Exception:
                        pass
            w, h, stride = int(r["w"]), int(r["h"]), int(r["stride"])
            if r.get("format") in ("bgr0", "bgra") and w and h:
                img = QImage(r["data"], w, h, stride, QImage.Format.Format_RGB32).copy()
        except Exception as e:      # no frame yet, or mpv is going away
            log.debug("thumbnail grab: %s", e)
        finally:
            self._grabbing = False
            self._grab_lock.release()           # mpv may go now: the rest needs only the copy
        if img is None:
            return
        try:
            probe = img.scaled(32, 18, Qt.IgnoreAspectRatio, Qt.SmoothTransformation)
            luma = [QColor(probe.pixel(x, y)).lightness() for x in range(32) for y in range(18)]
            if sum(luma) / len(luma) < 28 or max(luma) - min(luma) < 12:
                return
            small = img.scaledToWidth(min(640, img.width()), Qt.SmoothTransformation)
            for path in paths:
                os.makedirs(os.path.dirname(path), exist_ok=True)
                out = path + ".tmp.jpg"
                if small.save(out, "JPG", 82):
                    os.replace(out, path)
        except Exception as e:
            log.debug("thumbnail save: %s", e)

    @Slot(str, result=bool)
    def screenshot(self, path):
        if self._player is None:
            return False
        try:
            self._player.command("screenshot-to-file", path, "subtitles")
            return True
        except Exception:
            return False
