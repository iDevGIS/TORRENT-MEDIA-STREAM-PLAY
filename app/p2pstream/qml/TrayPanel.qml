import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Window

// The tray icon's left-click panel (design board "03 System tray"): what the app is doing while its window is
// closed. tray.py calls showAt() with the icon's place on the screen; clicking anywhere else closes it.
Window {
    id: panel
    property var appWindow                       // Main.qml's window
    readonly property var lessons: backend.lessons
    readonly property var t: backend.totals
    readonly property var loading: lessons.filter(l => ["downloading", "metadata", "full", "checking", "moving"].indexOf(l.state) >= 0)
    readonly property var sharing: lessons.filter(l => l.state === "seeding")
    readonly property int maxLoading: 2
    readonly property int maxSharing: 3

    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.NoDropShadowWindowHint
    color: "transparent"
    width: 380
    height: body.implicitHeight
    title: appName

    // icon: the tray icon's rect; area: the screen's available rect (both in screen pixels, device-independent)
    function showAt(icon, area) {
        const cx = icon.x + icon.width / 2
        x = Math.round(Math.max(area.x + 8, Math.min(cx - width / 2, area.x + area.width - width - 8)))
        // the taskbar is on the side the icon is on: open away from it
        const below = icon.y < area.y + area.height / 2
        y = Math.round(below ? area.y + 12 : area.y + area.height - height - 12)
        show()
        raise()
        requestActivate()
    }
    onActiveChanged: if (!active) hide()
    Shortcut { sequence: "Esc"; onActivated: panel.hide() }

    function openApp() { hide(); backend.requestShow() }
    function two(n) { return n < 10 ? "0" + n : String(n) }

    KeptModel { id: loadRows }
    KeptModel { id: shareRows }
    onLoadingChanged: loadRows.sync(loading.slice(0, maxLoading), "id")
    onSharingChanged: shareRows.sync(sharing.slice(0, maxSharing), "id")
    Component.onCompleted: { loadRows.sync(loading.slice(0, maxLoading), "id"); shareRows.sync(sharing.slice(0, maxSharing), "id") }

    Rectangle {
        id: body
        anchors.fill: parent
        implicitHeight: col.implicitHeight
        radius: 16
        color: Theme.pop
        border.color: Theme.line
        clip: true

        ColumnLayout {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top }
            spacing: 0

            // -- header --------------------------------------------------------------------
            RowLayout {
                Layout.fillWidth: true
                Layout.margins: 16
                Layout.bottomMargin: 14
                spacing: 12
                Image { source: "logo.svg"; sourceSize: Qt.size(84, 84); Layout.preferredWidth: 42; Layout.preferredHeight: 42; smooth: true }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        Layout.fillWidth: true
                        text: appName
                        elide: Text.ElideRight
                        font.family: Theme.font; font.pixelSize: 15; font.weight: Font.Bold; color: Theme.text
                    }
                    RowLayout {
                        spacing: 6
                        Rectangle { width: 7; height: 7; radius: 3.5; color: backend.allPaused ? Theme.amberDot : Theme.green }
                        Text {
                            text: backend.allPaused ? qsTr("Sharing paused")
                                : (panel.sharing.length === 0 && panel.loading.length > 0
                                   ? qsTr("Downloading %n video(s)", "", panel.loading.length)
                                   : qsTr("Sharing %n video(s)", "", panel.sharing.length))
                                  + " · " + qsTr("%n peer(s) online", "", panel.t.peers || 0)
                            font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                        }
                    }
                }
                IconTile { iconName: "external"; tip: qsTr("Open %1").arg(appName); onClicked: panel.openApp() }
            }

            // -- a new version (only while one is found, downloading or ready): opens the Updates dialog
            AbstractButton {
                id: upd
                readonly property string st: updater.state
                visible: st === "available" || st === "downloading" || st === "ready"
                Layout.fillWidth: true
                Layout.leftMargin: 16; Layout.rightMargin: 16; Layout.bottomMargin: 12
                implicitHeight: 46
                hoverEnabled: true
                onClicked: { panel.hide(); backend.requestShow(); panel.appWindow.openUpdates() }
                background: Rectangle {
                    radius: 12
                    color: upd.hovered ? Qt.lighter(Theme.accentSoft, Theme.dark ? 1.15 : 0.98) : Theme.accentSoft
                    border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, upd.hovered ? 0.7 : 0.35)
                    // how far the download is (only while downloading)
                    Rectangle {
                        visible: upd.st === "downloading"
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 1; leftMargin: 12; rightMargin: 12; bottomMargin: 6 }
                        height: 3; radius: 1.5; color: Theme.track
                        Rectangle {
                            height: parent.height; radius: 1.5; color: Theme.accent
                            width: parent.width * Math.min(1, updater.done / Math.max(1, updater.total))
                            Behavior on width { NumberAnimation { duration: 200 } }
                        }
                    }
                }
                contentItem: RowLayout {
                    spacing: 10
                    Icon { Layout.leftMargin: 12; name: upd.st === "ready" ? "sparkle" : "update"; size: 16; color: Theme.accent }
                    Text {
                        Layout.fillWidth: true
                        text: upd.st === "ready" ? qsTr("Restart to update")
                            : upd.st === "downloading" ? qsTr("Downloading %1%").arg(Math.floor(100 * updater.done / Math.max(1, updater.total)))
                            : qsTr("Version %1 is available").arg(updater.version)
                        elide: Text.ElideRight
                        font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
                    }
                    Text {
                        Layout.rightMargin: 12
                        text: upd.st === "available" ? qsTr("Update now") : qsTr("Open")
                        font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.accent
                    }
                }
            }

            // -- speeds ----------------------------------------------------------------------
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 16; Layout.rightMargin: 16; Layout.bottomMargin: 12
                spacing: 8
                Stat { label: "↓ " + qsTr("Down"); value: Theme.rate(panel.t.down || 0) }
                Stat { label: "↑ " + qsTr("Up"); value: Theme.rate(panel.t.up || 0) }
                Stat { label: qsTr("Peers"); value: String(panel.t.peers || 0) }
            }

            // -- quick actions -----------------------------------------------------------------
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 12; Layout.rightMargin: 12; Layout.bottomMargin: 12
                spacing: 6
                Quick { iconName: "addVideo"; text: qsTr("Open video"); onClicked: { panel.openApp(); panel.appWindow.openTorrentFile() } }
                Quick {
                    iconName: "clipboard"; text: qsTr("Paste link")
                    onClicked: { panel.openApp(); panel.appWindow.openFromClipboard() }
                }
                Quick { iconName: "folder"; text: qsTr("Folder"); onClicked: { panel.hide(); backend.openDownloads() } }
                Quick { iconName: "settings"; text: qsTr("Storage"); onClicked: { panel.openApp(); panel.appWindow.openStorage() } }
            }

            // -- downloading -----------------------------------------------------------------
            Section { visible: panel.loading.length > 0; text: qsTr("Downloading") + (panel.loading.length > panel.maxLoading ? " · " + panel.loading.length : "") }
            Repeater {
                model: loadRows
                RowLayout {
                    required property int index
                    readonly property var l: panel.loading[index] || ({})
                    Layout.fillWidth: true
                    Layout.leftMargin: 16; Layout.rightMargin: 16; Layout.topMargin: 4; Layout.bottomMargin: 10
                    spacing: 12
                    Tile { lesson: l; n: index }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 5
                        Text { Layout.fillWidth: true; text: l.name || ""; elide: Text.ElideRight; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Medium; color: Theme.text }
                        Rectangle {
                            Layout.fillWidth: true
                            height: 4; radius: 2; color: Theme.track
                            Rectangle { height: parent.height; radius: 2; width: parent.width * Math.min(1, l.progress || 0); color: l.state === "full" ? Theme.err : Theme.amberDot }
                        }
                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: Math.floor((l.progress || 0) * 100) + "%"
                                  + (l.state === "full" ? " · " + qsTr("Storage limit reached")
                                     : l.episodes > 1 ? " · " + qsTr("Episode %1 of %2").arg(l.episodeNo).arg(l.episodes)
                                     : "")
                                  + (l.state === "downloading" ? " · ↓ " + Theme.rate(l.down || 0) : "")
                            font.family: Theme.font; font.pixelSize: 11; color: Theme.dim
                        }
                    }
                    AppButton {
                        kind: "primary"; compact: true; implicitHeight: 32
                        iconName: "play"; text: qsTr("Watch")
                        onClicked: { const id = l.id; panel.openApp(); backend.play(id) }
                    }
                }
            }

            // -- sharing ---------------------------------------------------------------------
            Section { visible: panel.sharing.length > 0; text: qsTr("Sharing with peers") + " · " + qsTr("%n video(s)", "", panel.sharing.length) }
            Repeater {
                model: shareRows
                RowLayout {
                    required property int index
                    readonly property var l: panel.sharing[index] || ({})
                    Layout.fillWidth: true
                    Layout.leftMargin: 16; Layout.rightMargin: 16; Layout.topMargin: 3; Layout.bottomMargin: 6
                    spacing: 12
                    Tile { lesson: l; n: index + panel.loading.length }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text { Layout.fillWidth: true; text: l.name || ""; elide: Text.ElideRight; font.family: Theme.font; font.pixelSize: 13; color: Theme.text }
                        Text {
                            text: qsTr("Shared %1").arg(Theme.bytes(l.uploaded || 0)) + " · " + qsTr("%n peer(s)", "", l.peers || 0)
                            font.family: Theme.font; font.pixelSize: 11; color: Theme.dim
                        }
                    }
                    Text { text: Theme.rate(l.up || 0); font.family: Theme.mono; font.pixelSize: 12; color: Theme.dim }
                }
            }
            Text {
                visible: panel.lessons.length === 0
                Layout.fillWidth: true
                Layout.margins: 16
                horizontalAlignment: Text.AlignHCenter
                text: qsTr("No videos yet. Open a magnet link or a .torrent file to start.")
                wrapMode: Text.Wrap
                font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
            }

            // -- footer ----------------------------------------------------------------------
            Rectangle {
                Layout.fillWidth: true
                Layout.topMargin: 8
                implicitHeight: 57
                color: Theme.side
                bottomLeftRadius: 16; bottomRightRadius: 16
                Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Theme.line }
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    anchors.topMargin: 11
                    spacing: 8
                    AppButton {
                        Layout.fillWidth: true
                        kind: "soft"; compact: true; implicitHeight: 36
                        iconName: backend.allPaused ? "share" : "pause"
                        text: backend.allPaused ? qsTr("Resume sharing") : qsTr("Pause sharing")
                        onClicked: backend.setAllPaused(!backend.allPaused)
                    }
                    IconTile {
                        iconName: "help"; tip: qsTr("Help"); bordered: true
                        onClicked: { panel.hide(); Qt.openUrlExternally("https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY#readme") }
                    }
                    // Close the window into the tray: the app keeps sharing (Quit is in the right-click menu)
                    IconTile {
                        iconName: "exit"; tip: qsTr("Close to tray"); bordered: true
                        onClicked: { panel.hide(); panel.appWindow.closeToTray() }
                    }
                }
            }
        }
    }

    component Section: Text {
        Layout.fillWidth: true
        topPadding: 12; bottomPadding: 6; leftPadding: 16; rightPadding: 16
        font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.3; color: Theme.dim
        Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Theme.line }
    }
    component Stat: Rectangle {
        property string label
        property string value
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: 50
        radius: 10
        color: Theme.tile
        Column {
            anchors { left: parent.left; leftMargin: 11; verticalCenter: parent.verticalCenter }
            spacing: 2
            Text { text: label; font.family: Theme.font; font.pixelSize: 11; color: Theme.dim }
            Text { text: value; font.family: Theme.mono; font.pixelSize: 14; color: Theme.text }
        }
    }
    component Quick: AbstractButton {
        id: q
        property string iconName
        Layout.fillWidth: true
        Layout.preferredWidth: 1          // four equal columns
        implicitHeight: 62
        hoverEnabled: true
        background: Rectangle { radius: 12; color: q.down ? Qt.darker(Theme.tile, 1.05) : q.hovered ? Qt.tint(Theme.tile, Theme.hover) : Theme.tile }
        // the Button stretches contentItem over the whole tile: centre the column in it (a bare Column sat at the top)
        contentItem: Item {
            Column {
                anchors.centerIn: parent
                spacing: 5
                Icon { anchors.horizontalCenter: parent.horizontalCenter; name: q.iconName; size: 20; color: Theme.text }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: q.text; font.family: Theme.font; font.pixelSize: 11; color: Theme.text }
            }
        }
    }
    component IconTile: AbstractButton {
        id: it
        property string iconName
        property string tip
        property bool bordered: false
        implicitWidth: 36; implicitHeight: 36
        hoverEnabled: true
        Accessible.name: tip
        ToolTip.visible: hovered && tip !== ""
        ToolTip.text: tip
        ToolTip.delay: 500
        background: Rectangle {
            radius: 10
            color: it.hovered ? Qt.tint(bordered ? Theme.pop : Theme.tile, Theme.hover) : bordered ? Theme.pop : Theme.tile
            border.width: bordered ? 1 : 0
            border.color: Theme.line
        }
        contentItem: Item { Icon { anchors.centerIn: parent; name: it.iconName; size: 17; color: Theme.text } }
    }
    component Tile: Rectangle {
        property var lesson
        property int n
        Layout.preferredWidth: 52; Layout.preferredHeight: 30
        radius: 6
        color: Theme.tones[n % 4]
        clip: true
        Image {
            anchors.fill: parent
            visible: status === Image.Ready
            source: lesson && lesson.thumb ? lesson.thumb : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize.width: 104
        }
        Text {
            visible: !(lesson && lesson.thumb)
            anchors { left: parent.left; bottom: parent.bottom; leftMargin: 5; bottomMargin: 1 }
            text: panel.two(lesson && lesson.episodes > 1 ? lesson.episodeNo : n + 1)
            font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Bold; color: Theme.dark ? "#ECEEF2" : "#1C2140"
        }
    }
}
