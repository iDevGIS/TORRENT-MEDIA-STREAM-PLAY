"""Chromecast (Google Cast) with pychromecast: the Default Media Receiver pulls the video over HTTP."""
from __future__ import annotations

import threading
import time
from dataclasses import dataclass


@dataclass
class CastTarget:
    uuid: str
    name: str
    model: str
    host: str
    info: object          # pychromecast CastInfo


def discover(timeout: float = 4.0) -> list[CastTarget]:
    try:
        import pychromecast
        import zeroconf
        from pychromecast.discovery import CastBrowser, SimpleCastListener
    except ImportError:
        return []
    zc = zeroconf.Zeroconf()
    browser = CastBrowser(SimpleCastListener(), zc)
    try:
        browser.start_discovery()
        time.sleep(timeout)
        out = []
        for uuid, ci in list(browser.devices.items()):
            if ci.cast_type in (None, "cast"):     # skip speaker groups and audio-only devices
                out.append(CastTarget(str(uuid), ci.friendly_name or ci.host, ci.model_name or "", ci.host, ci))
        return out
    finally:
        try:
            browser.stop_discovery()
        except Exception:
            pass
        zc.close()


class ChromecastSession:
    kind = "chromecast"

    def __init__(self, target: CastTarget):
        import pychromecast
        import zeroconf
        self._zc = zeroconf.Zeroconf()
        self.cc = pychromecast.get_chromecast_from_cast_info(target.info, self._zc, tries=2, timeout=10)
        self.cc.wait(timeout=15)
        self.mc = self.cc.media_controller
        self._lock = threading.Lock()

    def start(self, url: str, mime: str, title: str, size: int = 0, subs: dict | None = None,
              position: float = 0.0) -> None:
        from pychromecast.controllers.media import STREAM_TYPE_BUFFERED
        vtt = (subs or {}).get("vtt")
        kw = dict(title=title, current_time=position or None, stream_type=STREAM_TYPE_BUFFERED)
        if vtt:
            kw.update(subtitles=vtt, subtitles_lang="und", subtitles_mime="text/vtt", subtitle_id=1)
        self.mc.play_media(url, mime, **kw)
        self.mc.block_until_active(timeout=20)
        if vtt:
            try:
                self.mc.enable_subtitle(1)
            except Exception:
                pass

    def play(self) -> None:
        self.mc.play()

    def pause(self) -> None:
        self.mc.pause()

    def seek(self, sec: float) -> None:
        self.mc.seek(sec)

    def set_volume(self, pct: int) -> None:
        self.cc.set_volume(max(0, min(100, int(pct))) / 100)

    def stop(self) -> None:
        try:
            self.mc.stop()
            self.cc.quit_app()
        except Exception:
            pass

    def close(self) -> None:
        try:
            self.cc.disconnect(timeout=5)
        except Exception:
            pass
        self._zc.close()

    def status(self) -> dict:
        s = self.mc.status
        state = {"PLAYING": "playing", "PAUSED": "paused", "BUFFERING": "buffering",
                 "IDLE": "idle"}.get(s.player_state or "", "buffering")
        if state == "idle" and s.idle_reason == "ERROR":
            state = "error"
        elif state == "idle" and s.idle_reason == "FINISHED":
            state = "ended"
        return {"state": state, "position": float(s.adjusted_current_time or s.current_time or 0),
                "duration": float(s.duration or 0)}
