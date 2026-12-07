import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects

Item {
    id: page
    signal openTorrentFile()
    property string filter: "all"      // the sidebar's choice (Sidebar.qml, in Main.qml)

    function errorText(code) {
        switch (code) {
        case "empty": return qsTr("Paste a magnet link first.")
        case "not_magnet": return qsTr("This isn’t a magnet link — it must start with magnet:?")
        case "bad_magnet": return qsTr("This magnet link is broken. Check that it was copied in full.")
        case "not_found": return qsTr("That .torrent file can’t be found.")
        case "bad_torrent": return qsTr("That file isn’t a valid .torrent.")
        }
        return code
    }

    function stateText(l) {
        switch (l.state) {
        case "metadata": return qsTr("Getting video info…")
        case "checking": return qsTr("Checking files…")
        case "downloading": return qsTr("Downloading %1%").arg(Math.floor(l.progress * 100))
        case "seeding":
            if (page.uploadOff) return l.watched ? qsTr("Watched · Not sharing") : qsTr("Ready · Not sharing")
            return l.watched ? qsTr("Watched · Sharing") : qsTr("Ready · Sharing with peers")
        case "paused": return l.progress >= 1 ? qsTr("Sharing paused") : qsTr("Download paused")
        case "error": return qsTr("Problem: %1").arg(l.error)
        case "full": return qsTr("Paused · Storage limit reached")
        case "moving": return qsTr("Moving to the new folder…")
        }
        return ""
    }
    function stateIcon(l) {
        return l.state === "seeding" ? (l.watched || page.uploadOff ? "done" : "up")
             : l.state === "paused" ? "pause" : l.state === "error" || l.state === "full" ? "alert"
             : l.state === "moving" ? "folder" : "down"
    }
    function inFilter(l, f) {
        if (f === "downloading") return ["metadata", "checking", "downloading", "full", "moving"].indexOf(l.state) >= 0
        if (f === "sharing") return l.state === "seeding"
        if (f === "watched") return l.watched
        return true
    }
    function count(f) {
        let n = 0
        for (const l of backend.lessons) if (inFilter(l, f)) n++
        return n
    }
    readonly property var shown: backend.lessons.filter(l => inFilter(l, filter))
    // One card per video, kept across the backend's updates (see KeptModel.qml)
    KeptModel { id: cardIds }
    onShownChanged: cardIds.sync(shown, "id")
    Component.onCompleted: cardIds.sync(shown, "id")
    readonly property var hero: {
        for (const l of backend.lessons) if (l.last_opened > 0) return l
        return null
    }

    function submit() {
        const err = backend.openSource(magnetField.text)
        if (err) {
            magnetError.text = errorText(err)
        } else {
            magnetField.text = ""
            magnetError.text = ""
        }
    }

    Rectangle { anchors.fill: parent; color: Theme.bg }

    // ---------------------------------------------------------------- main
    Flickable {
        id: flick
        anchors { top: parent.top; bottom: parent.bottom; left: parent.left; right: parent.right }
        contentWidth: width
        contentHeight: mainCol.implicitHeight + 64
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}

        ColumnLayout {
            id: mainCol
            x: 32
            y: 28
            width: flick.width - 64
            spacing: 24

            // Command bar: paste a magnet or open a .torrent
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Rectangle {
                        Layout.fillWidth: true
                        height: 52
                        radius: 14
                        color: Theme.card
                        border.width: magnetField.activeFocus ? 2 : 1
                        border.color: magnetError.text ? Theme.err : magnetField.activeFocus ? Theme.accent : Theme.line
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 16
                            anchors.rightMargin: 6
                            spacing: 10
                            Icon { name: "link"; size: 18; color: Theme.dim }
                            TextField {
                                id: magnetField
                                Layout.fillWidth: true
                                placeholderText: qsTr("Paste a magnet link, or drop a .torrent file…")
                                placeholderTextColor: Theme.faint
                                color: Theme.text
                                font.family: Theme.font
                                font.pixelSize: 14
                                background: Item {}
                                selectByMouse: true
                                Accessible.name: qsTr("Magnet link")
                                onAccepted: page.submit()
                                onTextChanged: magnetError.text = ""
                            }
                            Text {
                                visible: !magnetField.text
                                text: Qt.platform.os === "osx" ? "⌘V" : "Ctrl+V"
                                font.family: Theme.mono; font.pixelSize: 11; color: Theme.faint
                            }
                            AppButton {
                                kind: "primary"
                                compact: true
                                iconName: "arrow"
                                text: qsTr("Open")
                                onClicked: {
                                    if (!magnetField.text) magnetField.text = backend.clipboardText().trim()
                                    page.submit()
                                }
                            }
                        }
                    }
                    AppButton {
                        kind: "soft"
                        implicitHeight: 52
                        iconName: "file"
                        text: qsTr("Open .torrent")
                        onClicked: page.openTorrentFile()
                    }
                }
                Text {
                    id: magnetError
                    visible: text.length > 0
                    color: Theme.err
                    font.family: Theme.font
                    font.pixelSize: 13
                    Layout.leftMargin: 4
                }
            }

            // Continue watching / first-run hero
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 248
                radius: 20
                color: Theme.card
                border.color: Theme.line
                visible: page.hero !== null
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 28
                    Thumb {
                        Layout.preferredWidth: 384
                        Layout.fillHeight: true
                        tone: 0
                        lesson: page.hero
                        big: true
                        onClicked: backend.play(page.hero.id)
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Text { text: qsTr("Continue watching"); font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.accent }
                        Text {
                            Layout.fillWidth: true
                            text: page.hero ? (page.hero.title || page.hero.name) : ""
                            font.family: Theme.font; font.pixelSize: 24; font.weight: Font.Bold; color: Theme.text
                            elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.Wrap
                        }
                        StatusChip { lesson: page.hero; Layout.topMargin: 2 }
                        Text {
                            Layout.fillWidth: true
                            visible: page.hero !== null && page.hero.size > 0
                            text: !page.hero ? "" : [
                                qsTr("%1 of %2").arg(Theme.bytes(page.hero.done)).arg(Theme.bytes(page.hero.size)) + " (" + Math.floor(page.hero.progress * 100) + "%)",
                                page.hero.episodes > 1 ? qsTr("Episode %1 of %2").arg(page.hero.episodeNo).arg(page.hero.episodes)
                                                       : qsTr("%n file(s)", "", page.hero.files),
                                qsTr("%n peer(s)", "", page.hero.peers),
                                page.hero.uploaded > 0 ? qsTr("shared %1").arg(Theme.bytes(page.hero.uploaded)) : ""
                            ].filter(x => x).join("  ·  ")
                            font.family: Theme.font; font.pixelSize: 13; color: Theme.dim
                            font.features: { "tnum": 1 }
                            elide: Text.ElideRight
                        }
                        RowLayout {
                            Layout.topMargin: 12
                            spacing: 10
                            AppButton { kind: "primary"; iconName: "play"; text: qsTr("Resume"); onClicked: backend.play(page.hero.id) }
                            AppButton {
                                kind: "soft"; iconName: "info"; text: qsTr("Details and files")
                                onClicked: details.show(page.hero.id)
                            }
                            AppButton {
                                kind: "soft"; iconName: "folder"; text: qsTr("Open folder")
                                onClicked: backend.openFolder(page.hero.id)
                            }
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 230
                radius: 20
                color: Theme.card
                border.color: Theme.line
                visible: backend.lessons.length === 0
                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 12
                    Image {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 64; Layout.preferredHeight: 64
                        source: "logo.svg"
                        sourceSize: Qt.size(128, 128)
                        smooth: true
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: qsTr("Open your first video")
                        font.family: Theme.font; font.pixelSize: 20; font.weight: Font.Bold; color: Theme.text
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.maximumWidth: 520
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        text: qsTr("Paste a magnet link or drop a .torrent file here. The video starts playing while it downloads, and you share it with others at the same time.")
                        font.family: Theme.font; font.pixelSize: 14; color: Theme.dim
                        lineHeight: 1.3
                    }
                }
            }

            // Lessons
            RowLayout {
                Layout.fillWidth: true
                visible: backend.lessons.length > 0
                Text {
                    text: qsTr("Videos on this computer")
                    font.family: Theme.font; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.text
                }
                Text {
                    text: page.shown.length
                    font.family: Theme.mono; font.pixelSize: 13; color: Theme.faint
                    Layout.leftMargin: 6
                }
                Item { Layout.fillWidth: true }
            }

            Text {
                visible: backend.lessons.length > 0 && page.shown.length === 0
                text: qsTr("Nothing here yet.")
                font.family: Theme.font; font.pixelSize: 14; color: Theme.dim
            }

            Flow {
                id: grid
                Layout.fillWidth: true
                spacing: 16
                // cards between 200 and 260 px wide; a wide window gets more columns, not bigger cards
                readonly property int cols: Math.max(1, Math.floor((width + spacing) / (200 + spacing)))
                readonly property real cardW: Math.min(260, (width - spacing * (cols - 1)) / cols)
                Repeater {
                    model: cardIds
                    LessonCard {
                        required property int index
                        readonly property var info: page.shown[index] || null
                        visible: info !== null
                        width: grid.cardW
                        onDetailsRequested: details.show(info.id)
                        lesson: info || ({})
                        tone: index % 4
                        statusText: info ? page.stateText(info) : ""
                        statusIcon: info ? page.stateIcon(info) : ""
                    }
                }
            }
        }
    }

    LessonDetails {
        id: details
        objectName: "details"
        stateText: page.stateText
        stateIcon: page.stateIcon
    }

    readonly property bool uploadOff: (backend.totals.upLimit || 0) < 0

    component StatusChip: Rectangle {
        id: chip
        property var lesson: null
        readonly property color ink: !lesson ? Theme.dim : good ? Theme.greenInk : lesson.state === "paused" ? Theme.amber : Theme.link
        implicitWidth: chipRow.implicitWidth + 20
        implicitHeight: 28
        radius: 14
        readonly property bool good: lesson && lesson.state === "seeding"
        color: !lesson ? "transparent" : good ? Theme.greenSoft : lesson.state === "paused" ? Theme.amberSoft : Theme.accentSoft
        Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: 6
            Icon {
                name: chip.lesson ? page.stateIcon(chip.lesson) : ""
                size: 14
                color: chip.ink
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: lesson ? page.stateText(lesson) + (lesson.state === "downloading" ? " · " + qsTr("Watch now, no waiting") : "") : ""
                font.family: Theme.font; font.pixelSize: 12; font.weight: Font.Medium
                color: chip.ink
            }
        }
    }
}
