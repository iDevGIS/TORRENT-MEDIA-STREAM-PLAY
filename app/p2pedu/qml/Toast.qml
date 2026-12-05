import QtQuick

// Short message at the bottom of the window.
Rectangle {
    id: t
    property string kind: "info"
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom
    anchors.bottomMargin: shown ? 28 : -height
    property bool shown: false
    width: Math.min(row.implicitWidth + 36, parent.width - 48)
    height: 46
    radius: 14
    color: Theme.dark ? "#ECEEF2" : "#151922"
    z: 100
    Behavior on anchors.bottomMargin { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

    function show(k, text) {
        kind = k
        label.text = text
        shown = true
        hideTimer.restart()
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 10
        Icon {
            name: t.kind === "error" ? "alert" : "check"
            size: 18
            color: t.kind === "error" ? (Theme.dark ? "#B42318" : "#FFB4A8") : (Theme.dark ? "#146B3B" : "#7EE2AE")
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            id: label
            font.family: Theme.font
            font.pixelSize: 13
            color: Theme.dark ? "#0E1116" : "#F1F3F7"
            elide: Text.ElideRight
            width: Math.min(implicitWidth, t.parent ? t.parent.width - 120 : 600)
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    Timer { id: hideTimer; interval: 4200; onTriggered: t.shown = false }
}
