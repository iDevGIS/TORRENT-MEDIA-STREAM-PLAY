import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// The live room beside the host's player (PlayerPage's drawer slot, like TrackPanel): live is the host watching as
// usual, like a live stream, and phones join whenever they like and see the same second (deck/live.py follows the
// player: PlayerPage calls deck.liveFollow). Here: who is watching (4 seats straight to this PC, each can be moved
// out), the room's chat and hearts, and End live (asked first; the room's numbers after).
Item {
    id: panel
    signal close()
    signal keep()                            // Keep going: the host stays on air (and in the player)
    property bool asking: false              // End live asks first
    property bool leaving: false             // asked because the host left the player
    property var ended: null                 // the room's numbers once it ended

    readonly property var room: deck.live
    readonly property var people: room.people || []

    Connections {
        target: deck
        function onLiveEnded(summary) { panel.ended = summary; panel.asking = false }
    }

    ColumnLayout {
        anchors { fill: parent; margins: 18 }
        spacing: 14

        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Rectangle {
                implicitWidth: liveTag.implicitWidth + 18; implicitHeight: 24; radius: 12
                color: room.on ? Theme.live : Theme.card
                Text { id: liveTag; anchors.centerIn: parent; text: room.on ? "● LIVE" : qsTr("Ended"); font.family: Theme.font; font.pixelSize: 11; font.weight: Font.ExtraBold; color: room.on ? "white" : Theme.dim }
            }
            Text {
                Layout.fillWidth: true
                text: room.name || (panel.ended ? panel.ended.name : "")
                elide: Text.ElideRight
                font.family: Theme.font; font.pixelSize: 16; font.weight: Font.Bold; color: Theme.text
            }
            AppButton { kind: "ghost"; compact: true; iconName: "close"; implicitWidth: 32; Accessible.name: qsTr("Close"); onClicked: panel.close() }
        }

        // -- after End live: the room's numbers ---------------------------------------------------------------------
        ColumnLayout {
            visible: !room.on && !!panel.ended
            Layout.fillWidth: true
            spacing: 6
            Text { text: qsTr("Live room ended"); font.family: Theme.font; font.pixelSize: 15; font.weight: Font.Bold; color: Theme.text }
            Text {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: panel.ended ? qsTr("%1 min on air · %2 watched at most · %3 messages · %4 hearts")
                                    .arg(Math.max(1, Math.round((Date.now() / 1000 - panel.ended.since) / 60)))
                                    .arg(panel.ended.peak || 0).arg(panel.ended.messages || 0).arg(panel.ended.hearts || 0) : ""
                font.family: Theme.font; font.pixelSize: 13; color: Theme.dim
            }
        }

        // -- who is watching ----------------------------------------------------------------------------------------
        Text {
            visible: !!room.on
            Layout.fillWidth: true
            text: qsTr("Watching · %1 of %2 · straight to this PC").arg(panel.people.length).arg(room.seats || 4)
            font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
        }
        ColumnLayout {
            visible: !!room.on
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: room.seats || 4
                delegate: Rectangle {
                    id: seat
                    required property int index
                    readonly property var who: index < panel.people.length ? panel.people[index] : null
                    Layout.fillWidth: true
                    implicitHeight: 46
                    radius: 12
                    color: who ? Qt.alpha(Theme.tones[index % 4], 0.85) : "transparent"
                    border.width: 1; border.color: who ? "transparent" : Theme.line
                    RowLayout {
                        anchors { fill: parent; leftMargin: 10; rightMargin: 8 }
                        spacing: 10
                        Rectangle {
                            implicitWidth: 28; implicitHeight: 28; radius: 14
                            color: seat.who ? Qt.rgba(1, 1, 1, 0.35) : Theme.card
                            Text { visible: !!seat.who; anchors.centerIn: parent; text: seat.who ? seat.who.name.charAt(0).toUpperCase() : ""; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Bold; color: Theme.inks[seat.index % 4] }
                            Icon { visible: !seat.who; anchors.centerIn: parent; name: "phone"; size: 14; color: Theme.dim }
                        }
                        Column {
                            Layout.fillWidth: true
                            Text { width: parent.width; elide: Text.ElideRight; text: seat.who ? seat.who.name : qsTr("Free seat"); font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Bold; color: seat.who ? Theme.inks[seat.index % 4] : Theme.dim }
                            Text { visible: !!seat.who; text: seat.who && seat.who.up ? qsTr("Watching") : qsTr("Connecting…"); font.family: Theme.font; font.pixelSize: 11; color: Theme.inks[seat.index % 4]; opacity: 0.8 }
                        }
                        AbstractButton {
                            id: outBtn
                            visible: !!seat.who
                            implicitWidth: 26; implicitHeight: 26
                            Accessible.name: seat.who ? qsTr("Move %1 out of the room").arg(seat.who.name) : ""
                            onClicked: deck.liveKick(seat.who.device)
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            background: Rectangle { radius: 13; color: Qt.rgba(0, 0, 0, outBtn.hovered ? 0.55 : 0.3) }
                            contentItem: Item { Icon { anchors.centerIn: parent; name: "close"; size: 12; stroke: 2.2; color: "white" } }
                        }
                    }
                }
            }
        }
        Text {
            visible: !!room.on && panel.people.length === 0
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: qsTr("Phones join from their Live tab, whenever they like, and see this second.")
            font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
        }

        // -- the room's chat ----------------------------------------------------------------------------------------
        Rectangle { visible: !!room.on; Layout.fillWidth: true; implicitHeight: 1; color: Theme.line }
        Text {
            visible: !!room.on
            text: qsTr("Chat %1").arg(room.messages || 0)
            font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
        }
        ListView {
            id: chatList
            visible: !!room.on
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 10
            model: room.chat || []
            onCountChanged: positionViewAtEnd()
            delegate: Column {
                required property var modelData
                width: chatList.width
                spacing: 2
                Text { text: modelData.host ? qsTr("You") : modelData.who; font.family: Theme.font; font.pixelSize: 12; font.weight: Font.Bold; color: modelData.host ? Theme.accent : Theme.text }
                Text { width: parent.width; wrapMode: Text.Wrap; text: modelData.text; font.family: Theme.font; font.pixelSize: 13; color: Theme.text }
            }
            Text {
                anchors.centerIn: parent
                visible: chatList.count === 0
                text: room.chatOn ? qsTr("Nobody has said anything yet") : qsTr("Chat is off for this room")
                font.family: Theme.font; font.pixelSize: 13; color: Theme.dim
            }
        }
        Item { visible: !room.on; Layout.fillHeight: true }
        RowLayout {
            visible: !!room.on && !!room.chatOn
            Layout.fillWidth: true
            spacing: 8
            TextField {
                id: say
                objectName: "livePanelSay"
                Layout.fillWidth: true
                implicitHeight: 38
                placeholderText: qsTr("Say something to the room")
                maximumLength: 300
                font.family: Theme.font; font.pixelSize: 13
                color: Theme.text
                leftPadding: 12
                background: Rectangle { radius: 10; color: Theme.card; border.width: 1; border.color: say.activeFocus ? Theme.accent : Theme.line }
                onAccepted: { deck.liveSay(text); text = "" }
            }
            AppButton {
                compact: true
                kind: "primary"
                text: qsTr("Send")
                enabled: say.text.trim() !== ""
                onClicked: { deck.liveSay(say.text); say.text = "" }
            }
        }
        Text {
            visible: !!room.on
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: qsTr("%n heart(s) · chat isn't saved after the room ends", "", room.hearts || 0)
            font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
        }

        // -- End live (asks first) ----------------------------------------------------------------------------------
        AppButton {
            visible: !!room.on && !panel.asking
            Layout.fillWidth: true
            danger: true
            text: qsTr("End live")
            onClicked: panel.asking = true
        }
        ColumnLayout {
            visible: !!room.on && panel.asking
            Layout.fillWidth: true
            spacing: 8
            Text {
                visible: panel.leaving
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("Leaving the player ends the live room.")
                font.family: Theme.font; font.pixelSize: 14; font.weight: Font.Bold; color: Theme.text
            }
            Text {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("%n phone(s) are watching. The video stops for everyone; it stays on this PC.", "", panel.people.length)
                font.family: Theme.font; font.pixelSize: 13; color: Theme.text
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                AppButton { Layout.fillWidth: true; text: qsTr("Keep going"); onClicked: { panel.asking = false; panel.keep() } }
                AppButton { Layout.fillWidth: true; kind: "primary"; danger: true; text: qsTr("End live"); onClicked: deck.liveEnd() }
            }
        }
    }
}
