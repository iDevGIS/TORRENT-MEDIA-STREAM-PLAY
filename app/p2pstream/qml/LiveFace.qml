import QtQuick

// Someone in the live room: their emoji on their colour, else their initial (the phone picks both: live.profile;
// the same 8 colours as the phone's live_screen.dart kFaceColors). The host is the app's own accent.
Rectangle {
    id: face
    property string name: ""
    property string emoji: ""
    property int tone: 0
    property bool host: false
    property real size: 30
    readonly property color ink: host ? Theme.accent : Theme.faceColors[((tone % 8) + 8) % 8]
    width: size; height: size; radius: size / 2
    color: emoji ? Qt.alpha(ink, 0.28) : ink
    border.width: emoji ? 1.5 : 0
    border.color: ink
    Text {
        anchors.centerIn: parent
        text: face.emoji || (face.name || "?").charAt(0).toUpperCase()
        font.family: face.emoji ? "Segoe UI Emoji" : Theme.font
        font.pixelSize: face.emoji ? face.size * 0.56 : face.size * 0.44
        font.weight: Font.Bold
        color: "#1B1833"
    }
}
