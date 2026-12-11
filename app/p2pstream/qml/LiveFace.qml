import QtQuick
import QtQuick.Effects

// Someone in the live room: their picture, else their emoji on their colour, else their initial (the phone picks all
// three: live.profile; the same 8 colours as the phone's live_screen.dart kFaceColors). The host is the app's accent.
// `pic` is the picture's key; `pics` the room's key -> base64 map (deck.live.pics).
Rectangle {
    id: face
    property string name: ""
    property string emoji: ""
    property int tone: 0
    property bool host: false
    property real size: 30
    property string pic: ""
    property var pics: deck.live.pics || ({})
    readonly property string picData: pic && pics[pic] ? "data:image/jpeg;base64," + pics[pic] : ""
    readonly property bool photo: photoImg.status === Image.Ready
    readonly property color ink: host ? Theme.accent : Theme.faceColors[((tone % 8) + 8) % 8]
    width: size; height: size; radius: size / 2
    color: photo ? ink : emoji ? Qt.alpha(ink, 0.28) : ink
    border.width: photo ? 0 : emoji ? 1.5 : 0
    border.color: ink
    Text {
        visible: !face.photo
        anchors.centerIn: parent
        text: face.emoji || (face.name || "?").charAt(0).toUpperCase()
        font.family: face.emoji ? "Segoe UI Emoji" : Theme.font
        font.pixelSize: face.emoji ? face.size * 0.56 : face.size * 0.44
        font.weight: Font.Bold
        color: "#1B1833"
    }
    Image {
        id: photoImg
        anchors.fill: parent
        source: face.picData
        fillMode: Image.PreserveAspectCrop
        sourceSize: Qt.size(96, 96)
        smooth: true
        visible: false
        layer.enabled: true
    }
    Rectangle { id: round; anchors.fill: parent; radius: width / 2; visible: false; layer.enabled: true }
    MultiEffect {
        anchors.fill: parent
        visible: face.photo
        source: photoImg
        maskEnabled: true
        maskSource: round
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1.0
    }
}
