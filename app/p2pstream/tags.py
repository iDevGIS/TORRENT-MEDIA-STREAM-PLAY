"""
What the Tracks panel shows for a music file: its title, artist and cover picture.

Read from the file's own tags when the start of the file is on disk (ID3v2 in MP3, the metadata blocks of FLAC),
else from the file name ("004. Song (feat. X) - Artist.mp3"). Plain Python, no tag library: only the few fields
we show are parsed, and anything odd is skipped (the name is the fallback).
"""
from __future__ import annotations

import os
import re
import struct
from typing import Callable

COVER_NAMES = ("cover", "folder", "front", "album", "albumart")
IMAGE_EXT = (".jpg", ".jpeg", ".png", ".webp")
_NUM = re.compile(r"^\s*(?:\d{1,3}|[A-Za-z]\d{1,2})\s*(?:[.\-_)]|\s-\s)\s*")


def from_name(name: str) -> dict:
    """Title and artist from a file name: the leading track number goes, "Title - Artist" splits."""
    base = os.path.splitext(os.path.basename(name))[0].replace("_", " ").strip()
    base = _NUM.sub("", base, count=1) or base
    title, artist = base, ""
    if " - " in base:
        title, artist = (p.strip() for p in base.rsplit(" - ", 1))
    return {"title": title or base, "artist": artist}


# -- ID3v2 (MP3) ------------------------------------------------------------------------------------------------
def _syncsafe(b: bytes) -> int:
    return (b[0] & 0x7F) << 21 | (b[1] & 0x7F) << 14 | (b[2] & 0x7F) << 7 | (b[3] & 0x7F)


def _text(enc: int, data: bytes) -> str:
    try:
        if enc == 0:
            s = data.decode("latin-1")
        elif enc == 1:
            s = data.decode("utf-16")
        elif enc == 2:
            s = data.decode("utf-16-be")
        else:
            s = data.decode("utf-8", "replace")
    except UnicodeDecodeError:
        return ""
    return s.replace("\x00", " / ").strip(" /")


def _split_z(enc: int, data: bytes) -> tuple[bytes, bytes]:
    """A null-terminated string at the start of data, then the rest (UTF-16 ends with two zero bytes)."""
    if enc in (1, 2):
        for i in range(0, len(data) - 1, 2):
            if data[i] == 0 and data[i + 1] == 0:
                return data[:i], data[i + 2:]
        return data, b""
    i = data.find(b"\x00")
    return (data, b"") if i < 0 else (data[:i], data[i + 1:])


def id3_size(head: bytes) -> int:
    """Bytes the ID3v2 tag takes at the start of the file (0: none)."""
    if len(head) < 10 or head[:3] != b"ID3":
        return 0
    return 10 + _syncsafe(head[6:10]) + (10 if head[5] & 0x10 else 0)


def parse_id3(tag: bytes) -> dict:
    out: dict = {}
    if tag[:3] != b"ID3" or len(tag) < 10:
        return out
    ver, flags = tag[3], tag[5]
    body = tag[10:10 + _syncsafe(tag[6:10])]
    if flags & 0x80 and ver < 4:                    # whole-tag unsynchronisation (v2.2/2.3)
        body = body.replace(b"\xff\x00", b"\xff")
    pos = 0
    if flags & 0x40 and ver == 3 and len(body) >= 4:      # extended header
        pos = 4 + struct.unpack(">I", body[:4])[0]
    elif flags & 0x40 and ver == 4 and len(body) >= 4:
        pos = _syncsafe(body[:4])
    names = {"TIT2": "title", "TPE1": "artist", "TALB": "album", "TT2": "title", "TP1": "artist", "TAL": "album"}
    pics = []
    while pos < len(body):
        if ver == 2:
            if pos + 6 > len(body) or body[pos] == 0:
                break
            fid, size, hdr = body[pos:pos + 3].decode("latin-1"), int.from_bytes(body[pos + 3:pos + 6], "big"), 6
        else:
            if pos + 10 > len(body) or body[pos] == 0:
                break
            fid = body[pos:pos + 4].decode("latin-1", "replace")
            size = _syncsafe(body[pos + 4:pos + 8]) if ver == 4 else struct.unpack(">I", body[pos + 4:pos + 8])[0]
            hdr = 10
        data = body[pos + hdr:pos + hdr + size]
        pos += hdr + size
        if size <= 0 or len(data) < size:
            break
        if fid in names and names[fid] not in out:
            t = _text(data[0], data[1:])
            if t:
                out[names[fid]] = t
        elif fid in ("APIC", "PIC") and len(data) > 4:
            enc = data[0]
            if fid == "PIC":
                mime, rest = {"JPG": "image/jpeg", "PNG": "image/png"}.get(data[1:4].decode("latin-1").upper(), "image/jpeg"), data[4:]
            else:
                m, rest = _split_z(0, data[1:])
                mime = m.decode("latin-1").lower() or "image/jpeg"
            if not rest:
                continue
            ptype, rest = rest[0], rest[1:]
            _, img = _split_z(enc, rest)
            if img:
                pics.append((ptype != 3, mime, img))        # the front cover (type 3) first
    if pics:
        pics.sort(key=lambda p: p[0])
        out["mime"], out["cover"] = pics[0][1], pics[0][2]
    return out


# -- FLAC ------------------------------------------------------------------------------------------------------
def flac_size(head: bytes) -> int:
    """Bytes the FLAC metadata blocks take (an estimate from what is in head; 0: not FLAC)."""
    if head[:4] != b"fLaC":
        return 0
    pos = 4
    while pos + 4 <= len(head):
        last, length = head[pos] & 0x80, int.from_bytes(head[pos + 1:pos + 4], "big")
        pos += 4 + length
        if last:
            return pos
    return pos + (1 << 24)          # not all headers seen yet: ask for more


def parse_flac(data: bytes) -> dict:
    out: dict = {}
    if data[:4] != b"fLaC":
        return out
    pos, pics = 4, []
    while pos + 4 <= len(data):
        last, btype, length = data[pos] & 0x80, data[pos] & 0x7F, int.from_bytes(data[pos + 1:pos + 4], "big")
        block = data[pos + 4:pos + 4 + length]
        pos += 4 + length
        if len(block) < length:
            break
        try:
            if btype == 4:                                  # VORBIS_COMMENT
                n = struct.unpack("<I", block[:4])[0]
                p = 4 + n
                count = struct.unpack("<I", block[p:p + 4])[0]
                p += 4
                for _ in range(count):
                    ln = struct.unpack("<I", block[p:p + 4])[0]
                    kv = block[p + 4:p + 4 + ln].decode("utf-8", "replace")
                    p += 4 + ln
                    k, _, v = kv.partition("=")
                    key = {"TITLE": "title", "ARTIST": "artist", "ALBUM": "album"}.get(k.upper())
                    if key and v.strip() and key not in out:
                        out[key] = v.strip()
            elif btype == 6:                                # PICTURE
                ptype, ml = struct.unpack(">II", block[:8])
                mime = block[8:8 + ml].decode("latin-1").lower()
                p = 8 + ml
                dl = struct.unpack(">I", block[p:p + 4])[0]
                p += 4 + dl + 16
                il = struct.unpack(">I", block[p:p + 4])[0]
                img = block[p + 4:p + 4 + il]
                if img:
                    pics.append((ptype != 3, mime or "image/jpeg", img))
        except struct.error:
            pass
        if last:
            break
    if pics:
        pics.sort(key=lambda p: p[0])
        out["mime"], out["cover"] = pics[0][1], pics[0][2]
    return out


MAX_TAG = 24 * 1024 * 1024       # never read more than this for the tags


# -- what the sound is: codec, sample rate, bit depth, channels, length, bit rate --------------------------------
_MP3_RATES = {1: (0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320),
              2: (0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160)}


def flac_audio(data: bytes, size: int) -> dict:
    """Sample rate, bit depth, channels and length from FLAC's STREAMINFO (always the first block)."""
    if data[:4] != b"fLaC" or len(data) < 26 or (data[4] & 0x7F) != 0:
        return {}
    v = int.from_bytes(data[18:26], "big")
    rate, ch, bits, total = v >> 44, ((v >> 41) & 7) + 1, ((v >> 36) & 31) + 1, v & 0xFFFFFFFFF
    out = {"codec": "FLAC", "rate": rate, "bits": bits, "channels": ch}
    if rate and total:
        out["length"] = total / rate
        out["bitrate"] = round(size * 8 / out["length"] / 1000)
    return out


def mp3_audio(buf: bytes, size: int) -> dict:
    """From the first MPEG audio frame in buf (the bytes after the ID3 tag): sample rate, channels, bit rate, and
    the length (the frame count of a Xing/Info or VBRI header, else size / bit rate). size: bytes of audio."""
    for k in range(0, max(0, min(len(buf), 8192) - 4)):
        b0, b1, b2, b3 = buf[k], buf[k + 1], buf[k + 2], buf[k + 3]
        if b0 != 0xFF or b1 & 0xE0 != 0xE0:
            continue
        ver, layer, bri, sri = (b1 >> 3) & 3, (b1 >> 1) & 3, b2 >> 4, (b2 >> 2) & 3
        if ver == 1 or layer != 1 or bri in (0, 15) or sri == 3:
            continue                                           # not a Layer III header: keep looking
        mpeg1 = ver == 3
        rate = (44100, 48000, 32000)[sri] // (1 if mpeg1 else 2 if ver == 2 else 4)
        mono = b3 >> 6 == 3
        kbps = _MP3_RATES[1 if mpeg1 else 2][bri]
        spf = 1152 if mpeg1 else 576
        frame = buf[k:]
        side = (17 if mono else 32) if mpeg1 else (9 if mono else 17)
        frames = 0
        x = frame[4 + side:4 + side + 16]
        if x[:4] in (b"Xing", b"Info") and len(x) >= 12 and int.from_bytes(x[4:8], "big") & 1:
            frames = int.from_bytes(x[8:12], "big")
        elif frame[36:40] == b"VBRI" and len(frame) >= 54:
            frames = int.from_bytes(frame[50:54], "big")
        out = {"codec": "MP3", "rate": rate, "channels": 1 if mono else 2}
        if frames:
            out["length"] = frames * spf / rate
            out["bitrate"] = round((size - k) * 8 / out["length"] / 1000) if out["length"] else kbps
        else:
            out["bitrate"] = kbps
            out["length"] = (size - k) * 8 / (kbps * 1000)
        return out
    return {}


def wav_audio(data: bytes, size: int) -> dict:
    if data[:4] != b"RIFF" or data[8:12] != b"WAVE":
        return {}
    pos = 12
    while pos + 8 <= len(data):
        cid, ln = data[pos:pos + 4], struct.unpack("<I", data[pos + 4:pos + 8])[0]
        if cid == b"fmt " and ln >= 16:
            _, ch, rate, byte_rate, _, bits = struct.unpack("<HHIIHH", data[pos + 8:pos + 24])
            out = {"codec": "WAV", "rate": rate, "bits": bits, "channels": ch}
            if byte_rate:
                out["length"] = size / byte_rate
                out["bitrate"] = round(byte_rate * 8 / 1000)
            return out
        pos += 8 + ln + (ln & 1)
    return {}


def read(path: str, ready: Callable[[int], bool], size: int = 0) -> dict | None:
    """The tags and sound details of a music file, or None when the bytes they need are not on disk yet.
    ready(n) says whether the first n bytes of the file are downloaded; size is the file's full size."""
    if not ready(64 * 1024) and not ready(4096):
        return None
    try:
        size = size or os.path.getsize(path)
        with open(path, "rb") as f:
            head = f.read(64 * 1024)
            if head[:4] == b"fLaC":
                need = min(flac_size(head), MAX_TAG)
                if not ready(need):
                    return None
                f.seek(0)
                data = f.read(need)
                out = parse_flac(data)
                out.update(flac_audio(data, size))
                return out
            if head[:4] == b"RIFF":
                return wav_audio(head, size)
            tag = id3_size(head)
            if tag or path.lower().endswith(".mp3"):
                need = min(tag, MAX_TAG)
                if not ready(need + 8192):
                    return None
                f.seek(0)
                data = f.read(need + 8192)
                out = parse_id3(data[:need]) if tag else {}
                out.update(mp3_audio(data[need:], size - need))
                return out
    except OSError:
        return None
    return {}                                               # tags we don't read (m4a, ogg...): the name is used


def cover_ext(mime: str) -> str:
    return ".png" if "png" in mime else ".webp" if "webp" in mime else ".jpg"
