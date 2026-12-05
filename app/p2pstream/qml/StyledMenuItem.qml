import QtQuick
import QtQuick.Controls.Basic

MenuItem {
    id: mi
    property string iconName: ""
    property string hint: ""          // right-aligned text: shortcut or current value
    property bool danger: false
    implicitHeight: 36
    implicitWidth: 240
    leftPadding: 8
    rightPadding: 10
    font.family: Theme.font
    font.pixelSize: 13
    hoverEnabled: true

    arrow: Icon {
        x: mi.width - width - 8
        anchors.verticalCenter: parent.verticalCenter
        visible: mi.subMenu
        name: "chevron"
        size: 14
        color: Theme.dim
    }
    indicator: Item {}

    contentItem: Row {
        spacing: 10
        Item {
            width: 18; height: 18
            anchors.verticalCenter: parent.verticalCenter
            Icon {
                anchors.centerIn: parent
                name: mi.checkable ? (mi.checked ? "check" : "") : mi.iconName
                size: 17
                stroke: mi.checkable ? 2.4 : 1.9
                color: mi.checkable ? Theme.accent : (mi.danger ? Theme.err : Theme.dim)
            }
        }
        Text {
            width: mi.availableWidth - 28 - hintText.implicitWidth - (mi.subMenu ? 18 : 0)
            text: mi.text
            font: mi.font
            color: !mi.enabled ? Theme.faint : mi.danger ? Theme.err : Theme.text
            elide: Text.ElideRight
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            id: hintText
            text: mi.hint
            font.family: Theme.font
            font.pixelSize: 12
            color: Theme.faint
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    background: Rectangle {
        radius: 9
        color: mi.highlighted ? Theme.hover : "transparent"
    }
}
