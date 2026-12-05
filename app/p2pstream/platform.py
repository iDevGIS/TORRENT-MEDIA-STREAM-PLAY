"""Paths and OS bits: where libmpv, data and downloads live."""
from __future__ import annotations

import os
import sys

PKG_DIR = os.path.dirname(os.path.abspath(__file__))
APP_DIR = os.path.dirname(PKG_DIR)


def resource_dir() -> str:
    """Folder that holds the package files (PyInstaller unpacks to sys._MEIPASS)."""
    return getattr(sys, "_MEIPASS", APP_DIR)


def prepare_libmpv() -> None:
    """Put the bundled libmpv where python-mpv's loader looks (must run before `import mpv`)."""
    candidates = [
        os.path.join(resource_dir(), "vendor", "mpv"),
        os.path.join(APP_DIR, "vendor", "mpv"),
    ]
    for d in candidates:
        if os.path.isdir(d):
            os.environ["PATH"] = d + os.pathsep + os.environ.get("PATH", "")
            if sys.platform == "darwin":
                os.environ["DYLD_FALLBACK_LIBRARY_PATH"] = d + os.pathsep + os.environ.get(
                    "DYLD_FALLBACK_LIBRARY_PATH", "")
            if hasattr(os, "add_dll_directory"):
                try:
                    os.add_dll_directory(d)
                except OSError:
                    pass
            break


def shader_dir() -> str:
    """GLSL upscaler shaders (optional; see vendor/shaders/README.md)."""
    for d in (os.path.join(resource_dir(), "vendor", "shaders"), os.path.join(APP_DIR, "vendor", "shaders")):
        if os.path.isdir(d):
            return d
    return os.path.join(APP_DIR, "vendor", "shaders")
