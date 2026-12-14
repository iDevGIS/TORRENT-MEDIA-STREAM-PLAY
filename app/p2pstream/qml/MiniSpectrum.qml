import QtQuick

// The sound of a song on the mini player's cover (Sidebar's Now playing card): bars that rise from the bottom in
// the big visualizer's colours (violet, blue, cyan, mint), each with a cap that rests and falls, a soft glow under
// them and their reflection. `beat` (0..1, the bass) lets the card move its cover with the music.
// Levels are MpvVideo.bands (16 bands, 30 a second; PlayerPage turns spectrumOn on while it is mini with music),
// eased per display frame as in MusicVisualizer. Small (about 300 x 170), so a Canvas is cheap here.
Item {
    id: viz
    property var mpv
    property bool playing: true
    readonly property int nb: 26
    property var st: ({ target: [], shown: [], peak: [], rest: [], ref: 0.3, quiet: 0 })
    property real beat: 0
    property real clock: 0

    function at(a, x) {           // a smooth curve through the values (Catmull-Rom)
        const n = a.length
        if (!n) return 0
        x = Math.max(0, Math.min(n - 1, x))
        const i = Math.floor(x), t = x - i
        const p0 = a[Math.max(0, i - 1)], p1 = a[i], p2 = a[Math.min(n - 1, i + 1)], p3 = a[Math.min(n - 1, i + 2)]
        const v = 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t * t * t)
        return Math.max(0, Math.min(1, v))
    }
    function ease(cur, target, dt, up, down) {
        return cur + (target - cur) * (1 - Math.exp(-(target > cur ? up : down) * dt))
    }

    Connections {
        target: viz.mpv
        function onBandsChanged() {
            const raw = viz.mpv ? viz.mpv.bands : []
            const t = []
            for (let i = 0; i < viz.nb; i++) t.push(raw.length ? viz.at(raw, i / (viz.nb - 1) * (raw.length - 1)) : 0)
            viz.st.target = t
        }
    }

    FrameAnimation {
        running: viz.visible
        onTriggered: viz.frame(Math.min(0.1, frameTime))
    }
    function frame(dt) {
        const s = st, n = nb
        if (s.shown.length !== n) { s.shown = new Array(n).fill(0); s.peak = new Array(n).fill(0); s.rest = new Array(n).fill(0) }
        let loud = 0
        for (let i = 0; i < n; i++) loud = Math.max(loud, s.target[i] || 0)
        s.ref = Math.max(loud, Math.max(0.3, s.ref - 0.05 * dt))          // auto gain: quiet music is drawn larger
        const gain = Math.max(1, Math.min(3, 0.95 / s.ref))
        let moving = false, low = 0
        for (let i = 0; i < n; i++) {
            const v = viz.playing ? Math.min(1, (s.target[i] || 0) * gain) : 0
            s.shown[i] = ease(s.shown[i], v, dt, 28, 9)
            if (s.shown[i] >= s.peak[i]) { s.peak[i] = s.shown[i]; s.rest[i] = 0.35 }
            else if (s.rest[i] > 0) s.rest[i] -= dt
            else s.peak[i] = Math.max(s.shown[i], s.peak[i] - 0.7 * dt)
            if (s.shown[i] > 0.004 || s.peak[i] > 0.004) moving = true
            if (i < 8) low += s.shown[i]
        }
        beat = ease(beat, low / 8, dt, 22, 6)
        s.quiet = moving ? 0 : s.quiet + dt
        clock += dt
        if (clock >= 1 / 62 && s.quiet < 1) { clock = 0; canvas.requestPaint() }
    }

    readonly property var ramp: [[0, [139, 92, 255]], [0.34, [91, 140, 255]], [0.68, [34, 211, 238]], [1, [61, 220, 132]]]
    function rgba(t, alpha, white) {
        t = Math.max(0, Math.min(1, t))
        let i = 0
        while (i < ramp.length - 2 && t > ramp[i + 1][0]) i++
        const a = ramp[i], b = ramp[i + 1], f = (t - a[0]) / (b[0] - a[0]), w = white || 0
        const c = [0, 1, 2].map(k => { const x = a[1][k] + (b[1][k] - a[1][k]) * f; return Math.round(x + (255 - x) * w) })
        return "rgba(" + c[0] + "," + c[1] + "," + c[2] + "," + alpha + ")"
    }

    // the cover goes dark towards the bottom, so the bars read on any picture
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#00000000" }
            GradientStop { position: 0.45; color: "#22050810" }
            GradientStop { position: 1.0; color: "#d0050810" }
        }
    }

    Canvas {
        id: canvas
        anchors.fill: parent
        renderTarget: Canvas.FramebufferObject
        renderStrategy: Canvas.Cooperative
        onPaint: {
            const ctx = getContext("2d"), s = viz.st, n = viz.nb, w = width, h = height
            ctx.clearRect(0, 0, w, h)
            if (!s.shown.length) return
            const pad = 12, gap = 3
            const bw = (w - 2 * pad - gap * (n - 1)) / n
            const base = h - 20                 // the floor the bars stand on; their reflection goes under it
            const top = h * 0.52                // the tallest bar
            const r = Math.min(bw / 2, 2.5)
            // a glow under the whole line, as loud as the bass
            const g0 = base - top * 0.9, gk = (base - g0) / (h - g0)
            const glow = ctx.createLinearGradient(0, g0, 0, h)
            glow.addColorStop(0, "rgba(139,92,255,0)")
            glow.addColorStop(gk, "rgba(91,140,255," + (0.08 + 0.26 * viz.beat).toFixed(3) + ")")
            glow.addColorStop(1, "rgba(91,140,255,0)")          // and fades out under the floor: no hard line
            ctx.fillStyle = glow
            ctx.fillRect(0, g0, w, h - g0)
            for (let i = 0; i < n; i++) {
                const t = i / (n - 1), x = pad + i * (bw + gap)
                const v = Math.max(0.02, s.shown[i]), bh = v * top
                const g = ctx.createLinearGradient(0, base - bh, 0, base)
                g.addColorStop(0, viz.rgba(t, 1, 0.35))
                g.addColorStop(1, viz.rgba(t, 0.78, 0))
                ctx.fillStyle = g
                ctx.beginPath()
                ctx.moveTo(x, base)
                ctx.lineTo(x, base - bh + r)
                ctx.quadraticCurveTo(x, base - bh, x + r, base - bh)
                ctx.lineTo(x + bw - r, base - bh)
                ctx.quadraticCurveTo(x + bw, base - bh, x + bw, base - bh + r)
                ctx.lineTo(x + bw, base)
                ctx.closePath()
                ctx.fill()
                // its reflection, fading down
                const rh = Math.min(16, bh * 0.45)
                const rg = ctx.createLinearGradient(0, base + 2, 0, base + 2 + rh)
                rg.addColorStop(0, viz.rgba(t, 0.30, 0))
                rg.addColorStop(1, viz.rgba(t, 0, 0))
                ctx.fillStyle = rg
                ctx.fillRect(x, base + 2, bw, rh)
                // the cap
                const py = base - Math.max(v, s.peak[i]) * top - 3
                ctx.fillStyle = viz.rgba(t, 0.95, 0.7)
                ctx.fillRect(x, py, bw, 1.5)
            }
        }
    }
}
