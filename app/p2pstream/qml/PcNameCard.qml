import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// This PC's name on phones, like a channel name (DeckBridge.pcName; "" = the computer's name). Phones Page.
Rectangle {
    id: card
    property bool editing: false
    signal saved(string name)
    implicitHeight: col.implicitHeight + 28
    radius: 14
    color: Theme.card
    border.width: 1
    border.color: editing ? Qt.alpha(Theme.accent, 0.55) : Theme.line

    function begin() { field.text = deck.pcName; editing = true; field.forceActiveFocus(); field.selectAll() }
    function save() {
        const shown = deck.setPcName(field.text)
        editing = false
        saved(shown)
    }
    function useComputer() { field.text = ""; save() }

    ColumnLayout {
        id: col
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14; leftMargin: 16; rightMargin: 14 }
        spacing: 10
        RowLayout {
            Layout.fillWidth: true
            spacing: 14
            Rectangle {
                Layout.alignment: Qt.AlignTop
                implicitWidth: 44; implicitHeight: 44; radius: 12
                color: Theme.accentSoft
                Icon { anchors.centerIn: parent; name: "screen"; size: 22; color: Theme.accent }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Text {
                    text: qsTr("PHONES SEE THIS PC AS")
                    font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.4; color: Theme.faint
                }
                Text {
                    visible: !card.editing
                    Layout.fillWidth: true
                    text: deck.pcName
                    font.family: Theme.font; font.pixelSize: 20; font.weight: Font.Bold; color: Theme.text
                    elide: Text.ElideRight
                }
                TextField {
                    id: field
                    visible: card.editing
                    Layout.fillWidth: true
                    implicitHeight: 38
                    maximumLength: 40
                    selectByMouse: true
                    placeholderText: deck.computerName; placeholderTextColor: Theme.faint
                    color: Theme.text
                    font.family: Theme.font; font.pixelSize: 16; font.weight: Font.DemiBold
                    leftPadding: 12
                    Accessible.name: qsTr("Name for phones")
                    Keys.onReturnPressed: card.save()
                    Keys.onEnterPressed: card.save()
                    Keys.onEscapePressed: card.editing = false
                    background: Rectangle { radius: 10; color: Theme.bg; border.width: 1; border.color: Qt.alpha(Theme.accent, 0.55) }
                }
                Text {
                    Layout.fillWidth: true
                    text: card.editing ? qsTr("Like a channel name: every phone shows it in its PC list and on its library, at once. Leave it empty for the computer's name.")
                          : deck.pcNameSet ? qsTr("Computer name: %1").arg(deck.computerName)
                          : qsTr("The computer's name. Give it one your family knows, like a channel name.")
                    font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                    wrapMode: Text.WordWrap
                }
            }
            AppButton {
                Layout.alignment: Qt.AlignTop
                visible: !card.editing
                compact: true
                iconName: "edit"; iconSize: 15
                text: qsTr("Rename")
                onClicked: card.begin()
            }
        }
        RowLayout {
            visible: card.editing
            Layout.fillWidth: true
            Layout.leftMargin: 58
            spacing: 8
            AppButton { kind: "primary"; compact: true; text: qsTr("Save"); onClicked: card.save() }
            AppButton { compact: true; text: qsTr("Cancel"); onClicked: card.editing = false }
            Item { Layout.fillWidth: true }
            AppButton {
                visible: deck.pcNameSet
                compact: true
                iconName: "replay"; iconSize: 14
                text: qsTr("Use the computer's name")
                onClicked: card.useComputer()
            }
        }
    }
}
