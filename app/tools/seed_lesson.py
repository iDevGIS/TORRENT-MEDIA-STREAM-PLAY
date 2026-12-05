"""
Dev tool: share a file or folder as a "teacher" so the app has something to open.

    python tools/seed_lesson.py path/to/lesson.mp4 [--port 6893] [--limit-kb 800]

Prints a magnet with x.pe=127.0.0.1:<port>, so the app finds this seeder without
trackers or DHT. Only for your own or licensed files.
"""
from __future__ import annotations

import argparse
import os
import sys
import time

import libtorrent as lt

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from p2pstream.engine import make_session  # noqa: E402

OFF = dict(enable_dht=False, enable_lsd=False, enable_upnp=False, enable_natpmp=False)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("path")
    ap.add_argument("--port", type=int, default=6893)
    ap.add_argument("--limit-kb", type=int, default=0, help="upload limit in KB/s (0 = none)")
    args = ap.parse_args()

    src = os.path.abspath(args.path).rstrip("\\/")
    t = lt.create_torrent(lt.list_files(src))
    t.set_creator("P2P Stream Play seed_lesson")
    lt.set_piece_hashes(t, os.path.dirname(src))
    ti = lt.torrent_info(t.generate())
    out = src + ".torrent"
    with open(out, "wb") as f:
        f.write(lt.bencode(t.generate()))

    ses = make_session(args.port, **OFF)
    if args.limit_kb:
        lid = lt.session.local_peer_class_id
        pc = ses.get_peer_class(lid)
        pc["upload_limit"] = args.limit_kb * 1024
        ses.set_peer_class(lid, pc)
    p = lt.add_torrent_params()
    p.ti = ti
    p.save_path = os.path.dirname(src)
    h = ses.add_torrent(p)
    while not h.status().is_seeding:
        time.sleep(0.2)
    magnet = lt.make_magnet_uri(ti) + f"&x.pe=127.0.0.1:{args.port}"
    print("torrent:", out, flush=True)
    print("magnet:", magnet, flush=True)
    try:
        while True:
            s = h.status()
            print(f"\rseeding · peers {s.num_peers} · up {s.upload_payload_rate // 1024} KB/s   ", end="", flush=True)
            time.sleep(1)
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
