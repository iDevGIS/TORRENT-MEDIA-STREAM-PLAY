import QtQuick
import QtQuick.Controls.Basic

Menu {
    id: m
    padding: 6
    font.family: Theme.font
    font.pixelSize: 13
    background: Rectangle {
        implicitWidth: 240
        radius: 14
        color: Theme.pop
        border.color: Theme.line
        border.width: 1
    }
    delegate: StyledMenuItem {}
}
