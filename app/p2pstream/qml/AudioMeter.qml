import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// The player bar's sound panel, drawn like a HUD: a round speaker scope (each channel is a beam at its ITU-R BS.775
// angle that grows with its level, the sub is the pulsing core, a radar sweep turns while it plays), the audio system
// with its channel layout, and a neon ribbon of the last few seconds: the left side above the line, the right below.
// The levels are the content's own (before the volume slider), from mpv's astats filter (audio.py).
Item {
    id: meter
    property var mpv
    property color ink: Theme.text
    property color dimInk: Theme.dim
    property bool onVideo: false          // fullscreen: drawn over the picture

    readonly property var info: mpv ? mpv.audioInfo : ({})
    readonly property bool hasSound: !!(info && info.system)
    // the picture comes first (VideoBadge): it stays while the sound panel has room for its scope and text,
    // then the sound keeps the space (narrow bars drop the wave, then the text, then the picture)
    signal videoClicked()
    readonly property var vinfo: mpv ? mpv.videoInfo : ({})
    readonly property bool hasVideo: !!(vinfo && vinfo.label)
    readonly property bool showVideo: hasVideo && width >= (hasSound ? 360 : 0)
    readonly property real videoSpace: showVideo ? vbadge.implicitWidth + 25 : 0
    readonly property real soundWidth: width - videoSpace
    readonly property bool showWave: soundWidth >= 300
    readonly property bool showText: soundWidth >= 170
    readonly property bool showMap: soundWidth >= 88
    clip: true
    implicitHeight: 48

    // the neon palette, front to back (the same as the Atmos chip)
    readonly property color cyan: "#38BDF8"
    readonly property color violet: "#8B93FF"
    readonly property color magenta: "#E879F9"
    function tone(t, a) {        // 0 = cyan, 0.5 = violet, 1 = magenta
        const p = t < 0.5 ? [cyan, violet, t * 2] : [violet, magenta, (t - 0.5) * 2]
        const f = Math.max(0, Math.min(1, p[2]))
        return Qt.rgba(p[0].r + (p[1].r - p[0].r) * f, p[0].g + (p[1].g - p[0].g) * f,
                       p[0].b + (p[1].b - p[0].b) * f, a)
    }

    // which channels feed the ribbon's left (top) and right (bottom) half; the centre feeds both
    readonly property var sides: {
        const ids = info.speakers || []
        const L = ["fl", "flc", "wl", "sl", "sdl", "bl", "tfl", "tbl"], R = ["fr", "frc", "wr", "sr", "sdr", "br", "tfr", "tbr"]
        const C = ["fc", "bc", "tc", "tfc", "tbc"]
        let l = [], r = []
        ids.forEach((s, i) => {
            if (L.indexOf(s) >= 0 || C.indexOf(s) >= 0) l.push(i)
            if (R.indexOf(s) >= 0 || C.indexOf(s) >= 0) r.push(i)
        })
        return { l: l, r: r, stereo: l.length > 0 && r.length > 0 && l.join() !== r.join() }
    }

    // the ribbon's history: one [left, right] level per meter tick (30 a second), newest on the right.
    // Drawn with auto range, like a scope's: the quietest and loudest moments on screen span the ribbon's height,
    // so a film that is loud all the way through still moves (the range never shrinks below 0.25, so hiss stays small)
    readonly property int samples: Math.max(40, Math.min(150, Math.round(wave.width / 3.5)))
    property var history: []
    property int ticks: 0
    function sideLevel(idx, all) {
        if (!idx.length) return meter.mpv.level
        let v = 0
        for (const i of idx) v = Math.max(v, i < all.length ? all[i] : 0)
        return v
    }
    function push() {
        const on = meter.mpv.meterOn
        const all = meter.mpv.levels
        const l = on ? sideLevel(sides.l, all) : 0, r = on ? sideLevel(sides.r, all) : 0
        let h = history.slice(-(samples - 1))
        while (h.length < samples - 1) h.unshift([0, 0])
        h.push([l, r])
        history = h
        ticks++
        if (showWave) wave.requestPaint()
    }
    Connections {
        target: meter.mpv
        enabled: meter.visible && meter.hasSound
        function onLevelsChanged() {
            meter.push()
            scope.requestPaint()
        }
    }

    function familyColor(f) {
        return f === "dolby" ? (onVideo ? "white" : Theme.text)
             : f === "dts" ? "#F5A524"
             : f === "lossless" ? Theme.green
             : Theme.accent
    }
    function detail() {
        let parts = []
        if (info.rate) parts.push((info.rate / 1000).toFixed(info.rate % 1000 ? 1 : 0) + " kHz")
        if (info.bitrate) parts.push(Math.round(info.bitrate / 1000) + " kb/s")
        return parts.join("  ·  ")
    }
    function levelOf(i) {
        const l = mpv ? mpv.levels : []
        return i < l.length ? l[i] : 0
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 10
        spacing: 12
        visible: (meter.hasSound && meter.showMap) || meter.showVideo

        VideoBadge {
            id: vbadge
            visible: meter.showVideo
            Layout.alignment: Qt.AlignVCenter
            info: meter.vinfo
            ink: meter.ink
            dimInk: meter.dimInk
            onVideo: meter.onVideo
            onClicked: meter.videoClicked()
        }
        Rectangle {      // between the picture and the sound
            visible: meter.showVideo && meter.hasSound
            Layout.preferredWidth: 1
            Layout.preferredHeight: 30
            Layout.alignment: Qt.AlignVCenter
            color: Qt.alpha(meter.dimInk, 0.25)
        }

        // ---- the speaker scope: the room seen from above, the screen at the top, you in the middle
        Canvas {
            id: scope
            visible: meter.hasSound && meter.showMap
            Layout.preferredWidth: 44
            Layout.preferredHeight: 44
            Layout.alignment: Qt.AlignVCenter
            Accessible.name: qsTr("Speakers: %1").arg((meter.info.labels || []).join(", "))
            renderStrategy: Canvas.Cooperative
            // [angle in degrees, 0 = straight ahead, clockwise]
            readonly property var place: ({
                fc: 0, fl: -30, fr: 30, flc: -15, frc: 15, wl: -60, wr: 60, sl: -105, sr: 105,
                sdl: -125, sdr: 125, bl: -145, br: 145, bc: 180,
                tfl: -45, tfr: 45, tfc: 0, tbl: -135, tbr: 135, tbc: 180
            })
            property var infoSeen: meter.info
            onInfoSeenChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                const cx = width / 2, cy = height / 2, R = Math.min(cx, cy) - 1
                const dim = meter.dimInk
                const ids = meter.info.speakers || []
                const live = meter.mpv && meter.mpv.meterOn
                const ray = (deg, r) => [cx + r * Math.sin(deg * Math.PI / 180), cy - r * Math.cos(deg * Math.PI / 180)]
                const arc = (r, a0, a1) => {          // degrees, 0 = up, clockwise
                    ctx.beginPath()
                    ctx.arc(cx, cy, r, (a0 - 90) * Math.PI / 180, (a1 - 90) * Math.PI / 180, false)
                }

                // the scope: an outer ring, a dotted range ring, a faint crosshair, the screen as a bright arc on top
                ctx.lineWidth = 1
                ctx.strokeStyle = Qt.alpha(dim, 0.25)
                arc(R - 0.5, 0, 360); ctx.stroke()
                ctx.strokeStyle = Qt.alpha(dim, 0.22)
                for (let a = 0; a < 360; a += 15) { arc(R * 0.6, a, a + 5); ctx.stroke() }
                ctx.fillStyle = Qt.alpha(dim, 0.1)
                ctx.fillRect(cx - R + 3, cy - 0.5, 2 * R - 6, 1)
                ctx.fillRect(cx - 0.5, cy - R + 3, 1, 2 * R - 6)

                // the radar sweep turns while sound comes in: a fading wedge behind a bright leading line
                if (live) {
                    const turn = (Date.now() % 3000) / 3000 * 360
                    for (let k = 0; k < 10; k++) {
                        ctx.fillStyle = Qt.alpha(meter.cyan, 0.22 * Math.pow(1 - k / 10, 1.6))
                        ctx.beginPath(); ctx.moveTo(cx, cy)
                        ctx.arc(cx, cy, R - 1.5, (turn - (k + 1) * 6 - 90) * Math.PI / 180, (turn - k * 6 - 90) * Math.PI / 180, false)
                        ctx.closePath(); ctx.fill()
                    }
                    const tip = ray(turn, R - 1.5)
                    ctx.lineWidth = 1
                    ctx.strokeStyle = Qt.alpha(meter.cyan, 0.6)
                    ctx.beginPath(); ctx.moveTo(cx, cy); ctx.lineTo(tip[0], tip[1]); ctx.stroke()
                }
                ctx.lineWidth = 2; ctx.lineCap = "round"
                ctx.strokeStyle = Qt.alpha(meter.cyan, 0.9)
                arc(R - 0.5, -22, 22); ctx.stroke()

                const known = ids.length && ids.indexOf("") < 0
                const has = (s) => ids.indexOf(s) >= 0
                // a 5.1 skeleton the track doesn't use: dim stubs, so stereo reads as "L and R only"
                if (known) {
                    let ghosts = ["fl", "fr", "fc"]
                    if (!has("bl")) ghosts.push("sl")
                    if (!has("br")) ghosts.push("sr")
                    ctx.lineWidth = 2.5
                    ctx.strokeStyle = Qt.alpha(dim, 0.28)
                    for (const g of ghosts) {
                        if (has(g)) continue
                        const p = ray(place[g], 9.5), q = ray(place[g], 11)
                        ctx.beginPath(); ctx.moveTo(p[0], p[1]); ctx.lineTo(q[0], q[1]); ctx.stroke()
                    }
                }

                // each channel: a beam from the listener ring outwards, as long as it is loud
                let lfe = -1
                ids.forEach((s, i) => {
                    const lv = meter.levelOf(i)
                    if (s.startsWith("lfe")) { lfe = Math.max(lfe, lv); return }
                    if (s.startsWith("t")) {               // height: an arc just around you, magenta like Atmos
                        const a = s === "tc" ? null : place[s]
                        ctx.lineWidth = 2
                        ctx.strokeStyle = Qt.alpha(meter.magenta, 0.4 + 0.6 * lv)
                        if (a === null) arc(6.5, 0, 360)
                        else arc(6.5, a - 22, a + 22)
                        ctx.stroke()
                        return
                    }
                    const a = known && place[s] !== undefined ? place[s] : (ids.length > 1 ? i * 360 / ids.length : 0)
                    const col = meter.tone(Math.abs(((a + 540) % 360) - 180) / 180, 1)
                    const p = ray(a, 9.5), q = ray(a, 11 + lv * (R - 15))
                    ctx.beginPath(); ctx.moveTo(p[0], p[1]); ctx.lineTo(q[0], q[1])
                    ctx.lineWidth = 6                           // glow
                    ctx.strokeStyle = Qt.alpha(col, 0.18 * (0.3 + lv))
                    ctx.stroke()
                    ctx.lineWidth = 2.6                         // beam
                    ctx.strokeStyle = Qt.alpha(col, 0.45 + 0.55 * lv)
                    ctx.stroke()
                })

                // the core: you, pulsing with the sub when the track has one
                if (lfe >= 0) {
                    const g = ctx.createRadialGradient(cx, cy, 0, cx, cy, 4 + lfe * 6)
                    g.addColorStop(0, Qt.alpha(meter.violet, 0.55 * (0.3 + lfe)))
                    g.addColorStop(1, Qt.alpha(meter.violet, 0))
                    ctx.fillStyle = g
                    ctx.beginPath(); ctx.arc(cx, cy, 4 + lfe * 6, 0, Math.PI * 2); ctx.fill()
                    ctx.fillStyle = Qt.alpha(meter.violet, 0.6 + 0.4 * lfe)
                    ctx.beginPath(); ctx.arc(cx, cy, 2 + lfe * 1.6, 0, Math.PI * 2); ctx.fill()
                } else {
                    ctx.lineWidth = 1.2
                    ctx.strokeStyle = Qt.alpha(dim, 0.7)
                    ctx.beginPath(); ctx.arc(cx, cy, 2.5, 0, Math.PI * 2); ctx.stroke()
                }
            }
            HoverHandler { id: scopeHover }
            ToolTip.visible: scopeHover.hovered
            ToolTip.delay: 300
            ToolTip.text: (meter.info.labels || []).join("  ")
        }

        // ---- the audio system, then the layout as a tag and the rate · bitrate
        ColumnLayout {
            visible: meter.hasSound && meter.showText
            Layout.alignment: Qt.AlignVCenter
            Layout.fillWidth: !meter.showWave
            Layout.minimumWidth: 0
            Layout.maximumWidth: 250
            spacing: 4
            RowLayout {
                spacing: 6
                Text {
                    Layout.maximumWidth: 200
                    text: (meter.info.system || "").toUpperCase()
                    elide: Text.ElideRight
                    font.family: Theme.font; font.pixelSize: 11; font.weight: Font.Black; font.letterSpacing: 1.6
                    color: meter.familyColor(meter.info.family)
                }
                Rectangle {      // object audio: Atmos / DTS:X
                    visible: !!meter.info.extra
                    implicitWidth: extraText.implicitWidth + 12
                    implicitHeight: 16
                    radius: 8
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: meter.cyan }
                        GradientStop { position: 0.55; color: meter.violet }
                        GradientStop { position: 1; color: meter.magenta }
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
            RowLayout {
                spacing: 8
                Rectangle {      // the layout: 5.1, 7.1, 5.1.2, STEREO, MONO
                    implicitWidth: layoutText.implicitWidth + 10
                    implicitHeight: 16
                    radius: 4
                    color: Qt.alpha(meter.cyan, 0.1)
                    border.width: 1
                    border.color: Qt.alpha(meter.cyan, 0.45)
                    Text {
                        id: layoutText
                        anchors.centerIn: parent
                        text: meter.info.layout === "1.0" ? qsTr("Mono").toUpperCase()
                            : meter.info.layout === "2.0" ? qsTr("Stereo").toUpperCase() : (meter.info.layout || "")
                        font.family: Theme.mono; font.pixelSize: 10; font.weight: Font.Bold; font.letterSpacing: 0.8
                        color: meter.onVideo ? meter.cyan : Qt.darker(meter.cyan, Theme.dark ? 1.0 : 1.35)
                    }
                }
                Text {
                    visible: meter.showWave
                    Layout.fillWidth: true
                    text: meter.detail()
                    elide: Text.ElideRight
                    font.family: Theme.mono; font.pixelSize: 10; color: meter.dimInk
                    font.features: { "tnum": 1 }
                }
            }
        }

        // ---- the ribbon: left above the line, right below, the newest at the scan head on the right
        Canvas {
            id: wave
            visible: meter.hasSound && meter.showWave
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.topMargin: 3
            Layout.bottomMargin: 3
            renderStrategy: Canvas.Cooperative
            onWidthChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                const w = width, h = height, mid = h / 2
                const data = meter.history
                const n = meter.samples
                const dim = meter.dimInk
                const step = (w - 6) / Math.max(1, n - 1)
                // the scope's grid: a centre line, two faint guides, and ticks that scroll with the sound
                ctx.fillStyle = Qt.alpha(dim, 0.28)
                ctx.fillRect(0, mid - 0.5, w, 1)
                ctx.fillStyle = Qt.alpha(dim, 0.08)
                ctx.fillRect(0, Math.round(mid - h * 0.3), w, 1)
                ctx.fillRect(0, Math.round(mid + h * 0.3), w, 1)
                const every = 15
                for (let i = n - 1 - (meter.ticks % every); i >= 0; i -= every)
                    ctx.fillRect(i * step, mid - 3, 1, 6)
                if (meter.sides.stereo) {
                    ctx.font = "bold 8px \"" + Theme.mono + "\""      // quoted: the family name has a space
                    ctx.fillStyle = Qt.alpha(dim, 0.55)
                    ctx.fillText("L", 0, 8)
                    ctx.fillText("R", 0, h - 1)
                }
                if (!data.length)
                    return

                // auto range over what is on screen (silence doesn't count, it stays on the line)
                // (the floor is the 15th percentile, not the minimum: one quiet blip must not flatten the rest)
                let vals = []
                for (const v of data)
                    for (const x of v)
                        if (x > 0) vals.push(x)
                vals.sort((a, b) => a - b)
                const hi = Math.max(vals.length ? vals[vals.length - 1] : 0, 0.3)
                const lo = Math.max(0, Math.min(vals.length ? vals[Math.floor(vals.length * 0.15)] : 0, hi - 0.25))
                const shape = (x) => x > 0 ? 0.04 + 0.96 * Math.pow(Math.max(0, Math.min(1, (x - lo) / (hi - lo))), 1.5) : 0
                const amp = mid - 2
                const xs = [], top = [], bot = []
                for (let i = 0; i < n; i++) {
                    const v = data[i] || [0, 0]
                    xs.push(i * step)
                    top.push(mid - Math.max(0.6, shape(v[0]) * amp))
                    bot.push(mid + Math.max(0.6, shape(v[1]) * amp))
                }
                const curve = (ys, back) => {        // a smooth line through the points (quadratic midpoints)
                    const idx = back ? [...Array(n).keys()].reverse() : [...Array(n).keys()]
                    for (let k = 0; k < idx.length - 1; k++) {
                        const a = idx[k], b = idx[k + 1]
                        ctx.quadraticCurveTo(xs[a], ys[a], (xs[a] + xs[b]) / 2, (ys[a] + ys[b]) / 2)
                    }
                    const last = idx[idx.length - 1]
                    ctx.lineTo(xs[last], ys[last])
                }
                const grad = (a0, a1) => {
                    const g = ctx.createLinearGradient(0, 0, w, 0)
                    g.addColorStop(0, meter.tone(0, 0))
                    g.addColorStop(0.18, meter.tone(0.1, a0))
                    g.addColorStop(0.65, meter.tone(0.5, a1))
                    g.addColorStop(1, meter.tone(1, a1))
                    return g
                }
                // the body: a soft fill between the two edges
                ctx.beginPath()
                ctx.moveTo(xs[0], top[0]); curve(top, false)
                ctx.lineTo(xs[n - 1], bot[n - 1]); curve(bot, true)
                ctx.closePath()
                ctx.fillStyle = grad(0.1, 0.22)
                ctx.fill()
                // the edges: a wide faint stroke under a thin bright one reads as neon
                for (const pass of [[4, 0.16, 0.3], [1.4, 0.75, 1]]) {
                    ctx.lineWidth = pass[0]
                    ctx.strokeStyle = grad(pass[1], pass[2])
                    for (const ys of [top, bot]) {
                        ctx.beginPath(); ctx.moveTo(xs[0], ys[0]); curve(ys, false); ctx.stroke()
                    }
                }
                // the scan head
                const hx = xs[n - 1]
                const sg = ctx.createLinearGradient(0, 0, 0, h)
                sg.addColorStop(0, meter.tone(1, 0)); sg.addColorStop(0.5, meter.tone(1, 0.5)); sg.addColorStop(1, meter.tone(1, 0))
                ctx.fillStyle = sg
                ctx.fillRect(hx - 0.5, 0, 1, h)
                for (const y of [top[n - 1], bot[n - 1]]) {
                    ctx.fillStyle = meter.tone(1, 0.3)
                    ctx.beginPath(); ctx.arc(hx, y, 4, 0, Math.PI * 2); ctx.fill()
                    ctx.fillStyle = Qt.rgba(1, 0.92, 1, 1)
                    ctx.beginPath(); ctx.arc(hx, y, 1.6, 0, Math.PI * 2); ctx.fill()
                }
            }
        }
    }
}
