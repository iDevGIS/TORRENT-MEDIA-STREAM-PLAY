"""libtorrent session settings for the app (one session per process)."""
from __future__ import annotations

import libtorrent as lt

from .. import __version__

DEFAULT_PORT = 6881


def make_session(port: int = DEFAULT_PORT, **overrides) -> lt.session:
    settings = {
        "listen_interfaces": f"0.0.0.0:{port},[::]:{port}",
        "user_agent": f"P2P Stream Play/{__version__} libtorrent/{lt.__version__}",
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
                       | lt.alert.category_t.tracker_notification),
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
