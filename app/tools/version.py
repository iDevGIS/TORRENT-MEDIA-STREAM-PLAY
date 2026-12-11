"""One version for Windows, Android, iOS and the web page.

The source is `__version__` in app/p2pstream/__init__.py. The build number comes from it (`p2pstream.build_number`:
1.19.0 -> 11900), so a version always has the same build everywhere and the build only goes up.

    python tools/version.py               # show the version and build
    python tools/version.py --set 1.22.0  # change the version, then write it everywhere
    python tools/version.py --sync        # write the version everywhere
    python tools/version.py --check       # fail if a place is out of step (tests/test_version.py does this too)

Places written:
  app/assets/version_info.txt   the exe's version resource (PyInstaller): FileVersion 1.19.0, filevers (1, 19, 0, 11900)
  mobile/pubspec.yaml           `version: 1.19.0+11900`: Android versionName/versionCode, iOS CFBundleShortVersionString/
                                CFBundleVersion (Flutter takes both from here)
  mobile/lib/version.dart       kAppVersion / kAppBuild for the app itself (About, and the intro it sends the PC)
  link/_/version.js             VERSION / BUILD for the web page (its sheet, and the intro it sends the PC)
The installer gets the version from tools/package.py (/DAppVersion).
"""
from __future__ import annotations

import os
import re
import sys

APP = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROOT = os.path.dirname(APP)
INIT = os.path.join(APP, "p2pstream", "__init__.py")
VERSION_INFO = os.path.join(APP, "assets", "version_info.txt")
PUBSPEC = os.path.join(ROOT, "mobile", "pubspec.yaml")
DART = os.path.join(ROOT, "mobile", "lib", "version.dart")
LINK_JS = os.path.join(ROOT, "link", "_", "version.js")
sys.path.insert(0, APP)


def current() -> str:
    with open(INIT, encoding="utf-8") as f:
        m = re.search(r'^__version__ = "(\d+\.\d+\.\d+)"', f.read(), re.M)
    if not m:
        raise SystemExit("no __version__ in " + INIT)
    return m.group(1)


def build_of(version: str) -> int:
    from p2pstream import build_number
    return build_number(version)


def _read(path: str) -> str:
    with open(path, encoding="utf-8") as f:
        return f.read()


def _version_info(text: str, v: str, b: int) -> str:
    t = tuple(int(x) for x in v.split(".")) + (b,)
    text = re.sub(r"filevers=\([^)]*\)", f"filevers={t}", text)
    text = re.sub(r"prodvers=\([^)]*\)", f"prodvers={t}", text)
    text = re.sub(r"StringStruct\('FileVersion', '[^']*'\)", f"StringStruct('FileVersion', '{v}')", text)
    return re.sub(r"StringStruct\('ProductVersion', '[^']*'\)", f"StringStruct('ProductVersion', '{v}')", text)


def _pubspec(text: str, v: str, b: int) -> str:
    return re.sub(r"^version: .*$", f"version: {v}+{b}", text, count=1, flags=re.M)


def wanted() -> dict[str, str]:
    """path -> the text it should have now (only the places that exist)."""
    v = current()
    b = build_of(v)
    out = {VERSION_INFO: _version_info(_read(VERSION_INFO), v, b)}
    if os.path.exists(PUBSPEC):
        out[PUBSPEC] = _pubspec(_read(PUBSPEC), v, b)
        out[DART] = ("// Written by app/tools/version.py from app/p2pstream/__init__.py: do not edit.\n"
                     f"const String kAppVersion = '{v}';\nconst int kAppBuild = {b};\n")
    if os.path.isdir(os.path.dirname(LINK_JS)):
        out[LINK_JS] = ("// Written by app/tools/version.py (one version for the PC app, the phone app and this page).\n"
                        f"export const VERSION = '{v}';\nexport const BUILD = {b};\n")
    return out


def _have(path: str) -> str | None:
    return _read(path) if os.path.exists(path) else None


def stale() -> list[str]:
    return [p for p, text in wanted().items() if _have(p) != text]


def sync() -> list[str]:
    changed = []
    for p, text in wanted().items():
        if _have(p) != text:
            with open(p, "w", encoding="utf-8", newline="\n") as f:
                f.write(text)
            changed.append(p)
    return changed


def set_version(v: str) -> None:
    if not re.fullmatch(r"\d+\.\d+\.\d+", v):
        raise SystemExit("version must look like 1.20.0")
    build_of(v)  # minor/patch < 100
    old = _read(INIT)
    with open(INIT, "w", encoding="utf-8", newline="\n") as f:
        f.write(re.sub(r'^__version__ = "[^"]*"', f'__version__ = "{v}"', old, count=1, flags=re.M))


def main(argv: list[str]) -> int:
    if argv[:1] == ["--set"] and len(argv) == 2:
        set_version(argv[1])
        argv = ["--sync"]
    v = current()
    if argv == ["--check"]:
        bad = stale()
        for p in bad:
            print("out of step:", os.path.relpath(p, ROOT))
        if bad:
            print("run: python tools/version.py --sync")
        return 1 if bad else 0
    if argv == ["--sync"]:
        for p in sync():
            print("wrote", os.path.relpath(p, ROOT))
    elif argv:
        print(__doc__)
        return 2
    print(f"{v} build {build_of(v)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
