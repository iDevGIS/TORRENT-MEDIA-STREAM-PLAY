import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// Link: the people who watch this PC from a browser (Link members), this PC's web address and the invites that wait.
// A page of its own like Phones (Main.linksOpen; from the sidebar's Link row). Design: DESIGN/project/Links.dc.html.
// **Link members only watch**: there is no role to change here. A browser gets in with an invite link (the first
// browser that opens it) or an invite key (typed on the page); both work once and last a day. A new address removes
// every member and invite (deck/links.py), which is why it asks first.
Rectangle {
    id: page
    color: Theme.bg
    property var appWindow: null
    signal back()

    readonly property bool on: deck.linkOn
    readonly property string state_: deck.linkState         // nokey | off | connecting | online | refused | replaced
    readonly property var members: deck.linkMembers
    readonly property var invites: deck.linkInvites
    readonly property int nHere: members.filter((m) => m.online && !m.block).length
    readonly property int nWatching: members.filter((m) => m.watching && !m.block).length
    readonly property int nWaiting: invites.filter((v) => v.state === "waiting").length
    property string dialog: ""                    // "" | link | key | regen
    property var made: ({})                       // the invite the dialog shows: {id, kind, text, qr, expires}
    property bool copied: false

    readonly property var tints: ["#E7A3C4", "#A9DCE8", "#F3C27A", "#B7E3A8", "#C9B8F5", "#F2A99B", "#9FD6C2", "#E6D38A"]
    function tintOf(id) {
        let h = 0
        for (let i = 0; i < id.length; i++) h = (h * 31 + id.charCodeAt(i)) & 0xffff
        return tints[h % tints.length]
    }
    function memberName(m) { return m.name || qsTr("A browser") }
    function day(t) { return Qt.formatDateTime(new Date(t * 1000), "d MMM") }
    function stamp(t) { return t ? Qt.formatDateTime(new Date(t * 1000), "d MMM · HH:mm") : "–" }
    function untilText(t) {
        const d = new Date(t * 1000)
        return Qt.formatDateTime(d, d.toDateString() === new Date().toDateString() ? "HH:mm" : "d MMM · HH:mm")
    }
    function leftText(t) {
        const s = Math.max(0, t - Date.now() / 1000)
        return s >= 3600 ? qsTr("%1 h left").arg(Math.floor(s / 3600)) : qsTr("%1 min left").arg(Math.max(1, Math.floor(s / 60)))
    }
    function nowText(m) {
        if (m.block) return qsTr("Blocked until you unblock it")
        if (m.watching) return qsTr("Watching %1").arg(m.watching) + (m.level ? " · " + (m.level === "audio" ? qsTr("Sound only") : m.level + "p") : "")
        if (m.online) return qsTr("In the library")
        return qsTr("Last seen %1").arg(stamp(m.seen))
    }
    function linkText(m) {
        if (m.block || !m.online) return "–"
        return m.link === "p2p" ? qsTr("Straight to this PC") : qsTr("Through the relay")
    }
    function inviteSub(v) {
        if (v.state === "waiting") return leftText(v.expires)
        if (v.state === "used") return v.who ? qsTr("Used by %1 · %2").arg(v.who).arg(day(v.used)) : qsTr("Used · %1").arg(day(v.used))
        return qsTr("Ran out · %1").arg(day(v.expires))
    }
    function relayText(state) {
        switch (state) {
        case "connecting": return qsTr("Connecting to the relay…")
        case "refused": return qsTr("The relay turned this PC away. Try again after restarting the app.")
        case "replaced": return qsTr("Another copy of this app is using the relay for this PC.")
        default: return ""
        }
    }
    // The members table: three columns share what the two fixed ones (joined, the buttons) leave. From the card's
    // width, never the list's: a row of fixed widths is the layout's minimum width, so the list grew with them.
    function col(i, width) {
        const flex = Math.max(0, width - 32 - 4 * 12 - 70 - 118 - 4)
        return i === 3 ? 70 : i === 4 ? 118 : Math.floor(flex * [1.35, 1.3, 1.1][i] / 3.75)
    }
    function say(text) { toastText.text = text; toast.opacity = 1; toastTimer.restart() }
    function closeDialog() { dialog = ""; made = ({}) }
    function invite(kind) {
        const v = deck.linkInvite(kind)
        if (!v.id) { say(qsTr("Too many invites are waiting. Cancel one first.")); return }
        made = v
        copied = false
        dialog = kind
    }
    function turnOn() {
        if (!deck.setLinkOn(true)) say(qsTr("This PC could not open its port for phones. Close other copies of the app and try again."))
    }

    Shortcut {
        sequence: "Esc"
        enabled: page.visible
        onActivated: if (page.dialog) page.closeDialog(); else page.back()
    }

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
                objectName: "linksBack"
                implicitHeight: 36
                leftPadding: 5; rightPadding: 15; topPadding: 0; bottomPadding: 0
                hoverEnabled: true
                text: qsTr("Back")
                Accessible.name: text
                onClicked: page.back()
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
                Text { text: qsTr("Link"); font.family: Theme.font; font.pixelSize: 15; font.weight: Font.DemiBold; color: Theme.text }
                Text {
                    Layout.fillWidth: true
                    text: page.on ? qsTr("%1 Link members · %2 here now · they watch in a browser, nothing to install").arg(page.members.length).arg(page.nHere)
                                  : qsTr("Off · nobody can reach this PC from a browser")
                    font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                    elide: Text.ElideRight
                }
            }
            AppButton {
                objectName: "inviteKeyButton"
                visible: page.on
                compact: true
                iconName: "key"; iconSize: 15
                text: qsTr("Invite key")
                onClicked: page.invite("key")
            }
            AppButton {
                objectName: "inviteLinkButton"
                visible: page.on
                kind: "primary"; compact: true
                iconName: "link"; iconSize: 15
                text: qsTr("Invite link")
                onClicked: page.invite("link")
            }
        }
    }

    // -- before Link is turned on: what it is --------------------------------------------------------------------------
    ColumnLayout {
        visible: !page.on
        anchors.centerIn: parent
        anchors.verticalCenterOffset: 32
        width: Math.min(560, parent.width - 48)
        spacing: 0
        Rectangle {
            Layout.alignment: Qt.AlignHCenter
            width: 76; height: 76; radius: 22; color: Theme.accentSoft
            Icon { anchors.centerIn: parent; name: "globe"; size: 36; stroke: 1.7; color: Theme.accent }
        }
        Text {
            Layout.fillWidth: true
            Layout.topMargin: 18
            horizontalAlignment: Text.AlignHCenter
            text: qsTr("Let someone watch from a browser")
            font.family: Theme.font; font.pixelSize: 24; font.weight: Font.Bold; color: Theme.text
            wrapMode: Text.Wrap
        }
        Text {
            Layout.fillWidth: true
            Layout.topMargin: 10
            horizontalAlignment: Text.AlignHCenter
            text: qsTr("Link gives this PC a web address. People you invite open it on a phone, an iPad or a computer and watch your videos there: nothing to install. They can only watch; they never control this PC.")
            font.family: Theme.font; font.pixelSize: 14; color: Theme.dim; lineHeight: 1.35
            wrapMode: Text.Wrap
        }
        ColumnLayout {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 22
            Layout.maximumWidth: 440
            spacing: 10
            Repeater {
                model: [qsTr("Make an invite link and send it to one person. It works once and lasts a day."),
                        qsTr("The first browser that opens it becomes a Link member and keeps its place."),
                        qsTr("Block or remove a member here at any time, or make a new address to start over.")]
                delegate: RowLayout {
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    spacing: 12
                    Rectangle {
                        Layout.alignment: Qt.AlignTop
                        width: 24; height: 24; radius: 12; color: Theme.tile
                        Text { anchors.centerIn: parent; text: index + 1; font.family: Theme.font; font.pixelSize: 12; font.weight: Font.Bold; color: Theme.dim }
                    }
                    Text {
                        Layout.fillWidth: true
                        text: modelData; wrapMode: Text.Wrap
                        font.family: Theme.font; font.pixelSize: 13; color: Theme.text; lineHeight: 1.25
                    }
                }
            }
        }
        AppButton {
            objectName: "linkTurnOn"
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 26
            kind: "primary"
            enabled: page.state_ !== "nokey"
            text: qsTr("Turn on Link")
            onClicked: page.turnOn()
        }
        Text {
            Layout.fillWidth: true
            Layout.topMargin: 12
            horizontalAlignment: Text.AlignHCenter
            text: page.state_ === "nokey" ? qsTr("This copy of the app can't be reached from outside the home.")
                                          : qsTr("The address is made on this PC. Video goes straight from this PC to the browser, encrypted.")
            font.family: Theme.font; font.pixelSize: 12; color: page.state_ === "nokey" ? Theme.amber : Theme.faint
            wrapMode: Text.Wrap
        }
    }

    // -- the address, the members, the invites --------------------------------------------------------------------------
    RowLayout {
        visible: page.on
        anchors { left: parent.left; right: parent.right; top: bar.bottom; bottom: parent.bottom }
        spacing: 0

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.margins: 20
            Layout.leftMargin: 24
            spacing: 16

            // this PC's address
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: addrRow.implicitHeight + 28
                radius: 14; color: Theme.card; border.width: 1; border.color: Theme.line
                RowLayout {
                    id: addrRow
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 16; rightMargin: 14 }
                    spacing: 14
                    Rectangle {
                        width: 44; height: 44; radius: 12; color: Theme.accentSoft
                        Icon { anchors.centerIn: parent; name: "globe"; size: 22; color: Theme.accent }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3
                        Text { text: qsTr("THIS PC'S ADDRESS"); font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.4; color: Theme.faint }
                        Text {
                            objectName: "linkAddress"
                            Layout.fillWidth: true
                            textFormat: Text.StyledText
                            text: "<font color=\"" + Theme.dim + "\">" + deck.linkBase + "</font><b>" + deck.linkKey + "</b>"
                            font.family: Theme.mono; font.pixelSize: 17; color: Theme.text
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true
                            text: page.relayText(page.state_) || qsTr("It stays the same until you make a new one. Knowing it is not enough: a browser gets in only with an invite.")
                            font.family: Theme.font; font.pixelSize: 12; color: page.relayText(page.state_) ? Theme.amber : Theme.dim; lineHeight: 1.2
                            wrapMode: Text.Wrap
                        }
                    }
                    AppButton {
                        compact: true
                        iconName: "copy"; iconSize: 14
                        text: qsTr("Copy")
                        onClicked: { deck.linkCopyAddress(); page.say(qsTr("Address copied")) }
                    }
                    AppButton {
                        objectName: "newAddressButton"
                        compact: true
                        iconName: "update"; iconSize: 14
                        text: qsTr("New address")
                        onClicked: page.dialog = "regen"
                    }
                    Switch {
                        id: onSwitch
                        objectName: "linkSwitch"
                        checked: true
                        padding: 0
                        Accessible.name: qsTr("Link is on")
                        onToggled: { deck.setLinkOn(false); checked = true }
                        indicator: Rectangle {
                            implicitWidth: 44; implicitHeight: 26; radius: 13
                            y: parent.height / 2 - height / 2
                            color: Theme.primary
                            Rectangle {
                                x: parent.width - width - 3
                                anchors.verticalCenter: parent.verticalCenter
                                width: 20; height: 20; radius: 10; color: "white"
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                Repeater {
                    model: [[qsTr("Link members"), page.members.length, qsTr("browsers"), Theme.accent],
                            [qsTr("Here now"), page.nHere, qsTr("of 4 at once"), Theme.green],
                            [qsTr("Watching"), page.nWatching, qsTr("right now"), Theme.green],
                            [qsTr("Invites waiting"), page.nWaiting, qsTr("not opened yet"), Theme.amberDot]]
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
                        }
                    }
                }
            }

            // Link members
            Rectangle {
                id: membersCard
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 16; color: Theme.card; border.width: 1; border.color: Theme.line
                clip: true
                ColumnLayout {
                    anchors.fill: parent
                    spacing: 0
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 38
                        Layout.leftMargin: 16; Layout.rightMargin: 16
                        spacing: 12
                        Repeater {
                            model: [qsTr("LINK MEMBER"), qsTr("NOW"), qsTr("CONNECTION"), qsTr("JOINED"), ""]
                            delegate: Text {
                                required property var modelData
                                required property int index
                                Layout.preferredWidth: page.col(index, membersCard.width)
                                text: modelData
                                font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.3; color: Theme.faint
                            }
                        }
                    }
                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.line }
                    ListView {
                        id: list
                        objectName: "linkMembers"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        model: page.members
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                        delegate: Rectangle {
                            id: row
                            required property var modelData
                            readonly property var m: modelData
                            width: list.width
                            height: 62
                            color: rowHover.hovered ? Theme.hover : "transparent"
                            opacity: m.block ? 0.6 : 1
                            Accessible.role: Accessible.ListItem
                            Accessible.name: page.memberName(m)
                            HoverHandler { id: rowHover }
                            Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Theme.line }
                            RowLayout {
                                anchors { fill: parent; leftMargin: 16; rightMargin: 16 }
                                spacing: 12
                                RowLayout {
                                    Layout.fillWidth: false
                                    Layout.preferredWidth: page.col(0, membersCard.width)
                                    Layout.maximumWidth: page.col(0, membersCard.width)
                                    spacing: 11
                                    Rectangle {
                                        width: 36; height: 36; radius: 18
                                        color: page.tintOf(row.m.id)
                                        Text {
                                            visible: !!row.m.name
                                            anchors.centerIn: parent
                                            text: row.m.name ? row.m.name.charAt(0).toUpperCase() : ""
                                            font.family: Theme.font; font.pixelSize: 14; font.weight: Font.Bold; color: "#1E1B33"
                                        }
                                        Icon { visible: !row.m.name; anchors.centerIn: parent; name: "globe"; size: 17; color: "#1E1B33" }
                                        Rectangle {
                                            anchors { right: parent.right; bottom: parent.bottom; rightMargin: -1; bottomMargin: -1 }
                                            width: 11; height: 11; radius: 6
                                            color: row.m.block ? Theme.err : row.m.online ? Theme.green : Theme.faint
                                            border.width: 2; border.color: Theme.card
                                        }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1
                                        Text {
                                            Layout.fillWidth: true
                                            text: page.memberName(row.m)
                                            font.family: Theme.font; font.pixelSize: 14; font.weight: Font.DemiBold; color: Theme.text
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            text: [row.m.browser, row.m.os].filter((x) => x).join(" · ")
                                            font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                                            elide: Text.ElideRight
                                        }
                                    }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: false
                                    Layout.preferredWidth: page.col(1, membersCard.width)
                                    Layout.maximumWidth: page.col(1, membersCard.width)
                                    spacing: 1
                                    Text {
                                        Layout.fillWidth: true
                                        text: page.nowText(row.m)
                                        font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Medium
                                        color: row.m.block ? Theme.err : row.m.watching ? Theme.accent : row.m.online ? Theme.text : Theme.faint
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        visible: !!row.m.watching && !row.m.block
                                        Layout.fillWidth: true
                                        text: qsTr("%1 to this browser").arg(Theme.rate(row.m.rate))
                                        font.family: Theme.mono; font.pixelSize: 12; color: Theme.dim
                                        elide: Text.ElideRight
                                    }
                                }
                                Text {
                                    Layout.preferredWidth: page.col(2, membersCard.width)
                                    text: page.linkText(row.m)
                                    font.family: Theme.font; font.pixelSize: 13; color: Theme.dim
                                    elide: Text.ElideRight
                                }
                                Text {
                                    Layout.preferredWidth: 70
                                    text: page.day(row.m.joined)
                                    font.family: Theme.font; font.pixelSize: 13; color: Theme.dim
                                }
                                Row {
                                    Layout.preferredWidth: 118
                                    Layout.fillWidth: false
                                    layoutDirection: Qt.RightToLeft
                                    spacing: 6
                                    AppButton {
                                        compact: true
                                        implicitHeight: 30; implicitWidth: 30
                                        iconName: "trash"; iconSize: 14
                                        ink: Theme.err
                                        Accessible.name: qsTr("Remove")
                                        onClicked: {
                                            const name = page.memberName(row.m)
                                            deck.linkRemove(row.m.id)
                                            page.say(qsTr("%1 was removed · that browser needs a new invite").arg(name))
                                        }
                                    }
                                    AppButton {
                                        compact: true
                                        implicitHeight: 30
                                        font.pixelSize: 12
                                        text: row.m.block ? qsTr("Unblock") : qsTr("Block")
                                        onClicked: {
                                            const name = page.memberName(row.m), was = row.m.block
                                            deck.linkBlock(row.m.id, !was)
                                            page.say(was ? qsTr("%1 can watch again").arg(name) : qsTr("%1 is blocked").arg(name))
                                        }
                                    }
                                }
                            }
                        }
                        Text {
                            visible: page.members.length === 0
                            anchors.centerIn: parent
                            width: parent.width - 80
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.Wrap
                            text: qsTr("Nobody yet. Make an invite link and send it: the first browser that opens it becomes a Link member.")
                            font.family: Theme.font; font.pixelSize: 13; color: Theme.dim; lineHeight: 1.3
                        }
                    }
                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.line }
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 40
                        Layout.leftMargin: 16; Layout.rightMargin: 16
                        spacing: 8
                        Icon { name: "eye"; size: 14; color: Theme.dim }
                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Link members only watch. They see what is ready and what is downloading, never peers, speeds or limits. Up to 4 watch at once.")
                            font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }

        // invites that wait
        Rectangle {
            Layout.preferredWidth: 324
            Layout.fillHeight: true
            Layout.topMargin: 20; Layout.bottomMargin: 20; Layout.rightMargin: 24
            radius: 16; color: Theme.card; border.width: 1; border.color: Theme.line
            clip: true
            ColumnLayout {
                anchors.fill: parent
                spacing: 0
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.margins: 16
                    Layout.topMargin: 14; Layout.bottomMargin: 10
                    spacing: 3
                    Text { text: qsTr("Invites"); font.family: Theme.font; font.pixelSize: 14; font.weight: Font.DemiBold; color: Theme.text }
                    Text { text: qsTr("Each works once and lasts a day."); font.family: Theme.font; font.pixelSize: 12; color: Theme.dim }
                }
                ListView {
                    id: inviteList
                    objectName: "linkInvites"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.leftMargin: 10; Layout.rightMargin: 10
                    clip: true
                    model: page.invites
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                    delegate: Item {
                        id: inv
                        required property var modelData
                        readonly property var v: modelData
                        readonly property bool waiting: v.state === "waiting"
                        width: inviteList.width
                        height: 54
                        opacity: waiting ? 1 : 0.55
                        Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Theme.line }
                        RowLayout {
                            anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                            spacing: 10
                            Rectangle {
                                width: 32; height: 32; radius: 10
                                color: inv.waiting ? Theme.accentSoft : Theme.tile
                                Icon { anchors.centerIn: parent; name: inv.v.kind === "key" ? "key" : "link"; size: 15; stroke: 2; color: inv.waiting ? Theme.accent : Theme.faint }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    Layout.fillWidth: true
                                    text: inv.v.label
                                    font.family: Theme.mono; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
                                    elide: Text.ElideRight
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: page.inviteSub(inv.v)
                                    font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                                    elide: Text.ElideRight
                                }
                            }
                            AppButton {
                                visible: inv.waiting
                                compact: true
                                implicitHeight: 30; implicitWidth: 30
                                iconName: "copy"; iconSize: 13
                                Accessible.name: qsTr("Copy")
                                onClicked: if (deck.linkCopyInvite(inv.v.id))
                                               page.say(inv.v.kind === "key" ? qsTr("Invite key copied") : qsTr("Invite link copied"))
                            }
                            AppButton {
                                visible: inv.waiting
                                compact: true
                                implicitHeight: 30; implicitWidth: 30
                                iconName: "close"; iconSize: 13
                                ink: Theme.dim
                                Accessible.name: qsTr("Cancel this invite")
                                onClicked: { deck.linkRevoke(inv.v.id); page.say(qsTr("Invite cancelled")) }
                            }
                        }
                    }
                    Text {
                        visible: page.invites.length === 0
                        anchors.centerIn: parent
                        text: qsTr("No invite waits.")
                        font.family: Theme.font; font.pixelSize: 13; color: Theme.dim
                    }
                }
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: helpCol.implicitHeight + 26
                    color: "transparent"
                    Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Theme.line }
                    ColumnLayout {
                        id: helpCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16; topMargin: 12 }
                        spacing: 6
                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.StyledText
                            text: "<b><font color=\"" + Theme.text + "\">" + qsTr("Invite link") + ":</font></b> " + qsTr("the first browser to open it becomes a member.")
                            font.family: Theme.font; font.pixelSize: 12; color: Theme.dim; lineHeight: 1.25
                            wrapMode: Text.Wrap
                        }
                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.StyledText
                            text: "<b><font color=\"" + Theme.text + "\">" + qsTr("Invite key") + ":</font></b> " + qsTr("for someone whose link was already opened by another browser. The page asks them for it.")
                            font.family: Theme.font; font.pixelSize: 12; color: Theme.dim; lineHeight: 1.25
                            wrapMode: Text.Wrap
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
        z: 40
        opacity: 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 200 } }
        width: Math.min(parent.width - 48, toastRow.implicitWidth + 32); height: 42; radius: 12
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

    // a new invite link
    Rectangle {
        objectName: "inviteLinkDialog"
        visible: page.dialog === "link"
        z: 31
        anchors.centerIn: parent
        width: Math.min(660, parent.width - 48)
        height: linkBody.implicitHeight + 48
        radius: 20; color: Theme.card; border.width: 1; border.color: Theme.line
        TapHandler { }        // keeps clicks off the scrim
        RowLayout {
            id: linkBody
            anchors { fill: parent; margins: 24 }
            spacing: 24
            ColumnLayout {
                Layout.alignment: Qt.AlignTop
                spacing: 10
                Rectangle {
                    width: 196; height: 196; radius: 16; color: "white"
                    border.width: 1; border.color: Theme.line
                    Image {
                        anchors { fill: parent; margins: 14 }
                        source: page.made.qr || ""
                        sourceSize: Qt.size(336, 336)
                        smooth: false
                        fillMode: Image.PreserveAspectFit
                        Accessible.role: Accessible.Graphic
                        Accessible.name: qsTr("Invite link")
                        QrLogo { }
                    }
                }
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: qsTr("Or let them scan this")
                    font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: 0
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Send this link to one person")
                    font.family: Theme.font; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.text
                    wrapMode: Text.Wrap
                }
                Text {
                    Layout.fillWidth: true
                    Layout.topMargin: 6
                    text: qsTr("The first browser that opens it becomes a Link member of this PC. After that the link is spent.")
                    font.family: Theme.font; font.pixelSize: 13; color: Theme.dim; lineHeight: 1.3
                    wrapMode: Text.Wrap
                }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.topMargin: 14
                    implicitHeight: linkShown.implicitHeight + 22
                    radius: 10; color: Theme.tile
                    Text {
                        id: linkShown
                        objectName: "inviteLinkText"
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 12 }
                        text: (page.made.text || "").replace(/^https?:\/\//, "")
                        font.family: Theme.mono; font.pixelSize: 12; color: Theme.text; lineHeight: 1.3
                        wrapMode: Text.WrapAnywhere
                    }
                }
                Repeater {
                    model: [qsTr("Works once"),
                            qsTr("Good for one day, until %1").arg(page.made.expires ? page.untilText(page.made.expires) : ""),
                            qsTr("They can watch, never control this PC")]
                    delegate: RowLayout {
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        Layout.topMargin: index ? 7 : 12
                        spacing: 8
                        Icon { name: "check"; size: 14; stroke: 2.3; color: Theme.green }
                        Text { Layout.fillWidth: true; text: modelData; wrapMode: Text.Wrap; font.family: Theme.font; font.pixelSize: 13; color: Theme.dim }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 18
                    spacing: 8
                    Item { Layout.fillWidth: true }
                    AppButton { compact: true; text: qsTr("Done"); onClicked: page.closeDialog() }
                    AppButton {
                        objectName: "copyInviteLink"
                        compact: true; kind: "primary"
                        text: page.copied ? qsTr("Copied") : qsTr("Copy link")
                        onClicked: { deck.copyText(page.made.text || ""); page.copied = true }
                    }
                }
            }
        }
    }

    // a new invite key
    Rectangle {
        objectName: "inviteKeyDialog"
        visible: page.dialog === "key"
        z: 31
        anchors.centerIn: parent
        width: Math.min(460, parent.width - 48)
        height: keyBody.implicitHeight + 48
        radius: 20; color: Theme.card; border.width: 1; border.color: Theme.line
        TapHandler { }
        ColumnLayout {
            id: keyBody
            anchors { fill: parent; margins: 24 }
            spacing: 0
            Rectangle {
                width: 44; height: 44; radius: 12; color: Theme.accentSoft
                Icon { anchors.centerIn: parent; name: "key"; size: 21; stroke: 2; color: Theme.accent }
            }
            Text {
                Layout.fillWidth: true
                Layout.topMargin: 14
                text: qsTr("An invite key for one browser")
                font.family: Theme.font; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.text
                wrapMode: Text.Wrap
            }
            Text {
                Layout.fillWidth: true
                Layout.topMargin: 6
                text: qsTr("For someone who opened this PC's address, or a link that was already used: the page asks for a key. Tell them this one.")
                font.family: Theme.font; font.pixelSize: 13; color: Theme.dim; lineHeight: 1.3
                wrapMode: Text.Wrap
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.topMargin: 16
                implicitHeight: 64
                radius: 14; color: Theme.tile
                Text {
                    objectName: "inviteKeyText"
                    anchors.centerIn: parent
                    text: page.made.text || ""
                    font.family: Theme.mono; font.pixelSize: 30; font.weight: Font.DemiBold; font.letterSpacing: 3; color: Theme.text
                }
            }
            Text {
                Layout.fillWidth: true
                Layout.topMargin: 10
                horizontalAlignment: Text.AlignHCenter
                text: qsTr("Works once · good until %1").arg(page.made.expires ? page.untilText(page.made.expires) : "")
                font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                wrapMode: Text.Wrap
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 18
                spacing: 8
                Item { Layout.fillWidth: true }
                AppButton { compact: true; text: qsTr("Done"); onClicked: page.closeDialog() }
                AppButton {
                    compact: true; kind: "primary"
                    text: page.copied ? qsTr("Copied") : qsTr("Copy key")
                    onClicked: { deck.copyText(page.made.text || ""); page.copied = true }
                }
            }
        }
    }

    // confirm: a new address
    Rectangle {
        objectName: "newAddressDialog"
        visible: page.dialog === "regen"
        z: 31
        anchors.centerIn: parent
        width: Math.min(470, parent.width - 48)
        height: regenBody.implicitHeight + 44
        radius: 20; color: Theme.card; border.width: 1; border.color: Theme.line
        TapHandler { }
        ColumnLayout {
            id: regenBody
            anchors { fill: parent; margins: 22 }
            spacing: 0
            Rectangle {
                width: 44; height: 44; radius: 12; color: Theme.amberSoft
                Icon { anchors.centerIn: parent; name: "update"; size: 21; stroke: 2; color: Theme.amber }
            }
            Text {
                Layout.fillWidth: true
                Layout.topMargin: 14
                text: qsTr("Make a new address?")
                font.family: Theme.font; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.text
                wrapMode: Text.Wrap
            }
            Text {
                Layout.fillWidth: true
                Layout.topMargin: 8
                textFormat: Text.StyledText
                text: qsTr("The address in use now stops working at once.") + " <b><font color=\"" + Theme.text + "\">"
                      + qsTr("Every Link member is removed (%1 now)").arg(page.members.length) + "</font></b> "
                      + qsTr("and the invites that wait are cancelled: everyone has to be invited again at the new address. Phones paired with TMSP Deck are not touched.")
                font.family: Theme.font; font.pixelSize: 13; color: Theme.dim; lineHeight: 1.3
                wrapMode: Text.Wrap
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 18
                spacing: 8
                Item { Layout.fillWidth: true }
                AppButton { compact: true; text: qsTr("Cancel"); onClicked: page.closeDialog() }
                AppButton {
                    objectName: "confirmNewAddress"
                    compact: true; kind: "primary"; danger: true
                    text: qsTr("New address")
                    onClicked: {
                        deck.linkNewAddress()
                        page.closeDialog()
                        page.say(qsTr("New address · everyone needs a new invite"))
                    }
                }
            }
        }
    }
}
