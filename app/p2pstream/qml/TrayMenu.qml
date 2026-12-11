import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Window

// The tray icon's right-click menu, drawn like design board 03b (a native QMenu has no header or icons).
// tray.py calls showAt() with the mouse position; it closes on a pick, Esc, or a click anywhere else.
Window {
    id: menu
    property var appWindow
    readonly property var last: {
        for (const l of backend.lessons) if (l.last_opened > 0) return l
        return null
    }

    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.NoDropShadowWindowHint
    color: "transparent"
    width: 300
    height: body.implicitHeight
    title: appName

    function showAt(pos, area) {
        x = Math.round(Math.max(area.x + 4, Math.min(pos.x - width, area.x + area.width - width - 4)))
        const up = pos.y > area.y + area.height / 2      // taskbar at the bottom: open upwards
        y = Math.round(up ? Math.max(area.y + 4, pos.y - height) : Math.min(pos.y, area.y + area.height - height - 4))
        show()
        raise()
        requestActivate()
    }
    onActiveChanged: if (!active) hide()
    Shortcut { sequence: "Esc"; onActivated: menu.hide() }

    function pick(fn) { hide(); fn() }
    function inWindow(fn) { hide(); backend.requestShow(); fn() }

    Rectangle {
        id: body
        anchors.fill: parent
        implicitHeight: col.implicitHeight + 10
        radius: 8
        color: Theme.pop
        border.color: Theme.line

        ColumnLayout {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 5 }
            spacing: 0

            // header: what the app is doing
            RowLayout {
                Layout.fillWidth: true
                Layout.margins: 8
                Layout.bottomMargin: 6
                spacing: 10
                Image { source: "logo.svg"; sourceSize: Qt.size(56, 56); Layout.preferredWidth: 28; Layout.preferredHeight: 28; smooth: true }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Text { Layout.fillWidth: true; text: appName; elide: Text.ElideRight; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Bold; color: Theme.text }
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: backend.allPaused ? qsTr("Sharing paused")
                            : "↓ " + Theme.rate(backend.totals.down || 0) + " · ↑ " + Theme.rate(backend.totals.up || 0)
                              + " · " + qsTr("%n peer(s)", "", backend.totals.peers || 0)
                        font.family: Theme.font; font.pixelSize: 11; color: Theme.dim
                    }
                }
            }
            Item_ { iconName: "screen"; text: qsTr("Open %1").arg(appName); bold: true; onClicked: menu.pick(() => backend.requestShow()) }
            Item_ {
                visible: menu.last !== null
                iconName: "play"
                text: menu.last ? qsTr("Continue: %1 · %2%").arg(menu.last.title || menu.last.name).arg(Math.floor((menu.last.progress || 0) * 100)) : ""
                onClicked: { const id = menu.last.id; menu.inWindow(() => backend.play(id)) }
            }
            Item_ { iconName: "addVideo"; text: qsTr("Open a video…"); onClicked: menu.inWindow(() => menu.appWindow.openTorrentFile()) }
            Item_ { iconName: "clipboard"; text: qsTr("Open magnet link from clipboard"); onClicked: menu.inWindow(() => menu.appWindow.openFromClipboard()) }
            Sep {}
            Item_ {
                iconName: "share"; text: qsTr("Share videos with peers"); ticked: !backend.allPaused
                onClicked: menu.pick(() => backend.setAllPaused(!backend.allPaused))
            }
            Item_ {
                iconName: "pin"; text: qsTr("Always on top"); ticked: backend.alwaysOnTop
                onClicked: menu.pick(() => backend.alwaysOnTop = !backend.alwaysOnTop)
            }
            Item_ { iconName: "settings"; text: qsTr("Storage…"); onClicked: menu.inWindow(() => menu.appWindow.openStorage()) }
            Item_ { iconName: "folder"; text: qsTr("Open downloads folder"); onClicked: menu.pick(() => backend.openDownloads()) }
            Sep {}
            Item_ {
                visible: updater.state === "available" || updater.state === "downloading" || updater.state === "ready"
                iconName: "update"; accent: true
                text: updater.state === "ready" ? qsTr("Restart to update") : qsTr("Update to %1").arg(updater.version)
                onClicked: menu.inWindow(() => menu.appWindow.openUpdates())
            }
            Item_ { iconName: "heart"; text: qsTr("About %1").arg(appName); onClicked: menu.inWindow(() => menu.appWindow.openAbout()) }
            Item_ { iconName: "power"; text: qsTr("Quit %1").arg(appName); danger: true; onClicked: menu.pick(() => backend.requestQuit()) }
        }
    }

    component Sep: Rectangle { Layout.fillWidth: true; Layout.leftMargin: 8; Layout.rightMargin: 8; Layout.topMargin: 4; Layout.bottomMargin: 4; height: 1; color: Theme.line }
    component Item_: AbstractButton {
        id: mi
        property string iconName
        property bool bold: false
        property bool danger: false
        property bool ticked: false
        property bool accent: false
        Layout.fillWidth: true
        implicitHeight: 30
        hoverEnabled: true
        background: Rectangle { radius: 6; color: mi.hovered ? Theme.accentSoft : "transparent" }
        contentItem: RowLayout {
            spacing: 10
            Icon { Layout.leftMargin: 10; name: mi.iconName; size: 15; color: mi.danger ? Theme.err : mi.hovered || mi.accent ? Theme.accent : Theme.dim }
            Text {
                Layout.fillWidth: true
                text: mi.text
                elide: Text.ElideRight
                font.family: Theme.font; font.pixelSize: 13; font.weight: mi.bold ? Font.Bold : Font.Normal
                color: mi.danger ? Theme.err : mi.accent ? Theme.accent : Theme.text
            }
            Icon { Layout.rightMargin: 10; visible: mi.ticked; name: "check"; size: 14; stroke: 2.4; color: Theme.accent }
        }
    }
}
