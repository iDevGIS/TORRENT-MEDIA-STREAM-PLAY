import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// A video's menu (Watch, Details, Open folder ... Remove) and the question before its files are deleted:
// the same in every view of the library. popup() opens it at the pointer.
Item {
    id: lm
    property var lesson: ({})
    signal detailsRequested()
    // made the first time it is asked for: every card has one, and building them all was most of a card's cost
    function popup() { made.active = true; made.item.popup() }
    Loader { id: made; active: false; sourceComponent: menuC }

    Component {
        id: menuC
        Item {
            function popup() { menu.popup() }
            StyledMenu {
                id: menu
                StyledMenuItem { iconName: "play"; text: qsTr("Watch"); onTriggered: backend.play(lm.lesson.id) }
                // straight on air with this video (or song): it opens in the player and the room follows it
                StyledMenuItem { iconName: "live"; text: qsTr("Go live"); onTriggered: deck.goLive(lm.lesson.id) }
                StyledMenuItem { iconName: "playlist"; text: qsTr("Add to playlist…"); onTriggered: ApplicationWindow.window.addToPlaylist(lm.lesson.id, -2, lm.lesson.title || lm.lesson.name) }
                StyledMenuItem { iconName: "info"; text: qsTr("Details and files"); onTriggered: lm.detailsRequested() }
                StyledMenuItem { iconName: "folder"; text: qsTr("Open folder"); onTriggered: backend.openFolder(lm.lesson.id) }
                StyledMenuItem { visible: !lm.lesson.local; height: visible ? implicitHeight : 0; iconName: "link"; text: qsTr("Copy magnet link"); onTriggered: backend.copyLink(lm.lesson.id) }
                // a link to this video on this PC's Link address (only while Link is on): for a phone with TMSP Deck or a browser
                StyledMenuItem {
                    objectName: "copyShareLink"
                    visible: deck.linkOn
                    height: visible ? implicitHeight : 0
                    iconName: "share"; text: qsTr("Copy share link")
                    onTriggered: ApplicationWindow.window.copyShare(lm.lesson.id, false, 0)
                }
                MenuSeparator { contentItem: Rectangle { implicitHeight: 1; color: Theme.line } }
                StyledMenuItem {
                    visible: !lm.lesson.local
                    height: visible ? implicitHeight : 0
                    iconName: lm.lesson.state === "paused" ? "share" : "pause"
                    text: lm.lesson.state === "paused" ? qsTr("Continue") : (lm.lesson.progress >= 1 ? qsTr("Pause sharing") : qsTr("Pause download"))
                    onTriggered: backend.setPaused(lm.lesson.id, lm.lesson.state !== "paused")
                }
                MenuSeparator { visible: !lm.lesson.local; height: visible ? implicitHeight : 0; contentItem: Rectangle { implicitHeight: 1; color: Theme.line } }
                StyledMenuItem { iconName: "close"; text: qsTr("Remove from library"); onTriggered: backend.remove(lm.lesson.id, false) }
                // the user's own files (no torrent) are never deleted by the app
                StyledMenuItem { visible: !lm.lesson.local; height: visible ? implicitHeight : 0; iconName: "trash"; danger: true; text: qsTr("Remove and delete files"); onTriggered: confirmDelete.open() }
            }

            Dialog {
                id: confirmDelete
                parent: Overlay.overlay
                anchors.centerIn: parent
                modal: true
                width: 420
                padding: 22
                title: ""
                background: Rectangle { radius: 18; color: Theme.pop; border.color: Theme.line }
                contentItem: ColumnLayout {
                    spacing: 12
                    Text { text: qsTr("Delete this video?"); font.family: Theme.font; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.text }
                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: qsTr("“%1” will be deleted from this computer and you stop sharing it.").arg(lm.lesson.title || lm.lesson.name)
                        font.family: Theme.font; font.pixelSize: 14; color: Theme.dim
                    }
                    RowLayout {
                        Layout.topMargin: 8
                        Layout.alignment: Qt.AlignRight
                        spacing: 8
                        AppButton { kind: "soft"; compact: true; text: qsTr("Cancel"); onClicked: confirmDelete.close() }
                        AppButton {
                            kind: "primary"; compact: true; iconName: "trash"; text: qsTr("Delete")
                            onClicked: { confirmDelete.close(); backend.remove(lm.lesson.id, true) }
                        }
                    }
                }
            }
        }
    }
}
