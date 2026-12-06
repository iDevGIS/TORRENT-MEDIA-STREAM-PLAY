"""A second start hands its magnet/.torrent to the running app (p2pstream/single.py)."""
import subprocess
import sys
import time

from PySide6.QtCore import QCoreApplication

from p2pstream import single

CLIENT = """
import sys
from PySide6.QtCore import QCoreApplication
from p2pstream import single
app = QCoreApplication([])
sys.exit(0 if single.hand_over(sys.argv[1], sys.argv[2:]) else 3)
"""


def _start(name, *args):
    return subprocess.Popen([sys.executable, "-c", CLIENT, name, *args])


def _wait(app, proc, got, n, timeout=10.0):
    end = time.monotonic() + timeout
    while time.monotonic() < end and (proc.poll() is None or len(got) < n):
        app.processEvents()
        time.sleep(0.02)
    return proc.wait(5)


def test_second_start_hands_over_its_arguments(tmp_path):
    app = QCoreApplication.instance() or QCoreApplication([])
    name = single.server_name(str(tmp_path / "data"))
    assert name != single.server_name(str(tmp_path / "other"))

    # nothing running yet: the start goes ahead on its own
    assert _start(name, "magnet:?xt=x").wait(10) == 3

    listener = single.Listener(name)
    got = []
    listener.received.connect(got.append)
    magnet = "magnet:?xt=urn:btih:" + "a" * 40 + "&dn=Big Buck Bunny"
    assert _wait(app, _start(name, magnet), got, 1) == 0
    assert _wait(app, _start(name), got, 2) == 0          # a plain start: just show the window
    assert got == [[magnet], []]
    listener.server.close()
    # Delete it now: left to the garbage collector, its sockets got events in later Qt tests and crashed them.
    import shiboken6
    shiboken6.delete(listener)
    app.processEvents()
