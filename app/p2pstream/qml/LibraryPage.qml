import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects

Item {
    id: page
    signal openTorrentFile()
    signal openStorage()
    signal openUpdates()
    property string filter: "all"

    function errorText(code) {
        switch (code) {
        case "empty": return qsTr("Paste a magnet link first.")
        case "not_magnet": return qsTr("This isn’t a magnet link — it must start with magnet:?")
        case "bad_magnet": return qsTr("This magnet link is broken. Check that it was copied in full.")
        case "not_found": return qsTr("That .torrent file can’t be found.")
        case "bad_torrent": return qsTr("That file isn’t a valid .torrent.")
        }
        return code
    }

    function stateText(l) {
        switch (l.state) {
        case "metadata": return qsTr("Getting video info…")
        case "checking": return qsTr("Checking files…")
        case "downloading": return qsTr("Downloading %1%").arg(Math.floor(l.progress * 100))
        case "seeding":
            if (page.uploadOff) return l.watched ? qsTr("Watched · Not sharing") : qsTr("Ready · Not sharing")
            return l.watched ? qsTr("Watched · Sharing") : qsTr("Ready · Sharing with peers")
        case "paused": return l.progress >= 1 ? qsTr("Sharing paused") : qsTr("Download paused")
        case "error": return qsTr("Problem: %1").arg(l.error)
        case "full": return qsTr("Paused · Storage limit reached")
        case "moving": return qsTr("Moving to the new folder…")
        }
        return ""
    }
    function stateIcon(l) {
        return l.state === "seeding" ? (l.watched || page.uploadOff ? "done" : "up")
             : l.state === "paused" ? "pause" : l.state === "error" || l.state === "full" ? "alert"
             : l.state === "moving" ? "folder" : "down"
    }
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
    readonly property var shown: backend.lessons.filter(l => inFilter(l, filter))
    // One card per video, kept across the backend's updates (see KeptModel.qml)
    KeptModel { id: cardIds }
    onShownChanged: cardIds.sync(shown, "id")
    Component.onCompleted: cardIds.sync(shown, "id")
    readonly property var hero: {
        for (const l of backend.lessons) if (l.last_opened > 0) return l
        return null
    }

    function submit() {
        const err = backend.openSource(magnetField.text)
        if (err) {
            magnetError.text = errorText(err)
        } else {
            magnetField.text = ""
            magnetError.text = ""
        }
    }

    Rectangle { anchors.fill: parent; color: Theme.bg }

    // ---------------------------------------------------------------- sidebar
    Rectangle {
        id: sidebar
        width: 248
        anchors { top: parent.top; bottom: parent.bottom; left: parent.left }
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
            NavItem { iconName: "library"; text: qsTr("All videos"); count: page.count("all"); active: page.filter === "all"; onClicked: page.filter = "all" }
            NavItem { iconName: "down"; text: qsTr("Downloading"); count: page.count("downloading"); active: page.filter === "downloading"; onClicked: page.filter = "downloading" }
            NavItem { iconName: "share"; text: qsTr("Sharing"); count: page.count("sharing"); active: page.filter === "sharing"; onClicked: page.filter = "sharing" }
            NavItem { iconName: "done"; text: qsTr("Watched"); count: page.count("watched"); active: page.filter === "watched"; onClicked: page.filter = "watched" }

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

            // Online card (click: speed limits)
            Rectangle {
                id: onlineCard
                objectName: "onlineCard"
                function openLimits() { limitMenu.popup(onlineCard, 0, -limitMenu.implicitHeight - 8) }
                Layout.fillWidth: true
                implicitHeight: onlineCol.implicitHeight + 28
                radius: 14
                color: onlineHover.hovered ? Theme.card2 : Theme.card
                border.color: onlineHover.hovered ? Theme.accent : Theme.line
                HoverHandler { id: onlineHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: onlineCard.openLimits() }
                ToolTip.visible: onlineHover.hovered
                ToolTip.delay: 600
                ToolTip.text: qsTr("Speed limits")
                Icon {
                    anchors { right: parent.right; top: parent.top; margins: 12 }
                    name: "speed"; size: 15
                    color: (backend.totals.downLimit || backend.totals.upLimit) ? Theme.accent : Theme.faint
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
                        y: -implicitHeight - 6
                        Repeater {
                            model: backend.languages
                            StyledMenuItem {
                                text: modelData.name
                                checkable: true
                                checked: modelData.code === backend.lang
                                font.family: Theme.font
                                onTriggered: backend.lang = modelData.code
                            }
                        }
                    }
                }
            }

            // This version (click: Updates and what's new)
            AbstractButton {
                id: versionBtn
                objectName: "versionButton"
                Layout.fillWidth: true
                Layout.topMargin: 2
                implicitHeight: 26
                hoverEnabled: true
                onClicked: page.openUpdates()
                Accessible.name: qsTr("Updates")
                background: Item {}
                contentItem: Text {
                    text: qsTr("Version %1").arg(backend.version) + "  ·  " + qsTr("Updates")
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    font.family: Theme.font; font.pixelSize: 11
                    font.underline: versionBtn.hovered
                    color: versionBtn.hovered ? Theme.accent : Theme.faint
                }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
            }
        }
    }

    // ---------------------------------------------------------------- main
    Flickable {
        id: flick
        anchors { top: parent.top; bottom: parent.bottom; left: sidebar.right; right: parent.right }
        contentWidth: width
        contentHeight: mainCol.implicitHeight + 64
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}

        ColumnLayout {
            id: mainCol
            x: 32
            y: 28
            width: flick.width - 64
            spacing: 24

            // Command bar: paste a magnet or open a .torrent
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Rectangle {
                        Layout.fillWidth: true
                        height: 52
                        radius: 14
                        color: Theme.card
                        border.width: magnetField.activeFocus ? 2 : 1
                        border.color: magnetError.text ? Theme.err : magnetField.activeFocus ? Theme.accent : Theme.line
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 16
                            anchors.rightMargin: 6
                            spacing: 10
                            Icon { name: "link"; size: 18; color: Theme.dim }
                            TextField {
                                id: magnetField
                                Layout.fillWidth: true
                                placeholderText: qsTr("Paste a magnet link, or drop a .torrent file…")
                                placeholderTextColor: Theme.faint
                                color: Theme.text
                                font.family: Theme.font
                                font.pixelSize: 14
                                background: Item {}
                                selectByMouse: true
                                Accessible.name: qsTr("Magnet link")
                                onAccepted: page.submit()
                                onTextChanged: magnetError.text = ""
                            }
                            Text {
                                visible: !magnetField.text
                                text: Qt.platform.os === "osx" ? "⌘V" : "Ctrl+V"
                                font.family: Theme.mono; font.pixelSize: 11; color: Theme.faint
                            }
                            AppButton {
                                kind: "primary"
                                compact: true
                                iconName: "arrow"
                                text: qsTr("Open")
                                onClicked: {
                                    if (!magnetField.text) magnetField.text = backend.clipboardText().trim()
                                    page.submit()
                                }
                            }
                        }
                    }
                    AppButton {
                        kind: "soft"
                        implicitHeight: 52
                        iconName: "file"
                        text: qsTr("Open .torrent")
                        onClicked: page.openTorrentFile()
                    }
                }
                Text {
                    id: magnetError
                    visible: text.length > 0
                    color: Theme.err
                    font.family: Theme.font
                    font.pixelSize: 13
                    Layout.leftMargin: 4
                }
            }

            // Continue watching / first-run hero
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 248
                radius: 20
                color: Theme.card
                border.color: Theme.line
                visible: page.hero !== null
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 28
                    Thumb {
                        Layout.preferredWidth: 384
                        Layout.fillHeight: true
                        tone: 0
                        lesson: page.hero
                        big: true
                        onClicked: backend.play(page.hero.id)
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Text { text: qsTr("Continue watching"); font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.accent }
                        Text {
                            Layout.fillWidth: true
                            text: page.hero ? page.hero.name : ""
                            font.family: Theme.font; font.pixelSize: 24; font.weight: Font.Bold; color: Theme.text
                            elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.Wrap
                        }
                        StatusChip { lesson: page.hero; Layout.topMargin: 2 }
                        Text {
                            Layout.fillWidth: true
                            visible: page.hero !== null && page.hero.size > 0
                            text: !page.hero ? "" : [
                                qsTr("%1 of %2").arg(Theme.bytes(page.hero.done)).arg(Theme.bytes(page.hero.size)) + " (" + Math.floor(page.hero.progress * 100) + "%)",
                                page.hero.episodes > 1 ? qsTr("Episode %1 of %2").arg(page.hero.episodeNo).arg(page.hero.episodes)
                                                       : qsTr("%n file(s)", "", page.hero.files),
                                qsTr("%n peer(s)", "", page.hero.peers),
                                page.hero.uploaded > 0 ? qsTr("shared %1").arg(Theme.bytes(page.hero.uploaded)) : ""
                            ].filter(x => x).join("  ·  ")
                            font.family: Theme.font; font.pixelSize: 13; color: Theme.dim
                            font.features: { "tnum": 1 }
                            elide: Text.ElideRight
                        }
                        RowLayout {
                            Layout.topMargin: 12
                            spacing: 10
                            AppButton { kind: "primary"; iconName: "play"; text: qsTr("Resume"); onClicked: backend.play(page.hero.id) }
                            AppButton {
                                kind: "soft"; iconName: "info"; text: qsTr("Details and files")
                                onClicked: details.show(page.hero.id)
                            }
                            AppButton {
                                kind: "soft"; iconName: "folder"; text: qsTr("Open folder")
                                onClicked: backend.openFolder(page.hero.id)
                            }
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 230
                radius: 20
                color: Theme.card
                border.color: Theme.line
                visible: backend.lessons.length === 0
                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 12
                    Image {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 64; Layout.preferredHeight: 64
                        source: "logo.svg"
                        sourceSize: Qt.size(128, 128)
                        smooth: true
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: qsTr("Open your first video")
                        font.family: Theme.font; font.pixelSize: 20; font.weight: Font.Bold; color: Theme.text
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.maximumWidth: 520
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        text: qsTr("Paste a magnet link or drop a .torrent file here. The video starts playing while it downloads, and you share it with others at the same time.")
                        font.family: Theme.font; font.pixelSize: 14; color: Theme.dim
                        lineHeight: 1.3
                    }
                }
            }

            // Lessons
            RowLayout {
                Layout.fillWidth: true
                visible: backend.lessons.length > 0
                Text {
                    text: qsTr("Videos on this computer")
                    font.family: Theme.font; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.text
                }
                Text {
                    text: page.shown.length
                    font.family: Theme.mono; font.pixelSize: 13; color: Theme.faint
                    Layout.leftMargin: 6
                }
                Item { Layout.fillWidth: true }
            }

            Text {
                visible: backend.lessons.length > 0 && page.shown.length === 0
                text: qsTr("Nothing here yet.")
                font.family: Theme.font; font.pixelSize: 14; color: Theme.dim
            }

            Flow {
                id: grid
                Layout.fillWidth: true
                spacing: 16
                // cards between 200 and 260 px wide; a wide window gets more columns, not bigger cards
                readonly property int cols: Math.max(1, Math.floor((width + spacing) / (200 + spacing)))
                readonly property real cardW: Math.min(260, (width - spacing * (cols - 1)) / cols)
                Repeater {
                    model: cardIds
                    LessonCard {
                        required property int index
                        readonly property var info: page.shown[index] || null
                        visible: info !== null
                        width: grid.cardW
                        onDetailsRequested: details.show(info.id)
                        lesson: info || ({})
                        tone: index % 4
                        statusText: info ? page.stateText(info) : ""
                        statusIcon: info ? page.stateIcon(info) : ""
                    }
                }
            }
        }
    }

    LessonDetails {
        id: details
        objectName: "details"
        stateText: page.stateText
        stateIcon: page.stateIcon
    }

    // Speed limits (bytes/s, 0 = none, upload -1 = don't upload), opened from the Online card
    readonly property var limitSteps: [0, 512 * 1024, 1048576, 2 * 1048576, 5 * 1048576, 10 * 1048576, 20 * 1048576]
    readonly property bool uploadOff: (backend.totals.upLimit || 0) < 0
    function limitName(v) { return v > 0 ? Theme.rate(v) : v < 0 ? qsTr("Don’t upload (0 B/s)") : qsTr("No limit") }
    StyledMenu {
        id: limitMenu
        width: 260
        LimitHeader { text: qsTr("Download limit") }
        Repeater {
            model: page.limitSteps
            StyledMenuItem {
                implicitHeight: 32
                text: page.limitName(modelData); checkable: true
                checked: (backend.totals.downLimit || 0) === modelData
                onTriggered: backend.setRateLimits(modelData, backend.totals.upLimit || 0)
            }
        }
        MenuSeparator { contentItem: Rectangle { implicitHeight: 1; color: Theme.line } }
        LimitHeader { text: qsTr("Upload limit") }
        Repeater {
            model: page.limitSteps.concat([-1])
            StyledMenuItem {
                implicitHeight: 32
                text: page.limitName(modelData); checkable: true
                checked: (backend.totals.upLimit || 0) === modelData
                onTriggered: backend.setRateLimits(backend.totals.downLimit || 0, modelData)
            }
        }
        Text {
            width: 248
            leftPadding: 10; rightPadding: 10; topPadding: 6; bottomPadding: 8
            wrapMode: Text.Wrap
            text: qsTr("Speed limits don’t apply to computers on the same local network. “Don’t upload” stops sharing with everyone.")
            font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
        }
    }

    component LimitHeader: Text {
        leftPadding: 10; topPadding: 8; bottomPadding: 4
        font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.4
        color: Theme.faint
    }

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

    component StatusChip: Rectangle {
        id: chip
        property var lesson: null
        readonly property color ink: !lesson ? Theme.dim : good ? Theme.greenInk : lesson.state === "paused" ? Theme.amber : Theme.link
        implicitWidth: chipRow.implicitWidth + 20
        implicitHeight: 28
        radius: 14
        readonly property bool good: lesson && lesson.state === "seeding"
        color: !lesson ? "transparent" : good ? Theme.greenSoft : lesson.state === "paused" ? Theme.amberSoft : Theme.accentSoft
        Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: 6
            Icon {
                name: chip.lesson ? page.stateIcon(chip.lesson) : ""
                size: 14
                color: chip.ink
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: lesson ? page.stateText(lesson) + (lesson.state === "downloading" ? " · " + qsTr("Watch now, no waiting") : "") : ""
                font.family: Theme.font; font.pixelSize: 12; font.weight: Font.Medium
                color: chip.ink
            }
        }
    }
}
