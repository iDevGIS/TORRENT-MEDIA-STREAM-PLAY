"""
Local end-to-end test (no internet): teacher seeds a fake 'lesson.mp4',
student joins by magnet only, and Range requests on the stream must return
exactly the right bytes while the download is still in progress.

Run:  python test_stream.py
"""
import os
import shutil
import tempfile
import time
import urllib.request

import libtorrent as lt
import p2p_core as core

OFF = dict(enable_dht=False, enable_lsd=False, enable_upnp=False, enable_natpmp=False)


def fetch(url, start, end):
    req = urllib.request.Request(url, headers={"Range": f"bytes={start}-{end}"})
    with urllib.request.urlopen(req, timeout=60) as r:
        assert r.status == 206, r.status
        return r.read()


def main():
    tmp = tempfile.mkdtemp(prefix="p2pedu-")
    teacher_dir, student_dir = os.path.join(tmp, "teacher"), os.path.join(tmp, "student")
    os.makedirs(teacher_dir)
    src = os.path.join(teacher_dir, "lesson.mp4")
    data = os.urandom(40 * 1024 * 1024 + 12345)   # odd size -> partial last piece
    with open(src, "wb") as f:
        f.write(data)

    try:
        tpath, magnet, ti = core.create_torrent(src, trackers=[])
        print(f"[1] torrent created: {ti.num_pieces()} pieces x {ti.piece_length()//1024} KB")

        teacher = core.make_session(6891, **OFF)
        th = core.seed(teacher, ti, teacher_dir)
        t0 = time.time()
        while not th.status().is_seeding:
            assert time.time() - t0 < 60, "teacher never reached seeding"
            time.sleep(0.2)
        print("[2] teacher seeding")

        # throttle student so we really test streaming before completion
        student = core.make_session(6892, **OFF)
        # localhost peers are exempt from normal limits -> throttle the local peer class
        lid = lt.session.local_peer_class_id
        pc = student.get_peer_class(lid)
        pc["download_limit"] = 2 * 1024 * 1024
        student.set_peer_class(lid, pc)
        sh = core.add_source(student, magnet, student_dir)
        sh.connect_peer(("127.0.0.1", 6891))
        st = core.Streamer(sh, student_dir)
        t0 = time.time()
        while not st.has_metadata():
            assert time.time() - t0 < 30, "no metadata from peer"
            time.sleep(0.1)
        st.setup()
        url = core.Streamer.serve(st) + "/video"
        print(f"[3] metadata via magnet OK, streaming {st.name} at {url}")

        t0 = time.time()
        while not st.head_ready():
            time.sleep(0.1)
        print(f"[4] head+tail buffered in {time.time()-t0:.1f}s  (progress {sh.status().progress*100:.0f}%)")

        checks = [(0, 65535), (len(data) - 50000, len(data) - 1),       # head / tail
                  (25_000_000, 25_300_000), (10_000_000, 10_000_999)]  # seek forward/back
        for a, b in checks:
            p = sh.status().progress * 100
            got = fetch(url, a, b)
            assert got == data[a:b + 1], f"MISMATCH at {a}-{b}"
            print(f"    range {a:>10}-{b:<10} OK  (downloaded {p:4.0f}% when requested)")

        # suffix range
        req = urllib.request.Request(url, headers={"Range": "bytes=-1000"})
        assert urllib.request.urlopen(req).read() == data[-1000:]
        print("    suffix range OK")

        st.stop()
        print("\nALL TESTS PASSED ✅")
    finally:
        time.sleep(0.5)
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    main()
