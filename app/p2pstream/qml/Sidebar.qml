import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects

// The app's left sidebar: library filters, update / storage / online cards, theme and language, the version.
// Main.qml shows it next to the library and, if you turn it on (backend.playerSidebar), next to the player.
Item {
    id: page
    implicitWidth: 248
    property string filter: "all"
    property bool current: true          // false next to the player: no filter is "the page you're on"
    signal navigate(string filter)       // a library filter was picked (Main leaves the player first)
    signal openStorage()
    property int popupKind: Popup.Item      // Popup.Window while the player shows HDR video (Main.popupKind)
    signal openUpdates()
    signal openAbout()

    function inFilter(l, f) {
        if (f === "downloading") return ["metadata", "checking", "downloading", "full", "moving"].indexOf(l.state) >= 0
        if (f === "sharing") return l.state === "seeding"
        if (f === "watched") return l.watched
        return true
    }
    function count(f) {
        let n = 0
        for (const l of backend.lessons) if (inFilter(l, f)) n++
        return n
    }

    Rectangle {
        id: sidebar
        anchors.fill: parent
        color: Theme.side
        Rectangle { anchors { top: parent.top; bottom: parent.bottom; right: parent.right } width: 1; color: Theme.line }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            anchors.topMargin: 20
            spacing: 4

            RowLayout {
                spacing: 12
                Layout.fillWidth: true
                Layout.bottomMargin: 20
                Layout.leftMargin: 4
                Image {
                    // the app icon itself (same file as the window / tray / .exe icon)
                    width: 40; height: 40
                    source: "logo.svg"
                    sourceSize: Qt.size(80, 80)
                    smooth: true
                    layer.enabled: true
                    layer.effect: MultiEffect { shadowEnabled: true; shadowColor: Theme.glow; shadowBlur: 0.7; shadowVerticalOffset: 4; autoPaddingEnabled: true }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    Text {
                        // long product name: wraps after a hyphen (TORRENT-MEDIA- / STREAM-PLAY) instead of being cut off
                        Layout.fillWidth: true
                        text: appName
                        font.family: Theme.font; font.pixelSize: 14; font.weight: Font.Bold; color: Theme.text
                        wrapMode: Text.Wrap; lineHeight: 0.95
                    }
                    Text { text: appTagline; font.family: Theme.font; font.pixelSize: 12; color: Theme.dim }
                }
            }

            SectionLabel { text: qsTr("My library") }
            NavItem { iconName: "library"; text: qsTr("All videos"); count: page.count("all"); active: page.current &&  page.filter === "all"; onClicked: page.navigate("all") }
            NavItem { iconName: "down"; text: qsTr("Downloading"); count: page.count("downloading"); active: page.current &&  page.filter === "downloading"; onClicked: page.navigate("downloading") }
            NavItem { iconName: "share"; text: qsTr("Sharing"); count: page.count("sharing"); active: page.current &&  page.filter === "sharing"; onClicked: page.navigate("sharing") }
            NavItem { iconName: "done"; text: qsTr("Watched"); count: page.count("watched"); active: page.current &&  page.filter === "watched"; onClicked: page.navigate("watched") }

            SectionLabel { text: qsTr("Publish"); Layout.topMargin: 18 }
            NavItem { iconName: "publish"; text: qsTr("Share a video"); badge: qsTr("Soon"); enabled: false }

            Item { Layout.fillHeight: true }

            // Update card: only while a new version is found, downloading or ready (click: the Updates dialog)
            Rectangle {
                id: updateCard
                objectName: "updateCard"
                readonly property string st: updater.state
                visible: st === "available" || st === "downloading" || st === "ready"
                Layout.fillWidth: true
                Layout.bottomMargin: 6
                implicitHeight: updRow.implicitHeight + 22
                radius: 14
                color: updHover.hovered ? Qt.lighter(Theme.accentSoft, Theme.dark ? 1.15 : 0.98) : Theme.accentSoft
                border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, updHover.hovered ? 0.7 : 0.35)
                HoverHandler { id: updHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: page.openUpdates() }
                RowLayout {
                    id: updRow
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 12 }
                    spacing: 10
                    Icon { name: updateCard.st === "ready" ? "sparkle" : "update"; size: 16; color: Theme.accent }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text {
                            Layout.fillWidth: true
                            text: updateCard.st === "ready" ? qsTr("Restart to update") : qsTr("Update available")
                            elide: Text.ElideRight
                            font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
                        }
                        Text {
                            Layout.fillWidth: true
                            text: updateCard.st === "downloading"
                                  ? qsTr("Downloading %1%").arg(Math.floor(100 * updater.done / Math.max(1, updater.total)))
                                  : qsTr("Version %1").arg(updater.version)
                            elide: Text.ElideRight
                            font.family: Theme.font; font.pixelSize: 11; color: Theme.dim
                            font.features: { "tnum": 1 }
                        }
                        Rectangle {
                            // how far the download is (only while downloading)
                            visible: updateCard.st === "downloading"
                            Layout.fillWidth: true
                            Layout.topMargin: 5
                            height: 4; radius: 2; color: Theme.track
                            Rectangle {
                                height: parent.height; radius: 2; color: Theme.accent
                                width: parent.width * Math.min(1, updater.done / Math.max(1, updater.total))
                                Behavior on width { NumberAnimation { duration: 200 } }
                            }
                        }
                    }
                    Icon { name: "chevron"; size: 14; color: Theme.accent }
                }
            }

            // Storage card (click: drive, folder and space limit)
            Rectangle {
                id: storageCard
                objectName: "storageCard"
                readonly property real used: backend.totals.used || 0
                readonly property real limit: backend.totals.storageLimit || 0
                readonly property bool full: !!backend.totals.full
                Layout.fillWidth: true
                Layout.bottomMargin: 6
                implicitHeight: storageCol.implicitHeight + 24
                radius: 14
                color: storageHover.hovered ? Theme.card2 : Theme.card
                border.color: storageCard.full ? Theme.amberDot : storageHover.hovered ? Theme.accent : Theme.line
                HoverHandler { id: storageHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: page.openStorage() }
                ToolTip.visible: storageHover.hovered
                ToolTip.delay: 600
                ToolTip.text: backend.totals.downloadDir || ""
                Column {
                    id: storageCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12; leftMargin: 14; rightMargin: 14 }
                    spacing: 7
                    RowLayout {
                        width: parent.width
                        spacing: 8
                        Icon { name: "folder"; size: 15; color: storageCard.full ? Theme.amberDot : Theme.dim }
                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Storage")
                            font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
                        }
                        Text {
                            text: storageCard.limit > 0 ? qsTr("%1 of %2").arg(Theme.bytes(storageCard.used)).arg(Theme.bytes(storageCard.limit))
                                                        : Theme.bytes(storageCard.used)
                            font.family: Theme.font; font.pixelSize: 11; color: Theme.dim; font.features: { "tnum": 1 }
                        }
                    }
                    Rectangle {
                        visible: storageCard.limit > 0
                        width: parent.width; height: 4; radius: 2; color: Theme.track
                        Rectangle {
                            height: parent.height; radius: 2
                            width: parent.width * Math.min(1, storageCard.used / Math.max(1, storageCard.limit))
                            color: storageCard.full || storageCard.used > storageCard.limit * 0.9 ? Theme.amberDot : Theme.accent
                        }
                    }
                    Text {
                        width: parent.width
                        text: storageCard.full ? qsTr("Limit reached · downloads paused")
                            : (storageCard.limit > 0 ? "" : qsTr("No limit") + " · ")
                              + qsTr("%1 free on %2").arg(Theme.bytes(Math.max(0, backend.totals.free || 0)))
                                    .arg(((backend.totals.downloadDir || "").match(/^[A-Za-z]:/) || ["/"])[0].toUpperCase())
                        font.family: Theme.font; font.pixelSize: 11
                        color: storageCard.full ? Theme.amber : Theme.faint
                        elide: Text.ElideRight
                    }
                }
            }

            // Online card (click: the peers; the speed button in its corner: speed limits)
            Rectangle {
                id: onlineCard
                objectName: "onlineCard"
                function openLimits() { limitMenu.popup(onlineCard, 0, -limitMenu.implicitHeight - 8) }
                function openPeers() { peersPanel.open() }
                Layout.fillWidth: true
                implicitHeight: onlineCol.implicitHeight + 28
                radius: 14
                color: onlineHover.hovered ? Theme.card2 : Theme.card
                border.color: onlineHover.hovered ? Theme.accent : Theme.line
                HoverHandler { id: onlineHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: if (!speedBtn.hovered) onlineCard.openPeers() }   // the speed button has its own
                ToolTip.visible: onlineHover.hovered && !speedBtn.hovered
                ToolTip.delay: 600
                ToolTip.text: qsTr("See the peers")
                AppButton {
                    id: speedBtn
                    objectName: "speedLimitsButton"
                    anchors { right: parent.right; top: parent.top; margins: 6 }
                    kind: "ghost"; compact: true; implicitWidth: 30; implicitHeight: 30
                    iconName: "speed"; iconSize: 15
                    ink: (backend.totals.downLimit || backend.totals.upLimit) ? Theme.accent : Theme.faint
                    Accessible.name: qsTr("Speed limits")
                    ToolTip.visible: hovered; ToolTip.delay: 400; ToolTip.text: qsTr("Speed limits")
                    onClicked: onlineCard.openLimits()
                }
                PeersPanel {
                    id: peersPanel
                    objectName: "peersPanel"
                    popupType: page.popupKind
                    x: onlineCard.width + 12
                    y: onlineCard.height - height
                }
                Column {
                    id: onlineCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                    spacing: 10
                    Row {
                        spacing: 8
                        Rectangle {
                            width: 8; height: 8; radius: 4
                            anchors.verticalCenter: parent.verticalCenter
                            color: backend.totals.paused ? Theme.amberDot : Theme.green
                        }
                        Text {
                            text: backend.totals.paused ? qsTr("Sharing paused") : qsTr("Online")
                            font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
                        }
                        Text {
                            text: qsTr("%n peer(s)", "", backend.totals.peers || 0)
                            font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                    Row {
                        spacing: 14
                        Row { spacing: 4
                            Icon { name: "down"; size: 14; color: Theme.dim; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: Theme.rate(backend.totals.down || 0); font.family: Theme.mono; font.pixelSize: 12; color: Theme.text }
                        }
                        Row { spacing: 4
                            Icon { name: "up"; size: 14; color: Theme.dim; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: Theme.rate(backend.totals.up || 0); font.family: Theme.mono; font.pixelSize: 12; color: Theme.text }
                        }
                    }
                    // who the traffic is with
                    Text {
                        visible: (backend.totals.peers || 0) > 0
                        width: parent.width
                        text: qsTr("%1 sending · %2 getting").arg(backend.totals.sending || 0).arg(backend.totals.receiving || 0)
                        font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
                        elide: Text.ElideRight
                        topPadding: -4
                    }
                    Text {
                        visible: (backend.totals.downLimit || 0) > 0 || (backend.totals.upLimit || 0) !== 0
                        width: parent.width
                        text: qsTr("Limit") + "  ↓ " + page.limitName(backend.totals.downLimit || 0)
                              + "  ↑ " + (page.uploadOff ? Theme.rate(0) : page.limitName(backend.totals.upLimit || 0))
                        font.family: Theme.font; font.pixelSize: 11; color: Theme.accent
                        elide: Text.ElideRight
                    }
                }
            }

            // Theme + language
            RowLayout {
                Layout.topMargin: 8
                spacing: 6
                AppButton {
                    kind: "ghost"; compact: true
                    Layout.fillWidth: true
                    iconName: backend.theme === "dark" ? "moon" : backend.theme === "light" ? "sun" : "settings"
                    text: backend.theme === "dark" ? qsTr("Dark") : backend.theme === "light" ? qsTr("Light") : qsTr("Match system")
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Theme")
                    onClicked: backend.theme = backend.theme === "system" ? "light" : backend.theme === "light" ? "dark" : "system"
                }
                AppButton {
                    id: langBtn
                    kind: "soft"; compact: true
                    iconName: "globe"
                    text: backend.languages.find(l => l.code === backend.lang).short
                    Accessible.name: qsTr("Language")
                    onClicked: langMenu.open()
                    StyledMenu {
                        id: langMenu
                        popupType: page.popupKind
                        y: -implicitHeight - 6
                        Repeater {
                            model: backend.languages
                            StyledMenuItem {
                                text: modelData.name
                                tickable: true
                                ticked: modelData.code === backend.lang
                                font.family: Theme.font
                                onTriggered: backend.lang = modelData.code
                            }
                        }
                    }
                }
            }

            // This version (click: Updates and what's new) · About (the people who make the app)
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 2
                spacing: 0
                Item { Layout.fillWidth: true }
                FootLink {
                    id: versionBtn
                    objectName: "versionButton"
                    text: qsTr("Version %1").arg(backend.version) + "  ·  " + qsTr("Updates")
                    Accessible.name: qsTr("Updates")
                    onClicked: page.openUpdates()
                }
                Text { text: "  ·  "; font.family: Theme.font; font.pixelSize: 11; color: Theme.faint }
                FootLink {
                    objectName: "aboutButton"
                    text: qsTr("About")
                    onClicked: page.openAbout()
                }
                Item { Layout.fillWidth: true }
            }
        }
    }

    // Speed limits, opened from the Online card (the player's drawer has the same menu)
    readonly property bool uploadOff: (backend.totals.upLimit || 0) < 0
    function limitName(v) { return limitMenu.limitName(v) }
    LimitMenu { id: limitMenu; popupType: page.popupKind }

    component SectionLabel: Text {
        font.family: Theme.font
        font.pixelSize: 11
        font.weight: Font.DemiBold
        font.letterSpacing: 0.4
        color: Theme.faint
        Layout.leftMargin: 8
        Layout.bottomMargin: 4
    }

    component NavItem: AbstractButton {
        id: nav
        property string iconName: ""
        property int count: -1
        property string badge: ""
        property bool active: false
        Layout.fillWidth: true
        implicitHeight: 42
        hoverEnabled: true
        opacity: enabled ? 1 : 0.6
        background: Rectangle {
            radius: 11
            color: nav.active ? Theme.card2 : nav.hovered ? Theme.hover : "transparent"
            border.width: nav.active ? 1 : 0
            border.color: Theme.line
        }
        contentItem: RowLayout {
            spacing: 11
            anchors.leftMargin: 8
            anchors.rightMargin: 10
            anchors.fill: parent
            Rectangle {
                width: 28; height: 28; radius: 8
                color: nav.active ? Theme.accentSoft : Theme.tile
                Icon { anchors.centerIn: parent; name: nav.iconName; size: 16; color: nav.active ? Theme.accent : Theme.dim }
            }
            Text {
                Layout.fillWidth: true
                text: nav.text
                elide: Text.ElideRight
                font.family: Theme.font; font.pixelSize: 14
                font.weight: nav.active ? Font.DemiBold : Font.Normal
                color: Theme.text
            }
            Text {
                visible: nav.count >= 0
                text: nav.count
                font.family: Theme.mono; font.pixelSize: 12; color: Theme.faint
            }
            Rectangle {
                visible: nav.badge !== ""
                implicitWidth: badgeText.implicitWidth + 14; height: 20; radius: 10
                color: Theme.tile
                Text { id: badgeText; anchors.centerIn: parent; text: nav.badge; font.family: Theme.font; font.pixelSize: 11; color: Theme.dim }
            }
        }
    }


    component FootLink: AbstractButton {
        id: link
        implicitHeight: 26
        implicitWidth: linkText.implicitWidth
        hoverEnabled: true
        background: Item {}
        contentItem: Text {
            id: linkText
            text: link.text
            verticalAlignment: Text.AlignVCenter
            font.family: Theme.font; font.pixelSize: 11
            font.underline: link.hovered
            color: link.hovered ? Theme.accent : Theme.faint
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
    }
}
