"""Sheets of small pictures along a video (deck/strip.py): what a phone may ask for, and what it gets."""
import io
from fractions import Fraction

import av
import pytest

from p2pstream.deck import strip


def _clip(path, seconds=12, size=(320, 136), fps=10):
    """A clip whose picture gets brighter with time, a key frame every second."""
    with av.open(str(path), "w") as out:
        vs = out.add_stream("mpeg4", rate=fps)
        vs.width, vs.height, vs.pix_fmt = size[0], size[1], "yuv420p"
        vs.gop_size = fps
        for i in range(seconds * fps):
            f = av.VideoFrame(size[0], size[1], "yuv420p")
            luma = 16 + int(200 * i / (seconds * fps))
            f.planes[0].update(bytes([luma]) * (f.planes[0].line_size * size[1]))
            for p in f.planes[1:]:
                p.update(bytes([128]) * (p.line_size * (size[1] // 2)))
            f.pts, f.time_base = i, Fraction(1, fps)
            for pkt in vs.encode(f):
                out.mux(pkt)
        for pkt in vs.encode(None):
            out.mux(pkt)
    return str(path)


def _open(jpeg):
    with av.open(io.BytesIO(jpeg), format="mjpeg") as c:
        return next(c.decode(video=0))


def test_what_a_phone_may_ask_for():
    assert strip.ok(0, 1000, 25) and strip.ok(500, 0, 1) and strip.ok(0, 200, 2)
    for bad in [(-1, 1000, 5), (0, 1000, 0), (0, 1000, 26), (0, 199, 2), (0, -1, 1), (0, 4_000_000, 25),
                (0.5, 1000, 5), ("0", 1000, 5), (True, 1000, 5)]:
        assert not strip.ok(*bad), bad
    assert strip.parse("1500-3000-20") == (1500, 3000, 20)
    for bad in ["", "1-2", "1-2-3-4", "a-b-c", "1--3", "0-1000-26", "-1-1000-5", "1.5-1000-5", "0-1000-5/..", "9" * 10 + "-1000-5"]:
        assert strip.parse(bad) is None, bad


def test_a_picture_keeps_the_videos_shape():
    assert strip.tile_size(1920, 1080) == (160, 90)
    assert strip.tile_size(1920, 800) == (160, 66)
    assert strip.tile_size(1080, 1920) == (90, 160)
    assert strip.tile_size(0, 0)[0] == strip.TILE


def test_a_sheet_is_the_moments_asked_for_in_rows_of_five(tmp_path):
    clip = _clip(tmp_path / "clip.mp4")
    wide = _open(strip.sheet(clip, 500, 1000, 12))           # 12 pictures: 5 + 5 + 2, the rest of the last row black
    assert (wide.width, wide.height) == (5 * 160, 3 * 68)
    y = bytes(wide.reformat(format="gray").planes[0])
    line = wide.reformat(format="gray").planes[0].line_size
    first, last = y[34 * line + 80], y[(2 * 68 + 34) * line + 160 + 80]          # picture 0, and picture 11
    assert last > first + 80                                  # later in the clip = brighter: the right moments, in order
    one = _open(strip.sheet(clip, 3000, 0, 1))
    assert (one.width, one.height) == (160, 68)
    few = _open(strip.sheet(clip, 0, 2000, 3))                # fewer than a row: no empty places beside them
    assert (few.width, few.height) == (3 * 160, 68)
    past = _open(strip.sheet(clip, 11000, 5000, 4))           # moments past the end: the last picture stands in
    assert (past.width, past.height) == (4 * 160, 68)


def test_sheets_are_kept_and_a_file_that_cannot_be_cut_is_not_tried_again(tmp_path, monkeypatch):
    clip = _clip(tmp_path / "clip.mp4", seconds=4)
    s = strip.Strips()
    a = s.get(clip, 0, 1000, 4)
    assert a and a.startswith(b"\xff\xd8")
    calls = []
    monkeypatch.setattr(strip, "sheet", lambda *x: calls.append(x) or b"")
    assert s.get(clip, 0, 1000, 4) is a and not calls           # from memory
    assert s.get("", 0, 1000, 4) is None and s.get(clip, 0, 1000, 99) is None
    monkeypatch.undo()
    junk = tmp_path / "junk.mkv"
    junk.write_bytes(b"not a video at all" * 100)
    assert s.get(str(junk), 0, 1000, 4) is None
    monkeypatch.setattr(strip, "sheet", lambda *x: pytest.fail("tried again"))
    assert s.get(str(junk), 1000, 1000, 4) is None


def test_a_paired_phone_gets_a_sheet_from_the_cover_server_and_nobody_else(tmp_path):
    """The whole way: a phone pairs, the state names the sheets' address, the PC cuts one from a file that is all
    there; a wrong key, a file that is not all there, music and nonsense get 404."""
    import urllib.error
    import urllib.request

    from p2pstream.deck.host import LibraryHost
    from p2pstream.deck.phones import PhoneBook
    from p2pstream.deck.server import DeckServer, Info
    from test_deck import FakeHost, Phone

    clip = _clip(tmp_path / "clip.mp4", seconds=6)

    class Lib:
        lessons = {"vid": object(), "song": object(), "part": object()}
        cover_dir = str(tmp_path / "covers")

        def is_music(self, lid):
            return lid == "song"

        def file_on_disk(self, lid, index=-1):
            return clip if lid in ("vid", "song") and index in (-1, 2) else ""

    book = PhoneBook(str(tmp_path / "book"))
    host = LibraryHost(Lib(), book)
    assert host.strip("vid", "500-1000-5").startswith(b"\xff\xd8")
    assert host.strip("vid:2", "500-1000-5") and host.strip("vid:3", "500-1000-5") is None
    for key, spec in [("song", "500-1000-5"), ("part", "500-1000-5"), ("nope", "500-1000-5"), ("vid", "500-1000-99"),
                      ("vid", "x"), ("vid:x", "500-1000-5"), ("vid:" + "9" * 7, "500-1000-5")]:
        assert host.strip(key, spec) is None, (key, spec)

    class Front(FakeHost):                       # the server's other questions are not this test's
        def strip(self, key, spec):
            return host.strip(key, spec)

    srv = DeckServer(book, Info("Test PC", "1.34.0", 13400), Front(), port=0, bind="127.0.0.1")
    assert srv.start(), srv.error
    try:
        offer = srv.new_offer()
        p = Phone(srv.port)
        assert p.pair(offer.code, offer.k)["t"] == "paired"
        st = p.wait("state")
        base = st["strip"]
        assert base.startswith("http://127.0.0.1:") and "/s/" in base and base == st["covers"].replace("/c/", "/s/", 1)
        with urllib.request.urlopen(base + "vid/500-1000-5", timeout=20) as f:
            body = f.read()
            assert f.headers["Content-Type"] == "image/jpeg"
        pic = _open(body)
        assert (pic.width, pic.height) == (5 * 160, 68)
        key = base.rstrip("/").rsplit("/", 1)[1]
        for bad in [base + "part/500-1000-5", base + "song/500-1000-5", base + "vid/500-1000-99", base + "vid/",
                    base.replace(key, "x" * len(key)) + "vid/500-1000-5", base + "vid/500-1000-5/more"]:
            with pytest.raises(urllib.error.HTTPError) as e:
                urllib.request.urlopen(bad, timeout=10)
            assert e.value.code == 404, bad
        p.close()
    finally:
        srv.stop()


def test_the_pcs_own_player_gets_its_sheets_from_the_same_cutter(tmp_path):
    """filmstrip.py: the address QML asks at, and the image provider behind it (the player's seek bar)."""
    from PySide6.QtCore import QSize

    from p2pstream import filmstrip

    path = str(tmp_path / "clip.mp4")
    _clip(path)

    class Lib:
        music, whole = False, True

        def is_music(self, lid):
            return self.music

        def file_on_disk(self, lid, index=-1):
            return path if self.whole and lid == "a" * 40 and index in (-1, 2) else ""

        def current_video(self, lid):
            return 2

    lib, lid = Lib(), "a" * 40
    assert filmstrip.source(lib, lid) == f"image://strip/{lid}:2"
    assert filmstrip.source(lib, "") == ""
    lib.music = True
    assert filmstrip.source(lib, lid) == ""                      # an album has no pictures
    lib.music, lib.whole = False, False
    assert filmstrip.source(lib, lid) == ""                      # not all of it is here yet
    lib.whole = True

    assert filmstrip.parse(f"{lid}:2/500-1000-10") == (lid, 2, (500, 1000, 10))
    for bad in ("", lid, f"{lid}/500-1000-10", f"{lid}:x/500-1000-10", f"{lid}:2/nonsense", f"{lid}:2/0-1000-99"):
        assert filmstrip.parse(bad) is None

    p = filmstrip.StripProvider(lib)
    size = QSize()
    img = p.requestImage(f"{lid}:2/500-1000-10", size, QSize())
    w, h = strip.tile_size(320, 136)
    assert (img.width(), img.height()) == (w * 5, h * 2) and (size.width(), size.height()) == (w * 5, h * 2)
    assert p.requestImage(f"{lid}:7/500-1000-10", QSize(), QSize()).isNull()     # a file that is not here
    assert p.requestImage("nonsense", QSize(), QSize()).isNull()
