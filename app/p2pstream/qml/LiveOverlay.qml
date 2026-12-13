import QtQuick
import QtQuick.Controls.Basic

// The live room over the host's video, like a live stream app: the room's chat rises at the bottom left and fades,
// hearts the phones send float up the right side, and the host can say something from here (PlayerPage's stageUi;
// in HDR mode that layer is a window that takes no keyboard, so the field hides and the Live panel's is used).
// It reads deck.live (its last 30 messages and the heart count) and shows only what arrives after it was made.
Item {
    id: ov
    property bool canType: true
    property real bottomGap: 0                // the fullscreen controls float over the video: stay above them
    readonly property bool typing: say.activeFocus
    // how far subtitles move up to stay clear of the line the host types in (% of the height; they stand about
    // 3 % above the foot by themselves): the line sat on them, at the same place
    readonly property real footRaise: field.visible && height > 0
        ? Math.max(0, Math.ceil((field.height + 22 + bottomGap + 12) / height * 100 - 3)) : 0
    readonly property var room: deck.live

    // -- the chat: new messages only, each for SHOW ms, at most MAX on screen ----------------------------------------
    readonly property int show: 12000
    readonly property int max: 6
    property var seen: ({})
    property real now: Date.now()
    property bool primed: false
    ListModel { id: msgs }
    function keyOf(m) { return m.at + "|" + m.who + "|" + m.text }
    function takeChat() {
        const list = room.chat || []
        const fresh = []
        for (const m of list) {
            const k = keyOf(m)
            if (!seen[k]) { seen[k] = true; fresh.push(m) }
        }
        if (!primed) { primed = true; return }    // what was said before this overlay: not news
        for (const m of fresh) {
            msgs.append({ who: m.host ? qsTr("You") : m.who, text: m.text, host: !!m.host, face: m.face || "",
                          tone: m.color || 0, pic: m.pic || "", born: Date.now() })
            if (msgs.count > max) msgs.remove(0)
        }
    }
    Connections { target: deck; function onLiveChanged() { ov.takeChat(); ov.takeHearts() } }
    Component.onCompleted: { takeChat(); hearts0 = room.hearts || 0 }
    Timer {
        interval: 250; repeat: true; running: msgs.count > 0
        onTriggered: {
            ov.now = Date.now()
            while (msgs.count && ov.now - msgs.get(0).born > ov.show) msgs.remove(0)
        }
    }

    Column {
        id: chatCol
        anchors { left: parent.left; bottom: field.visible ? field.top : parent.bottom; leftMargin: 22; bottomMargin: field.visible ? 10 : 22 + ov.bottomGap }
        width: Math.min(440, ov.width * 0.42)
        spacing: 6
        move: Transition { NumberAnimation { properties: "y"; duration: 220; easing.type: Easing.OutCubic } }
        add: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 220 }
                NumberAnimation { property: "scale"; from: 0.85; to: 1; duration: 260; easing.type: Easing.OutBack }
            }
        }
        Repeater {
            model: msgs
            delegate: Rectangle {
                id: bubble
                required property string who
                required property string text
                required property bool host
                required property string face
                required property int tone
                required property string pic
                required property double born
                readonly property real age: ov.now - born
                width: Math.min(chatCol.width, row.implicitWidth + 16)
                height: Math.max(40, body.implicitHeight + 12)
                radius: 20
                color: host ? Qt.rgba(0.36, 0.3, 0.72, 0.55) : Qt.rgba(0, 0, 0, 0.42)
                // the oldest fade out in their last two seconds
                opacity: age > ov.show - 2000 ? Math.max(0, (ov.show - age) / 2000) : 1
                transformOrigin: Item.BottomLeft
                Row {
                    id: row
                    x: 6; y: 6
                    spacing: 8
                    LiveFace { id: av; size: 28; name: bubble.who; emoji: bubble.face; tone: bubble.tone; host: bubble.host; pic: bubble.pic }
                    Column {
                        id: body
                        width: Math.min(chatCol.width - av.width - 30, Math.max(nameLine.implicitWidth, said.implicitWidth))
                        Text {
                            id: nameLine
                            text: bubble.who
                            font.family: Theme.font; font.pixelSize: 12; font.weight: Font.Bold
                            color: bubble.host ? "#D9CFFF" : av.ink
                        }
                        Text {
                            id: said
                            width: parent.width
                            wrapMode: Text.Wrap
                            text: bubble.text
                            font.family: Theme.font; font.pixelSize: 15; color: "white"
                            style: Text.Raised; styleColor: Qt.rgba(0, 0, 0, 0.35)
                        }
                    }
                }
            }
        }
    }
    function esc(s) { return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }

    // -- the host's own line ----------------------------------------------------------------------------------------
    Rectangle {
        id: field
        visible: ov.canType && !!room.chatOn
        anchors { left: parent.left; bottom: parent.bottom; leftMargin: 22; bottomMargin: 22 + ov.bottomGap }
        width: Math.min(400, ov.width * 0.4)
        height: 44
        radius: 22
        color: say.activeFocus ? Qt.rgba(0, 0, 0, 0.62) : Qt.rgba(0, 0, 0, 0.4)
        border.width: 1; border.color: say.activeFocus ? Qt.rgba(1, 1, 1, 0.45) : Qt.rgba(1, 1, 1, 0.18)
        TextField {
            id: say
            objectName: "liveOverlaySay"
            anchors { left: parent.left; right: emojiBtn.left; verticalCenter: parent.verticalCenter; leftMargin: 16 }
            placeholderText: qsTr("Say something to the room")
            placeholderTextColor: Qt.rgba(1, 1, 1, 0.6)
            maximumLength: 300
            font.family: Theme.font; font.pixelSize: 14
            color: "white"
            background: null
            onAccepted: ov.send()
            Keys.onEscapePressed: focus = false
        }
        AbstractButton {
            id: emojiBtn
            anchors { right: sendBtn.left; rightMargin: 2; verticalCenter: parent.verticalCenter }
            width: 34; height: 34
            Accessible.name: qsTr("Emoji")
            onClicked: ov.emojiOpen = !ov.emojiOpen
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            background: Rectangle { radius: 17; color: ov.emojiOpen || emojiBtn.hovered ? Qt.rgba(1, 1, 1, 0.16) : "transparent" }
            contentItem: Text { text: "😊"; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; font.family: "Segoe UI Emoji"; font.pixelSize: 18 }
        }
        AbstractButton {
            id: sendBtn
            anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
            width: 34; height: 34
            enabled: say.text.trim() !== ""
            Accessible.name: qsTr("Send")
            onClicked: ov.send()
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            background: Rectangle { radius: 17; color: sendBtn.enabled ? Theme.accent : Qt.rgba(1, 1, 1, 0.12) }
            contentItem: Item { Icon { anchors.centerIn: parent; name: "send"; size: 15; stroke: 2.2; color: "white" } }
        }
    }
    property bool emojiOpen: false
    EmojiStrip {
        visible: field.visible && ov.emojiOpen
        anchors { left: field.left; bottom: field.top; bottomMargin: 8 }
        onPicked: (e) => { say.insert(say.cursorPosition, e); say.forceActiveFocus() }
    }
    // the host's own heart: every phone sees it
    AbstractButton {
        id: heartBtn
        visible: ov.canType && !!room.heartsOn
        anchors { left: field.right; leftMargin: 8; verticalCenter: field.verticalCenter }
        width: 44; height: 44
        Accessible.name: qsTr("Send a heart")
        onClicked: { deck.liveHeart(); pop.restart() }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        background: Rectangle { radius: 22; color: heartBtn.hovered ? Qt.rgba(0, 0, 0, 0.62) : Qt.rgba(0, 0, 0, 0.4); border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.18) }
        contentItem: Item {
            Icon { id: heartIco; anchors.centerIn: parent; name: "heart"; filled: true; size: 20; stroke: 0; color: "#FF4D6D" }
            SequentialAnimation {
                id: pop
                NumberAnimation { target: heartIco; property: "scale"; to: 1.35; duration: 90 }
                NumberAnimation { target: heartIco; property: "scale"; to: 1; duration: 180; easing.type: Easing.OutBack }
            }
        }
    }
    function send() {
        if (say.text.trim() === "") return
        deck.liveSay(say.text)
        say.text = ""
    }

    // -- hearts: each one the phones send floats up the right side ------------------------------------------------------
    property int hearts0: 0
    function takeHearts() {
        const n = room.hearts || 0
        const d = Math.min(12, n - hearts0)
        hearts0 = n
        // the newest is in its sender's colour (lastHeart); a burst between two redraws gets the palette
        const last = room.lastHeart || {}
        for (let i = 0; i < d; i++)
            heartMaker.createObject(heartLane, { delay: i * 140,
                tint: i === d - 1 && last.n === n ? (last.host ? Theme.accent : Theme.faceColors[(last.color || 0) % 8])
                                                : ov.tints[Math.floor(Math.random() * ov.tints.length)] })
    }
    Item {
        id: heartLane
        anchors { right: parent.right; bottom: parent.bottom; rightMargin: 34; bottomMargin: 30 + ov.bottomGap }
        width: 70
        height: Math.min(420, ov.height * 0.6)
    }
    readonly property var tints: ["#FF4D6D", "#FF7AA2", "#FF9F43", "#B388FF", "#FF5ECF", "#FF6B6B"]
    Component {
        id: heartMaker
        Item {
            id: h
            property int delay: 0
            property color tint: "#FF4D6D"
            readonly property real drift: (Math.random() - 0.5) * 50
            width: 34; height: 34
            x: (heartLane.width - width) / 2
            y: heartLane.height - height
            opacity: 0
            scale: 0.4
            Icon {
                anchors.centerIn: parent
                name: "heart"; filled: true; size: 30; stroke: 0
                color: h.tint
            }
            SequentialAnimation {
                running: true
                PauseAnimation { duration: h.delay }
                ParallelAnimation {
                    NumberAnimation { target: h; property: "y"; to: 0; duration: 2600; easing.type: Easing.OutQuad }
                    NumberAnimation { target: h; property: "scale"; from: 0.4; to: 1.15; duration: 420; easing.type: Easing.OutBack }
                    SequentialAnimation {
                        NumberAnimation { target: h; property: "opacity"; to: 1; duration: 200 }
                        PauseAnimation { duration: 1500 }
                        NumberAnimation { target: h; property: "opacity"; to: 0; duration: 900 }
                    }
                    SequentialAnimation {   // a sway as it rises
                        NumberAnimation { target: h; property: "x"; to: (heartLane.width - h.width) / 2 + h.drift; duration: 900; easing.type: Easing.InOutSine }
                        NumberAnimation { target: h; property: "x"; to: (heartLane.width - h.width) / 2 - h.drift * 0.6; duration: 900; easing.type: Easing.InOutSine }
                        NumberAnimation { target: h; property: "x"; to: (heartLane.width - h.width) / 2 + h.drift * 0.3; duration: 800; easing.type: Easing.InOutSine }
                    }
                }
                ScriptAction { script: h.destroy() }
            }
        }
    }
}
