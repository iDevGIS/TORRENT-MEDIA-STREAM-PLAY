import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// Playlists: this PC's own lists of things to play (videos, single episodes, single songs, mixed as you like).
// A page of its own like Phones (Main.playlistsOpen; from the sidebar's Playlists row). The lists on the left, the
// picked one's items on the right: play from any row, drag a row by its handle to move it, take one out.
// Things go in from a video's menu and a track's card (Add to playlist: PlaylistPicker). Under this PC's own lists are
// the phones' and browsers' (From others): they play here, and only their owner changes them (playlists.py).
Rectangle {
    id: page
    color: Theme.bg
    property var appWindow: null
    signal back()

    property var lists: []                 // this PC's own
    property var shared: []                // the others', each with `by`
    readonly property var all: lists.concat(shared)
    property string selId: ""
    property var items: []
    property bool renaming: false
    readonly property var sel: all.find((p) => p.id === selId) || null
    readonly property bool mine: !!sel && !sel.other
    readonly property var queue: backend.queue
    readonly property bool playingThis: !!sel && queue.id === sel.id
    readonly property real total: items.reduce((a, r) => a + (r.length || 0), 0)
    readonly property int rowH: 58

    function reload() {
        lists = backend.playlists()
        shared = backend.sharedPlaylists()
        if (!all.find((p) => p.id === selId)) selId = all.length ? all[0].id : ""
        items = selId ? backend.playlistItems(selId) : []
    }
    onSelIdChanged: { renaming = false; items = selId ? backend.playlistItems(selId) : []; view.contentY = 0 }
    onItemsChanged: rows.sync(items.map((r, i) => ({ k: i + "|" + r.lid + ":" + r.file })), "k")
    KeptModel { id: rows }
    Component.onCompleted: reload()
    Connections { target: backend; function onPlaylistsChanged() { page.reload() } }
    // what is downloaded, and lengths, come in as the videos do
    Timer { interval: 3000; repeat: true; running: page.visible && page.selId !== "" && page.dragFrom < 0; onTriggered: page.items = backend.playlistItems(page.selId) }

    function make() {
        const name = newField.text.trim()
        if (!name) return
        const pid = backend.newPlaylist(name)
        if (!pid) { backend.toast("error", qsTr("There is no room for another playlist")); return }
        newField.text = ""
        selId = pid
    }
    function play(at) {
        if (backend.playPlaylist(selId, at)) page.back()
        else backend.toast("error", qsTr("Nothing in this playlist can play now"))
    }
    function byText(p) { return qsTr("by %1").arg(p.by || qsTr("someone else")) }
    function summary() {
        const n = qsTr("%n item(s)", "", items.length)
        return total > 0 ? n + " · " + Theme.time(total) : n
    }
    function stateText(r) {
        return r.gone ? qsTr("Not in the library any more") : r.ready ? "" : qsTr("Not downloaded yet: it plays as it comes")
    }

    // dragging a row by its handle: dragFrom = the row, dragTo = where it would land
    property int dragFrom: -1
    property int dragTo: -1
    property real dragY: 0                 // the pointer in the list's view, for scrolling at its edges
    function dragMove(y) {
        dragY = y
        dragTo = Math.max(0, Math.min(items.length - 1, Math.floor((y + view.contentY) / rowH)))
    }
    function dragEnd() {
        const a = dragFrom, b = dragTo
        dragFrom = -1; dragTo = -1
        if (a >= 0 && b >= 0 && a !== b) backend.movePlaylistItem(selId, a, b)
    }
    Timer {
        interval: 16; repeat: true
        running: page.dragFrom >= 0 && (page.dragY < 30 || page.dragY > view.height - 30)
        onTriggered: {
            const max = Math.max(0, view.contentHeight - view.height)
            view.contentY = Math.max(0, Math.min(max, view.contentY + (page.dragY < 30 ? -9 : 9)))
            page.dragMove(page.dragY)
        }
    }

    Shortcut { sequence: "Esc"; enabled: page.visible && !confirmDelete.visible; onActivated: page.renaming ? page.renaming = false : page.back() }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // ---- the top bar
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 64
            color: Theme.side
            Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Theme.line }
            RowLayout {
                anchors { fill: parent; leftMargin: 18; rightMargin: 18 }
                spacing: 14
                Button {
                    id: backBtn
                    objectName: "playlistsBack"
                    implicitHeight: 36
                    leftPadding: 5; rightPadding: 15; topPadding: 0; bottomPadding: 0
                    hoverEnabled: true
                    text: qsTr("Back")
                    Accessible.name: text
                    onClicked: page.back()
                    contentItem: Row {
                        spacing: 9
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 26; height: 26; radius: 13
                            color: backBtn.hovered ? Theme.accent : Qt.alpha(Theme.accent, 0.16)
                            Icon { anchors.centerIn: parent; name: "back"; size: 15; stroke: 2.2; color: backBtn.hovered ? "white" : Theme.accent }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: backBtn.text
                            font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
                        }
                    }
                    background: Rectangle {
                        radius: height / 2
                        color: backBtn.hovered ? Qt.tint(Theme.card, Theme.hover) : Theme.card
                        border.width: 1
                        border.color: backBtn.hovered || backBtn.visualFocus ? Qt.alpha(Theme.accent, 0.55) : Theme.line
                    }
                }
                Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 26; color: Theme.line }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text { text: qsTr("Playlists"); font.family: Theme.font; font.pixelSize: 15; font.weight: Font.DemiBold; color: Theme.text }
                    Text {
                        Layout.fillWidth: true
                        text: qsTr("%n playlist(s)", "", page.all.length) + " · " + qsTr("everyone sees them all; only its owner changes one")
                        font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                        elide: Text.ElideRight
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            // ---- the lists
            Rectangle {
                Layout.preferredWidth: 300
                Layout.fillHeight: true
                color: Theme.side
                Rectangle { anchors { top: parent.top; bottom: parent.bottom; right: parent.right } width: 1; color: Theme.line }
                ColumnLayout {
                    anchors { fill: parent; margins: 14 }
                    spacing: 10
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        TextField {
                            id: newField
                            objectName: "newPlaylistField"
                            Layout.fillWidth: true
                            implicitHeight: 38
                            maximumLength: 60
                            selectByMouse: true
                            placeholderText: qsTr("A new playlist's name"); placeholderTextColor: Theme.faint
                            color: Theme.text
                            font.family: Theme.font; font.pixelSize: 13
                            leftPadding: 12
                            Accessible.name: qsTr("A new playlist's name")
                            Keys.onReturnPressed: page.make()
                            Keys.onEnterPressed: page.make()
                            background: Rectangle { radius: 10; color: Theme.card; border.width: 1; border.color: newField.activeFocus ? Qt.alpha(Theme.accent, 0.55) : Theme.line }
                        }
                        AppButton {
                            kind: "primary"; compact: true; iconName: "plus"
                            implicitWidth: 38
                            enabled: newField.text.trim() !== ""
                            opacity: enabled ? 1 : 0.5
                            Accessible.name: qsTr("Create")
                            onClicked: page.make()
                        }
                    }
                    ListView {
                        id: listView
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: 4
                        model: page.all.length
                        boundsBehavior: Flickable.StopAtBounds
                        delegate: Column {
                          id: cell
                          required property int index
                          width: listView.width
                          Text {      // over the first of the others' lists
                              visible: cell.index === page.lists.length
                              leftPadding: 8; topPadding: cell.index > 0 ? 12 : 4; bottomPadding: 8
                              text: qsTr("From others")
                              font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.dim
                          }
                          AbstractButton {
                            id: lrow
                            readonly property int index: cell.index
                            readonly property var p: page.all[index] || ({})
                            readonly property bool on: p.id === page.selId
                            width: cell.width
                            implicitHeight: 60
                            hoverEnabled: true
                            Accessible.name: p.name || ""
                            onClicked: page.selId = p.id
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            background: Rectangle {
                                radius: 13
                                color: lrow.on ? Qt.alpha(Theme.accent, 0.14) : lrow.hovered ? Theme.hover : "transparent"
                                border.width: 1; border.color: lrow.on ? Qt.alpha(Theme.accent, 0.5) : "transparent"
                            }
                            contentItem: RowLayout {
                                spacing: 11
                                PlaylistCover { Layout.leftMargin: 8; implicitWidth: 44; implicitHeight: 44; covers: lrow.p.covers || []; tone: lrow.index }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    Text { Layout.fillWidth: true; text: lrow.p.name || ""; elide: Text.ElideRight; font.family: Theme.font; font.pixelSize: 14; font.weight: Font.DemiBold; color: Theme.text }
                                    Text { Layout.fillWidth: true; elide: Text.ElideRight; text: qsTr("%n item(s)", "", lrow.p.count || 0) + (lrow.p.other ? " · " + page.byText(lrow.p) : ""); font.family: Theme.font; font.pixelSize: 12; color: Theme.dim }
                                }
                                Rectangle {
                                    visible: page.queue.id === lrow.p.id
                                    Layout.rightMargin: 10
                                    implicitWidth: nowText.implicitWidth + 16; implicitHeight: 22; radius: 11
                                    color: Qt.alpha(Theme.green, 0.16)
                                    Text { id: nowText; anchors.centerIn: parent; text: qsTr("Playing"); font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.green }
                                }
                            }
                          }
                        }
                    }
                }
            }

            // ---- the picked list
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                // nothing yet
                ColumnLayout {
                    anchors.centerIn: parent
                    visible: !page.sel
                    width: Math.min(420, parent.width - 60)
                    spacing: 10
                    PlaylistCover { Layout.alignment: Qt.AlignHCenter; implicitWidth: 76; implicitHeight: 76 }
                    Text { Layout.alignment: Qt.AlignHCenter; text: qsTr("Make your first playlist"); font.family: Theme.font; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.text }
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        text: qsTr("Name it on the left. Then put videos, single episodes or single songs in it from their menus (Add to playlist), from any album or series, in the order you like.")
                        font.family: Theme.font; font.pixelSize: 13; color: Theme.dim
                    }
                }

                ColumnLayout {
                    anchors { fill: parent; margins: 22 }
                    visible: !!page.sel
                    spacing: 16

                    // its head: picture, name, what is in it, and how it plays
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 18
                        PlaylistCover { implicitWidth: 104; implicitHeight: 104; covers: page.sel ? page.sel.covers : []; tone: Math.max(0, page.all.indexOf(page.sel)) }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            Text { text: qsTr("PLAYLIST"); font.family: Theme.font; font.pixelSize: 11; font.weight: Font.Bold; font.letterSpacing: 1.2; color: Theme.accent }
                            Text {
                                Layout.fillWidth: true
                                visible: !page.renaming
                                text: page.sel ? page.sel.name : ""
                                elide: Text.ElideRight
                                font.family: Theme.font; font.pixelSize: 26; font.weight: Font.Bold; color: Theme.text
                            }
                            TextField {
                                id: renameField
                                visible: page.renaming
                                Layout.fillWidth: true
                                Layout.maximumWidth: 460
                                implicitHeight: 40
                                maximumLength: 60
                                selectByMouse: true
                                color: Theme.text
                                font.family: Theme.font; font.pixelSize: 18; font.weight: Font.DemiBold
                                leftPadding: 12
                                Accessible.name: qsTr("Playlist name")
                                function save() { if (text.trim()) backend.renamePlaylist(page.selId, text); page.renaming = false }
                                Keys.onReturnPressed: save()
                                Keys.onEnterPressed: save()
                                Keys.onEscapePressed: page.renaming = false
                                onVisibleChanged: if (visible) { text = page.sel ? page.sel.name : ""; selectAll(); forceActiveFocus() }
                                background: Rectangle { radius: 10; color: Theme.card; border.width: 1; border.color: Qt.alpha(Theme.accent, 0.55) }
                            }
                            Text { Layout.fillWidth: true; elide: Text.ElideRight; text: page.summary() + (page.sel && page.sel.other ? " · " + page.byText(page.sel) : ""); font.family: Theme.font; font.pixelSize: 13; color: Theme.dim }
                            RowLayout {
                                Layout.topMargin: 4
                                spacing: 8
                                AppButton {
                                    objectName: "playlistPlay"
                                    kind: "primary"; compact: true; iconName: "play"
                                    enabled: page.items.length > 0
                                    opacity: enabled ? 1 : 0.5
                                    text: qsTr("Play")
                                    onClicked: page.play(-1)
                                }
                                ModeButton {
                                    glyph: "shuffle"; lit: backend.queueShuffle
                                    text: qsTr("Shuffle")
                                    onClicked: backend.queueShuffle = !backend.queueShuffle
                                }
                                ModeButton {
                                    glyph: backend.queueRepeat === "one" ? "repeatOne" : "repeat"; lit: backend.queueRepeat !== "off"
                                    text: backend.queueRepeat === "one" ? qsTr("Repeat one") : backend.queueRepeat === "all" ? qsTr("Repeat all") : qsTr("Repeat")
                                    onClicked: backend.queueRepeat = backend.queueRepeat === "off" ? "all" : backend.queueRepeat === "all" ? "one" : "off"
                                }
                                FadeStepper {}
                                Item { implicitWidth: 6 }
                                AppButton { visible: page.mine && !page.renaming; kind: "ghost"; compact: true; iconName: "edit"; text: qsTr("Rename"); onClicked: page.renaming = true }
                                AppButton { visible: page.renaming; kind: "soft"; compact: true; iconName: "check"; text: qsTr("Save"); onClicked: renameField.save() }
                                AppButton { visible: page.mine; kind: "ghost"; compact: true; iconName: "trash"; text: qsTr("Delete"); onClicked: confirmDelete.open() }
                            }
                        }
                    }

                    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.line }

                    // an empty list
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: page.items.length === 0
                        Item { Layout.fillHeight: true }
                        Text { Layout.alignment: Qt.AlignHCenter; text: qsTr("Nothing in it yet"); font.family: Theme.font; font.pixelSize: 16; font.weight: Font.DemiBold; color: Theme.text }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.maximumWidth: 420
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.Wrap
                            text: qsTr("In the library, open a video's menu and pick Add to playlist. In the player, a track's or an episode's card has it too.")
                            font.family: Theme.font; font.pixelSize: 13; color: Theme.dim
                        }
                        Item { Layout.fillHeight: true }
                    }

                    ListView {
                        id: view
                        objectName: "playlistItems"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: page.items.length > 0
                        clip: true
                        model: rows
                        boundsBehavior: Flickable.StopAtBounds
                        interactive: page.dragFrom < 0
                        ScrollBar.vertical: ScrollBar { policy: view.contentHeight > view.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff }
                        delegate: Item {
                            id: row
                            required property int index
                            readonly property var r: page.items[index] || ({})
                            readonly property bool now: page.playingThis && page.queue.at === index
                            readonly property bool moving: page.dragFrom === index
                            width: view.width - 14
                            height: page.rowH
                            opacity: moving ? 0.45 : r.gone ? 0.5 : 1
                            Rectangle {
                                anchors { fill: parent; topMargin: 2; bottomMargin: 2 }
                                radius: 12
                                color: row.now ? Qt.alpha(Theme.accent, 0.13) : rowHover.hovered && page.dragFrom < 0 ? Theme.hover : "transparent"
                            }
                            // where the dragged row would land
                            Rectangle {
                                visible: page.dragFrom >= 0 && page.dragTo === row.index && page.dragTo !== page.dragFrom
                                anchors { left: parent.left; right: parent.right }
                                y: page.dragTo > page.dragFrom ? parent.height - 1 : -1
                                height: 2; radius: 1; color: Theme.accent
                            }
                            HoverHandler { id: rowHover }
                            TapHandler { onDoubleTapped: if (!row.r.gone) page.play(row.index) }
                            RowLayout {
                                anchors { fill: parent; leftMargin: 4; rightMargin: 8 }
                                spacing: 10
                                // the handle
                                Item {
                                    visible: page.mine
                                    implicitWidth: 26; implicitHeight: 40
                                    Accessible.name: qsTr("Move")
                                    Icon { anchors.centerIn: parent; name: "grip"; size: 16; stroke: 2.6; color: grip.pressed ? Theme.accent : rowHover.hovered ? Theme.dim : Theme.faint; opacity: rowHover.hovered || grip.pressed ? 1 : 0.5 }
                                    MouseArea {
                                        id: grip
                                        anchors.fill: parent
                                        enabled: page.items.length > 1
                                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                        preventStealing: true
                                        onPressed: (m) => { page.dragFrom = row.index; page.dragMove(mapToItem(view, m.x, m.y).y) }
                                        onPositionChanged: (m) => { if (pressed) page.dragMove(mapToItem(view, m.x, m.y).y) }
                                        onReleased: page.dragEnd()
                                        onCanceled: { page.dragFrom = -1; page.dragTo = -1 }
                                    }
                                }
                                Text {
                                    Layout.preferredWidth: 26
                                    horizontalAlignment: Text.AlignRight
                                    visible: !row.now
                                    text: row.index + 1
                                    font.family: Theme.mono; font.pixelSize: 12; color: Theme.faint
                                }
                                Icon { Layout.preferredWidth: 26; visible: row.now; name: "play"; filled: true; size: 13; color: Theme.accent }
                                PlaylistCover {
                                    implicitWidth: row.r.music ? 42 : 68; implicitHeight: 42
                                    covers: row.r.cover ? [row.r.cover] : []
                                    music: !!row.r.music
                                    tone: row.index
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    Text {
                                        Layout.fillWidth: true
                                        text: row.r.title || (row.r.gone ? qsTr("A video that is gone") : "")
                                        elide: Text.ElideRight
                                        font.family: Theme.font; font.pixelSize: 14; font.weight: Font.DemiBold
                                        color: row.now ? Theme.link : Theme.text
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        visible: text !== ""
                                        text: [row.r.sub, page.stateText(row.r)].filter((x) => x).join(" · ")
                                        elide: Text.ElideRight
                                        font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                                    }
                                }
                                Text {
                                    visible: (row.r.length || 0) > 0
                                    text: Theme.time(row.r.length || 0)
                                    font.family: Theme.mono; font.pixelSize: 12; color: Theme.dim
                                }
                                AppButton {
                                    visible: !row.r.gone
                                    opacity: rowHover.hovered ? 1 : 0
                                    kind: "soft"; compact: true; pill: true; iconName: "play"; iconSize: 14
                                    Accessible.name: qsTr("Play")
                                    onClicked: page.play(row.index)
                                }
                                AppButton {
                                    visible: page.mine
                                    opacity: rowHover.hovered ? 1 : 0.35
                                    kind: "ghost"; compact: true; pill: true; iconName: "close"; iconSize: 14
                                    Accessible.name: qsTr("Take out of the playlist")
                                    onClicked: backend.removeFromPlaylist(page.selId, row.index)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Shuffle / Repeat: a pill that is lit while the mode is on
    component ModeButton: AbstractButton {
        id: mb
        property string glyph: ""
        property bool lit: false
        implicitHeight: 34
        implicitWidth: mbRow.implicitWidth + 26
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
                id: mbRow
                anchors.centerIn: parent
                spacing: 7
                Icon { anchors.verticalCenter: parent.verticalCenter; name: mb.glyph; size: 16; color: mb.lit ? Theme.link : Theme.dim }
                Text { anchors.verticalCenter: parent.verticalCenter; text: mb.text; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Medium; color: mb.lit ? Theme.link : Theme.text }
            }
        }
    }

    Dialog {
        id: confirmDelete
        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        width: 420
        padding: 22
        title: ""
        background: Rectangle { radius: 18; color: Theme.pop; border.color: Theme.line }
        contentItem: ColumnLayout {
            spacing: 12
            Text { text: qsTr("Delete this playlist?"); font.family: Theme.font; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.text }
            Text {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("“%1” goes. The videos in it stay in your library.").arg(page.sel ? page.sel.name : "")
                font.family: Theme.font; font.pixelSize: 14; color: Theme.dim
            }
            RowLayout {
                Layout.topMargin: 8
                Layout.alignment: Qt.AlignRight
                spacing: 8
                AppButton { kind: "soft"; compact: true; text: qsTr("Cancel"); onClicked: confirmDelete.close() }
                AppButton {
                    kind: "primary"; danger: true; compact: true; iconName: "trash"; text: qsTr("Delete")
                    onClicked: { confirmDelete.close(); backend.deletePlaylist(page.selId) }
                }
            }
        }
    }
}
