import QtQuick
import QtQuick.Controls.Basic

// How many peers at once: for all videos (video: false; the setting peerLimit, 0 = the standard number) or one
// video's own number (video: true, `lesson` = its status; 0 = the same as all videos). From the Peers page.
// `video` is set where the menu is made and never changes: a Repeater whose model changes after the menu is built
// puts its rows at the end (CLAUDE.md).
StyledMenu {
    id: menu
    property bool video: false
    property var lesson: null
    readonly property var steps: video ? [0, 5, 10, 20, 50, 100] : [0, 20, 50, 100, 300, 500]
    readonly property int standard: backend.totals.peerStandard || 200
    readonly property int all: backend.totals.peerLimit || 0            // the number for all videos, 0 = standard
    readonly property int now: video ? (lesson ? (lesson.peer_limit || 0) : 0) : all
    function name(v) {
        if (v > 0) return String(v)
        return video ? qsTr("Same as all videos") + " (" + (all || standard) + ")" : qsTr("Standard (%1)").arg(standard)
    }
    function set(v) {
        if (!video) backend.setPeerLimit(v)
        else if (lesson) backend.setVideoPeerLimit(lesson.id, v)
    }

    width: 300
    Header { text: menu.video ? qsTr("Most peers at once for this video") : qsTr("Most peers at once for all videos") }
    Repeater {
        model: menu.steps
        StyledMenuItem {
            implicitHeight: 32
            text: menu.name(modelData); tickable: true
            ticked: menu.now === modelData
            onTriggered: menu.set(modelData)
        }
    }
    // Any number: type it and press Enter or Set. Ticked when the limit is not one of the steps.
    Item {
        id: row
        readonly property bool custom: menu.now > 0 && menu.steps.indexOf(menu.now) < 0
        readonly property int typed: parseInt(field.text) || 0
        function reset() { field.text = row.custom ? menu.now : "" }
        function go() { if (row.typed >= 2) { menu.set(row.typed); menu.close() } }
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
                objectName: "peerLimitField"
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: 80; implicitHeight: 32
                horizontalAlignment: TextInput.AlignRight
                validator: IntValidator { bottom: 2; top: 9999 }
                inputMethodHints: Qt.ImhDigitsOnly
                selectByMouse: true
                placeholderText: "30"; placeholderTextColor: Theme.faint
                color: Theme.text
                font.family: Theme.mono; font.pixelSize: 13
                rightPadding: 8
                Accessible.name: qsTr("Custom number of peers")
                background: Rectangle { radius: 8; color: Theme.card; border.color: field.activeFocus ? Theme.accent : Theme.line }
                onAccepted: row.go()
            }
            AppButton {
                anchors.verticalCenter: parent.verticalCenter
                compact: true; implicitHeight: 30
                text: qsTr("Set"); enabled: row.typed >= 2; opacity: enabled ? 1 : 0.5
                onClicked: row.go()
            }
        }
    }
    Text {
        width: 288
        leftPadding: 10; rightPadding: 10; topPadding: 6; bottomPadding: 8
        wrapMode: Text.Wrap
        text: menu.video ? qsTr("A video can have fewer peers than all videos together, never more. At least 2.")
                         : qsTr("Fewer peers is lighter on your router and this PC, but videos may start and download slower.")
        font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
    }

    onAboutToShow: row.reset()

    component Header: Text {
        leftPadding: 10; topPadding: 8; bottomPadding: 4
        font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.4
        color: Theme.faint
    }
}
