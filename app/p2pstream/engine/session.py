"""libtorrent session settings for the app (one session per process)."""
from __future__ import annotations

import libtorrent as lt

from .. import __version__

DEFAULT_PORT = 6881
# How the app introduces itself to peers, trackers and web seeds. CLIENT_NAME goes in the handshake (qBittorrent and
# most clients show it); the peer ID starts with -BZ<version>- (BZ = BudToZai, an Azureus-style code no other client
# uses: checked against BEP 20, libtorrent's identify_client and WebTorrent's table), so trackers and clients that only
# read peer IDs tell us apart from plain libtorrent (-LT...-). The other 12 bytes stay random: a fixed whole ID
# would make two copies of the app take each other for themselves and hang up.
CLIENT_NAME = "BudToZai-P2P Stream Play"
CLIENT_CODE = "BZ"


def peer_fingerprint(version: str = __version__) -> str:
    """-BZ1B00- for 1.11.0: four version digits, 0-9 then A-Z (libtorrent reads 'B' as 11)."""
    parts = [int(p) if p.isdigit() else 0 for p in (version.split(".") + ["0", "0", "0"])[:4]]
    major, minor, rev, tag = (max(0, min(35, p)) for p in parts)
    return lt.generate_fingerprint(CLIENT_CODE, major, minor, rev, tag)



def make_session(port: int = DEFAULT_PORT, **overrides) -> lt.session:
    settings = {
        "listen_interfaces": f"0.0.0.0:{port},[::]:{port}",
        "user_agent": f"{CLIENT_NAME}/{__version__} libtorrent/{lt.__version__}",
        "peer_fingerprint": peer_fingerprint(),
        "enable_dht": True,
        "enable_lsd": True,        # finds peers on the same LAN
        "enable_upnp": True,
        "enable_natpmp": True,
        # Web seeds: libtorrent joins requests to one into ranges of up to 16 MB, and an HTTP connection sends
        # them in order, so the tail the player needs first waited behind them (head + tail only at 100 %).
        # 2 MB: head + tail at ~12 % (2 MB/s seed, 24 MB file); 1 MB and less were slower again.
        "urlseed_max_request_bytes": 2 * 1024 * 1024,
        # Ask every tracker, not just the first that answers (libtorrent's default; qBittorrent turns these on
        # too): more peers, and the Peers page's Trackers list shows each one's real state.
        "announce_to_all_tiers": True,
        "announce_to_all_trackers": True,
        # tracker_notification: a reply (how many peers it gave) or warning per announce, for the Trackers list
        "alert_mask": (lt.alert.category_t.error_notification
                       | lt.alert.category_t.status_notification
                       | lt.alert.category_t.storage_notification
                       | lt.alert.category_t.tracker_notification
                       | lt.alert.category_t.port_mapping_notification),   # UPnP / NAT-PMP: reach.py
    }
    settings.update(overrides)
    return lt.session(settings)


_DEFAULTS = lt.default_settings()


def set_upload_off(ses: lt.session, off: bool) -> None:
    """Don't upload to anyone, LAN peers included. upload_rate_limit can't do it (0 means no limit, and LAN
    peers ignore it), so keep every peer choked: no unchoke slots, no "allowed fast" pieces, and the local
    peer class stops skipping the slot count (it does by default, so LAN peers are always unchoked)."""
    ses.apply_settings({
        "unchoke_slots_limit": 0 if off else _DEFAULTS["unchoke_slots_limit"],
        "allowed_fast_set_size": 0 if off else _DEFAULTS["allowed_fast_set_size"],
    })
    lid = lt.session.local_peer_class_id
    pc = ses.get_peer_class(lid)
    pc["ignore_unchoke_slots"] = not off
    ses.set_peer_class(lid, pc)


def upload_is_off(ses: lt.session) -> bool:
    return ses.get_settings()["unchoke_slots_limit"] == 0


def set_local_download_limit(ses: lt.session, bytes_per_sec: int) -> None:
    """Throttle LAN/localhost peers too (they ignore download_rate_limit). Tests only."""
    lid = lt.session.local_peer_class_id
    pc = ses.get_peer_class(lid)
    pc["download_limit"] = bytes_per_sec
    ses.set_peer_class(lid, pc)
