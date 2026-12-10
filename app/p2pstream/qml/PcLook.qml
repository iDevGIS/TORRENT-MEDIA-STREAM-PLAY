import QtQuick
import QtQuick.Shapes

// A PC's picture on its colour, as phones show it, like a channel's logo (DeckBridge.pcIcon / pcColor).
// The ids are deck.server's LOOK_ICONS / LOOK_COLORS; the phone's pc_look.dart draws the same paths and colours.
Item {
    id: tile
    property string icon: "screen"
    property string tint: "violet"
    property real size: 44
    property real round: size * 0.27
    readonly property var icons: ({ screen: "screen", tv: "telly", laptop: "laptop", home: "house", film: "film",
                                    music: "note", game: "gamepad", star: "star" })
    readonly property var colors: ({ violet: ["#9B8CF2", "#8AA6F2"], sky: ["#8AB8F2", "#8FD6E3"],
                                     mint: ["#7FD6A8", "#6CCFC0"], lime: ["#C7E07A", "#8FD68A"],
                                     amber: ["#F3C27A", "#EFA07A"], coral: ["#F09A8A", "#EE7B8C"],
                                     pink: ["#F29AC8", "#C79BF2"], slate: ["#A7B0C4", "#7E889E"] })
    readonly property var pair: colors[tint] || colors.violet
    implicitWidth: size
    implicitHeight: size

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "transparent"
            fillGradient: LinearGradient {
                x1: 0; y1: 0; x2: tile.width; y2: tile.height
                GradientStop { position: 0; color: tile.pair[0] }
                GradientStop { position: 1; color: tile.pair[1] }
            }
            PathRectangle { width: tile.width; height: tile.height; radius: tile.round }
        }
    }
    Icon {
        visible: tile.icon !== ""
        anchors.centerIn: parent
        name: tile.icons[tile.icon] || "screen"
        size: tile.size * 0.5
        stroke: 2
        color: "#1E1B33"
    }
}
