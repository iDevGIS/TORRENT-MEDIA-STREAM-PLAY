"""Entry point: python -m p2pstream  [magnet-or-.torrent]"""
from __future__ import annotations

import logging
import os
import sys
import threading
import time

from .platform import prepare_libmpv, resource_dir

prepare_libmpv()

from PySide6.QtCore import QCoreApplication, QSettings, QStandardPaths, QTranslator, QUrl  # noqa: E402
from PySide6.QtQml import QQmlApplicationEngine  # noqa: E402
from PySide6.QtQuick import QQuickWindow, QSGRendererInterface  # noqa: E402
from PySide6.QtQuickControls2 import QQuickStyle  # noqa: E402
from PySide6.QtWidgets import QApplication  # noqa: E402

from . import APP_NAME, DISPLAY_NAME, ORG_NAME, TAGLINE, __version__, crossfade, geo, snapshots  # noqa: E402
from .backend import Backend  # noqa: E402
from .aibridge import AiBridge  # noqa: E402
from .caster import Caster  # noqa: E402
from .deckbridge import DeckBridge  # noqa: E402
from .smtc import MediaControls  # noqa: E402
from .engine import Library, make_session  # noqa: E402
from .migrate import OLD_NAME, migrate  # noqa: E402
from .tray import Tray, logo_icon  # noqa: E402
from .updater import Updater, run_setup, installed_dir  # noqa: E402
from . import filmstrip, single  # noqa: E402
from . import mpvitem  # noqa: E402,F401  (registers the MpvVideo QML type)

PKG = os.path.join(resource_dir(), "p2pstream") if hasattr(sys, "_MEIPASS") else os.path.dirname(__file__)


def _start_log(path: str) -> None:
    """Qt/QML warnings and uncaught Python errors go to a log file (a windowed exe has no console)."""
    import logging
    import traceback

    from PySide6.QtCore import QtMsgType, qInstallMessageHandler

    try:
        if os.path.getsize(path) > 2_000_000:
            os.replace(path, path + ".old")
    except OSError:
        pass
    logging.basicConfig(filename=path, level=logging.INFO, encoding="utf-8",
                        format="%(asctime)s %(levelname)s %(message)s")
    log = logging.getLogger("p2pstream")
    log.info("start %s %s (frozen=%s)", DISPLAY_NAME, __version__, getattr(sys, "frozen", False))
    levels = {QtMsgType.QtDebugMsg: logging.DEBUG, QtMsgType.QtInfoMsg: logging.INFO,
              QtMsgType.QtWarningMsg: logging.WARNING, QtMsgType.QtCriticalMsg: logging.ERROR,
              QtMsgType.QtFatalMsg: logging.CRITICAL}

    def qt_handler(mode, ctx, msg):
        log.log(levels.get(mode, logging.INFO), "qt: %s (%s:%s)", msg, ctx.file, ctx.line)
        if sys.stderr is not None:
            print(msg, file=sys.stderr)

    qInstallMessageHandler(qt_handler)

    def excepthook(t, v, tb):
        log.error("uncaught: %s", "".join(traceback.format_exception(t, v, tb)))
        if sys.stderr is not None:
            traceback.print_exception(t, v, tb)

    sys.excepthook = excepthook


def _migrate_old_name(data_dir: str, videos: str, settings: QSettings) -> list[str]:
    """First start after the rename: move data, settings and downloads from "P2P Edu" (see migrate.py)."""
    QCoreApplication.setOrganizationName(OLD_NAME)
    QCoreApplication.setApplicationName(OLD_NAME)
    old_data = QStandardPaths.writableLocation(QStandardPaths.AppDataLocation)
    QCoreApplication.setOrganizationName(ORG_NAME)
    QCoreApplication.setApplicationName(APP_NAME)
    try:
        return migrate(old_data, data_dir, os.path.join(videos, OLD_NAME), os.path.join(videos, APP_NAME),
                       QSettings(OLD_NAME, OLD_NAME), settings)
    except Exception as e:   # never block the start: the old data stays where it was
        return [f"failed: {e!r}"]


def _print_window(window):
    """Dev screenshots: the window's own picture as a QImage, from Windows (PrintWindow with full content, so the
    video is in it), or None. Nothing else on the screen can get into it."""
    if sys.platform != "win32":
        return None
    try:
        import ctypes
        from ctypes import wintypes
        from PySide6.QtGui import QImage
        user32, gdi32 = ctypes.windll.user32, ctypes.windll.gdi32
        for fn, res, args in ((user32.GetDC, wintypes.HDC, [wintypes.HWND]),
                              (gdi32.CreateCompatibleDC, wintypes.HDC, [wintypes.HDC]),
                              (gdi32.CreateCompatibleBitmap, wintypes.HBITMAP, [wintypes.HDC, ctypes.c_int, ctypes.c_int]),
                              (gdi32.SelectObject, wintypes.HGDIOBJ, [wintypes.HDC, wintypes.HGDIOBJ]),
                              (user32.PrintWindow, wintypes.BOOL, [wintypes.HWND, wintypes.HDC, wintypes.UINT]),
                              (gdi32.GetDIBits, ctypes.c_int, [wintypes.HDC, wintypes.HBITMAP, wintypes.UINT, wintypes.UINT,
                                                               ctypes.c_void_p, ctypes.c_void_p, wintypes.UINT]),
                              (gdi32.DeleteObject, wintypes.BOOL, [wintypes.HGDIOBJ]),
                              (gdi32.DeleteDC, wintypes.BOOL, [wintypes.HDC]),
                              (user32.ReleaseDC, ctypes.c_int, [wintypes.HWND, wintypes.HDC])):
            fn.restype, fn.argtypes = res, args
        hwnd = int(window.winId())
        rect = wintypes.RECT()
        user32.GetClientRect(hwnd, ctypes.byref(rect))
        w, h = rect.right, rect.bottom
        if w <= 0 or h <= 0:
            return None
        dc = user32.GetDC(hwnd)
        mem = gdi32.CreateCompatibleDC(dc)
        bmp = gdi32.CreateCompatibleBitmap(dc, w, h)
        old = gdi32.SelectObject(mem, bmp)
        try:
            if not user32.PrintWindow(hwnd, mem, 1 | 2):      # PW_CLIENTONLY | PW_RENDERFULLCONTENT
                return None
            gdi32.SelectObject(mem, old)
            head = (ctypes.c_uint32 * 10)()                   # BITMAPINFOHEADER: 40 bytes, 32-bit, top-down
            ctypes.memmove(head, ctypes.pointer((ctypes.c_int32 * 10)(40, w, -h, 1 | (32 << 16), 0, 0, 0, 0, 0, 0)), 40)
            buf = ctypes.create_string_buffer(w * h * 4)
            if gdi32.GetDIBits(mem, bmp, 0, h, buf, head, 0) != h:
                return None
            return QImage(buf.raw, w, h, w * 4, QImage.Format.Format_RGB32).copy()
        finally:
            gdi32.DeleteObject(bmp)
            gdi32.DeleteDC(mem)
            user32.ReleaseDC(hwnd, dc)
    except Exception:
        logging.getLogger("p2pstream").exception("screenshot: PrintWindow")
        return None


def main(argv: list[str] | None = None) -> int:
    argv = sys.argv if argv is None else argv
    # libmpv draws through OpenGL; Qt 6 on Windows defaults to Direct3D.
    QQuickWindow.setGraphicsApi(QSGRendererInterface.GraphicsApi.OpenGL)
    QQuickStyle.setStyle("Basic")
    QCoreApplication.setOrganizationName(ORG_NAME)
    QCoreApplication.setApplicationName(APP_NAME)
    QCoreApplication.setApplicationVersion(__version__)

    app = QApplication(argv)
    app.setWindowIcon(logo_icon())
    app.setQuitOnLastWindowClosed(False)   # the tray keeps sharing

    # P2PSTREAM_PROFILE=<dir> runs with a throwaway profile (tests, screenshots).
    profile = os.environ.get("P2PSTREAM_PROFILE")
    # Already running (with this profile)? Hand it the magnet/.torrent, or just ask it to show its window.
    instance = single.server_name(os.path.join(profile, "data") if profile else
                                  QStandardPaths.writableLocation(QStandardPaths.AppDataLocation))
    if single.hand_over(instance, [a for a in argv[1:] if a.startswith("magnet:") or a.lower().endswith(".torrent")]):
        return 0
    migrated: list[str] = []
    if profile:
        data_dir = os.path.join(profile, "data")
        settings = QSettings(os.path.join(profile, "settings.ini"), QSettings.IniFormat)
        download_dir = str(settings.value("downloadDir", "")) or os.path.join(profile, "Videos")
    else:
        data_dir = QStandardPaths.writableLocation(QStandardPaths.AppDataLocation)
        videos = QStandardPaths.writableLocation(QStandardPaths.MoviesLocation) or os.path.expanduser("~")
        settings = QSettings()
        migrated = _migrate_old_name(data_dir, videos, settings)
        download_dir = str(settings.value("downloadDir", "")) or os.path.join(videos, APP_NAME)
    os.makedirs(data_dir, exist_ok=True)
    _start_log(os.path.join(data_dir, "p2pstream.log"))
    # compiled shaders (GPU-specific, safe to delete): the local cache folder, not the roaming data one
    mpvitem.SHADER_CACHE = (os.path.join(profile, "cache", "shaders") if profile else
                            os.path.join(QStandardPaths.writableLocation(QStandardPaths.CacheLocation), "shaders"))
    try:
        os.makedirs(mpvitem.SHADER_CACHE, exist_ok=True)
    except OSError:
        mpvitem.SHADER_CACHE = ""
    # Shift+S snapshots: Pictures/P2P Stream Play (a profile keeps its own)
    snapshots.DIR = (os.path.join(profile, "Pictures") if profile else
                     os.path.join(QStandardPaths.writableLocation(QStandardPaths.PicturesLocation)
                                  or os.path.expanduser("~"), APP_NAME))
    if not profile and migrated:
        logging.getLogger("p2pstream").info("migrated from %s: %s", OLD_NAME, "; ".join(migrated))

    port = int(os.environ.get("P2PSTREAM_PORT", "6881"))
    library = Library(make_session(port), data_dir, download_dir)
    library.load()

    engine = QQmlApplicationEngine()
    film_strips = filmstrip.StripProvider(library)     # pictures along the player's seek bar
    engine.addImageProvider(filmstrip.NAME, film_strips)
    translator = QTranslator()

    def set_language(code: str):
        app.removeTranslator(translator)
        # English is the source language; its .qm only adds plural forms.
        if translator.load(os.path.join(PKG, "i18n", f"p2pstream_{code}.qm")):
            app.installTranslator(translator)
        engine.retranslate()

    backend = Backend(library, settings, set_language)
    geo.warm()                          # the World view's IP table, loaded off the GUI thread
    set_language(backend.lang)

    caster = Caster(library, settings)
    updater = Updater(settings, data_dir)
    engine.rootContext().setContextProperty("updater", updater)
    engine.rootContext().setContextProperty("backend", backend)
    engine.rootContext().setContextProperty("caster", caster)
    deck = DeckBridge(library, data_dir)      # TMSP Deck: phones watch from this PC (listens only once one pairs)
    engine.rootContext().setContextProperty("deck", deck)
    backend.use_playlists(deck.lists)         # this PC's playlists live in the store the phones' are in
    ai = AiBridge(library, backend, settings, data_dir)   # AI control: an MCP server on 127.0.0.1, off until asked for
    engine.rootContext().setContextProperty("ai", ai)
    media_controls = MediaControls()
    engine.rootContext().setContextProperty("mediaControls", media_controls)
    engine.rootContext().setContextProperty("appName", DISPLAY_NAME)
    engine.rootContext().setContextProperty("appTagline", TAGLINE)
    engine.addImportPath(os.path.join(PKG, "qml"))
    engine.load(QUrl.fromLocalFile(os.path.join(PKG, "qml", "Main.qml")))
    if not engine.rootObjects():
        return 1
    window = engine.rootObjects()[0]

    def show_window():
        window.show()
        window.raise_()
        window.requestActivate()

    tray = Tray(backend, show_window, window) if Tray.available() else None
    window.setProperty("trayAvailable", tray is not None)
    if tray is not None:
        window.hiddenToTray.connect(tray.window_hidden)
    backend.showWindowRequested.connect(show_window)
    if tray is not None:
        updater.found.connect(tray.update_found)
    # "Restart to update": quit like Quit does, then start Setup once this process lets go of its files
    pending_setup = {"path": ""}

    def install_update(path: str):
        pending_setup["path"] = path
        backend.requestQuit()

    updater.installRequested.connect(install_update)

    def from_another_start(args: list):
        for arg in args:
            if arg.startswith("magnet:") or arg.lower().endswith(".torrent"):
                backend.openSource(arg)
                break
        show_window()

    listener = single.Listener(instance)
    listener.received.connect(from_another_start)
    single.hold_mutex()

    quitting = {"done": False}

    def really_quit():
        if quitting["done"]:
            return
        quitting["done"] = True
        window.saveAndStop()                    # QML: save watch position, stop the player (and the TV)
        # Off the screen now: what follows (phones, the live room, mpv, the torrents' resume data) can take seconds,
        # and the player's own windows (HDR mode's picture, the layer over it) stayed up, frozen, all that time.
        for w in app.topLevelWindows():
            w.hide()
        app.processEvents()
        caster.stop()
        ai.stop()
        deck.stop()
        crossfade.stop_all()
        media_controls.close()
        for item in window.findChildren(mpvitem.MpvVideo):
            item.shutdown()
        mpvitem.wait_released()
        library.shutdown()
        if tray is not None:
            tray.icon.hide()
        app.quit()

    backend.quitRequested.connect(really_quit)
    app.aboutToQuit.connect(really_quit)

    if not os.environ.get("P2PSTREAM_SCREENSHOT"):
        updater.start()     # checks GitHub soon after start and once a day, unless turned off
    elif os.environ.get("P2PSTREAM_UPDATE_URL"):
        updater.check()     # dev aid: a screenshot with "a new version is available" (fake release)
    if os.environ.get("P2PSTREAM_DEV_UPDATE") and os.environ.get("P2PSTREAM_UPDATE_URL"):
        # dev aid (end-to-end update test against a fake release): check now, then press Update and Restart
        def dev_update():
            if updater.state == "available":
                updater.download()
            elif updater.state == "ready":
                os.environ.pop("P2PSTREAM_DEV_UPDATE", None)   # Setup's relaunch inherits this: update once
                updater.install()
        updater.changed.connect(dev_update)
        updater.check()

    # A magnet or .torrent given on the command line (or by "Open with").
    for arg in argv[1:]:
        if arg.startswith("magnet:") or arg.lower().endswith(".torrent"):
            backend.openSource(arg)
            break

    shot = os.environ.get("P2PSTREAM_SCREENSHOT")
    if shot:   # dev aid: save what is on screen after a delay, then quit
        from PySide6.QtCore import Qt, QTimer
        if not os.environ.get("P2PSTREAM_SCREENSHOT_WINDOW"):
            # The screen grab (needed for the player: grabWindow can't read the mpv picture) must show only
            # this window, never other windows of the person running it: keep it on top.
            window.setFlag(Qt.WindowStaysOnTopHint, True)
            show_window()

        def grab():
            if os.environ.get("P2PSTREAM_DEV_OPEN") in ("traypanel", "traymenu"):   # windows of their own
                name = "trayPanel" if os.environ["P2PSTREAM_DEV_OPEN"] == "traypanel" else "trayMenu"
                window.findChild(QObject, name).grabWindow().save(shot)
            elif os.environ.get("P2PSTREAM_SCREENSHOT_WINDOW"):   # render the window itself (not with the player)
                if backend.page == "player":
                    # grabWindow waits for the render thread, which is inside mpv's render waiting for the
                    # interpreter lock this thread holds: the app hung for good (seen 2026-12-14)
                    logging.getLogger("p2pstream").error("screenshot: the player can't be rendered this way; "
                                                         "leave P2PSTREAM_SCREENSHOT_WINDOW out")
                else:
                    window.grabWindow().save(shot)
            else:
                # Windows draws this window alone into a bitmap (PrintWindow), whatever covers it. The screen grab
                # under it once saved another program's window that stood over ours, on top or not (2026-12-14)
                img = _print_window(window)
                logging.getLogger("p2pstream").info("screenshot: %s", "the window's own picture" if img is not None
                                                      else "the screen where the window is")
                if img is not None:
                    img.save(shot)
                else:
                    g = window.geometry()
                    app.primaryScreen().grabWindow(0, g.x(), g.y(), g.width(), g.height()).save(shot)
            really_quit()

        from PySide6.QtCore import QMetaObject, QObject, Q_ARG

        def dev_video():   # P2PSTREAM_DEV_PLAY=<part of a name> picks the video, else the first one
            part = os.environ.get("P2PSTREAM_DEV_PLAY", "").lower()
            return next((k for k, v in library.lessons.items() if part in v.name.lower()),
                        next(iter(library.lessons)))

        def dev_open():   # P2PSTREAM_DEV_OPEN=details|tree|add|limits|storage|about|ai[:on]|updates|whatsnew:<v>|play|phones[:pair|:link|:edit]|links[:link|:key|:new]|live[:on]|peers[:limit|:video]: open a dialog/menu for the screenshot
            what = os.environ.get("P2PSTREAM_DEV_OPEN", "")
            if what == "details" and library.lessons:
                obj = window.findChild(QObject, "details")
                QMetaObject.invokeMethod(obj, "show", Q_ARG("QVariant", dev_video()))
            elif what == "tree":     # the library's Tree view with every series and album open
                page = window.findChild(QObject, "libraryPage")
                page.setProperty("openIds", {k: True for k in library.lessons})
            elif what == "add":      # the + by My library: its panel open
                window.findChild(QObject, "addVideoPanel").setProperty("open", True)
            elif what == "traypanel" and tray is not None:
                tray.show_panel()
            elif what == "traymenu" and tray is not None:
                from PySide6.QtCore import QPoint
                g = app.primaryScreen().availableGeometry()
                tray.show_menu(QPoint(g.right() - 200, g.bottom() - 4))
            elif what.startswith("ai"):        # ai, or ai:on (switched on for the picture: a scratch profile only)
                if what == "ai:on":
                    ai.on = True
                QMetaObject.invokeMethod(window.findChild(QObject, "aiDialog"), "show")
            elif what.startswith("about"):     # about, or about:bottom (scrolled to the end)
                QMetaObject.invokeMethod(window.findChild(QObject, "about"), "show")
                if what.endswith(":bottom"):
                    flick = window.findChild(QObject, "aboutFlick")
                    QTimer.singleShot(300, lambda: flick.setProperty(
                        "contentY", int(os.environ.get("P2PSTREAM_DEV_Y", 0)) or max(0, flick.property("contentHeight") - flick.property("height"))))
            elif what == "updates":
                QMetaObject.invokeMethod(window.findChild(QObject, "updates"), "showUpdates")
            elif what.startswith("whatsnew"):    # whatsnew:<version it was updated from>
                QMetaObject.invokeMethod(window.findChild(QObject, "updates"), "showWhatsNew",
                                         Q_ARG("QVariant", what.partition(":")[2] or "1.3.0"))
            elif what == "storage":
                QMetaObject.invokeMethod(window.findChild(QObject, "storage"), "show")
            elif what == "limits":
                QMetaObject.invokeMethod(window.findChild(QObject, "onlineCard"), "openLimits")
            elif what == "play" and library.lessons:
                backend.play(dev_video())
            elif what == "golive" and library.lessons:   # Go live from a video's menu: on air at once, then the player
                deck.goLive(dev_video())
            elif what.startswith("playlist"):   # playlists (the page), playlists:pick (Add to playlist), playlist:play
                if not backend.playlists() and library.lessons:      # a dev profile with none: one of everything
                    pid = backend.newPlaylist("Evening mix")
                    for lid in list(library.lessons):
                        backend.addToPlaylist(pid, lid, -2)
                kind = what.partition(":")[2]
                if kind.startswith("play") and backend.playlists():      # playlist:play, playlist:play:<item>
                    backend.playPlaylist(backend.playlists()[0]["id"], int(kind.partition(":")[2] or 0))
                else:
                    window.setProperty("playlistsOpen", True)
                    if kind == "pick" and library.lessons:
                        QMetaObject.invokeMethod(window.findChild(QObject, "playlistPicker"), "ask", Q_ARG("QVariant", dev_video()),
                                                 Q_ARG("QVariant", -2), Q_ARG("QVariant", "A video"))
            elif what.startswith("peers"):    # peers (the page), peers:limit (its limit menu), peers:video (one video's)
                if what.endswith(":video") and library.lessons:
                    window.setProperty("peersLesson", dev_video())
                window.setProperty("peersOpen", True)
                if ":" in what:
                    QTimer.singleShot(600, lambda: QMetaObject.invokeMethod(
                        window.findChild(QObject, "peersPage"), "openLimit"))
            elif what.startswith("live"):     # live (the Go live console), live:on (a room on air on the first video)
                window.setProperty("liveOpen", True)
                if what.endswith(":on") and library.lessons:
                    deck.liveStart(dev_video(), -1, "Movie night", "all", [], True, True)
            elif what.startswith("links"):    # links (the Link page), links:link / :key (a new invite's dialog), :new
                window.setProperty("linksOpen", True)
                kind = what.partition(":")[2]
                if kind in ("link", "key"):
                    QTimer.singleShot(1500, lambda: QMetaObject.invokeMethod(
                        window.findChild(QObject, "linksPage"), "invite", Q_ARG("QVariant", kind)))
                elif kind == "new":
                    QTimer.singleShot(400, lambda: window.findChild(QObject, "linksPage").setProperty("dialog", "regen"))
            elif what.startswith("phones"):   # phones, phones:pair (the Pair dialog with a real code), phones:edit
                window.setProperty("phonesOpen", True)   # phones:link = :pair and its link copied (a dev phone pairs)
                if what.endswith(":pair") or what.endswith(":link"):
                    QTimer.singleShot(200, lambda: QMetaObject.invokeMethod(
                        window.findChild(QObject, "phonesPage"), "openPair"))
                if what.endswith(":link"):
                    QTimer.singleShot(4000, deck.copyPairLink)
                elif what.endswith(":edit"):      # the PC's name, picture and colour being edited
                    QTimer.singleShot(400, lambda: QMetaObject.invokeMethod(
                        window.findChild(QObject, "pcNameCard"), "begin"))

        def dev_show():   # P2PSTREAM_DEV_SHOW=subs|audio|picture|speed|more|info: a player menu or the info panel
            obj = window.findChild(QObject, "player")
            if obj is not None:
                QMetaObject.invokeMethod(obj, "devShow", Q_ARG("QVariant", os.environ["P2PSTREAM_DEV_SHOW"]))
        def dev_cast():   # P2PSTREAM_DEV_CAST=<part of a TV name or kind>: cast the playing video to it
            part = os.environ["P2PSTREAM_DEV_CAST"].lower()
            dev = next((d for d in caster.mgr.devices() if part in (d["name"] + " " + d["kind"]).lower()), None)
            obj = window.findChild(QObject, "player")
            if dev is None or obj is None:
                logging.getLogger("p2pstream").warning("dev cast: no TV matching %r", part)
                return
            QMetaObject.invokeMethod(obj, "devShow", Q_ARG("QVariant", "castTo:" + dev["id"]))
        delay = int(os.environ.get("P2PSTREAM_SCREENSHOT_DELAY", "2500"))
        if os.environ.get("P2PSTREAM_DEV_CAST"):
            caster.scan()
            QTimer.singleShot(max(500, delay - int(os.environ.get("P2PSTREAM_DEV_CAST_LEAD", "8000"))), dev_cast)
        if os.environ.get("P2PSTREAM_DEV_OPEN"):
            QTimer.singleShot(max(500, delay - int(os.environ.get("P2PSTREAM_DEV_LEAD", "1200"))), dev_open)
        if os.environ.get("P2PSTREAM_DEV_SHOW"):
            QTimer.singleShot(max(500, delay - int(os.environ.get("P2PSTREAM_DEV_SHOW_LEAD", "700"))), dev_show)
        QTimer.singleShot(delay, grab)

    # A hung window logs nothing by itself: a watchdog thread writes where its thread stands (watchdog.py)
    from PySide6.QtCore import QTimer as _Beat
    from .watchdog import Watchdog
    dog = Watchdog(trace=os.path.join(data_dir, "hang.txt"))
    beat = _Beat()
    beat.timeout.connect(dog.beat)
    beat.start(1000)
    dog.start()

    code = app.exec()
    dog.stop()          # leaving takes seconds with no beat: not a hang
    updater.close()     # a download still running stops quietly (its thread can't signal a deleted object)
    # Tear the QML down while `backend` still exists, or every binding logs "backend is null".
    # Closures still hold `window`, so delete the C++ engine (and its QML tree) right now.
    import shiboken6
    shiboken6.delete(engine)
    if pending_setup["path"]:
        listener.server.close()
        single.release_mutex()
        try:
            run_setup(pending_setup["path"], installed_dir())
        except OSError as e:
            logging.getLogger("p2pstream").error("update: could not start Setup: %r", e)
        else:
            # Everything is saved and Setup is running: leave now. Python would first wait for every worker thread
            # still alive, and Setup gives a running app about 3 s before it gives up and rolls back.
            logging.shutdown()
            os._exit(code)

    def leave_anyway():     # Python waits for every worker thread; one that is stuck must not keep the app alive
        time.sleep(8)
        logging.getLogger("p2pstream").warning("quit: a thread is still running, leaving anyway")
        logging.shutdown()
        os._exit(code)
    threading.Thread(target=leave_anyway, name="leave-anyway", daemon=True).start()
    return code


if __name__ == "__main__":
    sys.exit(main())
