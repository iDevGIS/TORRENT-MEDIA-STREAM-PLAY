"""TMSP Deck's transcoded HLS (deck/hls.py): segments that line up across levels and restarts, so a phone can
switch levels between any two of them, an encode that waits for the phone, and the play command's `quality`."""
import os
import threading
import time
import urllib.request
from fractions import Fraction

import libtorrent as lt
import pytest

from p2pstream.deck import hls
from p2pstream.deck.host import LibraryHost
from p2pstream.deck.phones import PhoneBook
from p2pstream.deck.server import DeckServer
from p2pstream.deck.session import Info
from p2pstream.engine.library import Library
from p2pstream.engine.session import make_session
from test_deck import OFF, Phone, _until


@pytest.fixture(scope="module")
def clip(tmp_path_factory):
    """60 s of 1280x720 at 23.976 fps with a tone, made by libmpv itself (no ffmpeg.exe needed)."""
    import mpv
    out = str(tmp_path_factory.mktemp("hls") / "clip.mp4")
    p = mpv.MPV(o=out, of="mp4", ovc="libx264", ovcopts="preset=ultrafast", oac="aac", vo="lavc", ao="lavc",
                audio_files="av://lavfi:sine=frequency=440:duration=60", terminal=False)
    p.play("av://lavfi:testsrc2=size=1280x720:rate=24000/1001:duration=60")
    p.wait_for_playback(timeout=120)
    p.terminate()
    return out


def test_levels_never_bigger_than_the_picture():
    assert [lv[0] for lv in hls.ladder(3840, 2160)] == ["1080", "720", "480", "360"]
    assert [lv[0] for lv in hls.ladder(1920, 800)] == ["1080", "720", "480", "360"]     # a wide film is 1080p
    assert [lv[0] for lv in hls.ladder(1280, 534)] == ["720", "480", "360"]
    assert [lv[0] for lv in hls.ladder(320, 240)] == ["360"]
    assert hls.frame_rate(23.976024627685547) == Fraction(24000, 1001)
    assert hls.frame_rate(24.0094) == 24                       # an average near 24
    assert hls.frame_rate(25.0) == 25 and hls.frame_rate(29.97) == Fraction(30000, 1001)
    assert hls.frame_rate(None) == 24 and hls.frame_rate(120.0) == 60
    assert hls.fit(3840, 1608, 1280, 720) == (1280, 536) and hls.fit(1440, 1080, 1280, 720) == (960, 720)


def _pmt(data: bytes) -> tuple[list[tuple[int, int]], bool]:
    """(stream type, PID) of a TS segment's PMT, and whether its CRC holds."""
    for i in range(0, len(data) - 187, 188):
        pid = ((data[i + 1] & 0x1F) << 8) | data[i + 2]
        if pid in (0, 0x1FFF) or not data[i + 1] & 0x40:
            continue
        p = i + 4 + (1 + data[i + 4] if data[i + 3] & 0x20 else 0)
        p += 1 + data[p]
        if data[p] != 0x02:
            continue
        end = p + 3 + (((data[p + 1] & 0x0F) << 8) | data[p + 2]) - 4
        q = p + 12 + (((data[p + 10] & 0x0F) << 8) | data[p + 11])
        out = []
        while q + 5 <= end:
            out.append((data[q], ((data[q + 1] & 0x1F) << 8) | data[q + 2]))
            q += 5 + (((data[q + 3] & 0x0F) << 8) | data[q + 4])
        return out, hls._crc32_mpeg(data[p:end]) == int.from_bytes(data[end:end + 4], "big")
    return [], False


def _get(url: str) -> bytes:
    with urllib.request.urlopen(url, timeout=60) as f:
        return f.read()


def test_segments_line_up_across_levels_and_restarts(clip, tmp_path):
    info = hls.probe(clip)
    assert info and info["video"] and info["audio"] and (info["width"], info["height"]) == (1280, 720)
    assert abs(info["duration"] - 60) < 0.2 and not info["hdr"]
    h = hls.Hls(clip, info, str(tmp_path / "work"))
    srv = hls.HlsServer(h, "127.0.0.1")
    try:
        d = h.describe(srv.base)
        assert [lv["id"] for lv in d["levels"]] == ["720", "480", "360", "audio"]
        assert d["seg"] == pytest.approx(h.gop / h.fps) and abs(d["seg"] - 4) < 0.01 and d["count"] == 15
        assert "#EXT-X-ENDLIST" in _get(srv.base + "/720.m3u8").decode() and "480.m3u8" in _get(srv.base + "/index.m3u8").decode()
        # 0 and 1 at 720 (one encode), 2 at 480 and 3 at 720 (each a new encode that seeks), as a phone switching
        plan = [("720", 0), ("720", 1), ("480", 2), ("720", 3)]
        for level, n in plan:
            data = _get(f"{srv.base}/{level}/{n}.ts")
            kinds, crc = _pmt(data)
            assert crc and sorted(kinds) == [(0x0F, hls.AUDIO_PID), (0x1B, hls.VIDEO_PID)], (level, n, kinds)
            (tmp_path / f"{n}.ts").write_bytes(data)
        with pytest.raises(OSError):
            _get(f"{srv.base}/1080/0.ts")                       # never bigger than the picture
        with pytest.raises(OSError):
            _get(f"{srv.base}/720/15.ts")                       # past the end
        assert h.sent > 0 and h.level_now == "720"
    finally:
        srv.stop()

    # the four segments as one playlist, the way a phone's player reads them: no broken frames, the size changes
    # exactly where a segment from another level begins
    m3u = ["#EXTM3U", "#EXT-X-VERSION:3", "#EXT-X-TARGETDURATION:5", "#EXT-X-PLAYLIST-TYPE:VOD"]
    for n in range(4):
        m3u += [f"#EXTINF:{h.seg:.6f},", f"{n}.ts"]
    (tmp_path / "mix.m3u8").write_text("\n".join(m3u + ["#EXT-X-ENDLIST", ""]))
    import mpv
    bad, sizes = [], []
    p = mpv.MPV(vo="null", ao="null", ao_null_untimed=True, untimed=True, terminal=False, loglevel="warn",
                demuxer_lavf_o="allowed_extensions=ALL",
                log_handler=lambda lvl, comp, msg: bad.append(msg) if lvl in ("error", "fatal") else None)
    p.observe_property("video-params", lambda _n, v: v and sizes.append((p.time_pos or 0.0, v["h"])))
    try:
        p.play(str(tmp_path / "mix.m3u8"))
        p.wait_for_playback(timeout=60)
    finally:
        p.terminate()
    assert not bad, bad[:5]
    heights = [s[1] for s in sizes]
    assert [heights[0]] + [b for a, b in zip(heights, heights[1:]) if a != b] == [720, 480, 720]
    switch = [sizes[i][0] for i in range(1, len(sizes)) if sizes[i][1] != sizes[i - 1][1]]
    assert switch[0] == pytest.approx(2 * h.seg, abs=0.2) and switch[1] == pytest.approx(3 * h.seg, abs=0.2)


def test_the_encode_waits_for_the_phone_and_is_cleared_after(clip, tmp_path, monkeypatch):
    monkeypatch.setattr(hls, "AHEAD", 2)            # a test picture encodes so fast that 5 is past the end at once
    h = hls.Hls(clip, hls.probe(clip), str(tmp_path / "work"))
    srv = hls.HlsServer(h, "127.0.0.1")
    try:
        assert _get(f"{srv.base}/720/0.ts")
        _until(lambda: h.run.paused, 20)
        time.sleep(0.5)
        assert not h.run.ended and h.run.next < h.count - 3      # it stopped a few segments past the phone
        t = time.monotonic()
        assert _get(f"{srv.base}/720/1.ts") and time.monotonic() - t < 1   # already made
        assert _get(f"{srv.base}/720/4.ts") and not h.run.paused            # asked for more: it goes on
        assert _get(f"{srv.base}/audio/13.ts")                   # the sound alone, from its own encode
        kinds, crc = _pmt(_get(f"{srv.base}/audio/14.ts"))       # the last one, closed when the encode ends
        assert crc and [k for k, _ in kinds] == [0x0F]
    finally:
        srv.stop()
    _until(lambda: not os.path.exists(h.dir), 15)


def test_two_requests_at_two_levels_dont_restart_the_encode_for_each_other(tmp_path, monkeypatch):
    starts = []

    class Stuck:            # an encode waiting on pieces the PC doesn't have yet: it makes nothing
        def __init__(self, h, level, start, placebo=True):
            self.level, self.start, self.next, self.placebo = level, start, start, placebo
            self.ended = self.failed = self.paused = False
            starts.append((level, start))

        def poll(self):
            return []

        def stop(self):
            self.ended = True

        def set_paused(self, on):
            self.paused = on

    monkeypatch.setattr(hls, "_Run", Stuck)
    info = {"duration": 120.0, "width": 1280, "height": 720, "video": True, "audio": True, "fps": 24.0, "hdr": False}
    h = hls.Hls("http://127.0.0.1:9/x", info, str(tmp_path / "work"), enc="libx264")
    try:
        # the player's segment 9 again a level down, and segment 10 fetched ahead at the level before
        ts = [threading.Thread(target=h.segment, args=a, kwargs={"timeout": 1.5}) for a in (("480", 9), ("720", 10))]
        for th in ts:
            th.start()
            time.sleep(0.05)
        for th in ts:
            th.join()
        assert len(starts) <= 2, starts          # before: ~35 a second, each stopping the other's encode
        assert starts[-1] == ("720", 10)         # the newest request kept it
    finally:
        h.stop()


def test_a_phone_asks_for_a_quality_and_gets_segments(clip, tmp_path):
    src_dir = tmp_path / "src" / "Clip"
    src_dir.mkdir(parents=True)
    (src_dir / "clip.mp4").write_bytes(open(clip, "rb").read())
    (src_dir / "clip.th.srt").write_bytes("1\n00:00:01,000 --> 00:00:03,000\nสวัสดี\n".encode("cp874"))
    t = lt.create_torrent(lt.list_files(str(src_dir)))
    lt.set_piece_hashes(t, str(src_dir.parent))
    ti = lt.torrent_info(t.generate())
    seeder = make_session(46896, **OFF)
    p = lt.add_torrent_params()
    p.ti = ti
    p.save_path = str(src_dir.parent)
    sh = seeder.add_torrent(p)
    _until(lambda: sh.status().is_seeding, 60)

    lib = Library(make_session(46897, **OFF), str(tmp_path / "data"), str(tmp_path / "Videos"))
    lesson, _ = lib.add(lt.make_magnet_uri(ti))
    lib.handles[lesson.id].connect_peer(("127.0.0.1", 46896))
    _until(lambda: lib.handles[lesson.id].status().has_metadata, 60)
    book = PhoneBook(str(tmp_path / "deck"))
    host = LibraryHost(lib, book, work_dir=str(tmp_path / "work"))
    srv = DeckServer(book, Info("Test PC", "1.21.0", 12100), host, port=0, bind="127.0.0.1")
    assert srv.start()
    try:
        offer = srv.new_offer()
        ph = Phone(srv.port)
        ph.pair(offer.code, offer.k)
        ph.wait("state")
        _until(lambda: lib.handles[lesson.id].status().is_seeding, 60)       # the .srt is on disk too
        r = ph.cmd("play", id=lesson.id, quality="auto", alang="tha", slang="tha")
        assert r["ok"], r
        got = r["r"]["hls"]
        # the file's own tracks (one sound, no subtitles) and what the encode used; the torrent's .srt comes as a
        # file the phone loads itself, as UTF-8 text (it was Windows-874 on disk)
        assert [a["id"] for a in got["tracks"]["audio"]] == [1] and got["tracks"]["subs"] == []
        assert got["aid"] == 0 and got["sid"] == 0                # no Thai sound in the file: mpv's own choice
        files = r["r"]["subFiles"]
        assert [f["name"] for f in files] == ["clip.th.srt"]
        assert "สวัสดี" in _get(files[0]["url"]).decode("utf-8")
        assert got["base"].startswith("http://127.0.0.1:") and got["count"] == 15
        assert [lv["id"] for lv in got["levels"]] == ["720", "480", "360", "audio"]
        assert r["r"]["url"]                                     # the original stays on offer too
        seg = _get(f"{got['base']}/480/2.ts")                    # read through the Streamer, pieces and all
        assert _pmt(seg)[1]
        assert host.traffic()["phone-a"]["level"] == "480" and host.traffic()["phone-a"]["sent"] >= len(seg)
        assert "hls" not in ph.cmd("play", id=lesson.id)["r"]   # no quality: the original only, as before
        assert ph.cmd("stop", id=lesson.id)["ok"]
        with pytest.raises(OSError):
            urllib.request.urlopen(f"{got['base']}/480/3.ts", timeout=3)
        ph.close()
    finally:
        srv.stop()
        host.stop_all()
        seeder.remove_torrent(sh)


def test_the_track_picked_else_the_language_liked():
    rows = [{"id": 1, "lang": "eng"}, {"id": 2, "lang": "tha"}, {"id": 3, "lang": "jpn"}]
    assert hls.pick_track(rows, 3, "tha") == 3                     # picked on the phone: that one
    assert hls.pick_track(rows, 9, "tha,th") == 2                  # not in this file: the language liked
    assert hls.pick_track(rows, 0, "kor, jpn") == 3
    assert hls.pick_track(rows, 0, "") == 0 and hls.pick_track([], 0, "tha") == 0
    got = hls.tracks_of([{"type": "video", "id": 1}, {"type": "audio", "id": 1, "lang": "tha", "demux-channel-count": 6},
                         {"type": "sub", "id": 1, "lang": "eng", "forced": True},
                         {"type": "sub", "id": 2, "external": True}])
    assert got["audio"][0]["channels"] == 6 and [s["id"] for s in got["subs"]] == [1] and got["subs"][0]["forced"]


def test_fix_pids_leaves_an_ordered_segment_alone():
    assert hls.fix_pids(b"") == b"" and hls.fix_pids(b"\x00" * 376) == b"\x00" * 376
