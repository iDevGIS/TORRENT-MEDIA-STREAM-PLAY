import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// Phones (TMSP Deck): the phones paired with this PC, online or not, what each one runs and watches, and its role.
// A page of its own like Peers (Main.phonesOpen; from the sidebar's Phones row). Design: DESIGN/project/Phones.dc.html.
// **Roles are set here, never on a phone**: every phone pairs as a Viewer; making one a Remote asks first. The PC
// checks the role on every command (deck/session.py), so this page is the only place that changes what a phone can do.
Rectangle {
    id: page
    color: Theme.bg
    property var appWindow: null
    signal back()

    property var phones: deck.phones
    property string tab: "all"                    // all | on | off
    property string query: search.text.trim().toLowerCase()
    property string selId: ""
    property string dialog: ""                    // "" | pair | remote | unpair
    property string pendId: ""                    // the phone the Remote / Unpair dialog is about

    readonly property var shown: phones.filter((p) => (tab === "all" || (tab === "on") === p.online)
        && (!query || (p.name + " " + p.model + " " + p.os).toLowerCase().indexOf(query) >= 0))
    readonly property var sel: phones.find((p) => p.id === selId) || (shown.length ? shown[0] : (phones.length ? phones[0] : null))
    readonly property var pend: phones.find((p) => p.id === pendId) || null
    readonly property int nOnline: phones.filter((p) => p.online).length
    readonly property int nApple: phones.filter((p) => p.kind === "ios").length
    readonly property int nWatching: phones.filter((p) => p.watching).length
    readonly property int nRemote: phones.filter((p) => p.role === "remote").length
    readonly property var behind: phones.filter((p) => p.build && p.build !== deckBuild)
    readonly property int deckBuild: parseInt(deck.appVersion.split("(")[1])
    // a phone pairing through the relay (a link sent to a friend), waiting for a yes here
    readonly property var ask: deck.asking
    readonly property bool asking: !!ask && ask.words !== undefined
    property bool linkCopied: false
    function relayText(state) {
        switch (state) {
        case "connecting": return qsTr("Connecting to the relay…")
        case "disabled": return qsTr("Reach from anywhere is off. Phones can pair and watch on this Wi-Fi only.")
        case "nokey": return qsTr("This copy of the app can't be reached from outside the home.")
        case "refused": return qsTr("The relay turned this PC away. Try again after restarting the app.")
        case "replaced": return qsTr("Another copy of this app is using the relay for this PC.")
        default: return ""
        }
    }

    function phoneName(p) { return p.name || p.model || qsTr("A phone") }
    function version(p) { return p.app ? p.app + " (" + p.build + ")" : "–" }
    function stamp(t) { return t ? Qt.formatDateTime(new Date(t * 1000), "d MMM yyyy · HH:mm") : "–" }
    function untilText(t) {
        const d = new Date(t * 1000)
        return Qt.formatDateTime(d, d.toDateString() === new Date().toDateString() ? "HH:mm" : "d MMM · HH:mm")
    }
    function blockText(p) {
        if (!p || !p.block) return ""
        return p.block < 0 ? qsTr("Blocked until you unblock it") : qsTr("Blocked until %1").arg(untilText(p.block))
    }
    // a viewing's traffic: what this PC sends the phone now, and whether it is still getting the video from peers
    function rateText(p) { return qsTr("%1 to this phone").arg(Theme.rate(p.rate)) }
    function videoText(p) {
        if (p.videoDone >= 1) return qsTr("All on this PC")
        return qsTr("%1 % · getting %2").arg(Math.floor(p.videoDone * 100)).arg(Theme.rate(p.videoDown))
    }
    function blockFor(p, minutes) {
        deck.block(p.id, minutes)
        say(minutes > 0 ? qsTr("%1 is blocked for a while · it stays paired").arg(phoneName(p))
                        : qsTr("%1 is blocked until you unblock it").arg(phoneName(p)))
    }
    function nowText(p) {
        if (p.block) return blockText(p)
        if (p.watching) return qsTr("Watching %1").arg(p.watching)
        if (p.online) return qsTr("Online · idle")
        return qsTr("Last seen %1").arg(stamp(p.seen))
    }
    function say(text) { toastText.text = text; toast.opacity = 1; toastTimer.restart() }

    function leave() { deck.stopPairing(); back() }
    function openPair() { dialog = "pair"; linkCopied = false; deck.startPairing() }
    function closeDialog() { if (dialog === "pair") deck.stopPairing(); dialog = ""; pendId = "" }
    function pickRole(p, role) {
        if (!p || p.role === role) return
        if (role === "remote") { pendId = p.id; selId = p.id; dialog = "remote"; return }
        deck.setRole(p.id, "viewer")
        say(qsTr("%1 is a Viewer now · its controls stopped at once").arg(phoneName(p)))
    }

    Connections {
        target: deck
        function onPaired(id) {
            page.dialog = ""
            page.selId = id
            page.tab = "all"
            const p = deck.phones.find((x) => x.id === id)
            page.say(qsTr("%1 is paired as a Viewer").arg(p ? page.phoneName(p) : qsTr("A phone")))
        }
    }

    Shortcut {
        sequence: "Esc"
        enabled: page.visible
        onActivated: if (page.dialog) page.closeDialog()
                     else if (search.activeFocus && search.text) search.text = ""
                     else page.leave()
    }
    Shortcut { sequence: "Ctrl+F"; enabled: page.visible && !page.dialog; onActivated: search.forceActiveFocus() }

    // -- the bar -----------------------------------------------------------------------------------------------------
    Rectangle {
        id: bar
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 64
        color: Theme.bar
        z: 2
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Theme.line }
        RowLayout {
            anchors { fill: parent; leftMargin: 16; rightMargin: 16 }
            spacing: 12
            Button {
                id: backBtn
                objectName: "phonesBack"
                implicitHeight: 36
                leftPadding: 5; rightPadding: 15; topPadding: 0; bottomPadding: 0
                hoverEnabled: true
                text: qsTr("Back")
                Accessible.name: text
                onClicked: page.leave()
                contentItem: Row {
                    spacing: 9
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 26; height: 26; radius: 13
                        color: backBtn.hovered ? Theme.accent : Qt.alpha(Theme.accent, 0.16)
                        Icon { anchors.centerIn: parent; name: "back"; size: 15; stroke: 2.2; color: backBtn.hovered ? "white" : Theme.accent }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: backBtn.text
                        font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
                    }
                }
                background: Rectangle {
                    radius: height / 2
                    color: backBtn.hovered ? Qt.tint(Theme.card, Theme.hover) : Theme.card
                    border.width: 1
                    border.color: backBtn.hovered || backBtn.visualFocus ? Qt.alpha(Theme.accent, 0.55) : Theme.line
                }
            }
            Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 26; color: Theme.line }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text { text: qsTr("Phones"); font.family: Theme.font; font.pixelSize: 15; font.weight: Font.DemiBold; color: Theme.text }
                Text {
                    Layout.fillWidth: true
                    text: qsTr("%1 paired").arg(page.phones.length) + " · " + qsTr("%1 online").arg(page.nOnline)
                          + " · " + qsTr("roles are set here, never on a phone")
                    font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                    elide: Text.ElideRight
                }
            }
            TextField {
                id: search
                Layout.preferredWidth: 200
                implicitHeight: 36
                visible: page.phones.length > 0
                placeholderText: qsTr("Find a phone or a model"); placeholderTextColor: Theme.faint
                selectByMouse: true
                color: Theme.text
                font.family: Theme.font; font.pixelSize: 13
                leftPadding: 32
                Accessible.name: qsTr("Find a phone")
                background: Rectangle {
                    radius: 10; color: Theme.card
                    border.width: 1; border.color: search.activeFocus ? Qt.alpha(Theme.accent, 0.55) : Theme.line
                    Icon { anchors { left: parent.left; leftMargin: 11; verticalCenter: parent.verticalCenter } name: "search"; size: 14; color: Theme.faint }
                }
            }
            Rectangle {
                visible: page.phones.length > 0
                implicitHeight: 36
                implicitWidth: tabRow.implicitWidth + 6
                radius: 10; color: Theme.card; border.width: 1; border.color: Theme.line
                Row {
                    id: tabRow
                    anchors.centerIn: parent
                    spacing: 2
                    Repeater {
                        model: [["all", qsTr("All"), page.phones.length], ["on", qsTr("Online"), page.nOnline],
                                ["off", qsTr("Offline"), page.phones.length - page.nOnline]]
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool on: page.tab === modelData[0]
                            width: tabText.implicitWidth + 22; height: 30; radius: 8
                            color: on ? Theme.accentSoft : tabHover.hovered ? Theme.hover : "transparent"
                            Accessible.role: Accessible.PageTab
                            Accessible.name: modelData[1]
                            HoverHandler { id: tabHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: page.tab = parent.modelData[0] }
                            Text {
                                id: tabText
                                anchors.centerIn: parent
                                text: parent.modelData[1] + "  " + parent.modelData[2]
                                font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold
                                color: parent.on ? Theme.accent : Theme.dim
                            }
                        }
                    }
                }
            }
            AppButton {
                objectName: "pairPhoneButton"
                visible: page.phones.length > 0          // the empty page has its own, in the middle
                kind: "primary"; compact: true
                iconName: "qr"; iconSize: 15
                text: qsTr("Pair a phone")
                onClicked: page.openPair()
            }
        }
    }

    // -- nothing paired yet ------------------------------------------------------------------------------------------
    ColumnLayout {
        visible: page.phones.length === 0
        anchors.centerIn: parent
        anchors.verticalCenterOffset: 32
        width: Math.min(460, parent.width - 48)
        spacing: 10
        Rectangle {
            Layout.alignment: Qt.AlignHCenter
            width: 64; height: 64; radius: 18; color: Theme.accentSoft
            Icon { anchors.centerIn: parent; name: "phone"; size: 30; color: Theme.accent }
        }
        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: qsTr("Watch this PC's videos on your phone")
            font.family: Theme.font; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.text
            wrapMode: Text.Wrap
        }
        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: qsTr("Install TMSP Deck on a phone and pair it with this PC. It watches videos while they download, and every phone joins as a Viewer: you choose here which ones may also control this PC.")
            font.family: Theme.font; font.pixelSize: 13; color: Theme.dim; lineHeight: 1.3
            wrapMode: Text.Wrap
        }
        AppButton {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 8
            kind: "primary"
            iconName: "qr"
            text: qsTr("Pair a phone")
            onClicked: page.openPair()
        }
        PcNameCard {
            Layout.fillWidth: true
            Layout.topMargin: 18
            onSaved: (name) => page.say(qsTr("Phones see this PC as %1").arg(name))
        }
    }

    // -- the list and the selected phone ------------------------------------------------------------------------------
    RowLayout {
        visible: page.phones.length > 0
        anchors { left: parent.left; right: parent.right; top: bar.bottom; bottom: parent.bottom }
        spacing: 0

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.margins: 20
            spacing: 14

            PcNameCard {
                objectName: "pcNameCard"
                Layout.fillWidth: true
                onSaved: (name) => page.say(qsTr("Phones see this PC as %1").arg(name))
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                Repeater {
                    model: [
                        [qsTr("Paired"), page.phones.length, qsTr("%1 iOS · %2 Android").arg(page.nApple).arg(page.phones.length - page.nApple), Theme.accent, true],
                        [qsTr("Online"), page.nOnline, qsTr("%1 offline").arg(page.phones.length - page.nOnline), Theme.green, false],
                        [qsTr("Watching now"), page.nWatching, qsTr("on this PC's videos"), Theme.accent, false],
                        [qsTr("Remotes"), page.nRemote, qsTr("can control this PC"), Theme.amber, false]]
                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: statCol.implicitHeight + 24
                        radius: 14; color: Theme.card; border.width: 1; border.color: Theme.line
                        ColumnLayout {
                            id: statCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12; leftMargin: 14; rightMargin: 14 }
                            spacing: 4
                            Row {
                                spacing: 6
                                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 7; height: 7; radius: 4; color: modelData[3] }
                                Text { text: modelData[0]; font.family: Theme.font; font.pixelSize: 12; font.weight: Font.Medium; color: Theme.dim }
                            }
                            Row {
                                spacing: 8
                                Text { text: modelData[1]; font.family: Theme.font; font.pixelSize: 24; font.weight: Font.Bold; color: Theme.text }
                                Text {
                                    anchors.baseline: parent.children[0].baseline
                                    text: modelData[2]; font.family: Theme.font; font.pixelSize: 12; color: Theme.faint
                                }
                            }
                            Row {
                                visible: modelData[4] && page.phones.length > 0
                                Layout.fillWidth: true
                                spacing: 2
                                Rectangle { width: (statCol.width - 2) * page.nApple / Math.max(1, page.phones.length); height: 5; radius: 3; color: Theme.accent }
                                Rectangle { width: (statCol.width - 2) * (page.phones.length - page.nApple) / Math.max(1, page.phones.length); height: 5; radius: 3; color: Theme.green }
                            }
                        }
                    }
                }
            }

            // a phone on another version than this PC: one version for every platform, so it should update
            Rectangle {
                visible: page.behind.length > 0
                Layout.fillWidth: true
                implicitHeight: oldText.implicitHeight + 20
                radius: 12; color: Theme.amberSoft
                RowLayout {
                    anchors { fill: parent; leftMargin: 14; rightMargin: 14 }
                    spacing: 10
                    Icon { name: "alert"; size: 16; color: Theme.amber; stroke: 2.1 }
                    Text {
                        id: oldText
                        Layout.fillWidth: true
                        text: page.behind.length ? qsTr("%1 has TMSP Deck %2 and this PC %3. Update the older one so they keep working together.")
                              .arg(page.phoneName(page.behind[0])).arg(page.version(page.behind[0])).arg(deck.appVersion) : ""
                        font.family: Theme.font; font.pixelSize: 13; color: Theme.text
                        wrapMode: Text.Wrap
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 16; color: Theme.card; border.width: 1; border.color: Theme.line
                clip: true
                readonly property var cols: [0.34, 0.26, 0.17, 0.23]
                ColumnLayout {
                    anchors.fill: parent
                    spacing: 0
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 38
                        Layout.leftMargin: 16; Layout.rightMargin: 16
                        spacing: 12
                        Repeater {
                            model: [qsTr("PHONE"), qsTr("NOW"), qsTr("TMSP DECK"), qsTr("ROLE")]
                            delegate: Text {
                                required property var modelData
                                required property int index
                                Layout.fillWidth: index < 3
                                Layout.preferredWidth: index === 0 ? 3 : index === 1 ? 2.4 : 1.3
                                Layout.minimumWidth: index === 3 ? 160 : 0
                                text: modelData
                                font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.3; color: Theme.faint
                            }
                        }
                    }
                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.line }
                    ListView {
                        id: list
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        model: page.shown
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                        delegate: Rectangle {
                            id: row
                            required property var modelData
                            readonly property var p: modelData
                            readonly property bool picked: page.sel && page.sel.id === p.id
                            width: list.width
                            height: 62
                            color: picked ? Qt.alpha(Theme.accent, Theme.dark ? 0.10 : 0.06) : rowHover.hovered ? Theme.hover : "transparent"
                            Accessible.role: Accessible.ListItem
                            Accessible.name: page.phoneName(p)
                            HoverHandler { id: rowHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: page.selId = row.p.id }
                            Rectangle { visible: row.picked; width: 3; height: parent.height; color: Theme.accent }
                            Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Theme.line }
                            RowLayout {
                                anchors { fill: parent; leftMargin: 16; rightMargin: 16 }
                                spacing: 12
                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 3
                                    spacing: 11
                                    PhoneTile { phone: row.p; size: 36 }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1
                                        RowLayout {
                                            spacing: 6
                                            Text {
                                                Layout.maximumWidth: 220
                                                text: page.phoneName(row.p)
                                                font.family: Theme.font; font.pixelSize: 14; font.weight: Font.DemiBold; color: Theme.text
                                                elide: Text.ElideRight
                                            }
                                            Rectangle {
                                                visible: row.p.isNew
                                                implicitWidth: newText.implicitWidth + 12; implicitHeight: 17; radius: 9; color: Theme.accentSoft
                                                Text { id: newText; anchors.centerIn: parent; text: qsTr("NEW"); font.family: Theme.font; font.pixelSize: 10; font.weight: Font.Bold; color: Theme.accent }
                                            }
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            text: [row.p.model, row.p.os].filter((x) => x).join(" · ")
                                            font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                                            elide: Text.ElideRight
                                        }
                                    }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 2.4
                                    spacing: 1
                                    Text {
                                        Layout.fillWidth: true
                                        text: page.nowText(row.p)
                                        font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Medium
                                        color: row.p.block ? Theme.err : row.p.watching ? Theme.accent : row.p.online ? Theme.green : Theme.faint
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        objectName: "phoneRate"
                                        visible: !!row.p.watching
                                        Layout.fillWidth: true
                                        text: row.p.watching ? page.rateText(row.p) : ""
                                        font.family: Theme.mono; font.pixelSize: 12; color: Theme.dim
                                        elide: Text.ElideRight
                                    }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1.3
                                    text: (row.p.build && row.p.build !== page.deckBuild ? "⚠ " : "") + page.version(row.p)
                                    font.family: Theme.mono; font.pixelSize: 12
                                    color: row.p.build && row.p.build !== page.deckBuild ? Theme.amber : Theme.dim
                                    elide: Text.ElideRight
                                }
                                RoleSwitch {
                                    Layout.minimumWidth: 160
                                    role: row.p.role
                                    onPicked: (r) => page.pickRole(row.p, r)
                                }
                            }
                        }
                        Text {
                            visible: page.shown.length === 0
                            anchors.centerIn: parent
                            text: page.query ? qsTr("No phone matches \"%1\".").arg(search.text.trim()) : qsTr("No phone here.")
                            font.family: Theme.font; font.pixelSize: 13; color: Theme.dim
                        }
                    }
                }
            }
        }

        // the selected phone
        Rectangle {
            Layout.preferredWidth: 320
            Layout.fillHeight: true
            color: Theme.side
            Rectangle { width: 1; height: parent.height; color: Theme.line }
            Flickable {
                anchors.fill: parent
                anchors.margins: 20
                contentHeight: aside.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ColumnLayout {
                    id: aside
                    width: parent.width
                    spacing: 14
                    visible: page.sel !== null
                    RowLayout {
                        spacing: 12
                        PhoneTile { phone: page.sel; size: 52 }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                Layout.fillWidth: true
                                text: page.sel ? page.phoneName(page.sel) : ""
                                font.family: Theme.font; font.pixelSize: 17; font.weight: Font.Bold; color: Theme.text
                                elide: Text.ElideRight
                            }
                            Row {
                                spacing: 6
                                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 7; height: 7; radius: 4; color: page.sel && page.sel.block ? Theme.err : page.sel && page.sel.online ? Theme.green : Theme.faint }
                                Text {
                                    width: 200
                                    text: !page.sel ? "" : page.sel.block ? qsTr("Blocked") : page.sel.watching ? page.nowText(page.sel) : page.sel.online ? qsTr("Online") : qsTr("Offline")
                                    font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold
                                    color: page.sel && page.sel.block ? Theme.err : page.sel && page.sel.online ? Theme.green : Theme.faint
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: facts.implicitHeight + 8
                        radius: 14; color: Theme.card; border.width: 1; border.color: Theme.line
                        ColumnLayout {
                            id: facts
                            anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 4; leftMargin: 14; rightMargin: 14 }
                            spacing: 0
                            Repeater {
                                model: page.sel ? [
                                    [qsTr("TMSP Deck"), page.version(page.sel), true],
                                    [qsTr("System"), page.sel.os || "–", false],
                                    [qsTr("Model"), page.sel.model || "–", false],
                                    [qsTr("Connection"), !page.sel.online ? "–" : page.sel.link === "relay" ? qsTr("From outside, through the relay") : page.sel.link === "p2p" ? qsTr("Peer to peer, straight to this PC") : qsTr("Same Wi-Fi"), false]].concat(page.sel.watching ? [
                                    [qsTr("Streaming now"), Theme.rate(page.sel.rate), true],
                                    [qsTr("Sent this viewing"), Theme.bytes(page.sel.sent), true],
                                    [qsTr("The video"), page.videoText(page.sel), false]] : []).concat([
                                    [qsTr("Paired"), page.stamp(page.sel.paired), false],
                                    [qsTr("Last seen"), page.sel.online ? qsTr("Now") : page.stamp(page.sel.seen), false]]) : []
                                delegate: Item {
                                    required property var modelData
                                    required property int index
                                    Layout.fillWidth: true
                                    implicitHeight: Math.max(36, factValue.height + 16)   // a long value (the connection) takes two lines
                                    Rectangle { visible: index > 0; width: parent.width; height: 1; color: Theme.line }
                                    Text {
                                        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                        text: modelData[0]; font.family: Theme.font; font.pixelSize: 13; color: Theme.dim
                                    }
                                    Text {
                                        id: factValue
                                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                        width: Math.min(implicitWidth, parent.width - 110)
                                        horizontalAlignment: Text.AlignRight
                                        text: modelData[1]
                                        font.family: modelData[2] ? Theme.mono : Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
                                        wrapMode: Text.WordWrap; maximumLineCount: 2
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }
                    Rectangle {
                        objectName: "blockedBanner"
                        visible: !!(page.sel && page.sel.block)
                        Layout.fillWidth: true
                        implicitHeight: blockedCol.implicitHeight + 24
                        radius: 14
                        color: Qt.alpha(Theme.err, Theme.dark ? 0.12 : 0.07)
                        border.width: 1; border.color: Qt.alpha(Theme.err, 0.45)
                        ColumnLayout {
                            id: blockedCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12; leftMargin: 14; rightMargin: 14 }
                            spacing: 6
                            Row {
                                spacing: 7
                                Icon { anchors.verticalCenter: parent.verticalCenter; name: "block"; size: 15; stroke: 2.2; color: Theme.err }
                                Text { text: page.blockText(page.sel); font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Bold; color: Theme.err }
                            }
                            Text {
                                Layout.fillWidth: true
                                text: qsTr("It stays paired but this PC turns it away. It keeps its role and watch positions.")
                                wrapMode: Text.Wrap
                                font.family: Theme.font; font.pixelSize: 11; color: Theme.dim; lineHeight: 1.25
                            }
                            AppButton {
                                objectName: "unblockButton"
                                Layout.topMargin: 2
                                compact: true
                                text: qsTr("Unblock")
                                onClicked: { deck.unblock(page.sel.id); page.say(qsTr("%1 can connect again").arg(page.phoneName(page.sel))) }
                            }
                        }
                    }
                    Text { text: qsTr("ROLE"); font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.4; color: Theme.faint }
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: 8
                        Repeater {
                            model: [["viewer", qsTr("Viewer"), "eye", qsTr("Watches every video. Sees this PC, but changes nothing.")],
                                    ["remote", qsTr("Remote"), "remote", qsTr("Also stops and starts videos and sets speed limits.")]]
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool on: page.sel && page.sel.role === modelData[0]
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                Layout.fillHeight: true
                                implicitHeight: roleCol.implicitHeight + 20
                                radius: 12
                                color: on ? Theme.accentSoft : cardHover.hovered ? Qt.tint(Theme.card, Theme.hover) : Theme.card
                                border.width: on ? 1.5 : 1
                                border.color: on ? Theme.accent : Theme.line
                                Accessible.role: Accessible.RadioButton
                                Accessible.name: modelData[1]
                                Accessible.checked: on
                                HoverHandler { id: cardHover; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: page.pickRole(page.sel, parent.modelData[0]) }
                                ColumnLayout {
                                    id: roleCol
                                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10; leftMargin: 11; rightMargin: 11 }
                                    spacing: 4
                                    Row {
                                        spacing: 6
                                        Icon { anchors.verticalCenter: parent.verticalCenter; name: modelData[2]; size: 14; stroke: 2.1; color: on ? Theme.accent : Theme.text }
                                        Text { text: modelData[1]; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Bold; color: on ? Theme.accent : Theme.text }
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: modelData[3]; wrapMode: Text.Wrap
                                        font.family: Theme.font; font.pixelSize: 11; color: Theme.dim; lineHeight: 1.25
                                    }
                                }
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        text: qsTr("A phone can never change a role, its own included. Changes reach it at once, without pairing again.")
                        wrapMode: Text.Wrap
                        font.family: Theme.font; font.pixelSize: 11; color: Theme.faint; lineHeight: 1.25
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 6
                        spacing: 8
                        AppButton {
                            Layout.fillWidth: true
                            compact: true
                            enabled: page.sel && page.sel.online
                            text: page.sel && page.sel.online ? qsTr("Disconnect now") : qsTr("Offline")
                            onClicked: { deck.disconnect(page.sel.id); page.say(qsTr("%1 was disconnected · it can come back").arg(page.phoneName(page.sel))) }
                        }
                        AppButton {
                            id: blockBtn
                            objectName: "blockButton"
                            visible: !!(page.sel && !page.sel.block)
                            compact: true
                            iconName: "block"
                            iconSize: 15
                            text: qsTr("Block")
                            ink: Theme.err
                            onClicked: blockMenu.popup(blockBtn, 0, blockBtn.height + 4)
                            StyledMenu {
                                id: blockMenu
                                popupType: page.appWindow ? page.appWindow.popupKind : Popup.Item
                                StyledMenuItem { enabled: false; text: qsTr("Turn this phone away") }
                                StyledMenuItem { text: qsTr("For 15 minutes"); onTriggered: page.blockFor(page.sel, 15) }
                                StyledMenuItem { text: qsTr("For an hour"); onTriggered: page.blockFor(page.sel, 60) }
                                StyledMenuItem { text: qsTr("For a day"); onTriggered: page.blockFor(page.sel, 24 * 60) }
                                MenuSeparator { contentItem: Rectangle { implicitHeight: 1; color: Theme.line } }
                                StyledMenuItem { objectName: "blockForever"; text: qsTr("Until I unblock it"); danger: true; onTriggered: page.blockFor(page.sel, 0) }
                            }
                        }
                        AppButton {
                            Layout.fillWidth: true
                            compact: true
                            text: qsTr("Unpair")
                            ink: Theme.err
                            onClicked: { page.pendId = page.sel.id; page.dialog = "unpair" }
                        }
                    }
                }
            }
        }
    }

    // -- toast -------------------------------------------------------------------------------------------------------
    Rectangle {
        id: toast
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 24 }
        z: 20
        opacity: 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 200 } }
        width: toastRow.implicitWidth + 32; height: 42; radius: 12
        color: Theme.dark ? "#F1F3F7" : "#1B2029"
        Row {
            id: toastRow
            anchors.centerIn: parent
            spacing: 9
            Icon { anchors.verticalCenter: parent.verticalCenter; name: "check"; size: 15; stroke: 2.6; color: Theme.green }
            Text { id: toastText; anchors.verticalCenter: parent.verticalCenter; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Medium; color: Theme.dark ? "#0E1116" : "#F1F3F7" }
        }
        Timer { id: toastTimer; interval: 2600; onTriggered: toast.opacity = 0 }
    }

    // -- dialogs -----------------------------------------------------------------------------------------------------
    Rectangle {
        anchors.fill: parent
        z: 30
        visible: page.dialog !== ""
        color: Theme.dark ? Qt.rgba(0, 0, 0, 0.55) : Qt.rgba(14 / 255, 17 / 255, 22 / 255, 0.35)
        TapHandler { onTapped: page.closeDialog() }
        WheelHandler { }
    }

    // pair a phone
    Rectangle {
        objectName: "pairDialog"
        visible: page.dialog === "pair"
        z: 31
        anchors.centerIn: parent
        width: Math.min(720, parent.width - 48)
        height: pairBody.implicitHeight + 40
        radius: 20; color: Theme.card; border.width: 1; border.color: Theme.line
        TapHandler { }        // keeps clicks off the scrim
        ColumnLayout {
            id: pairBody
            anchors { fill: parent; margins: 20 }
            spacing: 16
            RowLayout {
                Layout.fillWidth: true
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text { text: qsTr("Pair a phone"); font.family: Theme.font; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.text }
                    Text { text: qsTr("It can watch every video on this PC."); font.family: Theme.font; font.pixelSize: 13; color: Theme.dim }
                }
                Item { Layout.fillWidth: true }
                AppButton { kind: "ghost"; compact: true; iconName: "close"; iconSize: 14; Accessible.name: qsTr("Close"); onClicked: page.closeDialog() }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 24
                ColumnLayout {
                    spacing: 10
                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        width: 260; height: 260; radius: 18; color: "white"
                        border.width: 1; border.color: Theme.line
                        Image {
                            anchors { fill: parent; margins: 16 }
                            source: deck.pairQr
                            opacity: page.asking ? 0.15 : 1      // used: a phone is waiting for your answer
                            sourceSize: Qt.size(456, 456)
                            smooth: false
                            fillMode: Image.PreserveAspectFit
                            Accessible.role: Accessible.Graphic
                            Accessible.name: qsTr("Pairing code")
                            QrLogo { }
                        }
                        Text {
                            visible: !deck.pairQr
                            anchors.centerIn: parent
                            width: 200
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.Wrap
                            text: deck.pairError ? qsTr("This PC could not open its port for phones. Close other copies of the app and try again.") : ""
                            font.family: Theme.font; font.pixelSize: 13; color: "#B42318"
                        }
                    }
                    Row {
                        Layout.alignment: Qt.AlignHCenter
                        visible: deck.pairQr !== ""
                        spacing: 8
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: "recent"; size: 14; color: Theme.dim }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTr("A new code in %1 · one phone per code").arg(Theme.time(deck.pairSecondsLeft))
                            font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                        }
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    spacing: 12
                    Repeater {
                        model: page.asking ? [] : [qsTr("Install TMSP Deck on the phone."), qsTr("Open it and tap Scan to pair."),
                                qsTr("Point the camera at this code. The phone must be on the same Wi-Fi as this PC.")]
                        delegate: RowLayout {
                            required property var modelData
                            required property int index
                            Layout.fillWidth: true
                            spacing: 10
                            Rectangle {
                                Layout.alignment: Qt.AlignTop
                                width: 22; height: 22; radius: 11; color: Theme.accentSoft
                                Text { anchors.centerIn: parent; text: index + 1; font.family: Theme.font; font.pixelSize: 12; font.weight: Font.Bold; color: Theme.accent }
                            }
                            Text {
                                Layout.fillWidth: true
                                text: modelData; wrapMode: Text.Wrap
                                font.family: Theme.font; font.pixelSize: 13; color: Theme.text; lineHeight: 1.25
                            }
                        }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: codeCol.implicitHeight + 24
                        radius: 12; color: Theme.tile
                        visible: deck.pairCode !== "" && !page.asking
                        ColumnLayout {
                            id: codeCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                            spacing: 4
                            Text { text: qsTr("No camera? Type this code on the phone"); font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.text }
                            Text {
                                text: deck.pairCode.slice(0, 3) + " " + deck.pairCode.slice(3)
                                font.family: Theme.mono; font.pixelSize: 22; font.weight: Font.DemiBold; font.letterSpacing: 2; color: Theme.text
                            }
                        }
                    }
                    // not next to the PC: a link to send (it carries the relay's way in; the owner still says yes)
                    Rectangle {
                        objectName: "pairLinkBox"
                        Layout.fillWidth: true
                        implicitHeight: linkCol.implicitHeight + 24
                        radius: 12; color: Theme.tile
                        visible: deck.pairQr !== "" && !page.asking && deck.relayState !== "nokey"
                        ColumnLayout {
                            id: linkCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                            spacing: 8
                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    Layout.fillWidth: true
                                    text: qsTr("Not next to the PC? Send a pairing link")
                                    wrapMode: Text.Wrap
                                    font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.text
                                }
                                Text { text: qsTr("Reach from anywhere"); font.family: Theme.font; font.pixelSize: 12; color: Theme.dim }
                                Switch {
                                    id: remoteSwitch
                                    objectName: "remoteSwitch"
                                    checked: deck.remoteOn
                                    padding: 0
                                    Accessible.name: qsTr("Reach from anywhere")
                                    onToggled: deck.setRemote(checked)
                                    indicator: Rectangle {
                                        implicitWidth: 34; implicitHeight: 20; radius: 10
                                        y: parent.height / 2 - height / 2
                                        color: remoteSwitch.checked ? Theme.accent : Theme.line
                                        Rectangle {
                                            x: remoteSwitch.checked ? parent.width - width - 3 : 3
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 14; height: 14; radius: 7; color: "white"
                                            Behavior on x { NumberAnimation { duration: 120 } }
                                        }
                                    }
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                visible: deck.pairLinkReady
                                spacing: 6
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 34; radius: 9; color: Theme.card
                                    border.width: 1; border.color: Theme.line
                                    clip: true
                                    Text {
                                        anchors { left: parent.left; right: parent.right; leftMargin: 10; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                        text: deck.pairLinkShort; elide: Text.ElideRight
                                        font.family: Theme.mono; font.pixelSize: 12; color: Theme.dim
                                    }
                                }
                                AppButton {
                                    objectName: "copyPairLink"
                                    kind: "primary"; compact: true
                                    iconName: page.linkCopied ? "check" : "link"; iconSize: 14
                                    text: page.linkCopied ? qsTr("Copied") : qsTr("Copy link")
                                    onClicked: { deck.copyPairLink(); page.linkCopied = true }
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                text: deck.pairLinkReady
                                      ? qsTr("Works once, for 5 minutes. Send it only to someone you'd let watch your videos. You allow the phone here before it joins.")
                                      : page.relayText(deck.relayState)
                                visible: text !== ""
                                wrapMode: Text.Wrap
                                font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
                            }
                        }
                    }
                    // a phone came with the link: the owner checks it is the friend's and lets it in
                    Rectangle {
                        objectName: "pairAsk"
                        Layout.fillWidth: true
                        visible: page.asking
                        implicitHeight: askCol.implicitHeight + 32
                        radius: 14; color: Theme.accentSoft
                        border.width: 1; border.color: Qt.alpha(Theme.accent, 0.35)
                        ColumnLayout {
                            id: askCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
                            spacing: 10
                            Text {
                                text: qsTr("A PHONE WANTS TO JOIN")
                                font.family: Theme.font; font.pixelSize: 11; font.weight: Font.Bold; font.letterSpacing: 0.4; color: Theme.accent
                            }
                            RowLayout {
                                spacing: 12
                                Rectangle {
                                    width: 44; height: 44; radius: 12; color: Theme.greenSoft
                                    Icon { anchors.centerIn: parent; name: "phone"; size: 20; color: Theme.green }
                                }
                                ColumnLayout {
                                    spacing: 1
                                    Text {
                                        text: page.asking ? (page.ask.name || page.ask.model || qsTr("A phone")) : ""
                                        font.family: Theme.font; font.pixelSize: 15; font.weight: Font.Bold; color: Theme.text
                                    }
                                    Text {
                                        text: page.asking ? [page.ask.model, page.ask.os,
                                                             page.ask.app ? "TMSP Deck " + page.ask.app + " (" + page.ask.build + ")" : ""]
                                                            .filter((x) => !!x).join(" · ") : ""
                                        font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                                    }
                                }
                            }
                            Text { text: qsTr("Check the phone shows the same words:"); font.family: Theme.font; font.pixelSize: 13; color: Theme.text }
                            Rectangle {
                                implicitWidth: wordsText.implicitWidth + 24; implicitHeight: 32; radius: 8; color: Theme.card
                                Text {
                                    id: wordsText
                                    anchors.centerIn: parent
                                    text: page.asking ? page.ask.words.join(" · ") : ""
                                    font.family: Theme.mono; font.pixelSize: 14; font.weight: Font.DemiBold; color: Theme.text
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                text: qsTr("It joins as a Viewer. You can make it a Remote later.")
                                wrapMode: Text.Wrap
                                font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                            }
                        }
                    }
                    RowLayout {
                        Layout.alignment: Qt.AlignRight
                        visible: page.asking
                        spacing: 8
                        AppButton {
                            compact: true; text: qsTr("Refuse")
                            onClicked: {
                                const n = page.ask.name || qsTr("The phone")
                                deck.answerPairing(false)
                                page.say(qsTr("Refused · %1 was not paired").arg(n))
                            }
                        }
                        AppButton { objectName: "allowPhone"; kind: "primary"; compact: true; text: qsTr("Allow as Viewer"); onClicked: deck.answerPairing(true) }
                    }
                    Row {
                        spacing: 10
                        visible: deck.pairQr !== "" && !page.asking
                        Item {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 10; height: 10
                            Rectangle { anchors.fill: parent; radius: 5; color: Theme.accent }
                            Rectangle {
                                id: pulse
                                anchors.centerIn: parent
                                width: 10; height: 10; radius: 5; color: Theme.accent
                                SequentialAnimation on scale {
                                    running: page.dialog === "pair"; loops: Animation.Infinite
                                    NumberAnimation { from: 1; to: 2.2; duration: 1300 }
                                    PauseAnimation { duration: 300 }
                                }
                                SequentialAnimation on opacity {
                                    running: page.dialog === "pair"; loops: Animation.Infinite
                                    NumberAnimation { from: 0.6; to: 0; duration: 1300 }
                                    PauseAnimation { duration: 300 }
                                }
                            }
                        }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: qsTr("Waiting for a phone…"); font.family: Theme.font; font.pixelSize: 13; color: Theme.dim }
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: !page.asking
                        text: qsTr("It joins as a Viewer. You can make it a Remote later, here.")
                        wrapMode: Text.Wrap
                        font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                    }
                }
            }
        }
    }

    // make a phone Remote / unpair it
    Rectangle {
        visible: page.dialog === "remote" || page.dialog === "unpair"
        z: 31
        anchors.centerIn: parent
        width: Math.min(460, parent.width - 48)
        height: confirmBody.implicitHeight + 44
        radius: 20; color: Theme.card; border.width: 1; border.color: Theme.line
        TapHandler { }
        ColumnLayout {
            id: confirmBody
            anchors { fill: parent; margins: 22 }
            spacing: 10
            Rectangle {
                visible: page.dialog === "remote"
                width: 44; height: 44; radius: 12; color: Theme.accentSoft
                Icon { anchors.centerIn: parent; name: "remote"; size: 21; color: Theme.accent }
            }
            Text {
                Layout.fillWidth: true
                text: !page.pend ? "" : page.dialog === "remote" ? qsTr("Make %1 a Remote?").arg(page.phoneName(page.pend))
                                                                 : qsTr("Unpair %1?").arg(page.phoneName(page.pend))
                font.family: Theme.font; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.text
                wrapMode: Text.Wrap
            }
            Text {
                Layout.fillWidth: true
                text: page.dialog === "remote" ? qsTr("A Remote can control this PC:")
                      : qsTr("It stops at once and can't reach this PC again until it is paired anew. Its watch positions are deleted from this PC.")
                font.family: Theme.font; font.pixelSize: 13; color: Theme.dim; wrapMode: Text.Wrap; lineHeight: 1.3
            }
            Repeater {
                model: page.dialog === "remote" ? [[true, qsTr("Stop and start any video, or everything")],
                                                   [true, qsTr("Change the speed limits of this PC")],
                                                   [true, qsTr("See the peers, speeds and storage of this PC")],
                                                   [false, qsTr("Change roles or pair phones: that stays on this PC")]] : []
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 9
                    Icon { Layout.alignment: Qt.AlignTop; name: modelData[0] ? "check" : "close"; size: 15; stroke: 2.4; color: modelData[0] ? Theme.green : Theme.err }
                    Text { Layout.fillWidth: true; text: modelData[1]; wrapMode: Text.Wrap; font.family: Theme.font; font.pixelSize: 13; color: modelData[0] ? Theme.text : Theme.dim }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 8
                spacing: 8
                Item { Layout.fillWidth: true }
                AppButton { compact: true; text: qsTr("Cancel"); onClicked: page.closeDialog() }
                AppButton {
                    objectName: "confirmPhoneButton"
                    compact: true
                    kind: "primary"
                    danger: page.dialog === "unpair"
                    text: page.dialog === "remote" ? qsTr("Make Remote") : qsTr("Unpair")
                    onClicked: {
                        const p = page.pend
                        if (!p) { page.closeDialog(); return }
                        if (page.dialog === "remote") {
                            deck.setRole(p.id, "remote")
                            page.say(qsTr("%1 is a Remote now").arg(page.phoneName(p)))
                        } else {
                            deck.unpair(p.id)
                            page.say(qsTr("%1 is unpaired").arg(page.phoneName(p)))
                            page.selId = ""
                        }
                        page.closeDialog()
                    }
                }
            }
        }
    }
}
