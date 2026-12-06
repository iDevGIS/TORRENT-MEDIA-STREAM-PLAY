"""The player's video info (video.py): naming the picture from mpv's track and video-params."""
from p2pstream import video


def test_hdr10_4k_hevc():
    # what mpv reports for a UHD HDR10 file (an HEVC Main 10 test clip with 1000-nit mastering)
    track = {"codec": "hevc", "codec-profile": "Main 10", "demux-w": 3840, "demux-h": 2160, "demux-fps": 23.976023976}
    params = {"w": 3840, "h": 2160, "pixelformat": "cuda", "hw-pixelformat": "p010", "primaries": "bt.2020",
              "gamma": "pq", "max-luma": 1000.0, "max-cll": 1000.0}
    d = video.describe(track, params)
    assert (d["label"], d["hdr"], d["family"], d["codec"], d["depth"]) == ("4K", "HDR10", "hdr", "HEVC", 10)
    assert (d["size"], d["fpsText"], d["colors"], d["peak"]) == ("3840×2160", "23.976", "BT.2020 · PQ", 1000)


def test_dolby_vision_hlg_and_sdr():
    dv = video.describe({"codec": "hevc", "dolby-vision-profile": 8, "demux-fps": 24.0},
                        {"w": 3840, "h": 1600, "pixelformat": "p010", "primaries": "bt.2020", "gamma": "pq"})
    assert (dv["hdr"], dv["family"], dv["dvProfile"], dv["label"], dv["fpsText"]) == ("Dolby Vision", "dv", 8, "4K", "24")
    hlg = video.describe({"codec": "hevc"}, {"w": 1920, "h": 1080, "primaries": "bt.2020", "gamma": "hlg"})
    assert (hlg["hdr"], hlg["family"]) == ("HLG", "hlg")
    sdr = video.describe({"codec": "h264", "demux-fps": 25.0, "demux-bitrate": 7162708},
                         {"w": 1920, "h": 1080, "pixelformat": "nv12", "primaries": "bt.709", "gamma": "bt.1886"})
    assert (sdr["hdr"], sdr["peak"], sdr["depth"], sdr["codec"], sdr["colors"]) == ("SDR", 0, 8, "H.264", "BT.709 · BT.1886")
    assert video.describe({}, {}) == {}          # an audio file: no picture


def test_resolution_classes_and_names():
    # wide films are cropped in height, so the width decides
    assert video.resolution(1920, 800) == "1080p" and video.resolution(3840, 1608) == "4K"
    assert [video.resolution(*s) for s in ((7680, 4320), (2560, 1440), (1280, 720), (720, 576), (640, 480), (320, 240))] \
        == ["8K", "1440p", "720p", "576p", "480p", "SD"]
    assert video.fps_text(29.97002997) == "29.97" and video.fps_text(60.0) == "60" and video.fps_text(0) == ""
    assert video.bit_depth("yuv420p10le") == 10 and video.bit_depth("yuv420p12le") == 12 and video.bit_depth("nv12") == 8
    assert video.decoder_name("nvdec") == "NVIDIA NVDEC" and video.decoder_name("d3d11va-copy") == "Direct3D 11"
    assert video.decoder_name("no") == "CPU"


def test_rtx_filter_and_output():
    # 1080p on a 4K screen doubles; 4K on 4K gains nothing; 480p on 4K stops at 4x
    assert video.rtx_scale(1920, 1080, 3840, 2160) == 2.0
    assert video.rtx_scale(3840, 2160, 3840, 2160) == 0.0 and video.rtx_scale(640, 480, 3840, 2160) == 4.0
    assert video.rtx_filter(True, False, 2.0, "sdr") == "d3d11vpp=scale=2:scaling-mode=nvidia"
    assert video.rtx_filter(True, True, 2.0, "sdr") == "d3d11vpp=scale=2:scaling-mode=nvidia:nvidia-true-hdr:format=x2bgr10"
    assert video.rtx_filter(False, True, 2.0, "hdr") == ""        # already HDR
    assert video.rtx_filter(True, False, 0.0, "sdr") == ""        # nothing to enlarge
    assert video.output_kind(False, "hdr", "", False) == "tonemapped"
    assert video.output_kind(True, "hdr", "pq", False) == "hdr"
    assert video.output_kind(True, "sdr", "pq", True) == "rtxhdr"
    assert video.output_kind(True, "hdr", "bt.1886", False) == "hdroff"
    assert video.output_kind(True, "sdr", "bt.1886", False) == "sdr"


def _frame(w, h, box, level=180, noise=12):
    """A small grey frame: black bars (with a little compression noise) around a bright picture at `box` (pixels)."""
    l, t, r, b = box
    return bytes(level if l <= x < r and t <= y < b else (noise if (x * 7 + y * 3) % 11 == 0 else 0)
                 for y in range(h) for x in range(w))


def test_crop_black_bars():
    # a 2.39 scene burned into a 1.90 IMAX frame: bars above and below only
    w, h = 192, 101
    box = video.find_picture(_frame(w, h, (0, 10, w, 91)), w, h)
    assert box[0] == 0.0 and box[2] == 1.0
    assert 0.08 < box[1] < 0.1 and 0.9 < box[3] < 0.92        # one sample of slack, never into the picture
    # bars on all four sides; a black frame or a thin bright line in the dark tells nothing
    assert video.find_picture(_frame(w, h, (20, 10, 172, 91)), w, h)[0] > 0.09
    assert video.find_picture(bytes(w * h), w, h) is None
    assert video.find_picture(_frame(w, h, (0, 50, w, 53)), w, h) is None
    # a frame with no bars is shown whole
    assert video.find_picture(_frame(w, h, (0, 0, w, h)), w, h) == video.FULL

    # the tracker: a smaller box needs 3 samples that agree; a wider one (IMAX opens up) applies at once
    t = video.CropTracker()
    scope = (0.0, 0.1, 1.0, 0.9)
    assert t.feed(scope) is None and t.feed(None) is None and t.feed(scope) is None
    assert t.feed(scope) == scope
    assert t.feed((0.0, 0.105, 1.0, 0.9)) is None             # within 1 %: no jitter
    assert t.feed((0.0, 0.0, 1.0, 1.0)) == video.FULL           # the full frame again, at once
    t.feed(scope); t.feed((0.0, 0.3, 1.0, 0.7)); t.feed(scope)  # a dark scene in between restarts the count
    assert t.box == video.FULL and t.feed(scope) is None and t.feed(scope) == scope

    # the view: a 1.90 frame with a 2.39 picture on a 2.25 stage zooms until the picture fills the width
    zoom, px, py = video.crop_view((0.0, 0.1, 1.0, 0.9), 1920, 1012, 2250, 1000)
    s0, s1 = min(2250 / 1920, 1000 / 1012), min(2250 / 1920, 1000 / (0.8 * 1012))
    assert abs(2 ** zoom - s1 / s0) < 0.001 and (px, py) == (0.0, 0.0)
    assert video.crop_view((0.0, 0.0, 0.5, 1.0), 1000, 1000, 500, 1000)[1] == 0.25   # pan to the left half
    assert video.crop_view(video.FULL, 1920, 1080, 1920, 1080) == (0.0, 0.0, 0.0)
    assert video.fit_options("fill")["panscan"] == 1.0 and video.fit_options("stretch")["keepaspect"] is False
    assert video.fit_options("crop") == video.fit_options("fit")
