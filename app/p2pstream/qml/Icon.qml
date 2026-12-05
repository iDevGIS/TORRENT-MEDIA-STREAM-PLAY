import QtQuick
import QtQuick.Shapes
import "Icons.js" as Icons

// Stroke icon from Icons.js, drawn on a 24-unit grid and scaled to `size`.
Item {
    id: root
    property string name: ""
    property real size: 18
    property color color: "black"
    property bool filled: false
    property real stroke: 1.9
    implicitWidth: size
    implicitHeight: size

    Shape {
        width: 24
        height: 24
        scale: root.size / 24
        transformOrigin: Item.TopLeft
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: root.filled ? "transparent" : root.color
            fillColor: root.filled ? root.color : "transparent"
            strokeWidth: root.stroke
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: Icons.get(root.name) }
        }
    }
}
