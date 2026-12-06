"""The player's video info: names the picture of the playing track from what mpv reports.

describe() turns mpv's current-tracks/video and video-params into the labels the player bar and the Video info panel
show: the resolution class (4K, 1080p…), the HDR format (Dolby Vision, HDR10, HLG or SDR), the codec and bit depth,
the frame rate and the mastering peak. Pure functions, so they are tested without a player (tests/test_video.py).
"""
from __future__ import annotations

import math
import re

CODECS = {
    "hevc": "HEVC", "h264": "H.264", "av1": "AV1", "vp9": "VP9", "vp8": "VP8", "mpeg2video": "MPEG-2",
    "mpeg4": "MPEG-4", "vc1": "VC-1", "prores": "ProRes", "theora": "Theora", "mjpeg": "MJPEG", "vvc": "VVC",
}
PRIMARIES = {"bt.2020": "BT.2020", "bt.709": "BT.709", "display-p3": "Display P3", "dci-p3": "DCI-P3",
             "bt.601-525": "BT.601", "bt.601-625": "BT.601", "bt.470m": "BT.470M"}
TRANSFERS = {"pq": "PQ", "hlg": "HLG", "bt.1886": "BT.1886", "srgb": "sRGB", "linear": "Linear",
             "gamma2.2": "Gamma 2.2", "gamma2.4": "Gamma 2.4"}


def resolution(w: int, h: int) -> str:
    """The class people know a picture by. Wide films (1920 x 800) still count as 1080p, so both sides are checked."""
    if w >= 7600 or h >= 4300:
        return "8K"
    if w >= 3800 or h >= 2100:
        return "4K"
    if w >= 2500 or h >= 1400:
        return "1440p"
    if w >= 1880 or h >= 1060:
        return "1080p"
    if w >= 1260 or h >= 700:
        return "720p"
    if h >= 560:
        return "576p"
    if h >= 440 or w >= 800:
        return "480p"
    if w and h:
        return "SD"
    return ""


def fps_text(fps: float) -> str:
    """23.976, 24, 29.97, 59.94: three decimals at most, no trailing zeros."""
    if not fps or fps <= 0:
        return ""
    t = f"{fps:.3f}".rstrip("0").rstrip(".")
    return t


def bit_depth(pixfmt: str) -> int:
    """From the decoder's pixel format: p010 / yuv420p10le are 10-bit, p016 / yuv420p12le 12-bit."""
    f = (pixfmt or "").lower()
    if f in ("p010", "p210", "p410", "y210", "x2rgb10", "x2bgr10") or re.search(r"p10(le|be)?$", f):
        return 10
    if re.search(r"p12(le|be)?$", f) or f in ("p012", "p212", "p412"):
        return 12
    if f in ("p016", "p216", "p416") or re.search(r"p16(le|be)?$", f):
        return 16
    return 8


def hdr_format(track: dict, params: dict) -> tuple[str, str]:
    """(name, family): Dolby Vision from the track's profile, then the transfer: PQ is HDR10, HLG is HLG."""
    dv = track.get("dolby-vision-profile")
    if dv:
        return "Dolby Vision", "dv"
    gamma = (params.get("gamma") or "").lower()
    if gamma == "pq":
        return "HDR10", "hdr"
    if gamma == "hlg":
        return "HLG", "hlg"
    return "SDR", "sdr"


def describe(track: dict, params: dict) -> dict:
    """Everything the player shows about the picture, or {} when there is no video (an audio file)."""
    track, params = track or {}, params or {}
    w = int(params.get("w") or track.get("demux-w") or 0)
    h = int(params.get("h") or track.get("demux-h") or 0)
    if not (w and h):
        return {}
    codec = (track.get("codec") or "").lower()
    hdr, family = hdr_format(track, params)
    fps = float(track.get("demux-fps") or 0.0)
    peak = float(params.get("max-luma") or params.get("max-cll") or 0.0) if family != "sdr" else 0.0
    prim = (params.get("primaries") or "").lower()
    trc = (params.get("gamma") or "").lower()
    colors = " · ".join(x for x in (PRIMARIES.get(prim, prim.upper()), TRANSFERS.get(trc, trc.upper())) if x)
    dv = track.get("dolby-vision-profile")
    return {
        "label": resolution(w, h),
        "w": w, "h": h, "size": f"{w}×{h}",
        "fps": fps, "fpsText": fps_text(fps),
        "codec": CODECS.get(codec, codec.upper()),
        "profile": track.get("codec-profile") or "",
        "depth": bit_depth(params.get("hw-pixelformat") or params.get("pixelformat") or ""),
        "hdr": hdr, "family": family,
        "dvProfile": int(dv) if dv else 0,
        "colors": colors,
        "peak": int(round(peak)),
        "bitrate": float(track.get("demux-bitrate") or 0.0),
    }


def decoder_name(hwdec: str) -> str:
    """mpv's hwdec-current as people say it: the GPU's video engine, or the CPU."""
    h = (hwdec or "").lower()
    if not h or h == "no":
        return "CPU"
    base = h.replace("-copy", "")
    names = {"nvdec": "NVIDIA NVDEC", "cuda": "NVIDIA CUDA", "d3d11va": "Direct3D 11", "dxva2": "DXVA2",
             "d3d12va": "Direct3D 12", "vulkan": "Vulkan", "videotoolbox": "VideoToolbox", "vaapi": "VA-API",
             "qsv": "Intel Quick Sync", "amf": "AMD AMF"}
    return names.get(base, base.upper())


# ---- HDR / RTX mode: mpv draws in a window of its own (gpu-next on Direct3D 11) ------------------------------------
# The render API draws into Qt's 8-bit OpenGL surface, so HDR can only reach the screen from mpv's own window, and the
# RTX Video filters (d3d11vpp) need Direct3D 11 frames. See mpvitem.MpvVideo.nativeOutput.

def rtx_scale(src_w: int, src_h: int, screen_w: int, screen_h: int) -> float:
    """How much RTX Video Super Resolution should enlarge the picture: to fill the screen, at most 4x.
    0 when the video is already about as big as the screen (nothing to gain)."""
    if not (src_w and src_h and screen_w and screen_h):
        return 0.0
    s = min(screen_w / src_w, screen_h / src_h, 4.0)
    return round(s, 3) if s >= 1.2 else 0.0


def rtx_filter(upscale: bool, to_hdr: bool, scale: float, family: str) -> str:
    """mpv's video filter for the RTX Video options, or "" for none.
    RTX Video HDR turns SDR into HDR10, so it is skipped for a video that is already HDR. It wants 10-bit
    frames (x2bgr10); with nv12 the driver refuses."""
    opts = []
    if upscale and scale:
        opts += [f"scale={scale:g}", "scaling-mode=nvidia"]
    if to_hdr and family == "sdr":
        opts += ["nvidia-true-hdr", "format=x2bgr10"]
    return "d3d11vpp=" + ":".join(opts) if opts else ""


def output_kind(native: bool, family: str, target_gamma: str, rtx_hdr: bool) -> str:
    """What reaches the screen, for the Video info panel's "On screen" row:
    sdr, tonemapped (HDR video on an SDR surface), hdr (HDR10 out), rtxhdr (SDR made HDR by RTX Video HDR),
    or hdroff (HDR mode is on but Windows HDR is off, so mpv tone-maps)."""
    hdr_out = native and (target_gamma or "").lower() == "pq"
    if hdr_out:
        return "rtxhdr" if rtx_hdr and family == "sdr" else "hdr"
    if family == "sdr":
        return "sdr"
    return "hdroff" if native else "tonemapped"


# -- picture size: fit, fill, stretch, original, or crop the black bars ------------------------------------------
FIT_MODES = ("fit", "fill", "stretch", "original", "crop")


def fit_options(mode: str) -> dict:
    """mpv options for a picture size. "crop" starts like fit: MpvVideo then zooms onto the picture (crop_view)."""
    return {"keepaspect": mode != "stretch",
            "panscan": 1.0 if mode == "fill" else 0.0,
            "video-unscaled": mode == "original"}


def find_picture(gray: bytes, w: int, h: int, level: int = 40) -> tuple[float, float, float, float] | None:
    """Where the picture is inside a frame with black bars burned in, from a small grey copy of it (one byte a pixel,
    w x h): (left, top, right, bottom) as fractions of the frame. None when it can't tell: a black or very dark frame,
    or "picture" so thin it is more likely a bright line in a dark scene.
    A row or column is picture when more than 1.5 % of it is brighter than `level` (bars are not pure black after
    compression). The box grows by one sample on each side, so a soft edge is never cut."""
    if w < 8 or h < 8 or len(gray) < w * h:
        return None
    need_r, need_c = max(2, w * 0.015), max(2, h * 0.015)
    rows = [sum(1 for v in gray[y * w:(y + 1) * w] if v > level) > need_r for y in range(h)]
    if not any(rows):
        return None
    top = rows.index(True)
    bottom = h - 1 - rows[::-1].index(True)
    cols = [sum(1 for y in range(top, bottom + 1) if gray[y * w + x] > level) > need_c for x in range(w)]
    if not any(cols):
        return None
    left = cols.index(True)
    right = w - 1 - cols[::-1].index(True)
    top, left = max(0, top - 1), max(0, left - 1)
    bottom, right = min(h - 1, bottom + 1), min(w - 1, right + 1)
    box = (left / w, top / h, (right + 1) / w, (bottom + 1) / h)
    if box[2] - box[0] < 0.3 or box[3] - box[1] < 0.3:
        return None
    # bars thinner than 1.5 % are noise or a soft edge: keep that side whole
    return (box[0] if box[0] > 0.015 else 0.0, box[1] if box[1] > 0.015 else 0.0,
            box[2] if box[2] < 0.985 else 1.0, box[3] if box[3] < 0.985 else 1.0)


FULL = (0.0, 0.0, 1.0, 1.0)


class CropTracker:
    """Decides which part of the frame to show from find_picture's samples, so the crop never cuts the picture:
    a sample that reaches past the shown box (an IMAX scene opening up to the full frame) widens it at once;
    a smaller box needs `settle` samples in a row that agree (a dark scene can hide the picture's edge).
    feed() returns the new box when it changes, else None. reset() for a new video."""

    def __init__(self, settle: int = 3):
        self.settle = settle
        self.reset()

    def reset(self):
        self.box = FULL
        self._cand, self._count = None, 0

    @staticmethod
    def _near(a, b, tol=0.01):
        return all(abs(x - y) <= tol for x, y in zip(a, b))

    def feed(self, sample):
        if sample is None:
            return None
        cur = self.box
        wider = (sample[0] < cur[0] - 0.01, sample[1] < cur[1] - 0.01,
                 sample[2] > cur[2] + 0.01, sample[3] > cur[3] + 0.01)
        if any(wider):
            new = (min(cur[0], sample[0]), min(cur[1], sample[1]), max(cur[2], sample[2]), max(cur[3], sample[3]))
            self.box, self._cand, self._count = new, None, 0
            return new
        if self._near(sample, cur):
            self._cand, self._count = None, 0
            return None
        if self._cand is not None and self._near(sample, self._cand):
            self._count += 1
        else:
            self._cand, self._count = sample, 1
        if self._count >= self.settle:
            self.box, self._cand, self._count = self._cand, None, 0
            return self.box
        return None


def crop_view(box, dw: int, dh: int, sw: float, sh: float) -> tuple[float, float, float]:
    """mpv's video-zoom (log2), video-pan-x and video-pan-y that make `box` (fractions of the dw x dh picture) fill a
    sw x sh stage as fit would show it alone. Zooming rather than video-crop keeps screenshots whole, so the
    tracker still sees the picture grow back."""
    if not (dw and dh and sw and sh) or box is None:
        return 0.0, 0.0, 0.0
    l, t, r, b = box
    bw, bh = (r - l) * dw, (b - t) * dh
    if bw <= 0 or bh <= 0:
        return 0.0, 0.0, 0.0
    s0 = min(sw / dw, sh / dh)          # fit, whole frame
    s1 = min(sw / bw, sh / bh)          # fit, the box alone
    zoom = math.log2(s1 / s0)
    return round(zoom, 4), round(0.5 - (l + r) / 2, 4), round(0.5 - (t + b) / 2, 4)
