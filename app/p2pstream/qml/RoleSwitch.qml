import QtQuick

// Viewer | Remote, as on the Phones page's rows. Only shows the role: a pick goes to PhonesPage.pickRole, which asks
// before making a phone a Remote (the role changes only when the PC says so).
Rectangle {
    id: sw
    property string role: "viewer"
    signal picked(string role)
    implicitWidth: row.implicitWidth + 4
    implicitHeight: 30
    radius: 9
    color: Theme.tile
    Accessible.role: Accessible.Grouping
    Row {
        id: row
        anchors.centerIn: parent
        spacing: 0
        Repeater {
            model: [["viewer", qsTr("Viewer"), "eye"], ["remote", qsTr("Remote"), "remote"]]
            delegate: Rectangle {
                required property var modelData
                readonly property bool on: sw.role === modelData[0]
                width: inner.implicitWidth + 20; height: 26; radius: 7
                color: on ? Theme.card : "transparent"
                Accessible.role: Accessible.RadioButton
                Accessible.name: modelData[1]
                Accessible.checked: on
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: sw.picked(parent.modelData[0]) }
                Row {
                    id: inner
                    anchors.centerIn: parent
                    spacing: 5
                    Icon { anchors.verticalCenter: parent.verticalCenter; name: modelData[2]; size: 12; stroke: 2.2
                           color: on ? (modelData[0] === "remote" ? Theme.accent : Theme.text) : Theme.faint }
                    Text { anchors.verticalCenter: parent.verticalCenter; text: modelData[1]
                           font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold
                           color: on ? (modelData[0] === "remote" ? Theme.accent : Theme.text) : Theme.faint }
                }
            }
        }
    }
}
