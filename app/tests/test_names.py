"""Titles cleaned up from torrent and file names (names.pretty_title)."""
from p2pstream.names import pretty_title


def test_release_names_become_titles():
    cases = {
        # name, year, then the format and who made the release: the badges show the format already
        "Sintel.2010.2160p.UHD.BluRay.x265.10bit.HDR.DTS-HD.MA.5.1-GROUP.mkv": "Sintel (2010)",
        "Big.Buck.Bunny.(2008).DV.HDR.4K.2160p.REMUX.TrueHD.7.1.Atmos_GROUP@Site.mkv": "Big Buck Bunny (2008)",
        "Tears_of_Steel_2012_1080p_h264": "Tears of Steel (2012)",
        "Cosmos.Laundromat.2015.1080p.WEB-DL.mkv": "Cosmos Laundromat (2015)",
        # a number in the title is not the year; a title that is a number stays
        "Spring.2049.2019.2160p.WEB.H265-GRP": "Spring 2049 (2019)",
        "1917.2019.1080p.BluRay.x264": "1917 (2019)",
        # series keep their episode
        "Open.Movie.Show.S01E02.Pilot.1080p.WEB-DL.DDP5.1.H.264-GRP": "Open Movie Show · S01E02",
        "[Group] Agent 327 - 05 (1080p) [ABCD1234].mkv": "Agent 327 - 05",
        "Artist - Album (2020) [FLAC 24-96]": "Artist - Album (2020)",
        # who made it, in front in curly brackets
        "{Open Encodes}_Spring.(2019).1080p.BluRay.x265.mkv": "Spring (2019)",
    }
    for name, title in cases.items():
        assert pretty_title(name) == title, name


def test_ordinary_names_stay():
    for name in ("Big Buck Bunny", "My Lecture 2024 - Part 1", "HDR Test Clip", "4K Nature Relaxation",
                 "ubuntu-24.04-desktop-amd64.iso", "004. Title - Artist"):
        assert pretty_title(name) == name
    assert pretty_title("Clip.mp4") == "Clip"
    assert pretty_title("") == ""
