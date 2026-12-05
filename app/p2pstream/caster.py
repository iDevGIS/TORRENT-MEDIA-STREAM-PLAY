"""
Caster: the QObject the player uses to cast to a TV. Wraps cast.CastManager (thread-based) and polls it on
a timer, like Backend polls libtorrent, so QML only ever sees plain properties.
"""
from __future__ import annotations

import json
import os

from PySide6.QtCore import Property, QObject, QSettings, QTimer, Signal, Slot

from .cast import CastManager


class Caster(QObject):
    changed = Signal()
    devicesChanged = Signal()

    def __init__(self, library, settings: QSettings, parent=None):
        super().__init__(parent)
        self.lib = library
        self.settings = settings
        try:
            creds = json.loads(str(settings.value("airplayCredentials", "") or "{}"))
        except ValueError:
            creds = {}
        self.mgr = CastManager(creds, self._save_credentials)
        self._snap: dict = {}
        self._devices: list = []
        self._scanning = False
        self._timer = QTimer(self)
        self._timer.setInterval(400)
        self._timer.timeout.connect(self._poll)
        self._timer.start()

    def _save_credentials(self, creds: dict):
        # called from the cast thread; QSettings is thread-safe for single writes
        self.settings.setValue("airplayCredentials", json.dumps(creds))

    def _poll(self):
        devs = self.mgr.devices()
        scanning = self.mgr.scanning
        if devs != self._devices or scanning != self._scanning:
            self._devices, self._scanning = devs, scanning
            self.devicesChanged.emit()
        d = self.mgr.device
        snap = dict(self.mgr.state, active=d is not None, name=d.name if d else "", kind=d.kind if d else "",
                    subtitles=self.mgr.subtitles)
        if snap != self._snap:
            self._snap = snap
            self.changed.emit()

    # -- discovery ------------------------------------------------------------------
    @Property("QVariantList", notify=devicesChanged)
    def devices(self):
        return self._devices

    @Property(bool, notify=devicesChanged)
    def scanning(self):
        return self._scanning

    @Slot()
    def scan(self):
        self.mgr.scan()
        self._poll()

    # -- the session --------------------------------------------------------------------
    def _get(self, key, default=None):
        return self._snap.get(key, default)

    @Property(bool, notify=changed)
    def active(self):
        return bool(self._get("active", False))

    @Property(str, notify=changed)
    def deviceName(self):
        return self._get("name", "")

    @Property(str, notify=changed)
    def kind(self):
        return self._get("kind", "")

    @Property(str, notify=changed)
    def state(self):
        """off | connecting | pin | buffering | playing | paused | idle | ended | error"""
        return self._get("state", "off")

    @Property(float, notify=changed)
    def position(self):
        return float(self._get("position", 0.0) or 0.0)

    @Property(float, notify=changed)
    def duration(self):
        return float(self._get("duration", 0.0) or 0.0)

    @Property(str, notify=changed)
    def error(self):
        return self._get("error", "")

    @Property(bool, notify=changed)
    def subtitles(self):
        return bool(self._get("subtitles", False))

    @Slot(str, float, str, result=bool)
    def start(self, device_id: str, position: float, sub_path: str) -> bool:
        st = self.lib.streamer
        lid = self.lib.streaming_id or ""
        if st is None or not st.ready:
            return False
        title = os.path.splitext(st.name)[0]
        if lid and lid in self.lib.lessons:
            title = self.lib.lessons[lid].name
        ok = self.mgr.start(device_id, st, title, position, sub_path)
        self._poll()
        return ok

    @Slot()
    def play(self):
        self.mgr.command("play")
        self.mgr.state = dict(self.mgr.state, state="playing")
        self._poll()

    @Slot()
    def pause(self):
        self.mgr.command("pause")
        self.mgr.state = dict(self.mgr.state, state="paused")
        self._poll()

    @Slot()
    def togglePause(self):
        if self.state == "paused":
            self.play()
        else:
            self.pause()

    @Slot(float)
    def seek(self, sec: float):
        dur = self.duration
        sec = max(0.0, min(sec, dur - 1)) if dur > 1 else max(0.0, sec)
        self.mgr.command("seek", sec)
        self._poll()

    @Slot(float)
    def seekBy(self, delta: float):
        self.seek(self.position + delta)

    @Slot(int)
    def setVolume(self, pct: int):
        self.mgr.command("volume", pct)

    @Slot(str)
    def sendPin(self, code: str):
        self.mgr.command("pin", code.strip())

    @Slot(result=float)
    def stop(self) -> float:
        pos = self.mgr.stop()
        self._poll()
        return pos
