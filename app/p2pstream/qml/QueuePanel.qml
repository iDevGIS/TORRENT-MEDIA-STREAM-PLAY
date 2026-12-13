import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// The playlist that plays, in the player's drawer slot: its items in the order they play (shuffled or not), the one
// that plays marked, Shuffle and Repeat. A row plays that item. Data: backend.queue / queueItems().
Rectangle {
    id: panel
    property bool playing: false
    signal pick(int at)
    signal close()
    color: Theme.side

    readonly property var queue: backend.queue
    property var items: []
    function reload() { items = visible ? backend.queueItems() : [] }
    onItemsChanged: rows.sync(items.map((r) => ({ k: r.at + "|" + r.lid + ":" + r.file })), "k")
    KeptModel { id: rows }
    function showCurrent() {
        const k = items.findIndex((r) => r.at === queue.at)
        if (k >= 0) list.positionViewAtIndex(k, ListView.Contain)
    }
    onVisibleChanged: { reload(); if (visible) Qt.callLater(showCurrent) }
    Connections { target: backend; function onQueueChanged() { panel.reload(); if (panel.visible) Qt.callLater(panel.showCurrent) } }
    Timer { interval: 3000; repeat: true; running: panel.visible; onTriggered: panel.reload() }

    ColumnLayout {
        anchors { fill: parent; margins: 16 }
        spacing: 12
        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Rectangle {
                implicitWidth: 34; implicitHeight: 34; radius: 10; color: Qt.alpha(Theme.accent, 0.16)
                Icon { anchors.centerIn: parent; name: "playlist"; size: 18; color: Theme.accent }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                Text { Layout.fillWidth: true; text: panel.queue.name || qsTr("Playlist"); elide: Text.ElideRight; font.family: Theme.font; font.pixelSize: 16; font.weight: Font.Bold; color: Theme.text }
                Text { text: qsTr("%1 of %2").arg(panel.queue.no || 0).arg(panel.queue.count || 0); font.family: Theme.font; font.pixelSize: 12; color: Theme.dim }
            }
            AppButton { kind: "ghost"; compact: true; pill: true; iconName: "close"; Accessible.name: qsTr("Close"); onClicked: panel.close() }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Mode {
                Layout.fillWidth: true
                glyph: "shuffle"; lit: backend.queueShuffle
                text: qsTr("Shuffle")
                onClicked: backend.queueShuffle = !backend.queueShuffle
            }
            Mode {
                Layout.fillWidth: true
                glyph: backend.queueRepeat === "one" ? "repeatOne" : "repeat"; lit: backend.queueRepeat !== "off"
                text: backend.queueRepeat === "one" ? qsTr("Repeat one") : backend.queueRepeat === "all" ? qsTr("Repeat all") : qsTr("Repeat")
                onClicked: backend.queueRepeat = backend.queueRepeat === "off" ? "all" : backend.queueRepeat === "all" ? "one" : "off"
            }
        }
        // songs fade into each other (5 s); a video starts as it is
        Mode {
            Layout.fillWidth: true
            glyph: "crossfade"; lit: backend.crossfade > 0
            text: backend.crossfade > 0 ? qsTr("Crossfade songs · %1 s").arg(backend.crossfade) : qsTr("Crossfade songs")
            onClicked: backend.crossfade = backend.crossfade > 0 ? 0 : 5
        }
        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: rows
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: list.contentHeight > list.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff }
            delegate: AbstractButton {
                id: row
                required property int index
                readonly property var r: panel.items[index] || ({})
                readonly property bool now: r.at === panel.queue.at
                width: list.width - 12
                implicitHeight: 54
                hoverEnabled: true
                enabled: !r.gone
                opacity: r.gone ? 0.45 : 1
                Accessible.name: r.title || ""
                onClicked: if (!now) panel.pick(r.at)
                HoverHandler { cursorShape: row.now ? Qt.ArrowCursor : Qt.PointingHandCursor }
                background: Rectangle {
                    radius: 11
                    color: row.now ? Qt.alpha(Theme.accent, 0.14) : row.hovered ? Theme.hover : "transparent"
                }
                contentItem: RowLayout {
                    spacing: 10
                    Item {
                        Layout.leftMargin: 6
                        implicitWidth: row.r.music ? 40 : 64; implicitHeight: 40
                        PlaylistCover { anchors.fill: parent; covers: row.r.cover ? [row.r.cover] : []; music: !!row.r.music; tone: row.r.at || 0 }
                        Rectangle {
                            visible: row.now
                            anchors.fill: parent; radius: 6; color: Qt.rgba(0, 0, 0, 0.45)
                            Icon { anchors.centerIn: parent; name: panel.playing ? "pauseFill" : "play"; filled: true; size: 15; color: "white" }
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text { Layout.fillWidth: true; text: row.r.title || ""; elide: Text.ElideRight; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: row.now ? Theme.link : Theme.text }
                        Text { Layout.fillWidth: true; visible: text !== ""; text: row.r.gone ? qsTr("Not in the library any more") : (row.r.sub || ""); elide: Text.ElideRight; font.family: Theme.font; font.pixelSize: 12; color: Theme.dim }
                    }
                    Text {
                        Layout.rightMargin: 8
                        visible: (row.r.length || 0) > 0
                        text: Theme.time(row.r.length || 0)
                        font.family: Theme.mono; font.pixelSize: 11; color: Theme.dim
                    }
                }
            }
        }
    }

    component Mode: AbstractButton {
        id: mb
        property string glyph: ""
        property bool lit: false
        implicitHeight: 34
        hoverEnabled: true
        Accessible.name: text
        Accessible.checkable: true
        Accessible.checked: lit
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        background: Rectangle {
            radius: 10
            color: mb.lit ? Qt.alpha(Theme.accent, 0.18) : mb.hovered ? Qt.tint(Theme.card, Theme.hover) : Theme.card
            border.width: 1; border.color: mb.lit ? Qt.alpha(Theme.accent, 0.6) : Theme.line
        }
        contentItem: Item {
            Row {
                anchors.centerIn: parent
                spacing: 7
                Icon { anchors.verticalCenter: parent.verticalCenter; name: mb.glyph; size: 16; color: mb.lit ? Theme.link : Theme.dim }
                Text { anchors.verticalCenter: parent.verticalCenter; text: mb.text; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Medium; color: mb.lit ? Theme.link : Theme.text }
            }
        }
    }
}
