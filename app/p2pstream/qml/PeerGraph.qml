import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Shapes

// The Peers page's map: you in the middle, your videos around you, and every peer linked to each video it shares
// with you (a peer on two of your videos is one node with two links). Colour = the program the peer runs (legend,
// click to hide one), size = how fast it is sending or getting, dots on a link = the traffic: violet toward you,
// green from you. A force layout (repulsion + springs) in 3D that settles and stops, seen through a perspective
// camera that turns slowly (3D: drag to turn it, right-drag to move it) or laid flat (2D: drag to move). Drawn on a
// Canvas from the projected points, far to near, with additive glow and depth fog, on a dark sky (dark in both themes,
// like the player): no QtQuick3D (excluded from the build: tens of MB). Drag a node to place it, scroll to zoom,
// click for its card, double-click the sky to fit. The look and its sliders follow the agents vault's 3D graph.
Item {
    id: g
    clip: true
    property var page: null              // PeersPage: data (groups, query) and words (howText, family…)
    property var cfg: null               // Main.peerGraphCfg: glow, size, motion, spin, labels (kept for the session)
    property string selectedKey: ""
    property string hoverKey: ""
    property var hidden: ({})            // family -> true: hidden from the map
    property var legend: []              // [{ f, n }] the families on the map
    property var info: null              // the selected node's card
    property var tip: null               // the hovered node's short card
    property real tipX: 0
    // where you are on the screen (the Peers page puts its "no one yet" words under you)
    property real youX: width / 2
    property real youY: height / 2
    property bool lonely: true           // no peer on the map (set by rebuild)
    property real tipY: 0

    // all the moving parts live in one plain object: no bindings, no signals 60 times a second
    // camera: yaw/pitch turn the world (3D), rot turns it in its plane (2D), zoom and pan as on a page
    property var sim: ({ nodes: {}, list: [], edges: [], alpha: 1, t: 0, zoom: 1, panX: 0, panY: 0, rot: 0,
                         yaw: 0.5, pitch: -0.32, flat: 0, userMoved: false, fitted: false, target: null, lit: null,
                         ox: 0, oy: 0, oz: 0,
                         stars: [], order: [] })
    readonly property real eye: 1500      // the camera's distance (world units): the strength of the perspective

    // the look's defaults (also what Reset goes back to); Main.peerGraphCfg holds only what was changed
    readonly property var defaults: ({ mode: "3d", glow: 0.39, size: 0.48, motion: 0.27, spin: 0.29, labels: true })
    function c(k) { return cfg && cfg[k] !== undefined ? cfg[k] : defaults[k] }
    readonly property bool is3d: { look.rev; return c("mode") === "3d" }
    function setMode(m) {
        if (cfg) cfg.mode = m
        look.rev++
        sim.alpha = Math.max(sim.alpha, 0.4)          // the layout spreads into depth, or folds flat
    }

    // -- data -> nodes and links -----------------------------------------------------------------------------------
    function host(address) { return page.host(address) }
    function rgbOf(hex) {
        const v = parseInt(hex.slice(1), 16)
        return ((v >> 16) & 255) + "," + ((v >> 8) & 255) + "," + (v & 255)
    }
    // a point on a sphere of radius d around (bx, by, bz)
    function around(bx, by, bz, d) {
        const u = Math.random() * 2 - 1, a = Math.random() * Math.PI * 2, s = Math.sqrt(1 - u * u)
        return [bx + Math.cos(a) * s * d, by + Math.sin(a) * s * d, bz + (is3d ? u * d : 0)]
    }
    function node(key, kind, near) {
        let n = sim.nodes[key]
        if (!n) {
            const d = kind === "video" ? 170 + Math.random() * 40 : 30 + Math.random() * 30
            const p = around(near ? near.x : 0, near ? near.y : 0, near ? near.z : 0, d)
            n = sim.nodes[key] = { key: key, kind: kind, x: p[0], y: p[1], z: p[2], vx: 0, vy: 0, vz: 0,
                                   fixed: kind === "you", phase: Math.random() * 6.28, r: 6, born: sim.t,
                                   reach: Math.random(),
                                   sx: 0, sy: 0, sf: 1, depth: 0 }
            sim.changed = true
        }
        if (!n.seen) { n.seen = true; n.rows = []; n.down = 0; n.up = 0; n.deg = 0; n.seed = false }   // once per refresh
        return n
    }
    function rebuild() {
        if (!page) return
        for (const k in sim.nodes) sim.nodes[k].seen = false
        const you = node("you", "you", null)
        you.x = 0; you.y = 0; you.z = 0
        you.color = "#FFFFFF"; you.rgb = "255,255,255"; you.fam = "you"
        const edges = []
        const groups = page.groups || []
        const counts = {}
        for (const grp of groups) {
            const v = node("v:" + grp.id, "video", you)
            v.label = grp.title; v.color = "#8B93FF"; v.rgb = "139,147,255"; v.fam = "video"; v.lid = grp.id
            for (const r of grp.rows) {
                const p = node(page.peerKey(r), "peer", v)
                p.rows.push({ vid: grp.id, title: grp.title, r: r })
                p.down += r.down; p.up += r.up
                p.fam = page.family(r); p.color = page.familyColor(p.fam); p.rgb = rgbOf(p.color)
                p.label = r.web ? r.address : host(r.address)
                p.client = r.client; p.web = r.web; p.seed = r.seed || p.seed
                v.down += r.down; v.up += r.up; v.deg++
                edges.push({ a: p, b: v, down: r.down, up: r.up, rgb: p.rgb, seed: Math.random() })
            }
            you.down += v.down; you.up += v.up; you.deg++
            edges.push({ a: v, b: you, down: v.down, up: v.up, rgb: "139,147,255", seed: Math.random() })
        }
        // peers seen again this second keep their place; the rest go
        for (const k in sim.nodes) if (!sim.nodes[k].seen) { delete sim.nodes[k]; sim.changed = true }
        sim.list = Object.keys(sim.nodes).map((k) => sim.nodes[k])
        lonely = !sim.list.some((n) => n.kind === "peer")
        for (const n of sim.list) {
            if (n.kind === "peer") {
                counts[n.fam] = (counts[n.fam] || 0) + 1
                n.deg = n.rows.length
                n.vids = {}
                for (const x of n.rows) n.vids["v:" + x.vid] = true
                n.r = 4.2 + 2.4 * Math.log10(1 + (n.down + n.up) / 4096) + (n.seed ? 0.8 : 0) + 2 * (n.deg - 1)
            } else if (n.kind === "video") n.r = 9 + 1.6 * Math.sqrt(n.deg)
            else n.r = 15
        }
        // keep the links' traffic (where the dots are, how fast, how many) from one second to the next, else the dots jump
        const old = {}
        for (const e of sim.edges) old[e.a.key + ">" + e.b.key] = e
        for (const e of edges) {
            const o = old[e.a.key + ">" + e.b.key]
            if (o) { e.seed = o.seed; e.tr = o.tr }
            else e.tr = [{ pos: Math.random(), v: 0, n: 0 }, { pos: Math.random(), v: 0, n: 0 }]
        }
        sim.edges = edges
        if (sim.changed) { sim.alpha = Math.max(sim.alpha, 0.35); sim.changed = false }
        legend = page.families.filter((f) => counts[f]).map((f) => ({ f: f, n: counts[f] }))
        if (selectedKey && !sim.nodes[selectedKey]) selectedKey = ""
        if (hoverKey && !sim.nodes[hoverKey]) { hoverKey = ""; tip = null }
        light()
        info = cardOf(selectedKey)
        if (hoverKey) tip = tipOf(hoverKey)
    }
    // which nodes are lit: the hovered or selected one and its links, the ones the search finds (else all)
    function light() {
        const q = page ? page.query : ""
        const focus = hoverKey || selectedKey
        if (!q && !focus) { sim.lit = null; return }
        const lit = {}
        if (focus && sim.nodes[focus]) {
            lit[focus] = true
            for (const e of sim.edges) {
                if (e.a.key === focus) lit[e.b.key] = true
                if (e.b.key === focus) lit[e.a.key] = true
            }
        }
        if (q) {
            for (const n of sim.list) {
                if (n.kind === "peer" && n.rows.some((x) => page.matches(x.r, x.title))) {
                    lit[n.key] = true
                    for (const x of n.rows) lit["v:" + x.vid] = true
                }
            }
            lit["you"] = true
        }
        sim.lit = lit
    }
    Connections {
        target: g.page
        function onGroupsChanged() { g.rebuild() }
        function onQueryChanged() { g.light() }
    }
    Component.onCompleted: {
        for (let i = 0; i < 160; i++)
            sim.stars.push({ x: Math.random(), y: Math.random(), s: Math.random() < 0.85 ? 1 : 1.6, ph: Math.random() * 6.28,
                             a: 0.15 + Math.random() * 0.35, d: 0.3 + Math.random() * 0.7 })
        rebuild()
    }

    // -- the cards ---------------------------------------------------------------------------------------------------
    function cardOf(key) {
        const n = sim.nodes[key]
        if (!n) return null
        if (n.kind === "you")
            return { kind: "you", down: n.down, up: n.up, videos: n.deg,
                     peers: sim.list.filter((x) => x.kind === "peer").length,
                     sending: page.sendingCount, receiving: page.receivingCount }
        if (n.kind === "video") {
            const peers = sim.edges.filter((e) => e.b === n).map((e) => e.a)
            peers.sort((a, b) => (b.down + b.up) - (a.down + a.up) || (a.label < b.label ? -1 : 1))
            return { kind: "video", title: n.label, down: n.down, up: n.up, count: peers.length,
                     peers: peers.slice(0, 8).map((p) => ({ key: p.key, label: p.label, color: p.color, down: p.down, up: p.up })) }
        }
        return { kind: "peer", label: n.label, client: n.client || "", web: !!n.web, color: n.color,
                 famName: page.familyName(n.fam), down: n.down, up: n.up,
                 rows: n.rows.map((x) => ({ title: x.title, down: x.r.down, up: x.r.up, progress: x.r.progress, seed: x.r.seed,
                                            how: page.howText(x.r), got: x.r.got, sent: x.r.sent })) }
    }
    function tipOf(key) {
        const n = sim.nodes[key]
        if (!n) return null
        const t = n.kind === "you" ? qsTr("You") : n.label
        const sub = n.kind === "peer" ? (n.web ? qsTr("Web seed") : n.client || page.familyName(n.fam))
                  : n.kind === "video" ? qsTr("%n peer(s)", "", n.deg) : qsTr("%n video(s)", "", n.deg)
        return { title: t, sub: sub, down: n.down, up: n.up, color: n.color }
    }
    function select(key, center) {
        selectedKey = key && sim.nodes[key] ? key : ""
        info = cardOf(selectedKey)
        light()
        if (center && selectedKey) {
            const n = sim.nodes[selectedKey]
            const z = Math.max(sim.zoom, 1.2)
            const v = view(n.x, n.y, n.z)
            sim.target = { panX: -v[0] * v[3] * z, panY: -v[1] * v[3] * z, zoom: z }
            sim.userMoved = true
        }
    }
    function selectFirstMatch() {
        if (!page || !page.query) return
        const n = sim.list.find((x) => x.kind === "peer" && x.rows.some((r) => page.matches(r.r, r.title)))
                  || sim.list.find((x) => x.kind === "video" && x.label.toLowerCase().indexOf(page.query) >= 0)
        if (n) select(n.key, true)
    }
    function fit() { sim.userMoved = false; sim.target = null }

    // -- the camera --------------------------------------------------------------------------------------------------
    // world -> camera: turn in the plane (rot), around the vertical (yaw), then tip (pitch); [x, y, depth, scale].
    // The world turns about the middle of what is drawn (ox, oy, oz), not about you: one video's ball sat to the side
    function view(x, y, z) {
        x -= sim.ox; y -= sim.oy; z -= sim.oz
        let c1 = Math.cos(sim.rot), s1 = Math.sin(sim.rot)
        const x0 = x * c1 - y * s1, y0 = x * s1 + y * c1
        const c2 = Math.cos(sim.yaw), s2 = Math.sin(sim.yaw)
        const x1 = x0 * c2 - z * s2, z1 = x0 * s2 + z * c2
        const c3 = Math.cos(sim.pitch), s3 = Math.sin(sim.pitch)
        const y2 = y0 * c3 - z1 * s3, z2 = y0 * s3 + z1 * c3
        return [x1, y2, z2, eye / Math.max(eye * 0.2, eye + z2)]
    }
    // camera -> world, for a direction (dragging a node moves it across the screen)
    function unview(dx, dy) {
        const c3 = Math.cos(sim.pitch), s3 = Math.sin(sim.pitch)
        const y0 = dy * c3, z1 = -dy * s3
        const c2 = Math.cos(sim.yaw), s2 = Math.sin(sim.yaw)
        const x0 = dx * c2 + z1 * s2, z = -dx * s2 + z1 * c2
        const c1 = Math.cos(sim.rot), s1 = Math.sin(sim.rot)
        return [x0 * c1 + y0 * s1, -x0 * s1 + y0 * c1, z]
    }
    function project() {
        const cx = width / 2 + sim.panX, cy = height / 2 + sim.panY
        for (const n of sim.list) {
            const v = view(n.x, n.y, n.z)
            n.sf = v[3]; n.depth = v[2]
            n.sx = cx + v[0] * v[3] * sim.zoom
            n.sy = cy + v[1] * v[3] * sim.zoom
        }
        sim.order = sim.list.slice().sort((a, b) => b.depth - a.depth)        // far first
    }
    function rad(n) { return n.r * c("size") * sim.zoom * n.sf }       // on screen
    function fog(n) { return Math.max(0.35, Math.min(1, 0.55 + (n.sf - 0.85) * 1.6)) }   // far ones fade
    function shown(n) { return n.kind !== "peer" || !hidden[n.fam] }
    function hit(sx, sy) {
        let best = null, bd = 1e9
        for (const n of sim.order) {
            if (!shown(n)) continue
            const d = Math.hypot(n.sx - sx, n.sy - sy)
            const reach = Math.max(7, rad(n)) + 4
            if (d < reach && d - n.sf * 2 < bd) { bd = d - n.sf * 2; best = n }      // nearer ones win a tie
        }
        return best
    }
    function fitZoom() {
        // how far from the middle the camera shows the farthest node (at zoom 1). Grows at once, shrinks slowly:
        // the map turning doesn't make the zoom breathe
        let m = 120
        for (const n of sim.list) {
            if (!shown(n)) continue
            const v = view(n.x, n.y, n.z)
            m = Math.max(m, (Math.hypot(v[0], v[1]) + n.r + 26) * v[3])
        }
        sim.fitM = !sim.fitM || m > sim.fitM ? m : sim.fitM + (m - sim.fitM) * 0.01
        return Math.max(0.15, Math.min(1.5, Math.min(width - 100, height - 60) / 2 / sim.fitM))
    }

    // -- the layout: repulsion between all, springs on the links (in 3D, or flat in 2D) ------------------------------
    // Each video's peers make a ball around it (a ring in 2D), like a dandelion: they sit on a shell whose radius
    // grows with their number and push each other apart over it. Only a ball's own nodes push its peers: you, other
    // videos and their peers pushing them bent every ball into a fan facing away from the rest. The balls keep apart
    // through their videos instead, which never come closer than the two shells and a gap.
    function shell(deg) { return 34 + 15 * Math.sqrt(deg) }
    function strength(p) { return p.kind === "peer" ? 110 : p.kind === "video" ? 500 + 40 * p.deg : 900 }
    function together(p, q) {                          // may p and q push each other?
        if (p.kind === "peer" && q.kind === "peer") { for (const v in p.vids) if (q.vids[v]) return true; return false }
        if (p.kind === "peer") return q.kind === "video" && !!p.vids[q.key]
        if (q.kind === "peer") return p.kind === "video" && !!q.vids[p.key]
        return true
    }
    function tick() {
        const L = sim.list, a = sim.alpha
        const n = L.length
        for (let i = 0; i < n; i++) {
            const p = L[i]
            const sp = strength(p)
            for (let j = i + 1; j < n; j++) {
                const q = L[j]
                if (!together(p, q)) continue
                let dx = p.x - q.x, dy = p.y - q.y, dz = p.z - q.z
                let d2 = dx * dx + dy * dy + dz * dz
                if (d2 < 1) { dx = Math.random() - 0.5; dy = Math.random() - 0.5; dz = is3d ? Math.random() - 0.5 : 0; d2 = 1 }
                if (p.kind === "video" && q.kind === "video") {        // two balls must not overlap
                    const d = Math.sqrt(d2), gap = (shell(p.deg) + shell(q.deg)) * 1.3 + 50   // a cloud reaches 1.4 shells
                    if (d < gap) {
                        const f = (gap - d) / d * 0.12
                        p.vx += dx * f; p.vy += dy * f; p.vz += dz * f
                        q.vx -= dx * f; q.vy -= dy * f; q.vz -= dz * f
                    }
                }
                if (d2 > 640000) continue                      // farther than 800: too far to matter
                const sq = strength(q)
                const f = a / d2
                p.vx += dx * sq * f; p.vy += dy * sq * f; p.vz += dz * sq * f
                q.vx -= dx * sp * f; q.vy -= dy * sp * f; q.vz -= dz * sp * f
            }
        }
        for (const e of sim.edges) {
            const s = e.a, t = e.b
            // a peer's own distance (reach, kept for its life) and the busy ones drawn in: a cloud, not a shell
            const len = t.kind === "you" ? 140 + shell(s.deg)
                      : shell(t.deg) * (0.5 + 0.9 * s.reach) * (e.down + e.up > 0 ? 0.78 : 1)
            const k = t.kind === "you" ? 0.06 : 0.3
            let dx = t.x - s.x, dy = t.y - s.y, dz = t.z - s.z
            const d = Math.max(1, Math.hypot(dx, dy, dz))
            const f = (d - len) / d * a * k
            dx *= f; dy *= f; dz *= f
            const w = t.kind === "you" ? 1 : Math.min(0.85, 1 / Math.max(1, s.deg))   // a hub moves less than a leaf
            t.vx -= dx * (1 - w); t.vy -= dy * (1 - w); t.vz -= dz * (1 - w)
            s.vx += dx * w; s.vy += dy * w; s.vz += dz * w
        }
        // peers of one program drift together inside their video's ball, so a big swarm has lobes, not an even
        // dandelion (that looked made, not grown)
        const lobes = {}
        for (const p of L) {
            if (p.kind !== "peer" || p.deg !== 1) continue
            const key = p.rows[0].vid + "|" + p.fam
            const o = lobes[key] || (lobes[key] = { x: 0, y: 0, z: 0, n: 0 })
            o.x += p.x; o.y += p.y; o.z += p.z; o.n++
        }
        for (const p of L) {
            if (p.kind !== "peer" || p.deg !== 1) continue
            const o = lobes[p.rows[0].vid + "|" + p.fam]
            if (o.n < 3) continue
            const kc = 0.035 * a
            p.vx += (o.x / o.n - p.x) * kc; p.vy += (o.y / o.n - p.y) * kc; p.vz += (o.z / o.n - p.z) * kc
        }
        const flat = !is3d
        for (const p of L) {
            if (p.fixed) { p.vx = 0; p.vy = 0; p.vz = 0; continue }
            p.vx *= 0.58; p.vy *= 0.58; p.vz *= 0.58
            p.x += p.vx; p.y += p.vy; p.z += p.vz
            if (flat) { p.z *= 0.85; p.vz = 0 }
        }
        sim.alpha += (0 - sim.alpha) * 0.02
    }

    // every display frame: move, turn, follow the camera, project, paint
    FrameAnimation {
        running: g.visible
        onTriggered: g.frame(Math.min(0.1, frameTime))
    }
    function frame(dt) {
        sim.t += dt
        if (sim.alpha > 0.004 || mouse.drag || (!is3d && sim.list.some((p) => Math.abs(p.z) > 0.5))) {
            tick()
            if (sim.list.length < 160) tick()                 // small maps settle twice as fast
        }
        const k = 1 - Math.pow(0.0015, dt)
        // traffic moves on: each link's dots advance by their own eased speed. Never sim.t * speed: the rates change
        // every second, and every dot of the map jumped at once (they "blinked in time")
        const ke = 1 - Math.pow(0.2, dt), motion = c("motion")
        for (const e of sim.edges) {
            for (let d = 0; d < 2; d++) {
                const tr = e.tr, rate = d ? e.up : e.down
                const speed = rate > 0 ? (0.22 + 0.14 * Math.log10(1 + rate / 1024)) * motion : 0
                const count = rate > 0 ? Math.max(1, Math.min(5, 1 + Math.log2(rate / 16384))) : 0
                tr[d].v += (speed - tr[d].v) * ke
                tr[d].n += (count - tr[d].n) * ke
                tr[d].pos = (tr[d].pos + dt * tr[d].v) % 1
            }
        }
        // the middle of the map (the turning point) follows the nodes slowly
        let mx = 0, my = 0, mz = 0, mn = 0
        for (const n of sim.list) if (shown(n)) { mx += n.x; my += n.y; mz += n.z; mn++ }
        if (mn) {
            const km = k * 0.5
            sim.ox += (mx / mn - sim.ox) * km; sim.oy += (my / mn - sim.oy) * km; sim.oz += (mz / mn - sim.oz) * km
        }
        // the slow turn (paused under the mouse); 2D lays the world flat and turns it in its plane
        const still = mouse.drag || hoverKey || mouse.orbiting
        if (is3d) {
            if (!still) sim.yaw += dt * c("spin") * 0.16
        } else {
            sim.yaw += (Math.round(sim.yaw / 6.2832) * 6.2832 - sim.yaw) * k
            sim.pitch += (0 - sim.pitch) * k
            if (!still) sim.rot += dt * c("spin") * 0.08
        }
        // the camera: fit everything until you move it; a selected node is brought to the middle
        if (sim.target) {
            sim.panX += (sim.target.panX - sim.panX) * k
            sim.panY += (sim.target.panY - sim.panY) * k
            sim.zoom += (sim.target.zoom - sim.zoom) * k
            if (Math.abs(sim.target.panX - sim.panX) + Math.abs(sim.target.panY - sim.panY) < 0.5) sim.target = null
        } else if (!sim.userMoved) {
            const z = fitZoom()
            sim.fitZ = z
            if (!sim.fitted && sim.list.length > 1) { sim.zoom = z; sim.fitted = true }
            sim.zoom += (z - sim.zoom) * k
            sim.panX += (0 - sim.panX) * k
            sim.panY += (0 - sim.panY) * k
        }
        project()
        if (hoverKey && tip) {
            const n = sim.nodes[hoverKey]
            if (n) { tipX = n.sx; tipY = n.sy - rad(n) }
        }
        const me = sim.nodes["you"]
        if (me) {
            if (Math.abs(me.sx - youX) > 0.5) youX = me.sx
            if (Math.abs(me.sy - youY) > 0.5) youY = me.sy
        }
        placeNames()
        canvas.requestPaint()
    }

    // -- painting ----------------------------------------------------------------------------------------------------
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: -1
            fillGradient: RadialGradient {
                centerX: g.width / 2; centerY: g.height / 2; focalX: centerX; focalY: centerY
                centerRadius: Math.max(g.width, g.height) * 0.75; focalRadius: 0
                GradientStop { position: 0; color: "#121633" }
                GradientStop { position: 0.55; color: "#090B18" }
                GradientStop { position: 1; color: "#04050A" }
            }
            PathRectangle { width: g.width; height: g.height }
        }
    }
    Canvas {
        id: canvas
        anchors.fill: parent
        renderTarget: Canvas.FramebufferObject
        renderStrategy: Canvas.Cooperative
        onPaint: g.paint(getContext("2d"))
    }
    // everything is drawn on the screen from the projected points: links, traffic, then the nodes far to near
    function paint(ctx) {
        const W = width, H = height
        if (W < 10 || H < 10) return
        ctx.reset()                          // the sky under the canvas is a Shape (drawn on the GPU, not here)
        for (const s of sim.stars) {         // far stars drift less as the world turns
            const ox = (sim.panX * 0.06 - sim.yaw * 120 - sim.rot * 60) * s.d, oy = (sim.panY * 0.06 + sim.pitch * 120) * s.d
            const x = ((s.x * W + ox) % W + W) % W, y = ((s.y * H + oy) % H + H) % H
            ctx.fillStyle = "rgba(200,210,255," + (s.a * (0.6 + 0.4 * Math.sin(sim.t * 0.8 + s.ph))).toFixed(3) + ")"
            ctx.fillRect(x, y, s.s, s.s)
        }
        const glow = c("glow"), size = c("size"), motion = c("motion"), z = sim.zoom
        const lit = sim.lit
        const on = (n) => !lit || !!lit[n.key]
        ctx.globalCompositeOperation = "lighter"
        // links
        for (const e of sim.edges) {
            if (!shown(e.a)) continue
            const bright = on(e.a) && on(e.b)
            const busy = e.down > 0 || e.up > 0
            const f = Math.min(fog(e.a), fog(e.b))
            ctx.strokeStyle = "rgba(" + e.rgb + "," + ((bright ? (busy ? 0.42 : 0.16) : 0.04) * f * Math.min(1.6, 0.5 + glow * 0.5)).toFixed(3) + ")"
            ctx.lineWidth = busy ? 1.4 : 1
            ctx.beginPath(); ctx.moveTo(e.a.sx, e.a.sy); ctx.lineTo(e.b.sx, e.b.sy); ctx.stroke()
        }
        // traffic: dots along the links, violet toward you, green from you; more and faster with more speed
        if (motion > 0) {
            for (const e of sim.edges) {
                if (!shown(e.a)) continue
                const bright = on(e.a) && on(e.b)
                const lx = e.b.sx - e.a.sx, ly = e.b.sy - e.a.sy
                const len = Math.hypot(lx, ly)
                if (len < 4) continue
                const tail = Math.min(0.3, 26 * Math.min(1.4, z) / len)      // a comet's tail, ~26 px
                const fg = Math.min(fog(e.a), fog(e.b))
                for (let d = 0; d < 2; d++) {
                    const tr = e.tr[d]
                    if (tr.n < 0.02) continue
                    const dir = d ? -1 : 1
                    const col = d ? "95,227,161" : "170,176,255"
                    // five fixed slots, spread by the link's seed; more speed lights more of them, fading in
                    for (let i = 0; i < 5; i++) {
                        const w = Math.max(0, Math.min(1, tr.n - i))
                        if (w <= 0) break
                        const u = (tr.pos + i / 5 + e.seed * 0.37 + (i * 0.618 % 1) * 0.08) % 1
                        const ends = Math.min(1, u * 7, (1 - u) * 7)           // born and gone softly at the ends
                        const f = dir > 0 ? u : 1 - u
                        const x = e.a.sx + lx * f, y = e.a.sy + ly * f
                        const sf = e.a.sf + (e.b.sf - e.a.sf) * f
                        const r = 2.1 * Math.min(1.6, Math.max(0.7, z * sf)) * size
                        const al = (bright ? 1 : 0.15) * fg * w * ends
                        if (al < 0.01) continue
                        // the tail: three strokes, thinner and fainter going back (a gradient per dot was costly)
                        ctx.lineCap = "round"
                        for (let s = 0; s < 3; s++) {
                            const f0 = Math.max(0, Math.min(1, f - dir * tail * (s + 1) / 3))
                            const f1 = Math.max(0, Math.min(1, f - dir * tail * s / 3))
                            ctx.strokeStyle = "rgba(" + col + "," + (0.42 * al * (1 - s / 3)).toFixed(3) + ")"
                            ctx.lineWidth = r * (1.3 - s * 0.35)
                            ctx.beginPath(); ctx.moveTo(e.a.sx + lx * f0, e.a.sy + ly * f0)
                            ctx.lineTo(e.a.sx + lx * f1, e.a.sy + ly * f1); ctx.stroke()
                        }
                        ctx.fillStyle = "rgba(" + col + "," + (0.16 * al * glow).toFixed(3) + ")"
                        ctx.beginPath(); ctx.arc(x, y, r * 3, 0, 6.2832); ctx.fill()
                        ctx.fillStyle = "rgba(" + col + "," + (0.8 * al).toFixed(3) + ")"
                        ctx.beginPath(); ctx.arc(x, y, r, 0, 6.2832); ctx.fill()
                        ctx.fillStyle = "rgba(255,255,255," + (0.85 * al).toFixed(3) + ")"
                        ctx.beginPath(); ctx.arc(x, y, r * 0.5, 0, 6.2832); ctx.fill()
                    }
                }
            }
        }
        // nobody yet: slow rings go out from you, like a radar looking for peers
        const me = sim.nodes["you"]
        if (lonely && me) {
            ctx.lineWidth = 1.4
            for (let i = 0; i < 3; i++) {
                const ph = (sim.t * 0.28 + i / 3) % 1
                ctx.strokeStyle = "rgba(139,147,255," + (0.5 * (1 - ph) * (1 - ph)).toFixed(3) + ")"
                ctx.beginPath(); ctx.arc(me.sx, me.sy, rad(me) + 8 + ph * 150, 0, 6.2832); ctx.stroke()
            }
        }
        // nodes, far to near: a halo, a coloured body, a white-hot core; busy ones breathe
        for (const n of sim.order) {
            if (!shown(n)) continue
            const a = (on(n) ? 1 : 0.13) * fog(n)
            const busy = n.down > 0 || n.up > 0
            const fresh = Math.min(1, (sim.t - n.born) / 0.6)
            const R = rad(n) * fresh * (busy ? 1 + 0.09 * Math.sin(sim.t * 2.6 + n.phase) : 1)
            if (R <= 0.1 || n.sx < -R * 6 || n.sy < -R * 6 || n.sx > W + R * 6 || n.sy > H + R * 6) continue
            const hg = (busy || n.kind !== "peer" ? 1 : 0.45) * glow
            const hr = R * (2.6 + 1.6 * glow)
            if (hr > 22) {                    // a soft gradient for the big ones; rings of light for the small (cheaper)
                const halo = ctx.createRadialGradient(n.sx, n.sy, R * 0.4, n.sx, n.sy, hr)
                halo.addColorStop(0, "rgba(" + n.rgb + "," + Math.min(1, 0.55 * hg * a).toFixed(3) + ")")
                halo.addColorStop(0.35, "rgba(" + n.rgb + "," + Math.min(1, 0.16 * hg * a).toFixed(3) + ")")
                halo.addColorStop(1, "rgba(" + n.rgb + ",0)")
                ctx.fillStyle = halo
                ctx.beginPath(); ctx.arc(n.sx, n.sy, hr, 0, 6.2832); ctx.fill()
            } else {
                ctx.fillStyle = "rgba(" + n.rgb + "," + Math.min(1, 0.07 * hg * a).toFixed(3) + ")"
                ctx.beginPath(); ctx.arc(n.sx, n.sy, hr * 0.8, 0, 6.2832); ctx.fill()
                ctx.beginPath(); ctx.arc(n.sx, n.sy, hr * 0.45, 0, 6.2832); ctx.fill()
                ctx.beginPath(); ctx.arc(n.sx, n.sy, R * 1.6, 0, 6.2832); ctx.fill()
            }
            ctx.fillStyle = "rgba(" + n.rgb + "," + (0.85 * a).toFixed(3) + ")"
            ctx.beginPath(); ctx.arc(n.sx, n.sy, R, 0, 6.2832); ctx.fill()
            ctx.fillStyle = "rgba(255,255,255," + ((n.kind === "you" ? 0.95 : 0.7) * a).toFixed(3) + ")"
            ctx.beginPath(); ctx.arc(n.sx, n.sy, R * (n.kind === "you" ? 0.62 : 0.45), 0, 6.2832); ctx.fill()
        }
        ctx.globalCompositeOperation = "source-over"
        // the selected node: a ring
        const sel = sim.nodes[selectedKey]
        if (sel && shown(sel)) {
            ctx.strokeStyle = "rgba(255,255,255,0.9)"
            ctx.lineWidth = 1.6
            ctx.beginPath(); ctx.arc(sel.sx, sel.sy, rad(sel) + 5, 0, 6.2832); ctx.stroke()
        }
        // names of you and the videos (peers' names are Text items: see placeNames)
        ctx.textAlign = "center"
        ctx.lineWidth = 3
        for (const n of sim.order) {
            if (n.kind === "peer") continue
            if (n.sx < -50 || n.sy < -20 || n.sx > W + 50 || n.sy > H + 20) continue
            const a = (on(n) ? 1 : 0.3) * fog(n)
            let t = n.kind === "you" ? qsTr("You") : n.label || ""
            if (t.length > 34) t = t.slice(0, 32) + "…"
            ctx.font = "bold " + (n.kind === "you" ? 13 : 12) + "px '" + Theme.font + "'"
            const y = n.sy + rad(n) + 17
            ctx.strokeStyle = "rgba(4,5,10," + (0.85 * a).toFixed(3) + ")"
            ctx.strokeText(t, n.sx, y)
            ctx.fillStyle = "rgba(234,236,246," + a.toFixed(3) + ")"
            ctx.fillText(t, n.sx, y)
        }
    }

    // Peers' names: every peer when "Name every peer" is on or when you zoomed in well past the fit, else the lit ones.
    // Past the fit, not past a fixed zoom: with few peers the fit alone zooms in that far, and the switch did nothing. They are Text items
    // from a pool, laid over the canvas and moved every frame: the Canvas draws text in software, and naming every
    // peer there took the map from ~88 to ~15 fps.
    property int namePool: 0
    function placeNames() {
        const W = width, H = height
        const all = c("labels") || (sim.userMoved && sim.zoom >= Math.min(5, 1.6 * (sim.fitZ || 1)))
        const focus = sim.nodes[hoverKey || selectedKey]
        const lit = sim.lit
        let i = 0
        for (const n of sim.order) {
            if (n.kind !== "peer" || !shown(n)) continue
            const lighted = n.key === hoverKey || n.key === selectedKey || (focus && focus.kind === "peer" && lit && lit[n.key])
            if (!all && !lighted) continue
            if (n.sx < -50 || n.sy < -20 || n.sx > W + 50 || n.sy > H + 20) continue
            if (i >= namePool) { namePool = Math.max(32, namePool * 2); break }   // grow the pool; placed next frame
            const t = names.itemAt(i++)
            if (!t) break
            let s = n.label || ""
            if (s.length > 28) s = s.slice(0, 13) + "…" + s.slice(-13)
            if (t.text !== s) t.text = s
            t.color = n.color
            t.x = n.sx - t.width / 2
            t.y = n.sy + rad(n) + 3
            t.z = lighted ? 1 : 0
            t.opacity = 0.95 * (!lit || lit[n.key] ? 1 : 0.3) * fog(n)
            t.visible = true
        }
        for (let j = i; j < namePool; j++) { const t = names.itemAt(j); if (t && t.visible) t.visible = false }
    }
    Item {
        anchors.fill: parent
        Repeater {
            id: names
            model: g.namePool
            Text {
                visible: false
                font.family: Theme.mono; font.pixelSize: 10
                style: Text.Outline; styleColor: "#D904050A"
            }
        }
    }

    // -- the mouse: 3D drag turns the world (right-drag or Shift moves it), 2D drag moves it; a node is dragged ---------
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        property var drag: null
        property real px: 0
        property real py: 0
        property real lx: 0
        property real ly: 0
        property bool moved: false
        property bool orbiting: false
        property bool panning: false
        cursorShape: orbiting || panning ? Qt.ClosedHandCursor : g.hoverKey ? Qt.PointingHandCursor : Qt.ArrowCursor
        onPressed: (m) => {
            px = lx = m.x; py = ly = m.y; moved = false
            drag = m.button === Qt.LeftButton ? g.hit(m.x, m.y) : null
            if (drag) drag.fixed = true
        }
        onPositionChanged: (m) => {
            if (!pressed) {
                const n = g.hit(m.x, m.y)
                const k = n ? n.key : ""
                if (k !== g.hoverKey) { g.hoverKey = k; g.tip = k ? g.tipOf(k) : null; g.light() }
                return
            }
            if (Math.abs(m.x - px) + Math.abs(m.y - py) > 4) moved = true
            if (!moved) return
            const dx = m.x - lx, dy = m.y - ly
            if (drag) {
                if (drag.kind !== "you") {
                    const w = g.unview(dx / (g.sim.zoom * drag.sf), dy / (g.sim.zoom * drag.sf))
                    drag.x += w[0]; drag.y += w[1]; drag.z += w[2]
                    drag.vx = 0; drag.vy = 0; drag.vz = 0
                    g.sim.alpha = Math.max(g.sim.alpha, 0.2)
                }
            } else if (g.is3d && !(pressedButtons & Qt.RightButton) && !(m.modifiers & Qt.ShiftModifier)) {
                orbiting = true
                g.sim.yaw += dx * 0.008
                g.sim.pitch = Math.max(-1.45, Math.min(1.45, g.sim.pitch - dy * 0.008))
            } else {
                panning = true
                g.sim.panX += dx; g.sim.panY += dy
                g.sim.userMoved = true; g.sim.target = null
            }
            lx = m.x; ly = m.y
        }
        onReleased: (m) => {
            if (drag && drag.kind !== "you") drag.fixed = false
            if (!moved && m.button === Qt.LeftButton) g.select(drag ? drag.key : "")
            drag = null; orbiting = false; panning = false
        }
        onDoubleClicked: (m) => {
            const n = g.hit(m.x, m.y)
            if (n) g.select(n.key, true); else g.fit()
        }
        onExited: { g.hoverKey = ""; g.tip = null; g.light() }
        onWheel: (w) => {
            // zoom about the mouse: the point under it stays put
            const z0 = g.sim.zoom
            const z1 = Math.max(0.2, Math.min(6, z0 * Math.pow(1.0018, w.angleDelta.y)))
            const cx = g.width / 2, cy = g.height / 2
            g.sim.panX = w.x - cx - (w.x - cx - g.sim.panX) * z1 / z0
            g.sim.panY = w.y - cy - (w.y - cy - g.sim.panY) * z1 / z0
            g.sim.zoom = z1
            g.sim.userMoved = true; g.sim.target = null
        }
    }

    // -- the hovered node's short card -------------------------------------------------------------------------------
    Rectangle {
        visible: !!g.tip && !mouse.pressed
        x: Math.max(8, Math.min(g.width - width - 8, g.tipX - width / 2))
        y: Math.max(8, g.tipY - height - 14)
        width: tipCol.implicitWidth + 22
        height: tipCol.implicitHeight + 14
        radius: 10
        color: Qt.rgba(14 / 255, 16 / 255, 28 / 255, 0.92)
        border.color: Qt.rgba(1, 1, 1, 0.1)
        Column {
            id: tipCol
            anchors.centerIn: parent
            spacing: 2
            Text {
                text: g.tip ? g.tip.title : ""
                font.family: Theme.mono; font.pixelSize: 12; color: "#F1F3F7"
            }
            Text {
                text: g.tip ? g.tip.sub + "   ↓ " + Theme.rate(g.tip.down) + "  ↑ " + Theme.rate(g.tip.up) : ""
                font.family: Theme.font; font.pixelSize: 11; color: "#9CA4B3"
            }
        }
    }

    // -- the legend (top left): the programs on the map; click one to hide it -------------------------------------
    Rectangle {
        id: legendCard
        objectName: "peerLegend"
        anchors { left: parent.left; top: parent.top; margins: 16 }
        width: 236
        height: legendCol.implicitHeight + 24
        radius: 14
        color: Qt.rgba(12 / 255, 14 / 255, 26 / 255, 0.82)
        border.color: Qt.rgba(1, 1, 1, 0.08)
        visible: g.legend.length > 0
        ColumnLayout {
            id: legendCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
            spacing: 4
            Text {
                text: qsTr("Programs")
                font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: "#F1F3F7"
                Layout.bottomMargin: 2
            }
            Repeater {
                model: g.legend
                Rectangle {
                    id: lrow
                    required property var modelData
                    readonly property bool off: !!g.hidden[modelData.f]
                    Layout.fillWidth: true
                    implicitHeight: 24
                    radius: 6
                    color: lhover.hovered ? Qt.rgba(1, 1, 1, 0.06) : "transparent"
                    HoverHandler { id: lhover; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        onTapped: {
                            const h = Object.assign({}, g.hidden)
                            if (h[lrow.modelData.f]) delete h[lrow.modelData.f]; else h[lrow.modelData.f] = true
                            g.hidden = h
                        }
                    }
                    RowLayout {
                        anchors { fill: parent; leftMargin: 4; rightMargin: 4 }
                        spacing: 8
                        ClientBadge {
                            size: 16
                            family: lrow.modelData.f
                            tint: g.page.familyColor(lrow.modelData.f)
                            off: lrow.off
                        }
                        Text {
                            Layout.fillWidth: true
                            text: g.page.familyName(lrow.modelData.f)
                            font.family: Theme.font; font.pixelSize: 12
                            color: lrow.off ? "#6B7383" : "#D9DCE6"
                            font.strikeout: lrow.off
                            elide: Text.ElideRight
                        }
                        Text {
                            text: lrow.modelData.n
                            font.family: Theme.mono; font.pixelSize: 11; color: "#8A93A3"
                        }
                    }
                }
            }
            Rectangle { Layout.fillWidth: true; Layout.topMargin: 4; Layout.bottomMargin: 2; height: 1; color: Qt.rgba(1, 1, 1, 0.08) }
            RowLayout {
                spacing: 12
                Row {
                    spacing: 5
                    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 7; height: 7; radius: 3.5; color: "#AAB0FF" }
                    Text { text: qsTr("To you"); font.family: Theme.font; font.pixelSize: 11; color: "#9CA4B3" }
                }
                Row {
                    spacing: 5
                    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 7; height: 7; radius: 3.5; color: "#5FE3A1" }
                    Text { text: qsTr("From you"); font.family: Theme.font; font.pixelSize: 11; color: "#9CA4B3" }
                }
            }
            Text {
                Layout.fillWidth: true
                Layout.topMargin: 2
                wrapMode: Text.Wrap; lineHeight: 1.2
                text: g.is3d ? qsTr("Size = speed · Drag to turn · Right-drag to move · Scroll to zoom · Click for details · Double-click to fit")
                             : qsTr("Size = speed · Drag to move · Scroll to zoom · Click for details · Double-click to fit")
                font.family: Theme.font; font.pixelSize: 10; color: "#6F7889"
            }
        }
    }

    // -- 3D | 2D (top right) ---------------------------------------------------------------------------------------
    Rectangle {
        anchors { right: parent.right; top: parent.top; margins: 16 }
        width: modeRow.implicitWidth + 8
        height: 36
        radius: 10
        color: Qt.rgba(12 / 255, 14 / 255, 26 / 255, 0.82)
        border.color: Qt.rgba(1, 1, 1, 0.1)
        Row {
            id: modeRow
            anchors.centerIn: parent
            spacing: 2
            Repeater {
                model: [{ m: "3d", label: "3D", icon: "cube" }, { m: "2d", label: "2D", icon: "graph" }]
                Rectangle {
                    id: mb
                    required property var modelData
                    readonly property bool on: (g.is3d ? "3d" : "2d") === modelData.m
                    objectName: "peerMode_" + modelData.m
                    width: mbRow.implicitWidth + 20; height: 28; radius: 7
                    color: on ? "#3B6FF0" : mbHover.hovered ? Qt.rgba(1, 1, 1, 0.06) : "transparent"
                    HoverHandler { id: mbHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: g.setMode(mb.modelData.m) }
                    Row {
                        id: mbRow
                        anchors.centerIn: parent
                        spacing: 6
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: mb.modelData.icon; size: 13; color: mb.on ? "white" : "#9CA4B3" }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: mb.modelData.label
                            font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold
                            color: mb.on ? "white" : "#9CA4B3"
                        }
                    }
                }
            }
        }
    }

    // -- the selected node's card (bottom left) ----------------------------------------------------------------------
    Rectangle {
        id: card
        objectName: "peerCard"
        visible: !!g.info
        anchors { left: parent.left; bottom: parent.bottom; margins: 16 }
        width: 340
        height: Math.min(cardCol.implicitHeight + 28, g.height - legendCard.height - 48)
        radius: 14
        color: Qt.rgba(12 / 255, 14 / 255, 26 / 255, 0.9)
        border.color: Qt.rgba(1, 1, 1, 0.08)
        clip: true
        readonly property var i: g.info || ({})
        AppButton {
            anchors { right: parent.right; top: parent.top; margins: 6 }
            kind: "ghost"; compact: true; implicitWidth: 28; implicitHeight: 28
            iconName: "close"; iconSize: 13; ink: "#9CA4B3"
            Accessible.name: qsTr("Close")
            onClicked: g.select("")
        }
        Flickable {
            anchors { fill: parent; margins: 14 }
            contentHeight: cardCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ColumnLayout {
                id: cardCol
                width: parent.width
                spacing: 6
                // kind line
                Text {
                    text: card.i.kind === "peer" ? card.i.famName : card.i.kind === "video" ? qsTr("Video") : qsTr("You")
                    font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold
                    color: card.i.kind === "peer" ? card.i.color : "#AAB0FF"
                    font.capitalization: Font.AllUppercase; font.letterSpacing: 0.6
                }
                Text {
                    Layout.fillWidth: true
                    Layout.rightMargin: 26
                    visible: card.i.kind !== "you"
                    text: card.i.kind === "peer" ? card.i.label : card.i.title || ""
                    font.family: card.i.kind === "peer" ? Theme.mono : Theme.font
                    font.pixelSize: 14; font.weight: Font.DemiBold; color: "#F1F3F7"
                    wrapMode: Text.WrapAnywhere; maximumLineCount: 2; elide: Text.ElideRight
                }
                Text {
                    visible: card.i.kind === "peer" && !card.i.web && card.i.client !== ""
                    text: card.i.client || ""
                    font.family: Theme.font; font.pixelSize: 12; color: "#9CA4B3"
                }
                Text {
                    text: card.i.kind === "you"
                          ? qsTr("%n video(s)", "", card.i.videos || 0) + "  ·  " + qsTr("%n peer(s)", "", card.i.peers || 0)
                            + "\n" + qsTr("Sending to you: %1").arg(card.i.sending || 0) + "  ·  " + qsTr("Getting from you: %1").arg(card.i.receiving || 0)
                          : card.i.kind === "video" ? qsTr("%n peer(s)", "", card.i.count || 0) : ""
                    visible: text !== ""
                    lineHeight: 1.2
                    font.family: Theme.font; font.pixelSize: 12; color: "#9CA4B3"
                }
                Row {
                    spacing: 14
                    Text { text: "↓ " + Theme.rate(card.i.down || 0); font.family: Theme.mono; font.pixelSize: 12; color: card.i.down > 0 ? "#AAB0FF" : "#6F7889" }
                    Text { text: "↑ " + Theme.rate(card.i.up || 0); font.family: Theme.mono; font.pixelSize: 12; color: card.i.up > 0 ? "#5FE3A1" : "#6F7889" }
                }
                // a peer: each video it shares with you
                Repeater {
                    model: card.i.kind === "peer" ? card.i.rows : []
                    Rectangle {
                        id: vrow
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        implicitHeight: vcol.implicitHeight + 16
                        radius: 10
                        color: Qt.rgba(1, 1, 1, 0.04)
                        border.color: Qt.rgba(1, 1, 1, 0.06)
                        ColumnLayout {
                            id: vcol
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 10 }
                            spacing: 4
                            Text {
                                Layout.fillWidth: true
                                text: vrow.modelData.title
                                font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: "#E6E8F0"
                                elide: Text.ElideRight
                            }
                            Text {
                                Layout.fillWidth: true
                                text: vrow.modelData.how
                                font.family: Theme.font; font.pixelSize: 11; color: "#8A93A3"
                                wrapMode: Text.Wrap
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 4; radius: 2; color: Qt.rgba(1, 1, 1, 0.08)
                                    Rectangle {
                                        height: parent.height; radius: 2
                                        width: parent.width * (vrow.modelData.progress || 0)
                                        color: vrow.modelData.seed ? "#5FE3A1" : "#8B93FF"
                                    }
                                }
                                Text {
                                    text: vrow.modelData.seed ? qsTr("Whole") : Math.floor((vrow.modelData.progress || 0) * 100) + "%"
                                    font.family: Theme.font; font.pixelSize: 11; color: vrow.modelData.seed ? "#5FE3A1" : "#9CA4B3"
                                }
                            }
                            Text {
                                text: "↓ " + Theme.rate(vrow.modelData.down) + "   ↑ " + Theme.rate(vrow.modelData.up) + "   ·   "
                                      + qsTr("Got %1 · sent %2 since connecting").arg(Theme.bytes(vrow.modelData.got || 0)).arg(Theme.bytes(vrow.modelData.sent || 0))
                                font.family: Theme.font; font.pixelSize: 10; color: "#6F7889"
                            }
                        }
                    }
                }
                // a video: its busiest peers, click one to go to it
                Repeater {
                    model: card.i.kind === "video" ? card.i.peers : []
                    Rectangle {
                        id: prow
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 26
                        radius: 6
                        color: phover.hovered ? Qt.rgba(1, 1, 1, 0.06) : "transparent"
                        HoverHandler { id: phover; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: g.select(prow.modelData.key, true) }
                        RowLayout {
                            anchors { fill: parent; leftMargin: 4; rightMargin: 4 }
                            spacing: 8
                            Rectangle { implicitWidth: 8; implicitHeight: 8; radius: 4; color: prow.modelData.color }
                            Text {
                                Layout.fillWidth: true
                                text: prow.modelData.label
                                font.family: Theme.mono; font.pixelSize: 11; color: "#D9DCE6"
                                elide: Text.ElideMiddle
                            }
                            Text {
                                text: "↓ " + Theme.rate(prow.modelData.down)
                                font.family: Theme.mono; font.pixelSize: 10; color: prow.modelData.down > 0 ? "#AAB0FF" : "#6F7889"
                            }
                        }
                    }
                }
                Text {
                    visible: card.i.kind === "video" && card.i.count > 8
                    text: qsTr("and %n more", "", (card.i.count || 0) - 8)
                    font.family: Theme.font; font.pixelSize: 11; color: "#6F7889"
                }
            }
        }
    }

    // -- the look (bottom right): a gear that opens sliders --------------------------------------------------------
    AppButton {
        id: gear
        objectName: "peerLookButton"
        anchors { right: parent.right; bottom: parent.bottom; margins: 16 }
        kind: "ghost"; implicitWidth: 40; implicitHeight: 40; pill: true
        iconName: "settings"; iconSize: 18; ink: look.visible ? "#AAB0FF" : "#9CA4B3"
        Accessible.name: qsTr("Look of the map")
        background: Rectangle { radius: 20; color: Qt.rgba(12 / 255, 14 / 255, 26 / 255, 0.82); border.color: Qt.rgba(1, 1, 1, 0.1) }
        onClicked: look.visible = !look.visible
    }
    AppButton {
        anchors { right: gear.left; bottom: parent.bottom; margins: 16; rightMargin: 8 }
        kind: "ghost"; implicitWidth: 40; implicitHeight: 40; pill: true
        iconName: "target"; iconSize: 18; ink: "#9CA4B3"
        Accessible.name: qsTr("Fit to the window")
        background: Rectangle { radius: 20; color: Qt.rgba(12 / 255, 14 / 255, 26 / 255, 0.82); border.color: Qt.rgba(1, 1, 1, 0.1) }
        onClicked: g.fit()
    }
    Rectangle {
        id: look
        objectName: "peerLook"
        visible: false
        anchors { right: parent.right; bottom: gear.top; margins: 16; bottomMargin: 10 }
        width: 290
        height: lookCol.implicitHeight + 26
        radius: 14
        color: Qt.rgba(12 / 255, 14 / 255, 26 / 255, 0.92)
        border.color: Qt.rgba(1, 1, 1, 0.08)
        property int rev: 0                  // bumps when Reset puts every slider back
        ColumnLayout {
            id: lookCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 13 }
            spacing: 6
            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Look of the map")
                    font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: "#F1F3F7"
                }
                AppButton {
                    kind: "ghost"; compact: true; implicitHeight: 26
                    text: qsTr("Reset"); ink: "#9CA4B3"
                    onClicked: {
                        if (!g.cfg) return
                        for (const k of ["glow", "size", "motion", "spin", "labels"]) delete g.cfg[k]
                        look.rev++
                    }
                }
            }
            Repeater {
                model: [{ k: "glow", label: qsTr("Glow"), icon: "sun", from: 0, to: 2.5 },
                        { k: "size", label: qsTr("Node size"), icon: "sizeFill", from: 0.4, to: 2.5 },
                        { k: "motion", label: qsTr("Traffic dots"), icon: "motion", from: 0, to: 2.5 },
                        { k: "spin", label: qsTr("Turn"), icon: "replay", from: 0, to: 2 }]
                RowLayout {
                    id: srow
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 8
                    Icon { name: srow.modelData.icon; size: 14; color: "#8A93A3" }
                    Text {
                        Layout.preferredWidth: 88
                        text: srow.modelData.label
                        font.family: Theme.font; font.pixelSize: 12; color: "#C9CED8"
                        elide: Text.ElideRight
                    }
                    Slider {
                        id: sl
                        Layout.fillWidth: true
                        from: srow.modelData.from; to: srow.modelData.to
                        value: { look.rev; return g.c(srow.modelData.k) }
                        onMoved: if (g.cfg) g.cfg[srow.modelData.k] = value
                        background: Rectangle {
                            x: sl.leftPadding; y: sl.topPadding + sl.availableHeight / 2 - 2
                            width: sl.availableWidth; height: 4; radius: 2; color: Qt.rgba(1, 1, 1, 0.1)
                            Rectangle { width: sl.visualPosition * parent.width; height: 4; radius: 2; color: "#8B93FF" }
                        }
                        handle: Rectangle {
                            x: sl.leftPadding + sl.visualPosition * (sl.availableWidth - width)
                            y: sl.topPadding + sl.availableHeight / 2 - 7
                            width: 14; height: 14; radius: 7; color: "#F1F3F7"
                        }
                    }
                    Text {
                        Layout.preferredWidth: 30
                        horizontalAlignment: Text.AlignRight
                        text: sl.value.toFixed(2)
                        font.family: Theme.mono; font.pixelSize: 11; color: "#8A93A3"
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Icon { name: "info"; size: 14; color: "#8A93A3" }
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Name every peer")
                    font.family: Theme.font; font.pixelSize: 12; color: "#C9CED8"
                }
                Switch {
                    id: labelsSwitch
                    checked: { look.rev; return g.c("labels") }
                    onToggled: if (g.cfg) g.cfg.labels = checked
                    indicator: Rectangle {
                        implicitWidth: 34; implicitHeight: 20; radius: 10
                        x: labelsSwitch.leftPadding; y: parent.height / 2 - height / 2
                        color: labelsSwitch.checked ? "#5A63E6" : Qt.rgba(1, 1, 1, 0.14)
                        Rectangle {
                            x: labelsSwitch.checked ? parent.width - width - 3 : 3
                            anchors.verticalCenter: parent.verticalCenter
                            width: 14; height: 14; radius: 7; color: "white"
                            Behavior on x { NumberAnimation { duration: 120 } }
                        }
                    }
                }
            }
        }
    }
}
