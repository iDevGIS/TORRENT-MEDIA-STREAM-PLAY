import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects

// The Video info panel (V): a HUD over the video's top-left corner, in the sound panel's neon look.
//   - the signal path: SOURCE → DECODE → SCALE → SCREEN, a node each, with a pulse running along while it plays
//   - live tiles: frame rate, dropped frames, buffer, bitrate, and the bitrate over the last 30 seconds
//   - dynamic range: the picture's peak on a log scale of nits (SDR ends at 100), and what reaches the screen
// The format comes from MpvVideo.videoInfo (video.py), the live numbers from videoStats(), read twice a second
// only while the panel is open.
Item {
    id: panel
    property var mpv
    property string upscaleLabel: ""
    signal closed()
    readonly property var info: mpv ? mpv.videoInfo : ({})
    property var stats: ({})
    property var rates: []

    readonly property color cyan: "#22D3EE"
    readonly property color violet: "#8B93FF"
    readonly property color magenta: "#F472B6"
    readonly property color mint: "#6EE7B7"
    readonly property color gold: "#FCD34D"
    readonly property color ink: "#ECEEF2"
    readonly property color dim: "#7D8696"

    width: 400
    height: body.implicitHeight + 36

    function refresh() {
        if (!mpv) return
        stats = mpv.videoStats()
        let r = rates.slice(-59)
        r.push(stats.bitrate || 0)
        rates = r
        spark.requestPaint()
    }
    Timer { interval: 500; repeat: true; running: panel.visible; triggeredOnStart: true; onTriggered: panel.refresh() }
    onVisibleChanged: if (!visible) rates = []

    function mbps(b) { return b >= 1e6 ? (b / 1e6).toFixed(1) : b > 0 ? (b / 1e6).toFixed(2) : "—" }
    readonly property bool live: !!mpv && !mpv.paused && visible
    readonly property string out: stats.output || "sdr"
    readonly property bool hdrOut: out === "hdr" || out === "rtxhdr"
    readonly property var chip: info.family === "dv" ? ["#FFFFFF", "#C4B5FD"]
                              : info.family === "hdr" ? ["#FCD34D", "#F97316"]
                              : info.family === "hlg" ? ["#6EE7B7", "#22D3EE"] : []
    readonly property real factor: info.h && stats.shownH ? stats.shownH / info.h : 0
    function shortScaler(m) {
        return { standard: qsTr("Standard"), sharp: qsTr("Sharp"), fsr: "FSR", nis: "NIS", ai: "AI SR" }[m] || m || "—"
    }

    // ---- the frame: a neon gradient edge, deep glass inside, HUD corner brackets
    Rectangle {
        anchors.fill: parent
        radius: 18
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Qt.alpha(panel.cyan, 0.55) }
            GradientStop { position: 0.5; color: Qt.alpha(panel.violet, 0.18) }
            GradientStop { position: 1; color: Qt.alpha(panel.magenta, 0.45) }
        }
        Rectangle {
            anchors { fill: parent; margins: 1 }
            radius: 17
            color: Qt.rgba(0.03, 0.04, 0.07, 0.78)
            clip: true
            Rectangle {        // a glow from the top edge
                anchors { left: parent.left; right: parent.right; top: parent.top }
                height: 90
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.alpha(panel.cyan, 0.10) }
                    GradientStop { position: 1; color: "transparent" }
                }
            }
        }
    }
    Repeater {
        model: 4
        Item {
            readonly property bool atRight: index % 2 === 1
            readonly property bool atBottom: index > 1
            x: atRight ? panel.width - 18 : 8
            y: atBottom ? panel.height - 18 : 8
            width: 10; height: 10
            opacity: 0.8
            Rectangle { x: parent.atRight ? 9 : 0; width: 1.5; height: 10; color: panel.cyan }
            Rectangle { y: parent.atBottom ? 9 : 0; width: 10; height: 1.5; color: panel.cyan }
        }
    }

    ColumnLayout {
        id: body
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18 }
        spacing: 14

        // ---- headline: VIDEO SIGNAL · live dot, then 4K + HDR chip, and close
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Rectangle {
                width: 7; height: 7; radius: 4
                color: panel.live ? panel.mint : panel.dim
                SequentialAnimation on opacity {
                    running: panel.live; loops: Animation.Infinite
                    NumberAnimation { to: 0.3; duration: 700 }
                    NumberAnimation { to: 1; duration: 700 }
                }
            }
            Text {
                text: qsTr("VIDEO SIGNAL")
                font.family: Theme.font; font.pixelSize: 10; font.weight: Font.Bold; font.letterSpacing: 2.4
                color: panel.cyan
            }
            Item { Layout.fillWidth: true }
            Text {
                text: (panel.info.label || "").toUpperCase()
                font.family: Theme.font; font.pixelSize: 18; font.weight: Font.Black; font.letterSpacing: 1.2
                color: "white"
                layer.enabled: true
                layer.effect: MultiEffect {
                    shadowEnabled: true; shadowColor: panel.cyan; shadowBlur: 0.7
                    shadowHorizontalOffset: 0; shadowVerticalOffset: 0
                }
            }
            Rectangle {
                visible: panel.chip.length > 0
                implicitWidth: hdrChip.implicitWidth + 14; implicitHeight: 18; radius: 9
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: panel.chip[0] || "transparent" }
                    GradientStop { position: 1; color: panel.chip[1] || "transparent" }
                }
                Text {
                    id: hdrChip
                    anchors.centerIn: parent
                    text: (panel.info.hdr || "").toUpperCase()
                    font.family: Theme.font; font.pixelSize: 10; font.weight: Font.Black; font.letterSpacing: 1
                    color: "#0F1117"
                }
            }
            AbstractButton {
                implicitWidth: 24; implicitHeight: 24
                hoverEnabled: true
                Accessible.name: qsTr("Close")
                onClicked: panel.closed()
                background: Rectangle { radius: 12; color: parent.hovered ? Qt.rgba(1, 1, 1, 0.12) : "transparent" }
                contentItem: Item { Icon { anchors.centerIn: parent; name: "close"; size: 14; color: "#C9CED8" } }
            }
        }
        Text {
            Layout.topMargin: -8
            text: [panel.info.codec, panel.info.profile, panel.info.depth ? qsTr("%1-bit").arg(panel.info.depth) : "",
                   panel.info.dvProfile ? qsTr("profile %1").arg(panel.info.dvProfile) : ""].filter(x => !!x).join("  ·  ")
            font.family: Theme.mono; font.pixelSize: 11; color: panel.dim
        }

        // ---- the signal path
        Item {
            id: pipe
            Layout.fillWidth: true
            implicitHeight: 74
            readonly property real step: width / 4
            // the wire between the first and the last node, coloured along the way
            Rectangle {
                x: pipe.step / 2; y: 5
                width: pipe.width - pipe.step; height: 2; radius: 1
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: panel.cyan }
                    GradientStop { position: 0.6; color: panel.violet }
                    GradientStop { position: 1; color: panel.hdrOut ? panel.gold : panel.magenta }
                }
                opacity: 0.55
                // a pulse running along while it plays
                Rectangle {
                    y: -1; width: 34; height: 4; radius: 2
                    visible: panel.live
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: "transparent" }
                        GradientStop { position: 0.5; color: "white" }
                        GradientStop { position: 1; color: "transparent" }
                    }
                    NumberAnimation on x {
                        running: panel.live; loops: Animation.Infinite
                        from: -34; to: pipe.width - pipe.step; duration: 1600
                    }
                }
            }
            Repeater {
                model: [
                    { title: qsTr("SOURCE"), main: panel.info.size || "—",
                      sub: panel.info.fpsText ? qsTr("%1 fps").arg(panel.info.fpsText) : "", glow: panel.cyan, hot: false },
                    { title: qsTr("DECODE"), main: (panel.stats.decoder || "—").replace("NVIDIA ", ""),
                      sub: panel.stats.decoder === "CPU" ? qsTr("software") : qsTr("GPU"), glow: "#60A5FA", hot: false },
                    { title: qsTr("SCALE"), main: panel.stats.rtxScale ? "RTX VSR" : panel.shortScaler(panel.stats.upscale),
                      sub: (f => f ? "×" + f.toFixed(2).replace(/\.?0+$/, "") : "")(panel.stats.rtxScale || panel.factor),
                      glow: panel.stats.rtxScale ? panel.mint : panel.violet, hot: !!panel.stats.rtxScale },
                    { title: qsTr("SCREEN"),
                      main: panel.out === "rtxhdr" ? "RTX HDR" : panel.hdrOut ? "HDR10" : "SDR",
                      sub: panel.stats.hz ? qsTr("%1 Hz").arg(Math.round(panel.stats.hz)) : "",
                      glow: panel.hdrOut ? panel.gold : panel.out === "sdr" ? panel.magenta : "#F97316", hot: panel.hdrOut }
                ]
                Item {
                    x: index * pipe.step
                    width: pipe.step; height: pipe.height
                    Rectangle {      // the halo of a node doing something special (RTX, HDR out)
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: -3; width: 18; height: 18; radius: 9
                        color: Qt.alpha(modelData.glow, 0.3)
                        visible: modelData.hot
                        SequentialAnimation on scale {
                            running: modelData.hot && panel.visible; loops: Animation.Infinite
                            NumberAnimation { to: 1.35; duration: 900; easing.type: Easing.InOutSine }
                            NumberAnimation { to: 1; duration: 900; easing.type: Easing.InOutSine }
                        }
                    }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 12; height: 12; radius: 6
                        color: "#0B0E15"
                        border.width: 2; border.color: modelData.glow
                        Rectangle { anchors.centerIn: parent; width: 4; height: 4; radius: 2; color: modelData.glow }
                    }
                    Column {
                        anchors { top: parent.top; topMargin: 20; horizontalCenter: parent.horizontalCenter }
                        spacing: 2
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: modelData.title
                            font.family: Theme.font; font.pixelSize: 8; font.weight: Font.Bold; font.letterSpacing: 1.6
                            color: modelData.glow
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: Math.min(implicitWidth, pipe.step - 4)
                            elide: Text.ElideRight
                            text: modelData.main
                            font.family: Theme.mono; font.pixelSize: 11; font.weight: Font.Bold
                            color: panel.ink
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: modelData.sub
                            font.family: Theme.mono; font.pixelSize: 10; color: panel.dim
                        }
                    }
                }
            }
        }

        // ---- live tiles
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            component Tile: Rectangle {
                id: tile
                property string title
                property string value
                property string unit
                property color tint: panel.ink
                property real fill: -1          // 0..1: a bar along the bottom (the buffer)
                property string note            // a tag under the value (SMOOTH)
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                implicitHeight: 58
                radius: 10
                color: Qt.rgba(1, 1, 1, 0.04)
                border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.07)
                Column {
                    anchors { left: parent.left; top: parent.top; margins: 8 }
                    spacing: 3
                    Text {
                        text: tile.title
                        font.family: Theme.font; font.pixelSize: 8; font.weight: Font.Bold; font.letterSpacing: 1.4
                        color: panel.dim
                    }
                    Row {
                        spacing: 3
                        Text {
                            id: tileValue
                            text: tile.value
                            font.family: Theme.mono; font.pixelSize: 15; font.weight: Font.Bold
                            font.features: { "tnum": 1 }
                            color: tile.tint
                        }
                        Text {
                            anchors.baseline: tileValue.baseline
                            text: tile.unit
                            font.family: Theme.mono; font.pixelSize: 9; color: panel.dim
                        }
                    }
                    Text {
                        visible: !!tile.note
                        text: tile.note
                        font.family: Theme.font; font.pixelSize: 8; font.weight: Font.Bold; font.letterSpacing: 1.4
                        color: tile.tint
                    }
                }
                Rectangle {
                    visible: tile.fill >= 0
                    anchors { left: parent.left; bottom: parent.bottom; margins: 6 }
                    height: 2; radius: 1
                    width: (tile.width - 12) * Math.max(0, Math.min(1, tile.fill))
                    color: panel.cyan
                    Behavior on width { NumberAnimation { duration: 400 } }
                }
            }
            Tile {
                title: qsTr("FRAME RATE")
                value: panel.info.fpsText || "—"
                unit: qsTr("fps")
                note: panel.stats.smooth ? qsTr("SMOOTH") : ""
                tint: panel.stats.smooth ? panel.mint : panel.ink
            }
            Tile {
                title: qsTr("DROPPED")
                value: String(panel.stats.drops || 0)
                tint: (panel.stats.drops || 0) > 0 ? panel.gold : panel.ink
            }
            Tile {
                title: qsTr("BUFFER")
                value: panel.stats.buffer ? panel.stats.buffer.toFixed(1) : "—"
                unit: "s"
                fill: (panel.stats.buffer || 0) / 30
            }
            Tile {
                title: qsTr("BITRATE")
                value: panel.mbps(panel.stats.bitrate || 0)
                unit: "Mb/s"
            }
        }

        // ---- the bitrate over the last 30 seconds, with a glow
        Canvas {
            id: spark
            Layout.fillWidth: true
            Layout.topMargin: -6
            Layout.preferredHeight: 40
            renderStrategy: Canvas.Cooperative
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                const w = width, h = height, r = panel.rates, n = 60
                ctx.fillStyle = Qt.rgba(1, 1, 1, 0.05)
                for (let i = 1; i < 4; i++) ctx.fillRect(0, Math.round(h * i / 4), w, 1)
                if (r.length < 2) return
                const hi = Math.max(...r, 1)
                const step = w / (n - 1), x0 = w - (r.length - 1) * step
                const y = (v) => h - 2 - (v / hi) * (h - 8)
                ctx.beginPath()
                ctx.moveTo(x0, h)
                r.forEach((v, i) => ctx.lineTo(x0 + i * step, y(v)))
                ctx.lineTo(w, h)
                ctx.closePath()
                const g = ctx.createLinearGradient(0, 0, 0, h)
                g.addColorStop(0, Qt.rgba(0.133, 0.827, 0.933, 0.28)); g.addColorStop(1, Qt.rgba(0.545, 0.576, 1, 0))
                ctx.fillStyle = g
                ctx.fill()
                const line = ctx.createLinearGradient(0, 0, w, 0)
                line.addColorStop(0, "#8B93FF"); line.addColorStop(1, "#22D3EE")
                ctx.strokeStyle = line
                for (const [lw, a] of [[5, 0.18], [1.6, 1]]) {
                    ctx.globalAlpha = a
                    ctx.lineWidth = lw
                    ctx.beginPath()
                    r.forEach((v, i) => i ? ctx.lineTo(x0 + i * step, y(v)) : ctx.moveTo(x0, y(v)))
                    ctx.stroke()
                }
                ctx.globalAlpha = 1
                ctx.fillStyle = "white"       // the head
                ctx.beginPath(); ctx.arc(w - 2, y(r[r.length - 1]), 2.5, 0, Math.PI * 2); ctx.fill()
            }
        }

        // ---- dynamic range: the picture's peak on a log scale of nits (1 to 10 000; SDR is 100)
        ColumnLayout {
            id: dr
            Layout.fillWidth: true
            spacing: 6
            readonly property real peak: panel.info.peak || (panel.info.family && panel.info.family !== "sdr" ? 1000 : 100)
            function at(nits) { return Math.log(Math.max(1, nits)) / Math.log(10000) }
            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: qsTr("DYNAMIC RANGE")
                    font.family: Theme.font; font.pixelSize: 8; font.weight: Font.Bold; font.letterSpacing: 1.4
                    color: panel.dim
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: [panel.info.colors, panel.info.peak ? qsTr("%1 nits").arg(panel.info.peak) : ""].filter(x => !!x).join("  ·  ")
                    font.family: Theme.mono; font.pixelSize: 10; color: panel.ink
                }
            }
            Item {
                id: range
                Layout.fillWidth: true
                implicitHeight: 24
                Rectangle {
                    width: parent.width; height: 6; radius: 3
                    color: Qt.rgba(1, 1, 1, 0.07)
                }
                Rectangle {
                    width: range.width * dr.at(dr.peak); height: 6; radius: 3
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: panel.violet }
                        GradientStop { position: 0.6; color: panel.cyan }
                        GradientStop { position: 1; color: panel.chip.length ? panel.chip[1] : panel.cyan }
                    }
                    Behavior on width { NumberAnimation { duration: 500; easing.type: Easing.OutCubic } }
                }
                Rectangle {      // RTX Video HDR lifts SDR to about 1000 nits
                    visible: panel.out === "rtxhdr"
                    x: range.width * dr.at(100); width: range.width * (dr.at(1000) - dr.at(100))
                    height: 6; radius: 3
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: Qt.alpha(panel.mint, 0.25) }
                        GradientStop { position: 1; color: panel.mint }
                    }
                }
                Repeater {
                    model: [100, 1000, 10000]
                    Item {
                        readonly property bool last: index === 2
                        x: range.width * dr.at(modelData) - (last ? width : width / 2)
                        width: 48; height: 24
                        Rectangle { x: parent.last ? parent.width - 1 : parent.width / 2; y: -2; width: 1; height: 10; color: Qt.rgba(1, 1, 1, 0.35) }
                        Text {
                            x: parent.last ? parent.width - implicitWidth : (parent.width - implicitWidth) / 2
                            y: 11
                            text: index === 0 ? "SDR 100" : (modelData / 1000) + "K"
                            font.family: Theme.mono; font.pixelSize: 8; color: panel.dim
                        }
                    }
                }
            }
            // what reaches the screen
            Text {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: panel.out === "hdr" ? qsTr("HDR10 to the screen")
                    : panel.out === "rtxhdr" ? qsTr("RTX Video HDR · HDR10 to the screen")
                    : panel.out === "hdroff" ? qsTr("Tone-mapped: Windows HDR is off")
                    : panel.out === "tonemapped" ? qsTr("Tone-mapped to SDR · H for HDR output")
                    : qsTr("SDR")
                font.family: Theme.mono; font.pixelSize: 11; font.weight: Font.Bold
                color: panel.hdrOut ? panel.mint : panel.out === "sdr" ? panel.ink : panel.gold
            }
            Text {
                Layout.fillWidth: true
                visible: !!panel.stats.rtxError
                wrapMode: Text.Wrap
                text: qsTr("RTX Video is not available: %1").arg(panel.stats.rtxError || "")
                font.family: Theme.font; font.pixelSize: 11; color: "#FFB4A8"
            }
        }
    }
}
