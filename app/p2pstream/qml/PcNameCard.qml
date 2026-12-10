import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// This PC on phones, like a channel: its name (DeckBridge.pcName; "" = the computer's name) and its picture on a
// colour (pcIcon / pcColor, PcLook). Edit changes all three; Save sends them to every phone at once. Phones Page.
Rectangle {
    id: card
    property bool editing: false
    property string draftIcon: "screen"
    property string draftColor: "violet"
    signal saved(string name)
    implicitHeight: col.implicitHeight + 28
    radius: 14
    color: Theme.card
    border.width: 1
    border.color: editing ? Qt.alpha(Theme.accent, 0.55) : Theme.line

    readonly property var pictures: [
        { id: "screen", name: qsTr("Computer") }, { id: "tv", name: qsTr("TV") }, { id: "laptop", name: qsTr("Laptop") },
        { id: "home", name: qsTr("Home") }, { id: "film", name: qsTr("Film") }, { id: "music", name: qsTr("Music") },
        { id: "game", name: qsTr("Games") }, { id: "star", name: qsTr("Star") }]
    readonly property var tints: [
        { id: "violet", name: qsTr("Violet") }, { id: "sky", name: qsTr("Sky") }, { id: "mint", name: qsTr("Mint") },
        { id: "lime", name: qsTr("Lime") }, { id: "amber", name: qsTr("Amber") }, { id: "coral", name: qsTr("Coral") },
        { id: "pink", name: qsTr("Pink") }, { id: "slate", name: qsTr("Slate") }]

    function begin() {
        field.text = deck.pcName
        draftIcon = deck.pcIcon
        draftColor = deck.pcColor
        editing = true
        field.forceActiveFocus()
        field.selectAll()
    }
    function save() {
        deck.setPcLook(draftIcon, draftColor)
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
            PcLook {
                Layout.alignment: Qt.AlignTop
                size: 44
                icon: card.editing ? card.draftIcon : deck.pcIcon
                tint: card.editing ? card.draftColor : deck.pcColor
                MouseArea {
                    anchors.fill: parent
                    enabled: !card.editing
                    cursorShape: Qt.PointingHandCursor
                    onClicked: card.begin()
                }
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
                text: qsTr("Edit")
                onClicked: card.begin()
            }
        }

        // the picture and its colour, picked while editing
        GridLayout {
            visible: card.editing
            Layout.fillWidth: true
            Layout.leftMargin: 58
            columns: 2
            columnSpacing: 12
            rowSpacing: 8
            Text {
                text: qsTr("Picture")
                font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.dim
            }
            Flow {
                Layout.fillWidth: true
                spacing: 6
                Repeater {
                    model: card.pictures
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool on: card.draftIcon === modelData.id
                        width: 36; height: 36; radius: 10
                        color: on ? Theme.accentSoft : (pickHover.hovered ? Theme.hover : "transparent")
                        border.width: 1
                        border.color: on ? Theme.accent : Theme.line
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: modelData.name
                        Accessible.checked: on
                        Icon {
                            anchors.centerIn: parent
                            name: ({ screen: "screen", tv: "telly", laptop: "laptop", home: "house", film: "film",
                                     music: "note", game: "gamepad", star: "star" })[modelData.id]
                            size: 18; stroke: 1.9
                            color: on ? Theme.accent : Theme.dim
                        }
                        HoverHandler { id: pickHover; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: card.draftIcon = modelData.id }
                    }
                }
            }
            Text {
                text: qsTr("Colour")
                font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.dim
            }
            Flow {
                Layout.fillWidth: true
                spacing: 6
                Repeater {
                    model: card.tints
                    delegate: Item {
                        required property var modelData
                        readonly property bool on: card.draftColor === modelData.id
                        width: 36; height: 36
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: modelData.name
                        Accessible.checked: on
                        Rectangle {
                            anchors.fill: parent
                            radius: width / 2
                            color: "transparent"
                            border.width: 2
                            border.color: parent.on ? Theme.text : "transparent"
                        }
                        PcLook {
                            anchors.centerIn: parent
                            size: 26
                            round: 13
                            icon: ""
                            tint: modelData.id
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: card.draftColor = modelData.id }
                    }
                }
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
