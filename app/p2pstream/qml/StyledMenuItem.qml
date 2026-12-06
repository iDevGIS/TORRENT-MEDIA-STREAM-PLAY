import QtQuick
import QtQuick.Controls.Basic

MenuItem {
    id: mi
    property string iconName: ""
    property string hint: ""          // right-aligned text: shortcut or current value
    property bool danger: false
    // A tick that only shows a state kept elsewhere (backend.upscale === "fsr"...). Not MenuItem's own checkable
    // and checked: a click toggles checked itself, which breaks a "checked: backend..." binding for good, so the
    // tick stopped following the setting (H key, another row) and rows looked as if they could not be switched.
    property bool tickable: false
    property bool ticked: false
    Accessible.checkable: tickable
    Accessible.checked: ticked
    implicitHeight: 36
    implicitWidth: 240
    leftPadding: 8
    rightPadding: 14
    // an item with its own icon that can be ticked shows the icon (in the accent colour when on) and a tick at the end
    readonly property bool iconCheck: tickable && iconName !== ""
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
                name: mi.tickable && !mi.iconCheck ? (mi.ticked ? "check" : "") : mi.iconName
                size: 17
                stroke: mi.tickable && !mi.iconCheck ? 2.4 : 1.9
                color: !mi.enabled ? Theme.faint
                     : mi.tickable && (!mi.iconCheck || mi.ticked) ? Theme.accent
                     : mi.danger ? Theme.err : Theme.dim
            }
        }
        Text {
            // the icon (18) and the row's gaps, the hint, the end tick and the submenu arrow
            width: mi.availableWidth - 18 - parent.spacing * (mi.iconCheck ? 3 : 2) - hintText.implicitWidth
                   - (mi.iconCheck ? 16 : 0) - (mi.subMenu ? 18 : 0)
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
        Item {
            visible: mi.iconCheck
            width: 16; height: 16
            anchors.verticalCenter: parent.verticalCenter
            Icon { anchors.centerIn: parent; name: mi.ticked ? "check" : ""; size: 15; stroke: 2.4; color: Theme.accent }
        }
    }
    background: Rectangle {
        radius: 9
        color: mi.highlighted ? Theme.hover : "transparent"
    }
}
