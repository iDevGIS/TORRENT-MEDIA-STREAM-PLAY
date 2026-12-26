import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// Go live (TMSP Deck's live room): one video, every phone at the same second. A page of its own like Phones
// (Main.liveOpen; the sidebar's Go live row, the LIVE bar). Design: DESIGN/project/LiveConsole.dc.html (08-08d).
// The PC alone runs the room: it picks the video, plays, pauses and seeks for everyone, and moves a phone out.
// The room itself is deck/live.py (one decode, one encode, the same packets to every phone); `deck.live` is its state.
// Up to 4 phones watch straight from this PC; the broadcast for a bigger audience, raised hands, voice and camera
// on stage come later (the design's other parts).
Rectangle {
    id: page
    color: Theme.bg
    property var appWindow: null
    signal back()

    readonly property var room: deck.live
    readonly property bool onAir: !!room.on
    readonly property var people: room.people || []
    property var ended: null                       // the end screen's numbers, after End live
    property bool confirmEnd: false
    property string pick: ""                       // the video picked in setup
    property string who: "all"                     // all | chosen
    property var chosen: []                        // phone ids, when who = chosen
    property bool chatOn: true
    property bool heartsOn: true
    property string failed: ""

    readonly property var videos: Lessons.all       // albums too: the room draws a picture for a song (live.music_graph)
    readonly property var picked: videos.find((l) => l.id === pick) || (videos.length ? videos[0] : null)
    readonly property var onAirVideo: Lessons.all.find((l) => l.id === room.id) || null
    readonly property var phones: deck.phones
    // who can be asked in: the phones, and the browsers (Link members) while Link is on
    readonly property var browsers: deck.linkOn ? deck.linkMembers.filter((m) => !m.block) : []
    readonly property var guests: phones.concat(browsers.map((m) => ({ id: m.id, name: m.name || qsTr("A browser"), browser: true })))

    function phoneName(p) { return p.name || p.model || qsTr("A phone") }
    function stateText(l) {
        if (l.state === "paused") return qsTr("Paused · %1%").arg(Math.floor(l.progress * 100))
        if (l.state === "away") return qsTr("Not there now")
        if (l.progress >= 1) return qsTr("Ready")
        return qsTr("Getting it · %1%").arg(Math.floor(l.progress * 100))
    }
    function failText(code) {
        switch (code) {
        case "not_ready": return qsTr("The start of this video isn't here yet. Try again in a moment.")
        case "not_found": return qsTr("This video isn't in the library any more.")
        default: return qsTr("The room could not start.")
        }
    }
    // Go live = watch it as usual: once the room is on air the video opens in the player, and the room follows it
    property string launching: ""
    onOnAirChanged: if (onAir && launching) {
        const lid = launching
        launching = ""
        page.back()
        backend.play(lid)
    }
    function goLive() {
        if (!picked) return
        failed = ""
        launching = picked.id
        deck.liveStart(picked.id, -1, nameField.text.trim() || qsTr("Movie night"), who, who === "chosen" ? chosen : [],
                       chatOn, heartsOn)
    }
    Connections {
        target: deck
        function onLiveFailed(code) { page.failed = page.failText(code); page.launching = "" }
        function onLiveEnded(summary) { page.ended = summary; page.confirmEnd = false }
    }

    // -- header ---------------------------------------------------------------------------------------------------------
    Rectangle {
        id: head
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 64
        color: Theme.side
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Theme.line }
        RowLayout {
            anchors { fill: parent; leftMargin: 16; rightMargin: 16 }
            spacing: 12
            AbstractButton {
                id: backBtn
                objectName: "liveBack"
                implicitHeight: 36
                implicitWidth: backRow.implicitWidth + 20
                hoverEnabled: true
                Accessible.name: qsTr("Back")
                onClicked: page.back()
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                background: Rectangle { radius: 18; color: backBtn.hovered ? Qt.tint(Theme.card, Theme.hover) : Theme.card; border.width: 1; border.color: Theme.line }
                contentItem: Item {
                    Row {
                        id: backRow
                        x: 5; anchors.verticalCenter: parent.verticalCenter
                        spacing: 9
                        Rectangle {
                            width: 26; height: 26; radius: 13; color: Theme.accentSoft
                            Icon { anchors.centerIn: parent; name: "back"; size: 15; color: Theme.accent }
                        }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: qsTr("Back"); font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text }
                    }
                }
            }
            Rectangle { width: 1; height: 26; color: Theme.line }
            LiveBadge { visible: page.onAir }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: page.onAir ? room.name : page.ended ? qsTr("Live room ended") : qsTr("Go live")
                    font.family: Theme.font; font.pixelSize: 15; font.weight: Font.DemiBold; color: Theme.text
                }
                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: page.onAir ? qsTr("On air %1 · %2 · Back keeps the room on air").arg(Theme.time(Date.now() / 1000 - room.since)).arg(room.title)
                        : page.ended ? qsTr("%1 · %2 min").arg(page.ended.name).arg(Math.max(1, Math.round((Date.now() / 1000 - page.ended.since) / 60)))
                        : qsTr("Watch one video together, at the same second on every phone")
                    font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                }
            }
            Repeater {
                model: page.onAir ? [[String(page.people.length), qsTr("watching"), "eye"], [Math.round(room.size[1]) + "p", room.encoder === "h264_nvenc" ? qsTr("on the graphics card") : qsTr("on the processor"), "chip"]] : []
                delegate: Rectangle {
                    required property var modelData
                    implicitHeight: 30; implicitWidth: chip.implicitWidth + 20; radius: 9
                    color: Theme.card; border.width: 1; border.color: Theme.line
                    Row {
                        id: chip
                        anchors.centerIn: parent
                        spacing: 7
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: modelData[2]; size: 14; color: Theme.accent }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: modelData[0]; font.family: Theme.mono; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.text }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: modelData[1]; font.family: Theme.font; font.pixelSize: 12; color: Theme.dim }
                    }
                }
            }
            AppButton {
                objectName: "endLiveButton"
                visible: page.onAir
                compact: true
                text: qsTr("End live")
                ink: Theme.liveInk
                onClicked: page.confirmEnd = true
            }
        }
    }

    // -- setup ------------------------------------------------------------------------------------------------------------
    Item {
        id: setup
        visible: !page.onAir && !page.ended
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom }

        Flickable {
            anchors { left: parent.left; right: aside.left; top: parent.top; bottom: parent.bottom }
            contentHeight: setupCol.implicitHeight + 44
            clip: true
            ColumnLayout {
                id: setupCol
                x: 24; y: 22
                width: parent.width - 48
                spacing: 14
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(width * 9 / 16, 430)
                    Still { anchors.fill: parent; lesson: page.picked }
                    Rectangle {
                        x: 16; y: 14; height: 24; radius: 12; width: prevLabel.implicitWidth + 20
                        color: Qt.rgba(0, 0, 0, 0.45)
                        Text { id: prevLabel; anchors.centerIn: parent; text: qsTr("Preview · what every phone will see"); font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: "white" }
                    }
                    Column {
                        x: 18; anchors { bottom: parent.bottom; bottomMargin: 16 }
                        Text { text: page.picked ? (page.picked.title || page.picked.name) : qsTr("No video yet"); font.family: Theme.font; font.pixelSize: 24; font.weight: Font.Bold; color: "white"; style: Text.Raised; styleColor: Qt.rgba(0, 0, 0, 0.4) }
                    }
                }
                Text { text: qsTr("What to show"); font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text }
                Text {
                    visible: page.videos.length === 0
                    text: qsTr("Add a video to your library first.")
                    font.family: Theme.font; font.pixelSize: 13; color: Theme.dim
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: 5
                    columnSpacing: 10
                    rowSpacing: 12
                    Repeater {
                        model: page.videos
                        delegate: AbstractButton {
                            id: film
                            required property var modelData
                            required property int index
                            readonly property bool on: page.picked && page.picked.id === modelData.id
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            implicitHeight: filmCol.implicitHeight
                            hoverEnabled: true
                            Accessible.name: modelData.title || modelData.name
                            onClicked: page.pick = modelData.id
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            contentItem: Column {
                                id: filmCol
                                spacing: 6
                                Item {
                                    width: parent.width; height: width * 9 / 16
                                    Thumb { anchors.fill: parent; lesson: film.modelData; tone: film.index; enabled: false }
                                    Rectangle {
                                        anchors.fill: parent; anchors.margins: -3; radius: 14
                                        color: "transparent"; border.width: film.on ? 2.5 : 0; border.color: Theme.live
                                    }
                                }
                                Text { width: parent.width; elide: Text.ElideRight; text: film.modelData.title || film.modelData.name; font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.text }
                                Text { width: parent.width; elide: Text.ElideRight; text: page.stateText(film.modelData); font.family: Theme.font; font.pixelSize: 11; color: film.modelData.state === "paused" ? Theme.amber : Theme.dim }
                            }
                        }
                    }
                }
            }
        }

        Rectangle {
            id: aside
            anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
            width: 420
            color: Theme.side
            Rectangle { anchors { left: parent.left; top: parent.top; bottom: parent.bottom } width: 1; color: Theme.line }
            Flickable {
                anchors { fill: parent; margins: 20; bottomMargin: 84 }
                contentHeight: asideCol.implicitHeight
                clip: true
                ColumnLayout {
                    id: asideCol
                    width: parent.width
                    spacing: 14
                    Label2 { text: qsTr("ROOM NAME") }
                    TextField {
                        id: nameField
                        objectName: "liveRoomName"
                        Layout.fillWidth: true
                        implicitHeight: 40
                        text: qsTr("Movie night")
                        maximumLength: 60
                        font.family: Theme.font; font.pixelSize: 14; font.weight: Font.DemiBold
                        color: Theme.text
                        leftPadding: 12
                        background: Rectangle { radius: 10; color: Theme.card; border.width: 1; border.color: nameField.activeFocus ? Theme.accent : Theme.line }
                    }
                    Label2 { text: qsTr("WHO CAN WATCH") }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Repeater {
                            model: [["all", qsTr("Everyone"), page.browsers.length ? qsTr("%1 phones · %2 browsers (Link)").arg(page.phones.length).arg(page.browsers.length)
                                                                                    : qsTr("%n phone(s) · Viewers too", "", page.phones.length)],
                                    ["chosen", qsTr("Choose who"), qsTr("Only the ones you tick")]]
                            delegate: AbstractButton {
                                id: whoBtn
                                required property var modelData
                                readonly property bool on: page.who === modelData[0]
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                implicitHeight: whoCol.implicitHeight + 18
                                hoverEnabled: true
                                Accessible.name: modelData[1]
                                onClicked: page.who = modelData[0]
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                background: Rectangle { radius: 11; color: whoBtn.on ? Theme.accentSoft : Theme.card; border.width: whoBtn.on ? 1.5 : 1; border.color: whoBtn.on ? Theme.accent : Theme.line }
                                contentItem: Column {
                                    id: whoCol
                                    leftPadding: 11; topPadding: 9
                                    spacing: 2
                                    Text { text: whoBtn.modelData[1]; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Bold; color: whoBtn.on ? Theme.accent : Theme.text }
                                    Text { text: whoBtn.modelData[2]; font.family: Theme.font; font.pixelSize: 11; color: Theme.dim }
                                }
                            }
                        }
                    }
                    Rectangle {
                        visible: page.who === "chosen"
                        Layout.fillWidth: true
                        implicitHeight: pickCol.implicitHeight + 8
                        radius: 14; color: Theme.card; border.width: 1; border.color: Theme.line
                        Column {
                            id: pickCol
                            x: 14; y: 4; width: parent.width - 28
                            Text { visible: page.guests.length === 0; height: 40; verticalAlignment: Text.AlignVCenter; text: qsTr("No phone is paired yet."); font.family: Theme.font; font.pixelSize: 13; color: Theme.dim }
                            Repeater {
                                model: page.guests
                                delegate: CheckBox {
                                    required property var modelData
                                    width: pickCol.width
                                    text: modelData.browser ? modelData.name + "  ·  " + qsTr("Link") : page.phoneName(modelData)
                                    checked: page.chosen.indexOf(modelData.id) >= 0
                                    font.family: Theme.font; font.pixelSize: 13
                                    onToggled: {
                                        const c = page.chosen.filter((d) => d !== modelData.id)
                                        if (checked) c.push(modelData.id)
                                        page.chosen = c
                                    }
                                }
                            }
                        }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: optCol.implicitHeight + 8
                        radius: 14; color: Theme.card; border.width: 1; border.color: Theme.line
                        Column {
                            id: optCol
                            x: 14; y: 4; width: parent.width - 28
                            OptRow { iconName: "chat"; label: qsTr("Chat"); sub: qsTr("Shown on every phone; not kept after the room"); on: page.chatOn; onFlip: page.chatOn = !page.chatOn }
                            OptRow { iconName: "heart"; label: qsTr("Hearts"); sub: qsTr("A tap sends a heart across the picture"); on: page.heartsOn; sep: true; onFlip: page.heartsOn = !page.heartsOn }
                        }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: noteCol.implicitHeight + 24
                        radius: 14; color: Theme.tile
                        Column {
                            id: noteCol
                            x: 14; y: 12; width: parent.width - 28
                            spacing: 4
                            Row {
                                spacing: 8
                                Icon { anchors.verticalCenter: parent.verticalCenter; name: "up"; size: 15; color: Theme.green; stroke: 2 }
                                Text { text: qsTr("Up to 4 phones, straight to this PC"); font.family: Theme.font; font.pixelSize: 12; font.weight: Font.Bold; color: Theme.text }
                            }
                            Text {
                                width: parent.width
                                wrapMode: Text.Wrap
                                text: qsTr("Each phone in the room takes about 4 Mb/s of your upload. The picture is made once on this PC, however many watch.")
                                font.family: Theme.font; font.pixelSize: 12; lineHeight: 1.3; color: Theme.dim
                            }
                        }
                    }
                    Text {
                        visible: page.failed !== ""
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: page.failed
                        font.family: Theme.font; font.pixelSize: 13; color: Theme.err
                    }
                }
            }
            AppButton {
                objectName: "goLiveButton"
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 20 }
                implicitHeight: 44
                kind: "primary"
                danger: true
                iconName: "live"
                enabled: !!page.picked && !deck.liveStarting && (page.who === "all" || page.chosen.length > 0)
                text: deck.liveStarting ? qsTr("Getting the video ready…") : qsTr("Go live")
                onClicked: page.goLive()
            }
        }
    }

    // -- on air -----------------------------------------------------------------------------------------------------------
    Item {
        visible: page.onAir
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom }
        ColumnLayout {
            anchors { left: parent.left; right: chatPane.left; top: parent.top; bottom: parent.bottom; margins: 22; topMargin: 18 }
            spacing: 12
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(width * 9 / 16, 392)
                Still { anchors.fill: parent; lesson: page.onAirVideo; opacity: room.paused ? 0.6 : 1 }
                Rectangle {
                    x: 14; y: 12; height: 24; radius: 12; width: nowLabel.implicitWidth + 20
                    color: Qt.rgba(0, 0, 0, 0.45)
                    Text { id: nowLabel; anchors.centerIn: parent; text: qsTr("%1 · what everyone sees now").arg(room.title); font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: "white" }
                }
                Rectangle {
                    visible: !!room.paused || !!room.ended
                    anchors.centerIn: parent
                    height: 40; radius: 20; width: pausedText.implicitWidth + 32
                    color: Qt.rgba(0, 0, 0, 0.55)
                    Text { id: pausedText; anchors.centerIn: parent; text: room.ended ? (room.error ? qsTr("The video stopped: %1").arg(room.error) : qsTr("The video has ended")) : qsTr("Paused for everyone"); font.family: Theme.font; font.pixelSize: 14; font.weight: Font.DemiBold; color: "white" }
                }
                RowLayout {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 14; bottomMargin: 12 }
                    spacing: 10
                    AbstractButton {
                        id: playBtn
                        objectName: "livePlayPause"
                        implicitWidth: 38; implicitHeight: 38
                        enabled: !room.ended
                        Accessible.name: room.paused ? qsTr("Play for everyone") : qsTr("Pause for everyone")
                        onClicked: deck.livePause(!room.paused)
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        background: Rectangle { radius: 19; color: Qt.rgba(1, 1, 1, playBtn.pressed ? 0.8 : 0.92) }
                        contentItem: Item { Icon { anchors.centerIn: parent; name: room.paused ? "play" : "pauseFill"; filled: true; size: 15; color: "#10131A" } }
                    }
                    Text { text: Theme.time(seek.pressed ? seek.value : room.pos); font.family: Theme.mono; font.pixelSize: 12; color: "white" }
                    Slider {
                        id: seek
                        objectName: "liveSeek"
                        Layout.fillWidth: true
                        from: 0; to: Math.max(1, room.dur || 0)
                        enabled: room.dur > 0 && !room.ended
                        value: pressed ? value : (room.pos || 0)
                        onPressedChanged: if (!pressed) deck.liveSeek(value)
                        background: Rectangle {
                            x: seek.leftPadding; y: seek.topPadding + seek.availableHeight / 2 - height / 2
                            width: seek.availableWidth; height: 5; radius: 3; color: Qt.rgba(1, 1, 1, 0.25)
                            Rectangle { width: seek.visualPosition * parent.width; height: parent.height; radius: 3; color: "white" }
                        }
                        handle: Rectangle {
                            x: seek.leftPadding + seek.visualPosition * (seek.availableWidth - width)
                            y: seek.topPadding + seek.availableHeight / 2 - height / 2
                            width: 13; height: 13; radius: 7; color: "white"
                        }
                    }
                    Text { text: Theme.time(room.dur); font.family: Theme.mono; font.pixelSize: 12; color: "white"; opacity: 0.8 }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Text { Layout.fillWidth: true; text: qsTr("Watching · %1 of %2 · straight to this PC").arg(page.people.length).arg(room.seats); font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text }
            }
            GridLayout {
                Layout.fillWidth: true
                columns: 4
                columnSpacing: 12
                Repeater {
                    model: room.seats || 4
                    delegate: Rectangle {
                        id: seat
                        required property int index
                        readonly property var who: index < page.people.length ? page.people[index] : null
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: 150
                        radius: 14
                        color: who ? Theme.tones[index % 4] : Theme.card
                        border.width: 1; border.color: who ? "transparent" : Theme.line
                        Rectangle {
                            visible: !!seat.who
                            anchors.centerIn: parent; anchors.verticalCenterOffset: -12
                            width: 56; height: 56; radius: 28; color: Qt.rgba(1, 1, 1, 0.35)
                            Text { anchors.centerIn: parent; text: seat.who ? seat.who.name.charAt(0).toUpperCase() : ""; font.family: Theme.font; font.pixelSize: 22; font.weight: Font.Bold; color: Theme.inks[seat.index % 4] }
                        }
                        Column {
                            visible: !!seat.who
                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 10 }
                            Text { width: parent.width; elide: Text.ElideRight; text: seat.who ? seat.who.name : ""; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Bold; color: Theme.inks[seat.index % 4] }
                            Text { text: seat.who && seat.who.up ? qsTr("Watching") : qsTr("Connecting…"); font.family: Theme.font; font.pixelSize: 11; color: Theme.inks[seat.index % 4]; opacity: 0.8 }
                        }
                        AbstractButton {
                            id: outBtn
                            visible: !!seat.who
                            anchors { right: parent.right; top: parent.top; margins: 8 }
                            implicitWidth: 28; implicitHeight: 28
                            Accessible.name: seat.who ? qsTr("Move %1 out of the room").arg(seat.who.name) : ""
                            onClicked: deck.liveKick(seat.who.device)
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            background: Rectangle { radius: 14; color: Qt.rgba(0, 0, 0, outBtn.hovered ? 0.55 : 0.35) }
                            contentItem: Item { Icon { anchors.centerIn: parent; name: "close"; size: 13; stroke: 2.2; color: "white" } }
                        }
                        Column {
                            visible: !seat.who
                            anchors.centerIn: parent
                            spacing: 6
                            Icon { anchors.horizontalCenter: parent.horizontalCenter; name: "phone"; size: 22; color: Theme.dim }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: qsTr("Free seat"); font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Bold; color: Theme.text }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: qsTr("Join from the phone's Live tab"); font.family: Theme.font; font.pixelSize: 12; color: Theme.dim }
                        }
                    }
                }
            }
            Item { Layout.fillHeight: true }
        }

        Rectangle {
            id: chatPane
            anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
            width: 360
            color: Theme.side
            Rectangle { anchors { left: parent.left; top: parent.top; bottom: parent.bottom } width: 1; color: Theme.line }
            Text {
                id: chatHead
                x: 16; y: 16
                text: qsTr("Chat %1").arg(room.messages || 0)
                font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
            }
            ListView {
                id: chatList
                anchors { left: parent.left; right: parent.right; top: chatHead.bottom; bottom: sayRow.top; margins: 14 }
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
            RowLayout {
                id: sayRow
                anchors { left: parent.left; right: parent.right; bottom: heartsLine.top; margins: 14; bottomMargin: 8 }
                visible: !!room.chatOn
                spacing: 8
                TextField {
                    id: say
                    objectName: "liveSay"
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
                id: heartsLine
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 14 }
                wrapMode: Text.Wrap
                text: qsTr("%n heart(s) · chat isn't saved after the room ends", "", room.hearts || 0)
                font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
            }
        }
    }

    // -- ended ------------------------------------------------------------------------------------------------------------
    Item {
        visible: !page.onAir && !!page.ended
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom }
        Column {
            anchors.centerIn: parent
            width: Math.min(parent.width - 80, 560)
            spacing: 18
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: page.ended ? qsTr("%1 has ended").arg(page.ended.name) : ""; font.family: Theme.font; font.pixelSize: 24; font.weight: Font.Bold; color: Theme.text }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: page.ended ? qsTr("%1 stays on this PC. The phones went back to their libraries.").arg(page.ended.title) : ""; font.family: Theme.font; font.pixelSize: 13; color: Theme.dim }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 12
                Repeater {
                    model: page.ended ? [[Math.max(1, Math.round((Date.now() / 1000 - page.ended.since) / 60)), qsTr("min on air")],
                                         [page.ended.peak, qsTr("watched at most")], [page.ended.messages, qsTr("messages")],
                                         [page.ended.hearts, qsTr("hearts")]] : []
                    delegate: Rectangle {
                        required property var modelData
                        width: 120; height: 76; radius: 14; color: Theme.card; border.width: 1; border.color: Theme.line
                        Column {
                            anchors.centerIn: parent
                            spacing: 2
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData[0]; font.family: Theme.mono; font.pixelSize: 22; font.weight: Font.DemiBold; color: Theme.text }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData[1]; font.family: Theme.font; font.pixelSize: 12; color: Theme.dim }
                        }
                    }
                }
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 10
                AppButton { text: qsTr("Back to my videos"); onClicked: { page.ended = null; page.back() } }
                AppButton { kind: "primary"; danger: true; iconName: "live"; text: qsTr("Go live again"); onClicked: page.ended = null }
            }
        }
    }

    // -- End the live room? -----------------------------------------------------------------------------------------------
    Rectangle {
        anchors.fill: parent
        visible: page.confirmEnd && page.onAir
        color: Theme.dark ? Qt.rgba(0, 0, 0, 0.55) : Qt.rgba(14/255, 17/255, 22/255, 0.35)
        MouseArea { anchors.fill: parent; onClicked: page.confirmEnd = false }
        Rectangle {
            anchors.centerIn: parent
            width: 420; height: endCol.implicitHeight + 44; radius: 18
            color: Theme.pop; border.width: 1; border.color: Theme.line
            MouseArea { anchors.fill: parent }
            Column {
                id: endCol
                x: 22; y: 22; width: parent.width - 44
                spacing: 10
                Text { text: qsTr("End the live room?"); font.family: Theme.font; font.pixelSize: 17; font.weight: Font.Bold; color: Theme.text }
                Text {
                    width: parent.width; wrapMode: Text.Wrap
                    text: qsTr("%n phone(s) are watching. The video stops for everyone; it stays on this PC.", "", page.people.length)
                    font.family: Theme.font; font.pixelSize: 13; lineHeight: 1.3; color: Theme.dim
                }
                Row {
                    anchors.right: parent.right
                    topPadding: 8
                    spacing: 8
                    AppButton { compact: true; text: qsTr("Keep going"); onClicked: page.confirmEnd = false }
                    AppButton { objectName: "confirmEndLive"; compact: true; kind: "primary"; danger: true; text: qsTr("End live"); onClicked: deck.liveEnd() }
                }
            }
        }
    }

    Keys.onEscapePressed: page.confirmEnd ? page.confirmEnd = false : page.back()

    // the video's picture without the card's play button and progress (Thumb's): the preview of what phones see
    component Still: Rectangle {
        property var lesson: null
        radius: 16
        color: "black"
        clip: true
        // an album with no picture of its own yet: the note tile, as everywhere
        Rectangle {
            anchors.fill: parent
            visible: !!parent.lesson && !!parent.lesson.music && !parent.lesson.thumb
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.tones[0] }
                GradientStop { position: 1; color: Theme.tones[3] }
            }
            Icon { anchors.centerIn: parent; name: "note"; size: 72; color: Theme.inks[0]; opacity: 0.8 }
        }
        Image {
            anchors.fill: parent
            source: parent.lesson && parent.lesson.thumb ? parent.lesson.thumb : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize.width: 1280
        }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 0.45) }
                GradientStop { position: 0.3; color: "transparent" }
                GradientStop { position: 0.6; color: "transparent" }
                GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.6) }
            }
        }
    }
    component Label2: Text {
        font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.4
        color: Theme.faint
    }
    component LiveBadge: Rectangle {
        implicitWidth: badgeRow.implicitWidth + 18; implicitHeight: 26; radius: 13
        color: Theme.live
        Row {
            id: badgeRow
            anchors.centerIn: parent
            spacing: 7
            Item {
                width: 8; height: 8; anchors.verticalCenter: parent.verticalCenter
                Rectangle { anchors.fill: parent; radius: 4; color: "white" }
                Rectangle {
                    anchors.fill: parent; radius: 4; color: "white"
                    SequentialAnimation on scale { loops: Animation.Infinite; NumberAnimation { from: 1; to: 2.4; duration: 1120 } PauseAnimation { duration: 280 } }
                    SequentialAnimation on opacity { loops: Animation.Infinite; NumberAnimation { from: 0.7; to: 0; duration: 1120 } PauseAnimation { duration: 280 } }
                }
            }
            Text { anchors.verticalCenter: parent.verticalCenter; text: "LIVE"; font.family: Theme.font; font.pixelSize: 12; font.weight: Font.ExtraBold; font.letterSpacing: 0.6; color: "white" }
        }
    }
    component OptRow: AbstractButton {
        id: opt
        property string iconName: ""
        property string label: ""
        property string sub: ""
        property bool on: false
        property bool sep: false
        signal flip()
        width: parent ? parent.width : 0
        implicitHeight: Math.max(46, optText.implicitHeight + 14)
        Accessible.name: label
        onClicked: flip()
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        Rectangle { visible: opt.sep; anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Theme.line }
        contentItem: RowLayout {
            spacing: 10
            Icon { name: opt.iconName; size: 16; color: Theme.accent }
            Column {
                id: optText
                Layout.fillWidth: true
                Text { width: parent.width; text: opt.label; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text }
                Text { width: parent.width; wrapMode: Text.Wrap; text: opt.sub; font.family: Theme.font; font.pixelSize: 11; color: Theme.dim }
            }
            Rectangle {
                implicitWidth: 36; implicitHeight: 21; radius: 11
                color: opt.on ? Theme.accent : Theme.track
                Rectangle {
                    x: opt.on ? parent.width - width - 2.5 : 2.5
                    anchors.verticalCenter: parent.verticalCenter
                    width: 16; height: 16; radius: 8; color: "white"
                    Behavior on x { NumberAnimation { duration: 150 } }
                }
            }
        }
    }
}
