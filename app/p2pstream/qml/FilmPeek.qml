import QtQuick

// The picture of the moment the mouse points at on the seek bar, with its time. The whole-video sheet's picture
// shows at once; the fine one (a few seconds apart) comes over it when its sheet is here.
Rectangle {
    id: peek
    property Item bar                 // the SeekBar
    readonly property bool on: !!bar && bar.filmReady && bar.hoverFrac >= 0
    readonly property real seconds: on ? bar.hoverFrac * bar.duration : 0
    readonly property var fine: on ? bar.filmNear(seconds) : ({ url: "", n: 1, i: 0 })

    visible: on
    width: 184
    height: Math.round(width / (bar ? bar.filmAspect : 16 / 9))
    radius: 10
    color: "#0B0C12"
    border.width: 1.5
    border.color: Qt.rgba(1, 1, 1, 0.85)

    Item {
        id: box
        anchors.fill: parent
        anchors.margins: 1.5
        clip: true
        // from the sheet over the whole video
        Image {
            readonly property int at: peek.on ? peek.bar.filmWideAt(peek.bar.hoverFrac) : 0
            readonly property int cols: peek.bar ? Math.min(peek.bar.filmWide, 5) : 1
            readonly property int rows: peek.bar ? Math.ceil(peek.bar.filmWide / 5) : 1
            source: peek.on ? peek.bar.filmWideUrl : ""
            asynchronous: true
            width: box.width * cols; height: box.height * rows
            x: -(at % 5) * box.width; y: -Math.floor(at / 5) * box.height
        }
        // the fine one
        Image {
            readonly property int cols: Math.min(peek.fine.n, 5)
            readonly property int rows: Math.ceil(peek.fine.n / 5)
            source: peek.fine.url
            asynchronous: true
            visible: status === Image.Ready
            width: box.width * cols; height: box.height * rows
            x: -(peek.fine.i % 5) * box.width; y: -Math.floor(peek.fine.i / 5) * box.height
        }
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: 30
            gradient: Gradient {
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.78) }
            }
        }
        Text {
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 5 }
            text: Theme.time(peek.seconds)
            font.family: Theme.mono; font.pixelSize: 12; color: "white"
        }
    }
}
