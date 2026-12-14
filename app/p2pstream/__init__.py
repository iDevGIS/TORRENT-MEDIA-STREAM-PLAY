"""P2P Stream Play: watch videos while they download over BitTorrent, then keep sharing them."""
__version__ = "1.33.19"


def build_number(version: str = __version__) -> int:
    """One build number for every platform, made from the version: 1.19.0 -> 11900 (major*10000 + minor*100 + patch).
    Windows (exe resource), Android (versionCode) and iOS (CFBundleVersion) all carry it; tools/version.py writes it."""
    major, minor, patch = (int(x) for x in version.split("."))
    if not (0 <= minor < 100 and 0 <= patch < 100):
        raise ValueError("minor and patch must stay under 100")
    return major * 10000 + minor * 100 + patch


BUILD = build_number()
# APP_NAME / ORG_NAME also name the data, settings and downloads folders. Changing them needs a
# migration like migrate.py (which moved everything over from the first name, "P2P Edu").
APP_NAME = "P2P Stream Play"
ORG_NAME = "P2P Stream Play"
DISPLAY_NAME = "TORRENT-MEDIA-STREAM-PLAY"   # what the user sees
TAGLINE = "P2P Media Stream"
