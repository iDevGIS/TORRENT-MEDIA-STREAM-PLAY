import QtQuick

// A phone's tile on the Phones page: a soft tile in the app's own colours (Android in the accent's indigo, iPhone/iPad
// in lavender: the shape of the icon says which), with an online dot. The phone app's mint and lavender clashed here.
Rectangle {
    id: tile
    property var phone: null
    property real size: 36
    readonly property bool apple: phone && phone.kind === "ios"
    readonly property bool tablet: phone && /ipad|tab/i.test(phone.model || "")
    readonly property color hue: Theme.phoneHue(apple)
    width: size; height: size
    radius: size * 0.28
    gradient: Gradient {
        GradientStop { position: 0; color: Qt.tint(Theme.card, Qt.alpha(tile.hue, Theme.dark ? 0.30 : 0.20)) }
        GradientStop { position: 1; color: Qt.tint(Theme.card, Qt.alpha(tile.hue, Theme.dark ? 0.14 : 0.10)) }
    }
    border.width: 1
    border.color: Qt.alpha(tile.hue, Theme.dark ? 0.40 : 0.30)
    Icon {
        anchors.centerIn: parent
        name: tile.tablet ? "tablet" : tile.apple ? "iphone" : tile.phone && tile.phone.kind === "android" ? "android" : "phone"
        size: tile.size / 2
        color: Theme.phoneInk(tile.hue)
    }
    Rectangle {
        visible: tile.size < 48
        anchors { right: parent.right; bottom: parent.bottom; margins: -3 }
        width: 12; height: 12; radius: 6
        color: tile.phone && tile.phone.online ? Theme.green : Theme.dark ? "#4A5060" : "#B9BFCB"
        border.width: 2; border.color: Theme.card
    }
}
