"""
AirPlay with pyatv: Apple TV and AirPlay 2 smart TVs. pyatv is asyncio, so it runs on one loop in a
background thread and the rest of the app calls it through `_run`.

Most devices need a one-time pairing: the TV shows a 4-digit code and the user types it in. The
credentials pyatv returns are kept (by the caller) per device and reused for later sessions.
"""
from __future__ import annotations

import asyncio
import threading
from dataclasses import dataclass

_loop: asyncio.AbstractEventLoop | None = None
_loop_lock = threading.Lock()


def _get_loop() -> asyncio.AbstractEventLoop:
    global _loop
    with _loop_lock:
        if _loop is None:
            _loop = asyncio.new_event_loop()
            threading.Thread(target=_loop.run_forever, name="airplay-loop", daemon=True).start()
        return _loop


def _run(coro, timeout: float = 30.0):
    return asyncio.run_coroutine_threadsafe(coro, _get_loop()).result(timeout)


@dataclass
class AirTarget:
    id: str
    name: str
    model: str
    host: str
    needs_pin: bool
    conf: object          # pyatv BaseConfig


def discover(timeout: float = 4.0) -> list[AirTarget]:
    try:
        import pyatv
        from pyatv.const import PairingRequirement, Protocol
    except ImportError:
        return []

    async def scan():
        return await pyatv.scan(asyncio.get_running_loop(), timeout=int(max(1, timeout)), protocol=Protocol.AirPlay)

    out = []
    for conf in _run(scan(), timeout + 10):
        svc = conf.get_service(Protocol.AirPlay)
        if svc is None or svc.pairing == PairingRequirement.Disabled:
            continue
        model = conf.device_info.model_str if conf.device_info else ""
        out.append(AirTarget(conf.identifier or str(conf.address), conf.name, model or "", str(conf.address),
                             svc.pairing == PairingRequirement.Mandatory, conf))
    return out


class Pairing:
    """One-time pairing: begin() makes the TV show a code, finish(pin) returns the credentials."""

    def __init__(self, target: AirTarget):
        self.target = target
        self._handler = None

    def begin(self) -> None:
        import pyatv
        from pyatv.const import Protocol

        async def go():
            self._handler = await pyatv.pair(self.target.conf, Protocol.AirPlay, asyncio.get_running_loop())
            await self._handler.begin()
        _run(go(), 20)

    def finish(self, pin: str) -> str:
        async def go():
            self._handler.pin(int(pin))
            await self._handler.finish()
            ok = self._handler.has_paired
            creds = self._handler.service.credentials if ok else ""
            await self._handler.close()
            return creds
        creds = _run(go(), 20)
        if not creds:
            raise RuntimeError("wrong code")
        return creds

    def cancel(self) -> None:
        if self._handler is not None:
            try:
                _run(self._handler.close(), 5)
            except Exception:
                pass


class AirPlaySession:
    kind = "airplay"

    def __init__(self, target: AirTarget, credentials: str = ""):
        import pyatv
        from pyatv.const import Protocol
        if credentials:
            target.conf.set_credentials(Protocol.AirPlay, credentials)

        async def go():
            return await pyatv.connect(target.conf, asyncio.get_running_loop())
        self.atv = _run(go(), 20)
        self._play_task = None
        self._error = ""

    def start(self, url: str, mime: str, title: str, size: int = 0, subs: dict | None = None,
              position: float = 0.0) -> None:
        async def play():
            try:
                await self.atv.stream.play_url(url, position=position)
            except asyncio.CancelledError:
                raise
            except Exception as e:  # noqa: BLE001 - shown to the user as the cast error
                self._error = str(e) or type(e).__name__

        async def go():
            self._play_task = asyncio.get_running_loop().create_task(play())
        _run(go(), 10)

    def play(self) -> None:
        _run(self.atv.remote_control.play(), 10)

    def pause(self) -> None:
        _run(self.atv.remote_control.pause(), 10)

    def seek(self, sec: float) -> None:
        _run(self.atv.remote_control.set_position(int(sec)), 10)

    def set_volume(self, pct: int) -> None:
        _run(self.atv.audio.set_volume(float(max(0, min(100, int(pct))))), 10)

    def stop(self) -> None:
        try:
            _run(self.atv.remote_control.stop(), 10)
        except Exception:
            pass
        if self._play_task is not None:
            _get_loop().call_soon_threadsafe(self._play_task.cancel)

    def close(self) -> None:
        try:
            pending = self.atv.close()
            if pending:
                _run(asyncio.gather(*pending, return_exceptions=True), 10)
        except Exception:
            pass

    def status(self) -> dict:
        from pyatv.const import DeviceState
        if self._error:
            return {"state": "error", "position": 0.0, "duration": 0.0, "error": self._error}
        p = _run(self.atv.metadata.playing(), 8)
        state = {DeviceState.Playing: "playing", DeviceState.Paused: "paused", DeviceState.Loading: "buffering",
                 DeviceState.Idle: "idle", DeviceState.Stopped: "idle"}.get(p.device_state, "buffering")
        if state == "idle" and self._play_task is not None and self._play_task.done():
            state = "ended"
        return {"state": state, "position": float(p.position or 0), "duration": float(p.total_time or 0)}
