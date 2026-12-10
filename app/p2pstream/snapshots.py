"""Where the player's snapshots (Shift+S) go and what they are called.

They go to Pictures/P2P Stream Play (`DIR`, set by app.py; a throwaway profile uses its own Pictures folder),
named after what is playing and where in it: "Sintel 00-12-34.png", "Show S01E02 00-03-05.png".
A second snapshot at the same second gets " (2)", " (3)", ...
"""
from __future__ import annotations

import os
import re

DIR = ""   # set by app.py

_BAD = re.compile(r'[<>:"/\\|?*\x00-\x1f]')
_RESERVED = {"CON", "PRN", "AUX", "NUL", *(f"COM{i}" for i in range(1, 10)), *(f"LPT{i}" for i in range(1, 10))}
TITLE_MAX = 80


def clean_title(title: str) -> str:
    """A title as a Windows file name: no reserved characters or names, no trailing dots or spaces, ≤ 80."""
    t = _BAD.sub(" ", title or "")
    t = re.sub(r"\s+", " ", t).strip()[:TITLE_MAX].rstrip(" .")
    if not t or t.upper() in _RESERVED:
        return "Snapshot"
    return t


def stamp(seconds: float) -> str:
    """00-12-34: the video position (hours always shown, so names sort in playing order)."""
    s = max(0, int(seconds or 0))
    return f"{s // 3600:02d}-{s // 60 % 60:02d}-{s % 60:02d}"


def file_path(title: str, seconds: float, folder: str | None = None) -> str:
    """A new path in `folder` (default `DIR`) for a snapshot of `title` at `seconds`; makes the folder."""
    folder = folder or DIR
    os.makedirs(folder, exist_ok=True)
    base = f"{clean_title(title)} {stamp(seconds)}"
    path, n = os.path.join(folder, base + ".png"), 1
    while os.path.exists(path):
        n += 1
        path = os.path.join(folder, f"{base} ({n}).png")
    return os.path.normpath(path)
