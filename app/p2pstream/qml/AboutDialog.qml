import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects

// About (design board 01f): the app, then the people who make it (iDevGIS). Opened from the sidebar's
// "About" link and the tray menu. The links open GitHub in the browser; the app itself sends nothing.
Dialog {
    id: dlg
    function show() { flick.contentY = 0; open() }

    readonly property var team: [
        { no: "01", photo: "team/bud.jpg", name: "BudToZai", handle: "", github: "iDevGIS", lead: true,
          code: "SHOGUN", c1: "#FFC861", c2: "#FF7A3D",
          role: qsTr("Founder & Project Lead"),
          desc: qsTr("Runs the whole show: product, code, releases and the community. Builds the AI agents that work alongside the team."),
          tags: ["AI Agent Engineering", "Codec Engineering", "Realtime Ultra-Low Latency", "Architecture", "Product"] },
        { no: "02", photo: "team/top.jpg", name: "Top", handle: "KrisanathepB", github: "theidentify", lead: false,
          code: "NETCODE RONIN", c1: "#5AD1FF", c2: "#00A7FF",
          role: qsTr("Performance Tuning"),
          desc: qsTr("Chases every millisecond: streaming, buffering and playback, until a video starts the moment you press play."),
          tags: ["Performance Tuning", "Profiling", "Frame pacing", "GPU"] },
        { no: "03", photo: "team/soda.jpg", focus: 0.5, name: "Soda", handle: "", github: "solillumina", lead: false,
          code: "CODE SENSEI", c1: "#FF9BD0", c2: "#B26BFF",
          role: qsTr("Code Quality & Standards"),
          desc: qsTr("Keeps the source clean and consistent: the coding standards, reviews and rules every change has to pass."),
          tags: ["Code Standards", "Code Review", "Refactoring"] }
    ]

    parent: Overlay.overlay
    anchors.centerIn: parent
    modal: true
    width: Math.min(920, parent ? parent.width - 48 : 920)
    height: Math.min(flickCol.implicitHeight + 2, parent ? parent.height - 48 : 900)
    padding: 0
    background: Rectangle { radius: 22; color: "#0B0D12"; border.color: "#232836"; clip: true }
    Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.6) }

    // the page is always dark, like a poster, whatever the app theme
    contentItem: Flickable {
        id: flick
        objectName: "aboutFlick"
        clip: true
        contentHeight: flickCol.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}

        ColumnLayout {
            id: flickCol
            width: flick.width
            spacing: 0

            // ---------------------------------------------------------------- hero
            Item {
                Layout.fillWidth: true
                implicitHeight: 270
                clip: true

                // drifting colour glows (the logo's cyan, violet and pink)
                Repeater {
                    model: [["#38BDF8", 0.0, 260], ["#8B93FF", 0.33, 320], ["#E879F9", 0.66, 280]]
                    Rectangle {
                        required property var modelData
                        required property int index
                        property real t: modelData[1]
                        width: modelData[2]; height: width; radius: width / 2
                        color: modelData[0]
                        opacity: 0.22
                        x: parent.width * (0.15 + 0.7 * ((t + index * 0.2) % 1)) - width / 2
                        y: 40 + Math.sin((t + index) * Math.PI * 2) * 50 - height / 2 + 60
                        layer.enabled: true
                        layer.effect: MultiEffect { blurEnabled: true; blur: 1.0; blurMax: 64; autoPaddingEnabled: true }
                        NumberAnimation on t { from: modelData[1]; to: modelData[1] + 1; duration: 22000 + index * 5000; loops: Animation.Infinite; running: dlg.visible }
                    }
                }
                // a faint grid, for the tech feel
                Canvas {
                    anchors.fill: parent
                    opacity: 0.07
                    onPaint: {
                        const ctx = getContext("2d")
                        ctx.strokeStyle = "white"; ctx.lineWidth = 1
                        for (let x = 0; x < width; x += 28) { ctx.beginPath(); ctx.moveTo(x + 0.5, 0); ctx.lineTo(x + 0.5, height); ctx.stroke() }
                        for (let y = 0; y < height; y += 28) { ctx.beginPath(); ctx.moveTo(0, y + 0.5); ctx.lineTo(width, y + 0.5); ctx.stroke() }
                    }
                }
                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: 90
                    gradient: Gradient { GradientStop { position: 0; color: "transparent" } GradientStop { position: 1; color: "#0B0D12" } }
                }

                AppButton {
                    anchors { right: parent.right; top: parent.top; margins: 16 }
                    kind: "ghost"; compact: true; implicitWidth: 34; implicitHeight: 34
                    iconName: "close"; ink: "white"; Accessible.name: qsTr("Close"); onClicked: dlg.close()
                }

                RowLayout {
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 40; rightMargin: 40 }
                    spacing: 28
                    // the logo, glowing, inside a slowly turning gradient ring
                    Item {
                        Layout.preferredWidth: 132; Layout.preferredHeight: 132
                        Canvas {
                            id: ring
                            anchors.fill: parent
                            property real spin: 0
                            NumberAnimation on spin { from: 0; to: 360; duration: 9000; loops: Animation.Infinite; running: dlg.visible }
                            rotation: spin
                            onPaint: {
                                const ctx = getContext("2d")
                                ctx.reset()
                                const g = ctx.createConicalGradient(width / 2, height / 2, 0)
                                g.addColorStop(0, "#38BDF8"); g.addColorStop(0.33, "#8B93FF"); g.addColorStop(0.66, "#E879F9"); g.addColorStop(1, "#38BDF8")
                                ctx.strokeStyle = g; ctx.lineWidth = 3; ctx.lineCap = "round"
                                ctx.beginPath(); ctx.arc(width / 2, height / 2, width / 2 - 3, 0, Math.PI * 1.55); ctx.stroke()
                            }
                        }
                        Image {
                            anchors.centerIn: parent
                            width: 100; height: 100
                            source: "logo.svg"; sourceSize: Qt.size(200, 200); smooth: true
                            layer.enabled: true
                            layer.effect: MultiEffect { shadowEnabled: true; shadowColor: "#8B93FF"; shadowBlur: 1.0; shadowOpacity: 0.9; autoPaddingEnabled: true }
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Text {
                            text: "P2P MEDIA STREAM"
                            font.family: Theme.font; font.pixelSize: 12; font.weight: Font.Bold; font.letterSpacing: 3
                            color: "#E879F9"
                        }
                        Text {
                            Layout.fillWidth: true
                            text: appName
                            wrapMode: Text.Wrap
                            font.family: Theme.font; font.pixelSize: 34; font.weight: Font.Black; color: "white"
                            lineHeight: 0.95
                        }
                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Watch while it downloads. Share while you watch. No servers, every viewer is a source.")
                            wrapMode: Text.Wrap
                            font.family: Theme.font; font.pixelSize: 14; color: "#AEB6C4"
                        }
                        Flow {
                            Layout.fillWidth: true
                            Layout.topMargin: 6
                            spacing: 8
                            Chip { text: qsTr("Version %1").arg(backend.version); ink: "#0B0D12"; fill: "#8B93FF" }
                            Chip { text: "GPL-3.0"; ink: "#C9CED8"; fill: "#1A1E27" }
                            Chip { text: qsTr("Made in Thailand"); ink: "#C9CED8"; fill: "#1A1E27" }
                        }
                    }
                }
            }

            // ---------------------------------------------------------------- the team
            ColumnLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 32; Layout.rightMargin: 32; Layout.topMargin: 8
                spacing: 6
                Text {
                    text: qsTr("THE TEAM")
                    font.family: Theme.font; font.pixelSize: 12; font.weight: Font.Bold; font.letterSpacing: 3; color: "#FF9BD0"
                }
                Text {
                    Layout.fillWidth: true
                    text: qsTr("The people behind %1").arg(appName)
                    wrapMode: Text.Wrap
                    font.family: Theme.font; font.pixelSize: 24; font.weight: Font.Bold; color: "white"
                }
                Text {
                    Layout.fillWidth: true
                    text: qsTr("A small crew from Thailand, building as iDevGIS. We watch, we share, and we make the tools we want to use.")
                    wrapMode: Text.Wrap
                    font.family: Theme.font; font.pixelSize: 13; color: "#8A93A3"
                }
            }

            GridLayout {
                id: crew
                Layout.fillWidth: true
                Layout.margins: 32
                Layout.topMargin: 20
                columns: width >= 720 ? 3 : 1
                columnSpacing: 18
                rowSpacing: 18
                Repeater {
                    model: dlg.team
                    MemberCard { member: modelData; Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1 }
                }
            }

            // ---------------------------------------------------------------- footer
            Rectangle { Layout.fillWidth: true; Layout.leftMargin: 32; Layout.rightMargin: 32; height: 1; color: "#232836" }
            RowLayout {
                Layout.fillWidth: true
                Layout.margins: 32
                Layout.topMargin: 18; Layout.bottomMargin: 26
                spacing: 14
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Built on libtorrent, mpv, FFmpeg and Qt. Free software under the GNU GPL v3.")
                    wrapMode: Text.Wrap
                    font.family: Theme.font; font.pixelSize: 12; color: "#8A93A3"
                }
                AppButton {
                    kind: "soft"; compact: true
                    iconName: "code"
                    text: qsTr("Source on GitHub")
                    onClicked: Qt.openUrlExternally("https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY")
                }
            }
        }
    }

    component Chip: Rectangle {
        property alias text: chipText.text
        property color ink
        property color fill
        implicitWidth: chipText.implicitWidth + 18
        implicitHeight: 24
        radius: 12
        color: fill
        Text {
            id: chipText
            anchors.centerIn: parent
            font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; color: parent.ink
        }
    }

    // One person: a tinted portrait with their number and code name, then name, role, what they do, skills, GitHub
    component MemberCard: Rectangle {
        id: card
        property var member
        implicitHeight: cardCol.implicitHeight
        radius: 20
        color: "#11141B"
        border.width: 1
        border.color: hover.hovered ? member.c1 : (member.lead ? Qt.alpha(member.c1, 0.45) : "#232836")
        Behavior on border.color { ColorAnimation { duration: 160 } }
        HoverHandler { id: hover }
        // the lead's card glows a little
        layer.enabled: member.lead || hover.hovered
        layer.effect: MultiEffect { shadowEnabled: true; shadowColor: card.member.c1; shadowOpacity: hover.hovered ? 0.45 : 0.22; shadowBlur: 1.0; autoPaddingEnabled: true }
        scale: hover.hovered ? 1.015 : 1
        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

        ColumnLayout {
            id: cardCol
            anchors { left: parent.left; right: parent.right; top: parent.top }
            spacing: 0

            // portrait
            Item {
                Layout.fillWidth: true
                implicitHeight: Math.round(width * 0.9)
                Rectangle {     // rounded top corners for the photo
                    id: shotMask
                    anchors.fill: parent
                    radius: 20
                    visible: false
                    layer.enabled: true
                    Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 20; color: "black" }
                }
                Item {
                    id: shot
                    anchors.fill: parent
                    visible: false
                    layer.enabled: true
                    // the card is wider than the 4:5 photo, so only part of its height shows: `focus` picks which part
                    // (0 = the top, 1 = the bottom), so a face that sits low in its photo is not cut off at the chin
                    Image {
                        width: parent.width
                        height: width * 1.25
                        y: -(height - parent.height) * (card.member.focus || 0)
                        source: card.member.photo
                        fillMode: Image.PreserveAspectCrop
                        smooth: true; mipmap: true
                    }
                    // the member's colour over the photo, darker towards the bottom
                    Rectangle {
                        anchors.fill: parent
                        gradient: Gradient {
                            GradientStop { position: 0; color: Qt.alpha(card.member.c1, 0.10) }
                            GradientStop { position: 0.6; color: Qt.alpha(card.member.c2, 0.16) }
                            GradientStop { position: 1; color: Qt.rgba(0.067, 0.078, 0.106, 0.96) }
                        }
                    }
                    // scan lines
                    Column {
                        anchors.fill: parent
                        opacity: 0.08
                        Repeater { model: Math.ceil(shot.height / 3); Rectangle { width: shot.width; height: 1; color: "black" } }
                        spacing: 2
                    }
                }
                MultiEffect {
                    anchors.fill: parent
                    source: shot
                    maskEnabled: true
                    maskSource: shotMask
                }
                Row {
                    anchors { left: parent.left; top: parent.top; margins: 16 }
                    spacing: 8
                    Text { text: card.member.no; font.family: Theme.mono; font.pixelSize: 13; font.weight: Font.Bold; color: "white" }
                    Rectangle { width: 22; height: 1; color: Qt.alpha("white", 0.6); anchors.verticalCenter: parent.verticalCenter }
                }
                Rectangle {
                    visible: card.member.lead
                    anchors { right: parent.right; top: parent.top; margins: 14 }
                    implicitWidth: leadText.implicitWidth + 20; implicitHeight: 24; radius: 12
                    gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: card.member.c1 } GradientStop { position: 1; color: card.member.c2 } }
                    Text { id: leadText; anchors.centerIn: parent; text: qsTr("LEAD"); font.family: Theme.font; font.pixelSize: 11; font.weight: Font.Black; font.letterSpacing: 1.5; color: "#1A1205" }
                }
                Text {
                    anchors { left: parent.left; bottom: parent.bottom; margins: 16; bottomMargin: 12 }
                    text: "// " + card.member.code
                    font.family: Theme.mono; font.pixelSize: 12; font.weight: Font.Bold; font.letterSpacing: 2
                    color: card.member.c1
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.margins: 18
                Layout.topMargin: 14
                spacing: 8
                Row {
                    spacing: 8
                    Text { text: card.member.name; font.family: Theme.font; font.pixelSize: 22; font.weight: Font.Bold; color: "white" }
                    Text {
                        visible: card.member.handle !== ""
                        anchors.baseline: parent.children[0].baseline
                        text: card.member.handle
                        font.family: Theme.font; font.pixelSize: 12; color: "#8A93A3"
                    }
                }
                Text {
                    Layout.fillWidth: true
                    text: card.member.role
                    wrapMode: Text.Wrap
                    font.family: Theme.font; font.pixelSize: 15; font.weight: Font.Bold
                    color: card.member.c1
                }
                Text {
                    Layout.fillWidth: true
                    text: card.member.desc
                    wrapMode: Text.Wrap
                    font.family: Theme.font; font.pixelSize: 13; color: "#AEB6C4"; lineHeight: 1.3
                }
                Flow {
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                    spacing: 6
                    Repeater {
                        model: card.member.tags
                        Rectangle {
                            required property string modelData
                            implicitWidth: tagText.implicitWidth + 16; implicitHeight: 26; radius: 8
                            color: "#181C25"; border.color: "#262B36"
                            Text { id: tagText; anchors.centerIn: parent; text: parent.modelData; font.family: Theme.font; font.pixelSize: 11; font.weight: Font.Medium; color: "#D5DAE3" }
                        }
                    }
                }
                Item { Layout.fillHeight: true; Layout.minimumHeight: 4 }
                Rectangle { Layout.fillWidth: true; height: 1; color: "#232836" }
                AbstractButton {
                    id: gh
                    Layout.topMargin: 2
                    implicitHeight: 30
                    implicitWidth: ghRow.implicitWidth
                    hoverEnabled: true
                    Accessible.name: "GitHub: " + card.member.github
                    onClicked: Qt.openUrlExternally("https://github.com/" + card.member.github)
                    background: Item {}
                    contentItem: Row {
                        id: ghRow
                        spacing: 8
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: "github"; filled: true; size: 17; color: gh.hovered ? card.member.c1 : "#D5DAE3" }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: card.member.github
                            font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold
                            font.underline: gh.hovered
                            color: gh.hovered ? card.member.c1 : "#D5DAE3"
                        }
                    }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                }
            }
        }
    }
}
