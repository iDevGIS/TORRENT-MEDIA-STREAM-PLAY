"""Entry point: python -m p2pedu  [magnet-or-.torrent]"""
from __future__ import annotations

import os
import sys

from .platform import prepare_libmpv, resource_dir

prepare_libmpv()

from PySide6.QtCore import QCoreApplication, QSettings, QStandardPaths, QTranslator, QUrl  # noqa: E402
from PySide6.QtQml import QQmlApplicationEngine  # noqa: E402
from PySide6.QtQuick import QQuickWindow, QSGRendererInterface  # noqa: E402
from PySide6.QtQuickControls2 import QQuickStyle  # noqa: E402
from PySide6.QtWidgets import QApplication  # noqa: E402

from . import APP_NAME, DISPLAY_NAME, ORG_NAME, TAGLINE, __version__  # noqa: E402
from .backend import Backend  # noqa: E402
from .engine import Library, make_session  # noqa: E402
from .tray import Tray, logo_icon  # noqa: E402
from . import mpvitem  # noqa: E402,F401  (registers the MpvVideo QML type)

PKG = os.path.join(resource_dir(), "p2pedu") if hasattr(sys, "_MEIPASS") else os.path.dirname(__file__)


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
    log = logging.getLogger("p2pedu")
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

    # P2PEDU_PROFILE=<dir> runs with a throwaway profile (tests, screenshots).
    profile = os.environ.get("P2PEDU_PROFILE")
    if profile:
        data_dir = os.path.join(profile, "data")
        settings = QSettings(os.path.join(profile, "settings.ini"), QSettings.IniFormat)
        download_dir = os.path.join(profile, "Videos")
    else:
        data_dir = QStandardPaths.writableLocation(QStandardPaths.AppDataLocation)
        videos = QStandardPaths.writableLocation(QStandardPaths.MoviesLocation) or os.path.expanduser("~")
        settings = QSettings()
        download_dir = str(settings.value("downloadDir", "")) or os.path.join(videos, APP_NAME)
    os.makedirs(data_dir, exist_ok=True)
    _start_log(os.path.join(data_dir, "p2pedu.log"))

    port = int(os.environ.get("P2PEDU_PORT", "6881"))
    library = Library(make_session(port), data_dir, download_dir)
    library.load()

    engine = QQmlApplicationEngine()
    translator = QTranslator()

    def set_language(code: str):
        app.removeTranslator(translator)
        # English is the source language; its .qm only adds plural forms.
        if translator.load(os.path.join(PKG, "i18n", f"p2pedu_{code}.qm")):
            app.installTranslator(translator)
        engine.retranslate()

    backend = Backend(library, settings, set_language)
    set_language(backend.lang)

    engine.rootContext().setContextProperty("backend", backend)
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

    tray = Tray(backend, show_window) if Tray.available() else None
    window.setProperty("trayAvailable", tray is not None)
    if tray is not None:
        window.hiddenToTray.connect(tray.window_hidden)
    backend.showWindowRequested.connect(show_window)

    quitting = {"done": False}

    def really_quit():
        if quitting["done"]:
            return
        quitting["done"] = True
        window.saveAndStop()                    # QML: save watch position, stop the player
        for item in window.findChildren(mpvitem.MpvVideo):
            item.shutdown()
        library.shutdown()
        if tray is not None:
            tray.icon.hide()
        app.quit()

    backend.quitRequested.connect(really_quit)
    app.aboutToQuit.connect(really_quit)

    # A magnet or .torrent given on the command line (or by "Open with").
    for arg in argv[1:]:
        if arg.startswith("magnet:") or arg.lower().endswith(".torrent"):
            backend.openSource(arg)
            break

    shot = os.environ.get("P2PEDU_SCREENSHOT")
    if shot:   # dev aid: save what is on screen after a delay, then quit
        from PySide6.QtCore import QTimer

        def grab():
            if os.environ.get("P2PEDU_SCREENSHOT_WINDOW"):   # render the window itself (not with the player)
                window.grabWindow().save(shot)
            else:
                g = window.geometry()
                app.primaryScreen().grabWindow(0, g.x(), g.y(), g.width(), g.height()).save(shot)
            really_quit()

        def dev_open():   # P2PEDU_DEV_OPEN=details|limits: open a dialog/menu for the screenshot
            from PySide6.QtCore import QMetaObject, QObject, Q_ARG
            what = os.environ.get("P2PEDU_DEV_OPEN", "")
            if what == "details" and library.lessons:
                obj = window.findChild(QObject, "details")
                QMetaObject.invokeMethod(obj, "show", Q_ARG("QVariant", next(iter(library.lessons))))
            elif what == "limits":
                QMetaObject.invokeMethod(window.findChild(QObject, "onlineCard"), "openLimits")
        delay = int(os.environ.get("P2PEDU_SCREENSHOT_DELAY", "2500"))
        if os.environ.get("P2PEDU_DEV_OPEN"):
            QTimer.singleShot(max(500, delay - 1200), dev_open)
        QTimer.singleShot(delay, grab)

    code = app.exec()
    # Tear the QML down while `backend` still exists, or every binding logs "backend is null".
    # Closures still hold `window`, so delete the C++ engine (and its QML tree) right now.
    import shiboken6
    shiboken6.delete(engine)
    return code


if __name__ == "__main__":
    sys.exit(main())
