"""Says in the log where the app is stuck. The window's thread ticks a clock; a thread of its own watches it and,
when it has stood still for STALL seconds, writes every thread's Python stack (once per stall, and how long it
took when it comes back). A window that hangs answers nothing and logs nothing: the 1.33.8 host hung that way and
had to be killed with no trace of where."""
from __future__ import annotations

import logging
import sys
import threading
import time
import traceback

log = logging.getLogger("p2pstream")

STALL = 10.0        # quitting and opening a video stop the thread for a few seconds: not worth a report
EVERY = 2.0


def stacks(frames: dict | None = None) -> str:
    names = {t.ident: t.name for t in threading.enumerate()}
    out = []
    for ident, frame in (frames or sys._current_frames()).items():
        out.append(f"--- {names.get(ident, '?')} ({ident})\n" + "".join(traceback.format_stack(frame)))
    return "\n".join(out)


class Watchdog:
    def __init__(self, stall: float = STALL, every: float = EVERY, report=None):
        self.stall, self.every = stall, every
        self.report = report or (lambda text: log.error("%s", text))
        self.beat_at = time.monotonic()
        self.gui = threading.get_ident()
        self._stop = threading.Event()
        self._thread: threading.Thread | None = None

    def beat(self) -> None:
        """Called from the watched thread, about once a second."""
        self.beat_at = time.monotonic()

    def start(self) -> None:
        self._thread = threading.Thread(target=self._run, daemon=True, name="watchdog")
        self._thread.start()

    def stop(self) -> None:
        self._stop.set()

    def _run(self) -> None:
        told = False
        last = time.monotonic()
        while not self._stop.wait(self.every):
            now = time.monotonic()
            slept, last = now - last, now
            if slept > self.every * 3:          # this thread stood still too: the PC slept, nothing is stuck
                self.beat_at = now
                continue
            quiet = now - self.beat_at
            if quiet >= self.stall and not told:
                told = True
                frames = sys._current_frames()
                here = "".join(traceback.format_stack(frames[self.gui])) if self.gui in frames else ""
                self.report(f"watchdog: the window has not answered for {quiet:.0f} s. Its thread is at:\n{here}\n"
                            f"Every thread:\n{stacks(frames)}")
            elif told and quiet < self.every * 2:
                told = False
                self.report("watchdog: the window answers again")
