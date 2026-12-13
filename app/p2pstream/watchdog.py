"""Says in the log where the app is stuck. The window's thread ticks a clock; a thread of its own watches it and,
when it has stood still for STALL seconds, writes every thread's Python stack (once per stall, and how long it
took when it comes back). A window that hangs answers nothing and logs nothing: the 1.33.8 host hung that way and
had to be killed with no trace of where.

That thread is Python, so it stands still too when the window's thread hangs while it holds the interpreter lock
(a call into Qt or mpv that never comes back): nothing was written at all. So the clock also winds a timer of
faulthandler's, which runs without the lock and writes every thread's stack to a file of its own (`trace`). The
next start (the hung app had to be killed) puts that file in the log."""
from __future__ import annotations

import faulthandler
import logging
import os
import sys
import threading
import time
import traceback

log = logging.getLogger("p2pstream")

STALL = 10.0        # quitting and opening a video stop the thread for a few seconds: not worth a report
EVERY = 2.0
ASLEEP = 120.0      # every thread stood still for longer than this: the PC slept (a thread keeping the lock is shorter)


def stacks(frames: dict | None = None) -> str:
    names = {t.ident: t.name for t in threading.enumerate()}
    out = []
    for ident, frame in (frames or sys._current_frames()).items():
        out.append(f"--- {names.get(ident, '?')} ({ident})\n" + "".join(traceback.format_stack(frame)))
    return "\n".join(out)


class Watchdog:
    def __init__(self, stall: float = STALL, every: float = EVERY, report=None, trace: str = ""):
        self.stall, self.every = stall, every
        self.trace = trace              # the file faulthandler writes to; "" = only the Python thread watches
        self._file = None
        self.report = report or (lambda text: log.error("%s", text))
        self.beat_at = time.monotonic()
        self.gui = threading.get_ident()
        self._stop = threading.Event()
        self._thread: threading.Thread | None = None

    def beat(self) -> None:
        """Called from the watched thread, about once a second."""
        self.beat_at = time.monotonic()
        if self._file is not None:      # wound again on every beat: it goes off only when the beats stop
            faulthandler.dump_traceback_later(self.stall, file=self._file)

    def last_run(self) -> None:
        """What faulthandler wrote while the last run hung, into the log; then the file is empty again."""
        text = self._written()
        try:
            when = time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(os.path.getmtime(self.trace)))
        except OSError:
            return
        if text:
            self.report(f"watchdog: the last run stopped answering at {when} and never came back. "
                        f"Its threads stood at:\n{text}")

    def _written(self) -> str:
        try:
            with open(self.trace, encoding="utf-8", errors="replace") as f:
                return f.read().strip()
        except OSError:
            return ""

    def _wipe(self) -> None:
        if self._file is not None:
            try:
                self._file.seek(0)
                self._file.truncate()
            except (OSError, ValueError):
                pass

    def start(self) -> None:
        if self.trace:
            self.last_run()
            try:
                self._file = open(self.trace, "w", encoding="utf-8")
            except OSError:
                self._file = None
        self._thread = threading.Thread(target=self._run, daemon=True, name="watchdog")
        self._thread.start()

    def stop(self) -> None:
        """The app is leaving: what follows (stopping the engine takes seconds) is not a hang."""
        self._stop.set()
        if self._file is not None:
            faulthandler.cancel_dump_traceback_later()
            self._wipe()
            f, self._file = self._file, None
            f.close()

    def _run(self) -> None:
        told = False
        last = time.monotonic()
        while not self._stop.wait(self.every):
            now = time.monotonic()
            slept, last = now - last, now
            if slept > self.every * 3:          # this thread stood still too
                self.beat_at = now
                text = self._written()
                if text and slept < ASLEEP:     # not the PC asleep: a thread kept the interpreter lock that long
                    self.report(f"watchdog: every thread stood still for {slept:.0f} s (one of them kept the "
                                f"interpreter lock). They stood at:\n{text}")
                self._wipe()                    # after a sleep: faulthandler's timer went off as the PC woke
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
                self._wipe()                    # it came back, and the stacks are in the log already
                self.report("watchdog: the window answers again")
