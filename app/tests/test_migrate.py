"""The one-time move from "P2P Edu" to "P2P Stream Play": data, settings, downloads and saved paths."""
import json
import os

import libtorrent as lt
from PySide6.QtCore import QSettings

from p2pstream.migrate import migrate

LID = "a" * 40


def _old_install(root):
    """An install made by the old app: data folder, settings and a downloaded video in Videos/P2P Edu."""
    old_data = root / "AppData" / "P2P Edu" / "P2P Edu"
    old_dl = root / "Videos" / "P2P Edu"
    (old_data / "resume").mkdir(parents=True)
    old_dl.mkdir(parents=True)
    video = old_dl / "talk.mp4"
    video.write_bytes(os.urandom(64 * 1024))

    t = lt.create_torrent(lt.list_files(str(video)))
    lt.set_piece_hashes(t, str(old_dl))
    atp = lt.add_torrent_params()
    atp.ti = lt.torrent_info(t.generate())
    atp.save_path = str(old_dl)
    (old_data / "resume" / f"{LID}.resume").write_bytes(lt.write_resume_data_buf(atp))

    # mixed slashes, as the old app really wrote them
    save_path = str(root / "Videos").replace("\\", "/") + "\\P2P Edu"
    (old_data / "library.json").write_text(json.dumps(
        {"version": 1, "lessons": [{"id": LID, "name": "talk.mp4", "source": "x", "save_path": save_path}]}))
    (old_data / "p2pedu.log").write_text("old log\n")

    old_settings = QSettings(str(root / "old.ini"), QSettings.IniFormat)
    old_settings.setValue("theme", "dark")
    old_settings.setValue("downLimit", 1048576)
    old_settings.sync()
    return old_data, old_dl, old_settings


def test_migrate_moves_everything_and_rewrites_paths(tmp_path):
    old_data, old_dl, old_settings = _old_install(tmp_path)
    new_data = tmp_path / "AppData" / "P2P Stream Play" / "P2P Stream Play"
    new_dl = tmp_path / "Videos" / "P2P Stream Play"
    new_settings = QSettings(str(tmp_path / "new.ini"), QSettings.IniFormat)

    done = migrate(str(old_data), str(new_data), str(old_dl), str(new_dl), old_settings, new_settings)
    assert "settings" in done and "data moved" in done and "downloads moved" in done

    # settings copied, old ones cleared
    assert new_settings.value("theme") == "dark"
    assert int(new_settings.value("downLimit")) == 1048576
    assert old_settings.allKeys() == []
    # data and downloads moved, the empty old folder is gone
    assert not old_data.exists() and not (tmp_path / "AppData" / "P2P Edu").exists()
    assert not old_dl.exists() and (new_dl / "talk.mp4").exists()
    assert (new_data / "p2pstream-before-rename.log").exists()
    # saved paths point at the new downloads folder
    item = json.loads((new_data / "library.json").read_text())["lessons"][0]
    assert os.path.normpath(item["save_path"]) == os.path.normpath(str(new_dl))
    atp = lt.read_resume_data((new_data / "resume" / f"{LID}.resume").read_bytes())
    assert os.path.normpath(atp.save_path) == os.path.normpath(str(new_dl))
    assert atp.ti is not None and atp.ti.num_files() == 1

    # a second start does nothing
    assert migrate(str(old_data), str(new_data), str(old_dl), str(new_dl), old_settings, new_settings) == []


def test_migrate_never_overwrites_and_keeps_custom_downloads(tmp_path):
    old_data, old_dl, old_settings = _old_install(tmp_path)
    custom = tmp_path / "MyVideos"
    old_settings.setValue("downloadDir", str(custom))
    old_settings.sync()
    new_data = tmp_path / "AppData" / "P2P Stream Play" / "P2P Stream Play"
    new_dl = tmp_path / "Videos" / "P2P Stream Play"
    new_settings = QSettings(str(tmp_path / "new.ini"), QSettings.IniFormat)

    migrate(str(old_data), str(new_data), str(old_dl), str(new_dl), old_settings, new_settings)
    assert new_settings.value("downloadDir") == str(custom)   # the user's own choice stays
    assert old_dl.exists() and not new_dl.exists()            # so the old default folder is not touched

    # the new app already has a library: nothing is moved again
    other_old = tmp_path / "other" / "P2P Edu" / "P2P Edu"
    other_old.mkdir(parents=True)
    (other_old / "library.json").write_text('{"version": 1, "lessons": []}')
    assert migrate(str(other_old), str(new_data), str(old_dl), str(new_dl), old_settings, new_settings) == []
    assert (other_old / "library.json").exists()
