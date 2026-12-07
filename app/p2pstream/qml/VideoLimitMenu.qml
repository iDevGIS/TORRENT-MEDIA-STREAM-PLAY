import QtQuick
import QtQuick.Controls.Basic

// One video's own speed limits (bytes/s; 0 = the same as all videos), from the player's download drawer and the
// details dialog. Its own file, not a mode of LimitMenu: a Repeater whose model changes after the menu is built
// puts its rows at the end of the menu (CLAUDE.md), so both models here never change.
StyledMenu {
    id: menu
    property var lesson: null           // the video's status (down_limit, up_limit)
    readonly property var steps: [0, 128 * 1024, 256 * 1024, 512 * 1024, 1048576, 2 * 1048576, 5 * 1048576, 10 * 1048576]
    readonly property int downNow: lesson ? (lesson.down_limit || 0) : 0
    readonly property int upNow: lesson ? (lesson.up_limit || 0) : 0
    function allName(v) { return v > 0 ? Theme.rate(v) : v < 0 ? qsTr("Don’t upload (0 B/s)") : qsTr("No limit") }
    function name(v, all) { return v > 0 ? Theme.rate(v) : qsTr("Same as all videos") + " (" + allName(all) + ")" }
    function set(down, up) { if (lesson) backend.setVideoLimits(lesson.id, down, up) }

    width: 300
    Header { text: qsTr("Download limit for this video") }
    Repeater {
        model: menu.steps
        StyledMenuItem {
            implicitHeight: 32
            text: menu.name(modelData, backend.totals.downLimit || 0); tickable: true
            ticked: menu.downNow === modelData
            onTriggered: menu.set(modelData, menu.upNow)
        }
    }
    MenuSeparator { contentItem: Rectangle { implicitHeight: 1; color: Theme.line } }
    Header { text: qsTr("Upload limit for this video") }
    Repeater {
        model: menu.steps
        StyledMenuItem {
            implicitHeight: 32
            text: menu.name(modelData, backend.totals.upLimit || 0); tickable: true
            ticked: menu.upNow === modelData
            onTriggered: menu.set(menu.downNow, modelData)
        }
    }
    Text {
        width: 288
        leftPadding: 10; rightPadding: 10; topPadding: 6; bottomPadding: 8
        wrapMode: Text.Wrap
        text: qsTr("This video’s limit also holds back computers on your local network. It can’t make the video faster than the limit for all videos.")
        font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
    }

    component Header: Text {
        leftPadding: 10; topPadding: 8; bottomPadding: 4
        font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.4
        color: Theme.faint
    }
}
