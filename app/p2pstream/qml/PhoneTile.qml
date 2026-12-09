import QtQuick

// A phone's tile on the Phones page: iPhone/iPad in the accent tint (an iPhone outline), Android in green (the robot),
// with an online dot.
Rectangle {
    id: tile
    property var phone: null
    property real size: 36
    readonly property bool apple: phone && phone.kind === "ios"
    readonly property bool tablet: phone && /ipad|tab/i.test(phone.model || "")
    width: size; height: size
    radius: size * 0.28
    color: apple ? Theme.accentSoft : Theme.greenSoft
    Icon {
        anchors.centerIn: parent
        name: tile.tablet ? "tablet" : tile.apple ? "iphone" : tile.phone && tile.phone.kind === "android" ? "android" : "phone"
        size: tile.size / 2 * (name === "android" ? 1.25 : 1)    // the robot's head is wide and low: a little bigger
        color: tile.apple ? Theme.link : Theme.greenInk
    }
    Rectangle {
        visible: tile.size < 48
        anchors { right: parent.right; bottom: parent.bottom; margins: -3 }
        width: 12; height: 12; radius: 6
        color: tile.phone && tile.phone.online ? Theme.green : Theme.dark ? "#4A5060" : "#B9BFCB"
        border.width: 2; border.color: Theme.card
    }
}
