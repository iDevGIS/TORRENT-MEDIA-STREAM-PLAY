import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// The picture, next to the sound panel: the resolution with an HDR chip (Dolby Vision, HDR10, HLG), then the codec
// as a tag with the bit depth and frame rate. From MpvVideo.videoInfo (video.py). Click it for the Video info panel.
AbstractButton {
    id: badge
    property var info: ({})
    property color ink: Theme.text
    property color dimInk: Theme.dim
    property bool onVideo: false
    property bool compact: false            // narrow: the first line only
    readonly property bool hasVideo: !!(info && info.label)
    implicitWidth: col.implicitWidth
    implicitHeight: 48
    hoverEnabled: true
    Accessible.name: qsTr("Video: %1").arg([info.label, info.hdr, info.codec].filter(x => !!x).join(" "))
    ToolTip.visible: hovered
    ToolTip.delay: 400
    ToolTip.text: qsTr("Video info") + "  (V)"

    // chip colours by HDR family: gold for HDR10, white-to-lilac for Dolby Vision, mint for HLG
    readonly property var chip: info.family === "dv" ? ["#FFFFFF", "#C4B5FD"]
                              : info.family === "hdr" ? ["#FCD34D", "#F97316"]
                              : info.family === "hlg" ? ["#6EE7B7", "#22D3EE"] : []
    readonly property color tagInk: onVideo ? "#C4B5FD" : Qt.darker(Theme.accent, Theme.dark ? 0.8 : 1.15)

    contentItem: ColumnLayout {
        id: col
        spacing: 4
        RowLayout {
            spacing: 6
            Layout.alignment: Qt.AlignLeft
            Text {
                text: (badge.info.label || "").toUpperCase()
                font.family: Theme.font; font.pixelSize: 11; font.weight: Font.Black; font.letterSpacing: 1.6
                color: badge.hovered ? Theme.accent : badge.ink
            }
            Rectangle {
                visible: badge.chip.length > 0
                implicitWidth: hdrText.implicitWidth + 12
                implicitHeight: 16
                radius: 8
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: badge.chip[0] || "transparent" }
                    GradientStop { position: 1; color: badge.chip[1] || "transparent" }
                }
                Text {
                    id: hdrText
                    anchors.centerIn: parent
                    text: (badge.info.hdr || "").toUpperCase()
                    font.family: Theme.font; font.pixelSize: 9; font.weight: Font.Black; font.letterSpacing: 1
                    color: "#0F1117"
                }
            }
        }
        RowLayout {
            visible: !badge.compact
            spacing: 8
            Rectangle {      // the codec: HEVC, AV1, H.264
                implicitWidth: codecText.implicitWidth + 10
                implicitHeight: 16
                radius: 4
                color: Qt.alpha(Theme.accent, 0.1)
                border.width: 1
                border.color: Qt.alpha(Theme.accent, 0.45)
                Text {
                    id: codecText
                    anchors.centerIn: parent
                    text: badge.info.codec || ""
                    font.family: Theme.mono; font.pixelSize: 10; font.weight: Font.Bold; font.letterSpacing: 0.8
                    color: badge.tagInk
                }
            }
            Text {
                text: [badge.info.depth ? qsTr("%1-bit").arg(badge.info.depth) : "",
                       badge.info.fpsText ? qsTr("%1 fps").arg(badge.info.fpsText) : ""].filter(x => !!x).join("  ·  ")
                font.family: Theme.mono; font.pixelSize: 10; color: badge.dimInk
                font.features: { "tnum": 1 }
            }
        }
    }
    background: Item {}
}
