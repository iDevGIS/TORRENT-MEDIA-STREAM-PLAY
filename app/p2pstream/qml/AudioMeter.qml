import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// The player bar's sound panel: the audio system of the playing track (codec, channels, rate) with a
// speaker map whose dots light up with each channel's level, and a live wave of the overall level.
// The levels are the content's own (before the volume slider), from mpv's astats filter (audio.py).
Item {
    id: meter
    property var mpv
    property color ink: Theme.text
    property color dimInk: Theme.dim
    property bool onVideo: false          // fullscreen: drawn over the picture

    readonly property var info: mpv ? mpv.audioInfo : ({})
    readonly property bool hasSound: !!(info && info.system)
    readonly property bool showWave: width >= 300
    readonly property bool showText: width >= 170
    readonly property bool showMap: width >= 88
    clip: true
    implicitHeight: 48

    // the wave's history: one sample per meter tick (30 a second), newest on the right
    readonly property int samples: Math.max(32, Math.min(110, Math.round(wave.width / 5)))
    property var history: []
    // auto gain, like a VU meter's: the wave uses its height for the ups and downs of the last few seconds,
    // so loud films don't sit flat at the top (quiet parts get at most 2.5x, so hiss stays small)
    property real hold: 0.4
    function push(v) {
        hold = Math.max(v, hold * 0.992, 0.4)
        const shown = Math.pow(Math.min(1, v / hold), 2.2)
        let h = history.slice(-(samples - 1))
        while (h.length < samples - 1) h.unshift(0)
        h.push(shown)
        history = h
        wave.requestPaint()
    }
    Connections {
        target: meter.mpv
        enabled: meter.visible && meter.showWave
        function onLevelsChanged() { meter.push(meter.mpv.meterOn ? meter.mpv.level : 0) }
    }

    function familyColor(f) {
        return f === "dolby" ? (onVideo ? "white" : Theme.text)
             : f === "dts" ? "#F5A524"
             : f === "lossless" ? Theme.green
             : Theme.accent
    }
    function detail() {
        let parts = []
        if (info.layout) parts.push(info.layout === "1.0" ? qsTr("Mono") : info.layout === "2.0" ? qsTr("Stereo") : info.layout)
        if (info.rate && showWave) parts.push((info.rate / 1000).toFixed(info.rate % 1000 ? 1 : 0) + " kHz")
        if (info.bitrate && showWave) parts.push(Math.round(info.bitrate / 1000) + " kb/s")   // narrow: channels only
        return parts.join("  ·  ")
    }
    function levelOf(i) {
        const l = mpv ? mpv.levels : []
        return i < l.length ? l[i] : 0
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 14
        anchors.rightMargin: 10
        spacing: 12
        visible: meter.hasSound && meter.showMap

        // ---- speaker map: the room seen from above, like an AV receiver's display. The screen is at the top,
        // you are in the middle, and each speaker sits at its ITU-R BS.775 angle. Every dot is the same size:
        // the level lights it up. A 5.1 skeleton the track doesn't use stays as faint outlines, so stereo reads
        // as "L and R only" at a glance.
        Item {
            id: room
            Layout.preferredWidth: 60
            Layout.preferredHeight: 42
            Layout.alignment: Qt.AlignVCenter
            Accessible.name: qsTr("Speakers: %1").arg((meter.info.labels || []).join(", "))
            readonly property color topInk: "#E879F9"            // height speakers, like the Atmos chip
            readonly property real cx: width / 2
            readonly property real cy: height / 2 + 3
            readonly property real rx: width / 2 - 7
            readonly property real ry: height / 2 - 7
            // [angle in degrees, 0 = straight ahead, clockwise; distance, 1 = the speaker ring]
            readonly property var place: ({
                fc: [0, 1], fl: [-30, 1], fr: [30, 1], flc: [-15, 1], frc: [15, 1], wl: [-60, 1], wr: [60, 1],
                sl: [-105, 1], sr: [105, 1], sdl: [-125, 1], sdr: [125, 1], bl: [-145, 1], br: [145, 1], bc: [180, 1],
                tfl: [-45, 0.55], tfr: [45, 0.55], tfc: [0, 0.8], tbl: [-135, 0.55], tbr: [135, 0.55], tbc: [180, 0.55],
                tc: [0, 0], lfe: [54, 1], lfe2: [-54, 1]       // the sub stands beside the screen
            })
            function spot(id, ch, n) {
                const p = place[id] || [n > 1 ? ch * 360 / n : 0, 1]       // unknown layout: round the ring
                const a = p[0] * Math.PI / 180
                return [cx + rx * p[1] * Math.sin(a), cy - ry * p[1] * Math.cos(a)]
            }
            readonly property var marks: {
                const ids = meter.info.speakers || []
                const has = (s) => ids.indexOf(s) >= 0
                let out = []
                if (ids.length && ids.indexOf("") < 0) {
                    let ghosts = ["fl", "fr", "fc", "lfe"]
                    if (!has("bl")) ghosts.push("sl")
                    if (!has("br")) ghosts.push("sr")
                    for (const g of ghosts)
                        if (!has(g)) out.push({ id: g, ch: -1, n: 0 })
                }
                ids.forEach((s, i) => out.push({ id: s, ch: i, n: ids.length }))
                return out
            }
            Rectangle {      // the room
                anchors.fill: parent
                radius: 10
                color: Qt.alpha(meter.dimInk, 0.07)
                border.width: 1
                border.color: Qt.alpha(meter.dimInk, 0.2)
            }
            Rectangle {      // the screen
                x: room.cx - width / 2; y: 2.5
                width: room.rx * 0.9; height: 1.5; radius: 0.75
                color: Qt.alpha(meter.dimInk, 0.45)
            }
            Rectangle {      // you
                x: room.cx - 3; y: room.cy - 3
                width: 6; height: 6; radius: 3
                color: "transparent"
                border.width: 1.2
                border.color: Qt.alpha(meter.dimInk, 0.7)
            }
            Repeater {
                model: room.marks
                Item {
                    required property var modelData
                    readonly property string sid: modelData.id
                    readonly property bool live: modelData.ch >= 0
                    readonly property real lv: live ? meter.levelOf(modelData.ch) : 0
                    readonly property bool sub: sid.startsWith("lfe")
                    readonly property bool height3d: sid.startsWith("t")
                    readonly property color ink: height3d ? room.topInk : Theme.accent
                    readonly property var p: room.spot(sid, modelData.ch, modelData.n)
                    x: p[0]; y: p[1]
                    Rectangle {      // glow: how loud this channel is right now
                        visible: parent.live
                        anchors.centerIn: parent
                        width: 5 + parent.lv * 6; height: width; radius: width / 2
                        color: Qt.alpha(parent.ink, 0.28 * parent.lv)
                    }
                    Rectangle {      // the speaker
                        anchors.centerIn: parent
                        width: parent.sid === "tc" ? 11 : 5; height: width
                        radius: parent.sub ? 1.5 : width / 2
                        color: !parent.live || parent.height3d ? "transparent" : Qt.alpha(parent.ink, 0.45 + 0.55 * parent.lv)
                        border.width: parent.live ? (parent.height3d ? 1.5 : 0) : 1
                        border.color: parent.live ? Qt.alpha(parent.ink, 0.5 + 0.5 * parent.lv) : Qt.alpha(meter.dimInk, 0.35)
                    }
                }
            }
            HoverHandler { id: roomHover }
            ToolTip.visible: roomHover.hovered
            ToolTip.delay: 300
            ToolTip.text: (meter.info.labels || []).join("  ")
        }

        // ---- the audio system, then channels · rate · bitrate
        ColumnLayout {
            visible: meter.showText
            Layout.alignment: Qt.AlignVCenter
            Layout.fillWidth: !meter.showWave
            Layout.minimumWidth: 0
            Layout.maximumWidth: 250
            spacing: 3
            RowLayout {
                spacing: 6
                Text {
                    Layout.maximumWidth: 200
                    text: (meter.info.system || "").toUpperCase()
                    elide: Text.ElideRight
                    font.family: Theme.font; font.pixelSize: 11; font.weight: Font.Bold; font.letterSpacing: 1.2
                    color: meter.familyColor(meter.info.family)
                }
                Rectangle {      // object audio: Atmos / DTS:X
                    visible: !!meter.info.extra
                    implicitWidth: extraText.implicitWidth + 12
                    implicitHeight: 16
                    radius: 8
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: "#38BDF8" }
                        GradientStop { position: 0.55; color: "#8B93FF" }
                        GradientStop { position: 1; color: "#E879F9" }
                    }
                    Text {
                        id: extraText
                        anchors.centerIn: parent
                        text: (meter.info.extra || "").toUpperCase()
                        font.family: Theme.font; font.pixelSize: 9; font.weight: Font.Black; font.letterSpacing: 1
                        color: "#0F1117"
                    }
                }
            }
            Text {
                Layout.fillWidth: true
                text: meter.detail()
                elide: Text.ElideRight
                font.family: Theme.mono; font.pixelSize: 11; color: meter.dimInk
                font.features: { "tnum": 1 }
            }
        }

        // ---- the live wave
        Canvas {
            id: wave
            visible: meter.showWave
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.topMargin: 4
            Layout.bottomMargin: 4
            renderTarget: Canvas.FramebufferObject
            renderStrategy: Canvas.Cooperative
            onWidthChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                const w = width, h = height, mid = h / 2
                const data = meter.history
                const n = meter.samples
                // a thin centre line, so silence still reads as "sound panel"
                ctx.fillStyle = Qt.alpha(meter.dimInk, 0.25)
                ctx.fillRect(0, mid - 0.5, w, 1)
                if (!data.length)
                    return
                const grad = ctx.createLinearGradient(0, 0, w, 0)
                grad.addColorStop(0, Qt.rgba(0.22, 0.74, 0.97, 0.15))
                grad.addColorStop(0.12, Qt.rgba(0.22, 0.74, 0.97, 0.8))
                grad.addColorStop(0.65, Qt.rgba(0.545, 0.576, 1.0, 0.95))
                grad.addColorStop(1, Qt.rgba(0.91, 0.475, 0.976, 1.0))
                // mirrored bars with round ends: the newest on the right
                const step = w / n
                const bw = Math.max(2, step * 0.55)
                ctx.fillStyle = grad
                for (let i = 0; i < n; i++) {
                    const v = data[i] || 0
                    const amp = Math.max(1, v * (mid - 1))
                    const x = i * step + (step - bw) / 2
                    const r = Math.min(bw / 2, amp)
                    ctx.beginPath()
                    ctx.roundedRect(x, mid - amp, bw, amp * 2, r, r)
                    ctx.fill()
                }
            }
        }
    }
}
