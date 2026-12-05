import QtQuick

// Seek bar that shows what is downloaded (segments) as well as what is played.
Item {
    id: bar
    property real position: 0
    property real duration: 0
    property var segments: []      // [[start, end], ...] fractions
    property bool onVideo: false   // drawn over the picture (fullscreen)
    signal seek(real seconds)

    implicitHeight: 22
    readonly property real frac: duration > 0 ? Math.min(1, position / duration) : 0
    readonly property bool active: mouse.containsMouse || mouse.pressed
    property real dragFrac: -1

    Rectangle {
        id: track
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
        height: bar.active ? 8 : 5
        radius: height / 2
        color: bar.onVideo ? Qt.rgba(1, 1, 1, 0.22) : Theme.track
        Behavior on height { NumberAnimation { duration: 90 } }

        Repeater {
            model: bar.segments
            Rectangle {
                x: track.width * modelData[0]
                width: Math.max(2, track.width * (modelData[1] - modelData[0]))
                height: track.height
                radius: track.radius
                color: bar.onVideo ? Qt.rgba(1, 1, 1, 0.45) : Theme.have
            }
        }
        Rectangle {
            width: track.width * (bar.dragFrac >= 0 ? bar.dragFrac : bar.frac)
            height: track.height
            radius: track.radius
            color: Theme.accent
        }
    }
    Rectangle {
        width: 16; height: 16; radius: 8
        x: track.width * (bar.dragFrac >= 0 ? bar.dragFrac : bar.frac) - 8
        anchors.verticalCenter: parent.verticalCenter
        color: "white"
        border.width: 3
        border.color: Theme.accent
        visible: bar.active && bar.duration > 0
    }

    // time under the mouse
    Rectangle {
        visible: mouse.containsMouse && bar.duration > 0
        readonly property real f: Math.max(0, Math.min(1, mouse.mouseX / bar.width))
        x: Math.max(0, Math.min(bar.width - width, mouse.mouseX - width / 2))
        y: -height - 8
        implicitWidth: tip.implicitWidth + 14
        height: 24; radius: 7
        color: "#0E1116"
        Text {
            id: tip
            anchors.centerIn: parent
            text: Theme.time(parent.f * bar.duration)
            font.family: Theme.mono; font.pixelSize: 11; color: "white"
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        anchors.topMargin: -6
        anchors.bottomMargin: -6
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        function f(x) { return Math.max(0, Math.min(1, x / bar.width)) }
        onPressed: (m) => bar.dragFrac = f(m.x)
        onPositionChanged: (m) => { if (pressed) bar.dragFrac = f(m.x) }
        onReleased: (m) => {
            if (bar.duration > 0) bar.seek(f(m.x) * bar.duration)
            bar.dragFrac = -1
        }
    }
}
