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


def read(path: str, ready: Callable[[int], bool]) -> dict | None:
    """The tags of a music file, or None when the bytes they need are not on disk yet.
    ready(n) says whether the first n bytes of the file are downloaded."""
    if not ready(64 * 1024) and not ready(4096):
        return None
    try:
        with open(path, "rb") as f:
            head = f.read(64 * 1024)
            need = id3_size(head) or flac_size(head)
            if not need:
                return {}                                   # no tags we read (m4a, ogg...): the name is used
            need = min(need, MAX_TAG)
            if not ready(need):
                return None
            f.seek(0)
            data = f.read(need)
    except OSError:
        return None
    return parse_id3(data) if data[:3] == b"ID3" else parse_flac(data)


def cover_ext(mime: str) -> str:
    return ".png" if "png" in mime else ".webp" if "webp" in mime else ".jpg"
