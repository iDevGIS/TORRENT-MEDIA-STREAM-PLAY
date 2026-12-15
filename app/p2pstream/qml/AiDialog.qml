import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// AI control (aibridge.py, aiserver.py): the switch on the MCP server, what an assistant may do (look / play /
// manage), how to connect one (the Copy buttons put the command with its key on the clipboard: the key is never
// shown here) and what it asked for lately.
Dialog {
    id: dlg
    property string copied: ""          // which Copy button says "Copied" for a moment
    property bool asking: false         // New key: asked once more first
    readonly property var levels: [
        ["look", "eye", qsTr("Look only"), qsTr("See the library, what plays and your playlists")],
        ["play", "play", qsTr("Play"), qsTr("Also run the player and keep your playlists")],
        ["manage", "remote", qsTr("Manage"), qsTr("Also pause downloads, set speed limits and add videos by magnet link")]]
    function show() { copied = ""; asking = false; open() }
    function copy(what) { ai.copy(what); copied = what; copiedTimer.restart() }
    Timer { id: copiedTimer; interval: 2200; onTriggered: dlg.copied = "" }

    parent: Overlay.overlay
    anchors.centerIn: parent
    modal: true
    width: Math.min(580, parent ? parent.width - 48 : 580)
    padding: 22
    background: Rectangle { radius: 20; color: Theme.pop; border.color: Theme.line }
    Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.5) }

    contentItem: ColumnLayout {
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Icon { name: "sparkle"; size: 20; color: Theme.accent }
            Text {
                Layout.fillWidth: true
                text: qsTr("AI control")
                font.family: Theme.font; font.pixelSize: 20; font.weight: Font.Bold; color: Theme.text
            }
            AppButton { kind: "ghost"; compact: true; implicitWidth: 34; implicitHeight: 34; iconName: "close"; Accessible.name: qsTr("Close"); onClicked: dlg.close() }
        }

        // -- the switch ------------------------------------------------------------------------------
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: onRow.implicitHeight + 24
            radius: 14
            color: Theme.card
            border.color: ai.on && ai.state === "on" ? Theme.accent : Theme.line
            RowLayout {
                id: onRow
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 14 }
                spacing: 12
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 3
                    Text {
                        Layout.fillWidth: true
                        text: qsTr("Let an AI assistant on this PC in")
                        font.family: Theme.font; font.pixelSize: 14; font.weight: Font.DemiBold; color: Theme.text
                        wrapMode: Text.WordWrap
                    }
                    Text {
                        Layout.fillWidth: true
                        text: ai.state === "on" ? qsTr("On · this PC only, with a key · %1").arg(ai.address.replace("http://", ""))
                            : ai.state === "busy" ? qsTr("No free port on this PC. Close the other copy of the app and try again.")
                            : qsTr("Off. Nothing listens. It speaks MCP, which Claude and other assistants know.")
                        font.family: Theme.font; font.pixelSize: 12
                        color: ai.state === "busy" ? Theme.amber : Theme.dim
                        wrapMode: Text.WordWrap
                    }
                }
                Switch {
                    id: onSwitch
                    objectName: "aiSwitch"
                    checked: ai.on
                    padding: 0
                    Accessible.name: qsTr("AI control")
                    onToggled: { ai.on = checked; checked = Qt.binding(() => ai.on) }
                    indicator: Rectangle {
                        implicitWidth: 44; implicitHeight: 26; radius: 13
                        y: parent.height / 2 - height / 2
                        color: onSwitch.checked ? Theme.primary : Theme.track
                        Rectangle {
                            x: onSwitch.checked ? parent.width - width - 3 : 3
                            anchors.verticalCenter: parent.verticalCenter
                            width: 20; height: 20; radius: 10; color: "white"
                            Behavior on x { NumberAnimation { duration: 120 } }
                        }
                    }
                }
            }
        }

        // -- what it may do --------------------------------------------------------------------------
        Text { text: qsTr("What it may do"); font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: dlg.levels
                AbstractButton {
                    id: lv
                    required property var modelData
                    readonly property bool sel: ai.access === modelData[0]
                    Layout.fillWidth: true
                    implicitHeight: 46
                    hoverEnabled: true
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: modelData[2]
                    Accessible.checked: sel
                    onClicked: ai.access = modelData[0]
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Rectangle {
                        radius: 12
                        color: lv.sel ? Theme.accentSoft : lv.hovered ? Theme.hover : Theme.card
                        border.width: lv.sel ? 2 : 1
                        border.color: lv.sel ? Theme.accent : Theme.line
                    }
                    contentItem: RowLayout {
                        spacing: 10
                        Icon { Layout.leftMargin: 14; name: lv.modelData[1]; size: 16; color: lv.sel ? Theme.accent : Theme.dim }
                        Text {
                            Layout.preferredWidth: 84
                            text: lv.modelData[2]
                            font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold
                            color: lv.sel ? Theme.accent : Theme.text
                        }
                        Text {
                            Layout.fillWidth: true
                            Layout.rightMargin: 12
                            text: lv.modelData[3]
                            font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                            wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                        }
                        Icon { Layout.rightMargin: 14; visible: lv.sel; name: "check"; size: 15; stroke: 2.4; color: Theme.accent }
                    }
                }
            }
        }
        Text {
            Layout.fillWidth: true
            text: qsTr("At no level can it remove a video or its files, or reach phones, Link, the live room or these settings.")
            font.family: Theme.font; font.pixelSize: 12; color: Theme.faint
            wrapMode: Text.WordWrap
        }

        // -- connect one -----------------------------------------------------------------------------
        Text { text: qsTr("Connect an assistant"); font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text; Layout.topMargin: 2 }
        Flow {
            Layout.fillWidth: true
            spacing: 8
            opacity: ai.state === "on" ? 1 : 0.45
            enabled: ai.state === "on"
            AppButton {
                objectName: "aiCopyCommand"
                compact: true
                kind: "primary"
                iconName: dlg.copied === "command" ? "check" : "copy"; iconSize: 14
                text: dlg.copied === "command" ? qsTr("Copied") : qsTr("Copy the command for Claude Code")
                onClicked: dlg.copy("command")
            }
            AppButton {
                compact: true
                iconName: dlg.copied === "config" ? "check" : "code"; iconSize: 14
                text: dlg.copied === "config" ? qsTr("Copied") : qsTr("Copy as JSON")
                onClicked: dlg.copy("config")
            }
            AppButton {
                compact: true
                visible: !dlg.asking
                iconName: "key"; iconSize: 14
                text: qsTr("New key")
                onClicked: dlg.asking = true
            }
        }
        Rectangle {
            visible: dlg.asking
            Layout.fillWidth: true
            implicitHeight: askRow.implicitHeight + 20
            radius: 12
            color: Theme.amberSoft
            RowLayout {
                id: askRow
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 10 }
                spacing: 8
                Text {
                    Layout.fillWidth: true
                    text: qsTr("A new key shuts out every assistant you connected, until you give it the new command.")
                    font.family: Theme.font; font.pixelSize: 12; color: Theme.amber
                    wrapMode: Text.WordWrap
                }
                AppButton { compact: true; text: qsTr("Make a new key"); onClicked: { ai.newToken(); dlg.asking = false } }
                AppButton { compact: true; kind: "ghost"; text: qsTr("Cancel"); onClicked: dlg.asking = false }
            }
        }
        Text {
            visible: !dlg.asking          // the window may be 620 px tall: one of the two, not both
            Layout.fillWidth: true
            text: qsTr("The command holds the key: paste it only into an assistant you trust. What an assistant reads here (titles, playlists) goes to the service that runs it.")
            font.family: Theme.font; font.pixelSize: 12; color: Theme.faint
            wrapMode: Text.WordWrap
        }

        // -- what it asked for -----------------------------------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 2
            Text { Layout.fillWidth: true; text: qsTr("Asked lately"); font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text }
            Text {
                visible: ai.calls > 0
                text: qsTr("Calls since the app started: %1").arg(ai.calls)
                font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
            }
        }
        Text {
            visible: ai.calls === 0
            text: qsTr("Nothing yet.")
            font.family: Theme.font; font.pixelSize: 12; color: Theme.faint
        }
        Flow {
            Layout.fillWidth: true
            visible: ai.calls > 0
            spacing: 6
            Repeater {
                model: ai.activity.slice(0, 8)
                Rectangle {
                    required property var modelData
                    width: chip.implicitWidth + 18; height: 24; radius: 8
                    color: modelData.ok ? Theme.tile : Theme.amberSoft
                    Row {
                        id: chip
                        anchors.centerIn: parent
                        spacing: 6
                        Text { text: modelData.tool; font.family: Theme.mono; font.pixelSize: 11; color: modelData.ok ? Theme.text : Theme.amber }
                        Text { text: Qt.formatTime(new Date(modelData.at), "hh:mm"); font.family: Theme.font; font.pixelSize: 11; color: Theme.faint }
                    }
                }
            }
        }
    }
}
