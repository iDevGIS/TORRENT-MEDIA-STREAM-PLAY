"""A readable title from a torrent or file name.

"Avatar.Fire.and.Ash.(2025).DV.HDR.4K.2160p.REMUX.TrueHD.7.1.Atmos-GROUP.mkv" -> "Avatar Fire and Ash (2025)".
The picture and sound badges already show the format, so the title keeps only what the video is: its name, the year,
and the season/episode. A name that doesn't look like a release name comes back as it is, minus the extension.
"""
from __future__ import annotations

import functools
import re

_EXT = re.compile(r"\.(mkv|mp4|m4v|mov|avi|webm|ts|m2ts|wmv|flv|mpg|mpeg|flac|mp3|m4a|wav|ogg|opus)$", re.I)

# Words that start the technical part of a release name: everything from the first one on is dropped.
_TECH = re.compile(r"""^(
    \d{3,4}[pi] | \d{2,3}fps | 4k | 8k | uhd | fhd | sdr | hdr\d*\+? | dv | dovi | hlg | \d{1,2}-?bits? |
    remux | blu-?ray | bd(rip|remux)? | brrip | web(-?dl|-?rip)? | hdtv | dvd(rip|scr)? | hdrip |
    x26[45] | h\.?26[45] | hevc | avc | av1 | vp9 | xvid | divx |
    truehd | thd | atmos | dts(-?hd|-?x|-?ma)? | ddp?\d?(\.\d)? | dd\+ | e-?ac-?3 | ac-?3 | aac\d?(\.\d)? | flac | opus |
    lpcm | pcm | [257]\.[01] |
    proper | repack | extended | unrated | remastered | imax | criterion | internal | limited | multi | dual |
    subbed | dubbed
)$""", re.I | re.X)

_YEAR = re.compile(r"^(?:19|20)\d\d$")
_EPISODE = re.compile(r"^(s\d{1,2}(?:e\d{1,3}(?:-?e\d{1,3})?)?|\d{1,2}x\d{2,3})$", re.I)


def _bare(t: str) -> str:
    return t.strip("()[]{},")


@functools.lru_cache(maxsize=512)          # the library asks for every video, every second
def pretty_title(name: str) -> str:
    raw = (name or "").strip()
    base = _EXT.sub("", raw)
    base = re.sub(r"^(?:\[[^\]]*\]|\{[^}]*\})[\s._-]*(?=\S)", "", base)     # "[Group] Title ...", "{Group}_Title..."
    base = re.sub(r"[@＠][\w.-]+$", "", base)            # "...@Tracker"
    # a release name has no spaces: dots/underscores between words ("7.1" stays one word)
    split = re.sub(r"(?<!\b\d)[._]|[._](?!\d\b)", " ", base)
    seps = base.count(".") + base.count("_")
    scene = " " not in base and (seps >= 3 or (seps >= 2 and any(_TECH.match(_bare(t)) or _YEAR.match(t)
                                                                 for t in split.split()[1:])))
    if scene:
        base = split
    tokens = base.split()
    if not tokens:
        return _EXT.sub("", raw) or raw
    # cut at the first technical word or season/episode (never the first word: "1917", "4K Nature")
    cut, episode = len(tokens), ""
    for i, t in enumerate(tokens[1:], 1):
        b = _bare(t)
        if _EPISODE.match(b):
            cut, episode = i, b.upper()
            break
        if _TECH.match(b) or (b.count("-") == 1 and _TECH.match(b.split("-")[0])):     # "x264-GRP"
            cut = i
            break
    head = tokens[:cut]
    # the year: the last year-like word of a release name ("Blade Runner 2049 2017"), or one in brackets
    year = ""
    for i in range(len(head) - 1, 0, -1):
        t = head[i]
        bracketed = t[:1] in "([" and _YEAR.match(_bare(t))
        if bracketed or ((scene or cut < len(tokens)) and _YEAR.match(t)):
            year, head = _bare(t), head[:i]
            break
    if not scene and cut == len(tokens) and not year:
        return _EXT.sub("", raw)          # an ordinary name: leave it alone
    title = " ".join(head).strip(" -–_.")
    if not title:
        return _EXT.sub("", raw) or raw
    if year:
        title += f" ({year})"
    if episode:
        title += f" · {episode}"
    return title
