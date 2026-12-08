import QtQuick
import QtQuick.Controls.Basic

// Add a video: slides open under "My library" when its + is pressed (Sidebar.qml), and closes again the same way.
// A magnet link (the arrow opens what is typed, or the clipboard when the field is empty; a magnet already on the
// clipboard is filled in when it opens) or a .torrent file. Ctrl+V and dropping a .torrent work anywhere (Main).
Item {
    id: panel
    property bool open: false
    property var errorText: (code) => code    // the library page's wording for openSource's codes (from Main)
    signal openTorrentFile()

    implicitHeight: open ? card.height + 10 : 0
    Behavior on implicitHeight { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
    clip: true
    visible: implicitHeight > 0

    function submit() {
        const err = backend.openSource(field.text)
        if (err) { error.text = panel.errorText(err); field.forceActiveFocus() }
        else { field.text = ""; error.text = ""; panel.open = false }
    }
    onOpenChanged: {
        if (open) {
            const clip = (backend.clipboardText() || "").trim()
            if (!field.text && clip.toLowerCase().startsWith("magnet:")) field.text = clip
            field.forceActiveFocus()
            field.selectAll()
        } else {
            error.text = ""
            field.focus = false
        }
    }

    Rectangle {
        id: card
        objectName: "addMagnet"
        y: 2
        width: parent.width
        height: col.implicitHeight + 20
        radius: 14
        color: Qt.alpha(Theme.accent, Theme.dark ? 0.08 : 0.06)
        border.color: error.text ? Qt.alpha(Theme.err, 0.6) : Qt.alpha(Theme.accent, 0.3)
        // slides down a little and fades in as the space opens
        opacity: panel.open ? 1 : 0
        transform: Translate { y: panel.open ? 0 : -10; Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } } }
        Behavior on opacity { NumberAnimation { duration: 200 } }
        Behavior on border.color { ColorAnimation { duration: 120 } }

        Column {
            id: col
            x: 10; y: 10
            width: parent.width - 20
            spacing: 8
            // the magnet field and its arrow
            Rectangle {
                width: parent.width; height: 38
                radius: 10
                color: Theme.bg
                border.width: field.activeFocus ? 2 : 1
                border.color: error.text ? Theme.err : field.activeFocus ? Theme.accent : Theme.line
                Icon {
                    id: linkIcon
                    anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                    name: "link"; size: 14; color: field.activeFocus ? Theme.link : Theme.dim
                }
                TextField {
                    id: field
                    objectName: "addMagnetField"
                    anchors { left: linkIcon.right; leftMargin: 4; right: go.left; rightMargin: 2; verticalCenter: parent.verticalCenter }
                    placeholderText: qsTr("Paste a magnet link")
                    placeholderTextColor: Theme.faint
                    color: Theme.text
                    font.family: Theme.font; font.pixelSize: 12
                    background: Item {}
                    selectByMouse: true
                    Accessible.name: qsTr("Magnet link")
                    onAccepted: panel.submit()
                    onTextChanged: error.text = ""
                    Keys.onEscapePressed: panel.open = false
                }
                AbstractButton {
                    id: go
                    objectName: "addMagnetGo"
                    anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                    implicitWidth: 30; implicitHeight: 30
                    hoverEnabled: true
                    Accessible.name: qsTr("Open")
                    onClicked: {
                        if (!field.text) field.text = (backend.clipboardText() || "").trim()
                        panel.submit()
                    }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Rectangle {
                        radius: 8
                        gradient: Gradient {
                            GradientStop { position: 0; color: go.hovered ? Theme.primaryHover : Theme.primaryTop }
                            GradientStop { position: 1; color: go.hovered ? Theme.primaryHover : Theme.primaryBottom }
                        }
                        scale: go.pressed ? 0.92 : 1
                        Behavior on scale { NumberAnimation { duration: 90 } }
                    }
                    contentItem: Item { Icon { anchors.centerIn: parent; name: "arrow"; size: 14; stroke: 2.2; color: "white" } }
                }
            }
            Text {
                id: error
                objectName: "addMagnetError"
                width: parent.width
                leftPadding: 2
                visible: text.length > 0
                wrapMode: Text.Wrap
                font.family: Theme.font; font.pixelSize: 11; color: Theme.err
            }
            // or a .torrent file: the same width as the field
            AbstractButton {
                id: file
                objectName: "addTorrentFile"
                width: parent.width; height: 34
                hoverEnabled: true
                onClicked: { panel.open = false; panel.openTorrentFile() }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                background: Rectangle {
                    radius: 10
                    color: file.pressed ? Qt.alpha(Theme.accent, 0.2) : file.hovered ? Qt.alpha(Theme.accent, 0.13) : "transparent"
                    border.color: file.hovered ? Qt.alpha(Theme.accent, 0.5) : Qt.alpha(Theme.accent, 0.25)
                    Behavior on color { ColorAnimation { duration: 120 } }
                }
                contentItem: Item {
                    Row {
                        anchors.centerIn: parent
                        spacing: 7
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: "file"; size: 14; color: Theme.link }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTr("Open .torrent")
                            font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.link
                        }
                    }
                }
            }
        }
    }
}
