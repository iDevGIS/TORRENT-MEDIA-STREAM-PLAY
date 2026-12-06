import QtQuick
import QtQuick.Controls.Basic

// Speed limits for all videos (bytes/s, 0 = none, upload -1 = don't upload).
// Opened from the sidebar's Online card and from the player's download drawer.
StyledMenu {
    id: menu
    readonly property var limitSteps: [0, 512 * 1024, 1048576, 2 * 1048576, 5 * 1048576, 10 * 1048576, 20 * 1048576]
    function limitName(v) { return v > 0 ? Theme.rate(v) : v < 0 ? qsTr("Don’t upload (0 B/s)") : qsTr("No limit") }

    width: 260
    LimitHeader { text: qsTr("Download limit") }
    Repeater {
        model: menu.limitSteps
        StyledMenuItem {
            implicitHeight: 32
            text: menu.limitName(modelData); checkable: true
            checked: (backend.totals.downLimit || 0) === modelData
            onTriggered: backend.setRateLimits(modelData, backend.totals.upLimit || 0)
        }
    }
    MenuSeparator { contentItem: Rectangle { implicitHeight: 1; color: Theme.line } }
    LimitHeader { text: qsTr("Upload limit") }
    Repeater {
        model: menu.limitSteps.concat([-1])
        StyledMenuItem {
            implicitHeight: 32
            text: menu.limitName(modelData); checkable: true
            checked: (backend.totals.upLimit || 0) === modelData
            onTriggered: backend.setRateLimits(backend.totals.downLimit || 0, modelData)
        }
    }
    Text {
        width: 248
        leftPadding: 10; rightPadding: 10; topPadding: 6; bottomPadding: 8
        wrapMode: Text.Wrap
        text: qsTr("Speed limits don’t apply to computers on the same local network. “Don’t upload” stops sharing with everyone.")
        font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
    }

    component LimitHeader: Text {
        leftPadding: 10; topPadding: 8; bottomPadding: 4
        font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.4
        color: Theme.faint
    }

}
