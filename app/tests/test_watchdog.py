"""The watchdog that says where a hung window is stuck (p2pstream/watchdog.py)."""
import threading
import time

from p2pstream.watchdog import Watchdog


def test_a_stalled_thread_is_reported_once_with_its_stack_and_again_when_it_is_back():
    said = []
    w = Watchdog(stall=0.3, every=0.05, report=said.append)
    stuck = threading.Event()

    def stuck_in_here():
        stuck.wait(5)

    def watched():
        w.gui = threading.get_ident()
        for _ in range(4):
            w.beat()
            time.sleep(0.05)
        stuck_in_here()                              # no beat for as long as it waits
        for _ in range(6):
            w.beat()
            time.sleep(0.05)

    t = threading.Thread(target=watched)
    w.start()
    t.start()
    try:
        time.sleep(1.0)
        assert len(said) == 1                        # once, not every check
        assert "has not answered" in said[0] and "stuck_in_here" in said[0] and "watchdog" in said[0]
        stuck.set()
        t.join(5)
        time.sleep(0.2)
        assert len(said) == 2 and "answers again" in said[1]
    finally:
        stuck.set()
        w.stop()


def test_a_thread_that_keeps_ticking_is_left_alone():
    said = []
    w = Watchdog(stall=0.3, every=0.05, report=said.append)
    w.start()
    try:
        for _ in range(16):
            w.beat()
            time.sleep(0.05)
        assert said == []
    finally:
        w.stop()


def _hold_the_lock(ms):
    import ctypes
    ctypes.PyDLL("kernel32").Sleep(ms)               # PyDLL keeps the interpreter lock for the whole call


def test_a_thread_stuck_with_the_interpreter_lock_leaves_its_stack_for_the_next_start(tmp_path):
    """A call that never gives the lock back stops every Python thread, the watchdog's too (1.33.12 wrote nothing):
    faulthandler's timer runs without the lock and writes the stacks to a file the next start reads."""
    import faulthandler
    trace = str(tmp_path / "hang.txt")
    said = []
    w = Watchdog(stall=0.4, every=0.05, report=said.append, trace=trace)
    w.start()
    w._stop.set()                                    # its Python thread is gone, as in an app that never comes back
    w._thread.join(2)

    def stuck_with_the_lock():
        _hold_the_lock(1200)

    try:
        w.beat()
        stuck_with_the_lock()
        text = open(trace, encoding="utf-8").read()
        assert "Timeout" in text and "stuck_with_the_lock" in text
        assert said == []
    finally:
        faulthandler.cancel_dump_traceback_later()   # as if the app was killed: the file stays
        w._file.close()
    said2 = []
    w2 = Watchdog(stall=5, every=0.05, report=said2.append, trace=trace)
    w2.start()
    try:
        assert len(said2) == 1 and "last run stopped answering" in said2[0] and "stuck_with_the_lock" in said2[0]
        assert open(trace, encoding="utf-8").read() == ""
    finally:
        w2.stop()
    said3 = []
    w3 = Watchdog(stall=5, every=0.05, report=said3.append, trace=trace)
    w3.start()                                       # a run that left as it should says nothing
    w3.stop()
    assert said3 == []


def test_a_thread_that_kept_the_lock_for_a_while_is_reported_when_it_lets_go(tmp_path):
    trace = str(tmp_path / "hang.txt")
    said = []
    w = Watchdog(stall=0.4, every=0.05, report=said.append, trace=trace)
    w.start()

    def kept_the_lock_a_while():
        _hold_the_lock(1200)

    try:
        w.beat()
        kept_the_lock_a_while()
        time.sleep(0.3)
        assert len(said) == 1 and "kept the interpreter lock" in said[0] and "kept_the_lock_a_while" in said[0]
        assert open(trace, encoding="utf-8").read() == ""
    finally:
        w.stop()
