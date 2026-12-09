import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects

// Button with an icon and text. kind: "primary" (flat accent fill), "soft" (card + border), "ghost".
Button {
    id: b
    property string kind: "soft"
    property string iconName: ""
    property real iconSize: 17
    property color ink: kind === "primary" ? "white" : Theme.text
    property bool compact: false
    property bool danger: false           // primary only: red, for a step that can't be undone (Unpair)

    implicitHeight: compact ? 34 : 42
    leftPadding: text.length ? (compact ? 12 : 16) : 0
    rightPadding: text.length ? (compact ? 14 : 18) : 0
    implicitWidth: text.length ? implicitContentWidth + leftPadding + rightPadding : implicitHeight
    font.family: Theme.font
    font.pixelSize: compact ? 13 : 14
    font.weight: kind === "primary" ? Font.DemiBold : Font.Medium
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus

    property bool pill: false             // fully round ends (a circle when there is no text)
    readonly property real corner: pill ? height / 2 : compact ? 10 : 12

    // The Button sizes contentItem to the space inside the padding: the row is centred in it, so an icon-only
    // button keeps its icon in the middle (a bare Row got stretched and drew the icon at its left edge).
    contentItem: Item {
        implicitWidth: row.implicitWidth
        implicitHeight: row.implicitHeight
    Row {
        id: row
        spacing: 8
        anchors.centerIn: parent
        Icon {
            visible: b.iconName !== ""
            name: b.iconName
            size: b.iconSize
            color: b.ink
            stroke: b.kind === "primary" ? 2.1 : 1.9
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            visible: b.text.length > 0
            text: b.text
            font: b.font
            color: b.ink
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    }

    background: Item {
        implicitHeight: b.implicitHeight
        Rectangle {
            id: bgRect
            anchors.fill: parent
            radius: b.corner
            visible: b.kind !== "primary"
            color: b.kind === "ghost" ? (b.hovered ? Theme.hover : "transparent")
                                      : (b.hovered ? Qt.tint(Theme.card, Theme.hover) : Theme.card)
            border.width: b.kind === "soft" ? 1 : 0
            border.color: Theme.line
        }
        Rectangle {
            id: prim
            anchors.fill: parent
            radius: b.corner
            visible: b.kind === "primary"
            opacity: b.enabled ? 1 : 0.5
            color: b.danger ? (b.down ? "#A82A22" : b.hovered ? "#D2433A" : "#C8342A")
                 : b.down ? Qt.darker(Theme.primary, 1.08) : b.hovered ? Theme.primaryHover : Theme.primary
            Behavior on color { ColorAnimation { duration: 100 } }
        }
        Rectangle {   // keyboard focus ring
            anchors.fill: parent
            anchors.margins: -3
            radius: b.corner + 3
            color: "transparent"
            border.width: 2
            border.color: Theme.accent
            opacity: b.visualFocus ? 0.6 : 0
        }
    }
    opacity: enabled ? 1 : 0.55
}
