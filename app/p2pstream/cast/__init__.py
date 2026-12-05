"""
Cast to a TV: Chromecast, DLNA smart TVs and AirPlay. The TV pulls the video from this computer over HTTP
(the streamer's LAN server), so the usual piece rushing works for the TV's reads and seeks too.

CastManager is plain Python and thread-based; the Qt side (caster.py) polls its state. Each session runs
on one worker thread that executes remote commands in order and polls the TV for its status about once
a second, so a slow TV never blocks the UI.
"""
from __future__ import annotations

import logging
import queue
import threading
import time
from dataclasses import dataclass, field

from ..engine.streamer import CAST_SUB_EXT
from .net import local_ip_for

log = logging.getLogger(__name__)

KINDS = ("chromecast", "dlna", "airplay")
NO_PULL_TIMEOUT = 20.0      # the TV accepted the video but never asked for it: likely blocked by a firewall


@dataclass
class Device:
    id: str
    name: str
    kind: str               # chromecast | dlna | airplay
    model: str = ""
    host: str = ""
    needs_pin: bool = False
    target: object = field(default=None, repr=False)

    def public(self, paired: bool) -> dict:
        return {"id": self.id, "name": self.name, "kind": self.kind, "model": self.model, "host": self.host,
                "needsPin": self.needs_pin and not paired}


def _discoverers():
    from . import airplay, chromecast, dlna
    return {
        "chromecast": lambda t: [Device("cc:" + x.uuid, x.name, "chromecast", x.model, x.host, False, x)
                                 for x in chromecast.discover(t)],
        "dlna": lambda t: [Device("dlna:" + x.udn, x.name.removeprefix("[TV] "), "dlna", x.model, x.host, False, x)
                           for x in dlna.discover(t)],
        "airplay": lambda t: [Device("air:" + x.id, x.name, "airplay", x.model, x.host, x.needs_pin, x)
                              for x in airplay.discover(t)],
    }


class CastManager:
    def __init__(self, credentials: dict | None = None, save_credentials=None):
        self.credentials: dict = dict(credentials or {})     # AirPlay device id -> pyatv credentials
        self._save_credentials = save_credentials or (lambda creds: None)
        self._lock = threading.Lock()
        self._devices: dict[str, Device] = {}
        self._scans = 0
        self._discover = _discoverers()
        # the current session
        self.device: Device | None = None
        self._queue: queue.Queue | None = None
        self._worker: threading.Thread | None = None
        self.state: dict = {"state": "off", "position": 0.0, "duration": 0.0, "error": ""}
        self.subtitles = False

    # -- discovery ---------------------------------------------------------------
    @property
    def scanning(self) -> bool:
        return self._scans > 0

    def devices(self) -> list[dict]:
        with self._lock:
            devs = sorted(self._devices.values(), key=lambda d: (KINDS.index(d.kind), d.name.lower()))
            return [d.public(d.id in self.credentials) for d in devs]

    def scan(self, timeout: float = 4.0) -> None:
        """Look for TVs in the background. Devices found earlier stay listed."""
        if self.scanning:
            return
        for kind, find in self._discover.items():
            with self._lock:
                self._scans += 1
            threading.Thread(target=self._scan_one, args=(kind, find, timeout), name=f"cast-scan-{kind}",
                             daemon=True).start()

    def _scan_one(self, kind, find, timeout):
        try:
            found = find(timeout)
            with self._lock:
                for d in found:
                    self._devices[d.id] = d
        except Exception:  # noqa: BLE001 - one protocol failing must not hide the others
            log.exception("cast discovery failed: %s", kind)
        finally:
            with self._lock:
                self._scans -= 1

    # -- session -------------------------------------------------------------------
    @property
    def active(self) -> bool:
        return self.device is not None

    def start(self, device_id: str, streamer, title: str, position: float = 0.0, sub_path: str = "") -> bool:
        with self._lock:
            dev = self._devices.get(device_id)
        if dev is None:
            return False
        self.stop()
        self.device = dev
        self.subtitles = bool(sub_path) and sub_path.lower().endswith(CAST_SUB_EXT) and dev.kind != "airplay"
        self.state = {"state": "connecting", "position": position, "duration": 0.0, "error": ""}
        self._queue = queue.Queue()
        self._worker = threading.Thread(target=self._run, args=(dev, self._queue, streamer, title, position,
                                                               sub_path if self.subtitles else ""),
                                        name="cast-session", daemon=True)
        self._worker.start()
        return True

    def command(self, name: str, *args) -> None:
        """play | pause | seek(sec) | volume(pct) | pin(code). Ignored when not casting."""
        if self._queue is not None:
            if name == "seek":
                self.state = dict(self.state, position=float(args[0]))
            self._queue.put((name, args))

    def stop(self) -> float:
        """Stop casting. Returns the last known position, to continue on this computer."""
        pos = float(self.state.get("position") or 0)
        q, w = self._queue, self._worker
        self._queue = self._worker = None
        self.device = None
        if q is not None:
            q.put(("stop", ()))
        if w is not None:
            w.join(6)
        self.state = {"state": "off", "position": pos, "duration": 0.0, "error": ""}
        return pos

    def _set(self, q, **kw):
        if self._queue is q:          # a stopped session must not overwrite the next one's state
            old = self.state.get("state")
            self.state = dict(self.state, **kw)
            if self.state.get("state") != old:
                log.info("cast %s: %s%s", self.device.kind if self.device else "", self.state.get("state"),
                         f" ({self.state['error']})" if self.state.get("error") else "")

    def _connect(self, dev: Device, q):
        if dev.kind == "dlna":
            from .dlna import DlnaSession
            return DlnaSession(dev.target)
        if dev.kind == "chromecast":
            from .chromecast import ChromecastSession
            return ChromecastSession(dev.target)
        from .airplay import AirPlaySession
        creds = self.credentials.get(dev.id, "")
        if dev.needs_pin and not creds:
            creds = self._pair(dev, q)
            if not creds:
                return None
        return AirPlaySession(dev.target, creds)

    def _pair(self, dev: Device, q) -> str:
        """Ask the TV for a code and wait for the user to type it (command 'pin')."""
        from .airplay import Pairing
        pairing = Pairing(dev.target)
        pairing.begin()
        self._set(q, state="pin", error="")
        while True:
            name, args = q.get()
            if name == "stop":
                pairing.cancel()
                q.put(("stop", ()))
                return ""
            if name != "pin":
                continue
            try:
                creds = pairing.finish(str(args[0]))
            except Exception:  # noqa: BLE001
                self._set(q, state="pin", error="wrong_pin")
                pairing = Pairing(dev.target)
                pairing.begin()           # a fresh code appears on the TV
                continue
            self.credentials[dev.id] = creds
            self._save_credentials(dict(self.credentials))
            self._set(q, state="connecting", error="")
            return creds

    def _run(self, dev: Device, q: queue.Queue, streamer, title: str, position: float, sub_path: str):
        session = None
        try:
            ip = local_ip_for(dev.host)
            url = streamer.serve_lan(ip)
            streamer.cast_sub = sub_path or None
            subs = streamer.sub_urls(url.split("/v/")[0])
            session = self._connect(dev, q)
            if session is None:
                return
            streamer.lan_seen = 0.0
            log.info("cast to %s (%s %s) from %.0f s, subtitles: %s", dev.name, dev.kind, dev.model, position,
                     "yes" if subs else "no")
            session.start(url, streamer.mime, title, streamer.size, subs, position)
            started = time.monotonic()
            played = False
            self._set(q, state="buffering")
            while True:
                try:
                    name, args = q.get(timeout=1.0)
                except queue.Empty:
                    name, args = "", ()
                if name == "stop":
                    session.stop()
                    return
                try:
                    if name == "play":
                        session.play()
                    elif name == "pause":
                        session.pause()
                    elif name == "seek":
                        session.seek(args[0])
                    elif name == "volume":
                        session.set_volume(args[0])
                except Exception as e:  # noqa: BLE001 - a refused command is shown, casting goes on
                    log.warning("cast %s failed: %s", name, e)
                if not q.empty():
                    continue
                try:
                    st = session.status()
                except Exception as e:  # noqa: BLE001
                    log.warning("cast status failed: %s", e)
                    continue
                if st["state"] in ("buffering", "idle") and not streamer.lan_seen \
                        and time.monotonic() - started > NO_PULL_TIMEOUT:
                    st = dict(st, state="error", error="no_pull")
                if st["state"] in ("playing", "paused"):
                    played = True
                elif st["state"] == "idle":
                    if played:
                        st["state"] = "ended"          # a TV that reached the end just reports STOPPED
                    elif time.monotonic() - started < 8:
                        st["state"] = "buffering"      # TVs report STOPPED for a moment while loading
                if st["state"] == "playing" and st.get("position", 0) <= 0:
                    st.pop("position", None)           # keep the last position instead of a 0 glitch
                self._set(q, **dict({"error": ""}, **st))
                if st["state"] in ("error", "ended"):
                    return
        except Exception as e:  # noqa: BLE001 - connection refused, unsupported file, ...
            log.exception("casting to %s failed", dev.name)
            self._set(q, state="error", error=str(e) or type(e).__name__)
        finally:
            if session is not None:
                session.close()
            if self._queue is None or self._queue is q:
                streamer.stop_lan()
