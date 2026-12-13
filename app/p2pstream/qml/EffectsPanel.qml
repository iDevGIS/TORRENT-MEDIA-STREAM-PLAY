import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// Effects (the player's right panel), one page at a time and no tabs, so each opens from its own menu:
// tab "sound" (Audio menu, Ctrl+E) = a ten-band equalizer with presets, and under it the sound space (the sound as
// in a room, a hall, a stadium, a cave: backend soundSpace / soundSpaceAmount, audio.space_filter); tab "picture" (Picture quality menu)
// = brightness, contrast, saturation, gamma and hue. Both are kept for every video until reset (backend eqOn / eqGains /
// pictureAdjust); MpvVideo applies them (equalizer: audio.eq_filter, moved live with af-command; imageAdjust:
// mpv's video equalizer properties). Behind the equalizer, faintly, the sound's spectrum as you hear it (MpvVideo.bands,
// after the equalizer: a boost shows at once), placed on the same frequency scale as the bands.
Item {
    id: fx
    property string tab: "sound"            // sound | picture
    property bool casting: false            // the TV plays the file: nothing here reaches it
    property var mpv: null                  // the player's MpvVideo, for its bands (PlayerPage turns spectrumOn on)
    readonly property bool spectrumShown: visible && tab === "sound" && !casting
    signal close()

    readonly property var bands: ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
    readonly property var gains: backend.eqGains
    readonly property var presets: backend.eqPresetGains()
    readonly property var picture: backend.pictureAdjust
    readonly property real range: 12

    function presetName(id) {
        switch (id) {
        case "flat": return qsTr("Flat")
        case "bass": return qsTr("Bass boost")
        case "treble": return qsTr("Treble boost")
        case "vocal": return qsTr("Vocal")
        case "speech": return qsTr("Speech")
        case "rock": return qsTr("Rock")
        case "pop": return qsTr("Pop")
        case "jazz": return qsTr("Jazz")
        case "classical": return qsTr("Classical")
        case "electronic": return qsTr("Electronic")
        case "hiphop": return qsTr("Hip-hop")
        case "acoustic": return qsTr("Acoustic")
        }
        return qsTr("Custom")
    }
    function spaceName(id) {
        switch (id) {
        case "studio": return qsTr("Studio")
        case "room": return qsTr("Room")
        case "club": return qsTr("Club")
        case "hall": return qsTr("Concert hall")
        case "church": return qsTr("Church")
        case "stadium": return qsTr("Stadium")
        case "cave": return qsTr("Cave")
        }
        return qsTr("Off")
    }
    readonly property var spaces: [""].concat(backend.soundSpaces())
    function toEnd() { soundFlick.contentY = Math.max(0, soundFlick.contentHeight - soundFlick.height) }    // dev: the sound space in view
    function db(v) { return (v > 0 ? "+" : v < 0 ? "−" : "") + Math.abs(v).toFixed(Math.abs(v) % 1 ? 1 : 0) + " dB" }
    function setGain(i, v) {
        const g = fx.gains.slice()
        g[i] = Math.round(v * 2) / 2
        backend.eqGains = g
        if (!backend.eqOn) backend.eqOn = true          // moving a band means you want to hear it
    }
    function setPicture(i, v) {
        const p = fx.picture.slice()
        p[i] = Math.round(v)
        backend.pictureAdjust = p
    }
    readonly property bool pictureEdited: picture.some((v) => v !== 0)

    Rectangle { anchors { top: parent.top; bottom: parent.bottom; left: parent.left } width: 1; color: Theme.line }

    ColumnLayout {
        anchors.fill: parent
        anchors.topMargin: 16
        spacing: 0

        // ---- title and tabs
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 20; Layout.rightMargin: 12
            Icon { name: fx.tab === "picture" ? "sun" : "audio"; size: 17; color: Theme.accent }
            Text {
                Layout.fillWidth: true
                Layout.leftMargin: 4
                text: fx.tab === "picture" ? qsTr("Adjust picture") : qsTr("Sound effects")
                font.family: Theme.font; font.pixelSize: 16; font.weight: Font.Bold; color: Theme.text
            }
            AppButton { kind: "ghost"; compact: true; iconName: "close"; implicitWidth: 32; Accessible.name: qsTr("Close"); onClicked: fx.close() }
        }
        // ---- Sound: the equalizer
        Flickable {
            id: soundFlick
            visible: fx.tab === "sound"
            Layout.fillWidth: true; Layout.fillHeight: true
            Layout.topMargin: 14
            contentHeight: soundCol.implicitHeight + 20
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ColumnLayout {
                id: soundCol
                width: parent.width
                spacing: 10
                Switchy {
                    Layout.leftMargin: 18; Layout.rightMargin: 18
                    title: qsTr("Equalizer")
                    note: backend.eqOn ? fx.presetName(backend.eqPreset) + "  ·  " + qsTr("preamp %1").arg(fx.db(-Math.max(0, ...fx.gains)))
                                       : qsTr("Off: the sound plays as it was made")
                    on: backend.eqOn
                    onFlipped: backend.eqOn = !backend.eqOn
                }

                // the bands: a curve through the ten sliders, ±12 dB
                Item {
                    id: graph
                    Layout.fillWidth: true
                    Layout.leftMargin: 14; Layout.rightMargin: 14
                    implicitHeight: 178
                    opacity: backend.eqOn ? 1 : 0.5
                    readonly property real pad: 22           // room for the value over the handle
                    readonly property real trackH: 124
                    readonly property real colW: width / 10
                    function yOf(g) { return pad + 8 + (1 - (g + fx.range) / (2 * fx.range)) * (trackH - 16) }

                    // the spectrum, faint, under the grid and the curve: 16 bands (40 Hz-16 kHz) eased per frame
                    Canvas {
                        id: spectrum
                        anchors.fill: parent
                        opacity: backend.eqOn ? 0.75 : 1.0      // the graph is at half while the equalizer is off
                        property var target: []
                        property var shown: []
                        property real ref: 0.3
                        property real quiet: 0
                        readonly property real floorY: graph.yOf(-fx.range) + 8
                        readonly property real ceilY: graph.yOf(fx.range) - 8
                        // a band's place on the equalizer's scale: column i is 31.25 Hz x 2^i
                        function xOf(f) { return graph.colW * (Math.log(f / 31.25) / Math.LN2 + 0.5) }
                        readonly property var freqs: Array.from({ length: 16 }, (_, i) => 40 * Math.pow(400, i / 15))
                        Connections {
                            target: fx.spectrumShown ? fx.mpv : null
                            function onBandsChanged() { spectrum.target = fx.mpv.bands || [] }
                        }
                        FrameAnimation {
                            running: fx.spectrumShown
                            onTriggered: {
                                const dt = Math.min(0.1, frameTime), t = spectrum.target, n = 16
                                if (spectrum.shown.length !== n) spectrum.shown = new Array(n).fill(0)
                                let loud = 0
                                for (let i = 0; i < n; i++) loud = Math.max(loud, t[i] || 0)
                                spectrum.ref = Math.max(loud, Math.max(0.3, spectrum.ref - 0.05 * dt))      // auto gain
                                const gain = Math.max(1, Math.min(3, 0.95 / spectrum.ref))
                                let moving = false
                                for (let i = 0; i < n; i++) {
                                    const v = Math.min(1, (t[i] || 0) * gain), c = spectrum.shown[i]
                                    spectrum.shown[i] = c + (v - c) * (1 - Math.exp(-(v > c ? 24 : 7) * dt))
                                    if (spectrum.shown[i] > 0.005) moving = true
                                }
                                spectrum.quiet = moving ? 0 : spectrum.quiet + dt
                                if (spectrum.quiet < 1) spectrum.requestPaint()
                            }
                        }
                        onVisibleChanged: if (!visible) { shown = []; target = [] }
                        onPaint: {
                            const ctx = getContext("2d")
                            ctx.reset()
                            const v = shown
                            if (v.length !== 16) return
                            const h = floorY - ceilY
                            const pts = v.map((l, i) => [xOf(freqs[i]), floorY - Math.max(0, l) * h])
                            const g = ctx.createLinearGradient(pts[0][0], 0, pts[15][0], 0)
                            g.addColorStop(0, "rgba(139,92,255,0.55)")
                            g.addColorStop(0.34, "rgba(91,140,255,0.5)")
                            g.addColorStop(0.68, "rgba(34,211,238,0.45)")
                            g.addColorStop(1, "rgba(61,220,132,0.4)")
                            ctx.beginPath()
                            ctx.moveTo(0, floorY)
                            ctx.lineTo(0, pts[0][1])
                            ctx.lineTo(pts[0][0], pts[0][1])
                            for (let i = 0; i < 15; i++) {
                                const mx = (pts[i][0] + pts[i + 1][0]) / 2
                                ctx.bezierCurveTo(mx, pts[i][1], mx, pts[i + 1][1], pts[i + 1][0], pts[i + 1][1])
                            }
                            ctx.lineTo(width, pts[15][1]); ctx.lineTo(width, floorY); ctx.closePath()
                            ctx.fillStyle = g
                            ctx.globalAlpha = 0.35
                            ctx.fill()
                            ctx.globalAlpha = 0.7
                            ctx.lineWidth = 1.5; ctx.strokeStyle = g; ctx.stroke()
                        }
                    }

                    // grid: +12, +6, 0, −6, −12
                    Repeater {
                        model: [12, 6, 0, -6, -12]
                        Item {
                            required property int modelData
                            x: 0; width: graph.width; height: 1
                            y: graph.yOf(modelData)
                            Rectangle { anchors.fill: parent; color: modelData === 0 ? Theme.dim : Theme.line; opacity: modelData === 0 ? 0.35 : 1 }
                        }
                    }
                    Canvas {
                        id: curve
                        anchors.fill: parent
                        property var g: fx.gains
                        property color ink: Theme.accent
                        onGChanged: requestPaint()
                        onWidthChanged: requestPaint()
                        onInkChanged: requestPaint()
                        onPaint: {
                            const ctx = getContext("2d")
                            ctx.reset()
                            if (!g || g.length < 10) return
                            const pts = g.map((v, i) => [graph.colW * (i + 0.5), graph.yOf(v)])
                            const path = () => {
                                ctx.moveTo(pts[0][0], pts[0][1])
                                for (let i = 0; i < pts.length - 1; i++) {
                                    const mx = (pts[i][0] + pts[i + 1][0]) / 2
                                    ctx.bezierCurveTo(mx, pts[i][1], mx, pts[i + 1][1], pts[i + 1][0], pts[i + 1][1])
                                }
                            }
                            const zero = graph.yOf(0)
                            const fill = ctx.createLinearGradient(0, graph.yOf(fx.range), 0, graph.yOf(-fx.range))
                            fill.addColorStop(0, Qt.rgba(ink.r, ink.g, ink.b, 0.30))
                            fill.addColorStop(0.5, Qt.rgba(ink.r, ink.g, ink.b, 0.04))
                            fill.addColorStop(1, Qt.rgba(ink.r, ink.g, ink.b, 0.30))
                            ctx.beginPath(); path()
                            ctx.lineTo(pts[9][0], zero); ctx.lineTo(pts[0][0], zero); ctx.closePath()
                            ctx.fillStyle = fill; ctx.fill()
                            ctx.beginPath(); path()
                            ctx.lineWidth = 2.5; ctx.strokeStyle = ink; ctx.stroke()
                        }
                    }
                    Row {
                        anchors.fill: parent
                        Repeater {
                            model: 10
                            Item {
                                id: col
                                required property int index
                                readonly property real gain: fx.gains[index] || 0
                                width: graph.colW; height: graph.height
                                Text {         // the value, over the handle while you touch it
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: graph.yOf(col.gain) - 30
                                    visible: band.pressed || band.hovered
                                    text: fx.db(col.gain)
                                    font.family: Theme.mono; font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.text
                                }
                                Slider {
                                    id: band
                                    orientation: Qt.Vertical
                                    x: (parent.width - width) / 2; y: graph.pad
                                    width: 26; height: graph.trackH
                                    padding: 0
                                    from: -fx.range; to: fx.range; stepSize: 0.5
                                    value: col.gain
                                    hoverEnabled: true
                                    onMoved: fx.setGain(col.index, value)
                                    Accessible.name: qsTr("%1 Hz").arg(fx.bands[col.index])
                                    background: Rectangle {
                                        x: (band.width - width) / 2; y: 8
                                        width: 3; height: band.height - 16; radius: 1.5
                                        color: Theme.track
                                    }
                                    handle: Rectangle {
                                        x: (band.width - width) / 2
                                        y: band.visualPosition * (band.height - height)
                                        width: 16; height: 16; radius: 8
                                        color: band.pressed ? Theme.accent : "white"
                                        border.color: Theme.accent; border.width: 3
                                        scale: band.pressed || band.hovered ? 1.15 : 1
                                        Behavior on scale { NumberAnimation { duration: 90 } }
                                    }
                                    TapHandler { acceptedButtons: Qt.LeftButton; onDoubleTapped: fx.setGain(col.index, 0) }
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: graph.pad + graph.trackH + 10
                                    text: fx.bands[col.index]
                                    font.family: Theme.mono; font.pixelSize: 11; color: Theme.dim
                                }
                            }
                        }
                    }
                }

                // ---- presets: twelve tiles, each with its own curve
                Head {
                    icon: "audio"
                    title: qsTr("Presets")
                    lit: backend.eqOn
                    picked: backend.eqOn ? fx.presetName(backend.eqPreset) : qsTr("Off")
                }
                Grid {
                    id: presetGrid
                    Layout.fillWidth: true
                    Layout.leftMargin: 18; Layout.rightMargin: 18
                    columns: 4
                    spacing: 6
                    readonly property real cell: Math.floor((width - 3 * spacing) / 4)
                    Repeater {
                        model: fx.presets
                        Tile {
                            required property var modelData
                            width: presetGrid.cell
                            label: fx.presetName(modelData[0])
                            curve: modelData[1]
                            on: backend.eqOn && backend.eqPreset === modelData[0]
                            onClicked: { backend.setEqPreset(modelData[0]); backend.eqOn = true }
                        }
                    }
                }
                Note {
                    text: (fx.casting ? qsTr("While you cast, the TV plays the sound as it was made.") + " " : "")
                          + qsTr("Drag a band, or double-click it to set it back to 0. The whole sound is turned down by the biggest boost, so it never clips. Kept for every video.")
                }

                // ---- the sound space: the same sound, as in a place
                Rectangle { Layout.fillWidth: true; Layout.leftMargin: 18; Layout.rightMargin: 18; Layout.topMargin: 4; implicitHeight: 1; color: Theme.line }
                Head {
                    icon: "vizWave"
                    title: qsTr("Sound space")
                    lit: backend.soundSpace !== ""
                    picked: backend.soundSpace ? fx.spaceName(backend.soundSpace) : qsTr("Off")
                }
                Grid {
                    id: spaceGrid
                    Layout.fillWidth: true
                    Layout.leftMargin: 18; Layout.rightMargin: 18
                    columns: 4
                    spacing: 6
                    readonly property real cell: Math.floor((width - 3 * spacing) / 4)
                    Repeater {
                        model: fx.spaces
                        Tile {
                            required property string modelData
                            width: spaceGrid.cell
                            label: fx.spaceName(modelData)
                            glyph: "space" + (modelData ? modelData.charAt(0).toUpperCase() + modelData.slice(1) : "Off")
                            on: backend.soundSpace === modelData
                            onClicked: backend.soundSpace = modelData
                        }
                    }
                }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.leftMargin: 18; Layout.rightMargin: 18
                    implicitHeight: 38
                    radius: 12; color: Theme.bg; border.width: 1; border.color: Theme.line
                    opacity: backend.soundSpace ? 1 : 0.45
                    RowLayout {
                        anchors { fill: parent; leftMargin: 14; rightMargin: 14 }
                        spacing: 10
                        Text {
                            text: qsTr("Amount")
                            font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.text
                        }
                        Slider {
                            id: amount
                            Layout.fillWidth: true
                            from: 0; to: 100; stepSize: 1
                            value: backend.soundSpaceAmount
                            enabled: backend.soundSpace !== "" && !fx.casting
                            onMoved: backend.soundSpaceAmount = Math.round(value)
                            Accessible.name: qsTr("Amount")
                            background: Rectangle {
                                x: amount.leftPadding; y: amount.topPadding + amount.availableHeight / 2 - height / 2
                                width: amount.availableWidth; height: 4; radius: 2
                                color: Theme.track
                                Rectangle { width: amount.visualPosition * parent.width; height: parent.height; radius: 2; color: Theme.accent }
                            }
                            handle: Rectangle {
                                x: amount.leftPadding + amount.visualPosition * (amount.availableWidth - width)
                                y: amount.topPadding + amount.availableHeight / 2 - height / 2
                                width: 16; height: 16; radius: 8; color: "white"
                                border.color: Theme.accent; border.width: 3
                            }
                            TapHandler { onDoubleTapped: backend.soundSpaceAmount = 50 }
                        }
                        Text {
                            Layout.preferredWidth: 38
                            horizontalAlignment: Text.AlignRight
                            text: backend.soundSpaceAmount + "%"
                            font.family: Theme.mono; font.pixelSize: 12; color: backend.soundSpace ? Theme.accent : Theme.dim
                        }
                    }
                }
                Note {
                    text: qsTr("Plays the sound as it would ring in that place: its walls answer, sooner in a small one, longer in a big one. Only on this PC: phones, browsers and a TV you cast to hear the sound as it was made. Kept for every video.")
                }
            }
        }

        // ---- Picture: the video equalizer
        Flickable {
            visible: fx.tab === "picture"
            Layout.fillWidth: true; Layout.fillHeight: true
            Layout.topMargin: 14
            contentHeight: picCol.implicitHeight + 20
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ColumnLayout {
                id: picCol
                width: parent.width
                spacing: 6
                Repeater {
                    model: [["sun", qsTr("Brightness")], ["hdr", qsTr("Contrast")], ["sparkle", qsTr("Saturation")],
                            ["vizSine", qsTr("Gamma")], ["globe", qsTr("Hue")]]
                    ColumnLayout {
                        id: adj
                        required property var modelData
                        required property int index
                        readonly property int value: fx.picture[index] || 0
                        Layout.fillWidth: true
                        Layout.leftMargin: 18; Layout.rightMargin: 18
                        spacing: 2
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Icon { name: adj.modelData[0]; size: 15; color: adj.value ? Theme.accent : Theme.dim }
                            Text {
                                Layout.fillWidth: true
                                text: adj.modelData[1]
                                font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
                            }
                            Text {
                                text: (adj.value > 0 ? "+" : adj.value < 0 ? "−" : "") + Math.abs(adj.value)
                                font.family: Theme.mono; font.pixelSize: 12; color: adj.value ? Theme.accent : Theme.dim
                            }
                            AppButton {
                                kind: "ghost"; compact: true; iconName: "replay"; implicitWidth: 28; implicitHeight: 28
                                opacity: adj.value ? 1 : 0; enabled: adj.value !== 0
                                Accessible.name: qsTr("Reset %1").arg(adj.modelData[1])
                                onClicked: fx.setPicture(adj.index, 0)
                            }
                        }
                        Slider {
                            id: pic
                            Layout.fillWidth: true
                            from: -100; to: 100; stepSize: 1
                            value: adj.value
                            enabled: !fx.casting
                            onMoved: fx.setPicture(adj.index, value)
                            Accessible.name: adj.modelData[1]
                            background: Rectangle {
                                x: pic.leftPadding; y: pic.topPadding + pic.availableHeight / 2 - height / 2
                                width: pic.availableWidth; height: 4; radius: 2
                                color: Theme.track
                                // the part from 0 to the value
                                Rectangle {
                                    readonly property real mid: parent.width / 2
                                    readonly property real at: pic.visualPosition * parent.width
                                    x: Math.min(mid, at); width: Math.abs(at - mid); height: parent.height; radius: 2
                                    color: Theme.accent
                                }
                                Rectangle { x: parent.width / 2 - 1; y: -3; width: 2; height: 10; radius: 1; color: Theme.dim; opacity: 0.5 }
                            }
                            handle: Rectangle {
                                x: pic.leftPadding + pic.visualPosition * (pic.availableWidth - width)
                                y: pic.topPadding + pic.availableHeight / 2 - height / 2
                                width: 16; height: 16; radius: 8; color: "white"
                                border.color: Theme.accent; border.width: 3
                            }
                            TapHandler { onDoubleTapped: fx.setPicture(adj.index, 0) }
                        }
                    }
                }
                AppButton {
                    Layout.leftMargin: 18; Layout.topMargin: 8
                    kind: "soft"
                    iconName: "replay"
                    text: qsTr("Reset all")
                    enabled: fx.pictureEdited
                    onClicked: backend.pictureAdjust = [0, 0, 0, 0, 0]
                }
                Text {
                    Layout.fillWidth: true
                    Layout.leftMargin: 18; Layout.rightMargin: 18; Layout.topMargin: 6
                    wrapMode: Text.Wrap
                    font.family: Theme.font; font.pixelSize: 11; color: Theme.faint; lineHeight: 1.25
                    text: (fx.casting ? qsTr("While you cast, the TV shows the picture as it was made.") + " " : "")
                          + qsTr("Double-click a slider to set it back to 0. Kept for every video, so the picture looks the same next time.")
                }
            }
        }
    }

    // a section's heading: its icon, its name, and what is picked on the right
    component Head: RowLayout {
        property string icon: ""
        property string title: ""
        property string picked: ""
        property bool lit: false
        Layout.fillWidth: true
        Layout.leftMargin: 18; Layout.rightMargin: 18
        spacing: 8
        Icon { name: parent.icon; size: 16; color: parent.lit ? Theme.accent : Theme.dim }
        Text {
            Layout.fillWidth: true
            text: parent.title
            font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
        }
        Text {
            text: parent.picked
            font.family: Theme.font; font.pixelSize: 12; color: parent.lit ? Theme.accent : Theme.dim
        }
    }

    component Note: Text {
        Layout.fillWidth: true
        Layout.leftMargin: 18; Layout.rightMargin: 18
        wrapMode: Text.Wrap
        font.family: Theme.font; font.pixelSize: 11; color: Theme.faint; lineHeight: 1.25
    }

    // one choice of several, as a tile of a grid: a picture over its name. The picture is an icon (a sound space)
    // or the curve of ten gains (an equalizer preset)
    component Tile: AbstractButton {
        id: tile
        property string label: ""
        property string glyph: ""
        property var curve: null
        property bool on: false
        readonly property color ink: on ? Theme.accent : hovered ? Theme.text : Theme.dim
        implicitHeight: 52
        hoverEnabled: true
        Accessible.name: label
        Accessible.role: Accessible.RadioButton
        Accessible.checked: on
        background: Rectangle {
            radius: 12
            color: tile.on ? Theme.accentSoft : tile.hovered ? Theme.hover : Theme.bg
            border.width: 1; border.color: tile.on ? Qt.alpha(Theme.accent, 0.6) : Theme.line
        }
        contentItem: Item {
            Icon {
                visible: tile.glyph !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                y: 6
                name: tile.glyph; size: 20; stroke: 1.8; color: tile.ink
            }
            Canvas {         // the preset's curve, 31 Hz to 16 kHz (±7 dB tall: presets stay within that, and ±12 drew them flat)
                id: mini
                visible: tile.curve !== null
                anchors.horizontalCenter: parent.horizontalCenter
                y: 5; width: 44; height: 22
                property color ink: tile.ink
                onInkChanged: requestPaint()
                onPaint: {
                    const ctx = getContext("2d"), g = tile.curve
                    ctx.reset()
                    if (!g || g.length < 10) return
                    const pts = g.map((v, i) => [2 + i * (width - 4) / 9, height / 2 - Math.max(-1, Math.min(1, v / 7)) * (height / 2 - 3)])
                    ctx.beginPath(); ctx.moveTo(0, height / 2); ctx.lineTo(width, height / 2)
                    ctx.lineWidth = 1; ctx.strokeStyle = Qt.alpha(ink, 0.25); ctx.stroke()
                    ctx.beginPath(); ctx.moveTo(pts[0][0], pts[0][1])
                    for (let i = 0; i < 9; i++) {
                        const mx = (pts[i][0] + pts[i + 1][0]) / 2
                        ctx.bezierCurveTo(mx, pts[i][1], mx, pts[i + 1][1], pts[i + 1][0], pts[i + 1][1])
                    }
                    ctx.lineWidth = 2; ctx.lineCap = "round"; ctx.strokeStyle = ink; ctx.stroke()
                }
            }
            Text {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 4; rightMargin: 4; bottomMargin: 6 }
                text: tile.label
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                fontSizeMode: Text.HorizontalFit; minimumPixelSize: 9
                font.family: Theme.font; font.pixelSize: 11; font.weight: tile.on ? Font.DemiBold : Font.Normal
                color: tile.on ? Theme.accent : Theme.text
            }
        }
    }

    // a title, a line under it, and a switch (like the drawer's transfer controls)
    component Switchy: AbstractButton {
        id: sw
        property string title: ""
        property string note: ""
        property bool on: false
        signal flipped()
        Layout.fillWidth: true
        implicitHeight: 50
        hoverEnabled: true
        Accessible.name: title
        Accessible.role: Accessible.CheckBox
        Accessible.checked: on
        onClicked: flipped()
        background: Rectangle { radius: 12; color: sw.hovered ? Theme.card2 : Theme.bg; border.width: 1; border.color: Theme.line }
        contentItem: Item {
            RowLayout {
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 12 }
                spacing: 10
                Icon { name: "audio"; size: 18; color: sw.on ? Theme.accent : Theme.dim }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text { text: sw.title; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text }
                    Text { Layout.fillWidth: true; text: sw.note; elide: Text.ElideRight; font.family: Theme.font; font.pixelSize: 12; color: Theme.dim }
                }
                Rectangle {
                    width: 36; height: 20; radius: 10
                    color: sw.on ? Theme.primary : Theme.track
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Rectangle {
                        width: 16; height: 16; radius: 8; y: 2
                        x: sw.on ? parent.width - width - 2 : 2
                        color: "white"
                        Behavior on x { NumberAnimation { duration: 120 } }
                    }
                }
            }
        }
    }
}
