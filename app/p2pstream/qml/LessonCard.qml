import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

Rectangle {
    id: card
    property var lesson
    property int tone: 0
    property string statusText: ""
    property string statusIcon: "down"
    signal detailsRequested()
    // Every card is as tall as every other: the name always takes two lines, and the size line and the
    // progress bar keep their place when they are empty or done.
    implicitHeight: col.implicitHeight + 20
    radius: 14
    color: Theme.card
    border.color: hover.hovered ? Theme.accent : Theme.line
    border.width: 1

    HoverHandler { id: hover }
    FontMetrics { id: nameMetrics; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold }
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: menu.popup()
    }

    ColumnLayout {
        id: col
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
        spacing: 8
        Thumb {
            Layout.fillWidth: true
            lesson: card.lesson
            tone: card.tone
            onClicked: backend.play(card.lesson.id)
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 2
            Text {
                id: nameText
                Layout.fillWidth: true
                Layout.preferredHeight: nameMetrics.height * 2
                Layout.alignment: Qt.AlignTop
                verticalAlignment: Text.AlignTop
                text: card.lesson.title || card.lesson.name || ""
                font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold
                color: Theme.text
                elide: Text.ElideRight
                maximumLineCount: 2
                wrapMode: Text.Wrap
            }
            // stop / start this video (as the Online card's button does for all). While everything is paused,
            // play runs this one only (Library.set_paused)
            PauseButton {
                objectName: "cardPauseButton"
                Layout.alignment: Qt.AlignTop
                Layout.rightMargin: 2
                size: 28
                off: card.lesson.state === "paused"
                Accessible.name: off ? qsTr("Continue") : (card.lesson.progress >= 1 ? qsTr("Pause sharing") : qsTr("Pause download"))
                onClicked: backend.setPaused(card.lesson.id, !off)
            }
            AppButton {
                kind: "ghost"; compact: true
                Layout.alignment: Qt.AlignTop
                implicitWidth: 28; implicitHeight: 28
                iconName: "info"
                Accessible.name: qsTr("Details and files")
                onClicked: card.detailsRequested()
            }
            AppButton {
                kind: "ghost"; compact: true
                Layout.alignment: Qt.AlignTop
                implicitWidth: 28; implicitHeight: 28
                iconName: "more"
                Accessible.name: qsTr("More options")
                onClicked: menu.popup()
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Icon {
                name: card.statusIcon; size: 14
                color: card.lesson.state === "seeding" ? Theme.green : card.lesson.state === "error" ? Theme.err
                     : card.lesson.state === "paused" || card.lesson.state === "full" ? Theme.amber : Theme.accent
            }
            Text {
                Layout.fillWidth: true
                text: card.statusText
                font.family: Theme.font; font.pixelSize: 12
                color: card.lesson.state === "error" ? Theme.err : Theme.dim
                elide: Text.ElideRight
            }
            Text {
                text: card.lesson.state === "downloading" ? "↓ " + Theme.rate(card.lesson.down)
                    : card.lesson.up > 0 ? "↑ " + Theme.rate(card.lesson.up) : ""
                font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
                font.features: { "tnum": 1 }
            }
        }
        Text {
            Layout.fillWidth: true
            Layout.topMargin: -4
            opacity: card.lesson.size > 0 ? 1 : 0
            text: card.lesson.progress < 1
                  ? qsTr("%1 of %2").arg(Theme.bytes(card.lesson.done)).arg(Theme.bytes(card.lesson.size))
                    + (card.lesson.eta >= 0 ? " · " + qsTr("%1 left").arg(Theme.time(card.lesson.eta)) : "")
                  : Theme.bytes(card.lesson.size) + " · " + (card.lesson.episodes > 1
                        ? qsTr("Episode %1 of %2").arg(card.lesson.episodeNo).arg(card.lesson.episodes)
                        : qsTr("%n file(s)", "", card.lesson.files || 0))
                    + (card.lesson.uploaded > 0 ? " · " + qsTr("shared %1").arg(Theme.bytes(card.lesson.uploaded)) : "")
            font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
            font.features: { "tnum": 1 }
            elide: Text.ElideRight
        }
        Rectangle {
            Layout.fillWidth: true
            height: 4; radius: 2
            color: Theme.track
            opacity: card.lesson.progress < 1 ? 1 : 0
            Rectangle {
                height: parent.height; radius: 2
                width: parent.width * card.lesson.progress
                color: card.lesson.state === "paused" || card.lesson.state === "full" ? Theme.amberDot : Theme.accent
            }
        }
    }

    StyledMenu {
        id: menu
        StyledMenuItem { iconName: "play"; text: qsTr("Watch"); onTriggered: backend.play(card.lesson.id) }
        StyledMenuItem { iconName: "info"; text: qsTr("Details and files"); onTriggered: card.detailsRequested() }
        StyledMenuItem { iconName: "folder"; text: qsTr("Open folder"); onTriggered: backend.openFolder(card.lesson.id) }
        StyledMenuItem { iconName: "link"; text: qsTr("Copy magnet link"); onTriggered: backend.copyLink(card.lesson.id) }
        MenuSeparator { contentItem: Rectangle { implicitHeight: 1; color: Theme.line } }
        StyledMenuItem {
            iconName: card.lesson.state === "paused" ? "share" : "pause"
            text: card.lesson.state === "paused" ? qsTr("Continue") : (card.lesson.progress >= 1 ? qsTr("Pause sharing") : qsTr("Pause download"))
            onTriggered: backend.setPaused(card.lesson.id, card.lesson.state !== "paused")
        }
        MenuSeparator { contentItem: Rectangle { implicitHeight: 1; color: Theme.line } }
        StyledMenuItem { iconName: "close"; text: qsTr("Remove from library"); onTriggered: backend.remove(card.lesson.id, false) }
        StyledMenuItem { iconName: "trash"; danger: true; text: qsTr("Remove and delete files"); onTriggered: confirmDelete.open() }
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
                text: qsTr("“%1” will be deleted from this computer and you stop sharing it.").arg(card.lesson.title || card.lesson.name)
                font.family: Theme.font; font.pixelSize: 14; color: Theme.dim
            }
            RowLayout {
                Layout.topMargin: 8
                Layout.alignment: Qt.AlignRight
                spacing: 8
                AppButton { kind: "soft"; compact: true; text: qsTr("Cancel"); onClicked: confirmDelete.close() }
                AppButton {
                    kind: "primary"; compact: true; iconName: "trash"; text: qsTr("Delete")
                    onClicked: { confirmDelete.close(); backend.remove(card.lesson.id, true) }
                }
            }
        }
    }
}
