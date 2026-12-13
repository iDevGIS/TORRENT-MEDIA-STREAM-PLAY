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
