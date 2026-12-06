import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Shapes

// What the stage shows for a file with no picture (music): the sound drawn live, five ways.
// The levels are 16 bands from 40 Hz to 16 kHz (MpvVideo.bands, audio.bands_filter), 30 a second, in step with
// what is heard. They are eased on every display frame (quick up, slow down: what makes it feel musical), with an
// auto gain so quiet music still moves. Tuned like Desktop Deck's sound panel (same palette, same easing).
//   spectrum  32 bars with resting, then falling peak caps
//   waveform  the loudness of the last 3 seconds, mirrored: bass above the line, treble below
//   sine      three strings (bass, mid, treble) and their twins over a neon floor
//   ring      64 rays around a heart that beats with the bass, bass at the top
//   terrain   the spectrum of the last 2 seconds as ridges going into the distance
Item {
    id: viz
    property var mpv
    property string mode: "spectrum"
    property bool chrome: true            // the mode picker shows with the player's controls
    property string cover: ""             // the playing track's cover (file: URL): Ring shows it in its heart
    signal picked(string mode)

    readonly property var modes: [
        { id: "spectrum", icon: "vizBars", name: qsTr("Spectrum") },
        { id: "waveform", icon: "vizWave", name: qsTr("Waveform") },
        { id: "sine", icon: "vizSine", name: qsTr("Sine wave") },
        { id: "ring", icon: "vizRing", name: qsTr("Ring") },
        { id: "terrain", icon: "vizTerrain", name: qsTr("Terrain") }
    ]

    // ---------------------------------------------------------------- levels
    readonly property int nb: 32             // the 16 bands, interpolated
    readonly property int waveLen: 90        // 3 s of loudness at 30 a second
    readonly property int rowsLen: 28        // terrain rows, one every 70 ms
    // eased state, changed in place every frame (not bound to anything: only the canvas reads it)
    property var st: ({ target: [], shown: [], peak: [], rest: [], lows: [], highs: [], rows: [],
                        ref: 0.3, rowClock: 0, quiet: 0 })
    property real bass: 0
    property real mid: 0
    property real treble: 0
    property real phase: 0
    property real paintClock: 0

    // a smooth curve through the values: x in 0..n-1 (Catmull-Rom)
    function at(a, x) {
        const n = a.length
        if (!n) return 0
        x = Math.max(0, Math.min(n - 1, x))
        const i = Math.floor(x), t = x - i
        const p0 = a[Math.max(0, i - 1)], p1 = a[i], p2 = a[Math.min(n - 1, i + 1)], p3 = a[Math.min(n - 1, i + 2)]
        const v = 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t * t * t)
        return Math.max(0, Math.min(1, v))
    }
    function mean(a, from, to) {
        let s = 0
        for (let i = from; i < to; i++) s += a[i] || 0
        return s / Math.max(1, to - from)
    }
    function ease(cur, target, dt, up, down) {
        return cur + (target - cur) * (1 - Math.exp(-(target > cur ? up : down) * dt))
    }

    // new levels from mpv (30 a second): the target the drawing eases towards
    Connections {
        target: viz.mpv
        function onBandsChanged() {
            const raw = viz.mpv ? viz.mpv.bands : []
            const t = []
            for (let i = 0; i < viz.nb; i++) t.push(raw.length ? viz.at(raw, i / (viz.nb - 1) * (raw.length - 1)) : 0)
            viz.st.target = t
            const s = viz.st
            s.lows.push(Math.max(viz.mean(t, 0, 11), 0.5 * viz.mean(t, 11, 22)))
            s.highs.push(Math.max(viz.mean(t, 22, 32), 0.5 * viz.mean(t, 11, 22)))
            if (s.lows.length > viz.waveLen) { s.lows.shift(); s.highs.shift() }
        }
    }

    // every display frame: ease, then repaint (at most ~60 times a second)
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
        let moving = loud > 0.01
        for (let i = 0; i < n; i++) {
            const v = Math.min(1, (s.target[i] || 0) * gain)
            s.shown[i] = ease(s.shown[i], v, dt, 28, 9)
            if (s.shown[i] >= s.peak[i]) { s.peak[i] = s.shown[i]; s.rest[i] = 0.35 }         // the cap rests, then falls
            else if (s.rest[i] > 0) s.rest[i] -= dt
            else s.peak[i] = Math.max(s.shown[i], s.peak[i] - 0.7 * dt)
            if (s.shown[i] > 0.005 || s.peak[i] > 0.005) moving = true
        }
        bass = ease(bass, mean(s.shown, 0, 11), dt, 18, 5)
        mid = ease(mid, mean(s.shown, 11, 22), dt, 18, 5)
        treble = ease(treble, mean(s.shown, 22, 32), dt, 18, 5)
        phase += dt * (0.6 + 2.2 * Math.max(bass, mid, treble))
        s.rowClock += dt
        if (s.rowClock >= 0.07) {                // a terrain row every 70 ms
            s.rowClock = 0
            s.rows.push(s.shown.slice())
            if (s.rows.length > rowsLen) s.rows.shift()
        }
        // in silence draw a last frame, then rest
        s.quiet = moving ? 0 : s.quiet + dt
        paintClock += dt
        if (paintClock >= 1 / 62 && s.quiet < 1) {
            paintClock = 0
            canvas.requestPaint()
        }
    }

    // the palette, low pitch to high (and old to new): violet, blue, cyan, mint
    readonly property var ramp: [[0, [139, 92, 255]], [0.34, [91, 140, 255]], [0.68, [34, 211, 238]], [1, [61, 220, 132]]]
    function rgb(t) {
        t = Math.max(0, Math.min(1, t))
        let i = 0
        while (i < ramp.length - 2 && t > ramp[i + 1][0]) i++
        const a = ramp[i], b = ramp[i + 1], f = (t - a[0]) / (b[0] - a[0])
        return [a[1][0] + (b[1][0] - a[1][0]) * f, a[1][1] + (b[1][1] - a[1][1]) * f, a[1][2] + (b[1][2] - a[1][2]) * f]
    }
    function hue(t, alpha, white) {       // white: 0..1 mixed towards white
        const c = rgb(t), w = white || 0
        return "rgba(" + Math.round(c[0] + (255 - c[0]) * w) + "," + Math.round(c[1] + (255 - c[1]) * w) + ","
            + Math.round(c[2] + (255 - c[2]) * w) + "," + alpha + ")"
    }
    function rampGradient(ctx, x0, y0, x1, y1, alpha, fadeIn) {
        const g = ctx.createLinearGradient(x0, y0, x1, y1)
        for (const r of ramp) g.addColorStop(r[0], hue(r[0], fadeIn && r[0] === 0 ? 0 : alpha))
        return g
    }
    // where a frequency sits along the bands (0..1)
    function freqU(f) { return Math.log(f / 40) / Math.log(400) }

    // ---------------------------------------------------------------- the stage
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#07080D" }
            GradientStop { position: 0.6; color: "#0A0C16" }
            GradientStop { position: 1; color: "#05060A" }
        }
    }
    Shape {      // a soft glow behind it all that swells with the bass (fills the stage: no edge to see)
        anchors.fill: parent
        opacity: 0.35 + 0.65 * viz.bass
        ShapePath {
            strokeColor: "transparent"
            fillGradient: RadialGradient {
                centerX: viz.width / 2; centerY: viz.height / 2; centerRadius: Math.max(viz.width, viz.height) * 0.62
                focalX: centerX; focalY: centerY
                GradientStop { position: 0; color: Qt.rgba(0.27, 0.22, 0.67, 0.30) }
                GradientStop { position: 1; color: "transparent" }
            }
            startX: 0; startY: 0
            PathLine { x: viz.width; y: 0 }
            PathLine { x: viz.width; y: viz.height }
            PathLine { x: 0; y: viz.height }
            PathLine { x: 0; y: 0 }
        }
    }

    // the cover's size, to crop it square; the canvas draws it from its own copy (loadImage)
    Image { id: coverSize; visible: false; source: viz.cover; asynchronous: true }
    onCoverChanged: {
        if (cover) canvas.loadImage(cover)
        canvas.requestPaint()
    }

    Canvas {
        id: canvas
        anchors.fill: parent       // drawn inside margins, but the canvas covers it all (no visible edge)
        onImageLoaded: requestPaint()
        readonly property real cw: width - 72
        readonly property real ch: height - 92
        renderTarget: Canvas.FramebufferObject
        renderStrategy: Canvas.Cooperative
        onCwChanged: requestPaint()
        onChChanged: requestPaint()

        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            if (cw < 40 || ch < 40) return
            ctx.translate(36, 64)
            switch (viz.mode) {
            case "waveform": drawWave(ctx); break
            case "sine": drawSine(ctx); break
            case "ring": drawRing(ctx); break
            case "terrain": drawTerrain(ctx); break
            default: drawBars(ctx)
            }
        }

        function axis(ctx, y, x0, w) {
            ctx.font = "11px 'Cascadia Mono', Consolas, monospace"
            ctx.fillStyle = "rgba(156,164,179,0.75)"
            ctx.textAlign = "center"
            for (const m of [[40, "40"], [150, "150"], [600, "600"], [2500, "2.5k"], [16000, "16k"]]) {
                const x = x0 + viz.freqU(m[0]) * w
                ctx.fillText(m[1], Math.max(12, Math.min(cw - 12, x)), y)
            }
        }
        // a smooth line through points, through the midpoints (no corners)
        function curve(ctx, pts, joined) {
            if (joined) ctx.lineTo(pts[0][0], pts[0][1]); else ctx.moveTo(pts[0][0], pts[0][1])
            for (let i = 1; i < pts.length - 1; i++)
                ctx.quadraticCurveTo(pts[i][0], pts[i][1], (pts[i][0] + pts[i + 1][0]) / 2, (pts[i][1] + pts[i + 1][1]) / 2)
            const l = pts[pts.length - 1]
            ctx.lineTo(l[0], l[1])
        }

        function drawBars(ctx) {
            const s = viz.st, n = viz.nb
            const base = ch * 0.86, room = base - ch * 0.04
            const slot = cw / n, bw = slot * 0.74, r = Math.min(bw / 2, 5)
            for (let pass = 0; pass < 2; pass++) {          // a glow under the tops, then the bars
                for (let i = 0; i < n; i++) {
                    const t = i / (n - 1), x = i * slot + (slot - bw) / 2
                    const h = Math.max(3, (s.shown[i] || 0) * room), top = base - h
                    if (pass === 0) {
                        if (h < 12) continue
                        const g = ctx.createRadialGradient(x + bw / 2, top + 4, 0, x + bw / 2, top + 4, bw * 1.3)
                        g.addColorStop(0, viz.hue(t, 0.30)); g.addColorStop(1, viz.hue(t, 0))
                        ctx.fillStyle = g
                        ctx.fillRect(x - bw, top - bw, bw * 3, bw * 2.6)
                        continue
                    }
                    const g = ctx.createLinearGradient(0, base, 0, top)
                    g.addColorStop(0, viz.hue(t, 0.22)); g.addColorStop(0.7, viz.hue(t, 0.72)); g.addColorStop(1, viz.hue(t, 1, 0.45))
                    ctx.fillStyle = g
                    ctx.beginPath()
                    ctx.moveTo(x, base); ctx.lineTo(x, top + r)
                    ctx.arcTo(x, top, x + r, top, r); ctx.lineTo(x + bw - r, top)
                    ctx.arcTo(x + bw, top, x + bw, top + r, r); ctx.lineTo(x + bw, base)
                    ctx.closePath(); ctx.fill()
                    const pk = base - (s.peak[i] || 0) * room - 6
                    ctx.fillStyle = viz.hue(t, 0.95, 0.55)
                    ctx.fillRect(x, pk, bw, 2)
                }
            }
            axis(ctx, ch - 4, slot / 2, cw - slot)
        }

        function drawWave(ctx) {
            const s = viz.st, mid = ch * 0.48, n = viz.waveLen
            if (s.lows.length < 3) return
            let top = 0.3
            for (let i = 0; i < s.lows.length; i++) top = Math.max(top, s.lows[i], s.highs[i])
            const amp = ch * 0.42 * Math.max(1, Math.min(3, 0.92 / top))
            const sm = (a, i) => (2 * a[i] + (a[i - 1] ?? a[i]) + (a[i + 1] ?? a[i])) / 4     // 1-2-1 smoothing
            const x0 = cw - (s.lows.length - 1) / (n - 1) * cw
            let up = [], dn = []
            for (let i = 0; i < s.lows.length; i++) {
                const x = x0 + i / (n - 1) * cw
                up.push([x, mid - Math.min(1.05, sm(s.lows, i)) * amp])
                dn.push([x, mid + Math.min(1.05, sm(s.highs, i)) * amp])
            }
            for (const side of [up, dn]) {
                ctx.beginPath()
                ctx.moveTo(side[0][0], mid)
                curve(ctx, side, true)
                ctx.lineTo(side[side.length - 1][0], mid)
                ctx.closePath()
                ctx.fillStyle = viz.rampGradient(ctx, 0, 0, cw, 0, 0.32, true)
                ctx.fill()
                for (const w of [[6, 0.12], [3, 0.25], [1.5, 1]]) {         // glow, then the edge
                    ctx.beginPath(); curve(ctx, side)
                    ctx.lineWidth = w[0]; ctx.strokeStyle = viz.rampGradient(ctx, 0, 0, cw, 0, w[1], true); ctx.stroke()
                }
            }
            ctx.fillStyle = "rgba(255,255,255,0.08)"
            ctx.fillRect(0, mid - 0.5, cw, 1)
            for (const w of [[10, 0.10], [5, 0.22], [2, 1]]) {              // "now", glowing
                ctx.fillStyle = viz.hue(1, w[1])
                ctx.fillRect(cw - w[0] / 2 - 1, mid - amp * 0.9, w[0], amp * 1.8)
            }
            ctx.font = "11px 'Cascadia Mono', Consolas, monospace"
            ctx.fillStyle = "rgba(156,164,179,0.75)"
            ctx.textAlign = "left"; ctx.fillText("-3 s", 0, ch - 4)
            ctx.textAlign = "right"; ctx.fillText("0", cw, ch - 4)
        }

        function drawSine(ctx) {
            const cx = cw / 2, horizon = ch * 0.56, ph = viz.phase
            // the floor: lines to a vanishing point, rows drifting towards the eye
            ctx.lineWidth = 1
            for (let i = -14; i <= 14; i++) {
                ctx.strokeStyle = "rgba(34,211,238," + (0.16 - Math.abs(i) * 0.008).toFixed(3) + ")"
                ctx.beginPath(); ctx.moveTo(cx + i * cw * 0.01, horizon); ctx.lineTo(cx + i * cw * 0.14, ch); ctx.stroke()
            }
            for (let j = 0; j < 12; j++) {
                const t = (j + (ph * 0.5) % 1) / 12
                const y = horizon + (ch - horizon) * t * t
                ctx.strokeStyle = "rgba(34,211,238," + (0.03 + 0.16 * t).toFixed(3) + ")"
                ctx.beginPath(); ctx.moveTo(cx - cw * (0.12 + 0.5 * t), y); ctx.lineTo(cx + cw * (0.12 + 0.5 * t), y); ctx.stroke()
            }
            // specks in layers that brighten with the music
            const loud = Math.max(viz.bass, viz.mid, viz.treble)
            for (let k = 0; k < 60; k++) {
                const layer = k % 6, sx = ((k * 97.13 + ph * (2 + layer) * 3) % 1000) / 1000 * cw
                const sy = (k * 61.7 % 1000) / 1000 * horizon * 0.95
                const a = (0.08 + 0.10 * layer / 5 + 0.5 * loud * (0.5 + 0.5 * Math.sin(ph * 3 + k))).toFixed(3)
                ctx.fillStyle = "rgba(170,185,255," + a + ")"
                ctx.fillRect(sx, sy, 1 + layer / 3, 1 + layer / 3)
            }
            const cy = horizon - ch * 0.10, steps = Math.max(120, Math.min(260, Math.round(cw / 4)))
            const lines = [[viz.bass, 1.6, 1, 0.0], [viz.mid, 3.1, -1.7, 0.5], [viz.treble, 5.3, 2.6, 1.0]]
            const wave = (u, l, p, k) => {
                const fade = Math.pow(Math.sin(Math.PI * u), 2), x = u * k * 2 * Math.PI
                return fade * (0.78 * Math.sin(x + p) + 0.22 * Math.sin(2.3 * x - 1.4 * p))
            }
            // hair lines around them first, slow and faint
            for (let j = 0; j < 12; j++) {
                const L = lines[j % 3], amp = ch * 0.26 * (0.06 + L[0]) * (0.35 + 0.05 * j)
                const p = ph * (0.7 + 0.14 * j) * (j % 2 ? -1 : 1) + j
                ctx.beginPath()
                for (let i = 0; i <= steps; i++) {
                    const u = i / steps, y = cy + amp * wave(u, L, p, L[1] * (0.8 + 0.04 * j))
                    if (i === 0) ctx.moveTo(u * cw, y); else ctx.lineTo(u * cw, y)
                }
                ctx.lineWidth = 0.6 + (j % 3) * 0.2
                ctx.strokeStyle = viz.hue(L[3], 0.18)
                ctx.stroke()
            }
            for (const L of lines) {
                for (const twin of [true, false]) {
                    const amp = ch * 0.30 * (0.08 + L[0]) * (twin ? 0.55 : 1)
                    const p = twin ? -ph * L[2] * 0.6 : ph * L[2]
                    let pts = []
                    for (let i = 0; i <= steps; i++) {
                        const u = i / steps
                        pts.push([u * cw, cy + amp * wave(u, L, p, L[1])])
                    }
                    if (!twin) {                       // a 10 % fill to the middle line
                        ctx.beginPath(); ctx.moveTo(0, cy)
                        for (const q of pts) ctx.lineTo(q[0], q[1])
                        ctx.lineTo(cw, cy); ctx.closePath()
                        ctx.fillStyle = viz.hue(L[3], 0.10); ctx.fill()
                    }
                    for (const w of (twin ? [[1, 0.35]] : [[7, 0.10], [3.5, 0.22], [2, 1]])) {
                        ctx.beginPath()
                        for (let i = 0; i < pts.length; i++) if (i === 0) ctx.moveTo(pts[i][0], pts[i][1]); else ctx.lineTo(pts[i][0], pts[i][1])
                        ctx.lineWidth = w[0]; ctx.strokeStyle = viz.hue(L[3], w[1]); ctx.stroke()
                    }
                }
            }
            // the legend
            ctx.font = "12px 'Segoe UI', sans-serif"
            ctx.textAlign = "left"
            const names = [qsTr("Bass"), qsTr("Mid"), qsTr("Treble")]
            let lx = cx - 120
            for (let i = 0; i < 3; i++) {
                ctx.fillStyle = viz.hue(lines[i][3], 1)
                ctx.beginPath(); ctx.arc(lx, ch - 8, 4, 0, 2 * Math.PI); ctx.fill()
                ctx.fillStyle = "rgba(200,206,220,0.85)"
                ctx.fillText(names[i], lx + 10, ch - 4)
                lx += 90
            }
        }

        function drawRing(ctx) {
            const s = viz.st, cx = cw / 2, cy = ch * 0.5, half = Math.min(cw, ch) / 2
            const R = half * (0.36 + 0.07 * viz.bass), n = 64, rot = viz.phase * 0.08
            // faint rings going outwards
            for (let k = 0; k < 3; k++) {
                const f = (viz.phase * 0.25 + k / 3) % 1
                ctx.strokeStyle = "rgba(91,140,255," + (0.16 * (1 - f)).toFixed(3) + ")"
                ctx.lineWidth = 1.2
                ctx.beginPath(); ctx.arc(cx, cy, R + f * half * 0.7, 0, 2 * Math.PI); ctx.stroke()
            }
            ctx.lineCap = "round"
            for (let pass = 0; pass < 2; pass++) {
                for (let i = 0; i < n; i++) {
                    const m = i < n / 2 ? i / (n / 2 - 1) : (n - 1 - i) / (n / 2 - 1)    // bass at the top, mirrored
                    const v = viz.at(s.shown, m * (viz.nb - 1))
                    const len = 4 + v * half * 0.55
                    const a = rot - Math.PI / 2 + (i + 0.5) / n * 2 * Math.PI
                    const ca = Math.cos(a), sa = Math.sin(a), r0 = R + 10
                    ctx.strokeStyle = viz.hue(m, pass ? 0.95 : 0.18)
                    ctx.lineWidth = pass ? Math.max(2.5, 2 * Math.PI * R / n * 0.42) : Math.max(8, 2 * Math.PI * R / n * 0.9)
                    ctx.beginPath(); ctx.moveTo(cx + ca * r0, cy + sa * r0); ctx.lineTo(cx + ca * (r0 + len), cy + sa * (r0 + len)); ctx.stroke()
                    if (pass) {
                        ctx.fillStyle = viz.hue(m, 0.8, 0.4)
                        ctx.beginPath(); ctx.arc(cx + ca * (r0 + len + 9), cy + sa * (r0 + len + 9), 2, 0, 2 * Math.PI); ctx.fill()
                    }
                }
            }
            const g = ctx.createRadialGradient(cx, cy, 0, cx, cy, R)
            g.addColorStop(0, "rgba(139,92,255," + (0.25 + 0.5 * viz.bass).toFixed(3) + ")")
            g.addColorStop(0.7, "rgba(40,40,110,0.85)")
            g.addColorStop(1, "rgba(14,16,40,0.95)")
            ctx.fillStyle = g
            ctx.beginPath(); ctx.arc(cx, cy, R, 0, 2 * Math.PI); ctx.fill()
            const iw = coverSize.implicitWidth, ih = coverSize.implicitHeight
            if (viz.cover && iw > 0 && ih > 0 && isImageLoaded(viz.cover)) {
                // the cover in the heart, cropped square, beating with it; darker at the edge so the rim stays crisp
                const side = Math.min(iw, ih)
                ctx.save()
                ctx.beginPath(); ctx.arc(cx, cy, R, 0, 2 * Math.PI); ctx.closePath(); ctx.clip()
                ctx.drawImage(viz.cover, (iw - side) / 2, (ih - side) / 2, side, side, cx - R, cy - R, 2 * R, 2 * R)
                const v = ctx.createRadialGradient(cx, cy, R * 0.55, cx, cy, R)
                v.addColorStop(0, "rgba(14,16,40,0)")
                v.addColorStop(1, "rgba(14,16,40," + (0.55 - 0.25 * viz.bass).toFixed(3) + ")")
                ctx.fillStyle = v
                ctx.fillRect(cx - R, cy - R, 2 * R, 2 * R)
                ctx.restore()
            }
            for (const w of [[7, 0.18], [1.8, 1]]) {           // the rim: a glow, then sharp
                ctx.lineWidth = w[0]
                ctx.strokeStyle = viz.rampGradient(ctx, cx - R, cy - R, cx + R, cy + R, w[1])
                ctx.beginPath(); ctx.arc(cx, cy, R, 0, 2 * Math.PI); ctx.stroke()
            }
        }

        function drawTerrain(ctx) {
            const rows = viz.st.rows, n = rows.length
            if (!n) return
            const near = ch * 0.92, far = ch * 0.10, pts = 64
            for (let j = 0; j < n; j++) {            // far to near; each row hides what is behind it
                const d = (n - 1 - j) / Math.max(1, viz.rowsLen - 1)
                const sc = 1 - 0.58 * d
                const y0 = near - (near - far) * (1 - Math.pow(1 - d, 1.6))
                const row = rows[j]
                let line = []
                for (let i = 0; i <= pts; i++) {
                    const u = i / pts
                    line.push([cw / 2 + (u - 0.5) * 1.04 * cw * sc * 0.96, y0 - viz.at(row, u * (viz.nb - 1)) * 0.5 * ch * sc])
                }
                ctx.beginPath()
                ctx.moveTo(line[0][0], y0 + 1)
                curve(ctx, line, true)
                ctx.lineTo(line[pts][0], y0 + 1)
                ctx.closePath()
                ctx.fillStyle = "#080A12"
                ctx.fill()
                const a = Math.pow(1 - d, 1.2).toFixed(3)
                ctx.beginPath(); curve(ctx, line)
                ctx.lineWidth = d === 0 ? 2 : 1.3
                ctx.strokeStyle = viz.rampGradient(ctx, line[0][0], 0, line[pts][0], 0, a)
                ctx.stroke()
            }
            axis(ctx, ch - 4, cw * 0.02, cw * 0.96)
        }
    }

    // ---------------------------------------------------------------- the picker
    Rectangle {
        id: picker
        anchors { top: parent.top; topMargin: 16; horizontalCenter: parent.horizontalCenter }
        width: pickRow.implicitWidth + 10; height: 38; radius: 12
        color: Qt.rgba(0.08, 0.10, 0.14, 0.82)
        border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.08)
        opacity: viz.chrome ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 200 } }

        Row {
            id: pickRow
            anchors.centerIn: parent
            spacing: 4
            Repeater {
                model: viz.modes
                delegate: Rectangle {
                    id: chip
                    required property var modelData
                    readonly property bool on: viz.mode === modelData.id
                    width: chipRow.implicitWidth + 18; height: 28; radius: 8
                    color: on ? Qt.rgba(0.36, 0.39, 0.90, 0.28) : chipMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.06) : "transparent"
                    border.width: on ? 1 : 0; border.color: Qt.rgba(0.55, 0.58, 1, 0.55)
                    Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: modelData.name
                    Accessible.checked: on
                    Row {
                        id: chipRow
                        anchors.centerIn: parent
                        spacing: 6
                        Icon { name: chip.modelData.icon; size: 15; stroke: 1.9; color: chip.on ? "#C7CBFF" : "#9CA4B3"; anchors.verticalCenter: parent.verticalCenter }
                        Text {
                            visible: chip.on
                            text: chip.modelData.name
                            color: "#E4E6FF"; font.pixelSize: 13; font.weight: Font.DemiBold
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                    MouseArea {
                        id: chipMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: viz.picked(chip.modelData.id)
                    }
                    ToolTip.visible: chipMouse.containsMouse && !chip.on
                    ToolTip.text: modelData.name
                    ToolTip.delay: 400
                }
            }
        }
    }

    onModeChanged: { st.quiet = 0; canvas.requestPaint() }
}
