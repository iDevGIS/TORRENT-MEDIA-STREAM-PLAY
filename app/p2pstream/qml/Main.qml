import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtQuick.Window
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 1280
    height: 800
    minimumWidth: 960       // PiP lowers these while it is on (enterPip)
    minimumHeight: 620
    visible: true
    title: backend.page === "player" && backend.current.name ? (backend.current.title || backend.current.name) + " — " + appName : appName
    color: Theme.bg
    font.family: Theme.font

    // Always on top (setting alwaysOnTop: the sidebar's pin, the player's menu, the tray menu, Ctrl+T).
    // backend.keepOnTop asks Windows; the window's Qt flags stay Qt.Window (PiP sets its own and is on top anyway).
    // Asked again whenever the window is shown or changes state: Qt sets its flags anew then (leavePip, fullscreen).
    readonly property bool onTop: backend.alwaysOnTop
    function applyOnTop() { if (!pipMode && win.visible) backend.keepOnTop(win, onTop) }
    onOnTopChanged: applyOnTop()
    onVisibilityChanged: applyOnTop()
    Shortcut { sequence: "Ctrl+T"; context: Qt.ApplicationShortcut; onActivated: backend.alwaysOnTop = !backend.alwaysOnTop }

    property bool trayAvailable: false
    signal hiddenToTray()

    Binding { target: Theme; property: "dark"; value: backend.dark }
    Binding { target: Theme; property: "lang"; value: backend.lang }

    // Called from Python right before quitting.
    function saveAndStop() {
        if (playerLoader.item)
            playerLoader.item.saveAndStop()
    }

    onClosing: (close) => {
        if (trayAvailable && backend.closeToTray) {
            close.accepted = false
            if (win.visibility === Window.FullScreen)
                win.showNormal()
            win.hide()
            win.hiddenToTray()
        } else {
            close.accepted = false
            backend.requestQuit()
        }
    }

    // The mini player: the player page stays loaded and playing, drawn small on the sidebar's Now playing card,
    // with the library beside it (PlayerPage.goMini). miniFor = the video it was made for: another one opens big.
    property bool miniPlayer: false
    property string miniFor: ""
    readonly property bool inPlayer: backend.page === "player" && !miniPlayer
    Connections {
        target: backend
        function onPageChanged() { if (backend.page !== "player") win.miniPlayer = false }
        function onPlayerChanged() {
            if (!win.miniPlayer || backend.lessonId === win.miniFor) return
            if (backend.queue.count) win.miniFor = backend.lessonId       // a playlist moved on to another video: stay small
            else win.miniPlayer = false
        }
        function onPlayerRaised() { win.miniPlayer = false }
        // a playlist went on to another video while its live room was on air: the room goes along
        function onQueueMoved(from, to) { if (deck.live.on && deck.live.id === from) deck.liveMove(to) }
    }
    readonly property bool isFull: win.visibility === Window.FullScreen
    // Fullscreen one pixel taller than the screen. A window exactly the size of the screen makes the GPU driver
    // switch to exclusive fullscreen, and leaving that froze the whole app for ~0.5 s (measured 480-550 ms, then
    // 13 ms with this). Qt still reports it as FullScreen.
    function showFull() {
        win.showFullScreen()
        const sc = win.screen       // QQuickScreenInfo: virtualX/virtualY are the screen's place on the desktop
        win.setGeometry(sc.virtualX, sc.virtualY, sc.width, sc.height + 1)
    }
    // Picture in picture (PlayerPage, the bar's PiP button or Ctrl+P): this same window becomes a small one that stays
    // on top, without a frame, in the screen's corner. Not a second window: the video keeps its OpenGL context (mpv's
    // render context belongs to it), so nothing has to be torn down and built again.
    property bool pipMode: false
    property var pipSaved: null
    function enterPip(aspect) {
        if (pipMode) return
        if (isFull) win.showNormal()
        const maxed = win.visibility === Window.Maximized
        if (maxed) win.showNormal()
        pipSaved = { x: win.x, y: win.y, w: win.width, h: win.height, max: maxed }
        pipMode = true
        win.minimumWidth = 240
        win.minimumHeight = 135
        // hidden while the frame changes: switching the frame on a shown window left Windows' title bar drawn over
        // the page (Qt kept the old frame margins)
        win.hide()
        win.flags = Qt.Window | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
        const sc = win.screen
        const w = Math.round(Math.max(320, Math.min(480, sc.width * 0.28)))
        const h = Math.round(w / (aspect > 0.4 && aspect < 4 ? aspect : 16 / 9))
        win.setGeometry(sc.virtualX + sc.width - w - 24, sc.virtualY + sc.height - h - 72, w, h)
        win.show()
    }
    function leavePip() {
        if (!pipMode) return
        pipMode = false
        const g = pipSaved
        win.hide()                                      // see enterPip
        win.flags = Qt.Window
        if (g) win.setGeometry(g.x, g.y, g.w, g.h)      // the old size first, then the minimum it must not break
        win.minimumWidth = 960
        win.minimumHeight = 620
        if (g && g.max) win.showMaximized(); else win.show()
        applyOnTop()
        win.raise()
        win.requestActivate()
    }
    onInPlayerChanged: if (!inPlayer) leavePip()

    // HDR mode: mpv draws in a native window over the video, and nothing Qt draws in this window can cover it.
    // Menus become windows of their own while it is on (else they open hidden under the video); a dialog as a window
    // gets a system title bar, so while one is open the player leaves HDR mode instead (PlayerPage, nativeOutput)
    readonly property int popupKind: playerLoader.item ? playerLoader.item.popupKind : Popup.Item
    readonly property bool dialogOpen: storageDialog.visible || updateDialog.visible || aboutDialog.visible || aiDialog.visible || peersOpen || phonesOpen || linksOpen || liveOpen || playlistsOpen || playlistPicker.visible

    // Peers: a page of its own over the library or the player (the player keeps playing under it). Opened from the
    // sidebar's Online card (every video) and the details dialog's Peers tile (that video).
    property bool peersOpen: false
    property bool linksOpen: false                    // Link members (browsers): the Link page, over everything like Phones
    property bool phonesOpen: false                   // TMSP Deck's Phones page (sidebar), over everything like Peers
    property bool liveOpen: false                     // TMSP Deck's live room console (sidebar Go live, the LIVE bar)
    property bool playlistsOpen: false                // this PC's playlists (sidebar), over everything like Phones
    // Add to playlist, from a video's menu or a track's card: file -2 = all of the video
    function addToPlaylist(lid, file, label) { playlistPicker.ask(lid, file, label) }
    // Copy share link, from a video's menu (the whole video) or the player's (what plays, at this second)
    function copyShare(lid, playing, seconds) {
        if (deck.copyShareLink(lid, playing, seconds))
            toast.show("info", qsTr("Share link copied. It opens in TMSP Deck, or on your Link page."))
    }
    property string peersLesson: ""
    property string peerView: "graph"                 // graph | list, kept for the session
    property var peerGraphCfg: ({})                  // what was changed from PeerGraph.defaults
    function openPeers(lid) {
        peersLesson = lid || ""
        if (peersOpen && peersLoader.item) peersLoader.item.lessonId = peersLesson
        peersOpen = true
    }

    // The sidebar: always next to the library; next to the player when you turn it on (not in fullscreen).
    Sidebar {
        id: sidebar
        objectName: "sidebar"
        anchors { top: parent.top; bottom: parent.bottom; left: parent.left }
        width: implicitWidth
        visible: !win.peersOpen && !win.phonesOpen && !win.linksOpen && !win.liveOpen && !win.playlistsOpen && (!win.inPlayer || (backend.playerSidebar && !win.isFull && !win.pipMode))
        popupKind: win.popupKind
        current: !win.inPlayer
        player: win.miniPlayer ? playerLoader.item : null
        filter: library.filter
        onNavigate: (f) => {
            library.filter = f
            if (win.inPlayer && playerLoader.item) playerLoader.item.leave()
        }
        onOpenStorage: storageDialog.show()
        onOpenUpdates: updateDialog.showUpdates()
        onOpenAbout: aboutDialog.show()
        onOpenAi: aiDialog.show()
        onOpenPeers: win.openPeers("")
        onOpenPhones: (pair) => {
            win.phonesOpen = true
            if (pair) Qt.callLater(() => { if (phonesLoader.item) phonesLoader.item.openPair() })
        }
        onOpenLinks: win.linksOpen = true
        onOpenPlaylists: win.playlistsOpen = true
        onOpenLive: win.liveOpen = true
        onOpenTorrentFile: fileDialog.open()
        onAddMedia: (folder) => win.addMedia(folder)
        errorText: (code) => library.errorText(code)
    }

    LibraryPage {
        id: library
        objectName: "libraryPage"
        anchors { top: parent.top; bottom: parent.bottom; left: sidebar.right; right: parent.right }
        visible: (backend.page === "library" || win.miniPlayer) && !win.peersOpen && !win.phonesOpen && !win.linksOpen && !win.liveOpen && !win.playlistsOpen
    }

    // Storage: drive, folder and space limit (sidebar card, or the player when the limit is reached)
    function openStorage() { storageDialog.show() }

    // The tray icon's left-click panel (tray.py calls showTrayPanel with the icon's place on the screen)
    function showTrayPanel(icon, area) { trayPanel.showAt(icon, area) }
    function openTorrentFile() { fileDialog.open() }
    function openFromClipboard() {
        const err = backend.openSource(backend.clipboardText())
        if (err) toast.show("error", library.errorText(err))
    }
    function closeToTray() { if (win.visible) win.close() }
    TrayPanel { id: trayPanel; objectName: "trayPanel"; appWindow: win }
    function showTrayMenu(pos, area) { trayMenu.showAt(pos, area) }
    TrayMenu { id: trayMenu; objectName: "trayMenu"; appWindow: win }
    StorageDialog { id: storageDialog; objectName: "storage" }

    // Updates: the sidebar's version line, its update card, the tray menu and the tray balloon open it
    function openUpdates() { updateDialog.showUpdates() }
    UpdateDialog { id: updateDialog; objectName: "updates" }
    // About: the app and the people who make it (the sidebar's "About" link, the tray menu)
    function openAbout() { aboutDialog.show() }
    AboutDialog { id: aboutDialog; objectName: "about" }
    // AI control: an assistant on this PC runs the app over MCP (the sidebar's card under This PC)
    AiDialog { id: aiDialog; objectName: "aiDialog" }
    Component.onCompleted: {
        const before = updater.takeUpdatedFrom()      // the first start after an update: what changed
        if (before) Qt.callLater(() => updateDialog.showWhatsNew(before))
    }

    Loader {
        id: playerLoader
        // the whole page beside the sidebar, or (mini player) only its stage, over the picture of the Now playing card
        x: win.miniPlayer ? sidebar.miniX : sidebar.visible ? sidebar.width : 0
        y: win.miniPlayer ? sidebar.miniY : 0
        width: win.miniPlayer ? sidebar.miniW : parent.width - x
        height: win.miniPlayer ? sidebar.miniH : parent.height
        visible: !win.miniPlayer || (sidebar.visible && sidebar.miniSeen && sidebar.miniVideo)
        active: backend.page === "player"
        sourceComponent: PlayerPage {
            appWindow: win
        }
    }

    Loader {
        id: peersLoader
        anchors.fill: parent
        z: 5
        active: win.peersOpen
        sourceComponent: PeersPage {
            objectName: "peersPage"
            appWindow: win
            lessonId: win.peersLesson
            onBack: win.peersOpen = false
        }
    }

    Loader {
        id: phonesLoader
        anchors.fill: parent
        z: 5
        active: win.phonesOpen
        sourceComponent: PhonesPage {
            objectName: "phonesPage"
            appWindow: win
            onBack: win.phonesOpen = false
        }
    }

    Loader {
        id: linksLoader
        anchors.fill: parent
        z: 5
        active: win.linksOpen
        sourceComponent: LinksPage {
            objectName: "linksPage"
            appWindow: win
            onBack: win.linksOpen = false
        }
    }

    Loader {
        id: playlistsLoader
        anchors.fill: parent
        z: 5
        active: win.playlistsOpen
        sourceComponent: PlaylistsPage {
            objectName: "playlistsPage"
            appWindow: win
            onBack: win.playlistsOpen = false
        }
    }
    PlaylistPicker { id: playlistPicker; objectName: "playlistPicker" }

    Loader {
        id: liveLoader
        anchors.fill: parent
        z: 5
        active: win.liveOpen
        sourceComponent: LiveConsole {
            objectName: "liveConsole"
            appWindow: win
            onBack: win.liveOpen = false
        }
    }

    // A live room is on air and the host is away from its player: one bar back to it (the player has its LIVE chip)
    Rectangle {
        objectName: "liveBar"
        visible: !!deck.live.on && !win.liveOpen && !win.inPlayer && !win.isFull && !win.pipMode
        z: 6
        anchors { right: parent.right; bottom: parent.bottom; margins: 14 }
        width: liveBarRow.implicitWidth + 22; height: 50; radius: 14
        color: Theme.liveSoft; border.width: 1; border.color: Theme.liveLine
        RowLayout {
            id: liveBarRow
            anchors { left: parent.left; leftMargin: 14; verticalCenter: parent.verticalCenter }
            spacing: 12
            Rectangle {
                implicitWidth: liveBarTag.implicitWidth + 18; implicitHeight: 24; radius: 12; color: Theme.live
                Text { id: liveBarTag; anchors.centerIn: parent; text: "● LIVE"; font.family: Theme.font; font.pixelSize: 11; font.weight: Font.ExtraBold; color: "white" }
            }
            Text {
                text: qsTr("%1 · %2 · %n watching", "", deck.live.people ? deck.live.people.length : 0).arg(deck.live.name || "").arg(deck.live.title || "")
                font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
            }
            AppButton { compact: true; kind: "primary"; danger: true; text: qsTr("Back to the player"); onClicked: backend.play(deck.live.id) }
        }
    }

    // the user's own files and folders, no torrent (AddVideoPanel)
    function addMedia(folder) { if (folder) mediaFolderDialog.open(); else mediaDialog.open() }
    function addUrls(urls) {
        const err = backend.addFiles(urls)
        if (err) toast.show("error", library.errorText(err))
    }
    FileDialog {
        id: mediaDialog
        title: qsTr("Add videos or music from this PC")
        fileMode: FileDialog.OpenFiles
        nameFilters: [qsTr("Videos and music") + " (" + backend.mediaPatterns + ")"]
        onAccepted: win.addUrls(selectedFiles.map((u) => u.toString()))
    }
    FolderDialog {
        id: mediaFolderDialog
        title: qsTr("Add a folder of videos or music")
        onAccepted: win.addUrls([selectedFolder.toString()])
    }

    FileDialog {
        id: fileDialog
        title: qsTr("Open a .torrent file")
        nameFilters: [qsTr("Torrent files (*.torrent)")]
        onAccepted: {
            const err = backend.openSource(selectedFile.toString())
            if (err) toast.show("error", library.errorText(err))
        }
    }

    // Drop a .torrent (or a magnet link as text), videos, music or folders anywhere in the window.
    DropArea {
        id: drop
        anchors.fill: parent
        enabled: (backend.page === "library" || win.miniPlayer) && !win.peersOpen && !win.phonesOpen && !win.linksOpen
        keys: ["text/uri-list", "text/plain"]
        onDropped: (ev) => {
            let src = ""
            if (ev.hasUrls && ev.urls.length > 1 && !ev.urls.some((u) => /\.torrent$/i.test(u.toString()))) {
                win.addUrls(ev.urls.map((u) => u.toString()))
                ev.acceptProposedAction()
                return
            }
            if (ev.hasUrls && ev.urls.length) src = ev.urls[0].toString()
            else if (ev.hasText) src = ev.text
            const err = backend.openSource(src)
            if (err) toast.show("error", library.errorText(err))
            ev.acceptProposedAction()
        }
    }
    Rectangle {
        anchors.fill: parent
        visible: drop.containsDrag
        color: Theme.dark ? Qt.rgba(18/255, 21/255, 40/255, 0.96) : Qt.rgba(236/255, 238/255, 252/255, 0.96)
        Rectangle {
            anchors.fill: parent
            anchors.margins: 24
            radius: 24
            color: "transparent"
            border.width: 2
            border.color: Theme.accent
            Column {
                anchors.centerIn: parent
                spacing: 14
                Rectangle {
                    width: 88; height: 88; radius: 26
                    anchors.horizontalCenter: parent.horizontalCenter
                    color: Theme.card
                    Icon { anchors.centerIn: parent; name: "file"; size: 40; color: Theme.accent }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: qsTr("Drop to open")
                    font.family: Theme.font; font.pixelSize: 24; font.weight: Font.DemiBold
                    color: Theme.text
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: qsTr(".torrent files, or your own videos, music and folders")
                    font.family: Theme.font; font.pixelSize: 14
                    color: Theme.dim
                }
            }
        }
    }

    Toast { id: toast }

    // Go live from a video's menu or the player (deck.goLive): the room opens at once for everyone, named after
    // the video, and the video opens in the player, which the room follows. The console (liveOpen) is still where
    // the audience is chosen; with a room already on air it opens instead.
    property string liveLaunch: ""
    function goLive(lid) {
        if (deck.live.on || deck.liveStarting) {
            if (deck.live.on && deck.live.id === lid) backend.play(lid)
            else win.liveOpen = true
            return
        }
        const l = Lessons.all.find((x) => x.id === lid)
        if (!l) return
        liveLaunch = lid
        deck.liveStart(lid, -1, l.title || l.name, "all", [], true, true)
    }
    Connections {
        target: deck
        function onLiveWanted(lid) { win.goLive(lid) }
        function onLiveChanged() {
            if (!win.liveLaunch || !deck.live.on) return
            const lid = win.liveLaunch
            win.liveLaunch = ""
            if (deck.live.id === lid) backend.play(lid)
        }
        function onLiveFailed(code) {
            if (!win.liveLaunch) return
            win.liveLaunch = ""
            toast.show("error", code === "not_ready" ? qsTr("The start of this video isn't here yet. Try again in a moment.")
                              : code === "not_found" ? qsTr("This video isn't in the library any more.")
                              : qsTr("The room could not start."))
        }
    }

    Connections {
        target: backend
        function onFolderRead(name, count) {
            toast.show("info", count > 0 ? qsTr("“%1” is in your library: %n item(s).", "", count).arg(name)
                                         : qsTr("No videos or music were found in “%1”.").arg(name))
        }
        function onToast(kind, text) {
            toast.show(kind, text === "copied" ? qsTr("Link copied. Anyone with it can watch.")
                           : text === "file_gone" ? library.errorText(text)
                           : text === "moved" ? qsTr("Your videos are in the new folder.")
                           : text === "exported" ? qsTr("The .torrent file is saved.")
                           : text === "export_failed" ? qsTr("The .torrent file couldn’t be saved.")
                           : text === "export_no_meta" ? qsTr("The video’s info hasn’t arrived yet, so there is no .torrent file to save.")
                           : text)
        }
    }
}
