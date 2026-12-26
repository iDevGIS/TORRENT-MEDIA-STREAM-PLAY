import QtQuick
import QtQuick.Controls.Basic

// Add a video: slides open under "My library" when its + is pressed (Sidebar.qml), and closes again the same way.
// A magnet link (the arrow opens what is typed, or the clipboard when the field is empty; a magnet already on the
// clipboard is filled in when it opens) or a .torrent file. Ctrl+V and dropping a .torrent work anywhere (Main).
// Under them, without a torrent: files or a folder on this PC, and the media folders the library follows.
Item {
    id: panel
    property bool open: false
    property var errorText: (code) => code    // the library page's wording for openSource's codes (from Main)
    signal openTorrentFile()
    signal addMedia(bool folder)
    property var folders: []
    property string asking: ""                // the folder whose "remove?" is showing
    function refresh() { folders = backend.mediaFolders() }
    Timer { interval: 1000; repeat: true; running: panel.open; triggeredOnStart: true; onTriggered: panel.refresh() }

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
            asking = ""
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
            Pill {
                objectName: "addTorrentFile"
                width: parent.width
                iconName: "file"; text: qsTr("Open .torrent")
                onClicked: { panel.open = false; panel.openTorrentFile() }
            }
            // the user's own files: no torrent
            Item {
                width: parent.width; height: 18
                Text {
                    id: ownHead
                    anchors { left: parent.left; leftMargin: 2; bottom: parent.bottom }
                    text: qsTr("From this PC, no torrent")
                    font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.dim
                }
            }
            Row {
                width: parent.width
                spacing: 8
                Pill {
                    objectName: "addMediaFiles"
                    width: (parent.width - 8) / 2
                    iconName: "film"; text: qsTr("Files")
                    onClicked: { panel.open = false; panel.addMedia(false) }
                }
                Pill {
                    objectName: "addMediaFolder"
                    width: (parent.width - 8) / 2
                    iconName: "folder"; text: qsTr("Folder")
                    onClicked: panel.addMedia(true)
                }
            }
            // the folders the library follows: how many videos came from each, and a way out
            Repeater {
                model: panel.folders.length
                Item {
                    id: row
                    required property int index
                    readonly property var f: panel.folders[index] || ({})
                    readonly property bool ask: panel.asking !== "" && panel.asking === f.path
                    width: col.width
                    height: 34
                    Icon {
                        id: fIcon
                        anchors { left: parent.left; leftMargin: 4; verticalCenter: parent.verticalCenter }
                        name: row.f.state === "away" ? "alert" : "folder"; size: 14
                        color: row.f.state === "away" ? Theme.amber : Theme.dim
                    }
                    Column {
                        anchors { left: fIcon.right; leftMargin: 8; right: acts.left; rightMargin: 4; verticalCenter: parent.verticalCenter }
                        Text {
                            width: parent.width
                            text: row.ask ? qsTr("Take it out?") : row.f.name || ""
                            elide: Text.ElideMiddle
                            font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.text
                        }
                        Text {
                            width: parent.width
                            text: row.ask ? qsTr("The files stay")
                                : row.f.state === "away" ? qsTr("Not there now")
                                : row.f.state === "looking" && !row.f.count ? qsTr("Looking…")
                                : qsTr("%n item(s)", "", row.f.count || 0)
                            elide: Text.ElideRight
                            font.family: Theme.font; font.pixelSize: 10; color: row.f.state === "away" && !row.ask ? Theme.amber : Theme.dim
                        }
                    }
                    Row {
                        id: acts
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        AppButton {
                            visible: row.ask
                            kind: "ghost"; compact: true; implicitWidth: 28; implicitHeight: 28
                            iconName: "check"; ink: Theme.err
                            Accessible.name: qsTr("Remove from library")
                            onClicked: { const p = row.f.path; panel.asking = ""; backend.removeMediaFolder(p); panel.refresh() }
                        }
                        AppButton {
                            kind: "ghost"; compact: true; implicitWidth: 28; implicitHeight: 28
                            iconName: "close"
                            Accessible.name: row.ask ? qsTr("Cancel") : qsTr("Remove from library")
                            onClicked: panel.asking = row.ask ? "" : row.f.path
                        }
                    }
                }
            }
            Text {
                width: parent.width
                leftPadding: 2
                visible: panel.folders.length > 0
                text: qsTr("New files in these folders show up by themselves. Phones and Link members see them too.")
                wrapMode: Text.Wrap
                font.family: Theme.font; font.pixelSize: 10; color: Theme.faint
            }
        }
    }

    component Pill: AbstractButton {
        id: pill
        property string iconName: ""
        height: 34
        hoverEnabled: true
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        background: Rectangle {
            radius: 10
            color: pill.pressed ? Qt.alpha(Theme.accent, 0.2) : pill.hovered ? Qt.alpha(Theme.accent, 0.13) : "transparent"
            border.color: pill.hovered ? Qt.alpha(Theme.accent, 0.5) : Qt.alpha(Theme.accent, 0.25)
            Behavior on color { ColorAnimation { duration: 120 } }
        }
        contentItem: Item {
            Row {
                anchors.centerIn: parent
                spacing: 7
                Icon { anchors.verticalCenter: parent.verticalCenter; name: pill.iconName; size: 14; color: Theme.link }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: pill.text
                    font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.link
                }
            }
        }
    }
}
