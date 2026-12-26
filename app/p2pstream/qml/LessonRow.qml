import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// A video as a row: the library's List view, and (tree: true) its Tree view, where a video with episodes or
// tracks opens to show them (LibraryPage keeps which ones are open; the rows come from backend.episodes).
Item {
    id: row
    property var lesson: ({})
    property int tone: 0
    property string statusText: ""
    property string statusIcon: "down"
    property color stateColor: Theme.accent
    property bool tree: false
    property bool open: false
    property bool last: false
    signal detailsRequested()
    signal toggled2()
    readonly property bool many: (lesson.episodes || 0) > 1
    readonly property int rowH: tree ? 52 : 68
    implicitHeight: rowH + (kids.visible ? kids.implicitHeight : 0)

    property var eps: []
    function refresh() { eps = open && many && lesson.id ? backend.episodes(lesson.id) : [] }
    onOpenChanged: refresh()
    Component.onCompleted: refresh()
    Timer { interval: 2000; repeat: true; running: row.open && row.many && row.visible; onTriggered: row.refresh() }

    Rectangle {
        id: head
        width: parent.width
        height: row.rowH
        color: hover.hovered ? Theme.hover : "transparent"
        HoverHandler { id: hover }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: menu.popup() }
        TapHandler {
            acceptedButtons: Qt.LeftButton
            onTapped: row.tree && row.many ? row.toggled2() : backend.play(row.lesson.id)
            onDoubleTapped: backend.play(row.lesson.id)
        }

        RowLayout {
            anchors { fill: parent; leftMargin: row.tree ? 8 : 10; rightMargin: 10 }
            spacing: 12
            Item {
                visible: row.tree
                Layout.preferredWidth: 22; Layout.preferredHeight: 22
                Icon {
                    anchors.centerIn: parent
                    visible: row.many
                    name: "chevron"; size: 16
                    color: row.open ? Theme.accent : Theme.dim
                    rotation: row.open ? 90 : 0
                    Behavior on rotation { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                }
            }
            Thumb {
                Layout.preferredWidth: row.tree ? 64 : 92
                Layout.preferredHeight: row.tree ? 36 : 52
                lesson: row.lesson
                tone: row.tone
                small: true
                onClicked: backend.play(row.lesson.id)
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Text {
                    Layout.fillWidth: true
                    text: row.lesson.title || row.lesson.name || ""
                    font.family: Theme.font; font.pixelSize: 14; font.weight: Font.DemiBold
                    color: Theme.text
                    elide: Text.ElideRight
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Icon { name: row.statusIcon; size: 13; color: row.stateColor }
                    Text {
                        Layout.fillWidth: true
                        text: row.statusText + (row.tree && row.many
                              ? "  ·  " + (row.lesson.music ? qsTr("%n track(s)", "", row.lesson.episodes)
                                                             : qsTr("%n episode(s)", "", row.lesson.episodes)) : "")
                        font.family: Theme.font; font.pixelSize: 12
                        color: row.lesson.state === "error" ? Theme.err : Theme.dim
                        elide: Text.ElideRight
                    }
                }
            }
            // downloading: how far; here already: how big and which episode
            ColumnLayout {
                Layout.preferredWidth: 170
                Layout.maximumWidth: 170
                visible: head.width > 560
                spacing: 5
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignRight
                    text: (row.lesson.size || 0) <= 0 ? ""
                        : row.lesson.progress < 1
                          ? qsTr("%1 of %2").arg(Theme.bytes(row.lesson.done)).arg(Theme.bytes(row.lesson.size))
                          : Theme.bytes(row.lesson.size) + (row.tree && row.many ? "" : "  ·  " + (row.many
                                ? (row.lesson.music ? qsTr("Track %1 of %2") : qsTr("Episode %1 of %2")).arg(row.lesson.episodeNo).arg(row.lesson.episodes)
                                : qsTr("%n file(s)", "", row.lesson.files || 0)))
                    font.family: Theme.font; font.pixelSize: 12; color: Theme.faint
                    font.features: { "tnum": 1 }
                    elide: Text.ElideLeft
                }
                Rectangle {
                    Layout.fillWidth: true
                    height: 4; radius: 2
                    color: Theme.track
                    visible: (row.lesson.progress || 0) < 1 && (row.lesson.size || 0) > 0
                    Rectangle {
                        height: parent.height; radius: 2
                        width: parent.width * (row.lesson.progress || 0)
                        color: row.stateColor
                    }
                }
            }
            Text {
                Layout.preferredWidth: 78
                visible: head.width > 700
                horizontalAlignment: Text.AlignRight
                text: row.lesson.state === "downloading" ? "↓ " + Theme.rate(row.lesson.down)
                    : (row.lesson.up || 0) > 0 ? "↑ " + Theme.rate(row.lesson.up) : ""
                font.family: Theme.font; font.pixelSize: 12; color: Theme.faint
                font.features: { "tnum": 1 }
            }
            PauseButton {
                size: 28
                visible: !row.lesson.local
                off: row.lesson.state === "paused"
                Accessible.name: off ? qsTr("Continue") : (row.lesson.progress >= 1 ? qsTr("Pause sharing") : qsTr("Pause download"))
                onClicked: backend.setPaused(row.lesson.id, !off)
            }
            AppButton {
                kind: "ghost"; compact: true
                implicitWidth: 28; implicitHeight: 28
                iconName: "info"
                Accessible.name: qsTr("Details and files")
                onClicked: row.detailsRequested()
            }
            AppButton {
                kind: "ghost"; compact: true
                implicitWidth: 28; implicitHeight: 28
                iconName: "more"
                Accessible.name: qsTr("More options")
                onClicked: menu.popup()
            }
        }
    }

    // the episodes or tracks, on a line that runs down from the video
    Column {
        id: kids
        y: row.rowH
        width: parent.width
        visible: row.tree && row.open && row.many
        bottomPadding: 8
        Repeater {
            model: row.eps.length
            Rectangle {
                id: kid
                required property int index
                readonly property var ep: row.eps[index] || ({})
                readonly property bool here: (ep.progress || 0) >= 1
                width: kids.width
                height: 36
                color: kidHover.hovered ? Theme.hover : "transparent"
                HoverHandler { id: kidHover }
                TapHandler { onTapped: backend.playEpisode(row.lesson.id, kid.ep.index, 0, 0) }
                Rectangle {       // the branch
                    x: 18; width: 1.5
                    y: 0; height: kid.index === row.eps.length - 1 ? parent.height / 2 : parent.height
                    color: Theme.line
                }
                Rectangle { x: 18; y: parent.height / 2; width: 16; height: 1.5; color: Theme.line }
                RowLayout {
                    anchors { fill: parent; leftMargin: 42; rightMargin: 14 }
                    spacing: 10
                    Text {
                        Layout.preferredWidth: 26
                        horizontalAlignment: Text.AlignRight
                        text: kid.ep.no || ""
                        font.family: Theme.mono; font.pixelSize: 11
                        color: kid.ep.current ? Theme.accent : Theme.faint
                    }
                    Icon {
                        name: kid.ep.watched ? "done" : row.lesson.music ? "note" : "play"
                        size: 14
                        color: kid.ep.current ? Theme.accent : kid.ep.watched ? Theme.green : Theme.dim
                    }
                    Text {
                        Layout.fillWidth: true
                        text: (kid.ep.title || kid.ep.name || "")
                              + (row.lesson.music && kid.ep.artist ? "  ·  " + kid.ep.artist : "")
                        font.family: Theme.font; font.pixelSize: 13
                        font.weight: kid.ep.current ? Font.DemiBold : Font.Normal
                        color: kid.ep.current ? Theme.link : !kid.ep.wanted && !kid.here ? Theme.faint : Theme.text
                        elide: Text.ElideRight
                    }
                    Text {
                        visible: (kid.ep.length || 0) > 0
                        text: Theme.time(kid.ep.length || 0)
                        font.family: Theme.mono; font.pixelSize: 11; color: Theme.faint
                    }
                    Text {
                        Layout.preferredWidth: 64
                        horizontalAlignment: Text.AlignRight
                        text: Theme.bytes(kid.ep.size || 0)
                        font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
                        font.features: { "tnum": 1 }
                    }
                    Text {
                        Layout.preferredWidth: 58
                        horizontalAlignment: Text.AlignRight
                        text: kid.here ? qsTr("Ready") : (kid.ep.progress || 0) > 0 ? Math.floor(kid.ep.progress * 100) + "%"
                            : kid.ep.wanted ? qsTr("Queued") : "–"
                        font.family: Theme.font; font.pixelSize: 11
                        color: kid.here ? Theme.green : Theme.dim
                        font.features: { "tnum": 1 }
                    }
                    AppButton {       // this episode or track alone into a playlist (the video's menu puts in all)
                        objectName: "kidListButton"
                        kind: "ghost"; compact: true
                        implicitWidth: 26; implicitHeight: 26
                        iconName: "playlistAdd"
                        opacity: kidHover.hovered ? 1 : 0.55
                        Accessible.name: qsTr("Add to playlist…")
                        onClicked: ApplicationWindow.window.addToPlaylist(row.lesson.id, kid.ep.index,
                                       (kid.ep.title || kid.ep.name || "")
                                       + (row.lesson.music && kid.ep.artist ? " · " + kid.ep.artist : ""))
                    }
                }
            }
        }
    }

    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 12; rightMargin: 12 }
        height: 1
        color: Theme.line
        visible: !row.last
    }

    LessonMenu {
        id: menu
        lesson: row.lesson
        onDetailsRequested: row.detailsRequested()
    }
}
