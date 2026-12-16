import QtQuick

// The app's logo in the middle of a QR code (its parent, the code's Image): it says whose code this is.
// It covers 19 % of a side (under 4 % of the code) and the code stays at error level M: measured with blurred, tilted
// and dim pictures, level Q or H reads worse, since their smaller squares cost more than the repair they add.
Rectangle {
    anchors.centerIn: parent
    visible: parent.status === Image.Ready
    width: Math.round(parent.width * 0.19); height: width
    radius: width * 0.24
    color: "white"
    Image {
        anchors { fill: parent; margins: Math.round(parent.width * 0.07) }
        source: "logo.svg"
        sourceSize: Qt.size(128, 128)
        smooth: true; mipmap: true
    }
}
