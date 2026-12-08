import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Shapes

// The Peers page's World view: where your peers are. The countries are drawn as vector shapes (Natural Earth, Equal
// Earth projection, from backend.worldMap), each tinted by how many of your peers are in it, and a curved line runs
// from you to every peer, in the colour of its program (as on the graph), with dots moving along it: violet toward
// you, green from you. Countries come from each peer's address, looked up on this computer (geo: a table from DB-IP,
// nothing is sent); you are in the country of your public address as libtorrent heard it, else your system's region.
// The countries are GPU Shapes under one transform (moving and zooming them redraws nothing); lines and dots are a
// Canvas on top, labels are Text items. Scroll to zoom, drag to move, click a country for its peers, double-click to fit.
Item {
    id: w
    clip: true
    property var page: null
    property var map: null               // backend.worldMap(): bounds, shapes, boxes, points, names (parsed)
    property var rings: []               // [{ code, paths }] for the Shapes (Qt.point lists)
    property var countries: []           // the panel's rows, most peers first: { code, name, n, down, up, fams, peers }
    property var byCode: ({})
    property int maxN: 1
    property int lanCount: 0
    property int unknownCount: 0
    property var peers: []               // one per peer address: { key, r, code, wx, wy, down, up, fam, color, match }
    property string home: ""             // our country
    property bool homeGuessed: true      // from the system's region, not our public address
    property string hoverCode: ""
    property string selectedCode: ""
    property var tip: null
    property real tipX: 0
    property real tipY: 0
    property real t: 0                   // seconds, for the moving dots and your pulse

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

    function loadMap() {
        const m = JSON.parse(backend.worldMap())
        const out = []
        for (const code in m.shapes) {
            const paths = m.shapes[code].map((f) => {
                const pts = []
                for (let i = 0; i < f.length; i += 2) pts.push(Qt.point(f[i], f[i + 1]))
                pts.push(Qt.point(f[0], f[1]))
                return pts
            })
            out.push({ code: code, paths: paths })
        }
        map = m
        rings = out
        rebuild()
    }
    onVisibleChanged: if (visible && !map) loadMap()
    Component.onCompleted: if (visible) loadMap()
    Connections {
        target: backend
        function onLangChanged() { w.map = null; w.rings = []; if (w.visible) w.loadMap() }
    }
    Connections {
        target: w.page
        function onGroupsChanged() { if (w.visible && w.map) w.rebuild() }
        function onQueryChanged() { if (w.map) w.rebuild() }
    }

    function hash(s) {
        let h = 2166136261
        for (let i = 0; i < s.length; i++) { h ^= s.charCodeAt(i); h = Math.imul(h, 16777619) }
        return (h >>> 0) / 4294967296
    }
    function nameOf(code) { return map && map.names[code] ? map.names[code] : code }

    // -- data -> peers, countries ------------------------------------------------------------------------------------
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
        const by = {}
        let lan = 0, unknown = 0
        const list = []
        for (const key in found) {
            const p = found[key]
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
        byCode = by
        countries = Object.keys(by).map((k) => by[k]).sort((x, y) => y.n - x.n || x.name.localeCompare(y.name))
        maxN = Math.max(1, ...countries.map((c) => c.n))
        const mine = backend.homeCountry()
        const region = (Qt.locale().name.split("_")[1] || "").toUpperCase()
        home = mine || region
        homeGuessed = !mine
        if (selectedCode && !by[selectedCode] && selectedCode !== home) selectedCode = ""
        if (hoverCode) tip = tipOf(hoverCode)
    }

    // a country's colour: land, tinted violet by how many of your peers are in it
    function landColor(code, hovered, selected) {
        const c = byCode[code]
        let col = "#151A2E"
        if (c) col = Qt.tint(col, Qt.rgba(139 / 255, 147 / 255, 1, 0.22 + 0.5 * Math.log(1 + c.n) / Math.log(1 + maxN)))
        else if (code === home) col = "#1D2340"
        if (selected) return Qt.lighter(col, 1.35)
        if (hovered) return Qt.lighter(col, 1.25)
        return col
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

    // -- painting ----------------------------------------------------------------------------------------------------
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: -1
            fillGradient: RadialGradient {
                centerX: w.width / 2; centerY: w.height / 2; focalX: centerX; focalY: centerY
                centerRadius: Math.max(w.width, w.height) * 0.75; focalRadius: 0
                GradientStop { position: 0; color: "#101430" }
                GradientStop { position: 0.6; color: "#080A17" }
                GradientStop { position: 1; color: "#04050A" }
            }
            PathRectangle { width: w.width; height: w.height }
        }
    }
    // the countries: drawn once on the GPU, moved and scaled as one
    Item {
        id: land
        objectName: "worldLand"
        x: w.ox; y: w.oy
        scale: w.s
        transformOrigin: Item.TopLeft
        Repeater {
            model: w.rings
            Shape {
                required property var modelData
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    cosmeticStroke: true
                    strokeWidth: modelData.code === w.selectedCode ? 1.6 : 0.7
                    strokeColor: modelData.code === w.selectedCode ? "#AAB0FF" : w.byCode[modelData.code] ? "#4A5290" : "#262C47"
                    fillColor: w.landColor(modelData.code, modelData.code === w.hoverCode, modelData.code === w.selectedCode)
                    fillRule: ShapePath.OddEvenFill
                    joinStyle: ShapePath.RoundJoin
                    PathMultiline { paths: modelData.paths }
                }
            }
        }
    }
    Canvas {
        id: canvas
        anchors.fill: parent
        renderTarget: Canvas.FramebufferObject
        renderStrategy: Canvas.Cooperative
        onPaint: w.paint(getContext("2d"))
    }
    FrameAnimation {
        running: w.visible && w.map !== null
        onTriggered: { w.t += Math.min(0.1, frameTime); canvas.requestPaint() }
    }
    // a point on the line from you to a peer: a curve that bows up (north), more the longer it is
    function bez(x0, y0, cx, cy, x1, y1, u) {
        const v = 1 - u
        return [v * v * x0 + 2 * v * u * cx + u * u * x1, v * v * y0 + 2 * v * u * cy + u * u * y1]
    }
    function paint(ctx) {
        ctx.reset()
        if (!map) return
        const hx = youX, hy = youY
        const focus = hoverCode || selectedCode
        const q = page ? page.query : ""
        ctx.lineCap = "round"
        // the lines, then the traffic on them, then the peers' dots
        const arcs = []
        for (const p of peers) {
            const x = ox + p.wx * s, y = oy + p.wy * s
            const dx = x - hx, dy = y - hy
            const len = Math.hypot(dx, dy)
            const bow = Math.max(14, len * 0.28)
            // the normal that points up the screen
            let nx = len > 0 ? -dy / len : 0, ny = len > 0 ? dx / len : -1
            if (ny > 0) { nx = -nx; ny = -ny }
            const cx = (hx + x) / 2 + nx * bow, cy = (hy + y) / 2 + ny * bow
            const lit = (!focus || p.code === focus) && (!q || p.match)
            arcs.push({ p: p, x: x, y: y, cx: cx, cy: cy, lit: lit })
        }
        for (const pass of [false, true]) {          // dim ones under the lit ones
            for (const a of arcs) {
                if (a.lit !== pass) continue
                const busy = a.p.down + a.p.up > 0
                ctx.globalAlpha = a.lit ? (busy ? 0.75 : 0.42) : 0.09
                ctx.strokeStyle = a.p.color
                ctx.lineWidth = busy ? 1.4 : 1
                ctx.beginPath(); ctx.moveTo(hx, hy); ctx.quadraticCurveTo(a.cx, a.cy, a.x, a.y); ctx.stroke()
                if (a.lit && busy) {                     // a soft glow under a busy line
                    ctx.globalAlpha = 0.12; ctx.lineWidth = 5
                    ctx.beginPath(); ctx.moveTo(hx, hy); ctx.quadraticCurveTo(a.cx, a.cy, a.x, a.y); ctx.stroke()
                }
            }
        }
        for (const a of arcs) {
            if (!a.lit) continue
            const p = a.p
            for (const dir of ["down", "up"]) {
                const v = p[dir]
                if (v <= 0) continue
                const k = Math.min(4, 1 + Math.floor(Math.log10(1 + v / 8192)))
                ctx.fillStyle = dir === "down" ? "#C3C7FF" : "#7DF0B5"
                ctx.globalAlpha = 0.95
                for (let i = 0; i < k; i++) {
                    let u = (t * 0.35 + p.seed + i / k) % 1
                    if (dir === "down") u = 1 - u              // toward you
                    const pt = bez(hx, hy, a.cx, a.cy, a.x, a.y, u)
                    ctx.beginPath(); ctx.arc(pt[0], pt[1], 1.9, 0, 6.2832); ctx.fill()
                }
            }
        }
        for (const a of arcs) {
            const p = a.p
            const r = 2.2 + Math.min(3, Math.log10(1 + (p.down + p.up) / 4096))
            ctx.globalAlpha = a.lit ? 0.22 : 0.05
            ctx.fillStyle = p.color
            ctx.beginPath(); ctx.arc(a.x, a.y, r + 3, 0, 6.2832); ctx.fill()
            ctx.globalAlpha = a.lit ? 1 : 0.25
            ctx.beginPath(); ctx.arc(a.x, a.y, r, 0, 6.2832); ctx.fill()
        }
        // small places with peers have no shape: a ring marks them
        ctx.globalAlpha = 0.9
        ctx.strokeStyle = "#AAB0FF"; ctx.lineWidth = 1
        for (const c of countries) {
            if (map.shapes[c.code]) continue
            const pt = map.points[c.code]
            ctx.beginPath(); ctx.arc(ox + pt[0] * s, oy + pt[1] * s, 6, 0, 6.2832); ctx.stroke()
        }
        // you: a white dot with a ring going out
        const ph = (t * 0.6) % 1
        ctx.globalAlpha = 0.5 * (1 - ph)
        ctx.strokeStyle = "#FFFFFF"; ctx.lineWidth = 1.5
        ctx.beginPath(); ctx.arc(hx, hy, 6 + ph * 22, 0, 6.2832); ctx.stroke()
        ctx.globalAlpha = 0.25
        ctx.fillStyle = "#FFFFFF"
        ctx.beginPath(); ctx.arc(hx, hy, 9, 0, 6.2832); ctx.fill()
        ctx.globalAlpha = 1
        ctx.beginPath(); ctx.arc(hx, hy, 4.5, 0, 6.2832); ctx.fill()
    }

    // -- labels: the countries with the most peers, and you ----------------------------------------------------------
    Repeater {
        model: w.countries.slice(0, 18)
        Text {
            required property var modelData
            readonly property var pt: w.map ? w.map.points[modelData.code] : [0, 0]
            x: w.ox + pt[0] * w.s - width / 2
            y: w.oy + pt[1] * w.s + 8
            visible: modelData.code !== w.home
            text: modelData.name + "  " + modelData.n
            font.family: Theme.font; font.pixelSize: 11; font.weight: Font.Medium
            color: !w.selectedCode || w.selectedCode === modelData.code ? "#E4E7F2" : "#7C8494"
            style: Text.Outline; styleColor: "#D904050A"
        }
    }
    Text {
        x: w.youX - width / 2
        y: w.youY + 12
        visible: w.map !== null
        text: w.byCode[w.home] ? qsTr("You") + " · " + w.nameOf(w.home) + "  " + w.byCode[w.home].n : qsTr("You")
        font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold
        color: "#FFFFFF"
        style: Text.Outline; styleColor: "#D904050A"
    }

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
        visible: w.tip !== null && !mouse.pressed
        x: Math.min(w.width - width - 8, w.tipX + 14)
        y: Math.max(8, w.tipY - height - 10)
        width: tipCol.implicitWidth + 20
        height: tipCol.implicitHeight + 14
        radius: 10
        color: Qt.rgba(12 / 255, 14 / 255, 26 / 255, 0.92)
        border.color: Qt.rgba(1, 1, 1, 0.1)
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

    // -- the countries (top left) ------------------------------------------------------------------------------------
    Rectangle {
        id: panel
        objectName: "worldCountries"
        anchors { left: parent.left; top: parent.top; margins: 16 }
        width: 236
        height: Math.min(panelCol.implicitHeight + 24, w.height - 32 - (card.visible ? card.height + 12 : 0))
        radius: 14
        clip: true
        color: Qt.rgba(12 / 255, 14 / 255, 26 / 255, 0.82)
        border.color: Qt.rgba(1, 1, 1, 0.08)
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
                    font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: "#F1F3F7"
                }
                Text { text: w.countries.length; font.family: Theme.mono; font.pixelSize: 11; color: "#8A93A3" }
            }
            ListView {
                id: countryList
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(contentHeight, 24 * 12)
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
                    color: on ? Qt.rgba(139 / 255, 147 / 255, 1, 0.18) : chover.hovered ? Qt.rgba(1, 1, 1, 0.06) : "transparent"
                    HoverHandler {
                        id: chover; cursorShape: Qt.PointingHandCursor
                        onHoveredChanged: w.hoverCode = hovered ? crow.modelData.code : (w.hoverCode === crow.modelData.code ? "" : w.hoverCode)
                    }
                    TapHandler { onTapped: w.select(crow.on ? "" : crow.modelData.code) }
                    RowLayout {
                        anchors { fill: parent; leftMargin: 6; rightMargin: 6 }
                        spacing: 8
                        Rectangle {
                            implicitWidth: 8; implicitHeight: 8; radius: 2
                            color: w.landColor(crow.modelData.code, true, false)
                            border.color: "#6C74C8"; border.width: 1
                        }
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
                        Text { text: crow.modelData.n; font.family: Theme.mono; font.pixelSize: 11; color: "#8A93A3" }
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
            Rectangle { Layout.fillWidth: true; Layout.topMargin: 4; Layout.bottomMargin: 2; height: 1; color: Qt.rgba(1, 1, 1, 0.08) }
            Row {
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
                wrapMode: Text.WordWrap
                text: qsTr("A line's colour is the peer's program, as on the graph · Scroll to zoom · Drag to move · Click a country · Double-click to fit")
                font.family: Theme.font; font.pixelSize: 10; color: "#6B7383"; lineHeight: 1.15
            }
        }
    }

    // -- the selected country's card (bottom left): its peers, a click shows one on the graph ------------------------
    Rectangle {
        id: card
        objectName: "worldCard"
        readonly property var c: w.byCode[w.selectedCode] || null
        visible: w.selectedCode !== ""
        anchors { left: parent.left; bottom: parent.bottom; margins: 16 }
        width: 320
        height: cardCol.implicitHeight + 24
        radius: 14
        color: Qt.rgba(12 / 255, 14 / 255, 26 / 255, 0.9)
        border.color: Qt.rgba(1, 1, 1, 0.1)
        ColumnLayout {
            id: cardCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
            spacing: 6
            RowLayout {
                Layout.fillWidth: true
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
    Text {
        anchors { right: fitBtn.left; rightMargin: 12; verticalCenter: fitBtn.verticalCenter }
        text: qsTr("IP locations: DB-IP.com · Map: Natural Earth")
        font.family: Theme.font; font.pixelSize: 10; color: creditHover.hovered ? "#AEB5C3" : "#5C6474"
        font.underline: creditHover.hovered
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
        background: Rectangle { radius: 20; color: Qt.rgba(12 / 255, 14 / 255, 26 / 255, 0.82); border.color: Qt.rgba(1, 1, 1, 0.1) }
        onClicked: { w.selectedCode = ""; w.fit() }
    }
}
