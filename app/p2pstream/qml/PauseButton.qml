import QtQuick
import QtQuick.Controls.Basic

// The round stop / start button (the Online card: everything; a video's card: that video).
// Running: a faint circle with a pause sign. Stopped (`off`): solid amber with the transfer arrows (up and down; a play
// triangle there read as "watch", next to the play button on the picture), and with `pulse` a slow
// ring that calls you back (only the Online card pulses: a page of paused cards all pulsing was too much).
AbstractButton {
    id: btn
    property bool off: false
    property bool pulse: false
    property bool media: false       // the mini player's play / pause: there `off` is a play triangle
    property int size: 32
    implicitWidth: size; implicitHeight: size
    hoverEnabled: true
    padding: 0
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    background: Item {
        Rectangle {
            anchors.centerIn: parent
            width: btn.size; height: btn.size; radius: btn.size / 2
            color: "transparent"
            border.width: 2; border.color: Theme.amber
            visible: btn.off && btn.pulse
            opacity: 0
            SequentialAnimation on scale {
                running: btn.off && btn.pulse && btn.visible; loops: Animation.Infinite
                NumberAnimation { from: 1; to: 1.55; duration: 1600; easing.type: Easing.OutCubic }
                PauseAnimation { duration: 500 }
            }
            SequentialAnimation on opacity {
                running: btn.off && btn.pulse && btn.visible; loops: Animation.Infinite
                NumberAnimation { from: 0.55; to: 0; duration: 1600; easing.type: Easing.OutCubic }
                PauseAnimation { duration: 500 }
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: btn.size / 2
            color: btn.off ? (btn.hovered ? Qt.lighter(Theme.amber, 1.1) : Theme.amber)
                 : btn.pressed ? Qt.alpha(Theme.accent, 0.26)
                 : btn.hovered ? Qt.alpha(Theme.accent, 0.16) : Qt.alpha(Theme.text, 0.05)
            border.width: btn.off ? 0 : 1
            border.color: btn.hovered ? Qt.alpha(Theme.accent, 0.55) : Theme.line
            scale: btn.pressed ? 0.92 : 1
            Behavior on color { ColorAnimation { duration: 160 } }
            Behavior on scale { NumberAnimation { duration: 90 } }
        }
    }
    contentItem: Item {
        Icon {
            anchors.centerIn: parent
            readonly property bool tri: btn.off && btn.media
            anchors.horizontalCenterOffset: tri ? 1 : 0     // a triangle looks centred a bit right
            name: tri ? "play" : btn.off ? "transfer" : "pause"
            size: Math.round(btn.size * (tri ? 0.4 : btn.off ? 0.5 : 0.44))
            filled: tri
            stroke: 2.6
            color: btn.off ? Theme.card : btn.hovered ? Theme.link : Theme.text
        }
    }
}
