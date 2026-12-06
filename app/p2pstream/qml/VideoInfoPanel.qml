import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// The Video info panel (V): what the picture is and how it is being shown, live. A glass card over the video's
// top-left corner. The format comes from MpvVideo.videoInfo (video.py), the live numbers from videoStats(),
// read twice a second only while the panel is open. The bitrate keeps the last 30 seconds as a sparkline.
Rectangle {
    id: panel
    property var mpv
    property string upscaleLabel: ""
    signal closed()
    readonly property var info: mpv ? mpv.videoInfo : ({})
    property var stats: ({})
    property var rates: []

    width: 360
    height: body.implicitHeight + 28
    radius: 16
    color: Qt.rgba(0.05, 0.06, 0.08, 0.93)
    border.width: 1
    border.color: Qt.rgba(1, 1, 1, 0.12)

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

    function mbps(b) { return b >= 1e6 ? (b / 1e6).toFixed(1) + " Mb/s" : b > 0 ? Math.round(b / 1e3) + " kb/s" : "—" }
    readonly property var chip: info.family === "dv" ? ["#FFFFFF", "#C4B5FD"]
                              : info.family === "hdr" ? ["#FCD34D", "#F97316"]
                              : info.family === "hlg" ? ["#6EE7B7", "#22D3EE"] : []

    ColumnLayout {
        id: body
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
        spacing: 10

        // ---- the headline: 4K + HDR chip, and close
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Text {
                text: qsTr("VIDEO INFO")
                font.family: Theme.font; font.pixelSize: 10; font.weight: Font.Bold; font.letterSpacing: 2
                color: "#8B93FF"
            }
            Item { Layout.fillWidth: true }
            Text {
                text: (panel.info.label || "").toUpperCase()
                font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Black; font.letterSpacing: 1.4
                color: "white"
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

        // ---- the rows
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: 14
            rowSpacing: 7
            component Label: Text {
                font.family: Theme.font; font.pixelSize: 12; color: "#8A93A3"
                Layout.alignment: Qt.AlignTop
            }
            component Value: Text {
                Layout.fillWidth: true
                Layout.preferredWidth: 1          // share the column, then wrap (not the text's own width)
                font.family: Theme.mono; font.pixelSize: 12; color: "#ECEEF2"
                font.features: { "tnum": 1 }
                wrapMode: Text.Wrap
            }

            Label { text: qsTr("Format") }
            Value {
                text: [panel.info.codec, panel.info.profile, panel.info.depth ? qsTr("%1-bit").arg(panel.info.depth) : ""]
                      .filter(x => !!x).join(" · ")
            }
            Label { text: qsTr("Size") }
            Value {
                text: (panel.info.size || "—")
                      + (panel.stats.shownW ? "  →  " + qsTr("shown %1").arg(panel.stats.shownW + "×" + panel.stats.shownH) : "")
            }
            Label { text: qsTr("Frame rate") }
            Value {
                text: (panel.info.fpsText ? qsTr("%1 fps").arg(panel.info.fpsText) : "—")
                      + (panel.stats.hz ? "  ·  " + qsTr("screen %1 Hz").arg(Math.round(panel.stats.hz)) : "")
                      + (panel.stats.smooth ? "  ·  " + qsTr("Smooth motion") : "")
            }
            Label { text: qsTr("Dynamic range") }
            Value {
                text: [panel.info.hdr + (panel.info.dvProfile ? " " + qsTr("profile %1").arg(panel.info.dvProfile) : ""),
                       panel.info.colors, panel.info.peak ? qsTr("%1 nits").arg(panel.info.peak) : ""]
                      .filter(x => !!x).join(" · ")
            }
            Label { text: qsTr("On screen") }
            Value {
                text: panel.stats.output === "tonemapped" ? qsTr("Tone-mapped to SDR") : qsTr("SDR")
                color: panel.stats.output === "tonemapped" ? "#FCD34D" : "#ECEEF2"
            }
            Label { text: qsTr("Decoder") }
            Value { text: panel.stats.decoder || "—" }
            Label { text: qsTr("Upscaling") }
            Value { text: panel.upscaleLabel + (panel.stats.scaler ? "  ·  " + panel.stats.scaler : "") }
            Label { text: qsTr("Dropped frames") }
            Value {
                text: String(panel.stats.drops || 0)
                color: (panel.stats.drops || 0) > 0 ? "#FCD34D" : "#ECEEF2"
            }
            Label { text: qsTr("Buffered") }
            Value { text: panel.stats.buffer ? qsTr("%1 s").arg(panel.stats.buffer.toFixed(1)) : "—" }
            Label { text: qsTr("Bitrate") }
            Value { text: panel.mbps(panel.stats.bitrate || 0) }
        }

        // ---- the bitrate over the last 30 seconds
        Canvas {
            id: spark
            Layout.fillWidth: true
            Layout.preferredHeight: 34
            renderStrategy: Canvas.Cooperative
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                const w = width, h = height, r = panel.rates, n = 60
                ctx.fillStyle = Qt.rgba(1, 1, 1, 0.06)
                ctx.fillRect(0, h - 1, w, 1)
                if (r.length < 2) return
                const hi = Math.max(...r, 1)
                const step = w / (n - 1), x0 = w - (r.length - 1) * step
                const y = (v) => h - 2 - (v / hi) * (h - 6)
                ctx.beginPath()
                ctx.moveTo(x0, h)
                r.forEach((v, i) => ctx.lineTo(x0 + i * step, y(v)))
                ctx.lineTo(w, h)
                ctx.closePath()
                const g = ctx.createLinearGradient(0, 0, 0, h)
                g.addColorStop(0, Qt.rgba(0.545, 0.576, 1, 0.35)); g.addColorStop(1, Qt.rgba(0.545, 0.576, 1, 0))
                ctx.fillStyle = g
                ctx.fill()
                ctx.beginPath()
                r.forEach((v, i) => i ? ctx.lineTo(x0 + i * step, y(v)) : ctx.moveTo(x0, y(v)))
                ctx.lineWidth = 1.5
                ctx.strokeStyle = "#8B93FF"
                ctx.stroke()
            }
        }
    }
}
