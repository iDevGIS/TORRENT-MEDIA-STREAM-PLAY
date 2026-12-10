# PyInstaller spec: python -m PyInstaller p2pstream.spec --noconfirm   (or tools/build_exe.py)
# Output: dist/TORRENT-MEDIA-STREAM-PLAY/TORRENT-MEDIA-STREAM-PLAY.exe  (one folder; copy the whole folder)
import os
import sys

from PyInstaller.utils.hooks import collect_dynamic_libs, collect_submodules

APP = os.path.abspath(SPECPATH)
is_win = sys.platform == "win32"

# TMSP Deck's relay key (deck/relay.py): the repository is public, so it lives in ~/.tmsp/relay_key and is written into
# the gitignored deck/relay_key.py for the build. Without it the build still works, but phones can't reach this PC
# from outside the home ("nokey").
_key_src = os.path.expanduser(os.path.join("~", ".tmsp", "relay_key"))
_key_py = os.path.join(APP, "p2pstream", "deck", "relay_key.py")
if os.path.isfile(_key_src):
    with open(_key_src, encoding="ascii") as f:
        _key = f.read().strip()
    with open(_key_py, "w", encoding="ascii", newline="\n") as f:
        f.write('"""The relay key (deck/relay.py). Gitignored: written from ~/.tmsp/relay_key, never committed."""\nKEY = "%s"\n' % _key)
else:
    print("WARNING: no ~/.tmsp/relay_key: this build can't be reached from outside the home")

datas = [
    (os.path.join(APP, "p2pstream", "qml"), os.path.join("p2pstream", "qml")),
    (os.path.join(APP, "p2pstream", "i18n", "*.qm"), os.path.join("p2pstream", "i18n")),
    (os.path.join(APP, "vendor", "shaders"), os.path.join("vendor", "shaders")),
    # the Peers page's World view: IP -> country table and the world's shapes (tools/make_geo.py)
    (os.path.join(APP, "p2pstream", "geo", "ip_country.bin"), os.path.join("p2pstream", "geo")),
    (os.path.join(APP, "p2pstream", "geo", "world.json"), os.path.join("p2pstream", "geo")),
    # "What's new" after an update reads the changelog (updater.notes_since)
    (os.path.join(os.path.dirname(APP), "CHANGELOG.md"), "p2pstream"),
]
binaries = collect_dynamic_libs("libtorrent")
mpv_lib = "libmpv-2.dll" if is_win else "libmpv.2.dylib"
binaries.append((os.path.join(APP, "vendor", "mpv", mpv_lib), os.path.join("vendor", "mpv")))

a = Analysis(
    [os.path.join(APP, "tools", "launch.py")],
    pathex=[APP],
    binaries=binaries,
    datas=datas,
    # cast/: pyatv and pychromecast import their protocol modules by name
    hiddenimports=["p2pstream.mpvitem", "websockets.asyncio.server", "websockets.asyncio.client", "p2pstream.deck.relay_key", "segno", "PySide6.QtSvg", "PySide6.QtQuickControls2", "PySide6.QtOpenGL"]
    + collect_submodules("pyatv") + collect_submodules("pychromecast")
    # deck/p2p.py: aiortc is imported inside a function (only when a phone goes P2P); PyAV, pylibsrtp and
    # google-crc32c come with it
    + collect_submodules("aiortc") + collect_submodules("aioice") + ["pylibsrtp", "google_crc32c", "av"]
    # smtc.py: the Windows media controls (WinRT)
    + (["winrt.runtime", "winrt.system", "winrt.windows.foundation", "winrt.windows.media",
        "winrt.windows.media.playback", "winrt.windows.storage.streams"] if is_win else []),
    excludes=["tkinter", "PySide6.QtWebEngineCore", "PySide6.QtWebEngineQuick", "PySide6.Qt3DCore",
              "PySide6.QtCharts", "PySide6.QtDataVisualization", "PySide6.QtMultimedia", "PySide6.QtPdf",
              "PySide6.QtQuick3D", "pytest", "numpy", "PIL", "winrt.windows.media.control"],
    noarchive=False,
)

# PySide6's hooks collect every QML module and Qt library. Keep only what the app uses:
# QtQuick (+Controls Basic, Layouts, Shapes, Effects, Dialogs, Window), QtQml, Svg, OpenGL.
DROP = (
    "webengine", "qt6pdf", "qt3d", "quick3d", "qt6charts", "qtcharts", "datavis", "qt6graphs", "qtgraphs",
    "multimedia", "qt6location", "qtlocation", "positioning", "qt6sensors", "qtsensors", "virtualkeyboard",
    "qt6scxml", "qtscxml", "statemachine", "remoteobjects", "qt6texttospeech", "texttospeech",
    "qt6spatialaudio", "qt6httpserver", "qt6websockets", "qtwebsockets", "qt6webchannel", "qtwebchannel",
    "qt6webview", "qtwebview", "qt6bluetooth", "qt6nfc", "qt6serial", "qt6designer", "qt6help", "qt6uitools",
    "qt6test", "qt6sql", "qt6quicktest", "opengl32sw", "qt6quicktimeline", "qtquicktimeline",
    "qt6lottie", "qtlottie", "qt6shadertools",
    os.sep + "numpy", "numpy.libs", os.sep + "pil" + os.sep,
    # Controls styles we don't use (the app forces "Basic")
    os.path.join("controls", "material"), os.path.join("controls", "universal"),
    os.path.join("controls", "fusion"), os.path.join("controls", "imagine"),
    os.path.join("controls", "fluentwinui3"), os.path.join("controls", "windows"),
    os.path.join("controls", "ios"), os.path.join("controls", "macos"),
)


def keep(entry):
    dest = entry[0].lower()
    path = (entry[1] or "").lower()
    return not any(d in dest or d in path for d in DROP)


a.binaries = [b for b in a.binaries if keep(b)]
a.datas = [d for d in a.datas if keep(d)]

pyz = PYZ(a.pure)
exe = EXE(
    pyz,
    a.scripts,
    [],
    exclude_binaries=True,
    name="TORRENT-MEDIA-STREAM-PLAY",
    console=False,
    icon=os.path.join(APP, "assets", "p2pstream.ico") if is_win else os.path.join(APP, "assets", "p2pstream.png"),
    version=os.path.join(APP, "assets", "version_info.txt") if is_win else None,
)
coll = COLLECT(exe, a.binaries, a.datas, name="TORRENT-MEDIA-STREAM-PLAY")
