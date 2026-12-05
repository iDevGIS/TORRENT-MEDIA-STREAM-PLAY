import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects

// Button with an icon and text. kind: "primary" (gradient + glow), "soft" (card + border), "ghost".
Button {
    id: b
    property string kind: "soft"
    property string iconName: ""
    property real iconSize: 17
    property color ink: kind === "primary" ? "white" : Theme.text
    property bool compact: false

    implicitHeight: compact ? 34 : 42
    leftPadding: text.length ? (compact ? 12 : 16) : 0
    rightPadding: text.length ? (compact ? 14 : 18) : 0
    implicitWidth: text.length ? implicitContentWidth + leftPadding + rightPadding : implicitHeight
    font.family: Theme.font
    font.pixelSize: compact ? 13 : 14
    font.weight: kind === "primary" ? Font.DemiBold : Font.Medium
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus

    contentItem: Row {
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

    background: Item {
        implicitHeight: b.implicitHeight
        Rectangle {
            id: bgRect
            anchors.fill: parent
            radius: b.compact ? 10 : 12
            visible: b.kind !== "primary"
            color: b.kind === "ghost" ? (b.hovered ? Theme.hover : "transparent")
                                      : (b.hovered ? Qt.tint(Theme.card, Theme.hover) : Theme.card)
            border.width: b.kind === "soft" ? 1 : 0
            border.color: Theme.line
        }
        Rectangle {
            id: prim
            anchors.fill: parent
            radius: b.compact ? 10 : 12
            visible: b.kind === "primary"
            opacity: b.enabled ? 1 : 0.5
            gradient: Gradient {
                GradientStop { position: 0; color: b.hovered ? Qt.lighter(Theme.primaryTop, 1.06) : Theme.primaryTop }
                GradientStop { position: 1; color: Theme.primaryBottom }
            }
            Rectangle {   // top highlight
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 1 }
                height: 1
                radius: 1
                color: Qt.rgba(1, 1, 1, 0.28)
            }
            layer.enabled: b.kind === "primary" && b.enabled
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: Theme.glow
                shadowBlur: 0.8
                shadowVerticalOffset: 5
                autoPaddingEnabled: true
            }
        }
        Rectangle {   // keyboard focus ring
            anchors.fill: parent
            anchors.margins: -3
            radius: (b.compact ? 10 : 12) + 3
            color: "transparent"
            border.width: 2
            border.color: Theme.accent
            opacity: b.visualFocus ? 0.6 : 0
        }
    }
    opacity: enabled ? 1 : 0.55
}
