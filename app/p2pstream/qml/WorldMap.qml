import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Shapes

// The Peers page's World view: where your peers are, drawn like a live network map. The land is a grid of LED dots
// with neon coasts over a faint grid of meridians and parallels (Natural Earth, Equal Earth projection, from
// backend.worldMap); countries with peers light up by how many. A curved line runs from you to every peer in its
// program's colour, comets run along it with the traffic (toward you or away), a peer that sends or gets sends out
// ripples, and a peer that just connected gets its line shot out from you. A HUD sums it up and a live feed lists who
// joins and leaves. Countries come from each peer's address, looked up on this computer (geo: a table from DB-IP,
// nothing is sent); you are in the country of your public address as libtorrent heard it, else your system's region.
//
// Layers, cheapest first: the land, dots and grid are GPU Shapes under one transform (moving and zooming them redraws
// nothing); the lines, peers and hotspots are a Canvas painted only when something changes; comets, ripples and pulses
// are a second Canvas painted every frame; labels are Text items placed so that none overlap. Scroll to zoom, drag
// to move, click a country for its peers, double-click to fit.
Item {
    id: w
    clip: true
    property var page: null
    property var map: null               // backend.worldMap(): bounds, shapes, boxes, points, names, outlines, dots, grid
    property var outlines: []            // [{ code, d }] SVG paths
    property var dotPaths: []            // [{ code, d }]
    property var dotSet: ({})            // { code: path } of the dot size for the zoom (backend.worldDots)
    property int dotLevel: 0
    // the land: glow (countries with peers light up from the middle; the land dots looked grainy), or the earlier
    // dots (a grid of LED dots), focus (dots only where peers are) or solid (a flat tint by peers)
    property string landStyle: "glow"
    readonly property bool dotted: landStyle === "dots" || landStyle === "focus"
    function lit(code) { return !!byCode[code] || code === selectedCode }
    property var countries: []           // the panel's rows, most peers first: { code, name, n, down, up, fams, peers }
    property var byCode: ({})
    property int maxN: 1
    property int lanCount: 0
    property int unknownCount: 0
    property real downSum: 0
    property real upSum: 0
    property var peers: []               // one per peer address: { key, r, code, wx, wy, down, up, fam, color, match, born }
    property var feed: []                // the live feed's rows
    property var events: []              // who joined or left, newest first
    property var seen: null              // key -> { born, p }: the peers of the last refresh
    property string home: ""             // our country
    property bool homeGuessed: true      // from the system's region, not our public address
    property string hoverCode: ""
    property string selectedCode: ""
    property var tip: null
    property real tipX: 0
    property real tipY: 0
    property real t: 0                   // seconds, for everything that moves
    property var arcs: []                // each peer's line on the screen: { p, x, y, cx, cy, lit }

    // the camera: the whole map fits at zoom 1; pan in pixels
    property real zoom: 1
    property real panX: 0
    property real panY: 0
    readonly property real bx0: map ? map.bounds[0] : -2700
    readonly property real by0: map ? map.bounds[1] : -1400
    readonly property real bw: map ? map.bounds[2] - map.bounds[0] : 5400
    readonly property real bh: map ? map.bounds[3] - map.bounds[1] : 2800
    readonly property real base: Math.min((width - 40) / bw, (height - 40) / bh)
    readonly property real s: base * zoom
    readonly property real ox: width / 2 + panX - (bx0 + bw / 2) * s
    readonly property real oy: height / 2 + panY - (by0 + bh / 2) * s
    readonly property var homePt: map && map.points[home] ? map.points[home] : [0, -380]
    readonly property real youX: ox + homePt[0] * s
    readonly property real youY: oy + homePt[1] * s
    onOxChanged: Qt.callLater(w.moved)
    onOyChanged: Qt.callLater(w.moved)
    onSChanged: Qt.callLater(w.moved)

    function loadMap() {
        const m = JSON.parse(backend.worldMap())
        map = m
        outlines = Object.keys(m.outlines).map((c) => ({ code: c, d: m.outlines[c] }))
        dotPaths = Object.keys(m.dots).map((c) => ({ code: c, d: m.dots[c] }))
        dotSet = m.dots; dotLevel = 0
        dotTimer.restart()
        rebuild()
    }
    // the dots are drawn under the zoom: smaller ones for a deeper zoom keep them dots on screen, not big squares.
    // Swapped once the zoom settles (the paths are parsed again then, not every frame)
    onZoomChanged: dotTimer.restart()
    Timer {
        id: dotTimer
        interval: 160
        onTriggered: {
            if (!w.map || !w.dotted) return
            const k = Math.max(0, Math.min(7, Math.round(Math.log(Math.max(1, w.zoom)) / Math.log(1.6))))
            if (k === w.dotLevel) return
            w.dotLevel = k
            w.dotSet = JSON.parse(backend.worldDots(k))
        }
    }
    onVisibleChanged: if (visible && !map) loadMap()
    Component.onCompleted: if (visible) loadMap()
    Connections {
        target: backend
        function onLangChanged() { w.map = null; w.outlines = []; w.dotPaths = []; w.dotSet = {}; if (w.visible) w.loadMap() }
    }
    Connections {
        target: w.page
        function onGroupsChanged() { if (w.visible && w.map) w.rebuild() }
        function onQueryChanged() { if (w.map) w.changed() }
    }
    onHoverCodeChanged: changed()
    onSelectedCodeChanged: changed()

    function hash(s) {
        let h = 2166136261
        for (let i = 0; i < s.length; i++) { h ^= s.charCodeAt(i); h = Math.imul(h, 16777619) }
        return (h >>> 0) / 4294967296
    }
    function nameOf(code) { return map && map.names[code] ? map.names[code] : code }
    function clock() { return Qt.formatTime(new Date(), "hh:mm:ss") }

    // -- data -> peers, countries, the feed ---------------------------------------------------------------------------
    function rebuild() {
        if (!page || !map) return
        const found = {}
        for (const grp of page.groups || []) {
            for (const r of grp.rows) {
                const key = page.peerKey(r)
                let p = found[key]
                if (!p) {
                    const fam = page.family(r)
                    p = found[key] = { key: key, r: r, code: r.country || "", down: 0, up: 0, fam: fam,
                                       color: page.familyColor(fam), match: false, seed: hash(key) }
                }
                p.down += r.down; p.up += r.up
                if (page.matches(r, grp.title)) p.match = true
            }
        }
        // who joined and who left since the last refresh (the first one only sets the scene)
        const first = seen === null
        const was = seen || {}
        const now = {}
        const ev = first ? [] : events.slice()
        for (const key in found) {
            const p = found[key]
            p.born = was[key] ? was[key].born : (first ? -99 : t)
            now[key] = { born: p.born, p: p }
            if (!first && !was[key] && !p.r.lan)
                ev.unshift({ k: "j" + key + t, kind: "joined", time: clock(), fam: p.fam, color: p.color, code: p.code,
                             place: nameOf(p.code) || qsTr("Place not known"), addr: p.r.web ? p.r.address : page.host(p.r.address) })
        }
        for (const key in was) {
            if (now[key]) continue
            const p = was[key].p
            if (p.r.lan) continue
            ev.unshift({ k: "l" + key + t, kind: "left", time: clock(), fam: p.fam, color: p.color, code: p.code,
                         place: nameOf(p.code) || qsTr("Place not known"), addr: p.r.web ? p.r.address : page.host(p.r.address) })
        }
        seen = now
        events = ev.slice(0, 7)

        const by = {}
        let lan = 0, unknown = 0, down = 0, up = 0
        const list = []
        for (const key in found) {
            const p = found[key]
            down += p.down; up += p.up
            if (p.r.lan) { lan++; continue }
            const pt = map.points[p.code]
            if (!pt) { unknown++; continue }
            // a peer sits near its country's middle, spread by a fixed angle from its address (it doesn't jump)
            const box = map.boxes[p.code]
            const room = box ? Math.min(60, 0.18 * Math.min(box[2] - box[0], box[3] - box[1])) : 4
            const a = p.seed * 6.2832, d = Math.sqrt(hash(key + "r")) * room
            p.wx = pt[0] + Math.cos(a) * d; p.wy = pt[1] + Math.sin(a) * d
            list.push(p)
            let c = by[p.code]
            if (!c) c = by[p.code] = { code: p.code, name: nameOf(p.code), n: 0, down: 0, up: 0, fams: {}, peers: [] }
            c.n++; c.down += p.down; c.up += p.up
            c.fams[p.fam] = (c.fams[p.fam] || 0) + 1
            c.peers.push(p)
        }
        for (const code in by) by[code].peers.sort((x, y) => (y.down + y.up) - (x.down + x.up))
        peers = list
        lanCount = lan
        unknownCount = unknown
        downSum = down
        upSum = up
        byCode = by
        countries = Object.keys(by).map((k) => by[k]).sort((x, y) => y.n - x.n || x.name.localeCompare(y.name))
        maxN = Math.max(1, ...countries.map((c) => c.n))
        const mine = backend.homeCountry()
        const region = (Qt.locale().name.split("_")[1] || "").toUpperCase()
        home = mine || region
        homeGuessed = !mine
        if (selectedCode && !by[selectedCode] && selectedCode !== home) selectedCode = ""
        if (hoverCode) tip = tipOf(hoverCode)
        // the feed: who joined or left, then the busiest flows
        const flows = list.filter((p) => p.down + p.up > 0).sort((x, y) => (y.down + y.up) - (x.down + x.up))
                          .slice(0, 7).map((p) => ({ k: "f" + p.key, kind: "flow", time: "", fam: p.fam, color: p.color, code: p.code,
                                                     place: nameOf(p.code), addr: p.r.web ? p.r.address : page.host(p.r.address),
                                                     down: p.down, up: p.up }))
        feed = events.concat(flows).slice(0, 7)
        changed()
    }

    // -- colours -----------------------------------------------------------------------------------------------------
    function heat(code) { const c = byCode[code]; return c ? Math.log(1 + c.n) / Math.log(1 + maxN) : 0 }
    function dotColor(code) {
        if (code === selectedCode) return "#E6E9FF"
        const c = byCode[code]
        let col = c ? Qt.tint("#3A4CC0", Qt.rgba(160 / 255, 230 / 255, 1, 0.15 + 0.75 * heat(code)))
                : code === home ? "#2F7F9F" : "#222C55"
        return code === hoverCode ? Qt.lighter(col, 1.45) : col
    }
    function fillColor(code) {
        if (landStyle !== "dots") {
            if (code === selectedCode) return "#26338A"
            if (byCode[code]) return landStyle === "solid" ? Qt.tint("#141C4A", Qt.rgba(80 / 255, 200 / 255, 1, 0.12 + 0.45 * heat(code)))
                                                             : Qt.tint("#10173A", Qt.rgba(90 / 255, 110 / 255, 1, 0.12 + 0.25 * heat(code)))
            return code === hoverCode ? "#151D46" : code === home ? "#112040" : "#0D1330"
        }
        if (code === selectedCode) return "#18214F"
        if (byCode[code]) return Qt.tint("#0B1024", Qt.rgba(90 / 255, 110 / 255, 1, 0.08 + 0.22 * heat(code)))
        return code === hoverCode ? "#10173A" : "#0A0E20"
    }
    function coastColor(code) {
        if (code === selectedCode) return "#B8C0FF"
        if (byCode[code]) return Qt.rgba(120 / 255, 150 / 255, 1, 0.45 + 0.4 * heat(code))
        return code === hoverCode ? "#4A5CB8" : "#25336E"
    }

    // -- the camera --------------------------------------------------------------------------------------------------
    ParallelAnimation {
        id: camAnim
        property real z: 1
        property real px: 0
        property real py: 0
        NumberAnimation { target: w; property: "zoom"; to: camAnim.z; duration: 450; easing.type: Easing.OutCubic }
        NumberAnimation { target: w; property: "panX"; to: camAnim.px; duration: 450; easing.type: Easing.OutCubic }
        NumberAnimation { target: w; property: "panY"; to: camAnim.py; duration: 450; easing.type: Easing.OutCubic }
    }
    function fly(z, px, py) { camAnim.stop(); camAnim.z = z; camAnim.px = px; camAnim.py = py; camAnim.start() }
    function fit() { fly(1, 0, 0) }
    // a country in the middle, as big as it fits in half the view
    function select(code) {
        selectedCode = code
        if (!code || !map) return
        const box = map.boxes[code]
        const pt = map.points[code]
        if (!pt) return
        const bw2 = box ? box[2] - box[0] : 40, bh2 = box ? box[3] - box[1] : 40
        const z = Math.max(1, Math.min(6, Math.min(width * 0.45 / (Math.max(bw2, 60) * base), height * 0.45 / (Math.max(bh2, 60) * base))))
        const cx = box ? (box[0] + box[2]) / 2 : pt[0], cy = box ? (box[1] + box[3]) / 2 : pt[1]
        fly(z, -(cx - (bx0 + bw / 2)) * base * z, -(cy - (by0 + bh / 2)) * base * z)
    }
    function zoomAt(mx, my, factor) {
        camAnim.stop()
        const z1 = Math.max(0.8, Math.min(24, zoom * factor))
        const X = (mx - ox) / s, Y = (my - oy) / s
        const s1 = base * z1
        panX = mx - X * s1 - width / 2 + (bx0 + bw / 2) * s1
        panY = my - Y * s1 - height / 2 + (by0 + bh / 2) * s1
        zoom = z1
    }

    // which country is under a point on the screen: its shape, else a small place's dot
    function inRing(f, X, Y) {
        let inside = false
        const n = f.length
        for (let i = 0, j = n - 2; i < n; j = i, i += 2) {
            const xi = f[i], yi = f[i + 1], xj = f[j], yj = f[j + 1]
            if ((yi > Y) !== (yj > Y) && X < (xj - xi) * (Y - yi) / (yj - yi) + xi) inside = !inside
        }
        return inside
    }
    function countryAt(mx, my) {
        if (!map) return ""
        const X = (mx - ox) / s, Y = (my - oy) / s
        for (const code in map.boxes) {
            const b = map.boxes[code]
            if (X < b[0] || X > b[2] || Y < b[1] || Y > b[3]) continue
            let inside = false
            for (const f of map.shapes[code]) if (inRing(f, X, Y)) inside = !inside
            if (inside) return code
        }
        // places too small to draw: within 8 px of their dot, if peers are there
        for (const c of countries) {
            if (map.shapes[c.code]) continue
            const p = map.points[c.code]
            if (Math.hypot(ox + p[0] * s - mx, oy + p[1] * s - my) < 8) return c.code
        }
        return ""
    }
    function tipOf(code) {
        const c = byCode[code]
        return { name: nameOf(code), n: c ? c.n : 0, down: c ? c.down : 0, up: c ? c.up : 0, home: code === home }
    }

    // -- the lines on the screen: worked out when the camera or the data change ---------------------------------------
    function moved() { geometry(); lines.requestPaint(); placeLabels() }
    function changed() { geometry(); lines.requestPaint(); Qt.callLater(w.placeLabels) }
    function geometry() {
        const hx = youX, hy = youY
        const focus = hoverCode || selectedCode
        const q = page ? page.query : ""
        const out = []
        for (const p of peers) {
            const x = ox + p.wx * s, y = oy + p.wy * s
            const dx = x - hx, dy = y - hy
            const len = Math.hypot(dx, dy)
            const bow = Math.max(14, len * 0.28)
            let nx = len > 0 ? -dy / len : 0, ny = len > 0 ? dx / len : -1
            if (ny > 0) { nx = -nx; ny = -ny }                  // the curve bows up the screen
            out.push({ p: p, x: x, y: y, cx: (hx + x) / 2 + nx * bow, cy: (hy + y) / 2 + ny * bow,
                       lit: (!focus || p.code === focus) && (!q || p.match) })
        }
        arcs = out
    }
    function bez(a, u) {
        const v = 1 - u
        return [v * v * youX + 2 * v * u * a.cx + u * u * a.x, v * v * youY + 2 * v * u * a.cy + u * u * a.y]
    }

    // -- painting ----------------------------------------------------------------------------------------------------
    // deep space
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: -1
            fillGradient: RadialGradient {
                centerX: w.width / 2; centerY: w.height * 0.45; focalX: centerX; focalY: centerY
                centerRadius: Math.max(w.width, w.height) * 0.7; focalRadius: 0
                GradientStop { position: 0; color: "#0C1233" }
                GradientStop { position: 0.55; color: "#060919" }
                GradientStop { position: 1; color: "#020308" }
            }
            PathRectangle { width: w.width; height: w.height }
        }
    }
    // the world: grid, countries, land dots; drawn once on the GPU, moved and scaled as one
    Item {
        id: land
        objectName: "worldLand"
        x: w.ox; y: w.oy
        scale: w.s
        transformOrigin: Item.TopLeft
        Shape {
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                cosmeticStroke: true
                strokeWidth: 0.6
                strokeColor: Qt.rgba(110 / 255, 140 / 255, 1, 0.09)
                fillColor: "transparent"
                PathSvg { path: w.map ? w.map.grid : "" }
            }
        }
        Repeater {
            model: w.outlines
            Shape {
                required property var modelData
                preferredRendererType: Shape.CurveRenderer
                // a wide faint stroke under the coast: the neon glow
                ShapePath {
                    cosmeticStroke: true
                    strokeWidth: 3.5
                    strokeColor: Qt.alpha(w.coastColor(modelData.code), w.byCode[modelData.code] || modelData.code === w.selectedCode ? 0.22 : 0.07)
                    fillColor: w.fillColor(modelData.code)
                    fillGradient: w.landStyle === "glow" && w.lit(modelData.code) ? glowFill : null
                    fillRule: ShapePath.OddEvenFill
                    joinStyle: ShapePath.RoundJoin
                    PathSvg { path: modelData.d }
                }
                // glow: the country lights up from its middle, brighter with more peers
                RadialGradient {
                    id: glowFill
                    readonly property var pt: w.map ? w.map.points[modelData.code] || [0, 0] : [0, 0]
                    readonly property var box: w.map ? w.map.cores[modelData.code] || [0, 0, 1, 1] : [0, 0, 1, 1]
                    readonly property real h: modelData.code === w.selectedCode ? 1 : w.heat(modelData.code)
                    centerX: pt[0]; centerY: pt[1]; focalX: pt[0]; focalY: pt[1]
                    centerRadius: Math.max(30, 0.55 * Math.max(box[2] - box[0], box[3] - box[1])); focalRadius: 0
                    GradientStop { position: 0; color: Qt.rgba(120 / 255, 235 / 255, 1, 0.38 + 0.45 * glowFill.h) }
                    GradientStop { position: 0.4; color: Qt.rgba(70 / 255, 110 / 255, 1, 0.22 + 0.22 * glowFill.h) }
                    GradientStop { position: 1; color: Qt.rgba(28 / 255, 36 / 255, 100 / 255, 0.6) }
                }
                ShapePath {
                    cosmeticStroke: true
                    strokeWidth: modelData.code === w.selectedCode ? 1.4 : 0.8
                    strokeColor: w.coastColor(modelData.code)
                    fillColor: "transparent"
                    joinStyle: ShapePath.RoundJoin
                    PathSvg { path: modelData.d }
                }
            }
        }
        // the dots get smaller as you zoom in (dotSet), and a little fainter, so the coasts lead
        Repeater {
            model: w.dotted ? w.dotPaths : []
            Shape {
                visible: w.landStyle === "dots" || w.landStyle === "focus" && (w.lit(modelData.code) || modelData.code === w.home)
                opacity: Math.max(0.6, Math.min(1, 1 - (w.zoom - 2) * 0.06))
                required property var modelData
                ShapePath {
                    strokeWidth: -1
                    fillColor: w.dotColor(modelData.code)
                    PathSvg { path: w.dotSet[modelData.code] || modelData.d }
                }
            }
        }
    }
    // the lines, the peers and the hotspots: painted when something changes
    Canvas {
        id: lines
        anchors.fill: parent
        renderTarget: Canvas.FramebufferObject
        renderStrategy: Canvas.Cooperative
        onPaint: w.paintLines(getContext("2d"))
    }
    function paintLines(ctx) {
        ctx.reset()
        if (!map) return
        ctx.globalCompositeOperation = "lighter"
        ctx.lineCap = "round"
        // hotspots: a glow over each country with peers
        for (const c of countries) {
            const pt = map.points[c.code]
            const x = ox + pt[0] * s, y = oy + pt[1] * s
            const r = 14 + 16 * heat(c.code) * Math.min(2, Math.sqrt(zoom))
            const g = ctx.createRadialGradient(x, y, 0, x, y, r)
            const a = (!selectedCode || selectedCode === c.code ? 0.35 : 0.1) * (0.5 + 0.5 * heat(c.code))
            g.addColorStop(0, Qt.rgba(150 / 255, 170 / 255, 1, a))
            g.addColorStop(1, Qt.rgba(150 / 255, 170 / 255, 1, 0))
            ctx.fillStyle = g
            ctx.fillRect(x - r, y - r, 2 * r, 2 * r)
        }
        for (const pass of [false, true]) {               // dim ones under the lit ones
            for (const a of arcs) {
                if (a.lit !== pass || t - a.p.born < 1.2) continue      // a newborn's line is still shooting out
                const busy = a.p.down + a.p.up > 0
                ctx.strokeStyle = a.p.color
                if (a.lit) {                              // the glow
                    ctx.globalAlpha = busy ? 0.16 : 0.07; ctx.lineWidth = busy ? 5 : 3.5
                    ctx.beginPath(); ctx.moveTo(youX, youY); ctx.quadraticCurveTo(a.cx, a.cy, a.x, a.y); ctx.stroke()
                }
                ctx.globalAlpha = a.lit ? (busy ? 0.7 : 0.38) : 0.06
                ctx.lineWidth = busy ? 1.3 : 0.9
                ctx.beginPath(); ctx.moveTo(youX, youY); ctx.quadraticCurveTo(a.cx, a.cy, a.x, a.y); ctx.stroke()
            }
        }
        for (const a of arcs) {
            const p = a.p
            if (t - p.born < 1.2) continue
            const r = 2 + Math.min(2.5, Math.log10(1 + (p.down + p.up) / 4096))
            ctx.fillStyle = p.color
            ctx.globalAlpha = a.lit ? 0.3 : 0.05
            ctx.beginPath(); ctx.arc(a.x, a.y, r + 3.5, 0, 6.2832); ctx.fill()
            ctx.globalAlpha = a.lit ? 1 : 0.25
            ctx.beginPath(); ctx.arc(a.x, a.y, r, 0, 6.2832); ctx.fill()
        }
        ctx.globalCompositeOperation = "source-over"
        ctx.globalAlpha = 1
    }
    // what moves: comets on the lines, ripples, newborn lines, your pulse; every frame
    Canvas {
        id: fx
        anchors.fill: parent
        renderTarget: Canvas.FramebufferObject
        renderStrategy: Canvas.Cooperative
        onPaint: w.paintFx(getContext("2d"))
    }
    property bool births: false
    FrameAnimation {
        running: w.visible && w.map !== null
        onTriggered: {
            w.t += Math.min(0.1, frameTime)
            fx.requestPaint()
            if (w.births && !w.peers.some((p) => w.t - p.born < 1.3)) { w.births = false; lines.requestPaint() }
        }
    }
    function paintFx(ctx) {
        ctx.reset()
        if (!map) return
        ctx.globalCompositeOperation = "lighter"
        ctx.lineCap = "round"
        const TAIL = 6
        for (const a of arcs) {
            const p = a.p
            const age = t - p.born
            if (age < 1.2) {                              // a new peer: its line shoots out from you, then a splash
                births = true
                const end = Math.min(1, age / 0.8)
                ctx.strokeStyle = p.color; ctx.globalAlpha = 0.9; ctx.lineWidth = 1.6
                ctx.beginPath(); ctx.moveTo(youX, youY)
                for (let i = 1; i <= 24; i++) { const q = bez(a, end * i / 24); ctx.lineTo(q[0], q[1]) }
                ctx.stroke()
                const h = bez(a, end)
                ctx.fillStyle = "#FFFFFF"; ctx.globalAlpha = 1
                ctx.beginPath(); ctx.arc(h[0], h[1], 2.6, 0, 6.2832); ctx.fill()
                if (end >= 1) {
                    const k = (age - 0.8) / 0.4
                    ctx.strokeStyle = p.color; ctx.globalAlpha = 1 - k; ctx.lineWidth = 2
                    ctx.beginPath(); ctx.arc(a.x, a.y, 4 + 26 * k, 0, 6.2832); ctx.stroke()
                }
                continue
            }
            if (!a.lit) continue
            for (const dir of ["down", "up"]) {
                const v = p[dir]
                if (v <= 0) continue
                const k = Math.min(3, 1 + Math.floor(Math.log10(1 + v / 65536)))
                const speed = 0.22 + 0.08 * Math.min(3, Math.log10(1 + v / 16384))
                for (let i = 0; i < k; i++) {
                    const u0 = (t * speed + p.seed + (dir === "up" ? 0.5 : 0) + i / k) % 1
                    // toward you: the comet runs from the peer to you
                    const at = (j) => { const u = u0 - j * 0.022; return dir === "down" ? 1 - u : u }
                    if (u0 - TAIL * 0.022 < 0) continue
                    let prev = bez(a, at(TAIL))
                    ctx.strokeStyle = dir === "down" ? p.color : "#5FE3A1"
                    for (let j = TAIL - 1; j >= 0; j--) {
                        const q = bez(a, at(j))
                        const f = 1 - j / TAIL
                        ctx.globalAlpha = 0.85 * f; ctx.lineWidth = 0.6 + 2 * f
                        ctx.beginPath(); ctx.moveTo(prev[0], prev[1]); ctx.lineTo(q[0], q[1]); ctx.stroke()
                        prev = q
                    }
                    ctx.fillStyle = "#FFFFFF"; ctx.globalAlpha = 0.95
                    ctx.beginPath(); ctx.arc(prev[0], prev[1], 1.7, 0, 6.2832); ctx.fill()
                    ctx.fillStyle = dir === "down" ? p.color : "#5FE3A1"; ctx.globalAlpha = 0.35
                    ctx.beginPath(); ctx.arc(prev[0], prev[1], 4.5, 0, 6.2832); ctx.fill()
                }
            }
            // a busy peer sends out ripples
            if (p.down + p.up > 0) {
                const ph = (t * 0.55 + p.seed) % 1
                ctx.strokeStyle = p.color; ctx.globalAlpha = 0.55 * (1 - ph); ctx.lineWidth = 1.2
                ctx.beginPath(); ctx.arc(a.x, a.y, 3 + 15 * ph, 0, 6.2832); ctx.stroke()
            }
        }
        // small places with peers have no outline: a ring marks them
        ctx.globalCompositeOperation = "source-over"
        ctx.strokeStyle = "#AAB0FF"; ctx.lineWidth = 1; ctx.globalAlpha = 0.8
        for (const c of countries) {
            if (map.shapes[c.code]) continue
            const pt = map.points[c.code]
            ctx.beginPath(); ctx.arc(ox + pt[0] * s, oy + pt[1] * s, 6, 0, 6.2832); ctx.stroke()
        }
        // you: a white core, two rings going out
        ctx.globalCompositeOperation = "lighter"
        for (const off of [0, 0.5]) {
            const ph = (t * 0.45 + off) % 1
            ctx.globalAlpha = 0.55 * (1 - ph)
            ctx.strokeStyle = "#BFEFFF"; ctx.lineWidth = 1.5
            ctx.beginPath(); ctx.arc(youX, youY, 6 + ph * 30, 0, 6.2832); ctx.stroke()
        }
        const g = ctx.createRadialGradient(youX, youY, 0, youX, youY, 18)
        g.addColorStop(0, "rgba(220,245,255,0.55)"); g.addColorStop(1, "rgba(220,245,255,0)")
        ctx.globalAlpha = 1; ctx.fillStyle = g
        ctx.fillRect(youX - 18, youY - 18, 36, 36)
        ctx.globalCompositeOperation = "source-over"
        ctx.fillStyle = "#FFFFFF"
        ctx.beginPath(); ctx.arc(youX, youY, 4.2, 0, 6.2832); ctx.fill()
    }

    // -- labels: most peers first, each where it fits (under, over, right, left of its place), else not shown --------
    readonly property var labelList: {
        const out = [{ code: w.home, you: true }]
        for (const c of w.countries.slice(0, 30)) if (c.code !== w.home) out.push({ code: c.code, you: false })
        return out
    }
    Repeater {
        id: labelRep
        model: w.labelList
        Text {
            required property var modelData
            readonly property var c: w.byCode[modelData.code]
            visible: false
            textFormat: Text.StyledText
            text: modelData.you
                  ? "<b>" + qsTr("You") + "</b>" + (c ? "  " + w.nameOf(modelData.code) + " <font color='#7DF0FF'>" + c.n + "</font>" : "")
                  : w.nameOf(modelData.code) + " <font color='#7DF0FF'>" + (c ? c.n : "") + "</font>"
            font.family: Theme.font; font.pixelSize: modelData.you ? 11 : 10
            font.weight: Font.DemiBold
            font.letterSpacing: 0.8
            font.capitalization: Font.AllUppercase
            color: modelData.you ? "#FFFFFF" : !w.selectedCode || w.selectedCode === modelData.code ? "#D6DCFF" : "#6E7896"
            style: Text.Outline; styleColor: "#E6020308"
            onImplicitWidthChanged: Qt.callLater(w.placeLabels)
        }
    }
    function placeLabels() {
        if (!map) return
        const taken = []
        const block = (it) => { if (it && it.visible) { const p = it.mapToItem(w, 0, 0); taken.push([p.x - 6, p.y - 6, p.x + it.width + 6, p.y + it.height + 6]) } }
        block(panel); block(card); block(hud); block(feedBox); block(credit); block(fitBtn)
        const hits = (r) => taken.some((b) => r[0] < b[2] && r[2] > b[0] && r[1] < b[3] && r[3] > b[1])
        // the selected country first, then you, then by peers
        const order = []
        for (let i = 0; i < labelRep.count; i++) order.push(i)
        const rank = (i) => { const m = labelList[i]; return m.code === selectedCode ? -2 : m.you ? -1 : i }
        order.sort((x, y) => rank(x) - rank(y))
        // no name over another country's dot
        for (const m of labelList) {
            const q = m.you ? homePt : map.points[m.code]
            if (q) taken.push([ox + q[0] * s - 5, oy + q[1] * s - 5, ox + q[0] * s + 5, oy + q[1] * s + 5])
        }
        for (const i of order) {
            const it = labelRep.itemAt(i)
            if (!it) continue
            const m = labelList[i]
            const pt = m.you ? [homePt[0], homePt[1]] : map.points[m.code]
            if (!pt) { it.visible = false; continue }
            const x = ox + pt[0] * s, y = oy + pt[1] * s
            const lw = it.implicitWidth, lh = it.implicitHeight
            const gap = m.you ? 14 : 8
            const spots = [[x - lw / 2, y + gap], [x - lw / 2, y - gap - lh], [x + gap, y - lh / 2], [x - gap - lw, y - lh / 2]]
            let placed = false
            for (const sp of spots) {
                const r = [sp[0], sp[1], sp[0] + lw, sp[1] + lh]
                if (r[0] < 4 || r[1] < 4 || r[2] > width - 4 || r[3] > height - 4 || hits(r)) continue
                it.x = sp[0]; it.y = sp[1]; it.visible = true
                taken.push([r[0] - 14, r[1] - 3, r[2] + 14, r[3] + 3])      // names side by side read as one
                placed = true
                break
            }
            if (!placed) it.visible = false
        }
    }
    onWidthChanged: Qt.callLater(w.moved)
    onHeightChanged: Qt.callLater(w.moved)

    // -- the mouse: drag to move, scroll to zoom, click a country, double-click to fit -------------------------------
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        property real px: 0
        property real py: 0
        property bool moved: false
        cursorShape: pressed && moved ? Qt.ClosedHandCursor : w.hoverCode ? Qt.PointingHandCursor : Qt.ArrowCursor
        onPressed: (m) => { px = m.x; py = m.y; moved = false; camAnim.stop() }
        onPositionChanged: (m) => {
            if (pressed) {
                if (!moved && Math.hypot(m.x - px, m.y - py) < 4) return
                moved = true
                w.panX += m.x - px; w.panY += m.y - py
                px = m.x; py = m.y
                return
            }
            const code = w.countryAt(m.x, m.y)
            if (code !== w.hoverCode) w.hoverCode = code
            w.tip = code ? w.tipOf(code) : null
            w.tipX = m.x; w.tipY = m.y
        }
        onReleased: (m) => { if (!moved) { const c = w.countryAt(m.x, m.y); w.select(c === w.selectedCode ? "" : c) } }
        onDoubleClicked: { w.selectedCode = ""; w.fit() }
        onExited: { w.hoverCode = ""; w.tip = null }
        onWheel: (e) => w.zoomAt(e.x, e.y, Math.pow(1.0018, e.angleDelta.y))
    }

    // the hovered country's short card
    Rectangle {
        visible: !!w.tip && !mouse.pressed
        z: 5
        x: Math.min(w.width - width - 8, w.tipX + 14)
        y: Math.max(8, w.tipY - height - 10)
        width: tipCol.implicitWidth + 20
        height: tipCol.implicitHeight + 14
        radius: 10
        color: Qt.rgba(8 / 255, 10 / 255, 24 / 255, 0.94)
        border.color: Qt.rgba(125 / 255, 240 / 255, 1, 0.25)
        Column {
            id: tipCol
            anchors.centerIn: parent
            spacing: 2
            Text {
                text: w.tip ? w.tip.name : ""
                font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: "#F1F3F7"
            }
            Text {
                visible: !!w.tip && (w.tip.n > 0 || w.tip.home)
                text: !w.tip ? "" : (w.tip.home ? qsTr("You are here") + (w.tip.n ? "  ·  " : "") : "")
                      + (w.tip && w.tip.n ? qsTr("%n peer(s)", "", w.tip.n) + "  ·  ↓ " + Theme.rate(w.tip.down) + "  ↑ " + Theme.rate(w.tip.up) : "")
                font.family: Theme.font; font.pixelSize: 11; color: "#AEB5C3"
            }
        }
    }

    // -- the HUD (top right): countries, peers, both speeds ----------------------------------------------------------
    Rectangle {
        id: hud
        objectName: "worldHud"
        anchors { right: parent.right; top: parent.top; margins: 16 }
        visible: w.map !== null
        width: hudRow.implicitWidth + 28
        height: hudRow.implicitHeight + 20
        radius: 14
        color: Qt.rgba(8 / 255, 10 / 255, 24 / 255, 0.78)
        border.color: Qt.rgba(125 / 255, 240 / 255, 1, 0.16)
        Row {
            id: hudRow
            anchors.centerIn: parent
            spacing: 22
            Repeater {
                model: [{ v: "" + w.countries.length, c: qsTr("Countries"), col: "#7DF0FF" },
                        { v: "" + (w.peers.length + w.lanCount + w.unknownCount), c: qsTr("Peers"), col: "#E6E9FF" },
                        { v: Theme.rate(w.downSum), c: "↓ " + qsTr("To you"), col: "#AAB0FF" },
                        { v: Theme.rate(w.upSum), c: "↑ " + qsTr("From you"), col: "#5FE3A1" }]
                Column {
                    required property var modelData
                    spacing: 1
                    Text {
                        text: parent.modelData.v
                        font.family: Theme.mono; font.pixelSize: 18; font.weight: Font.Bold
                        color: parent.modelData.col
                        style: Text.Raised; styleColor: Qt.alpha(parent.modelData.col, 0.25)
                    }
                    Text {
                        text: parent.modelData.c
                        font.family: Theme.font; font.pixelSize: 9; font.weight: Font.DemiBold
                        font.letterSpacing: 1; font.capitalization: Font.AllUppercase
                        color: "#6E7896"
                    }
                }
            }
        }
    }

    // -- the live feed (bottom right): who joined, who left, the busiest flows ---------------------------------------
    Rectangle {
        id: feedBox
        objectName: "worldFeed"
        visible: w.map !== null && w.feed.length > 0
        anchors { right: parent.right; bottom: fitBtn.top; rightMargin: 16; bottomMargin: 12 }
        width: 344
        height: feedCol.implicitHeight + 20
        radius: 14
        color: Qt.rgba(8 / 255, 10 / 255, 24 / 255, 0.78)
        border.color: Qt.rgba(125 / 255, 240 / 255, 1, 0.16)
        ColumnLayout {
            id: feedCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
            spacing: 2
            Row {
                spacing: 7
                Layout.leftMargin: 2
                Layout.bottomMargin: 3
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 7; height: 7; radius: 3.5; color: "#FF4D6D"
                    SequentialAnimation on opacity {
                        running: feedBox.visible; loops: Animation.Infinite
                        NumberAnimation { to: 0.25; duration: 700 }
                        NumberAnimation { to: 1; duration: 700 }
                    }
                }
                Text {
                    text: qsTr("Live")
                    font.family: Theme.font; font.pixelSize: 10; font.weight: Font.Bold
                    font.letterSpacing: 1.4; font.capitalization: Font.AllUppercase
                    color: "#FF8FA3"
                }
            }
            Repeater {
                model: w.feed
                RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 7
                    Text {
                        Layout.preferredWidth: 52
                        text: parent.modelData.time
                        font.family: Theme.mono; font.pixelSize: 10; color: "#5C6684"
                    }
                    ClientBadge { size: 12; family: parent.modelData.fam; tint: parent.modelData.color }
                    Item {                                   // a fixed slot: rows without a flag stay in line
                        implicitWidth: 15; implicitHeight: 11
                        Flag { anchors.centerIn: parent; code: parent.parent.modelData.code || ""; h: 11 }
                    }
                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.StyledText
                        text: parent.modelData.place + "  <font color='#5C6684'>" + parent.modelData.addr + "</font>"
                        font.family: Theme.font; font.pixelSize: 11; color: "#C9D0E6"
                        elide: Text.ElideRight
                    }
                    Text {
                        text: parent.modelData.kind === "joined" ? "+ " + qsTr("Joined")
                              : parent.modelData.kind === "left" ? "− " + qsTr("Left")
                              : parent.modelData.down >= parent.modelData.up ? "↓ " + Theme.rate(parent.modelData.down) : "↑ " + Theme.rate(parent.modelData.up)
                        font.family: Theme.mono; font.pixelSize: 10; font.weight: Font.DemiBold
                        color: parent.modelData.kind === "joined" ? "#5FE3A1" : parent.modelData.kind === "left" ? "#FF8FA3"
                             : parent.modelData.down >= parent.modelData.up ? "#AAB0FF" : "#5FE3A1"
                    }
                }
            }
        }
    }

    // -- the countries (top left) ------------------------------------------------------------------------------------
    Rectangle {
        id: panel
        objectName: "worldCountries"
        anchors { left: parent.left; top: parent.top; margins: 16 }
        width: 236
        height: Math.min(panelCol.implicitHeight + 24, w.height - 32 - (card.visible ? card.height + 12 : 0))
        radius: 14
        clip: true
        color: Qt.rgba(8 / 255, 10 / 255, 24 / 255, 0.8)
        border.color: Qt.rgba(125 / 255, 240 / 255, 1, 0.16)
        visible: w.map !== null
        ColumnLayout {
            id: panelCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
            spacing: 4
            RowLayout {
                Layout.fillWidth: true
                Layout.bottomMargin: 2
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Countries")
                    font.family: Theme.font; font.pixelSize: 11; font.weight: Font.Bold
                    font.letterSpacing: 1.2; font.capitalization: Font.AllUppercase
                    color: "#C9D3FF"
                }
                Text { text: w.countries.length; font.family: Theme.mono; font.pixelSize: 11; color: "#7DF0FF" }
            }
            ListView {
                id: countryList
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(contentHeight, 24 * 10)
                interactive: contentHeight > height
                clip: true
                model: w.countries
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: countryList.contentHeight > countryList.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
                delegate: Rectangle {
                    id: crow
                    required property var modelData
                    width: countryList.width
                    height: 24
                    radius: 6
                    readonly property bool on: w.selectedCode === modelData.code
                    color: on ? Qt.rgba(125 / 255, 240 / 255, 1, 0.12) : chover.hovered ? Qt.rgba(1, 1, 1, 0.06) : "transparent"
                    HoverHandler {
                        id: chover; cursorShape: Qt.PointingHandCursor
                        onHoveredChanged: w.hoverCode = hovered ? crow.modelData.code : (w.hoverCode === crow.modelData.code ? "" : w.hoverCode)
                    }
                    TapHandler { onTapped: w.select(crow.on ? "" : crow.modelData.code) }
                    // how many, as a bar under the row
                    Rectangle {
                        anchors { left: parent.left; bottom: parent.bottom; leftMargin: 6; bottomMargin: 2 }
                        height: 2; radius: 1
                        width: (parent.width - 12) * crow.modelData.n / w.maxN
                        color: Qt.rgba(125 / 255, 240 / 255, 1, 0.35)
                    }
                    RowLayout {
                        anchors { fill: parent; leftMargin: 6; rightMargin: 6 }
                        spacing: 8
                        Flag { code: crow.modelData.code; h: 12 }
                        Text {
                            Layout.fillWidth: true
                            text: crow.modelData.name
                            font.family: Theme.font; font.pixelSize: 12; color: "#D9DCE6"
                            elide: Text.ElideRight
                        }
                        Text {
                            visible: crow.modelData.down > 0
                            text: "↓ " + Theme.rate(crow.modelData.down)
                            font.family: Theme.mono; font.pixelSize: 10; color: "#AAB0FF"
                        }
                        Text { text: crow.modelData.n; font.family: Theme.mono; font.pixelSize: 11; color: "#7DF0FF" }
                    }
                }
            }
            Text {
                visible: w.countries.length === 0
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: qsTr("Peers out on the internet show up here, by country.")
                font.family: Theme.font; font.pixelSize: 11; color: "#8A93A3"
            }
            Rectangle { Layout.fillWidth: true; Layout.topMargin: 4; Layout.bottomMargin: 2; height: 1; color: Qt.rgba(1, 1, 1, 0.08); visible: w.lanCount + w.unknownCount > 0 }
            RowLayout {
                visible: w.lanCount > 0
                Layout.fillWidth: true
                Layout.leftMargin: 6; Layout.rightMargin: 6
                Icon { name: "screen"; size: 12; color: "#8A93A3" }
                Text { Layout.fillWidth: true; text: qsTr("On your network"); font.family: Theme.font; font.pixelSize: 11; color: "#AEB5C3"; elide: Text.ElideRight }
                Text { text: w.lanCount; font.family: Theme.mono; font.pixelSize: 11; color: "#8A93A3" }
            }
            RowLayout {
                visible: w.unknownCount > 0
                Layout.fillWidth: true
                Layout.leftMargin: 6; Layout.rightMargin: 6
                Icon { name: "help"; size: 12; color: "#8A93A3" }
                Text { Layout.fillWidth: true; text: qsTr("Place not known"); font.family: Theme.font; font.pixelSize: 11; color: "#AEB5C3"; elide: Text.ElideRight }
                Text { text: w.unknownCount; font.family: Theme.mono; font.pixelSize: 11; color: "#8A93A3" }
            }
            Text {
                Layout.fillWidth: true
                Layout.topMargin: 4
                wrapMode: Text.WordWrap
                text: qsTr("A line's colour is the peer's program, as on the graph · Scroll to zoom · Drag to move · Click a country · Double-click to fit")
                font.family: Theme.font; font.pixelSize: 10; color: "#5C6684"; lineHeight: 1.15
            }
        }
    }

    // -- the selected country's card (bottom left): its peers, a click shows one on the graph ------------------------
    Rectangle {
        id: card
        objectName: "worldCard"
        readonly property var c: w.byCode[w.selectedCode] || null
        visible: w.selectedCode !== ""
        onVisibleChanged: Qt.callLater(w.placeLabels)
        onHeightChanged: Qt.callLater(w.placeLabels)
        anchors { left: parent.left; bottom: parent.bottom; margins: 16 }
        width: 320
        height: cardCol.implicitHeight + 24
        radius: 14
        color: Qt.rgba(8 / 255, 10 / 255, 24 / 255, 0.9)
        border.color: Qt.rgba(125 / 255, 240 / 255, 1, 0.22)
        ColumnLayout {
            id: cardCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
            spacing: 6
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Flag { code: w.selectedCode; h: 15 }
                Text {
                    Layout.fillWidth: true
                    text: w.nameOf(w.selectedCode)
                    font.family: Theme.font; font.pixelSize: 14; font.weight: Font.DemiBold; color: "#F1F3F7"
                    elide: Text.ElideRight
                }
                AppButton {
                    kind: "ghost"; compact: true; implicitWidth: 26; implicitHeight: 26
                    iconName: "close"; iconSize: 12; ink: "#9CA4B3"
                    Accessible.name: qsTr("Close")
                    onClicked: w.select("")
                }
            }
            Text {
                text: (w.selectedCode === w.home ? (w.homeGuessed ? qsTr("You are here (your system's region)") : qsTr("You are here")) + (card.c ? "  ·  " : "") : "")
                      + (card.c ? qsTr("%n peer(s)", "", card.c.n) + "  ·  ↓ " + Theme.rate(card.c.down) + "  ↑ " + Theme.rate(card.c.up) : "")
                visible: text !== ""
                font.family: Theme.font; font.pixelSize: 11; color: "#AEB5C3"
            }
            // its programs
            Flow {
                Layout.fillWidth: true
                spacing: 10
                visible: !!card.c
                Repeater {
                    model: card.c && w.page ? w.page.families.filter((f) => card.c.fams[f]) : []
                    Row {
                        required property var modelData
                        spacing: 5
                        ClientBadge { size: 14; family: parent.modelData; tint: w.page.familyColor(parent.modelData) }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: w.page.familyName(parent.modelData) + " " + card.c.fams[parent.modelData]
                            font.family: Theme.font; font.pixelSize: 11; color: "#C9CED8"
                        }
                    }
                }
            }
            Repeater {
                model: card.c ? card.c.peers.slice(0, 6) : []
                Rectangle {
                    id: prow
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 26
                    radius: 6
                    color: phover.hovered ? Qt.rgba(1, 1, 1, 0.06) : "transparent"
                    HoverHandler { id: phover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: w.page.showInGraph(prow.modelData.key) }
                    ToolTip.visible: phover.hovered; ToolTip.delay: 600; ToolTip.text: qsTr("Show on the graph")
                    RowLayout {
                        anchors { fill: parent; leftMargin: 6; rightMargin: 6 }
                        spacing: 8
                        ClientBadge { size: 13; family: prow.modelData.fam; tint: prow.modelData.color }
                        Text {
                            Layout.fillWidth: true
                            text: prow.modelData.r.web ? prow.modelData.r.address : w.page.host(prow.modelData.r.address)
                            font.family: Theme.mono; font.pixelSize: 11; color: "#D9DCE6"
                            elide: Text.ElideMiddle
                        }
                        Text {
                            text: prow.modelData.down + prow.modelData.up > 0 ? "↓ " + Theme.rate(prow.modelData.down) + "  ↑ " + Theme.rate(prow.modelData.up) : ""
                            font.family: Theme.mono; font.pixelSize: 10; color: "#8A93A3"
                        }
                    }
                }
            }
            Text {
                visible: !!card.c && card.c.n > 6
                text: card.c ? qsTr("and %n more", "", card.c.n - 6) : ""
                font.family: Theme.font; font.pixelSize: 11; color: "#7C8494"
                Layout.leftMargin: 6
            }
        }
    }

    // -- bottom right: where the places come from, and fit -----------------------------------------------------------
    Rectangle {                                   // a backing, so the credit (CC BY) stays readable over the land
        id: credit
        anchors { right: fitBtn.left; rightMargin: 10; verticalCenter: fitBtn.verticalCenter }
        width: creditText.implicitWidth + 16; height: creditText.implicitHeight + 8; radius: 6
        color: Qt.rgba(0.04, 0.055, 0.11, 0.82)
        Text {
            id: creditText
            anchors.centerIn: parent
            text: qsTr("IP locations: DB-IP.com · Map: Natural Earth")
            font.family: Theme.font; font.pixelSize: 10; color: creditHover.hovered ? "#AEB5C3" : "#6A7493"
            font.underline: creditHover.hovered
        }
        HoverHandler { id: creditHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: Qt.openUrlExternally("https://db-ip.com") }
    }
    AppButton {
        id: fitBtn
        objectName: "worldFit"
        anchors { right: parent.right; bottom: parent.bottom; margins: 16 }
        kind: "ghost"; implicitWidth: 40; implicitHeight: 40; pill: true
        iconName: "target"; iconSize: 18; ink: "#9CA4B3"
        Accessible.name: qsTr("Fit to the window")
        ToolTip.visible: hovered; ToolTip.delay: 400; ToolTip.text: Accessible.name
        background: Rectangle { radius: 20; color: Qt.rgba(8 / 255, 10 / 255, 24 / 255, 0.82); border.color: Qt.rgba(125 / 255, 240 / 255, 1, 0.16) }
        onClicked: { w.selectedCode = ""; w.fit() }
    }
}
