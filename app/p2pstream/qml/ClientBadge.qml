import QtQuick

// A peer's program as a small tile: our own logo for this app, a tile in the program's map colour with a letter mark
// for the others (no third-party logos: they are trademarks), a globe for a web seed. `off` draws the outline only
// (the legend's hidden rows).
Item {
    id: b
    property string family: "other"
    property color tint: "#C9CED8"
    property bool off: false
    property real size: 18
    implicitWidth: size; implicitHeight: size

    function mark(f) {
        switch (f) {
        case "qbit": return "qB"
        case "utorrent": return "µT"
        case "transmission": return "Tr"
        case "rtorrent": return "rT"
        case "deluge": return "De"
        case "biglybt": return "Bi"
        }
        return "?"
    }

    Image {
        anchors.fill: parent
        visible: b.family === "ours"
        source: b.family === "ours" ? "logo.svg" : ""
        sourceSize: Qt.size(b.size * 2, b.size * 2)
        smooth: true
        opacity: b.off ? 0.35 : 1
    }
    Rectangle {
        anchors.fill: parent
        visible: b.family !== "ours"
        radius: b.size * 0.3
        color: b.off ? "transparent" : b.tint
        border.width: b.off ? 1.5 : 0
        border.color: b.tint
        Icon {
            anchors.centerIn: parent
            visible: b.family === "web"
            name: "globe"; size: b.size * 0.68
            color: b.off ? b.tint : "#10131C"
        }
        Text {
            anchors.centerIn: parent
            visible: b.family !== "web"
            text: b.mark(b.family)
            font.family: Theme.font; font.pixelSize: Math.round(b.size * (text.length > 1 ? 0.5 : 0.6)); font.weight: Font.Bold
            color: b.off ? b.tint : "#10131C"
        }
    }
}
