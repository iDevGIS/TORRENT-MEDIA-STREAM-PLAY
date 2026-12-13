"""The player's sound panel (audio.py): naming the audio system and reading live channel levels through mpv."""
import locale
import math
import struct
import time
import wave

from p2pstream import audio


def test_audio_systems_are_named_from_codec_and_profile():
    # ffmpeg's profile tells Atmos apart; the track title is not trusted (real files say "Aotmos")
    d = audio.describe("eac3", "Dolby Digital Plus + Dolby Atmos", "5.1(side)", 6, 48000, 768000)
    assert (d["system"], d["extra"], d["family"], d["layout"]) == ("Dolby Digital Plus", "Atmos", "dolby", "5.1")
    assert d["labels"] == ["L", "R", "C", "LFE", "Ls", "Rs"]

    d = audio.describe("truehd", "Dolby TrueHD + Dolby Atmos", "7.1", 8, 48000, 0)
    assert (d["system"], d["extra"], d["layout"]) == ("Dolby TrueHD", "Atmos", "7.1")

    d = audio.describe("dts", "DTS-HD MA + DTS:X", "7.1", 8, 48000, 0)
    assert (d["system"], d["extra"], d["family"]) == ("DTS-HD MA", "DTS:X", "dts")
    assert audio.describe("dts", "DTS", "5.1", 6, 48000, 0)["extra"] == ""

    d = audio.describe("aac", "LC", "stereo", 2, 44100, 128000)
    assert (d["system"], d["layout"], d["labels"]) == ("AAC", "2.0", ["L", "R"])
    assert audio.describe("aac", "HE-AACv2", "stereo", 2, 48000, 0)["system"] == "HE-AAC v2"
    assert audio.describe("ac3", "", "5.1", 6, 48000, 0)["system"] == "Dolby Digital"
    assert audio.describe("flac", "", "5.1(side)", 6, 48000, 0)["family"] == "lossless"
    assert audio.describe("pcm_s24le", "", "mono", 1, 48000, 0)["layout"] == "1.0"

    # height speakers count as the third number; unknown layouts still get one label per channel
    assert audio.layout_name(audio.speakers("7.1(top)", 8)) == "5.1.2"      # FL FR FC LFE BL BR + 2 top
    assert audio.describe("opus", "", "weird", 3, 48000, 0)["labels"] == ["Ch1", "Ch2", "Ch3"]


def test_levels_from_astats_metadata():
    meta = {"lavfi.astats.1.RMS_level": "-6", "lavfi.astats.1.Peak_level": "-3",
            "lavfi.astats.2.RMS_level": "-inf", "lavfi.astats.2.Peak_level": "-inf",
            "lavfi.astats.Overall.RMS_level": "-9", "lavfi.astats.Overall.Peak_level": "-3"}
    per, overall = audio.levels(meta, 2)
    assert per[0] > 0.8 and per[1] == 0.0 and 0 < overall <= 1
    assert audio.levels({}, 1) == ([0.0], 0.0)


def test_mpv_meter_hears_each_channel(tmp_path):
    """The real thing: mpv decodes a stereo WAV (loud left, quiet right) through AF_METER."""
    from p2pstream.platform import prepare_libmpv
    prepare_libmpv()
    import mpv

    path = tmp_path / "tone.wav"
    rate = 48000
    with wave.open(str(path), "wb") as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(rate)
        frames = bytearray()
        for i in range(rate * 3):
            s = math.sin(2 * math.pi * 440 * i / rate)
            frames += struct.pack("<hh", int(s * 30000), int(s * 300))
        w.writeframes(bytes(frames))

    locale.setlocale(locale.LC_NUMERIC, "C")
    p = mpv.MPV(vo="null", ao="null", loglevel="warn")
    try:
        p["af"] = audio.AF_METER
        p.loadfile(str(path))
        meta, end = None, time.time() + 10
        while time.time() < end:
            try:
                meta = p._get_property("af-metadata/meter")
            except Exception:
                meta = None
            if meta:
                break
            time.sleep(0.05)
        assert meta, "the meter filter published nothing"
        per, overall = audio.levels(meta, 2)
        assert per[0] > 0.7 and per[1] < per[0] - 0.5 and overall > 0
        track = p._get_property("current-tracks/audio")
        params = p._get_property("audio-params")
        d = audio.describe(track["codec"], track.get("codec-profile") or "", params["channels"],
                           params["channel-count"], params["samplerate"], 0)
        assert (d["system"], d["family"], d["layout"]) == ("PCM", "lossless", "2.0")
    finally:
        p.terminate()


def test_auto_volume_filters():
    assert audio.leveling_filter("off", ["fl", "fr"]) == ""
    even = audio.leveling_filter("even", ["fl", "fr"])
    assert "loudnorm=I=-16" in even and "acompressor" not in even and "pan=" not in even
    # night: compressor first, and surround folds to stereo with the centre (dialogue) at full level on both sides
    night = audio.leveling_filter("night", audio.speakers("5.1(side)", 6))
    assert night.index("pan=") < night.index("acompressor") < night.index("loudnorm")
    fold = audio.night_fold(audio.speakers("5.1(side)", 6))
    left, right = fold.split("|")[1:]
    assert "1.0*FC" in left and "1.0*FC" in right and "SL" in left and "SR" in right and "SR" not in left
    assert audio.night_fold(["fl", "fr"]) == "" and audio.night_fold(["", "", ""]) == ""


def test_auto_volume_evens_a_quiet_and_a_loud_video(tmp_path, monkeypatch):
    """mpv plays a quiet file (-39 dB) and a loud one (-12 dB): with "even" both come out at the same level."""
    from p2pstream.platform import prepare_libmpv
    prepare_libmpv()
    import mpv

    rate = 48000
    monkeypatch.chdir(tmp_path)         # ametadata writes its log here (a relative name: no "C:" to escape)

    def tone(name, amp):
        with wave.open(f"{name}.wav", "wb") as w:
            w.setnchannels(2); w.setsampwidth(2); w.setframerate(rate)
            frames = bytearray()
            for i in range(rate * 12):
                t = i / rate
                v = int(math.sin(2 * math.pi * 300 * t) * (0.55 + 0.45 * math.sin(2 * math.pi * 3 * t)) * amp * 32767)
                frames += struct.pack("<hh", v, v)
            w.writeframes(bytes(frames))
        return f"{name}.wav"

    def loudness(path, mode):
        """Mean level of the output after 7 s (the leveler has settled), from every frame's astats."""
        log = f"{path}.{mode}.txt"
        post = ("@post:lavfi=[astats=metadata=1:reset=1:measure_perchannel=none:measure_overall=RMS_level,"
                f"ametadata=mode=print:key=lavfi.astats.Overall.RMS_level:file={log}]")
        locale.setlocale(locale.LC_NUMERIC, "C")
        # as fast as it decodes. No built-in Lua scripts either: at the end of an untimed file one threw (LuaJIT
        # 0xe24c4a02) while terminate() tore the core down under the event thread, and the run died (access violation)
        p = mpv.MPV(vo="null", ao="null", loglevel="error", ao_null_untimed=True, load_scripts=False,
                    load_stats_overlay=False, load_console=False, load_auto_profiles=False, load_select=False,
                    load_commands=False, load_positioning=False)
        try:
            p["af"] = ",".join(f for f in (audio.leveling_filter(mode, ["fl", "fr"]), post) if f)
            p.play(path)
            p.wait_for_playback(timeout=30)
            p.quit()                                # stop the core first, so terminate() doesn't race the event thread
            p.wait_for_shutdown(timeout=10)
        finally:
            p.terminate()
        got, at = [], 0.0
        for line in open(log, encoding="utf-8"):
            if "pts_time:" in line:
                at = float(line.rsplit("pts_time:", 1)[1])
            elif "RMS_level=" in line and at > 7:
                v = float(line.split("=", 1)[1])
                if v > -200:
                    got.append(v)
        assert got, "nothing measured"
        return sum(got) / len(got)

    quiet, loud = tone("quiet", 0.03), tone("loud", 0.7)
    assert loudness(loud, "off") - loudness(quiet, "off") > 20
    assert abs(loudness(loud, "even") - loudness(quiet, "even")) < 2


def test_sound_output_devices():
    raw = [{"name": "auto", "description": "Autoselect device"},
           {"name": "wasapi/{0e1e}", "description": "Speakers (Realtek(R) Audio)"},
           {"name": "wasapi/{4f67}", "description": "LG ULTRAGEAR+ (NVIDIA High Definition Audio)"},
           {"name": "wasapi/{4f67}", "description": "a duplicate"},
           {"name": "openal", "description": "Default (openal)"}]
    devs = audio.output_devices(raw)
    # the system default first, then one row per device of the main audio API; OpenAL's "Default" is the same default
    assert [d["id"] for d in devs] == ["auto", "wasapi/{0e1e}", "wasapi/{4f67}"]
    assert devs[2]["name"] == "LG ULTRAGEAR+ (NVIDIA High Definition Audio)"
    assert audio.output_devices(None) == [{"id": "auto", "name": ""}]
    # the pick while it is plugged in, else the default (mpv plays nothing on a device that is gone)
    assert audio.pick_device("wasapi/{4f67}", devs) == "wasapi/{4f67}"
    assert audio.pick_device("wasapi/{gone}", devs) == "auto"
    assert audio.pick_device("", devs) == "auto"
    # a device that won't start (the default included): the next one, speakers before a screen's sound
    assert audio.fallback_device(devs, {"auto"}) == "wasapi/{0e1e}"
    assert audio.fallback_device(devs, {"auto", "wasapi/{0e1e}"}) == "wasapi/{4f67}"
    assert audio.fallback_device(devs, {"auto", "wasapi/{0e1e}", "wasapi/{4f67}"}) == ""


def test_mpv_switches_sound_output():
    """The real list from mpv, and switching to one of its devices while mpv runs (what the menu does)."""
    from p2pstream.platform import prepare_libmpv
    prepare_libmpv()
    import mpv

    locale.setlocale(locale.LC_NUMERIC, "C")
    p = mpv.MPV(vo="null", idle="yes", loglevel="error")
    try:
        devs = audio.output_devices(p._get_property("audio-device-list"))
        assert devs[0]["id"] == "auto"
        for d in devs[:2]:
            p["audio-device"] = d["id"]
            assert p._get_property("audio-device") == d["id"]
    finally:
        p.terminate()


def test_spectrum_bands_find_the_tones(tmp_path):
    """The music visualizer's filter (audio.bands_filter): a 100 Hz tone left and a 3 kHz tone right light up
    their own bands, and what comes out is still the file's own stereo."""
    from p2pstream.platform import prepare_libmpv
    prepare_libmpv()
    import mpv

    path = tmp_path / "two.wav"
    rate = 48000
    with wave.open(str(path), "wb") as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(rate)
        frames = bytearray()
        for i in range(rate * 4):
            frames += struct.pack("<hh", int(12000 * math.sin(2 * math.pi * 100 * i / rate)),
                                  int(12000 * math.sin(2 * math.pi * 3000 * i / rate)))
        w.writeframes(bytes(frames))

    locale.setlocale(locale.LC_NUMERIC, "C")
    p = mpv.MPV(vo="null", ao="null", loglevel="warn")
    try:
        p["af"] = audio.AF_METER + "," + audio.bands_filter("stereo", 2)
        p.loadfile(str(path))
        meta, end = None, time.time() + 10
        while time.time() < end:
            try:
                meta = p._get_property("af-metadata/bands")
            except Exception:
                meta = None
            if meta and time.time() > end - 8.5:      # let a few frames through
                break
            time.sleep(0.05)
        assert meta, "the bands filter published nothing"
        b = audio.band_levels(meta, 2)
        near = lambda f: min(range(len(audio.BANDS)), key=lambda i: abs(math.log(audio.BANDS[i] / f)))
        lo, hi = near(100), near(3000)
        assert b[lo] > 0.5 and b[hi] > 0.5
        quiet = [v for i, v in enumerate(b) if abs(i - lo) > 2 and abs(i - hi) > 2]
        assert max(quiet) < min(b[lo], b[hi]) - 0.3          # the bands in between stay low
        assert p._get_property("audio-out-params")["channels"] == "stereo"
        assert p._get_property("af-metadata/meter")          # the meter still works beside it
    finally:
        p.terminate()
    assert audio.bands_filter("", 0) == ""


def test_equalizer_presets_and_filter():
    """The Effects panel's equalizer (audio.eq_*): ten bands, clamped, presets found back, never clipping."""
    assert len(audio.EQ_BANDS) == 10 and all(len(g) == 10 for g in audio.EQ_PRESETS.values())
    assert audio.eq_gains([30, -30, "x", None]) == [12.0, -12.0] + [0.0] * 8
    assert audio.eq_preset_of(audio.EQ_PRESETS["rock"]) == "rock"
    assert audio.eq_preset_of([1] + [0] * 9) == "custom"
    assert audio.eq_preamp(audio.EQ_PRESETS["bass"]) == -6 and audio.eq_preamp([-3] * 10) == 0
    f = audio.eq_filter(audio.EQ_PRESETS["bass"])
    assert f.startswith("@eq:lavfi=[volume=-6dB,equalizer=f=31:") and f.count("equalizer=") == 10
    assert audio.eq_commands([0] * 10, [0] * 10) == []
    assert audio.eq_commands([0] * 10, [0, 0, 0, 0, 0, 3] + [0] * 4) == [
        ("af-command", "eq", "volume", "-3dB", "Parsed_volume_0"),
        ("af-command", "eq", "g", "3", "Parsed_equalizer_6")]


def test_mpv_equalizer_moves_a_band_while_it_plays(tmp_path):
    """A 1 kHz tone through eq_filter: the 1 kHz band goes up 9 dB live (af-command, no rebuild); the preamp
    takes the same 9 dB off, so the level comes back; a band far away changes nothing."""
    from p2pstream.platform import prepare_libmpv
    prepare_libmpv()
    import mpv

    path = tmp_path / "1k.wav"
    rate = 48000
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(rate)
        w.writeframes(b"".join(struct.pack("<h", int(8000 * math.sin(2 * math.pi * 1000 * i / rate)))
                               for i in range(rate * 8)))

    locale.setlocale(locale.LC_NUMERIC, "C")
    p = mpv.MPV(vo="null", ao="null", loglevel="warn")

    def rms():
        time.sleep(0.4)                  # let the change reach the meter
        vals = []
        for _ in range(8):
            meta = p._get_property("af-metadata/meter") or {}
            v = meta.get("lavfi.astats.Overall.RMS_level")
            if v not in (None, "-inf"):
                vals.append(float(v))
            time.sleep(0.05)
        return sum(vals) / len(vals)

    try:
        flat = [0.0] * 10
        p["af"] = audio.eq_filter(flat) + "," + audio.AF_METER
        p.loadfile(str(path))
        end = time.time() + 10
        while time.time() < end and not p._get_property("af-metadata/meter"):
            time.sleep(0.05)
        base = rms()
        up = flat[:5] + [9.0] + flat[6:]
        for cmd in audio.eq_commands(flat, up):
            if cmd[2] == "g":            # the band alone first: +9 dB
                p.command(*cmd)
        assert abs(rms() - base - 9) < 1.0
        for cmd in audio.eq_commands(flat, up):
            if cmd[2] == "volume":       # then the preamp: back to where it was
                p.command(*cmd)
        assert abs(rms() - base) < 1.0
        far = up[:]
        far[0] = -12.0                   # 31 Hz: a 1 kHz tone doesn't hear it
        for cmd in audio.eq_commands(up, far):
            p.command(*cmd)
        assert abs(rms() - base) < 1.0
    finally:
        p.terminate()


def test_sound_spaces_and_their_filter():
    """The Effects panel's sound space (audio.space_*): a known id or off, an amount of 0-100, the same filter
    every time, and two commands that move the amount while it plays."""
    assert audio.space_id("hall") == "hall" and audio.space_id("moon") == "" and audio.space_id(None) == ""
    assert audio.space_amount("70") == 70 and audio.space_amount(400) == 100 and audio.space_amount("x") == 50
    assert audio.space_filter("") == "" and audio.space_filter("moon") == ""
    f = audio.space_filter("hall", 50)
    assert f == audio.space_filter("hall", 50) and f != audio.space_filter("cave", 50)
    assert f.startswith("@space:lavfi=[volume=") and f.count("aecho=") == 3 and f.endswith("alimiter=limit=0.97:level=0]")
    # the names space_commands talks to: the 1st filter of the graph, and the 3rd (the echo copy's level)
    graph = f[len("@space:lavfi=["):-1].replace(";", ",").split(",")
    names = ["".join(part.split("]")[-1] for part in g.split("[")).split("=")[0] for g in graph]   # labels off
    assert names[0] == "volume" and names[2] == "volume"
    wide = audio.space_filter("hall", 50, "stereo")         # stereo: each side gets echoes of its own
    assert wide.count("aecho=") == 6 and "pan=mono|c0=FL" in wide and "pan=mono|c0=FR" in wide
    assert wide.split(",")[:3] == f.split(",")[:3]          # the same two names in both forms
    assert audio.space_commands("hall", 50, 50) == [] and audio.space_commands("", 0, 100) == []
    assert audio.space_commands("hall", 50, 0) == [
        ("af-command", "space", "volume", "0dB", "Parsed_volume_0"),
        ("af-command", "space", "volume", "0", "Parsed_volume_2")]


def test_mpv_plays_a_burst_in_a_room_and_in_a_cave(tmp_path):
    """A 0.2 s burst through space_filter, written out by mpv: nothing after it when off, a short tail in a room,
    a long one in a cave, and a burst at full level never clips with its own echo on top."""
    from p2pstream.platform import prepare_libmpv
    prepare_libmpv()
    import mpv
    import numpy as np

    rate = 48000
    src = tmp_path / "burst.wav"
    with wave.open(str(src), "wb") as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(rate)
        w.writeframes(b"".join(
            struct.pack("<hh", *([int(32000 * math.sin(2 * math.pi * 880 * i / rate))
                                  if rate // 2 <= i < rate * 7 // 10 else 0] * 2)) for i in range(rate * 6)))
    locale.setlocale(locale.LC_NUMERIC, "C")

    def tail(name):
        out = tmp_path / f"{name or 'off'}.wav"
        errors = []
        p = mpv.MPV(vo="null", o=str(out), of="wav", oac="pcm_s16le", loglevel="error",
                    log_handler=lambda lvl, comp, msg: errors.append(msg))
        try:
            if name:
                p["af"] = audio.space_filter(name, 100)
            p.play(str(src))
            p.wait_for_playback()
        finally:
            p.terminate()
        assert not errors, errors
        with wave.open(str(out)) as w:
            a = np.frombuffer(w.readframes(w.getnframes()), "<i2").reshape(-1, w.getnchannels())[:, 0].astype(float)
        assert np.abs(a).max() <= 32767 * 0.98          # the limiter's 0.97: the echo never makes it clip
        win = rate // 50
        env = np.array([np.sqrt(np.mean(a[i:i + win] ** 2)) for i in range(0, len(a) - win, win)])
        after = env[int(0.7 * 50) + 1:]
        heard = np.nonzero(after > env.max() / 100)[0]   # still within 40 dB of the burst
        return (heard[-1] + 1) / 50 if len(heard) else 0.0

    off, room, cave = tail(""), tail("room"), tail("cave")
    assert off == 0.0
    assert 0.05 < room < 0.6, room
    assert 1.5 < cave < 5.0, cave
