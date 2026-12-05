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
        "enable_lsd": True,        # finds classmates on the same LAN
        "enable_upnp": True,
        "enable_natpmp": True,
        "alert_mask": (lt.alert.category_t.error_notification
                       | lt.alert.category_t.status_notification
                       | lt.alert.category_t.storage_notification),
    }
    settings.update(overrides)
    return lt.session(settings)


def set_local_download_limit(ses: lt.session, bytes_per_sec: int) -> None:
    """Throttle LAN/localhost peers too (they ignore download_rate_limit). Tests only."""
    lid = lt.session.local_peer_class_id
    pc = ses.get_peer_class(lid)
    pc["download_limit"] = bytes_per_sec
    ses.set_peer_class(lid, pc)
