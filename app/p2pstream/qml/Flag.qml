import QtQuick

// A country's flag (flags/<code>.png, made by tools/make_flags.py from flag-icons, MIT): Windows draws no flag
// emoji. Takes no room when there is no flag for the code (or no code).
Item {
    id: f
    property string code: ""
    property real h: 14
    readonly property bool ok: img.status === Image.Ready
    visible: ok
    implicitWidth: ok ? Math.round(h * 4 / 3) : 0
    implicitHeight: h
    Image {
        id: img
        anchors.fill: parent
        source: f.code ? "flags/" + f.code.toUpperCase() + ".png" : ""
        asynchronous: true
        smooth: true
        mipmap: true
        fillMode: Image.Stretch
    }
    // a hairline, so white flags (Japan, Singapore) don't melt into a light theme
    Rectangle {
        anchors.fill: parent
        radius: Math.max(1, f.h / 9)
        color: "transparent"
        border.width: 1
        border.color: Qt.rgba(0.5, 0.5, 0.5, 0.25)
    }
}
