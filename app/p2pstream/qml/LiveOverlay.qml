import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects

// The live room over the host's video, like a live stream app: the room's chat rises at the bottom left and fades,
// hearts the phones send float up the right side, and the host can say something from here (PlayerPage's stageUi;
// in HDR mode that layer is a window that takes no keyboard, so the field hides and the Live panel's is used).
// It reads deck.live (its last 30 messages and the heart count) and shows only what arrives after it was made.
Item {
    id: ov
    property bool canType: true
    property real bottomGap: 0                // the fullscreen controls float over the video: stay above them
    property real subTop: 0                   // how far above the foot the subtitles reach (0 = none): the chat rises over them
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
        // over the host's line, and over the subtitles: a long message lay across them (they are in the middle,
        // a message is up to 42 % wide)
        anchors { left: parent.left; bottom: parent.bottom; leftMargin: 22
                  bottomMargin: Math.max(22 + ov.bottomGap + (field.visible ? field.height + 10 : 0), ov.subTop + 8) }
        Behavior on anchors.bottomMargin { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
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
    // a line that asks to be typed in (the owner: the plain grey pill was dull): a rim of light that flows from
    // indigo through pink to cyan, a glow under it that comes up with the mouse or the keyboard, dark glass inside
    property real flow: 0.5
    SequentialAnimation on flow {
        running: field.visible; loops: Animation.Infinite
        NumberAnimation { to: 0.85; duration: 2600; easing.type: Easing.InOutSine }
        NumberAnimation { to: 0.15; duration: 2600; easing.type: Easing.InOutSine }
    }
    property Gradient neon: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0; color: "#8B93FF" }
        GradientStop { position: ov.flow; color: "#FF5ECF" }
        GradientStop { position: 1; color: "#4DD6FF" }
    }
    property Gradient warm: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0; color: "#FF4D6D" }
        GradientStop { position: 1; color: "#FF9F43" }
    }
    Item {
        id: field
        visible: ov.canType && !!room.chatOn
        readonly property bool lit: say.activeFocus || fieldHover.hovered
        readonly property bool open: say.activeFocus || say.text !== ""
        anchors { left: parent.left; bottom: parent.bottom; leftMargin: 22; bottomMargin: 22 + ov.bottomGap }
        width: Math.min(open ? 520 : 420, ov.width * (open ? 0.5 : 0.42))
        height: 50
        Behavior on width { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        HoverHandler { id: fieldHover }
        Rectangle { id: aura; anchors.fill: parent; radius: height / 2; gradient: ov.neon; visible: false; layer.enabled: true }
        MultiEffect {
            anchors.fill: aura
            source: aura
            blurEnabled: true; blur: 1.0; blurMax: 30
            opacity: say.activeFocus ? 0.85 : field.lit ? 0.55 : 0.22
            Behavior on opacity { NumberAnimation { duration: 220 } }
        }
        Rectangle {
            anchors.fill: parent; radius: height / 2; gradient: ov.neon
            opacity: field.lit ? 1 : 0.6
            Behavior on opacity { NumberAnimation { duration: 220 } }
        }
        Rectangle {
            anchors.fill: parent; anchors.margins: say.activeFocus ? 2 : 1.5
            radius: height / 2
            color: say.activeFocus ? Qt.rgba(0.04, 0.04, 0.09, 0.95) : Qt.rgba(0.04, 0.04, 0.09, 0.84)
            Behavior on color { ColorAnimation { duration: 220 } }
        }
        Icon {
            id: sayIco
            anchors { left: parent.left; leftMargin: 18; verticalCenter: parent.verticalCenter }
            name: "chat"; size: 17; stroke: 2
            color: field.lit ? "#C9CDFF" : Qt.rgba(1, 1, 1, 0.6)
        }
        TextField {
            id: say
            objectName: "liveOverlaySay"
            anchors { left: sayIco.right; right: emojiBtn.left; verticalCenter: parent.verticalCenter; leftMargin: 4 }
            placeholderText: qsTr("Say something to the room")
            placeholderTextColor: field.lit ? Qt.rgba(1, 1, 1, 0.78) : Qt.rgba(1, 1, 1, 0.62)
            maximumLength: 300
            font.family: Theme.font; font.pixelSize: 15
            color: "white"
            selectionColor: "#8B93FF"; selectedTextColor: "white"
            background: null
            onAccepted: ov.send()
            Keys.onEscapePressed: focus = false
        }
        AbstractButton {
            id: emojiBtn
            anchors { right: sendBtn.left; rightMargin: 4; verticalCenter: parent.verticalCenter }
            width: 36; height: 36
            Accessible.name: qsTr("Emoji")
            onClicked: ov.emojiOpen = !ov.emojiOpen
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            scale: emojiBtn.pressed ? 0.88 : emojiBtn.hovered ? 1.12 : 1
            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
            background: Rectangle { radius: 18; color: ov.emojiOpen || emojiBtn.hovered ? Qt.rgba(1, 1, 1, 0.16) : "transparent" }
            contentItem: Text { text: "😊"; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; font.family: "Segoe UI Emoji"; font.pixelSize: 19 }
        }
        AbstractButton {
            id: sendBtn
            anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
            width: 38; height: 38
            enabled: say.text.trim() !== ""
            Accessible.name: qsTr("Send")
            onClicked: ov.send()
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            scale: sendBtn.pressed ? 0.9 : sendBtn.enabled && sendBtn.hovered ? 1.1 : 1
            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
            background: Item {
                Rectangle { anchors.fill: parent; radius: 19; color: Qt.rgba(1, 1, 1, 0.12); visible: !sendBtn.enabled }
                Rectangle { anchors.fill: parent; radius: 19; gradient: ov.neon; opacity: sendBtn.enabled ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: 180 } } }
            }
            contentItem: Item { Icon { anchors.centerIn: parent; anchors.horizontalCenterOffset: -1; name: "send"; size: 16; stroke: 2.2
                                       color: sendBtn.enabled ? "white" : Qt.rgba(1, 1, 1, 0.55) } }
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
        anchors { left: field.right; leftMargin: 10; verticalCenter: field.verticalCenter }
        width: 50; height: 50
        Accessible.name: qsTr("Send a heart")
        onClicked: { deck.liveHeart(); pop.restart() }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        scale: heartBtn.pressed ? 0.9 : heartBtn.hovered ? 1.08 : 1
        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
        background: Item {
            Rectangle { id: heartAura; anchors.fill: parent; radius: 25; gradient: ov.warm; visible: false; layer.enabled: true }
            MultiEffect {
                anchors.fill: heartAura; source: heartAura
                blurEnabled: true; blur: 1.0; blurMax: 28
                opacity: heartBtn.hovered ? 0.8 : 0.25
                Behavior on opacity { NumberAnimation { duration: 220 } }
            }
            Rectangle { anchors.fill: parent; radius: 25; gradient: ov.warm; opacity: heartBtn.hovered ? 1 : 0.6 }
            Rectangle { anchors.fill: parent; anchors.margins: 1.5; radius: height / 2; color: Qt.rgba(0.07, 0.03, 0.06, 0.86) }
        }
        contentItem: Item {
            Icon {
                id: heartIco; anchors.centerIn: parent; name: "heart"; filled: true; size: 22; stroke: 0; color: "#FF4D6D"
                SequentialAnimation on scale {      // a heartbeat
                    running: heartBtn.visible && !pop.running; loops: Animation.Infinite
                    NumberAnimation { to: 1.14; duration: 160; easing.type: Easing.OutQuad }
                    NumberAnimation { to: 1; duration: 240; easing.type: Easing.InQuad }
                    PauseAnimation { duration: 900 }
                }
            }
            SequentialAnimation {
                id: pop
                NumberAnimation { target: heartIco; property: "scale"; to: 1.45; duration: 90 }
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
