import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Window
import P2PStream.Video

Item {
    id: player
    objectName: "player"
    property var appWindow

    // Dev aid for screenshots (P2PSTREAM_DEV_SHOW): open one menu or the info panel.
    function devShow(what) {
        controlsShown = true
        if (what === "subs") subMenu.popup(subBtn, 0, -subMenu.implicitHeight - 8)
        else if (what === "audio") audioMenu.popup(audioBtn, 0, -audioMenu.implicitHeight - 8)
        else if (what === "speed") speedMenu.popup(speedBtn, 0, -speedMenu.implicitHeight - 8)
        else if (what === "more") moreMenu.popup(moreBtn, 0, -moreMenu.implicitHeight - 8)
        else if (what === "picture") openPicture()
        else if (what === "info") drawer = true
    }
    readonly property bool full: appWindow && appWindow.visibility === Window.FullScreen
    property bool drawer: false
    property bool controlsShown: true
    readonly property var cur: backend.current
    readonly property bool ready: backend.phase === "ready"

    function saveAndStop() {
        if (video.position > 3) backend.captureThumb(video, true)
        backend.savePosition(video.position, video.duration)
        video.paused = true
    }
    function leave() {
        if (full) appWindow.showNormal()
        // the card shows where you stopped (a dark frame is skipped and the old one kept)
        if (video.position > 3) backend.captureThumb(video, true)
        backend.leavePlayer(video.position, video.duration)
    }
    // First thumbnail: a frame a little way in (past the black or title frames at the start).
    readonly property real thumbAt: video.duration > 0 ? Math.max(4, Math.min(60, video.duration * 0.1)) : 1e9
    property bool thumbTaken: false
    Connections {
        target: video
        function onPositionChanged() {
            if (!player.thumbTaken && !video.paused && video.position >= player.thumbAt) {
                player.thumbTaken = true
                backend.captureThumb(video, false)
            }
        }
    }
    function toggleFull() {
        if (full) appWindow.showNormal(); else appWindow.showFullScreen()
    }
    function poke() {
        controlsShown = true
        hideTimer.restart()
    }
    function tracks(kind) { return video.tracks.filter(t => t.type === kind) }
    function trackName(t) {
        let s = t.title || ""
        if (t.lang) s = s ? s + " (" + t.lang + ")" : t.lang
        return s || qsTr("Track %1").arg(t.id)
    }
    function selectedTrack(kind) {
        for (const t of video.tracks) if (t.type === kind && t.selected) return t
        return null
    }

    Rectangle { anchors.fill: parent; color: Theme.bg }

    // ------------------------------------------------------------------ top bar
    Rectangle {
        id: topBar
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: player.full ? 0 : 56
        visible: !player.full
        color: Theme.side
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Theme.line }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 16
            spacing: 14
            AppButton { kind: "ghost"; compact: true; iconName: "back"; text: qsTr("My videos"); onClicked: player.leave() }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                    Layout.fillWidth: true
                    text: player.cur.name || ""
                    font.family: Theme.font; font.pixelSize: 15; font.weight: Font.DemiBold; color: Theme.text
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: player.cur.video && player.cur.video !== player.cur.name ? player.cur.video : ""
                    font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                    elide: Text.ElideMiddle
                }
            }
            // status pill -> opens the download drawer
            AbstractButton {
                id: pill
                hoverEnabled: true
                implicitHeight: 36
                leftPadding: 12; rightPadding: 14
                implicitWidth: leftPadding + pillRow.implicitWidth + rightPadding
                Accessible.name: qsTr("Download details")
                onClicked: player.drawer = !player.drawer
                readonly property bool done: (player.cur.progress || 0) >= 1
                readonly property color dot: done ? Theme.green : player.cur.state === "paused" ? Theme.amberDot : Theme.accent
                background: Rectangle {
                    radius: height / 2
                    color: player.drawer ? Theme.accentSoft : pill.hovered ? Theme.hover : Theme.card
                    border.width: 1
                    border.color: player.drawer ? Qt.alpha(Theme.accent, 0.45) : Theme.line
                    Behavior on color { ColorAnimation { duration: 120 } }
                }
                contentItem: RowLayout {
                    id: pillRow
                    spacing: 0
                    // status dot with a soft halo
                    Rectangle {
                        Layout.alignment: Qt.AlignVCenter
                        width: 16; height: 16; radius: 8
                        color: Qt.alpha(pill.dot, 0.20)
                        Rectangle { anchors.centerIn: parent; width: 8; height: 8; radius: 4; color: pill.dot }
                    }
                    Text {
                        Layout.leftMargin: 8
                        Layout.alignment: Qt.AlignVCenter
                        text: pill.done ? ((backend.totals.upLimit || 0) < 0 ? qsTr("Downloaded · Not sharing") : qsTr("Downloaded · Sharing")) : qsTr("Downloaded %1%").arg(Math.floor((player.cur.progress || 0) * 100))
                        font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Medium; color: Theme.text
                        font.features: { "tnum": 1 }
                    }
                    Rectangle {
                        Layout.leftMargin: 12; Layout.rightMargin: 12
                        Layout.alignment: Qt.AlignVCenter
                        width: 1; height: 14; color: Theme.line
                    }
                    Icon {
                        Layout.alignment: Qt.AlignVCenter
                        name: pill.done ? "up" : "down"; size: 14; stroke: 2; color: Theme.dim
                    }
                    Text {
                        Layout.leftMargin: 4
                        Layout.alignment: Qt.AlignVCenter
                        Layout.minimumWidth: rateMetrics.advanceWidth   // keeps the pill from jumping as speeds change
                        text: Theme.rate(pill.done ? (player.cur.up || 0) : (player.cur.down || 0))
                        font.family: Theme.font; font.pixelSize: 12; font.weight: Font.Medium; color: Theme.dim
                        font.features: { "tnum": 1 }
                        TextMetrics { id: rateMetrics; font.family: Theme.font; font.pixelSize: 12; font.weight: Font.Medium; text: "888.8 KB/s" }
                    }
                    Icon {
                        Layout.leftMargin: 12
                        Layout.alignment: Qt.AlignVCenter
                        name: "users"; size: 14; stroke: 2; color: Theme.dim
                    }
                    Text {
                        Layout.leftMargin: 4
                        Layout.alignment: Qt.AlignVCenter
                        text: player.cur.peers || 0
                        font.family: Theme.font; font.pixelSize: 12; font.weight: Font.Medium; color: Theme.dim
                        font.features: { "tnum": 1 }
                    }
                }
                ToolTip.visible: hovered
                ToolTip.delay: 500
                ToolTip.text: qsTr("%n peer(s)", "", player.cur.peers || 0)
            }
        }
    }

    // ------------------------------------------------------------------ stage
    Rectangle {
        id: stage
        anchors {
            left: parent.left; top: topBar.bottom
            right: drawerPane.visible ? drawerPane.left : parent.right
            bottom: player.full ? parent.bottom : controls.top
        }
        color: "#050608"
        clip: true

        MpvVideo {
            id: video
            anchors.fill: parent
            source: backend.streamUrl
            upscale: backend.upscale
            smoothMotion: backend.smoothMotion
            onFileLoaded: {
                for (const s of backend.subtitleFiles()) video.addSubtitle(s)
                if (backend.resumeAt > 5) video.seekTo(backend.resumeAt)
            }
            onErrorOccurred: (msg) => errorText.text = msg
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: player.full && !player.controlsShown ? Qt.BlankCursor : Qt.ArrowCursor
            onPositionChanged: player.poke()
            onClicked: { player.poke(); if (player.ready) video.togglePause() }
            onDoubleClicked: player.toggleFull()
        }

        // Waiting for metadata / the first pieces
        Column {
            anchors.centerIn: parent
            spacing: 16
            visible: !player.ready
            BusyIndicator {
                anchors.horizontalCenter: parent.horizontalCenter
                running: parent.visible && backend.phase !== "error"
                palette.dark: "#8B93FF"
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: backend.phase === "metadata" ? qsTr("Looking for peers who have this video…")
                    : backend.phase === "error" ? qsTr("This video can’t be played.")
                    : qsTr("Getting the start of the video…")
                font.family: Theme.font; font.pixelSize: 17; font.weight: Font.DemiBold; color: "#ECEEF2"
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(460, stage.width - 48)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: backend.phase === "metadata"
                      ? qsTr("Make sure at least one computer that has it is online.")
                      : qsTr("Playback starts in a moment. The rest keeps downloading while you watch.")
                font.family: Theme.font; font.pixelSize: 13; color: "#9AA3B2"
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("%n peer(s)", "", player.cur.peers || 0) + " · ↓ " + Theme.rate(player.cur.down || 0)
                font.family: Theme.mono; font.pixelSize: 12; color: "#8A93A3"
            }
        }

        // Seeking into a part that isn't downloaded yet
        Rectangle {
            anchors.centerIn: parent
            visible: player.ready && video.buffering
            implicitWidth: bufRow.implicitWidth + 32
            height: 44; radius: 22
            color: Qt.rgba(0.07, 0.08, 0.1, 0.85)
            Row {
                id: bufRow
                anchors.centerIn: parent
                spacing: 10
                BusyIndicator { width: 22; height: 22; running: parent.parent.visible; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Loading this part first…")
                    font.family: Theme.font; font.pixelSize: 14; color: "white"
                }
            }
        }

        // Big play button while paused
        Rectangle {
            anchors.centerIn: parent
            visible: player.ready && video.paused && !video.buffering
            width: 84; height: 84; radius: 42
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.primaryTop }
                GradientStop { position: 1; color: Theme.primaryBottom }
            }
            layer.enabled: true
            layer.effect: MultiEffect { shadowEnabled: true; shadowColor: Theme.glow; shadowBlur: 1; autoPaddingEnabled: true }
            Icon { anchors.centerIn: parent; anchors.horizontalCenterOffset: 3; name: "play"; filled: true; size: 34; color: "white" }
        }

        Text {
            id: errorText
            visible: text !== ""
            anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter; bottomMargin: 20 }
            color: "#FFB4A8"
            font.family: Theme.font; font.pixelSize: 13
        }

        // Title over the video in fullscreen
        Rectangle {
            visible: player.full && player.controlsShown
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: 72
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 0.6) }
                GradientStop { position: 1; color: "transparent" }
            }
            Text {
                anchors { left: parent.left; top: parent.top; margins: 22 }
                text: player.cur.name || ""
                font.family: Theme.font; font.pixelSize: 16; font.weight: Font.DemiBold; color: "white"
            }
        }
    }

    // ------------------------------------------------------------------ controls
    Rectangle {
        id: controls
        anchors {
            left: parent.left
            right: drawerPane.visible ? drawerPane.left : parent.right
            bottom: parent.bottom
            margins: player.full ? 24 : 0
        }
        height: 104
        radius: player.full ? 18 : 0
        color: player.full ? Qt.rgba(0.07, 0.08, 0.1, 0.82) : Theme.bar
        visible: !player.full || player.controlsShown
        readonly property color ink: player.full ? "white" : Theme.text
        readonly property color dimInk: player.full ? "#C9CED8" : Theme.dim
        Rectangle { visible: !player.full; anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Theme.line }
        HoverHandler { onHoveredChanged: if (hovered) player.poke() }

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: 20
            anchors.rightMargin: 20
            anchors.topMargin: 10
            anchors.bottomMargin: 12
            spacing: 6

            SeekBar {
                Layout.fillWidth: true
                position: video.position
                duration: video.duration
                segments: backend.segments
                onVideo: player.full
                enabled: player.ready
                onSeek: (s) => video.seekTo(s)
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 4
                // play / pause
                AbstractButton {
                    id: playBtn
                    implicitWidth: 48; implicitHeight: 48
                    enabled: player.ready
                    hoverEnabled: true
                    Accessible.name: video.paused ? qsTr("Play") : qsTr("Pause")
                    onClicked: video.togglePause()
                    background: Rectangle {
                        radius: 24
                        gradient: Gradient {
                            GradientStop { position: 0; color: Theme.primaryTop }
                            GradientStop { position: 1; color: Theme.primaryBottom }
                        }
                        layer.enabled: true
                        layer.effect: MultiEffect { shadowEnabled: true; shadowColor: Theme.glow; shadowBlur: 0.7; shadowVerticalOffset: 3; autoPaddingEnabled: true }
                    }
                    contentItem: Item {
                        Icon {
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: video.paused ? 2 : 0
                            name: video.paused ? "play" : "pauseFill"; filled: true; size: 20; color: "white"
                        }
                    }
                    ToolTip.visible: hovered; ToolTip.text: (video.paused ? qsTr("Play") : qsTr("Pause")) + "  (Space)"
                }
                CtrlButton { iconName: "replay"; label: "10"; tip: qsTr("Back 10 seconds") + "  (←)"; onClicked: video.seekBy(-10) }
                CtrlButton { iconName: "forward"; label: "10"; tip: qsTr("Forward 10 seconds") + "  (→)"; onClicked: video.seekBy(10) }

                CtrlButton {
                    iconName: video.muted || video.volume === 0 ? "mute" : video.volume < 50 ? "volumeLow" : "volume"
                    tip: (video.muted ? qsTr("Unmute") : qsTr("Mute")) + "  (M)"
                    Layout.leftMargin: 6
                    onClicked: video.muted = !video.muted
                }
                Slider {
                    id: vol
                    Layout.preferredWidth: 110
                    from: 0; to: 200; stepSize: 5
                    value: video.volume
                    onMoved: { video.volume = value; if (video.muted) video.muted = false }
                    Accessible.name: qsTr("Volume")
                    background: Rectangle {
                        x: vol.leftPadding; y: vol.topPadding + vol.availableHeight / 2 - height / 2
                        width: vol.availableWidth; height: 4; radius: 2
                        color: player.full ? Qt.rgba(1, 1, 1, 0.25) : Theme.track
                        Rectangle { width: vol.visualPosition * parent.width; height: parent.height; radius: 2; color: vol.value > 100 ? Theme.amberDot : Theme.accent }
                        Rectangle { x: parent.width / 2 - 1; y: -3; width: 2; height: 10; radius: 1; color: controls.dimInk; opacity: 0.5 }
                    }
                    handle: Rectangle {
                        x: vol.leftPadding + vol.visualPosition * (vol.availableWidth - width)
                        y: vol.topPadding + vol.availableHeight / 2 - height / 2
                        width: 14; height: 14; radius: 7; color: "white"
                        border.color: vol.value > 100 ? Theme.amberDot : Theme.accent; border.width: 3
                    }
                    ToolTip.visible: hovered || pressed
                    ToolTip.text: Math.round(value) + "%" + (value > 100 ? "  " + qsTr("(boost)") : "")
                }

                Text {
                    Layout.leftMargin: 12
                    text: Theme.time(video.position) + " / " + Theme.time(video.duration)
                    font.family: Theme.mono; font.pixelSize: 13; color: controls.dimInk
                }
                Item { Layout.fillWidth: true }

                CtrlButton {
                    id: speedBtn
                    label: video.speed === 1 ? "1×" : video.speed + "×"
                    wide: true
                    tip: qsTr("Playback speed") + "  ([ ])"
                    onClicked: speedMenu.popup(speedBtn, 0, -speedMenu.implicitHeight - 8)
                }
                CtrlButton {
                    id: picBtn
                    iconName: "sparkle"
                    on: backend.upscale !== "standard" || backend.smoothMotion
                    tip: qsTr("Picture quality") + "  (U)"
                    onClicked: player.openPicture()
                }
                CtrlButton {
                    id: subBtn
                    iconName: "cc"
                    on: player.selectedTrack("sub") !== null
                    tip: qsTr("Subtitles") + "  (S)"
                    onClicked: subMenu.popup(subBtn, 0, -subMenu.implicitHeight - 8)
                }
                CtrlButton {
                    id: audioBtn
                    iconName: "audio"
                    tip: qsTr("Audio")
                    onClicked: audioMenu.popup(audioBtn, 0, -audioMenu.implicitHeight - 8)
                }
                CtrlButton {
                    id: moreBtn
                    iconName: "more"
                    tip: qsTr("More")
                    onClicked: moreMenu.popup(moreBtn, 0, -moreMenu.implicitHeight - 8)
                }
                CtrlButton {
                    iconName: player.full ? "exitFull" : "full"
                    tip: (player.full ? qsTr("Exit fullscreen") : qsTr("Fullscreen")) + "  (F)"
                    onClicked: player.toggleFull()
                }
            }
        }
    }

    // ------------------------------------------------------------------ drawer
    Rectangle {
        id: drawerPane
        visible: player.drawer && !player.full
        width: 340
        anchors { top: topBar.bottom; bottom: parent.bottom; right: parent.right }
        color: Theme.side
        Rectangle { anchors { top: parent.top; bottom: parent.bottom; left: parent.left } width: 1; color: Theme.line }

        Flickable {
            anchors.fill: parent
            anchors.margins: 20
            contentHeight: dcol.implicitHeight
            clip: true
            ColumnLayout {
                id: dcol
                width: parent.width
                spacing: 16
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: qsTr("Download"); font.family: Theme.font; font.pixelSize: 16; font.weight: Font.Bold; color: Theme.text; Layout.fillWidth: true }
                    AppButton { kind: "ghost"; compact: true; iconName: "close"; implicitWidth: 32; Accessible.name: qsTr("Close"); onClicked: player.drawer = false }
                }
                Text {
                    text: Math.floor((player.cur.progress || 0) * 100) + "%"
                    font.family: Theme.font; font.pixelSize: 34; font.weight: Font.Bold; color: Theme.text
                }
                Text {
                    text: Theme.bytes(player.cur.done || 0) + " / " + Theme.bytes(player.cur.size || 0)
                    font.family: Theme.mono; font.pixelSize: 12; color: Theme.dim
                    Layout.topMargin: -12
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 10
                    rowSpacing: 10
                    Stat { label: qsTr("↓ Download speed"); value: Theme.rate(player.cur.down || 0) }
                    Stat { label: qsTr("↑ Sending to others"); value: Theme.rate(player.cur.up || 0) }
                    Stat { label: qsTr("Peers connected"); value: (player.cur.peers || 0) + "" }
                    Stat { label: qsTr("Shared in total"); value: Theme.bytes(player.cur.uploaded || 0) }
                }
                Text { text: qsTr("File pieces"); font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.text }
                Grid {
                    Layout.fillWidth: true
                    columns: 25
                    spacing: 2
                    Repeater {
                        model: backend.cells.length ? backend.cells : 100
                        Rectangle {
                            width: (dcol.width - 48) / 25; height: 10; radius: 2
                            readonly property int v: backend.cells.length ? modelData : 0
                            color: v === 2 ? Theme.have : v === 3 ? Theme.amberDot : v === 1 ? Qt.tint(Theme.track, Qt.rgba(0.5, 0.55, 0.65, 0.35)) : Theme.track
                        }
                    }
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 14
                    Legend { swatch: Theme.have; text: qsTr("Downloaded") }
                    Legend { swatch: Theme.amberDot; text: qsTr("Rushing") }
                    Legend { swatch: Theme.track; text: qsTr("Not yet") }
                }
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: keepCol.implicitHeight + 24
                    radius: 12
                    color: Theme.bg
                    ColumnLayout {
                        id: keepCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                        spacing: 4
                        Text { text: qsTr("Keeps sharing after you finish"); font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text }
                        Text {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: qsTr("While %1 is open (or in the tray), others can get this video from you. You can pause sharing from the video’s menu.").arg(appName)
                            font.family: Theme.font; font.pixelSize: 12; color: Theme.dim; lineHeight: 1.3
                        }
                    }
                }
                AppButton { kind: "soft"; compact: true; iconName: "folder"; text: qsTr("Open folder"); onClicked: backend.openFolder(backend.lessonId) }
            }
        }
    }

    // ------------------------------------------------------------------ menus
    StyledMenu {
        id: speedMenu
        Repeater {
            model: [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]
            StyledMenuItem {
                text: modelData === 1 ? qsTr("Normal") : modelData + "×"
                checkable: true
                checked: Math.abs(video.speed - modelData) < 0.01
                onTriggered: video.speed = modelData
            }
        }
    }

    // Picture quality: upscaler + smooth motion
    property var picInfo: ({})
    function openPicture() {
        picInfo = video.pictureInfo()
        picMenu.popup(picBtn, 0, -picMenu.implicitHeight - 8)
    }
    function upscaleName(m) {
        switch (m) {
        case "standard": return qsTr("Standard")
        case "sharp": return qsTr("Sharp (high-quality scaler)")
        case "fsr": return qsTr("AMD FSR — crisp, light on the GPU")
        case "nis": return qsTr("NVIDIA Image Scaling")
        case "ai": return qsTr("AI super resolution — best for slides and text")
        }
        return m
    }
    StyledMenu {
        id: picMenu
        width: 360
        MenuHeader { text: qsTr("Upscaling") }
        Repeater {
            model: ["standard", "sharp", "fsr", "nis", "ai"]
            StyledMenuItem {
                readonly property bool installed: backend.upscalers.indexOf(modelData) >= 0
                text: player.upscaleName(modelData)
                checkable: true
                checked: backend.upscale === modelData
                enabled: installed
                hint: installed ? "" : qsTr("not installed")
                onTriggered: backend.upscale = modelData
            }
        }
        MenuSeparator { contentItem: Rectangle { implicitHeight: 1; color: Theme.line } }
        MenuHeader { text: qsTr("Motion") }
        StyledMenuItem {
            text: qsTr("Smooth motion")
            hint: player.picInfo.hz ? Math.round(player.picInfo.hz) + " Hz" : ""
            checkable: true
            checked: backend.smoothMotion
            onTriggered: backend.smoothMotion = !backend.smoothMotion
        }
        Text {
            width: 340
            leftPadding: 10; rightPadding: 10; topPadding: 6; bottomPadding: 8
            wrapMode: Text.Wrap
            font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
            lineHeight: 1.25
            text: (player.picInfo.videoH ? qsTr("Video %1p shown at %2p.").arg(player.picInfo.videoH).arg(Math.round(stage.height * Screen.devicePixelRatio)) + " " : "")
                  + qsTr("Smooth motion matches the video to your screen’s refresh rate and blends frames, so pans and scrolling look even. It does not invent new frames.")
        }
    }

    StyledMenu {
        id: subMenu
        width: 280
        StyledMenuItem {
            text: qsTr("Off")
            checkable: true
            checked: player.selectedTrack("sub") === null
            onTriggered: video.setTrack("sub", false)
        }
        Repeater {
            model: player.tracks("sub")
            StyledMenuItem {
                text: player.trackName(modelData)
                checkable: true
                checked: modelData.selected
                onTriggered: video.setTrack("sub", modelData.id)
            }
        }
        MenuSeparator { contentItem: Rectangle { implicitHeight: 1; color: Theme.line } }
        StyledMenuItem { iconName: "plus"; text: qsTr("Add subtitle file…"); onTriggered: subDialog.open() }
        StyledMenuItem { iconName: "plus"; text: qsTr("Bigger text"); hint: "×" + subScale.toFixed(1); onTriggered: { subScale = Math.min(2.5, subScale + 0.1); video.setSubScale(subScale) } }
        StyledMenuItem { iconName: "close"; text: qsTr("Smaller text"); onTriggered: { subScale = Math.max(0.5, subScale - 0.1); video.setSubScale(subScale) } }
        StyledMenuItem { iconName: "replay"; text: qsTr("Show earlier"); hint: (video.subDelay >= 0 ? "+" : "") + video.subDelay.toFixed(1) + " s"; onTriggered: video.subDelay = video.subDelay - 0.1 }
        StyledMenuItem { iconName: "forward"; text: qsTr("Show later"); onTriggered: video.subDelay = video.subDelay + 0.1 }
    }
    property real subScale: 1.0

    StyledMenu {
        id: audioMenu
        width: 280
        Repeater {
            model: player.tracks("audio")
            StyledMenuItem {
                text: player.trackName(modelData)
                checkable: true
                checked: modelData.selected
                onTriggered: video.setTrack("audio", modelData.id)
            }
        }
        MenuSeparator { contentItem: Rectangle { implicitHeight: 1; color: Theme.line } }
        StyledMenuItem { iconName: "replay"; text: qsTr("Audio earlier"); hint: (video.audioDelay >= 0 ? "+" : "") + video.audioDelay.toFixed(1) + " s"; onTriggered: video.audioDelay = video.audioDelay - 0.1 }
        StyledMenuItem { iconName: "forward"; text: qsTr("Audio later"); onTriggered: video.audioDelay = video.audioDelay + 0.1 }
        StyledMenuItem { iconName: "volume"; text: qsTr("Reset volume to 100%"); onTriggered: video.volume = 100 }
    }

    StyledMenu {
        id: moreMenu
        width: 280
        StyledMenuItem {
            iconName: "camera"; text: qsTr("Take a snapshot"); hint: "Shift+S"
            onTriggered: player.snapshot()
        }
        StyledMenuItem { iconName: "info"; text: qsTr("Download details"); checkable: false; onTriggered: player.drawer = !player.drawer }
        StyledMenuItem { iconName: "folder"; text: qsTr("Open folder"); onTriggered: backend.openFolder(backend.lessonId) }
        StyledMenuItem { iconName: "link"; text: qsTr("Copy magnet link"); onTriggered: backend.copyLink(backend.lessonId) }
    }

    function snapshot() {
        const name = "snapshot-" + new Date().toISOString().replace(/[:.]/g, "-") + ".png"
        const path = backend.downloadDir + "/" + name
        if (video.screenshot(path)) toastSnap.text = qsTr("Snapshot saved to the downloads folder.")
    }
    property alias toastSnapText: toastSnap.text
    Text { id: toastSnap; visible: false; onTextChanged: if (text) { backend.toast("info", text); text = "" } }

    FileDialog {
        id: subDialog
        title: qsTr("Add subtitle file")
        nameFilters: [qsTr("Subtitles (*.srt *.vtt *.ass *.ssa)")]
        onAccepted: video.addSubtitle(selectedFile.toString())
    }

    // ------------------------------------------------------------------ behaviour
    Timer { id: hideTimer; interval: 2500; onTriggered: if (player.full && !video.paused) player.controlsShown = false }
    Timer { interval: 5000; running: player.ready; repeat: true; onTriggered: backend.savePosition(video.position, video.duration) }
    onFullChanged: poke()

    Shortcut { sequence: "Space"; onActivated: { player.poke(); video.togglePause() } }
    Shortcut { sequence: "K"; onActivated: video.togglePause() }
    Shortcut { sequence: "Left"; onActivated: { player.poke(); video.seekBy(-10) } }
    Shortcut { sequence: "Right"; onActivated: { player.poke(); video.seekBy(10) } }
    Shortcut { sequence: "Up"; onActivated: video.volume = Math.min(200, video.volume + 5) }
    Shortcut { sequence: "Down"; onActivated: video.volume = Math.max(0, video.volume - 5) }
    Shortcut { sequence: "M"; onActivated: video.muted = !video.muted }
    Shortcut { sequence: "F"; onActivated: player.toggleFull() }
    Shortcut { sequence: "Esc"; onActivated: if (player.full) player.appWindow.showNormal(); else if (player.drawer) player.drawer = false }
    Shortcut { sequence: "["; onActivated: video.speed = Math.max(0.25, video.speed - 0.25) }
    Shortcut { sequence: "]"; onActivated: video.speed = Math.min(4, video.speed + 0.25) }
    Shortcut { sequence: "S"; onActivated: subMenu.popup(subBtn, 0, -subMenu.implicitHeight - 8) }
    Shortcut { sequence: "Shift+S"; onActivated: player.snapshot() }
    Shortcut { sequence: "I"; onActivated: player.drawer = !player.drawer }
    Shortcut { sequence: "U"; onActivated: player.openPicture() }
    Shortcut { sequences: [StandardKey.Back]; onActivated: player.leave() }

    // ------------------------------------------------------------------ parts
    component CtrlButton: AbstractButton {
        id: cb
        property string iconName: ""
        property string label: ""
        property string tip: ""
        property bool on: false
        property bool wide: false
        implicitHeight: 40
        implicitWidth: wide ? Math.max(48, lbl.implicitWidth + 20) : 40
        hoverEnabled: true
        Accessible.name: tip
        background: Rectangle {
            radius: 10
            color: cb.on ? (player.full ? Qt.rgba(1, 1, 1, 0.16) : Theme.accentSoft)
                 : cb.hovered ? (player.full ? Qt.rgba(1, 1, 1, 0.1) : Theme.hover) : "transparent"
        }
        contentItem: Item {
            Icon {
                anchors.centerIn: parent
                visible: cb.iconName !== ""
                name: cb.iconName
                size: 21
                color: cb.on ? (player.full ? "white" : Theme.accent) : controls.ink
            }
            Text {
                id: lbl
                anchors.centerIn: parent
                anchors.verticalCenterOffset: cb.iconName ? 1 : 0
                visible: cb.label !== ""
                text: cb.label
                font.family: cb.iconName ? Theme.font : Theme.mono
                font.pixelSize: cb.iconName ? 7.5 : 13
                font.weight: Font.Bold
                color: controls.ink
            }
        }
        ToolTip.visible: hovered && tip !== ""
        ToolTip.text: tip
        ToolTip.delay: 400
    }

    component MenuHeader: Text {
        leftPadding: 10; topPadding: 8; bottomPadding: 4
        font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.3
        color: Theme.faint
    }

    component Stat: Rectangle {
        property string label
        property string value
        Layout.fillWidth: true
        implicitHeight: 58
        radius: 12
        color: Theme.bg
        Column {
            anchors { left: parent.left; verticalCenter: parent.verticalCenter; leftMargin: 12 }
            spacing: 3
            Text { text: label; font.family: Theme.font; font.pixelSize: 11; color: Theme.dim }
            Text { text: value; font.family: Theme.mono; font.pixelSize: 15; color: Theme.text }
        }
    }

    component Legend: Row {
        property color swatch
        property string text
        spacing: 5
        Rectangle { width: 10; height: 10; radius: 2; color: swatch; anchors.verticalCenter: parent.verticalCenter }
        Text { text: parent.text; font.family: Theme.font; font.pixelSize: 11; color: Theme.dim }
    }
}
