import QtQuick
import QtQuick.Controls.Basic

// The library's views in one bar: every view is its icon, and the one in use also says its name.
Rectangle {
    id: sw
    property string view: "grid"
    signal picked(string view)
    readonly property var views: [
        { id: "grid", icon: "viewGrid", name: qsTr("Grid") },
        { id: "tiles", icon: "viewTiles", name: qsTr("Icons") },
        { id: "list", icon: "viewList", name: qsTr("List") },
        { id: "details", icon: "viewDetails", name: qsTr("Details") },
        { id: "tree", icon: "viewTree", name: qsTr("Tree") }
    ]
    implicitWidth: row.implicitWidth + 8
    implicitHeight: 38
    radius: 12
    color: Theme.card
    border.color: Theme.line

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 2
        Repeater {
            model: sw.views
            AbstractButton {
                id: seg
                required property var modelData
                readonly property bool on: sw.view === modelData.id
                objectName: "view-" + modelData.id
                hoverEnabled: true
                implicitHeight: 30
                implicitWidth: on ? 30 + label.implicitWidth + 12 : 34
                Behavior on implicitWidth { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                Accessible.name: modelData.name
                onClicked: sw.picked(modelData.id)
                clip: true
                background: Rectangle {
                    radius: 9
                    color: seg.on ? Theme.accentSoft : seg.hovered ? Theme.hover : "transparent"
                    border.color: seg.on ? Qt.alpha(Theme.accent, 0.45) : "transparent"
                }
                contentItem: Item {
                    Icon {
                        x: 8
                        anchors.verticalCenter: parent.verticalCenter
                        name: seg.modelData.icon
                        size: 17
                        color: seg.on ? Theme.accent : seg.hovered ? Theme.text : Theme.dim
                    }
                    Text {
                        id: label
                        x: 31
                        anchors.verticalCenter: parent.verticalCenter
                        text: seg.modelData.name
                        opacity: seg.on ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 160 } }
                        font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold
                        color: Theme.link
                    }
                }
            }
        }
    }
}
