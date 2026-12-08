import QtQuick

// A peer's program as a small tile, all the same size: a dark tile tinted with the program's map colour, holding our
// own logo, the program's icon (the open-source ones, from their own repositories: clients/README.md), a mark drawn
// for the rest (µTorrent's logo is a closed trademark, rTorrent has none: tools/make_client_logos.py), or a globe for a
// web seed. `off` draws the outline only (the legend's hidden rows).
Item {
    id: b
    property string family: "other"
    property color tint: "#C9CED8"
    property bool off: false
    property real size: 18
    implicitWidth: size; implicitHeight: size

    readonly property string art: family === "ours" ? "logo.svg"
        : ["qbit", "transmission", "deluge", "biglybt", "utorrent", "rtorrent"].indexOf(family) >= 0
          ? "clients/" + family + ".png" : family === "web" ? "" : "clients/other.png"

    Rectangle {
        anchors.fill: parent
        radius: b.size * 0.28
        visible: b.family !== "ours"
        color: "transparent"
        border.width: 1
        border.color: Qt.rgba(b.tint.r, b.tint.g, b.tint.b, b.off ? 0.8 : 0.55)
        gradient: b.off ? null : fill
        Gradient {
            id: fill
            GradientStop { position: 0; color: Qt.tint("#1C2233", Qt.rgba(b.tint.r, b.tint.g, b.tint.b, 0.28)) }
            GradientStop { position: 1; color: Qt.tint("#121624", Qt.rgba(b.tint.r, b.tint.g, b.tint.b, 0.12)) }
        }
    }
    Image {
        anchors.centerIn: parent
        readonly property real k: b.family === "ours" ? 1 : 0.78
        width: Math.round(b.size * k); height: width
        visible: b.art !== ""
        source: b.art
        sourceSize: Qt.size(64, 64)
        smooth: true; mipmap: true
        opacity: b.off ? 0.35 : 1
    }
    Icon {
        anchors.centerIn: parent
        visible: b.family === "web"
        name: "globe"; size: b.size * 0.66
        color: b.tint
        opacity: b.off ? 0.5 : 1
    }
}
