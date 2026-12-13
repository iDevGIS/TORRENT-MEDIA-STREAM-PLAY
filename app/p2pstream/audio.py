"""
What the player shows about the sound: the audio system of the playing track (codec, channel layout) and the
live level of each speaker channel.

The levels come from ffmpeg's astats filter, which mpv runs on the decoded audio (AF_METER below) and
publishes as the af-metadata/meter property. They are the content's levels, before the volume slider.
Only names are shown for the audio systems (Dolby, DTS...): their logos are trademarks we have no licence for.
"""
from __future__ import annotations

import math
import random

# mpv audio filter: per-channel RMS and peak of every decoded frame. Passes the audio through unchanged.
AF_METER = ("@meter:lavfi=[astats=metadata=1:reset=1"
            ":measure_perchannel=RMS_level+Peak_level:measure_overall=RMS_level+Peak_level]")

# The speakers of mpv's named layouts, in channel order (the same order ffmpeg uses).
LAYOUTS = {
    "mono": "fc", "1.0": "fc", "stereo": "fl-fr", "2.0": "fl-fr", "2.1": "fl-fr-lfe",
    "3.0": "fl-fr-fc", "3.0(back)": "fl-fr-bc", "4.0": "fl-fr-fc-bc", "quad": "fl-fr-bl-br",
    "quad(side)": "fl-fr-sl-sr", "3.1": "fl-fr-fc-lfe", "3.1(back)": "fl-fr-lfe-bc",
    "5.0": "fl-fr-fc-bl-br", "5.0(alsa)": "fl-fr-bl-br-fc", "5.0(side)": "fl-fr-fc-sl-sr",
    "4.1": "fl-fr-fc-lfe-bc", "4.1(alsa)": "fl-fr-bl-br-lfe", "5.1": "fl-fr-fc-lfe-bl-br",
    "5.1(alsa)": "fl-fr-bl-br-fc-lfe", "5.1(side)": "fl-fr-fc-lfe-sl-sr", "6.0": "fl-fr-fc-bc-sl-sr",
    "6.0(front)": "fl-fr-flc-frc-sl-sr", "hexagonal": "fl-fr-fc-bl-br-bc", "6.1": "fl-fr-fc-lfe-bc-sl-sr",
    "6.1(back)": "fl-fr-fc-lfe-bl-br-bc", "6.1(top)": "fl-fr-fc-lfe-bl-br-tc",
    "6.1(front)": "fl-fr-lfe-flc-frc-sl-sr", "7.0": "fl-fr-fc-bl-br-sl-sr", "7.0(front)": "fl-fr-fc-flc-frc-sl-sr",
    "7.0(rear)": "fl-fr-fc-bl-br-sdl-sdr", "7.1": "fl-fr-fc-lfe-bl-br-sl-sr", "7.1(alsa)": "fl-fr-bl-br-fc-lfe-sl-sr",
    "7.1(wide)": "fl-fr-fc-lfe-bl-br-flc-frc", "7.1(wide-side)": "fl-fr-fc-lfe-flc-frc-sl-sr",
    "7.1(top)": "fl-fr-fc-lfe-bl-br-tfl-tfr", "7.1(rear)": "fl-fr-fc-lfe-bl-br-sdl-sdr",
    "octagonal": "fl-fr-fc-bl-br-bc-sl-sr", "cube": "fl-fr-bl-br-tfl-tfr-tbl-tbr", "downmix": "dl-dr",
}
# Short labels, as on an AV receiver's display.
LABELS = {
    "fl": "L", "fr": "R", "fc": "C", "lfe": "LFE", "lfe2": "LFE2", "sl": "Ls", "sr": "Rs", "bl": "Lb", "br": "Rb",
    "bc": "Cb", "flc": "Lc", "frc": "Rc", "sdl": "Lsd", "sdr": "Rsd", "tc": "Ct", "tfl": "Ltf", "tfr": "Rtf",
    "tfc": "Ctf", "tbl": "Ltb", "tbr": "Rtb", "tbc": "Ctb", "dl": "L", "dr": "R", "wl": "Lw", "wr": "Rw",
}


def speakers(layout: str, count: int) -> list[str]:
    """The speaker ids of each channel ("fl", "fr", "lfe"...), or "" where the layout doesn't say."""
    spec = LAYOUTS.get(layout or "", layout or "")
    ids = [s for s in spec.split("-") if s in LABELS] if spec else []
    if len(ids) != count:
        ids = ["fc"] if count == 1 else ["fl", "fr"] if count == 2 else [""] * count
    return ids


def layout_name(speaker_ids: list[str]) -> str:
    """"5.1", "7.1", "2.0": full-range speakers . LFE (+ height speakers, as in 5.1.2)."""
    if not speaker_ids:
        return ""
    lfe = sum(1 for s in speaker_ids if s.startswith("lfe"))
    top = sum(1 for s in speaker_ids if s.startswith("t"))
    main = len(speaker_ids) - lfe - top
    return f"{main}.{lfe}" + (f".{top}" if top else "")


def _system(codec: str, profile: str) -> tuple[str, str, bool]:
    """(audio system name, family, object audio) for mpv's codec name and ffmpeg's profile name."""
    c, p = (codec or "").lower(), profile or ""
    atmos = "atmos" in p.lower()
    if c == "eac3":
        return "Dolby Digital Plus", "dolby", atmos
    if c == "ac3":
        return "Dolby Digital", "dolby", False
    if c in ("truehd", "mlp"):
        return "Dolby TrueHD", "dolby", atmos
    if c == "ac4":
        return "Dolby AC-4", "dolby", atmos
    if c == "dts":
        name = p.split(" + ")[0].strip() if p else "DTS"
        if not name.upper().startswith("DTS"):
            name = "DTS"
        return name, "dts", "DTS:X" in p
    if c == "aac":
        return ("HE-AAC v2" if "v2" in p else "HE-AAC" if "HE" in p else "AAC"), "aac", False
    if c.startswith("pcm_") or c == "pcm":
        return "PCM", "lossless", False
    names = {"flac": "FLAC", "alac": "ALAC", "wavpack": "WavPack", "opus": "Opus", "vorbis": "Vorbis",
             "mp3": "MP3", "mp3float": "MP3", "mp2": "MP2", "wmav2": "WMA", "wmapro": "WMA Pro",
             "ac4": "AC-4", "mpegh_3d_audio": "MPEG-H 3D Audio"}
    family = "lossless" if c in ("flac", "alac", "wavpack", "tta", "ape") else "other"
    return names.get(c, c.upper() if c else ""), family, False


def describe(codec: str, profile: str, layout: str, channels: int, samplerate: int, bitrate: float) -> dict:
    """Everything the player shows about the track's sound, for QML."""
    system, family, atmos = _system(codec, profile)
    ids = speakers(layout, int(channels or 0))
    extra = ""
    if atmos:
        extra = "DTS:X" if family == "dts" else "Atmos"
    return {
        "system": system,              # "Dolby Digital Plus"
        "extra": extra,                # "Atmos" / "DTS:X": object-based audio on top of the channels
        "family": family,              # dolby | dts | aac | lossless | other: picks the badge's colour
        "layout": layout_name(ids) if channels else "",
        "speakers": ids,
        "labels": [LABELS.get(s, f"Ch{i + 1}") for i, s in enumerate(ids)],
        "rate": int(samplerate or 0),
        "bitrate": int(bitrate or 0),
    }


def _db_to_level(db: float) -> float:
    """dBFS -> 0..1 for the meter: -54 dB and below is silence, 0 dB full."""
    return max(0.0, min(1.0, (db + 54.0) / 54.0))


def levels(meta: dict, count: int) -> tuple[list[float], float]:
    """Per-channel and overall levels (0..1) from af-metadata/meter."""
    def num(key):
        try:
            v = float(meta.get(key, "-inf"))
        except (TypeError, ValueError):
            return -200.0
        return v if v == v else -200.0       # NaN -> silence

    per = []
    for i in range(1, count + 1):
        rms, peak = num(f"lavfi.astats.{i}.RMS_level"), num(f"lavfi.astats.{i}.Peak_level")
        per.append(_db_to_level(0.6 * rms + 0.4 * peak))       # RMS for body, some peak for punch
    overall = _db_to_level(0.6 * num("lavfi.astats.Overall.RMS_level") + 0.4 * num("lavfi.astats.Overall.Peak_level"))
    return per, overall



# ---- Spectrum (the music visualizer) ---------------------------------------------------------------------
# 16 bands from 40 Hz to 16 kHz, a third of the way between octaves apart. mpv runs this beside the meter while a
# music file plays: the sound is folded to mono, split into the bands (two bandpass passes each, so a 100 Hz tone
# stays in its band), and the bands are merged onto the original channels so one astats reads them all as extra
# channels. pan then drops them again: what reaches the speakers is the sound as it was.
BANDS = [round(40 * (16000 / 40) ** (i / 15)) for i in range(16)]


def bands_filter(layout: str, count: int) -> str:
    """The mpv audio filter for the spectrum, or "" for a layout ffmpeg can't name back."""
    if not layout or count < 1 or count > 16:
        return ""
    n = len(BANDS)
    split = "".join(f"[s{i}]" for i in range(n))
    bands = ";".join(f"[s{i}]bandpass=f={f}:width_type=o:w=0.5,bandpass=f={f}:width_type=o:w=0.5[o{i}]"
                     for i, f in enumerate(BANDS))
    outs = "".join(f"[o{i}]" for i in range(n))
    keep = "|".join(f"c{i}=c{i}" for i in range(count))
    return (f"@bands:lavfi=[asplit[m][t];[t]aformat=channel_layouts=mono,asplit={n}{split};{bands};"
            f"[m]{outs}amerge=inputs={n + 1},"
            f"astats=metadata=1:reset=1:measure_perchannel=RMS_level:measure_overall=none,"
            f"pan={layout}|{keep}]")


def band_levels(meta: dict, count: int) -> list[float]:
    """Each band's level (0..1) from af-metadata/bands; the bands come after the file's own channels."""
    out = []
    for i in range(len(BANDS)):
        try:
            db = float(meta.get(f"lavfi.astats.{count + 1 + i}.RMS_level", "-inf"))
        except (TypeError, ValueError):
            db = -200.0
        out.append(_db_to_level(db + 6.0 if db == db else -200.0))    # a band holds part of the sound: lift it
    return out

# ---- Auto volume ("Volume" in the Audio menu) -----------------------------------------------------------
# even:  EBU R128 loudness normalization: every video plays at the same loudness (-16 LUFS, like streaming
#        services), with the film's own ups and downs kept (LRA 11). loudnorm works at 192 kHz: resample back.
# night: also a compressor before it, so speech comes up and explosions come down (a 20 dB speech/boom gap
#        becomes ~5 dB), and surround is folded to stereo with the centre (where the dialogue lives) at full
#        level instead of the usual -3 dB. For laptop speakers, headphones and TVs.
LEVELING = ("off", "even", "night")
_LOUDNORM = "loudnorm=I=-16:LRA=11:TP=-1.5,aresample=48000"
_COMPRESS = "acompressor=threshold=-30dB:ratio=6:attack=8:release=350:knee=6:makeup=2"
# how much of each speaker goes to the left (or right) of the stereo fold; centre speakers go to both
_FOLD = {"fc": 1.0, "lfe": 0.3, "lfe2": 0.3, "bc": 0.35, "tc": 0.3, "tfc": 0.4, "tbc": 0.35,
         "fl": 0.7, "flc": 0.8, "wl": 0.6, "sl": 0.5, "sdl": 0.5, "bl": 0.45, "tfl": 0.4, "tbl": 0.4}
_MIRROR = {"fr": "fl", "frc": "flc", "wr": "wl", "sr": "sl", "sdr": "sdl", "br": "bl", "tfr": "tfl", "tbr": "tbl"}


def night_fold(speaker_ids: list[str]) -> str:
    """ffmpeg pan filter folding surround to stereo with the dialogue up front, or "" for mono/stereo/unknown."""
    if len(speaker_ids) <= 2 or "" in speaker_ids or any(s not in _FOLD and s not in _MIRROR for s in speaker_ids):
        return ""
    left, right = [], []
    for s in speaker_ids:
        name = s.upper()
        if s in _MIRROR:
            right.append(f"{_FOLD[_MIRROR[s]]}*{name}")
        elif s.endswith("l"):                   # left speakers (fl, sl, bl, tfl...)
            left.append(f"{_FOLD[s]}*{name}")
        else:                                   # centre and LFE speakers: both sides
            left.append(f"{_FOLD[s]}*{name}")
            right.append(f"{_FOLD[s]}*{name}")
    # "<" scales each side so it can't clip; loudnorm after it brings the level back up
    return "pan=stereo|FL<" + "+".join(left) + "|FR<" + "+".join(right)


def leveling_filter(mode: str, speaker_ids: list[str]) -> str:
    """The mpv af entry for Auto volume, or "" when it is off."""
    if mode not in ("even", "night"):
        return ""
    parts = []
    if mode == "night":
        fold = night_fold(speaker_ids)
        if fold:
            parts.append(fold)
        parts.append(_COMPRESS)
    parts.append(_LOUDNORM)
    return "@level:lavfi=[" + ",".join(parts) + "]"


# -- equalizer: ten octave bands, as on a hi-fi graphic EQ --------------------------------------------------------
EQ_BANDS = (31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000)
EQ_RANGE = 12.0         # dB up or down per band

# Presets (dB per band, 31 Hz ... 16 kHz). The names are shown translated in the Effects panel.
EQ_PRESETS = {
    "flat":       (0, 0, 0, 0, 0, 0, 0, 0, 0, 0),
    "bass":       (6, 5, 4, 2, 0, 0, 0, 0, 0, 0),
    "treble":     (0, 0, 0, 0, 0, 0, 2, 4, 5, 6),
    "vocal":      (-3, -2, -1, 1, 3, 4, 3, 1, 0, -1),
    "speech":     (-6, -4, -2, 0, 2, 4, 4, 3, 1, -2),
    "rock":       (4, 3, 2, 0, -1, -1, 1, 2, 3, 4),
    "pop":        (-1, 1, 3, 4, 3, 0, -1, -1, 0, 1),
    "jazz":       (3, 2, 1, 2, -1, -1, 0, 1, 2, 3),
    "classical":  (3, 2, 1, 0, 0, 0, -1, -1, 1, 2),
    "electronic": (5, 4, 1, 0, -2, 2, 1, 1, 4, 5),
    "hiphop":     (5, 4, 1, 3, -1, -1, 1, -1, 2, 3),
    "acoustic":   (4, 4, 3, 1, 2, 1, 3, 3, 3, 2),
}


def eq_gains(values) -> list[float]:
    """Ten gains in dB, clamped; anything missing or broken is 0."""
    out = []
    for i in range(len(EQ_BANDS)):
        try:
            g = float(values[i])
        except (TypeError, ValueError, IndexError):
            g = 0.0
        out.append(round(max(-EQ_RANGE, min(EQ_RANGE, g)), 1) if g == g else 0.0)
    return out


def eq_preset_of(gains) -> str:
    """The preset these gains are, or "custom"."""
    g = eq_gains(gains)
    for name, p in EQ_PRESETS.items():
        if all(abs(a - b) < 0.05 for a, b in zip(g, p)):
            return name
    return "custom"


def eq_preamp(gains) -> float:
    """dB taken off before the bands, so the loudest boost can't clip."""
    return -max(0.0, *eq_gains(gains))


def eq_filter(gains) -> str:
    """The mpv af entry for the equalizer (always all ten bands, so af-command can move one while it plays).
    The filters inside are named Parsed_volume_0 and Parsed_equalizer_1..10 (see MpvVideo._set_equalizer)."""
    g = eq_gains(gains)
    bands = ",".join(f"equalizer=f={f}:t=o:w=1:g={v:g}" for f, v in zip(EQ_BANDS, g))
    return f"@eq:lavfi=[volume={eq_preamp(g):g}dB,{bands}]"



def eq_commands(old, new) -> list[tuple[str, ...]]:
    """mpv commands that move a playing eq_filter(old) to new without rebuilding the chain (no gap in the sound)."""
    old, new = eq_gains(old), eq_gains(new)
    cmds = []
    if eq_preamp(new) != eq_preamp(old):
        cmds.append(("af-command", "eq", "volume", f"{eq_preamp(new):g}dB", "Parsed_volume_0"))
    for i, (a, b) in enumerate(zip(old, new)):
        if a != b:
            cmds.append(("af-command", "eq", "g", f"{b:g}", f"Parsed_equalizer_{i + 1}"))
    return cmds

# -- sound space: the sound as in a room, a hall, a stadium, a cave (the Effects panel) ---------------------------------
# ffmpeg has no reverb filter and afir would need recorded rooms. A room is made of what it has: the sound is split,
# and one copy goes through three `aecho` filters one after another. Each adds a handful of echoes; in a row their
# echoes multiply (5 x 6 x 6 taps and their sums: a couple of hundred reflections, too dense to hear apart), dying
# away over the room's tail. That copy is delayed (the nearest wall), loses its low rumble and its highs (walls and
# air soak those up; a cave soaks up more), and is mixed back under the untouched sound. A limiter ends it, since
# a loud song plus its own echo could clip.
# Full amount is far more echo than sound (the copy at 2x and more): at the first, timid levels (the echo 8 dB under
# the sound at 50 %) the owner heard hardly a difference between the spaces.
#   id: (first wall ms, tail s (to -60 dB), wet level at full amount, highs kept up to Hz, lows cut under Hz,
#        echoes you can tell apart: ((ms, level), ...))
SPACES = {
    "studio":  (5,  0.35, 0.9, 12000, 200, ()),
    "room":    (10, 0.7,  1.2, 8000, 150, ()),
    "club":    (18, 1.2,  1.5, 4800, 90,  ((125, 0.5),)),
    "hall":    (32, 2.4,  1.8, 7000, 120, ()),
    "church":  (55, 4.5,  2.1, 4200, 100, ()),
    "stadium": (90, 3.4,  2.0, 3400, 220, ((240, 0.95), (480, 0.7), (720, 0.45))),
    "cave":    (60, 5.5,  2.6, 2200, 60,  ((310, 0.9), (620, 0.55))),
}
SPACE_AMOUNT = 50          # percent, the Effects panel's Amount as it starts
_SPACE_STAGES = ((5, 0.012, 0.05), (6, 0.05, 0.19), (6, 0.16, 0.55))   # taps, from, to (parts of the tail)


def space_id(name) -> str:
    """A space's id, or "" (off) for anything else."""
    return name if name in SPACES else ""


def space_amount(v) -> int:
    try:
        v = float(v)
    except (TypeError, ValueError):
        return SPACE_AMOUNT
    return int(round(max(0.0, min(100.0, v)))) if v == v else SPACE_AMOUNT


def _space_levels(name: str, amount) -> tuple[float, float]:
    """(dB off the whole sound first, the echo copy's level): more echo, a little less of everything."""
    wet = SPACES[name][2] * space_amount(amount) / 100.0
    return round(-20 * math.log10(1 + 0.45 * wet), 2) + 0.0, round(wet, 3)     # + 0.0: never "-0"


def _space_echoes(name: str, side: str = "") -> list[str]:
    """The three aecho filters of a space. The same every time: the taps come from the space's name (and the side:
    the left and right walls of a room are not the same distance away)."""
    first, tail, _wet, _high, _low, apart = SPACES[name]
    rnd = random.Random("space:" + name + side)
    out = []
    for i, (n, a, b) in enumerate(_SPACE_STAGES):
        # spread over the stage's range on a log scale, each nudged so no two stages share a rhythm
        taps = [tail * 1000 * a * (b / a) ** ((k + rnd.uniform(0.15, 0.85)) / n) for k in range(n)]
        gains = [10 ** (-3 * t / 1000 / tail) * rnd.uniform(0.7, 1.0) for t in taps]
        if i == len(_SPACE_STAGES) - 1:
            for j, (ms, level) in enumerate(apart):
                # an echo you can tell apart comes back from one side, then the other: a little sooner and louder there
                near = side and (j % 2 == 0) == (side == "L")
                taps.append(ms * (0.94 if near else 1.06) if side else float(ms))
                gains.append(min(1.0, level * (1.0 if near or not side else 0.55)))
        norm = math.sqrt(1 + sum(g * g for g in gains))     # as loud after the stage as before it
        out.append("aecho=1:%.3f:%s:%s" % (1 / norm, "|".join(f"{t:.1f}" for t in taps),
                                           "|".join(f"{g:.3f}" for g in gains)))
    return out


def space_filter(name: str, amount=SPACE_AMOUNT, layout: str = "") -> str:
    """The mpv af entry for a sound space, or "" for off. Inside, the filters are named Parsed_volume_0 (the whole
    sound) and Parsed_volume_2 (the echo copy): space_commands moves those two while it plays.
    **Stereo is made wide**: each side's echo copy goes through echoes of its own (other taps), so what comes back
    differs between your ears, as in a real place, and a voice in the middle rings from all around; the same
    echoes on both sides sat flat between the speakers. The right side's first wall is 40 % further away. Other
    layouts (mono, 5.1...) get the same echoes on every channel."""
    if name not in SPACES:
        return ""
    first, _tail, _wet, high, low, _apart = SPACES[name]
    pre, wet = _space_levels(name, amount)
    head = f"@space:lavfi=[volume={pre:g}dB,asplit[d][w];[w]volume={wet:g},highpass=f={low},lowpass=f={high},"
    if layout == "stereo":
        left = f"pan=mono|c0=FL,adelay={first},{','.join(_space_echoes(name, 'L'))}"
        right = f"pan=mono|c0=FR,adelay={round(first * 1.4)},{','.join(_space_echoes(name, 'R'))}"
        body = f"asplit[wl][wr];[wl]{left}[el];[wr]{right}[er];[el][er]amerge=inputs=2,pan=stereo|c0=c0|c1=c1[r]"
    else:
        body = f"adelay={first}:all=1,{','.join(_space_echoes(name))}[r]"
    return head + body + ";[d][r]amix=inputs=2:normalize=0,alimiter=limit=0.97:level=0]"


def space_commands(name: str, old, new) -> list[tuple[str, ...]]:
    """mpv commands that move a playing space_filter(name, old) to another amount, with no gap in the sound."""
    if name not in SPACES or space_amount(old) == space_amount(new):
        return []
    pre, wet = _space_levels(name, new)
    return [("af-command", "space", "volume", f"{pre:g}dB", "Parsed_volume_0"),
            ("af-command", "space", "volume", f"{wet:g}", "Parsed_volume_2")]


# -- sound output: which device (sound card, HDMI screen, USB DAC…) the player plays through --------------------------
def output_devices(device_list) -> list[dict]:
    """mpv's audio-device-list as the Audio menu shows it: "auto" (the system default, which follows Windows when you
    switch there) first, then one entry per device. Only one audio API is listed (WASAPI on Windows, Core Audio on a
    Mac…): mpv also offers OpenAL's "Default", the same default under another name."""
    out, seen = [{"id": "auto", "name": ""}], {"auto"}
    apis = [str(d.get("name", "")).split("/", 1)[0] for d in device_list or [] if "/" in str(d.get("name", ""))]
    main = max(set(apis), key=apis.count) if apis else ""
    for d in device_list or []:
        dev = str(d.get("name") or "")
        if dev in seen or "/" not in dev or dev.split("/", 1)[0] != main:
            continue
        seen.add(dev)
        out.append({"id": dev, "name": str(d.get("description") or dev.split("/", 1)[1])})
    return out


# outputs that are a screen's (HDMI / DisplayPort sound): often no speakers at all, so tried last
_DISPLAY = ("nvidia high definition", "hdmi", "displayport", "display audio", "amd high definition")


def fallback_device(devices: list[dict], bad: set[str]) -> str:
    """A device to play through when the one in use won't start (a driver that fails: a Sound Blaster G8 said
    "Class not registered" to WASAPI and OpenAL alike, and mpv then plays nothing: a song never starts). Speakers
    and headphones before a screen's sound; "" when every device has failed."""
    left = [d for d in devices if d["id"] != "auto" and d["id"] not in bad]
    left.sort(key=lambda d: any(k in str(d.get("name", "")).lower() for k in _DISPLAY))
    return left[0]["id"] if left else ""


def pick_device(wanted: str, devices: list[dict]) -> str:
    """The device to play through: the one picked in the menu while it is plugged in, else the system default
    (mpv plays no sound at all on a device that is gone)."""
    return wanted if wanted and any(d["id"] == wanted for d in devices) else "auto"
