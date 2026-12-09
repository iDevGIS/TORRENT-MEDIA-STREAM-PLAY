import QtQuick

// A phone's tile on the Phones page: iPhone/iPad in lavender (an iPhone outline), Android in mint (a punch-hole phone),
// with an online dot.
Rectangle {
    id: tile
    property var phone: null
    property real size: 36
    readonly property bool apple: phone && phone.kind === "ios"
    readonly property bool tablet: phone && /ipad|tab/i.test(phone.model || "")
    width: size; height: size
    radius: size * 0.28
    // the design's tiles: iPhone lavender, Android mint, dark ink on both
    gradient: Gradient {
        GradientStop { position: 0; color: tile.apple ? "#B8ACF5" : "#9BE3BE" }
        GradientStop { position: 1; color: tile.apple ? "#A9DCE8" : "#6CCFC0" }
    }
    Icon {
        anchors.centerIn: parent
        name: tile.tablet ? "tablet" : tile.apple ? "iphone" : tile.phone && tile.phone.kind === "android" ? "android" : "phone"
        size: tile.size / 2
        color: "#1E1B33"
    }
    Rectangle {
        visible: tile.size < 48
        anchors { right: parent.right; bottom: parent.bottom; margins: -3 }
        width: 12; height: 12; radius: 6
        color: tile.phone && tile.phone.online ? Theme.green : Theme.dark ? "#4A5060" : "#B9BFCB"
        border.width: 2; border.color: Theme.card
    }
}
