import QtQuick
import QtQuick.Controls.Basic

// One video's own speed limits (bytes/s; 0 = the same as all videos), from the player's download drawer and the
// details dialog. Its own file, not a mode of LimitMenu: a Repeater whose model changes after the menu is built
// puts its rows at the end of the menu (CLAUDE.md), so both models here never change.
StyledMenu {
    id: menu
    property var lesson: null           // the video's status (down_limit, up_limit)
    readonly property var steps: [0, 256 * 1024, 512 * 1024, 1048576, 2 * 1048576, 5 * 1048576]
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
    CustomRow { id: downCustom; now: menu.downNow; label: qsTr("Custom download limit in KB/s"); onApply: v => menu.set(v, menu.upNow) }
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
    CustomRow { id: upCustom; now: menu.upNow; label: qsTr("Custom upload limit in KB/s"); onApply: v => menu.set(menu.downNow, v) }
    Text {
        width: 288
        leftPadding: 10; rightPadding: 10; topPadding: 6; bottomPadding: 8
        wrapMode: Text.Wrap
        text: qsTr("This video’s limit also holds back computers on your local network. It can’t make the video faster than the limit for all videos.")
        font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
    }

    onAboutToShow: { downCustom.reset(); upCustom.reset() }

    // Any value, in KB/s: type it and press Enter or Set. Ticked when the limit is not one of the steps.
    component CustomRow: Item {
        id: row
        property int now: 0                 // the limit now, bytes/s
        property string label: ""
        signal apply(int v)
        readonly property bool custom: now > 0 && menu.steps.indexOf(now) < 0
        readonly property int typed: parseInt(field.text) || 0
        function reset() { field.text = row.custom ? Math.round(row.now / 1024) : "" }
        function go() { if (row.typed > 0) { row.apply(row.typed * 1024); menu.close() } }
        width: menu.availableWidth; implicitHeight: 42
        Row {
            anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
            spacing: 10
            Item {
                width: 18; height: 18
                anchors.verticalCenter: parent.verticalCenter
                Icon { anchors.centerIn: parent; name: row.custom ? "check" : ""; size: 17; stroke: 2.4; color: Theme.accent }
            }
            Text {
                text: qsTr("Custom"); anchors.verticalCenter: parent.verticalCenter
                font.family: Theme.font; font.pixelSize: 13; color: Theme.text
            }
            TextField {
                id: field
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: 80; implicitHeight: 32
                horizontalAlignment: TextInput.AlignRight
                validator: IntValidator { bottom: 1; top: 999999 }
                inputMethodHints: Qt.ImhDigitsOnly
                selectByMouse: true
                placeholderText: "300"; placeholderTextColor: Theme.faint
                color: Theme.text
                font.family: Theme.mono; font.pixelSize: 13
                rightPadding: 8
                Accessible.name: row.label
                background: Rectangle { radius: 8; color: Theme.card; border.color: field.activeFocus ? Theme.accent : Theme.line }
                onAccepted: row.go()
            }
            Text {
                text: "KB/s"; anchors.verticalCenter: parent.verticalCenter
                font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
            }
            AppButton {
                anchors.verticalCenter: parent.verticalCenter
                compact: true; implicitHeight: 30
                text: qsTr("Set"); enabled: row.typed > 0; opacity: enabled ? 1 : 0.5
                onClicked: row.go()
            }
        }
    }

    component Header: Text {
        leftPadding: 10; topPadding: 8; bottomPadding: 4
        font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.4
        color: Theme.faint
    }
}
