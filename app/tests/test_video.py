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
