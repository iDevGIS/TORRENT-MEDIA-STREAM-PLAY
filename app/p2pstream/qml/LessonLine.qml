import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// A video as one line of the library's Details view (a table). `cols` gives each column's width, 0 = not shown;
// LibraryPage draws the headings from the same widths.
Item {
    id: line
    property var lesson: ({})
    property var cols: ({})
    property string statusText: ""
    property string statusIcon: "down"
    property color stateColor: Theme.accent
    property string added: ""
    property bool last: false
    signal detailsRequested()
    implicitHeight: 42

    Rectangle {
        anchors.fill: parent
        color: hover.hovered ? Theme.hover : "transparent"
    }
    HoverHandler { id: hover }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: menu.popup() }
    TapHandler { acceptedButtons: Qt.LeftButton; onDoubleTapped: backend.play(line.lesson.id) }

    component Cell: Text {
        property int w: 0
        visible: w > 0
        Layout.preferredWidth: w
        horizontalAlignment: Text.AlignRight
        font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
        font.features: { "tnum": 1 }
        elide: Text.ElideRight
    }

    RowLayout {
        anchors { fill: parent; leftMargin: 12; rightMargin: 8 }
        spacing: 14
        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            AbstractButton {
                id: playBtn
                implicitWidth: 26; implicitHeight: 26
                hoverEnabled: true
                Accessible.name: qsTr("Watch")
                onClicked: backend.play(line.lesson.id)
                background: Rectangle {
                    radius: 13
                    color: playBtn.hovered ? Theme.accent : Theme.tile
                }
                contentItem: Item {
                    Icon {
                        anchors.centerIn: parent
                        anchors.horizontalCenterOffset: line.lesson.music ? 0 : 1
                        name: line.lesson.music ? "note" : (line.lesson.episodes || 0) > 1 ? "episodes" : "play"
                        filled: !line.lesson.music && !((line.lesson.episodes || 0) > 1)
                        size: 13
                        color: playBtn.hovered ? "white" : Theme.dim
                    }
                }
            }
            Text {
                Layout.fillWidth: true
                text: line.lesson.title || line.lesson.name || ""
                font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold
                color: Theme.text
                elide: Text.ElideRight
            }
        }
        RowLayout {
            visible: line.cols.state > 0
            Layout.preferredWidth: line.cols.state
            Layout.maximumWidth: line.cols.state
            spacing: 6
            Icon { name: line.statusIcon; size: 13; color: line.stateColor }
            Text {
                Layout.fillWidth: true
                text: line.statusText
                font.family: Theme.font; font.pixelSize: 12
                color: line.lesson.state === "error" ? Theme.err : Theme.dim
                elide: Text.ElideRight
            }
        }
        RowLayout {
            visible: line.cols.progress > 0
            Layout.preferredWidth: line.cols.progress
            Layout.maximumWidth: line.cols.progress
            spacing: 8
            Rectangle {
                Layout.fillWidth: true
                height: 4; radius: 2
                color: Theme.track
                Rectangle {
                    height: parent.height; radius: 2
                    width: parent.width * Math.min(1, line.lesson.progress || 0)
                    color: (line.lesson.progress || 0) >= 1 ? Theme.green : line.stateColor
                }
            }
            Text {
                Layout.preferredWidth: 34
                horizontalAlignment: Text.AlignRight
                text: Math.floor((line.lesson.progress || 0) * 100) + "%"
                font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                font.features: { "tnum": 1 }
            }
        }
        Cell { w: line.cols.size; text: (line.lesson.size || 0) > 0 ? Theme.bytes(line.lesson.size) : "–" }
        Cell {
            w: line.cols.files
            text: (line.lesson.episodes || 0) > 1
                  ? (line.lesson.music ? qsTr("%n track(s)", "", line.lesson.episodes) : qsTr("%n episode(s)", "", line.lesson.episodes))
                  : (line.lesson.files || 0) > 0 ? qsTr("%n file(s)", "", line.lesson.files) : "–"
        }
        Cell { w: line.cols.peers; text: line.lesson.peers || 0 }
        Cell {
            w: line.cols.speed
            text: line.lesson.state === "downloading" ? "↓ " + Theme.rate(line.lesson.down)
                : (line.lesson.up || 0) > 0 ? "↑ " + Theme.rate(line.lesson.up) : "–"
        }
        Cell { w: line.cols.shared; text: (line.lesson.uploaded || 0) > 0 ? Theme.bytes(line.lesson.uploaded) : "–" }
        Cell { w: line.cols.added; text: line.added }
        RowLayout {
            Layout.preferredWidth: 88
            spacing: 2
            PauseButton {
                size: 26
                visible: !line.lesson.local
                off: line.lesson.state === "paused"
                Accessible.name: off ? qsTr("Continue") : (line.lesson.progress >= 1 ? qsTr("Pause sharing") : qsTr("Pause download"))
                onClicked: backend.setPaused(line.lesson.id, !off)
            }
            AppButton {
                kind: "ghost"; compact: true
                implicitWidth: 28; implicitHeight: 28
                iconName: "info"
                Accessible.name: qsTr("Details and files")
                onClicked: line.detailsRequested()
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

    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 12; rightMargin: 12 }
        height: 1
        color: Theme.line
        visible: !line.last
    }

    LessonMenu {
        id: menu
        lesson: line.lesson
        onDetailsRequested: line.detailsRequested()
    }
}
