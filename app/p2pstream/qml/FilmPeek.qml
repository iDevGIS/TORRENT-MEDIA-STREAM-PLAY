import QtQuick
import QtQuick.Effects

// The picture of the moment the mouse points at on the seek bar: a card with round corners and a soft shadow, its
// time in a pill under it and a small pointer down to the spot. The whole-video sheet's picture shows at once; the
// fine one (a few seconds apart) comes over it when its sheet is here.
Item {
    id: peek
    property Item bar                 // the SeekBar
    property real aim: width / 2      // where the pointer stands (the mouse, in this item's x): the card stops at the edges
    readonly property bool on: !!bar && bar.filmReady && bar.hoverFrac >= 0
    readonly property real seconds: on ? bar.hoverFrac * bar.duration : 0
    readonly property var fine: on ? bar.filmNear(seconds) : ({ url: "", n: 1, i: 0 })
    readonly property real corner: 12

    width: 212
    height: card.height + 8 + pill.height + 5
    visible: opacity > 0.01
    opacity: on ? 1 : 0
    scale: on ? 1 : 0.94
    transformOrigin: Item.Bottom
    Behavior on opacity { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

    // a soft shadow under the card (the card itself covers the black shape that casts it)
    Rectangle { id: caster; x: card.x; y: card.y; width: card.width; height: card.height; radius: peek.corner
                color: "black"; visible: false; layer.enabled: true }
    MultiEffect {
        x: card.x; y: card.y; width: card.width; height: card.height
        source: caster
        shadowEnabled: true
        shadowColor: "black"
        shadowOpacity: 0.6
        shadowBlur: 1.0
        blurMax: 36
        shadowVerticalOffset: 6
    }

    Item {
        id: card
        width: parent.width
        height: Math.round(width / (peek.bar ? peek.bar.filmAspect : 16 / 9))

        Item {
            id: box
            anchors.fill: parent
            visible: false
            layer.enabled: true
            Rectangle { anchors.fill: parent; color: "#0B0C12" }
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
        }
        Rectangle { id: shape; anchors.fill: parent; radius: peek.corner; visible: false; layer.enabled: true }
        MultiEffect {
            anchors.fill: parent
            source: box
            maskEnabled: true
            maskSource: shape
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }
        // a hairline of light around the picture
        Rectangle {
            anchors.fill: parent
            radius: peek.corner
            color: "transparent"
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.28)
        }
    }

    // the pointer, then the time over it
    Rectangle {
        width: 10; height: 10; rotation: 45; radius: 2
        color: Theme.accent
        x: Math.max(pill.x + 8, Math.min(pill.x + pill.width - 18, peek.aim - 5))
        y: pill.y + pill.height - 6
    }
    Rectangle {
        id: pill
        y: card.height + 8
        // follows the mouse, inside the card
        x: Math.max(0, Math.min(peek.width - width, peek.aim - width / 2))
        width: clock.implicitWidth + 22
        height: 24
        radius: 12
        color: Theme.accent
        Text {
            id: clock
            anchors.centerIn: parent
            text: Theme.time(peek.seconds)
            font.family: Theme.mono; font.pixelSize: 12; font.weight: Font.DemiBold
            color: Theme.dark ? "#0B0C12" : "white"
        }
    }
}
