import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// Effects (the player's right panel, Ctrl+E): Sound = a ten-band equalizer with presets, Picture = brightness,
// contrast, saturation, gamma and hue. Both are kept for every video until reset (backend eqOn / eqGains /
// pictureAdjust); MpvVideo applies them (equalizer: audio.eq_filter, moved live with af-command; imageAdjust:
// mpv's video equalizer properties).
Item {
    id: fx
    property string tab: "sound"            // sound | picture
    property bool casting: false            // the TV plays the file: nothing here reaches it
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
            Text {
                Layout.fillWidth: true
                text: qsTr("Effects")
                font.family: Theme.font; font.pixelSize: 16; font.weight: Font.Bold; color: Theme.text
            }
            AppButton { kind: "ghost"; compact: true; iconName: "close"; implicitWidth: 32; Accessible.name: qsTr("Close"); onClicked: fx.close() }
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.leftMargin: 18; Layout.rightMargin: 18; Layout.topMargin: 12
            implicitHeight: 38; radius: 11
            color: Theme.tile
            Row {
                anchors.fill: parent; anchors.margins: 3
                Repeater {
                    model: [["sound", "audio", qsTr("Sound")], ["picture", "sun", qsTr("Picture")]]
                    AbstractButton {
                        id: tabBtn
                        required property var modelData
                        readonly property bool on: fx.tab === modelData[0]
                        width: parent.width / 2; height: parent.height
                        hoverEnabled: true
                        Accessible.role: Accessible.PageTab
                        Accessible.name: modelData[2]
                        onClicked: fx.tab = modelData[0]
                        background: Rectangle {
                            radius: 8
                            color: tabBtn.on ? Theme.card : "transparent"
                            border.width: tabBtn.on ? 1 : 0; border.color: Theme.line
                        }
                        contentItem: Item {
                            Row {
                                anchors.centerIn: parent
                                spacing: 7
                                Icon { anchors.verticalCenter: parent.verticalCenter; name: tabBtn.modelData[1]; size: 15; color: tabBtn.on ? Theme.accent : Theme.dim }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: tabBtn.modelData[2]
                                    font.family: Theme.font; font.pixelSize: 13; font.weight: tabBtn.on ? Font.DemiBold : Font.Normal
                                    color: tabBtn.on ? Theme.text : Theme.dim
                                }
                            }
                        }
                    }
                }
            }
        }

        // ---- Sound: the equalizer
        Flickable {
            visible: fx.tab === "sound"
            Layout.fillWidth: true; Layout.fillHeight: true
            Layout.topMargin: 14
            contentHeight: soundCol.implicitHeight + 20
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ColumnLayout {
                id: soundCol
                width: parent.width
                spacing: 14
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
                    implicitHeight: 236
                    opacity: backend.eqOn ? 1 : 0.5
                    readonly property real pad: 22           // room for the value over the handle
                    readonly property real trackH: 180
                    readonly property real colW: width / 10
                    function yOf(g) { return pad + 8 + (1 - (g + fx.range) / (2 * fx.range)) * (trackH - 16) }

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

                Text {
                    Layout.leftMargin: 18
                    text: qsTr("Presets")
                    font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.dim
                }
                Flow {
                    Layout.fillWidth: true
                    Layout.leftMargin: 18; Layout.rightMargin: 18
                    spacing: 8
                    Repeater {
                        model: fx.presets
                        AbstractButton {
                            id: chip
                            required property var modelData
                            readonly property bool on: backend.eqOn && backend.eqPreset === modelData[0]
                            implicitWidth: chipText.implicitWidth + 26; implicitHeight: 32
                            hoverEnabled: true
                            Accessible.name: chipText.text
                            Accessible.role: Accessible.RadioButton
                            Accessible.checked: on
                            onClicked: { backend.setEqPreset(modelData[0]); backend.eqOn = true }
                            background: Rectangle {
                                radius: 16
                                color: chip.on ? Theme.accentSoft : chip.hovered ? Theme.hover : "transparent"
                                border.width: 1; border.color: chip.on ? Qt.alpha(Theme.accent, 0.6) : Theme.line
                            }
                            contentItem: Text {
                                id: chipText
                                text: fx.presetName(chip.modelData[0])
                                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                                font.family: Theme.font; font.pixelSize: 12; font.weight: chip.on ? Font.DemiBold : Font.Normal
                                color: chip.on ? Theme.accent : Theme.text
                            }
                        }
                    }
                }
                Text {
                    Layout.fillWidth: true
                    Layout.leftMargin: 18; Layout.rightMargin: 18
                    wrapMode: Text.Wrap
                    font.family: Theme.font; font.pixelSize: 11; color: Theme.faint; lineHeight: 1.25
                    text: (fx.casting ? qsTr("While you cast, the TV plays the sound as it was made.") + " " : "")
                          + qsTr("Drag a band, or double-click it to set it back to 0. The whole sound is turned down by the biggest boost, so it never clips. Kept for every video.")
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

    // a title, a line under it, and a switch (like the drawer's transfer controls)
    component Switchy: AbstractButton {
        id: sw
        property string title: ""
        property string note: ""
        property bool on: false
        signal flipped()
        Layout.fillWidth: true
        implicitHeight: 58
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
