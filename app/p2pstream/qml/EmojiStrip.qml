import QtQuick

// A row of emoji for the live chat: tap one to put it in the message (picked).
Rectangle {
    id: strip
    signal picked(string emoji)
    property bool dark: true
    readonly property var emojis: ["😂", "❤️", "🔥", "👏", "😍", "😮", "😢", "🎉", "👍", "🙏", "💯", "🍿"]
    implicitWidth: row.implicitWidth + 12
    implicitHeight: 40
    radius: 20
    color: dark ? Qt.rgba(0, 0, 0, 0.62) : Theme.card
    border.width: 1; border.color: dark ? Qt.rgba(1, 1, 1, 0.16) : Theme.line
    Row {
        id: row
        anchors.centerIn: parent
        spacing: 0
        Repeater {
            model: strip.emojis
            delegate: Rectangle {
                id: e
                required property string modelData
                width: 32; height: 32; radius: 16
                color: tap.containsMouse ? (strip.dark ? Qt.rgba(1, 1, 1, 0.14) : Theme.hover) : "transparent"
                scale: tap.pressed ? 0.85 : 1
                Behavior on scale { NumberAnimation { duration: 90 } }
                Accessible.name: e.modelData
                Text { anchors.centerIn: parent; text: e.modelData; font.family: "Segoe UI Emoji"; font.pixelSize: 19 }
                MouseArea { id: tap; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: strip.picked(e.modelData) }
            }
        }
    }
}
