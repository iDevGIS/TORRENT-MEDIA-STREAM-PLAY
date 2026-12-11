import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// The live room beside the host's player (PlayerPage's drawer slot, like TrackPanel): live is the host watching as
// usual, like a live stream, and phones join whenever they like and see the same second (deck/live.py follows the
// player: PlayerPage calls deck.liveFollow). Here: a header card (on air for, watching, hearts), who is watching
// (4 seats straight to this PC, each can be moved out), the room's chat with emoji and the host's hearts, and End live
// (asked first; the room's numbers after). Nothing in it may be wider than the panel: an emoji row 396 px wide in a
// 364 px column pushed the whole panel past the window's right edge.
Item {
    id: panel
    signal close()
    signal keep()                            // Keep going: the host stays on air (and in the player)
    property bool asking: false              // End live asks first
    property bool leaving: false             // asked because the host left the player
    property bool emojiOpen: false
    property var ended: null                 // the room's numbers once it ended
    property int seenTo: -1                  // the last message number already shown (only newer ones slide in)
    property real now: Date.now() / 1000
    property real bump: 1                    // the header's heart grows a moment when one comes in

    readonly property var room: deck.live
    readonly property var people: room.people || []
    readonly property var chat: room.chat || []
    readonly property var emojis: ["😂", "❤️", "🔥", "👏", "😍", "😮", "😢", "🎉", "👍", "🙏", "💯", "🍿"]

    clip: true

    Connections {
        target: deck
        function onLiveEnded(summary) { panel.ended = summary; panel.asking = false }
    }
    Timer { running: panel.visible && !!room.on; interval: 1000; repeat: true; triggeredOnStart: true; onTriggered: panel.now = Date.now() / 1000 }

    function clock(s) {
        s = Math.max(0, Math.floor(s))
        const h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60, x = s % 60
        const two = (n) => (n < 10 ? "0" : "") + n
        return (h > 0 ? h + ":" + two(m) : m) + ":" + two(x)
    }
    // only emoji (and the joiners that build them): drawn big, with no bubble, as chat apps do
    function onlyEmoji(t) {
        if (!t || t.length > 16) return false
        let n = 0
        for (const ch of t) {
            const c = ch.codePointAt(0)
            if (c === 0x200d || c === 0xfe0f || c === 0x20) continue
            if (c < 0x2190 || (c >= 0x3000 && c < 0x1f000)) return false
            n++
        }
        return n > 0 && n <= 6
    }
    function send() {
        const t = say.text.trim()
        if (t === "") return
        deck.liveSay(t)
        say.text = ""
        panel.emojiOpen = false
    }
    function heart() {
        deck.liveHeart()
        burst.pop(Theme.accent)
    }

    // one number in the header card, with its icon
    component Stat: Rectangle {
        property string icon: ""
        property string value: ""
        property bool hot: false
        property bool mono: false
        property real bump: 1
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: 34
        radius: 11
        color: Theme.dark ? Qt.rgba(0, 0, 0, 0.28) : Qt.rgba(1, 1, 1, 0.7)
        border.width: 1; border.color: Theme.line
        Row {
            anchors.centerIn: parent
            spacing: 7
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                name: parent.parent.icon; size: 15; filled: parent.parent.hot
                color: parent.parent.hot ? Theme.live : Theme.dim
                scale: parent.parent.bump
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: parent.parent.value
                font.family: parent.parent.mono ? Theme.mono : Theme.font
                font.pixelSize: 14; font.weight: Font.Bold; color: Theme.text
            }
        }
    }

    // a heart that floats up from the header's heart count (every heart in the room, in its sender's colour)
    Component {
        id: floater
        Text {
            id: f
            property color ink: "white"
            property real drift: (Math.random() - 0.5) * 40
            text: "❤"
            color: ink
            font.pixelSize: 18 + Math.random() * 8
            opacity: 0
            ParallelAnimation {
                running: true
                onFinished: f.destroy()
                NumberAnimation { target: f; property: "y"; to: f.y - 90 - Math.random() * 40; duration: 1400; easing.type: Easing.OutCubic }
                NumberAnimation { target: f; property: "x"; to: f.x + f.drift; duration: 1400; easing.type: Easing.InOutSine }
                SequentialAnimation {
                    NumberAnimation { target: f; property: "opacity"; to: 1; duration: 160 }
                    PauseAnimation { duration: 700 }
                    NumberAnimation { target: f; property: "opacity"; to: 0; duration: 540 }
                }
                NumberAnimation { target: f; property: "scale"; from: 0.4; to: 1.15; duration: 420; easing.type: Easing.OutBack }
            }
        }
    }

    ColumnLayout {
        anchors { fill: parent; margins: 16 }
        spacing: 14

        // -- the header card: LIVE, the room's name, on air for, watching, hearts --------------------------------------
        Rectangle {
            id: hero
            Layout.fillWidth: true
            implicitHeight: heroCol.implicitHeight + 28
            radius: 18
            border.width: 1
            border.color: room.on ? Theme.liveLine : Theme.line
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: room.on ? Qt.alpha(Theme.live, Theme.dark ? 0.26 : 0.14) : Theme.card }
                GradientStop { position: 1; color: room.on ? Qt.alpha(Theme.accent, Theme.dark ? 0.20 : 0.12) : Theme.card }
            }
            // the hearts float out of here, over the card
            Item { id: burst; anchors.fill: parent; z: 5
                function pop(c) {
                    bumpAnim.restart()
                    if (children.length > 10) return
                    const p = heartChip.mapToItem(burst, heartChip.width / 2 - 9, 0)
                    floater.createObject(burst, { x: p.x, y: p.y, ink: c })
                }
            }
            Connections {
                target: panel
                function onRoomChanged() {
                    const h = room.lastHeart
                    if (!h || !h.n || h.n <= hero.heartsSeen) return
                    const first = hero.heartsSeen < 0
                    hero.heartsSeen = h.n
                    if (first || h.host) return       // the host's own heart already popped when it was sent
                    burst.pop(Theme.faceColors[(h.color || 0) % 8])
                }
            }
            property int heartsSeen: -1

            ColumnLayout {
                id: heroCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                spacing: 10
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Rectangle {
                        implicitWidth: liveRow.implicitWidth + 18; implicitHeight: 24; radius: 12
                        color: room.on ? Theme.live : Theme.tile
                        Row {
                            id: liveRow
                            anchors.centerIn: parent
                            spacing: 6
                            Rectangle {
                                id: dot
                                visible: !!room.on
                                anchors.verticalCenter: parent.verticalCenter
                                width: 7; height: 7; radius: 3.5; color: "white"
                                SequentialAnimation on opacity {
                                    running: !!room.on && panel.visible
                                    loops: Animation.Infinite
                                    NumberAnimation { to: 0.25; duration: 700; easing.type: Easing.InOutSine }
                                    NumberAnimation { to: 1; duration: 700; easing.type: Easing.InOutSine }
                                }
                            }
                            Text { text: room.on ? "LIVE" : qsTr("Ended"); font.family: Theme.font; font.pixelSize: 11; font.weight: Font.ExtraBold; font.letterSpacing: 0.6; color: room.on ? "white" : Theme.dim }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        text: room.name || (panel.ended ? panel.ended.name : "")
                        elide: Text.ElideRight
                        font.family: Theme.font; font.pixelSize: 17; font.weight: Font.Bold; color: Theme.text
                    }
                    AppButton { kind: "ghost"; compact: true; pill: true; iconName: "close"; implicitWidth: 30; implicitHeight: 30; Accessible.name: qsTr("Close"); onClicked: panel.close() }
                }
                Text {
                    visible: !!room.title
                    Layout.fillWidth: true
                    text: room.title || ""
                    elide: Text.ElideRight
                    font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                }
                // three numbers, each with its icon
                RowLayout {
                    visible: !!room.on
                    Layout.fillWidth: true
                    spacing: 8
                    Stat { icon: "eye"; value: String(panel.people.length) }
                    Stat { id: heartChip; icon: "heart"; value: String(room.hearts || 0); hot: true; bump: panel.bump }
                    Stat { icon: "recent"; value: panel.clock(panel.now - (room.since || panel.now)); mono: true }
                }
            }
            SequentialAnimation {
                id: bumpAnim
                NumberAnimation { target: panel; property: "bump"; to: 1.45; duration: 110; easing.type: Easing.OutQuad }
                NumberAnimation { target: panel; property: "bump"; to: 1; duration: 260; easing.type: Easing.OutBack }
            }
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

        // -- who is watching: four seats in a row -------------------------------------------------------------------
        Text {
            visible: !!room.on
            Layout.fillWidth: true
            elide: Text.ElideRight
            text: qsTr("Watching · %1 of %2 · straight to this PC").arg(panel.people.length).arg(room.seats || 4)
            font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.dim
        }
        RowLayout {
            visible: !!room.on
            Layout.fillWidth: true
            spacing: 8
            Repeater {
                model: room.seats || 4
                delegate: Rectangle {
                    id: seat
                    required property int index
                    readonly property var who: index < panel.people.length ? panel.people[index] : null
                    readonly property color ink: who ? Theme.faceColors[(who.color || 0) % 8] : Theme.dim
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: 86
                    radius: 14
                    color: who ? Qt.alpha(ink, Theme.dark ? 0.13 : 0.16) : "transparent"
                    border.width: 1; border.color: who ? Qt.alpha(ink, 0.45) : Theme.line
                    HoverHandler { id: seatHover }

                    Item {
                        id: av
                        width: 46; height: 46
                        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 10 }
                        // a soft ring that breathes while this phone watches
                        Rectangle {
                            anchors.centerIn: parent
                            visible: !!seat.who
                            width: 46; height: 46; radius: 23
                            color: "transparent"; border.width: 2; border.color: seat.ink
                            opacity: seat.who && seat.who.up ? 0.9 : 0.35
                        }
                        LiveFace {
                            visible: !!seat.who
                            anchors.centerIn: parent
                            size: 38; name: seat.who ? seat.who.name : ""; emoji: seat.who ? seat.who.face || "" : ""
                            tone: seat.who ? seat.who.color || 0 : 0
                            pic: seat.who ? seat.who.pic || "" : ""
                        }
                        Rectangle {
                            visible: !seat.who
                            anchors.centerIn: parent
                            width: 38; height: 38; radius: 19; color: Theme.hover
                            border.width: 1; border.color: Theme.line
                            Icon { anchors.centerIn: parent; name: "phone"; size: 15; color: Theme.faint }
                        }
                        // watching (green) or still connecting (amber)
                        Rectangle {
                            visible: !!seat.who
                            width: 12; height: 12; radius: 6
                            anchors { right: parent.right; bottom: parent.bottom; rightMargin: 1; bottomMargin: 1 }
                            color: seat.who && seat.who.up ? Theme.green : Theme.amberDot
                            border.width: 2; border.color: Theme.side
                        }
                    }
                    Text {
                        anchors { left: parent.left; right: parent.right; top: av.bottom; topMargin: 6; leftMargin: 6; rightMargin: 6 }
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        text: seat.who ? seat.who.name : qsTr("Free seat")
                        font.family: Theme.font; font.pixelSize: 11; font.weight: seat.who ? Font.Bold : Font.Normal
                        color: seat.who ? Theme.text : Theme.faint
                    }
                    AbstractButton {
                        id: outBtn
                        visible: !!seat.who && (seatHover.hovered || outBtn.activeFocus)
                        anchors { right: parent.right; top: parent.top; margins: 5 }
                        implicitWidth: 22; implicitHeight: 22
                        Accessible.name: seat.who ? qsTr("Move %1 out of the room").arg(seat.who.name) : ""
                        onClicked: deck.liveKick(seat.who.device)
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        background: Rectangle { radius: 11; color: outBtn.hovered ? Theme.live : Qt.rgba(0, 0, 0, 0.45) }
                        contentItem: Item { Icon { anchors.centerIn: parent; name: "close"; size: 10; stroke: 2.4; color: "white" } }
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
        Rectangle {
            visible: !!room.on
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 16
            color: Theme.dark ? Qt.rgba(0, 0, 0, 0.22) : Theme.card
            border.width: 1; border.color: Theme.line

            RowLayout {
                id: chatHead
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                spacing: 8
                Icon { name: "chat"; size: 15; color: Theme.dim }
                Text { text: qsTr("Chat"); font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Bold; color: Theme.text }
                Rectangle {
                    visible: (room.messages || 0) > 0
                    implicitWidth: Math.max(20, countText.implicitWidth + 12); implicitHeight: 18; radius: 9
                    color: Theme.accentSoft
                    Text { id: countText; anchors.centerIn: parent; text: room.messages || 0; font.family: Theme.font; font.pixelSize: 11; font.weight: Font.Bold; color: Theme.accent }
                }
                Item { Layout.fillWidth: true }
            }

            ListView {
                id: chatList
                anchors { left: parent.left; right: parent.right; top: chatHead.bottom; bottom: parent.bottom; margins: 12; topMargin: 8 }
                clip: true
                spacing: 4
                model: panel.chat
                boundsBehavior: Flickable.StopAtBounds
                onCountChanged: Qt.callLater(positionViewAtEnd)
                delegate: Item {
                    id: msg
                    required property var modelData
                    required property int index
                    readonly property bool mine: !!modelData.host
                    readonly property var prev: index > 0 ? panel.chat[index - 1] : null
                    // a run of messages from one sender: the face and the name only on the first
                    readonly property bool cont: !!prev && !!prev.host === mine && prev.who === modelData.who
                                                 && (prev.face || "") === (modelData.face || "") && (modelData.at || 0) - (prev.at || 0) < 120
                    readonly property bool big: panel.onlyEmoji(modelData.text)
                    readonly property int number: (room.messages || 0) - (panel.chat.length - 1 - index)
                    readonly property color ink: Theme.faceColors[(modelData.color || 0) % 8]
                    readonly property real room_: width - (mine ? 36 : 42)
                    width: chatList.width
                    height: (cont ? 0 : 6) + Math.max(mine || cont ? 0 : 30, body.height)

                    Component.onCompleted: {
                        if (number > panel.seenTo) {
                            if (panel.seenTo >= 0) enter.start()
                            panel.seenTo = number
                        }
                    }
                    ParallelAnimation {
                        id: enter
                        NumberAnimation { target: body; property: "opacity"; from: 0; to: 1; duration: 240 }
                        NumberAnimation { target: body; property: "scale"; from: 0.85; to: 1; duration: 320; easing.type: Easing.OutBack }
                    }

                    LiveFace {
                        id: face
                        visible: !msg.mine && !msg.cont
                        y: msg.cont ? 0 : 6
                        size: 30; name: msg.modelData.who || ""; emoji: msg.modelData.face || ""; tone: msg.modelData.color || 0
                        pic: msg.modelData.pic || ""
                    }
                    Column {
                        id: body
                        y: msg.cont ? 0 : 6
                        x: msg.mine ? msg.width - width : 40
                        spacing: 3
                        transformOrigin: msg.mine ? Item.BottomRight : Item.BottomLeft
                        Row {
                            visible: !msg.cont
                            anchors.right: msg.mine ? parent.right : undefined
                            spacing: 6
                            Text { visible: !msg.mine; text: msg.modelData.who || ""; font.family: Theme.font; font.pixelSize: 11; font.weight: Font.Bold; color: Theme.dark ? msg.ink : Qt.darker(msg.ink, 1.7) }
                            Text {
                                text: msg.modelData.at ? Qt.formatTime(new Date(msg.modelData.at * 1000), "HH:mm") : ""
                                font.family: Theme.font; font.pixelSize: 10; color: Theme.faint
                            }
                        }
                        // emoji alone: big, no bubble
                        Text {
                            visible: msg.big
                            anchors.right: msg.mine ? parent.right : undefined
                            text: msg.big ? msg.modelData.text : ""
                            font.family: "Segoe UI Emoji"; font.pixelSize: 30
                        }
                        Rectangle {
                            id: bubble
                            visible: !msg.big
                            anchors.right: msg.mine ? parent.right : undefined
                            width: Math.min(msg.room_, words.implicitWidth + 24)
                            height: words.height + 14
                            radius: 16
                            topLeftRadius: !msg.mine && !msg.cont ? 5 : 16
                            topRightRadius: msg.mine && !msg.cont ? 5 : 16
                            gradient: msg.mine ? mineFill : null
                            color: msg.mine ? "transparent" : (Theme.dark ? Qt.alpha(msg.ink, 0.12) : Qt.alpha(msg.ink, 0.16))
                            border.width: msg.mine ? 0 : 1; border.color: Qt.alpha(msg.ink, 0.28)
                            Gradient {
                                id: mineFill
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: Theme.primaryTop }
                                GradientStop { position: 1; color: Theme.primaryBottom }
                            }
                            Text {
                                id: words
                                x: 12; y: 7
                                width: Math.min(implicitWidth, msg.room_ - 24)
                                wrapMode: Text.Wrap
                                text: msg.big ? "" : msg.modelData.text
                                font.family: Theme.font; font.pixelSize: 13
                                lineHeight: 1.1
                                color: msg.mine ? "white" : Theme.text
                            }
                        }
                    }
                }
                // nobody has written yet
                Column {
                    anchors.centerIn: parent
                    visible: chatList.count === 0
                    spacing: 6
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: room.chatOn ? "💬" : "🔇"; font.family: "Segoe UI Emoji"; font.pixelSize: 30; opacity: 0.8 }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: room.chatOn ? qsTr("Nobody has said anything yet") : qsTr("Chat is off for this room")
                        font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                    }
                }
            }
        }
        Item { visible: !room.on; Layout.fillHeight: true }

        // -- emoji: two rows of six, as wide as the panel --------------------------------------------------------------
        Rectangle {
            id: picker
            visible: !!room.on && !!room.chatOn && implicitHeight > 1
            Layout.fillWidth: true
            implicitHeight: panel.emojiOpen ? grid.implicitHeight + 12 : 0
            Behavior on implicitHeight { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            clip: true
            radius: 16
            color: Theme.card
            border.width: 1; border.color: Theme.line
            Grid {
                id: grid
                x: 6; y: 6
                width: picker.width - 12
                columns: 6
                Repeater {
                    model: panel.emojis
                    delegate: Rectangle {
                        id: e
                        required property string modelData
                        width: grid.width / 6; height: 38; radius: 12
                        color: tap.containsMouse ? Theme.hover : "transparent"
                        scale: tap.pressed ? 0.85 : 1
                        Behavior on scale { NumberAnimation { duration: 90 } }
                        Accessible.name: e.modelData
                        Text { anchors.centerIn: parent; text: e.modelData; font.family: "Segoe UI Emoji"; font.pixelSize: 21 }
                        MouseArea { id: tap; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { say.insert(say.cursorPosition, e.modelData); say.forceActiveFocus() } }
                    }
                }
            }
        }

        // -- write: one pill (emoji, words, send) and the host's heart ------------------------------------------------
        RowLayout {
            visible: !!room.on && (!!room.chatOn || !!room.heartsOn)
            Layout.fillWidth: true
            spacing: 8
            Rectangle {
                visible: !!room.chatOn
                Layout.fillWidth: true
                implicitHeight: 44
                radius: 22
                color: Theme.card
                border.width: 1; border.color: say.activeFocus ? Theme.accent : Theme.line
                Behavior on border.color { ColorAnimation { duration: 120 } }
                RowLayout {
                    anchors { fill: parent; leftMargin: 4; rightMargin: 4 }
                    spacing: 2
                    AbstractButton {
                        id: emojiBtn
                        implicitWidth: 36; implicitHeight: 36
                        Accessible.name: qsTr("Emoji")
                        onClicked: panel.emojiOpen = !panel.emojiOpen
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        background: Rectangle { radius: 18; color: panel.emojiOpen ? Theme.accentSoft : emojiBtn.hovered ? Theme.hover : "transparent" }
                        contentItem: Text { text: "😊"; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; font.family: "Segoe UI Emoji"; font.pixelSize: 18 }
                    }
                    TextField {
                        id: say
                        objectName: "livePanelSay"
                        Layout.fillWidth: true
                        implicitHeight: 40
                        placeholderText: qsTr("Say something to the room")
                        placeholderTextColor: Theme.faint
                        maximumLength: 300
                        font.family: Theme.font; font.pixelSize: 13
                        color: Theme.text
                        leftPadding: 4; rightPadding: 4
                        background: Item {}
                        onAccepted: panel.send()
                    }
                    AbstractButton {
                        id: sendBtn
                        implicitWidth: 36; implicitHeight: 36
                        enabled: say.text.trim() !== ""
                        Accessible.name: qsTr("Send")
                        onClicked: panel.send()
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        scale: pressed ? 0.9 : 1
                        Behavior on scale { NumberAnimation { duration: 90 } }
                        background: Rectangle {
                            radius: 18
                            opacity: sendBtn.enabled ? 1 : 0.35
                            gradient: Gradient {
                                GradientStop { position: 0; color: Theme.primaryTop }
                                GradientStop { position: 1; color: Theme.primaryBottom }
                            }
                        }
                        contentItem: Item { Icon { anchors.centerIn: parent; anchors.horizontalCenterOffset: -1; name: "send"; size: 16; stroke: 2; color: "white" } }
                    }
                }
            }
            AbstractButton {
                id: heartBtn
                visible: !!room.heartsOn
                implicitWidth: 44; implicitHeight: 44
                Accessible.name: qsTr("Send a heart")
                onClicked: panel.heart()
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                scale: pressed ? 0.86 : 1
                Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutBack } }
                background: Rectangle {
                    radius: 22
                    color: heartBtn.hovered ? Qt.alpha(Theme.live, 0.24) : Theme.liveSoft
                    border.width: 1; border.color: Theme.liveLine
                }
                contentItem: Item { Icon { anchors.centerIn: parent; name: "heart"; size: 20; filled: true; color: Theme.live } }
            }
        }

        // -- End live (asks first) ----------------------------------------------------------------------------------
        RowLayout {
            visible: !!room.on && !panel.asking
            Layout.fillWidth: true
            spacing: 10
            Text {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("Chat isn't saved after the room ends")
                font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
            }
            AbstractButton {
                id: endBtn
                implicitWidth: endText.implicitWidth + 30; implicitHeight: 34
                Accessible.name: qsTr("End live")
                onClicked: panel.asking = true
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                background: Rectangle { radius: 17; color: endBtn.hovered ? Theme.live : Theme.liveSoft; border.width: 1; border.color: Theme.liveLine
                                        Behavior on color { ColorAnimation { duration: 120 } } }
                contentItem: Text { id: endText; text: qsTr("End live"); horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                                    font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Bold; color: endBtn.hovered ? "white" : Theme.liveInk }
            }
        }
        Rectangle {
            visible: !!room.on && panel.asking
            Layout.fillWidth: true
            implicitHeight: askCol.implicitHeight + 24
            radius: 16
            color: Theme.liveSoft
            border.width: 1; border.color: Theme.liveLine
            ColumnLayout {
                id: askCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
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
}
