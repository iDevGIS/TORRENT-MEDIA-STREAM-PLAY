import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Shapes
import QtQuick.Effects
import "Icons.js" as Icons

// Lesson thumbnail: brand tone + network motif, play button, watched progress.
AbstractButton {
    id: th
    property var lesson: null
    property int tone: 0
    // a Repeater sets index -1 on a card it is dropping: keep the colour index in 0..3
    readonly property int ti: ((tone % 4) + 4) % 4
    property bool big: false
    property bool small: false      // a row's little picture: a small play button, no time
    hoverEnabled: true
    implicitHeight: width * 9 / 16

    background: Rectangle {
        radius: th.big ? 14 : th.small ? 8 : 12
        color: Theme.tones[th.ti]
        clip: true
        Shape {
            anchors.fill: parent
            visible: shot.status !== Image.Ready
            opacity: 0.45
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: Theme.inks[th.ti]
                fillColor: "transparent"
                strokeWidth: 1.4
                capStyle: ShapePath.RoundCap
                scale: Qt.size(th.width / 160, th.height / 90)
                PathSvg {
                    path: "M-5 70L30 48 62 62 96 30 128 44 170 14M30 48 40 12M62 62 70 100M96 30 112 -6M128 44 142 96M62 62 96 30"
                          + Icons.O(30, 48, 3) + Icons.O(62, 62, 3) + Icons.O(96, 30, 3) + Icons.O(128, 44, 3)
                          + Icons.O(40, 12, 2) + Icons.O(142, 80, 2)
                }
            }
        }
        // A frame from the video, once it has been played (thumbs/<id>.jpg); the motif until then.
        Image {
            id: shot
            anchors.fill: parent
            visible: false
            source: th.lesson && th.lesson.thumb ? th.lesson.thumb : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            sourceSize.width: th.big ? 768 : th.small ? 240 : 480
        }
        Rectangle {
            id: shotMask
            anchors.fill: parent
            radius: parent.radius
            visible: false
            layer.enabled: true
        }
        MultiEffect {
            anchors.fill: parent
            source: shot
            visible: shot.status === Image.Ready
            maskEnabled: true
            maskSource: shotMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }
        // a soft shade so the play button and the time stay readable on bright frames
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            visible: shot.status === Image.Ready
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.0) }
                GradientStop { position: 0.65; color: Qt.rgba(0, 0, 0, 0.08) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.45) }
            }
        }
        // watched progress
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: 4
            color: Qt.rgba(0, 0, 0, 0.12)
            visible: th.lesson && th.lesson.duration > 0 && th.lesson.position > 0
            Rectangle {
                height: parent.height
                width: th.lesson && th.lesson.duration > 0 ? parent.width * Math.min(1, th.lesson.position / th.lesson.duration) : 0
                color: Theme.inks[th.ti]
            }
        }
    }

    contentItem: Item {
        Rectangle {
            anchors.centerIn: parent
            width: th.big ? 64 : th.small ? 24 : 46
            height: width
            radius: width / 2
            color: th.hovered ? "white" : Qt.rgba(1, 1, 1, 0.92)
            scale: th.hovered ? 1.06 : 1
            Behavior on scale { NumberAnimation { duration: 120 } }
            layer.enabled: true
            layer.effect: MultiEffect { shadowEnabled: true; shadowColor: Qt.rgba(0, 0, 0, 0.18); shadowBlur: 0.6; shadowVerticalOffset: 3; autoPaddingEnabled: true }
            Icon {
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: th.small ? 1 : 2
                name: "play"; filled: true
                size: th.big ? 26 : th.small ? 11 : 19
                // the circle is white in both themes, so use the dark half of the pair
                color: Theme.dark ? Theme.tones[th.ti] : Theme.inks[th.ti]
            }
        }
        Rectangle {
            visible: !th.small && th.lesson && th.lesson.duration > 0
            anchors { right: parent.right; bottom: parent.bottom; margins: 10 }
            implicitWidth: durText.implicitWidth + 12
            height: 22; radius: 6
            color: Qt.rgba(0, 0, 0, 0.55)
            Text {
                id: durText
                anchors.centerIn: parent
                text: th.lesson && th.lesson.duration > 0 ? Theme.time(th.lesson.duration) : ""
                font.family: Theme.mono; font.pixelSize: 11; color: "white"
            }
        }
    }
}
