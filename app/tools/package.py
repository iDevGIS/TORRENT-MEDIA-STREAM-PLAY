"""
Package a built app for a release (run after PyInstaller):  python tools/package.py [--dist dist]

Makes, next to the PyInstaller folder:
  TORRENT-MEDIA-STREAM-PLAY-<version>-windows-x64-setup.exe   the installer (installer.iss, Inno Setup 6)
  TORRENT-MEDIA-STREAM-PLAY-<version>-windows-x64.zip         the portable folder
Inno Setup: winget install JRSoftware.InnoSetup  (ISCC.exe on PATH or in its default folders).
"""
from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys

APP = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NAME = "TORRENT-MEDIA-STREAM-PLAY"
sys.path.insert(0, APP)
from p2pstream import __version__  # noqa: E402


def find_iscc() -> str:
    found = shutil.which("ISCC") or shutil.which("iscc")
    if found:
        return found
    for base in (os.environ.get("LOCALAPPDATA", "") + r"\Programs", os.environ.get("ProgramFiles(x86)", ""),
                 os.environ.get("ProgramFiles", "")):
        path = os.path.join(base, "Inno Setup 6", "ISCC.exe")
        if base and os.path.isfile(path):
            return path
    sys.exit("Inno Setup 6 not found: winget install JRSoftware.InnoSetup")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--dist", default="dist", help="the PyInstaller --distpath (dist or dist-next)")
    dist = os.path.join(APP, ap.parse_args().dist)
    folder = os.path.join(dist, NAME)
    exe = os.path.join(folder, NAME + ".exe")
    if not os.path.isfile(exe):
        sys.exit(f"build first: python -m PyInstaller p2pstream.spec --noconfirm  ({exe} is missing)")
    # one version for Windows, Android and iOS: the exe's version resource and the phone app must match __version__
    sys.path.insert(0, os.path.join(APP, "tools"))
    import version
    if version.stale():
        sys.exit("versions out of step: python tools/version.py --sync, then build again")

    iss = os.path.join(APP, "installer.iss")
    with open(iss, "rb") as f:
        if not f.read(3) == b"\xef\xbb\xbf":
            sys.exit("installer.iss must be UTF-8 with a BOM")

    base = f"{NAME}-{__version__}-windows-x64"
    zip_path = os.path.join(dist, base + ".zip")
    if os.path.exists(zip_path):
        os.remove(zip_path)
    shutil.make_archive(zip_path[:-4], "zip", dist, NAME)
    print("zip  ", zip_path, f"{os.path.getsize(zip_path) / 2**20:.0f} MB")

    # installer.iss reads dist\<NAME>\ and writes to dist\: point both at --dist
    subprocess.run([find_iscc(), "/Q", f"/DAppVersion={__version__}", f"/O{dist}",
                    f"/DDistDir={os.path.relpath(dist, APP)}", iss], cwd=APP, check=True)
    setup = os.path.join(dist, base + "-setup.exe")
    print("setup", setup, f"{os.path.getsize(setup) / 2**20:.0f} MB")


if __name__ == "__main__":
    main()
