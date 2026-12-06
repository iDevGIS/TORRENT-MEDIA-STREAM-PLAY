"""The Tracks panel's titles, artists and covers (tags.py), from tags built here byte by byte."""
from __future__ import annotations

import struct

from p2pstream import tags

PNG = b"\x89PNG\r\n\x1a\n" + b"\x00" * 40


def _id3v23(frames: list[tuple[str, bytes]]) -> bytes:
    body = b"".join(fid.encode() + struct.pack(">I", len(data)) + b"\x00\x00" + data for fid, data in frames)
    n = len(body)
    size = bytes([(n >> 21) & 0x7F, (n >> 14) & 0x7F, (n >> 7) & 0x7F, n & 0x7F])
    return b"ID3\x03\x00\x00" + size + body


def _flac(comments: dict, picture: bytes) -> bytes:
    vendor = b"test"
    vc = struct.pack("<I", len(vendor)) + vendor + struct.pack("<I", len(comments))
    for k, v in comments.items():
        kv = f"{k}={v}".encode()
        vc += struct.pack("<I", len(kv)) + kv
    mime = b"image/png"
    pic = struct.pack(">II", 3, len(mime)) + mime + struct.pack(">I", 0) + struct.pack(">IIII", 1, 1, 24, 0) \
        + struct.pack(">I", len(picture)) + picture
    # 96 kHz, 2 channels, 24-bit, 960000 samples (10 s): 20 + 3 + 5 + 36 bits after the block/frame sizes
    v = (96000 << 44) | ((2 - 1) << 41) | ((24 - 1) << 36) | 960000
    streaminfo = b"\x00" * 10 + v.to_bytes(8, "big") + b"\x00" * 16
    block = lambda t, d, last=False: bytes([t | (0x80 if last else 0)]) + len(d).to_bytes(3, "big") + d
    return b"fLaC" + block(0, streaminfo) + block(4, vc) + block(6, pic, last=True)


def test_titles_from_file_names():
    assert tags.from_name("004. ขึ้นใจ (3am call) (ร่วมกับ BLVCKHEART) - Mirrr.mp3") == \
        {"title": "ขึ้นใจ (3am call) (ร่วมกับ BLVCKHEART)", "artist": "Mirrr"}
    assert tags.from_name("Album/12 - Last Train - Studio Seven.flac") == {"title": "Last Train", "artist": "Studio Seven"}
    assert tags.from_name("2046.mp3") == {"title": "2046", "artist": ""}          # a number that is the title
    assert tags.from_name("SaWaDiKa - LISA.mp3") == {"title": "SaWaDiKa", "artist": "LISA"}


def test_id3_and_flac_tags(tmp_path):
    tag = _id3v23([
        ("TIT2", b"\x01" + b"\xff\xfe" + "ขึ้นใจ".encode("utf-16-le")),
        ("TPE1", b"\x03" + "The Testers".encode()),
        ("APIC", b"\x00image/png\x00\x00back\x00" + b"BACK"),          # a back cover first...
        ("APIC", b"\x00image/png\x00\x03front\x00" + PNG),             # ...the front one wins
    ])
    mp3 = tmp_path / "t.mp3"
    mp3.write_bytes(tag + b"\xff\xfb" + b"\x00" * 4000)
    got = tags.read(str(mp3), lambda n: True)
    assert (got["title"], got["artist"], got["mime"], got["cover"]) == ("ขึ้นใจ", "The Testers", "image/png", PNG)
    assert tags.read(str(mp3), lambda n: False) is None                  # not on disk yet: ask again later

    flac = tmp_path / "t.flac"
    flac.write_bytes(_flac({"TITLE": "Glass City", "ARTIST": "Mira Lane"}, PNG) + b"\xff\xf8" + b"\x00" * 100)
    got = tags.read(str(flac), lambda n: True)
    assert (got["title"], got["artist"], got["cover"]) == ("Glass City", "Mira Lane", PNG)
    assert (got["codec"], got["rate"], got["bits"], got["channels"], got["length"]) == ("FLAC", 96000, 24, 2, 10.0)

    plain = tmp_path / "t.m4a"
    plain.write_bytes(b"\x00\x00\x00\x20ftypM4A " + b"\x00" * 100)
    assert tags.read(str(plain), lambda n: True) == {}                   # tags we don't read: the name is used


def test_mp3_details(tmp_path):
    """An MPEG-1 Layer III stream at 44.1 kHz stereo: the bit rate and length, from a Xing frame count or the size."""
    head = bytes([0xFF, 0xFB, 0x90, 0x00])        # MPEG-1 L3, 128 kb/s, 44.1 kHz, stereo
    frame = head + b"\x00" * 32 + b"Xing" + (1).to_bytes(4, "big") + (1000).to_bytes(4, "big")
    vbr = tmp_path / "vbr.mp3"
    vbr.write_bytes(_id3v23([("TIT2", b"\x03Song")]) + frame + b"\x00" * 5000)
    got = tags.read(str(vbr), lambda n: True)
    assert (got["title"], got["codec"], got["rate"], got["channels"]) == ("Song", "MP3", 44100, 2)
    assert abs(got["length"] - 1000 * 1152 / 44100) < 1e-6        # 26.1 s from the frame count

    cbr = tmp_path / "cbr.mp3"                                    # no tag, no Xing: size / bit rate
    cbr.write_bytes(head + b"\x00" * (160000 - 4))
    got = tags.read(str(cbr), lambda n: True)
    assert got["bitrate"] == 128 and abs(got["length"] - 10.0) < 1e-6
