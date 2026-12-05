"""One-time move from the project's first name ("P2P Edu") to "P2P Stream Play".

On the first start after the rename, this moves:
- the data folder (library.json, resume/*.resume, the log) to the new AppData folder;
- the settings (the registry on Windows) to the new organisation/application key;
- the default downloads folder (Videos/P2P Edu -> Videos/P2P Stream Play), if the user never chose
  another one, and rewrites the save paths inside library.json and every resume file to match.

It never overwrites: if the new data folder already holds a library, nothing is moved.
If a folder cannot be renamed (another copy of the app still has files open), the data folder is
copied instead, and the downloads stay where they are (their saved paths stay valid).
No Qt here except QSettings, so tests can drive it with plain folders and .ini files.
"""
from __future__ import annotations

import json
import logging
import os
import shutil

import libtorrent as lt

OLD_NAME = "P2P Edu"
log = logging.getLogger("p2pstream")


def _same(a: str, b: str) -> bool:
    return os.path.normcase(os.path.normpath(a)) == os.path.normcase(os.path.normpath(b))


def _moved(path: str, old_root: str, new_root: str) -> str | None:
    """`path` rebased from old_root to new_root, or None when it is not inside old_root."""
    p = os.path.normpath(path)
    root = os.path.normpath(old_root)
    if _same(p, root):
        return os.path.normpath(new_root)
    prefix = os.path.normcase(root) + os.sep
    if os.path.normcase(p).startswith(prefix):
        return os.path.join(os.path.normpath(new_root), p[len(root) + 1:])
    return None


def _rewrite_paths(data_dir: str, old_dl: str, new_dl: str) -> int:
    """Point library.json and the resume files at the moved downloads folder. Returns entries changed."""
    changed = 0
    index = os.path.join(data_dir, "library.json")
    if os.path.exists(index):
        with open(index, encoding="utf-8") as f:
            data = json.load(f)
        for item in data.get("lessons", []):
            new = _moved(item.get("save_path") or "", old_dl, new_dl) if item.get("save_path") else None
            if new:
                item["save_path"] = new
                changed += 1
        tmp = index + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=1)
        os.replace(tmp, index)
    resume_dir = os.path.join(data_dir, "resume")
    if os.path.isdir(resume_dir):
        for name in os.listdir(resume_dir):
            if not name.endswith(".resume"):
                continue
            path = os.path.join(resume_dir, name)
            try:
                with open(path, "rb") as f:
                    atp = lt.read_resume_data(f.read())
                new = _moved(atp.save_path, old_dl, new_dl)
                if new:
                    atp.save_path = new
                    with open(path + ".tmp", "wb") as f:
                        f.write(lt.write_resume_data_buf(atp))
                    os.replace(path + ".tmp", path)
            except Exception as e:   # a broken resume file only costs a re-check later
                log.warning("migrate: could not update %s: %s", name, e)
    return changed


def migrate(old_data: str, new_data: str, old_dl: str, new_dl: str, old_settings, new_settings) -> list[str]:
    """Move everything from the old name to the new one. Returns a list of what was done (for the log)."""
    done: list[str] = []
    if not os.path.isdir(old_data):
        return done
    if os.path.exists(os.path.join(new_data, "library.json")):
        return done   # already migrated, or the new app has been used: never overwrite

    # 1. settings
    custom_dl = None
    if old_settings.allKeys() and not new_settings.allKeys():
        for key in old_settings.allKeys():
            new_settings.setValue(key, old_settings.value(key))
        custom_dl = str(old_settings.value("downloadDir", "") or "") or None
        if custom_dl and _same(custom_dl, old_dl):
            new_settings.setValue("downloadDir", new_dl)
            custom_dl = None
        new_settings.sync()
        old_settings.clear()
        old_settings.sync()
        done.append("settings")

    # 2. data folder (library, resume data, log)
    os.makedirs(os.path.dirname(new_data), exist_ok=True)
    if os.path.isdir(new_data) and not os.listdir(new_data):
        os.rmdir(new_data)
    try:
        if os.path.exists(new_data):
            shutil.copytree(old_data, new_data, dirs_exist_ok=True)
            done.append("data copied (new folder was not empty)")
        else:
            os.rename(old_data, new_data)
            done.append("data moved")
    except OSError:
        shutil.copytree(old_data, new_data, dirs_exist_ok=True)
        done.append("data copied (old folder is in use)")
    old_log = os.path.join(new_data, "p2pedu.log")
    if os.path.exists(old_log):
        try:
            os.replace(old_log, os.path.join(new_data, "p2pstream-before-rename.log"))
        except OSError:
            pass

    # 3. downloads folder, only when it is the old default
    if custom_dl is None and os.path.isdir(old_dl) and not os.path.exists(new_dl):
        try:
            os.rename(old_dl, new_dl)
            done.append("downloads moved")
            n = _rewrite_paths(new_data, old_dl, new_dl)
            done.append(f"{n} saved path(s) updated")
        except OSError as e:
            done.append(f"downloads left in place ({e.strerror})")

    # 4. tidy up the empty old organisation folder (%APPDATA%/P2P Edu)
    parent = os.path.dirname(old_data)
    if os.path.basename(parent) == OLD_NAME and os.path.isdir(parent) and not os.listdir(parent):
        os.rmdir(parent)
    return done
