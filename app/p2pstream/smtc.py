"""
Windows media controls (System Media Transport Controls): what is playing shows in the media flyout of the volume
and lock screens, and the keyboard's media keys and the flyout's buttons play, pause, skip and seek.

A desktop app gets SMTC through a WinRT MediaPlayer whose own command handling is off (it never plays anything:
mpv does). Every WinRT call runs on one worker thread with an asyncio loop (some calls are async); button presses
come back on WinRT's threads and reach Qt as queued signals. Without the winrt packages (or off Windows) this is
a QObject that does nothing.
"""
from __future__ import annotations

import asyncio
import datetime
import logging
import sys
import threading
import time

from PySide6.QtCore import QObject, Signal, Slot

log = logging.getLogger("p2pstream")

try:
    if sys.platform != "win32":
        raise ImportError
    from winrt.windows.media import (MediaPlaybackStatus, MediaPlaybackType, SystemMediaTransportControlsButton,
                                     SystemMediaTransportControlsTimelineProperties)
    from winrt.windows.media.playback import MediaPlayer
    from winrt.windows.storage.streams import DataWriter, InMemoryRandomAccessStream, RandomAccessStreamReference
    AVAILABLE = True
except ImportError:       # no winrt: the media controls are simply not there
    AVAILABLE = False

MAX_COVER = 4 * 1024 * 1024


def _td(sec: float) -> datetime.timedelta:
    return datetime.timedelta(seconds=max(0.0, float(sec or 0.0)))


class MediaControls(QObject):
    """QML: mediaControls.show(...) when something starts, setState(...) as it plays, hide() when it stops."""
    playRequested = Signal()
    pauseRequested = Signal()
    toggleRequested = Signal()
    nextRequested = Signal()
    previousRequested = Signal()
    stopRequested = Signal()
    seekRequested = Signal(float)

    def __init__(self, parent=None):
        super().__init__(parent)
        self._loop: asyncio.AbstractEventLoop | None = None
        self._smtc = None
        self._player = None
        self._cover_key = None
        self._last = (None, 0.0, 0.0, 0.0)     # (playing, position, duration, when) last sent
        if AVAILABLE:
            ready = threading.Event()
            threading.Thread(target=self._run, args=(ready,), name="smtc", daemon=True).start()
            ready.wait(5)

    # ---- the worker thread
    def _run(self, ready: threading.Event) -> None:
        self._loop = asyncio.new_event_loop()
        asyncio.set_event_loop(self._loop)
        try:
            self._player = MediaPlayer()
            self._player.command_manager.is_enabled = False
            s = self._smtc = self._player.system_media_transport_controls
            s.is_enabled = False
            for name in ("play", "pause", "stop", "next", "previous"):
                setattr(s, f"is_{name}_enabled", True)
            s.add_button_pressed(self._on_button)
            s.add_playback_position_change_requested(lambda _s, a: self.seekRequested.emit(
                a.requested_playback_position.total_seconds()))
        except Exception:                       # noqa: BLE001 (an older Windows, a broken winrt install)
            log.exception("media controls: not available")
            self._smtc = None
        ready.set()
        self._loop.run_forever()

    def _on_button(self, _sender, args) -> None:
        b = args.button
        B = SystemMediaTransportControlsButton
        {B.PLAY: self.playRequested, B.PAUSE: self.pauseRequested, B.STOP: self.stopRequested,
         B.NEXT: self.nextRequested, B.PREVIOUS: self.previousRequested}.get(b, self.toggleRequested).emit()

    def _call(self, fn, *args) -> None:
        if self._smtc is not None and self._loop is not None:
            self._loop.call_soon_threadsafe(lambda: self._loop.create_task(self._guard(fn, *args)))

    async def _guard(self, fn, *args) -> None:
        try:
            await fn(*args)
        except Exception:                       # noqa: BLE001 (the flyout is a nicety: never take the player down)
            log.exception("media controls: update failed")

    # ---- what QML calls
    @Slot(str, str, str, str, bool, bool, bool)
    def show(self, title: str, artist: str, album: str, cover: str, music: bool, has_next: bool, has_prev: bool):
        """Something started playing: its title, artist, album, cover (file path or file:// URL, may be empty)."""
        self._last = (None, 0.0, 0.0, 0.0)
        self._call(self._show, title, artist, album, cover, music, has_next, has_prev)

    async def _show(self, title, artist, album, cover, music, has_next, has_prev):
        s = self._smtc
        s.is_enabled = True
        s.is_next_enabled = has_next
        s.is_previous_enabled = has_prev
        d = s.display_updater
        d.clear_all()
        if music:
            d.type = MediaPlaybackType.MUSIC
            d.music_properties.title = title
            d.music_properties.artist = artist
            d.music_properties.album_title = album
        else:
            d.type = MediaPlaybackType.VIDEO
            d.video_properties.title = title
            d.video_properties.subtitle = artist
        path = cover[8:] if cover.startswith("file:///") else cover
        if path:
            from urllib.parse import unquote
            try:
                with open(unquote(path), "rb") as f:
                    data = f.read(MAX_COVER + 1)
                if len(data) <= MAX_COVER:
                    stream = InMemoryRandomAccessStream()
                    w = DataWriter(stream)
                    w.write_bytes(data)
                    await w.store_async()
                    w.detach_stream()
                    stream.seek(0)
                    d.thumbnail = RandomAccessStreamReference.create_from_stream(stream)
            except OSError:
                pass
        d.update()

    @Slot(bool, float, float)
    def setState(self, playing: bool, position: float, duration: float):
        """Playing or paused, and where. Sent when the state or length changes, when the position jumps (a seek),
        and every 5 s while playing: in between, Windows moves the bar on its own."""
        was, pos, dur, at = self._last
        now = time.monotonic()
        expected = pos + (now - at if was else 0.0)
        if was == playing and dur == duration and abs(position - expected) < 2 and now - at < 5:
            return
        self._last = (playing, position, duration, now)
        self._call(self._state, playing, position, duration)

    async def _state(self, playing, position, duration):
        s = self._smtc
        s.playback_status = MediaPlaybackStatus.PLAYING if playing else MediaPlaybackStatus.PAUSED
        if duration > 0:
            tl = SystemMediaTransportControlsTimelineProperties()
            tl.start_time = tl.min_seek_time = _td(0)
            tl.end_time = tl.max_seek_time = _td(duration)
            tl.position = _td(min(position, duration))
            s.update_timeline_properties(tl)

    @Slot()
    def hide(self):
        """Nothing plays any more: take it off the flyout."""
        self._last = (None, 0.0, 0.0, 0.0)
        self._call(self._hide)

    async def _hide(self):
        self._smtc.playback_status = MediaPlaybackStatus.STOPPED
        self._smtc.display_updater.clear_all()
        self._smtc.display_updater.update()
        self._smtc.is_enabled = False

    def close(self) -> None:
        if self._loop is not None:
            self.hide()
            self._loop.call_soon_threadsafe(self._loop.stop)
