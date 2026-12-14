"""
Crossfade between two songs of a playlist (PlayerPage, MpvVideo.crossfadePrepare / crossfadeGo).

There is one player, and it can play one file. So the song that ends is not faded out there: a few seconds before
its end a second libmpv (`Tail`, sound only) opens the same file, paused, at the place the fade begins. At that
place the player goes on to the next song (which fades in, `gain_db`) and the tail plays the old song's last seconds,
fading out (`afade`). The player always holds the song that is coming, so nothing is handed over.

The tail reads the file from disk: only a song that is all there can be faded (`Library.file_on_disk`); the
player's own stream belongs to one file at a time and is gone the moment the next song starts.
"""
from __future__ import annotations

import logging
import math
import threading

log = logging.getLogger("p2pstream.crossfade")

SECONDS = 5            # the setting's default
LONGEST = 15           # the longest fade the setting takes
FLOOR_DB = -60.0       # where a fade-in starts: as good as silent


def clean_seconds(v) -> int:
    """The setting: 0 = no crossfade, else 1-15 seconds."""
    try:
        return max(0, min(LONGEST, int(v)))
    except (TypeError, ValueError):
        return SECONDS


def gain_db(t: float, seconds: float) -> float:
    """The new song's gain `t` seconds into a fade-in: a quarter sine (with the tail's `qsin` fade-out the two add
    up to the same loudness all the way), in dB for mpv's `volume-gain`."""
    if seconds <= 0 or t >= seconds:
        return 0.0
    g = math.sin(math.pi / 2 * max(0.0, t) / seconds)
    return max(FLOOR_DB, 20 * math.log10(g)) if g > 0 else FLOOR_DB


def fade_out(start: float, seconds: float) -> str:
    """The tail's filter: silent `seconds` after `start` (the file's own time)."""
    return f"lavfi=[afade=t=out:st={start:.3f}:d={seconds:.3f}:curve=qsin]"


_tails: list = []          # every tail still alive, so quitting can stop them (stop_all)
_lock = threading.Lock()


class Tail:
    """The last seconds of a song on a libmpv of its own. `prepare` opens it paused, `go` lets it play to its end."""

    def __init__(self):
        self._p = None
        self.started = False

    def prepare(self, path: str, start: float, seconds: float, volume: float = 100.0, muted: bool = False,
                device: str = "", af: str = "", **opts) -> bool:
        import mpv
        self.stop()
        try:
            p = mpv.MPV(vid="no", vo="null", sid="no", audio_display="no", pause=True, idle="no", keep_open="no",
                        volume_max=200, input_default_bindings=False, osc=False, ytdl=False,
                        start=f"{max(0.0, start):.3f}", **opts)
            p["volume"] = float(volume)
            p["mute"] = bool(muted)
            if device and device != "auto":
                p["audio-device"] = device
            p["af"] = ",".join(f for f in (af, fade_out(start, seconds)) if f)

            @p.event_callback("end-file")
            def _ended(_ev):                 # on its event thread: it can't stop itself from there
                threading.Thread(target=self.stop, daemon=True, name="crossfade-end").start()

            p.command_async("loadfile", path, "replace")
        except Exception as e:  # noqa: BLE001 - no crossfade is not an error worth showing
            log.warning("crossfade: the tail didn't open: %s", e)
            return False
        self._p = p
        self.started = False
        with _lock:
            _tails.append(self)
        return True

    @property
    def ready(self) -> bool:
        return self._p is not None

    def go(self) -> bool:
        p = self._p
        if p is None:
            return False
        try:
            p.command_async("set", "pause", "no")
        except Exception:  # noqa: BLE001
            return False
        self.started = True
        return True

    def stop(self) -> None:
        with _lock:
            p, self._p = self._p, None
            if self in _tails:
                _tails.remove(self)
        if p is not None:
            try:
                p.terminate()
            except Exception:  # noqa: BLE001
                pass


def stop_all() -> None:
    with _lock:
        tails = list(_tails)
    for t in tails:
        t.stop()
