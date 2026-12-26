import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects

// The app's left sidebar: library filters, update / storage / online cards, theme and language, the version.
// Main.qml shows it next to the library and, if you turn it on (backend.playerSidebar), next to the player.
Item {
    id: page
    implicitWidth: 248
    property string filter: "all"
    property bool current: true          // false next to the player: no filter is "the page you're on"
    signal navigate(string filter)       // a library filter was picked (Main leaves the player first)
    signal openStorage()
    // The mini player: the player page while Main draws it small (Main.miniPlayer), else null. The Now playing
    // card has the room for its picture; Main puts the page's stage at miniX/Y/W/H (in this sidebar's own
    // coordinates).
    property var player: null
    readonly property real miniX: miniCard.x + miniPic.x + miniCol.x
    readonly property real miniY: miniCard.y + miniPic.y + miniCol.y
    readonly property real miniW: miniPic.width
    readonly property real miniH: miniPic.height
    readonly property bool miniSeen: miniCard.visible
    readonly property bool miniVideo: player !== null && !player.album
    property int popupKind: Popup.Item      // Popup.Window while the player shows HDR video (Main.popupKind)
    signal openUpdates()
    signal openAbout()
    signal openAi()                      // AI control: the MCP server's switch and levels (Main)
    signal openPeers()                   // the Online card: the Peers page (Main)
    signal openPhones(bool pair)         // the Phones card: TMSP Deck's phones (Main); pair = open the Pair dialog too
    signal openLinks()                   // Link: the people who watch from a browser (Main)
    signal openPlaylists()               // Playlists: this PC's own lists (Main)
    property int playlistCount: backend.playlists().length
    Connections { target: backend; function onPlaylistsChanged() { page.playlistCount = backend.playlists().length } }
    signal openLive()                    // Go live: TMSP Deck's live room console (Main)
    property bool phonesActive: false
    signal addMedia(bool folder)         // the user's own files or a folder, no torrent (Main's dialogs)
    signal openTorrentFile()             // the "Open .torrent" link under the magnet field (Main's file dialog)
    property var errorText: (code) => code   // Main gives the library page's wording for openSource's codes

    function openAdd() { addPanel.open = !addPanel.open }

    // Groups fold (setting sideFolds: the ids of the folded ones); a click on a group's name folds or opens it
    readonly property var folds: { try { return JSON.parse(backend.sideFolds || "[]") } catch (e) { return [] } }
    function isOpen(id) { return folds.indexOf(id) < 0 }
    function toggleFold(id) {
        const f = folds.filter((x) => x !== id)
        if (f.length === folds.length) f.push(id)
        backend.sideFolds = JSON.stringify(f)
    }

    function inFilter(l, f) {
        if (f === "downloading") return ["metadata", "checking", "downloading", "full", "moving"].indexOf(l.state) >= 0
        if (f === "sharing") return l.state === "seeding"
        if (f === "watched") return l.watched
        return true
    }
    function count(f) {
        return Lessons.all.filter((l) => inFilter(l, f)).length
    }

    Rectangle {
        id: sidebar
        anchors.fill: parent
        color: Theme.side
        Rectangle { anchors { top: parent.top; bottom: parent.bottom; right: parent.right } width: 1; color: Theme.line }

        // The name stays at the top and the foot (update card, theme, language, version) at the bottom; the groups
        // between them scroll when the window is short (เฮีย 2026-12-12: the whole column used to scroll, name and all)
        Item {
            id: sideTop
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 16; rightMargin: 16; topMargin: 20 }
            height: sideHead.implicitHeight + 16
            RowLayout {
                id: sideHead
                spacing: 12
                anchors { left: parent.left; right: parent.right; leftMargin: 4 }
                Image {
                    // the app icon itself (same file as the window / tray / .exe icon)
                    width: 40; height: 40
                    source: "logo.svg"
                    sourceSize: Qt.size(80, 80)
                    smooth: true
                    layer.enabled: true
                    layer.effect: MultiEffect { shadowEnabled: true; shadowColor: Theme.glow; shadowBlur: 0.7; shadowVerticalOffset: 4; autoPaddingEnabled: true }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    Text {
                        // long product name: wraps after a hyphen (TORRENT-MEDIA- / STREAM-PLAY) instead of being cut off
                        Layout.fillWidth: true
                        text: appName
                        font.family: Theme.font; font.pixelSize: 14; font.weight: Font.Bold; color: Theme.text
                        wrapMode: Text.Wrap; lineHeight: 0.95
                    }
                    Text { text: appTagline; font.family: Theme.font; font.pixelSize: 12; color: Theme.dim }
                }
            }

        }
        ColumnLayout {
            id: sideFoot
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 16; rightMargin: 16; bottomMargin: 14 }
            spacing: 4
            // Update card: only while a new version is found, downloading or ready (click: the Updates dialog)
            Rectangle {
                id: updateCard
                objectName: "updateCard"
                readonly property string st: updater.state
                visible: st === "available" || st === "downloading" || st === "ready"
                Layout.fillWidth: true
                Layout.bottomMargin: 6
                implicitHeight: updRow.implicitHeight + 22
                radius: 14
                color: updHover.hovered ? Qt.lighter(Theme.accentSoft, Theme.dark ? 1.15 : 0.98) : Theme.accentSoft
                border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, updHover.hovered ? 0.7 : 0.35)
                HoverHandler { id: updHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: page.openUpdates() }
                RowLayout {
                    id: updRow
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 12 }
                    spacing: 10
                    Icon { name: updateCard.st === "ready" ? "sparkle" : "update"; size: 16; color: Theme.accent }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text {
                            Layout.fillWidth: true
                            text: updateCard.st === "ready" ? qsTr("Restart to update") : qsTr("Update available")
                            elide: Text.ElideRight
                            font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
                        }
                        Text {
                            Layout.fillWidth: true
                            text: updateCard.st === "downloading"
                                  ? qsTr("Downloading %1%").arg(Math.floor(100 * updater.done / Math.max(1, updater.total)))
                                  : qsTr("Version %1").arg(updater.version)
                            elide: Text.ElideRight
                            font.family: Theme.font; font.pixelSize: 11; color: Theme.dim
                            font.features: { "tnum": 1 }
                        }
                        Rectangle {
                            // how far the download is (only while downloading)
                            visible: updateCard.st === "downloading"
                            Layout.fillWidth: true
                            Layout.topMargin: 5
                            height: 4; radius: 2; color: Theme.track
                            Rectangle {
                                height: parent.height; radius: 2; color: Theme.accent
                                width: parent.width * Math.min(1, updater.done / Math.max(1, updater.total))
                                Behavior on width { NumberAnimation { duration: 200 } }
                            }
                        }
                    }
                    Icon { name: "chevron"; size: 14; color: Theme.accent }
                }
            }

            // Theme + language
            RowLayout {
                Layout.topMargin: 8
                spacing: 6
                AppButton {
                    kind: "ghost"; compact: true
                    Layout.fillWidth: true
                    iconName: backend.theme === "dark" ? "moon" : backend.theme === "light" ? "sun" : "settings"
                    text: backend.theme === "dark" ? qsTr("Dark") : backend.theme === "light" ? qsTr("Light") : qsTr("Match system")
                    onClicked: backend.theme = backend.theme === "system" ? "light" : backend.theme === "light" ? "dark" : "system"
                }
                AppButton {                 // always on top: the window stays over other windows (Ctrl+T)
                    objectName: "onTopButton"
                    kind: backend.alwaysOnTop ? "primary" : "soft"; compact: true      // filled while it is on
                    iconName: "pin"
                    Accessible.name: qsTr("Always on top")
                    Accessible.checkable: true
                    Accessible.checked: backend.alwaysOnTop
                    onClicked: backend.alwaysOnTop = !backend.alwaysOnTop
                }
                AppButton {
                    id: langBtn
                    kind: "soft"; compact: true
                    iconName: "globe"
                    text: backend.languages.find(l => l.code === backend.lang).short
                    Accessible.name: qsTr("Language")
                    onClicked: langMenu.open()
                    StyledMenu {
                        id: langMenu
                        popupType: page.popupKind
                        y: -implicitHeight - 6
                        Repeater {
                            model: backend.languages
                            StyledMenuItem {
                                text: modelData.name
                                tickable: true
                                ticked: modelData.code === backend.lang
                                font.family: Theme.font
                                onTriggered: backend.lang = modelData.code
                            }
                        }
                    }
                }
            }

            // This version (click: Updates and what's new) · About (the people who make the app)
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 2
                spacing: 0
                Item { Layout.fillWidth: true }
                FootLink {
                    id: versionBtn
                    objectName: "versionButton"
                    text: qsTr("Version %1").arg(backend.version) + "  ·  " + qsTr("Updates")
                    Accessible.name: qsTr("Updates")
                    onClicked: page.openUpdates()
                }
                Text { text: "  ·  "; font.family: Theme.font; font.pixelSize: 11; color: Theme.faint }
                FootLink {
                    objectName: "aboutButton"
                    text: qsTr("About")
                    onClicked: page.openAbout()
                }
                Item { Layout.fillWidth: true }
            }
        }
        // Now playing: what went on playing when you came back to the library, always in sight over the foot (the
        // groups scroll above it). Its picture is the player
        // itself (click: back to the player), with the track, a progress line and the main buttons under it
        Rectangle {
            id: miniCard
            objectName: "miniPlayer"
            readonly property var pl: page.player
            visible: pl !== null
            anchors { left: parent.left; right: parent.right; bottom: sideFoot.top; leftMargin: 16; rightMargin: 16; bottomMargin: 10 }
            height: miniCol.implicitHeight + 16
            radius: 16
            color: Theme.card
            border.color: Qt.alpha(Theme.accent, 0.4)
            Column {
                id: miniCol
                x: 8; y: 8
                width: parent.width - 16
                spacing: 8
                Rectangle {
                    id: miniPic
                    width: parent.width
                    height: Math.round(width * 9 / 16)
                    color: "black"
                    clip: true
                    // a video: Main draws the player's stage here. Music has no picture: the track's cover, or a note
                    Rectangle {
                        anchors.fill: parent
                        visible: !page.miniVideo
                        gradient: Gradient {
                            GradientStop { position: 0; color: Theme.tones[0] }
                            GradientStop { position: 1; color: Theme.tones[3] }
                        }
                        Icon { anchors.centerIn: parent; name: "note"; size: 34; color: Theme.inks[0]; opacity: 0.8 }
                        Image {
                            anchors.fill: parent
                            source: miniCard.pl && miniCard.pl.nowCover ? miniCard.pl.nowCover : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            sourceSize.width: 480
                            scale: 1.04 + 0.05 * miniViz.beat        // the cover breathes with the bass
                        }
                        // the song's sound over its cover (the page's big visualizer is hidden while mini)
                        MiniSpectrum {
                            id: miniViz
                            objectName: "miniSpectrum"
                            anchors.fill: parent
                            visible: miniCard.visible && !page.miniVideo
                            mpv: miniCard.pl ? miniCard.pl.mpvItem : null
                            playing: miniCard.pl !== null && !miniCard.pl.isPaused
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: page.Window.window.miniPlayer = false
                        }
                    }
                }
                Column {
                    width: parent.width
                    spacing: 2
                    leftPadding: 4
                    Text {
                        width: parent.width - 8
                        text: miniCard.pl ? (miniCard.pl.nowTitle || miniCard.pl.cur.title || miniCard.pl.cur.name || "") : ""
                        font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width - 8
                        text: miniCard.pl ? (miniCard.pl.nowArtist || qsTr("Now playing")) : ""
                        font.family: Theme.font; font.pixelSize: 11; color: Theme.dim
                        elide: Text.ElideRight
                    }
                }
                Rectangle {
                    x: 4
                    width: parent.width - 8
                    height: 3; radius: 1.5
                    color: Theme.track
                    Rectangle {
                        height: parent.height; radius: 1.5
                        width: miniCard.pl && miniCard.pl.dur > 0 ? parent.width * Math.min(1, miniCard.pl.pos / miniCard.pl.dur) : 0
                        color: Theme.accent
                    }
                }
                RowLayout {
                    width: parent.width
                    spacing: 2
                    AppButton {
                        kind: "ghost"; compact: true
                        implicitWidth: 30; implicitHeight: 30
                        iconName: "skipPrev"; iconSize: 16
                        visible: miniCard.pl !== null && (miniCard.pl.series || miniCard.pl.queued)
                        enabled: miniCard.pl !== null && miniCard.pl.canPrev
                        opacity: enabled ? 1 : 0.35
                        Accessible.name: qsTr("Previous")
                        onClicked: miniCard.pl.step(-1)          // a playlist steps in its own order
                    }
                    PauseButton {
                        objectName: "miniPause"
                        size: 32
                        media: true
                        off: miniCard.pl !== null && miniCard.pl.isPaused
                        Accessible.name: off ? qsTr("Play") : qsTr("Pause")
                        onClicked: miniCard.pl.togglePlay()
                    }
                    AppButton {
                        kind: "ghost"; compact: true
                        implicitWidth: 30; implicitHeight: 30
                        iconName: "skipNext"; iconSize: 16
                        visible: miniCard.pl !== null && (miniCard.pl.series || miniCard.pl.queued)
                        enabled: miniCard.pl !== null && miniCard.pl.canNext
                        opacity: enabled ? 1 : 0.35
                        Accessible.name: qsTr("Next")
                        onClicked: miniCard.pl.step(1)
                    }
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: miniCard.pl ? Theme.time(miniCard.pl.pos) : ""
                        font.family: Theme.mono; font.pixelSize: 10; color: Theme.faint
                        elide: Text.ElideRight
                    }
                    AppButton {
                        objectName: "miniOpen"
                        kind: "ghost"; compact: true
                        implicitWidth: 30; implicitHeight: 30
                        iconName: "full"; iconSize: 15
                        Accessible.name: qsTr("Back to the player")
                        onClicked: page.Window.window.miniPlayer = false
                    }
                    AppButton {
                        objectName: "miniClose"
                        kind: "ghost"; compact: true
                        implicitWidth: 30; implicitHeight: 30
                        iconName: "close"; iconSize: 15
                        Accessible.name: qsTr("Close")
                        onClicked: miniCard.pl.quit()
                    }
                }
            }
        }
        Flickable {
            id: sideFlick
            objectName: "sideScroll"
            anchors { left: parent.left; right: parent.right; top: sideTop.bottom; bottom: miniCard.visible ? miniCard.top : sideFoot.top; bottomMargin: 6 }
            contentWidth: width
            contentHeight: sideCol.implicitHeight + 12
            interactive: contentHeight > height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: sideFlick.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
            ColumnLayout {
                id: sideCol
                x: 16; y: 4
                width: sideFlick.width - 32
                height: Math.max(implicitHeight, sideFlick.height - 12)
                spacing: 4

                // "My library" with its + : add a video (a magnet link, a .torrent file, or files and folders on this PC) in a panel that slides open below
                Item {
                    Layout.fillWidth: true
                    Layout.bottomMargin: 4
                    implicitHeight: 26
                    SectionHead {
                        anchors { left: parent.left; leftMargin: 8; right: addBtn.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        text: qsTr("My library"); foldId: "library"
                    }
                    AbstractButton {
                        id: addBtn
                        objectName: "addVideoButton"
                        anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                        implicitWidth: 26; implicitHeight: 26
                        hoverEnabled: true
                        Accessible.name: qsTr("Add a video")
                        onClicked: page.openAdd()
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        background: Rectangle {
                            radius: 8
                            color: addPanel.open || addBtn.pressed ? Theme.primary
                                 : addBtn.hovered ? Qt.alpha(Theme.accent, 0.22) : Qt.alpha(Theme.accent, 0.12)
                            Behavior on color { ColorAnimation { duration: 120 } }
                        }
                        contentItem: Item {
                            Icon {
                                anchors.centerIn: parent
                                name: "plus"; size: 15; stroke: 2.4
                                color: addPanel.open || addBtn.pressed ? "white" : Theme.link
                                rotation: addPanel.open ? 45 : 0          // + turns into x while the panel is open
                                Behavior on rotation { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                            }
                        }
                    }
                }
                AddVideoPanel {
                    id: addPanel
                    objectName: "addVideoPanel"
                    Layout.fillWidth: true
                    errorText: page.errorText
                    onOpenTorrentFile: page.openTorrentFile()
                    onAddMedia: (folder) => page.addMedia(folder)
                }
                Fold {
                    open: page.isOpen("library")
                NavItem { iconName: "library"; text: qsTr("All videos"); count: page.count("all"); active: page.current &&  page.filter === "all"; onClicked: page.navigate("all") }
                NavItem { iconName: "down"; text: qsTr("Downloading"); count: page.count("downloading"); active: page.current &&  page.filter === "downloading"; onClicked: page.navigate("downloading") }
                NavItem { iconName: "share"; text: qsTr("Sharing"); count: page.count("sharing"); active: page.current &&  page.filter === "sharing"; onClicked: page.navigate("sharing") }
                NavItem { iconName: "done"; text: qsTr("Watched"); count: page.count("watched"); active: page.current &&  page.filter === "watched"; onClicked: page.navigate("watched") }
                NavItem { objectName: "playlistsItem"; iconName: "playlist"; text: qsTr("Playlists"); count: page.playlistCount; onClicked: page.openPlaylists() }
                }
                // TMSP Deck: a compact card of its own (the Online card's look). One row: the phones as small stacked tiles
                // (a dot each: green online, accent watching, red blocked), "x of y online" over the members by role, and
                // the pair QR. While a phone watches, a slim strip under it: the title and what this PC sends the phones.
                // The card opens the Phones page; no phone yet: it opens Pair.
                // "Phones" with its QR: pair a phone (the + of My library, in the same place)
                Item {
                    Layout.fillWidth: true
                    Layout.topMargin: 18
                    implicitHeight: 26
                    SectionHead {
                        anchors { left: parent.left; leftMargin: 8; right: pairBtn.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        text: qsTr("Phones"); foldId: "phones"
                    }
                    AbstractButton {
                        id: pairBtn
                        objectName: "pairPhoneButton"
                        anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                        implicitWidth: 26; implicitHeight: 26
                        hoverEnabled: true
                        Accessible.name: qsTr("Pair a phone")
                        onClicked: page.openPhones(true)
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        background: Rectangle {
                            radius: 8
                            color: pairBtn.pressed ? Theme.primary : pairBtn.hovered ? Qt.alpha(Theme.accent, 0.22) : Qt.alpha(Theme.accent, 0.12)
                            Behavior on color { ColorAnimation { duration: 120 } }
                        }
                        contentItem: Item {
                            Icon { anchors.centerIn: parent; name: "qr"; size: 14; stroke: 2.2; color: pairBtn.pressed ? "white" : Theme.link }
                        }
                    }
                }
                Fold {
                    open: page.isOpen("phones")
                AbstractButton {
                    id: phonesCard
                    objectName: "phonesCard"
                    readonly property var phones: deck.phones
                    readonly property var watching: phones.filter((p) => p.watching)
                    readonly property int nOnline: phones.filter((p) => p.online).length
                    readonly property int nRemote: phones.filter((p) => p.role === "remote").length
                    readonly property int nBlocked: phones.filter((p) => p.block).length
                    readonly property real rate: watching.reduce((a, p) => a + (p.rate || 0), 0)
                    function dotOf(p) { return p.block ? Theme.err : p.watching ? Theme.accent : p.online ? Theme.green : Theme.faint }
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                    implicitHeight: phonesCol.implicitHeight + 20
                    hoverEnabled: true
                    padding: 0
                    Accessible.name: phones.length ? qsTr("See the phones") : qsTr("Pair a phone")
                    onClicked: page.openPhones(!phones.length)
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Rectangle {
                        radius: 14
                        color: phonesCard.hovered ? Qt.tint(Theme.card, Theme.hover) : Theme.card
                        border.width: 1
                        border.color: phonesCard.hovered ? Qt.alpha(Theme.accent, 0.45) : Theme.line
                        Behavior on border.color { ColorAnimation { duration: 150 } }
                    }
                    contentItem: Item {
                        Column {
                            id: phonesCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10; leftMargin: 12; rightMargin: 8 }
                            spacing: 8
                            Item {
                                width: parent.width; height: 38
                                // the members: one round tile per phone, stacked
                                Row {
                                    id: faces
                                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                    spacing: -12
                                    Repeater {
                                        model: phonesCard.phones.length ? phonesCard.phones.slice(0, 4) : [null]
                                        delegate: Rectangle {
                                            required property var modelData
                                            required property int index
                                            z: 10 - index
                                            readonly property bool apple: !!modelData && modelData.kind === "ios"
                                            readonly property bool on: !!modelData && modelData.online && !modelData.block
                                            width: 34; height: 34; radius: 17
                                            color: Theme.card
                                            // the phone tiles in the app's colours (Theme.phoneHue: Android indigo, iPhone lavender); offline ones faded
                                            Rectangle {
                                                anchors { fill: parent; margins: 2 }
                                                radius: width / 2
                                                id: face
                                                readonly property color hue: Theme.phoneHue(parent.apple)
                                                readonly property bool lit: !!modelData && parent.on
                                                gradient: Gradient {
                                                    orientation: Gradient.Vertical
                                                    GradientStop { position: 0; color: !modelData ? Qt.alpha(Theme.accent, 0.16) : Qt.tint(Theme.card, Qt.alpha(face.hue, face.lit ? (Theme.dark ? 0.34 : 0.22) : 0.10)) }
                                                    GradientStop { position: 1; color: !modelData ? Qt.alpha(Theme.accent, 0.10) : Qt.tint(Theme.card, Qt.alpha(face.hue, face.lit ? (Theme.dark ? 0.16 : 0.10) : 0.05)) }
                                                }
                                                Rectangle {      // a thin ring in its colour on the lit ones
                                                    visible: face.lit
                                                    anchors.fill: parent
                                                    radius: width / 2
                                                    color: "transparent"
                                                    border.width: 1; border.color: Qt.alpha(face.hue, Theme.dark ? 0.45 : 0.32)
                                                }
                                                Icon {
                                                    anchors.centerIn: parent
                                                    name: !modelData ? "qr" : /ipad|tab/i.test(modelData.model || "") ? "tablet"
                                                          : modelData.kind === "ios" ? "iphone" : modelData.kind === "android" ? "android" : "phone"
                                                    size: 15; stroke: 2.1
                                                    color: !modelData ? Theme.link : modelData.block ? Theme.err : face.lit ? Theme.phoneInk(face.hue) : Qt.alpha(face.hue, 0.55)
                                                }
                                            }
                                            Rectangle {      // its state
                                                visible: !!modelData
                                                anchors { right: parent.right; bottom: parent.bottom; rightMargin: 0; bottomMargin: 0 }
                                                width: 11; height: 11; radius: 6
                                                color: modelData ? phonesCard.dotOf(modelData) : "transparent"
                                                border.width: 2; border.color: Theme.card
                                            }
                                        }
                                    }
                                    Rectangle {
                                        visible: phonesCard.phones.length > 4
                                        width: 34; height: 34; radius: 17
                                        color: Theme.card
                                        Rectangle {
                                            anchors { fill: parent; margins: 2 }
                                            radius: width / 2
                                            color: Qt.alpha(Theme.accent, 0.12)
                                            Text {
                                                anchors.centerIn: parent
                                                text: "+" + (phonesCard.phones.length - 4)
                                                font.family: Theme.font; font.pixelSize: 11; font.weight: Font.Bold; color: Theme.link
                                            }
                                        }
                                    }
                                }
                                Column {
                                    anchors { left: faces.right; leftMargin: 12; right: parent.right; verticalCenter: parent.verticalCenter }
                                    spacing: 2
                                    Row {
                                        visible: phonesCard.phones.length > 0
                                        spacing: 5
                                        Text {
                                            anchors.baseline: onlineWord.baseline
                                            text: phonesCard.nOnline + "/" + phonesCard.phones.length
                                            font.family: Theme.font; font.pixelSize: 15; font.weight: Font.Bold; color: Theme.text
                                            font.features: { "tnum": 1 }
                                        }
                                        Text {
                                            id: onlineWord
                                            text: qsTr("online")
                                            font.family: Theme.font; font.pixelSize: 11; color: Theme.dim
                                        }
                                    }
                                    Text {
                                        width: parent.width
                                        visible: !phonesCard.phones.length
                                        text: qsTr("Pair a phone")
                                        font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.link
                                        elide: Text.ElideRight
                                    }
                                    // members by role: icons and numbers only
                                    Row {
                                        visible: phonesCard.phones.length > 0
                                        spacing: 10
                                        Repeater {
                                            model: [["eye", phonesCard.phones.length - phonesCard.nRemote, Theme.dim],
                                                    ["remote", phonesCard.nRemote, phonesCard.nRemote ? Theme.amber : Theme.dim],
                                                    ["block", phonesCard.nBlocked, Theme.err]]
                                            delegate: Row {
                                                required property var modelData
                                                required property int index
                                                visible: index < 2 || modelData[1] > 0
                                                spacing: 3
                                                Icon { anchors.verticalCenter: parent.verticalCenter; name: modelData[0]; size: 11; stroke: 2.2; color: modelData[2] }
                                                Text {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: modelData[1]
                                                    font.family: Theme.mono; font.pixelSize: 11; color: modelData[2]
                                                }
                                            }
                                        }
                                    }
                                    Text {
                                        width: parent.width
                                        visible: !phonesCard.phones.length
                                        text: qsTr("Watch this PC's videos on it")
                                        font.family: Theme.font; font.pixelSize: 11; color: Theme.dim
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                            // now watching: only while a phone plays something
                            Rectangle {
                                visible: phonesCard.watching.length > 0
                                width: parent.width - 4
                                height: 28; radius: 8
                                color: Qt.alpha(Theme.accent, 0.10)
                                Icon {
                                    id: nowIcon
                                    anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                                    name: "play"; size: 11; stroke: 2.2; color: Theme.link
                                }
                                Text {
                                    anchors { left: nowIcon.right; leftMargin: 6; right: nowRate.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                    text: phonesCard.watching.length === 1 ? phonesCard.watching[0].watching
                                          : qsTr("%1 phones watching").arg(phonesCard.watching.length)
                                    font.family: Theme.font; font.pixelSize: 12; font.weight: Font.Medium; color: Theme.link
                                    elide: Text.ElideRight
                                }
                                Text {
                                    id: nowRate
                                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                    text: Theme.rate(phonesCard.rate)
                                    font.family: Theme.mono; font.pixelSize: 11; color: Theme.dim
                                }
                            }
                        }
                    }
                }

                }
                // Link: a group of its own, like Phones (เฮีย 2026-12-12: it does what Phones does, for browsers). The card
                // opens the Link page; the count is who is here now of the members, while Link is on.
                SectionLabel { text: qsTr("Link"); foldId: "link"; Layout.topMargin: 18 }
                Fold {
                    open: page.isOpen("link")
                    Rectangle {
                        objectName: "linkCard"
                        Layout.fillWidth: true
                        implicitHeight: 50
                        radius: 14
                        color: Theme.card
                        border.color: Theme.line
                        NavItem {
                            objectName: "linkItem"
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 4 }
                            iconName: "globe"
                            text: qsTr("Link members")
                            tail: deck.linkOn ? deck.linkMembers.filter((m) => m.online).length + "/" + deck.linkMembers.length : ""
                            badge: deck.linkOn ? "" : qsTr("Off")
                            onClicked: page.openLinks()
                        }
                    }
                }

                // Watch together: Go live (TMSP Deck's live room) opens the console; a red LIVE tag while a room is on air
                SectionLabel { text: qsTr("Watch together"); foldId: "together"; Layout.topMargin: 18 }
                Fold {
                    open: page.isOpen("together")
                    Rectangle {
                        objectName: "togetherCard"
                        Layout.fillWidth: true
                        implicitHeight: 50
                        radius: 14
                        color: Theme.card
                        border.color: Theme.line
                        NavItem {
                            objectName: "goLiveItem"
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 4 }
                            iconName: "live"
                            text: qsTr("Go live")
                            onClicked: page.openLive()
                            Rectangle {
                                visible: !!deck.live.on
                                anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                width: liveTag.implicitWidth + 22; height: 20; radius: 10
                                color: Theme.live
                                Rectangle { x: 7; anchors.verticalCenter: parent.verticalCenter; width: 5; height: 5; radius: 3; color: "white" }
                                Text {
                                    id: liveTag
                                    x: 15; anchors.verticalCenter: parent.verticalCenter
                                    text: "LIVE"
                                    font.family: Theme.font; font.pixelSize: 10; font.weight: Font.ExtraBold; font.letterSpacing: 0.5
                                    color: "white"
                                }
                            }
                        }
                    }
                }

                // Publish ("Share a video", Soon) is hidden until publishing from the app exists (เฮีย, 2026-12-09);
                // its translations stay in tools/translations.py for when it comes back.

                Item { Layout.fillHeight: true }

                // This PC: its storage (the Online card has its own heading, Network)
                SectionLabel { text: qsTr("This PC"); foldId: "pc"; Layout.topMargin: 14 }
                Fold {
                    open: page.isOpen("pc")
                // Storage card (click: drive, folder and space limit)
                Rectangle {
                    id: storageCard
                    objectName: "storageCard"
                    readonly property real used: backend.totals.used || 0
                    readonly property real limit: backend.totals.storageLimit || 0
                    readonly property bool full: !!backend.totals.full
                    Layout.fillWidth: true
                    Layout.bottomMargin: 6
                    implicitHeight: storageCol.implicitHeight + 24
                    radius: 14
                    color: storageHover.hovered ? Theme.card2 : Theme.card
                    border.color: storageCard.full ? Theme.amberDot : storageHover.hovered ? Theme.accent : Theme.line
                    HoverHandler { id: storageHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: page.openStorage() }
                    Column {
                        id: storageCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12; leftMargin: 14; rightMargin: 14 }
                        spacing: 7
                        RowLayout {
                            width: parent.width
                            spacing: 8
                            Icon { name: "folder"; size: 15; color: storageCard.full ? Theme.amberDot : Theme.dim }
                            Text {
                                Layout.fillWidth: true
                                text: qsTr("Storage")
                                font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
                            }
                            Text {
                                text: storageCard.limit > 0 ? qsTr("%1 of %2").arg(Theme.bytes(storageCard.used)).arg(Theme.bytes(storageCard.limit))
                                                            : Theme.bytes(storageCard.used)
                                font.family: Theme.font; font.pixelSize: 11; color: Theme.dim; font.features: { "tnum": 1 }
                            }
                        }
                        Rectangle {
                            visible: storageCard.limit > 0
                            width: parent.width; height: 4; radius: 2; color: Theme.track
                            Rectangle {
                                height: parent.height; radius: 2
                                width: parent.width * Math.min(1, storageCard.used / Math.max(1, storageCard.limit))
                                color: storageCard.full || storageCard.used > storageCard.limit * 0.9 ? Theme.amberDot : Theme.accent
                            }
                        }
                        Text {
                            width: parent.width
                            text: storageCard.full ? qsTr("Limit reached · downloads paused")
                                : (storageCard.limit > 0 ? "" : qsTr("No limit") + " · ")
                                  + qsTr("%1 free on %2").arg(Theme.bytes(Math.max(0, backend.totals.free || 0)))
                                        .arg(((backend.totals.downloadDir || "").match(/^[A-Za-z]:/) || ["/"])[0].toUpperCase())
                            font.family: Theme.font; font.pixelSize: 11
                            color: storageCard.full ? Theme.amber : Theme.faint
                            elide: Text.ElideRight
                        }
                    }
                }
                // AI control (AiDialog.qml): an assistant on this PC, over MCP. One line: its state says the level
                Rectangle {
                    id: aiCard
                    objectName: "aiCard"
                    readonly property bool live: ai.state === "on"
                    Layout.fillWidth: true
                    Layout.bottomMargin: 6
                    implicitHeight: 42
                    radius: 14
                    color: aiHover.hovered ? Theme.card2 : Theme.card
                    border.color: aiHover.hovered ? Theme.accent : Theme.line
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("AI control")
                    Accessible.onPressAction: page.openAi()
                    HoverHandler { id: aiHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: page.openAi() }
                    RowLayout {
                        anchors { fill: parent; leftMargin: 14; rightMargin: 14 }
                        spacing: 8
                        Icon { name: "sparkle"; size: 15; color: aiCard.live ? Theme.accent : Theme.dim }
                        Text {
                            Layout.fillWidth: true
                            text: qsTr("AI control")
                            font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
                            elide: Text.ElideRight
                        }
                        Rectangle { visible: aiCard.live; width: 7; height: 7; radius: 4; color: Theme.green }
                        Text {
                            text: ai.state === "busy" ? qsTr("No port") : !aiCard.live ? qsTr("Off")
                                : ai.access === "look" ? qsTr("Look only") : ai.access === "manage" ? qsTr("Manage") : qsTr("Play")
                            font.family: Theme.font; font.pixelSize: 11
                            color: ai.state === "busy" ? Theme.amber : Theme.dim
                        }
                    }
                }

                }
                SectionLabel { text: qsTr("Network"); foldId: "network"; Layout.topMargin: 14 }
                Fold {
                    open: page.isOpen("network")
                // Online card. Two clear targets, no click on the card itself: the peers chip opens the Peers page, the
                // speeds and limits (and the gauge in the corner) open the speed limits.
                Rectangle {
                    id: onlineCard
                    objectName: "onlineCard"
                    function openLimits() { limitMenu.popup(onlineCard, 0, -limitMenu.implicitHeight - 8) }
                    function openPeers() { page.openPeers() }
                    Layout.fillWidth: true
                    implicitHeight: onlineCol.implicitHeight + 24
                    radius: 14
                    color: Theme.card
                    border.color: backend.allPaused ? Qt.alpha(Theme.amber, 0.5) : Theme.line
                    Behavior on border.color { ColorAnimation { duration: 200 } }
                    // header / the peers (a full-width row: opens the Peers page) / the two speeds (equal tiles, each with
                    // its limit: open the speed limits) / the reach warning. The card itself opens nothing.
                    Column {
                        id: onlineCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                        spacing: 8
                        // the control row: status on the left; the speed limits and the big stop / start button on the right
                        Item {
                            width: parent.width; height: 34
                            readonly property bool off: backend.allPaused
                            Rectangle {
                                id: statusDot
                                anchors { left: parent.left; leftMargin: 4; verticalCenter: parent.verticalCenter }
                                width: 8; height: 8; radius: 4
                                color: backend.allPaused ? Theme.amberDot : Theme.green
                                Behavior on color { ColorAnimation { duration: 200 } }
                                Rectangle {     // a soft halo
                                    anchors.centerIn: parent; width: 16; height: 16; radius: 8; z: -1
                                    color: Qt.alpha(parent.color, 0.18)
                                }
                            }
                            Column {
                                anchors { left: statusDot.right; leftMargin: 10; right: controls.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                spacing: 0
                                Text {
                                    width: parent.width
                                    text: backend.allPaused ? qsTr("Sharing paused") : qsTr("Online")
                                    font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold
                                    color: backend.allPaused ? Theme.amber : Theme.text
                                    fontSizeMode: Text.HorizontalFit; minimumPixelSize: 11      // long languages shrink a little
                                    elide: Text.ElideRight
                                }
                                Text {
                                    width: parent.width
                                    visible: backend.allPaused
                                    text: qsTr("Downloads too")
                                    font.family: Theme.font; font.pixelSize: 11; color: Theme.dim
                                    elide: Text.ElideRight
                                }
                            }
                            Row {
                                id: controls
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                spacing: 4
                                AppButton {
                                    id: speedBtn
                                    objectName: "speedLimitsButton"
                                    anchors.verticalCenter: parent.verticalCenter
                                    kind: "ghost"; compact: true; implicitWidth: 30; implicitHeight: 30
                                    iconName: "speed"; iconSize: 15
                                    ink: (backend.totals.downLimit || backend.totals.upLimit) ? Theme.accent : Theme.faint
                                    Accessible.name: qsTr("Speed limits")
                                    onClicked: onlineCard.openLimits()
                                }
                                // stop / start everything: every video's download and upload (the session pauses, as in
                                // the tray; videos paused one by one stay paused). Paused: solid amber with a slow ring
                                PauseButton {
                                    id: pauseAllBtn
                                    objectName: "pauseAllButton"
                                    anchors.verticalCenter: parent.verticalCenter
                                    off: backend.allPaused
                                    pulse: true
                                    Accessible.name: off ? qsTr("Resume sharing") : qsTr("Pause sharing")
                                    onClicked: backend.setAllPaused(!off)
                                }
                            }
                        }
                        AbstractButton {
                            id: peersChip
                            opacity: backend.allPaused ? 0.5 : 1
                            Behavior on opacity { NumberAnimation { duration: 200 } }
                            objectName: "onlinePeersChip"
                            width: parent.width
                            implicitHeight: 48
                            hoverEnabled: true
                            padding: 0
                            Accessible.name: qsTr("See the peers")
                            onClicked: onlineCard.openPeers()
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            background: Rectangle {
                                radius: 11
                                color: Qt.alpha(Theme.accent, peersChip.pressed ? 0.22 : peersChip.hovered ? 0.16 : 0.09)
                                border.width: 1
                                border.color: Qt.alpha(Theme.accent, peersChip.hovered ? 0.5 : 0.22)
                                Behavior on color { ColorAnimation { duration: 120 } }
                            }
                            contentItem: Item {
                                Rectangle {
                                    id: peersIcon
                                    anchors { left: parent.left; leftMargin: 9; verticalCenter: parent.verticalCenter }
                                    width: 30; height: 30; radius: 15
                                    color: Qt.alpha(Theme.accent, 0.18)
                                    Icon { anchors.centerIn: parent; name: "users"; size: 15; stroke: 2; color: Theme.link }
                                }
                                Column {
                                    anchors { left: peersIcon.right; leftMargin: 10; right: peersArrow.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                    spacing: 1
                                    Text {
                                        width: parent.width
                                        text: qsTr("%n peer(s)", "", backend.totals.peers || 0)
                                        font.family: Theme.font; font.pixelSize: 14; font.weight: Font.DemiBold; color: Theme.link
                                        font.features: { "tnum": 1 }
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        width: parent.width
                                        visible: (backend.totals.peers || 0) > 0
                                        text: qsTr("%1 sending · %2 getting").arg(backend.totals.sending || 0).arg(backend.totals.receiving || 0)
                                        font.family: Theme.font; font.pixelSize: 11; color: Theme.dim
                                        elide: Text.ElideRight
                                    }
                                }
                                Icon {
                                    id: peersArrow
                                    anchors { right: parent.right; rightMargin: 10 + (peersChip.hovered ? -2 : 0); verticalCenter: parent.verticalCenter }
                                    name: "chevron"; size: 14; stroke: 2.2; color: Theme.link
                                    opacity: peersChip.hovered ? 1 : 0.55
                                    Behavior on anchors.rightMargin { NumberAnimation { duration: 120 } }
                                }
                            }
                        }
                        Row {
                            id: speedZone
                            opacity: backend.allPaused ? 0.5 : 1
                            Behavior on opacity { NumberAnimation { duration: 200 } }
                            objectName: "onlineSpeedZone"
                            width: parent.width
                            spacing: 8
                            SpeedTile {
                                width: (parent.width - parent.spacing) / 2
                                onClicked: onlineCard.openLimits()
                                icon: "down"; ink: Theme.link; wash: Theme.accentSoft
                                rate: backend.totals.down || 0
                                limit: (backend.totals.downLimit || 0) > 0 ? qsTr("Limit") + " " + Theme.rate(backend.totals.downLimit) : qsTr("No limit")
                                limited: (backend.totals.downLimit || 0) > 0
                            }
                            SpeedTile {
                                width: (parent.width - parent.spacing) / 2
                                onClicked: onlineCard.openLimits()
                                icon: "up"; ink: Theme.greenInk; wash: Theme.greenSoft
                                rate: backend.totals.up || 0
                                limit: page.uploadOff ? qsTr("Off") : (backend.totals.upLimit || 0) > 0 ? qsTr("Limit") + " " + Theme.rate(backend.totals.upLimit) : qsTr("No limit")
                                limited: (backend.totals.upLimit || 0) !== 0
                            }
                        }
                        // nobody on the internet can connect to us (engine/reach.py): say so, click for why and what to do
                        Rectangle {
                            id: reachRow
                            objectName: "reachWarning"
                            visible: backend.totals.reach === "blocked"
                            width: parent.width
                            implicitHeight: reachText.implicitHeight + 12
                            radius: 8
                            color: reachHover.hovered ? Qt.darker(Theme.amberSoft, 1.08) : Theme.amberSoft
                            HoverHandler { id: reachHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: reachPop.open() }
                            Icon {
                                id: reachIcon
                                anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                                name: "alert"; size: 14; color: Theme.amber
                            }
                            Text {
                                id: reachText
                                anchors { left: reachIcon.right; leftMargin: 6; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                text: qsTr("Others can't connect to you")
                                font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.amber
                                elide: Text.ElideRight
                            }
                            Popup {
                                id: reachPop
                                objectName: "reachPopup"
                                popupType: page.popupKind
                                x: reachRow.width + 30; y: reachRow.height + 12 - height   // beside the sidebar, over the page
                                width: 320
                                padding: 16
                                background: Rectangle { radius: 14; color: Theme.card; border.color: Theme.line }
                                readonly property string why: backend.totals.reachWhy || "blocked"
                                readonly property int port: backend.totals.port || 6881
                                contentItem: Column {
                                    spacing: 10
                                    Row {
                                        spacing: 8
                                        Icon { name: "alert"; size: 16; color: Theme.amber; anchors.verticalCenter: parent.verticalCenter }
                                        Text {
                                            text: qsTr("Others can't connect to you")
                                            font.family: Theme.font; font.pixelSize: 14; font.weight: Font.DemiBold; color: Theme.text
                                        }
                                    }
                                    Text {
                                        width: 288
                                        wrapMode: Text.Wrap
                                        font.family: Theme.font; font.pixelSize: 12; color: Theme.dim; lineHeight: 1.25
                                        text: (reachPop.why === "cgnat"
                                               ? qsTr("Your internet provider shares one address between many homes (CGNAT), so computers on the internet can't start a connection to you.")
                                               : reachPop.why === "router"
                                               ? qsTr("Your router didn't open a port for the app, so computers on the internet can't start a connection to you.")
                                               : qsTr("Something between you and the internet turns away connections to you: a firewall, or a second router in front of yours."))
                                              + "

    " + qsTr("Videos still download, but you share only with peers you connect to yourself. When they all have the video already, nothing goes up.")
                                    }
                                    Text {
                                        width: 288
                                        wrapMode: Text.Wrap
                                        font.family: Theme.font; font.pixelSize: 12; color: Theme.text; lineHeight: 1.25
                                        text: reachPop.why === "cgnat"
                                              ? qsTr("To fix it, ask your internet provider for a public IP address. Peers on IPv6 can still reach you if your router lets them.")
                                              : reachPop.why === "router"
                                              ? qsTr("To fix it, turn on UPnP in your router's settings, or forward port %1 (TCP and UDP) to this computer.").arg(reachPop.port)
                                              : qsTr("To fix it, allow the app in your firewall, or forward port %1 (TCP and UDP) to this computer.").arg(reachPop.port)
                                    }
                                    AppButton {
                                        anchors.right: parent.right
                                        kind: "soft"; compact: true
                                        text: qsTr("Got it")
                                        onClicked: reachPop.close()
                                    }
                                }
                            }
                        }
                    }
                }

                }
            }
        }
    }

    // Speed limits, opened from the Online card (the player's drawer has the same menu)
    readonly property bool uploadOff: (backend.totals.upLimit || 0) < 0
    function limitName(v) { return limitMenu.limitName(v) }
    LimitMenu { id: limitMenu; popupType: page.popupKind }

    // One speed on the Online card: icon on its colour, the speed, its limit under it; click: the speed limits
    component SpeedTile: Rectangle {
        id: tile
        property string icon
        property color ink
        property color wash
        property real rate
        property string limit
        property bool limited
        signal clicked()
        implicitHeight: 52
        radius: 11
        color: tileHover.hovered ? Theme.hover : "transparent"
        border.width: 1
        border.color: tileHover.hovered ? Qt.alpha(tile.ink, 0.45) : Theme.line
        Behavior on color { ColorAnimation { duration: 120 } }
        HoverHandler { id: tileHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: tile.clicked() }
        Rectangle {
            id: tileIcon
            anchors { left: parent.left; leftMargin: 7; top: parent.top; topMargin: 9 }
            width: 17; height: 17; radius: 5
            color: tile.wash
            Icon { anchors.centerIn: parent; name: tile.icon; size: 11; stroke: 2.4; color: tile.ink }
        }
        Text {
            anchors { left: tileIcon.right; leftMargin: 5; right: parent.right; rightMargin: 4; verticalCenter: tileIcon.verticalCenter }
            text: Theme.rate(tile.rate)
            font.family: Theme.mono; font.pixelSize: 12; font.weight: Font.Medium; color: Theme.text
            elide: Text.ElideRight
        }
        Text {
            anchors { left: parent.left; leftMargin: 8; right: parent.right; rightMargin: 4; bottom: parent.bottom; bottomMargin: 8 }
            text: tile.limit
            font.family: Theme.font; font.pixelSize: 11; color: tile.limited ? Theme.link : Theme.faint
            elide: Text.ElideRight
        }
    }

    // A group header: an accent bar, the name in small capitals, and a hairline that fades out to the right.
    component SectionHead: RowLayout {
        id: head
        property string text
        property string foldId: ""           // set: the name folds and opens its group
        spacing: 8
        Accessible.role: Accessible.Button
        Accessible.name: text
        Accessible.onPressAction: if (foldId) page.toggleFold(foldId)
        TapHandler { enabled: head.foldId !== ""; onTapped: page.toggleFold(head.foldId) }
        HoverHandler { id: headHover; enabled: head.foldId !== ""; cursorShape: Qt.PointingHandCursor }
        Rectangle {
            implicitWidth: 3; implicitHeight: 12; radius: 1.5
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.primaryTop }
                GradientStop { position: 1; color: Theme.primaryBottom }
            }
        }
        Text {
            text: head.text
            font.family: Theme.font; font.pixelSize: 11; font.weight: Font.Bold
            font.letterSpacing: 1.3; font.capitalization: Font.AllUppercase
            color: Theme.dim
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.alpha(Theme.accent, 0.35) }
                GradientStop { position: 1; color: Qt.alpha(Theme.accent, 0) }
            }
        }
        Icon {
            visible: head.foldId !== ""
            name: "chevron"; size: 12
            color: headHover.hovered ? Theme.accent : Theme.faint
            rotation: page.isOpen(head.foldId) ? 90 : 0
            Behavior on rotation { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        }
    }

    // A group's body: slides shut and open under its name
    component Fold: Item {
        id: fold
        property bool open: true
        default property alias content: foldCol.data
        Layout.fillWidth: true
        implicitHeight: open ? foldCol.implicitHeight : 0
        visible: implicitHeight > 0.5
        clip: implicitHeight < foldCol.implicitHeight - 0.5
        Behavior on implicitHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        ColumnLayout {
            id: foldCol
            width: fold.width
            spacing: 4
        }
    }

    component SectionLabel: SectionHead {
        Layout.fillWidth: true
        Layout.leftMargin: 8
        Layout.rightMargin: 4
        Layout.bottomMargin: 6
    }

    component NavItem: AbstractButton {
        id: nav
        property string iconName: ""
        property int count: -1
        property string badge: ""
        property string tail: ""             // in place of the count: "1/3"
        property bool active: false
        Layout.fillWidth: true
        implicitHeight: 42
        hoverEnabled: true
        opacity: enabled ? 1 : 0.6
        background: Rectangle {
            radius: 11
            color: nav.active ? Theme.card2 : nav.hovered ? Theme.hover : "transparent"
            border.width: nav.active ? 1 : 0
            border.color: Theme.line
        }
        contentItem: RowLayout {
            spacing: 11
            anchors.leftMargin: 8
            anchors.rightMargin: 10
            anchors.fill: parent
            Rectangle {
                width: 28; height: 28; radius: 8
                color: nav.active ? Theme.accentSoft : Theme.tile
                Icon { anchors.centerIn: parent; name: nav.iconName; size: 16; color: nav.active ? Theme.accent : Theme.dim }
            }
            Text {
                Layout.fillWidth: true
                text: nav.text
                elide: Text.ElideRight
                font.family: Theme.font; font.pixelSize: 14
                font.weight: nav.active ? Font.DemiBold : Font.Normal
                color: Theme.text
            }
            Text {
                visible: nav.count >= 0
                text: nav.count
                font.family: Theme.mono; font.pixelSize: 12; color: Theme.faint
            }
            Text {
                visible: nav.tail !== ""
                text: nav.tail
                font.family: Theme.mono; font.pixelSize: 12; color: Theme.faint
            }
            Rectangle {
                visible: nav.badge !== ""
                implicitWidth: badgeText.implicitWidth + 14; height: 20; radius: 10
                color: Theme.tile
                Text { id: badgeText; anchors.centerIn: parent; text: nav.badge; font.family: Theme.font; font.pixelSize: 11; color: Theme.dim }
            }
        }
    }


    component FootLink: AbstractButton {
        id: link
        implicitHeight: 26
        implicitWidth: linkText.implicitWidth
        hoverEnabled: true
        background: Item {}
        contentItem: Text {
            id: linkText
            text: link.text
            verticalAlignment: Text.AlignVCenter
            font.family: Theme.font; font.pixelSize: 11
            font.underline: link.hovered
            color: link.hovered ? Theme.accent : Theme.faint
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
    }
}
