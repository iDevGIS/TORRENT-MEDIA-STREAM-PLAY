import QtQuick
import QtQuick.Controls.Basic

// How long one song of a playlist fades into the next: 0 (off) to 15 seconds (backend.crossfade, crossfade.py).
// One pill in three parts: − and + step a second; the middle says the length and switches between off and the
// length used last (backend.crossfadeLast). In the playing list's panel (QueuePanel) and on the Playlists page.
Rectangle {
    id: fs
    readonly property int secs: backend.crossfade
    readonly property bool lit: secs > 0
    implicitHeight: 34
    implicitWidth: 34 + mid.implicitWidth + 34
    radius: 10
    color: lit ? Qt.alpha(Theme.accent, 0.18) : Theme.card
    border.width: 1; border.color: lit ? Qt.alpha(Theme.accent, 0.6) : Theme.line

    component Step: AbstractButton {
        id: sb
        property string glyph: ""
        width: 34; height: fs.height
        hoverEnabled: true
        opacity: enabled ? 1 : 0.3
        autoRepeat: true
        HoverHandler { cursorShape: sb.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
        background: Rectangle { radius: 9; anchors.fill: parent; anchors.margins: 3; color: sb.hovered && sb.enabled ? Theme.hover : "transparent" }
        contentItem: Item { Icon { anchors.centerIn: parent; name: sb.glyph; size: 14; color: fs.lit ? Theme.link : Theme.dim } }
    }

    Step {
        objectName: "fadeLess"
        anchors.left: parent.left
        glyph: "minus"
        enabled: fs.secs > 0
        Accessible.name: qsTr("Shorter crossfade")
        onClicked: backend.crossfade = fs.secs - 1
    }
    AbstractButton {
        id: mid
        objectName: "fadeToggle"
        anchors { left: parent.left; right: parent.right; leftMargin: 34; rightMargin: 34 }
        height: parent.height
        implicitWidth: midRow.implicitWidth + 12
        hoverEnabled: true
        Accessible.name: midText.text
        Accessible.checkable: true
        Accessible.checked: fs.lit
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        onClicked: backend.crossfade = fs.lit ? 0 : backend.crossfadeLast
        contentItem: Item {
            Row {
                id: midRow
                anchors.centerIn: parent
                spacing: 7
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "crossfade"; size: 16; color: fs.lit ? Theme.link : Theme.dim }
                Text {
                    id: midText
                    anchors.verticalCenter: parent.verticalCenter
                    text: fs.lit ? qsTr("Crossfade · %1 s").arg(fs.secs) : qsTr("Crossfade off")
                    font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Medium
                    font.features: { "tnum": 1 }
                    color: fs.lit ? Theme.link : Theme.text
                }
            }
        }
    }
    Step {
        objectName: "fadeMore"
        anchors.right: parent.right
        glyph: "plus"
        enabled: fs.secs < 15
        Accessible.name: qsTr("Longer crossfade")
        onClicked: backend.crossfade = fs.secs + 1
    }
}
