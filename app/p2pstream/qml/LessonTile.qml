import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// The library's Icons view: a small picture with the name under it. A dot says how the video is doing,
// and a bar under the picture fills while it downloads; everything else is in its menu (right click).
Item {
    id: tile
    property var lesson: ({})
    property int tone: 0
    property color stateColor: Theme.accent
    signal detailsRequested()
    implicitHeight: col.implicitHeight

    HoverHandler { id: hover }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: menu.popup() }

    ColumnLayout {
        id: col
        anchors { left: parent.left; right: parent.right }
        spacing: 7
        Thumb {
            Layout.fillWidth: true
            lesson: tile.lesson
            tone: tile.tone
            onClicked: backend.play(tile.lesson.id)
            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 6 }
                height: 3; radius: 1.5
                color: Qt.rgba(0, 0, 0, 0.45)
                visible: (tile.lesson.progress || 0) < 1 && (tile.lesson.size || 0) > 0
                Rectangle {
                    height: parent.height; radius: 1.5
                    width: parent.width * (tile.lesson.progress || 0)
                    color: tile.stateColor
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Rectangle {
                Layout.alignment: Qt.AlignTop
                Layout.topMargin: 5
                width: 7; height: 7; radius: 3.5
                color: tile.stateColor
            }
            Text {
                Layout.fillWidth: true
                text: tile.lesson.title || tile.lesson.name || ""
                font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold
                color: hover.hovered ? Theme.link : Theme.text
                elide: Text.ElideRight
                maximumLineCount: 2
                wrapMode: Text.Wrap
            }
        }
    }

    LessonMenu {
        id: menu
        lesson: tile.lesson
        onDetailsRequested: tile.detailsRequested()
    }
}
