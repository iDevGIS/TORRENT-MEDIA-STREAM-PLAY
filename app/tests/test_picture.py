"""
Picture quality on the real render path (needs a display and a GPU; skipped without ffmpeg).
Checks that "sharp" and "smooth motion" actually reach mpv, and that standard restores defaults.
"""
from __future__ import annotations

import os
import shutil
import subprocess
import time

import pytest

FFMPEG = shutil.which("ffmpeg")
pytestmark = pytest.mark.skipif(FFMPEG is None, reason="ffmpeg is needed to make a test video")


def test_upscale_and_smooth_motion(tmp_path):
    from PySide6.QtCore import QUrl
    from PySide6.QtGui import QGuiApplication
    from PySide6.QtQuick import QQuickView, QQuickWindow, QSGRendererInterface

    QQuickWindow.setGraphicsApi(QSGRendererInterface.GraphicsApi.OpenGL)
    app = QGuiApplication.instance() or QGuiApplication([])
    from p2pstream import mpvitem  # noqa: F401  (registers MpvVideo)

    video = tmp_path / "v.mp4"
    subprocess.run([FFMPEG, "-v", "error", "-y", "-f", "lavfi", "-i", "testsrc2=size=640x360:rate=30:duration=20",
                    "-c:v", "libx264", "-preset", "veryfast", "-pix_fmt", "yuv420p", str(video)], check=True)
    qml = tmp_path / "t.qml"
    qml.write_text("import QtQuick\nimport P2PStream.Video\nMpvVideo { width: 960; height: 540 }\n")

    view = QQuickView()
    view.setSource(QUrl.fromLocalFile(str(qml)))
    view.resize(960, 540)
    view.show()
    item = view.rootObject()
    p = item._player
    default_scale = p["scale"]
    try:
        item.setProperty("upscale", "sharp")
        item.setProperty("smoothMotion", True)
        item.setProperty("source", str(video))

        end = time.time() + 20
        while time.time() < end and not p.display_sync_active:
            app.processEvents()
            time.sleep(0.02)
        assert p["scale"] == "ewa_lanczossharp"
        assert p.interpolation is True
        assert p.display_sync_active, "smooth motion needs display sync (frameSwapped -> report_swap)"
        info = item.pictureInfo()
        assert info["videoH"] == 360 and info["hz"] > 1

        # the app ships the FSR, NIS and FSRCNNX shaders (vendor/shaders), and each one reaches mpv
        assert set(mpvitem.SHADERS) <= set(mpvitem.upscalers_available())
        for mode, name in mpvitem.SHADERS.items():
            item.setProperty("upscale", mode)
            assert item.property("upscale") == mode
            assert [os.path.basename(f) for f in p["glsl-shaders"]] == [name]
            assert p["scale"] == "ewa_lanczossharp"     # mpv still scales what the shader leaves (chroma, the rest)
        item.setProperty("upscale", "standard")
        item.setProperty("smoothMotion", False)
        assert p["scale"] == default_scale
        assert p["glsl-shaders"] == []
        assert p["video-sync"] == "audio"
    finally:
        item.shutdown()
        view.close()
        # Delete the view now: a closed view left alive gets screen/frame events from later tests that run
        # the event loop (test_updater), and its dead mpv item crashes the whole run.
        import shiboken6
        shiboken6.delete(view)
        app.processEvents()
