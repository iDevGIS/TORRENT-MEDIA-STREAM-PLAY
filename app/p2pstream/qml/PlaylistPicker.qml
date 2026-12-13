import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// Add to playlist: pick one of this PC's playlists, or name a new one, for a video (file -2: all of it, so a series'
// episodes and an album's tracks each go in), one episode or one track. One instance in Main (win.addToPlaylist).
Dialog {
    id: dlg
    property string lid: ""
    property int file: -2
    property string label: ""             // what is being added, in words
    property var lists: []
    parent: Overlay.overlay
    anchors.centerIn: parent
    modal: true
    width: 420
    padding: 22
    title: ""
    background: Rectangle { radius: 18; color: Theme.pop; border.color: Theme.line }

    function ask(lid, file, label) {
        dlg.lid = lid; dlg.file = file; dlg.label = label || ""
        lists = backend.playlists()
        nameField.text = ""
        open()
        if (!lists.length) nameField.forceActiveFocus()
    }
    function put(pid, name) {
        const n = backend.addToPlaylist(pid, lid, file)
        if (n > 0) backend.toast("info", qsTr("Added to “%1”").arg(name))
        else if (n === 0) backend.toast("info", qsTr("“%1” has it already").arg(name))
        else backend.toast("error", n === -1 ? qsTr("“%1” is full").arg(name) : qsTr("That can't go in a playlist yet. Try again once the video has started."))
        close()
    }
    function make() {
        const name = nameField.text.trim()
        if (!name) return
        const pid = backend.newPlaylist(name)
        if (pid) put(pid, name)
        else backend.toast("error", qsTr("There is no room for another playlist"))
    }

    contentItem: ColumnLayout {
        spacing: 12
        RowLayout {
            spacing: 10
            Rectangle {
                implicitWidth: 34; implicitHeight: 34; radius: 10; color: Qt.alpha(Theme.accent, 0.16)
                Icon { anchors.centerIn: parent; name: "playlist"; size: 18; color: Theme.accent }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                Text { text: qsTr("Add to playlist"); font.family: Theme.font; font.pixelSize: 17; font.weight: Font.Bold; color: Theme.text }
                Text {
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: dlg.label
                    elide: Text.ElideRight
                    font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                }
            }
        }
        ListView {
            id: view
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(contentHeight, 264)
            visible: dlg.lists.length > 0
            clip: true
            spacing: 4
            model: dlg.lists.length
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: view.contentHeight > view.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff }
            delegate: AbstractButton {
                id: row
                required property int index
                readonly property var p: dlg.lists[index] || ({})
                width: view.width - (view.contentHeight > view.height ? 12 : 0)
                implicitHeight: 52
                hoverEnabled: true
                Accessible.name: p.name || ""
                onClicked: dlg.put(p.id, p.name)
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                background: Rectangle {
                    radius: 12
                    color: row.hovered ? Theme.hover : "transparent"
                    border.width: 1; border.color: row.hovered ? Qt.alpha(Theme.accent, 0.45) : Theme.line
                }
                contentItem: RowLayout {
                    spacing: 10
                    PlaylistCover { Layout.leftMargin: 7; implicitWidth: 38; implicitHeight: 38; covers: row.p.covers || []; tone: row.index }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text { Layout.fillWidth: true; text: row.p.name || ""; elide: Text.ElideRight; font.family: Theme.font; font.pixelSize: 14; font.weight: Font.DemiBold; color: Theme.text }
                        Text { text: qsTr("%n item(s)", "", row.p.count || 0); font.family: Theme.font; font.pixelSize: 12; color: Theme.dim }
                    }
                    Icon { Layout.rightMargin: 12; name: "plus"; size: 15; stroke: 2.2; color: row.hovered ? Theme.accent : Theme.faint }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            TextField {
                id: nameField
                Layout.fillWidth: true
                implicitHeight: 38
                maximumLength: 60
                selectByMouse: true
                placeholderText: qsTr("A new playlist's name"); placeholderTextColor: Theme.faint
                color: Theme.text
                font.family: Theme.font; font.pixelSize: 14
                leftPadding: 12
                Accessible.name: qsTr("A new playlist's name")
                Keys.onReturnPressed: dlg.make()
                Keys.onEnterPressed: dlg.make()
                background: Rectangle { radius: 10; color: Theme.bg; border.width: 1; border.color: nameField.activeFocus ? Qt.alpha(Theme.accent, 0.55) : Theme.line }
            }
            AppButton {
                kind: "primary"; compact: true; iconName: "plus"
                enabled: nameField.text.trim() !== ""
                opacity: enabled ? 1 : 0.5
                text: qsTr("Create")
                onClicked: dlg.make()
            }
        }
        RowLayout {
            Layout.alignment: Qt.AlignRight
            AppButton { kind: "soft"; compact: true; text: qsTr("Cancel"); onClicked: dlg.close() }
        }
    }
}
