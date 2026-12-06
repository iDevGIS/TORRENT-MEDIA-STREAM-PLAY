import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects

// The Tracks panel of an album (a torrent of music): a sidebar on the right of the player, like Download &
// sharing. Each track shows its cover (from the file's tags, a cover.jpg in its folder, or a coloured tile), its
// title and artist (tags, else the file name), and how far it has downloaded. The playing track has a moving
// equalizer on its cover. A search box appears for long albums. Data: backend.episodes() (Library.episodes).
Rectangle {
    id: panel
    property var tracks: []           // backend.episodes(): index, no, title, artist, cover, progress, size...
    property string albumName: ""
    property bool playing: false
    signal pick(int index)
    signal close()

    color: Theme.side

    readonly property var current: tracks.find((t) => t.current) || ({})
    readonly property string albumCover: current.cover || (tracks.find((t) => t.cover) || {}).cover || ""
    readonly property int playedCount: tracks.filter((t) => t.watched).length
    property string query: ""
    readonly property var shown: {
        const q = query.trim().toLowerCase()
        return !q ? tracks : tracks.filter((t) => (t.title + " " + t.artist + " " + t.name).toLowerCase().indexOf(q) >= 0)
    }
    onShownChanged: rows.sync(shown, "index")
    KeptModel { id: rows }

    function showCurrent() {
        const k = shown.findIndex((t) => t.current)
        if (k >= 0) list.positionViewAtIndex(k, ListView.Center)
    }
    onVisibleChanged: if (visible) Qt.callLater(showCurrent)
    onCurrentChanged: if (visible) Qt.callLater(showCurrent)

    // the palette of the music visualizer: a tile without a cover takes a colour from it
    readonly property var ramp: ["#8B5CFF", "#5B8CFF", "#22D3EE", "#3DDC84"]

    Rectangle { anchors { top: parent.top; bottom: parent.bottom; left: parent.left } width: 1; color: Theme.line }

    ColumnLayout {
        anchors.fill: parent
        anchors.topMargin: 18
        spacing: 0

        // ---- the album
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 18; Layout.rightMargin: 12
            spacing: 14
            Cover {
                source: panel.albumCover
                seed: 0
                Layout.preferredWidth: 72; Layout.preferredHeight: 72
                radius: 12
                big: true
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Text {
                    text: qsTr("Tracks").toUpperCase()
                    font.family: Theme.font; font.pixelSize: 10; font.weight: Font.Bold; font.letterSpacing: 1.6
                    color: Theme.accent
                }
                Text {
                    Layout.fillWidth: true
                    text: panel.albumName
                    wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                    font.family: Theme.font; font.pixelSize: 15; font.weight: Font.Bold; color: Theme.text
                }
                Text {
                    text: qsTr("%n track(s)", "", panel.tracks.length) + "  ·  " + qsTr("%1 of %2 played").arg(panel.playedCount).arg(panel.tracks.length)
                    font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                }
            }
            AppButton {
                Layout.alignment: Qt.AlignTop
                kind: "ghost"; compact: true; iconName: "close"; implicitWidth: 32
                Accessible.name: qsTr("Close")
                onClicked: panel.close()
            }
        }

        // ---- search (long albums)
        Rectangle {
            visible: panel.tracks.length > 8
            Layout.fillWidth: true
            Layout.leftMargin: 14; Layout.rightMargin: 14; Layout.topMargin: 16
            height: 38; radius: 10
            color: Theme.card
            border.width: search.activeFocus ? 2 : 1
            border.color: search.activeFocus ? Theme.accent : Theme.line
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12; anchors.rightMargin: 6
                spacing: 8
                Icon { name: "search"; size: 15; color: Theme.dim }
                TextField {
                    id: search
                    Layout.fillWidth: true
                    placeholderText: qsTr("Search tracks")
                    placeholderTextColor: Theme.faint
                    color: Theme.text
                    font.family: Theme.font; font.pixelSize: 13
                    background: Item {}
                    selectByMouse: true
                    Accessible.name: qsTr("Search tracks")
                    onTextChanged: panel.query = text
                    Keys.onEscapePressed: { text = ""; focus = false }
                }
                AppButton {
                    visible: search.text
                    kind: "ghost"; compact: true; iconName: "close"; implicitWidth: 28
                    Accessible.name: qsTr("Clear")
                    onClicked: search.text = ""
                }
            }
        }

        // ---- the tracks
        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.topMargin: 10
            clip: true
            model: rows
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: list.contentHeight > list.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
            delegate: AbstractButton {
                id: row
                required property int index
                readonly property var t: panel.shown[index] || ({})
                readonly property bool cur: !!t.current
                width: list.width
                implicitHeight: 62
                hoverEnabled: true
                Accessible.name: (t.title || "") + (t.artist ? ", " + t.artist : "")
                onClicked: if (!cur) panel.pick(t.index)
                background: Rectangle {
                    anchors.fill: parent
                    anchors.leftMargin: 8; anchors.rightMargin: 8
                    radius: 12
                    color: row.cur ? Qt.alpha(Theme.accent, Theme.dark ? 0.14 : 0.10) : row.hovered ? Theme.hover : "transparent"
                    Rectangle {           // the playing one has an accent edge
                        visible: row.cur
                        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                        width: 3; height: parent.height - 22; radius: 2
                        color: Theme.accent
                    }
                }
                contentItem: Item {
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 20; anchors.rightMargin: 20
                        spacing: 12
                        Cover {
                            Layout.preferredWidth: 44; Layout.preferredHeight: 44
                            radius: 8
                            source: row.t.cover || ""
                            seed: row.t.no || 0
                            // the playing track: an equalizer over its cover; hovering another one: play
                            Rectangle {
                                anchors.fill: parent
                                radius: 8
                                color: Qt.rgba(0.03, 0.04, 0.08, 0.55)
                                visible: row.cur || row.hovered
                                Row {
                                    visible: row.cur
                                    anchors.centerIn: parent
                                    spacing: 3
                                    Repeater {
                                        model: 3
                                        Rectangle {
                                            required property int index
                                            width: 4; radius: 2
                                            anchors.bottom: parent.bottom
                                            color: "#FFFFFF"
                                            height: 6
                                            SequentialAnimation on height {
                                                running: row.cur && panel.playing && panel.visible
                                                loops: Animation.Infinite
                                                NumberAnimation { to: 18 - index * 3; duration: 260 + index * 90; easing.type: Easing.OutQuad }
                                                NumberAnimation { to: 5 + index * 2; duration: 300 + index * 70; easing.type: Easing.InQuad }
                                            }
                                        }
                                    }
                                }
                                Icon {
                                    visible: !row.cur
                                    anchors.centerIn: parent
                                    name: "play"; filled: true; size: 16; color: "#FFFFFF"
                                }
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 3
                            Text {
                                Layout.fillWidth: true
                                text: row.t.title || row.t.name || ""
                                elide: Text.ElideRight
                                font.family: Theme.font; font.pixelSize: 14
                                font.weight: row.cur ? Font.Bold : Font.DemiBold
                                color: row.cur ? Theme.accent : Theme.text
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Text {
                                    Layout.fillWidth: true
                                    text: row.t.artist || ""
                                    visible: text !== ""
                                    elide: Text.ElideRight
                                    font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                                }
                                Item { Layout.fillWidth: true; visible: !row.t.artist }
                                Text {      // how far it has downloaded, when not all of it is here
                                    visible: (row.t.progress || 0) < 1
                                    text: (row.t.progress || 0) > 0 ? Math.floor(row.t.progress * 100) + "%" : Theme.bytes(row.t.size || 0)
                                    font.family: Theme.mono; font.pixelSize: 11
                                    color: (row.t.progress || 0) > 0 ? Theme.amber : Theme.faint
                                }
                            }
                            Rectangle {
                                Layout.fillWidth: true
                                visible: (row.t.progress || 0) > 0 && (row.t.progress || 0) < 1
                                height: 2; radius: 1; color: Theme.track
                                Rectangle { height: parent.height; radius: 1; color: Theme.amber; width: parent.width * (row.t.progress || 0) }
                            }
                        }
                        Item {
                            Layout.preferredWidth: 26
                            Layout.fillHeight: true
                            Icon {
                                anchors.centerIn: parent
                                visible: !!row.t.watched && !row.cur
                                name: "check"; size: 15; stroke: 2.2; color: Theme.green
                            }
                            Text {
                                anchors.centerIn: parent
                                visible: !row.t.watched || row.cur
                                text: row.t.no || ""
                                font.family: Theme.mono; font.pixelSize: 11
                                color: row.cur ? Theme.accent : Theme.faint
                            }
                        }
                    }
                }
            }
        }

        Text {
            visible: panel.shown.length === 0 && panel.query !== ""
            Layout.fillWidth: true
            Layout.margins: 20
            horizontalAlignment: Text.AlignHCenter
            text: qsTr("No track matches “%1”").arg(panel.query)
            wrapMode: Text.Wrap
            font.family: Theme.font; font.pixelSize: 13; color: Theme.dim
        }

        Rectangle { Layout.fillWidth: true; height: 1; color: Theme.line }
        Text {
            Layout.fillWidth: true
            leftPadding: 18; rightPadding: 18; topPadding: 10; bottomPadding: 12
            wrapMode: Text.Wrap
            text: qsTr("Only the track you play and the next one download. Tick others in Details and files to get them too.")
            font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
        }
    }

    // a cover picture, or a tile in the visualizer's colours with a note when there is none
    component Cover: Rectangle {
        id: cov
        property string source: ""
        property int seed: 0
        property bool big: false
        clip: true
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0; color: panel.ramp[cov.seed % 4] }
            GradientStop { position: 1; color: Qt.darker(panel.ramp[(cov.seed + 1) % 4], 1.6) }
        }
        Icon {
            anchors.centerIn: parent
            visible: img.status !== Image.Ready
            name: "audio"; size: cov.big ? 30 : 20; stroke: 1.8; color: Qt.rgba(1, 1, 1, 0.85)
        }
        Image {
            id: img
            anchors.fill: parent
            source: cov.source
            visible: false
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            sourceSize.width: cov.width * 2
            sourceSize.height: cov.height * 2
        }
        Rectangle {          // rounds the picture's corners
            id: mask
            anchors.fill: parent
            radius: cov.radius
            visible: false
            layer.enabled: true
        }
        MultiEffect {
            anchors.fill: parent
            source: img
            visible: img.status === Image.Ready
            maskEnabled: true
            maskSource: mask
        }
    }
}
