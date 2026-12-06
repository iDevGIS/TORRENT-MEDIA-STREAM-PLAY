"""The player's video info: names the picture of the playing track from what mpv reports.

describe() turns mpv's current-tracks/video and video-params into the labels the player bar and the Video info panel
show: the resolution class (4K, 1080p…), the HDR format (Dolby Vision, HDR10, HLG or SDR), the codec and bit depth,
the frame rate and the mastering peak. Pure functions, so they are tested without a player (tests/test_video.py).
"""
from __future__ import annotations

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
