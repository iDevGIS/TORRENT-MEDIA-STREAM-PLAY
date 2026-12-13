import QtQuick

// A playlist's picture: the covers of its first items (one, or four in a square), or a coloured tile with the
// playlist mark while it is empty or none of its items has a picture.
Rectangle {
    id: pc
    property var covers: []           // file URLs, at most 4 used
    property int tone: 0
    property bool music: false        // a single item's tile: a note instead of the playlist mark
    readonly property var shown: covers.length >= 4 ? covers.slice(0, 4) : covers.slice(0, 1)
    radius: Math.max(6, width / 9)
    color: Theme.tones[((tone % 4) + 4) % 4]
    clip: true
    Icon {
        anchors.centerIn: parent
        visible: pc.shown.length === 0
        name: pc.music ? "note" : "playlist"
        size: Math.round(pc.width * 0.42); stroke: 1.8
        color: Theme.dark ? Qt.alpha("white", 0.9) : Theme.link
    }
    Grid {
        anchors.fill: parent
        columns: pc.shown.length >= 4 ? 2 : 1
        Repeater {
            model: pc.shown.length
            Image {
                required property int index
                width: pc.width / (pc.shown.length >= 4 ? 2 : 1); height: width
                source: pc.shown[index] || ""
                sourceSize.width: 256; sourceSize.height: 256
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }
        }
    }
    // the corners: clip does not round what is inside
    Rectangle { anchors.fill: parent; radius: pc.radius; color: "transparent"; border.width: 1; border.color: Theme.line }
}
