import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// One video's web seeds (BEP 19): HTTP servers that hold the same file, used when no peer has the part
// that is needed. Add one (it is checked at once), check one again, remove the ones you added.
// Opened from the details dialog's Web seed card.
Popup {
    id: panel
    property string lessonId: ""
    property var seeds: []               // backend.webSeeds(lessonId): url, own, check, detail
    property string addError: ""         // bad_url | exists

    // a new array rebuilds the rows (and the button under the mouse): only when something changed
    function refresh() {
        const now = lessonId ? backend.webSeeds(lessonId) : []
        if (JSON.stringify(now) !== JSON.stringify(seeds)) seeds = now
    }
    function add() {
        addError = backend.addWebSeed(lessonId, field.text)
        if (!addError) field.text = ""
        refresh()
    }
    function checkText(s) {
        switch (s.check) {
        case "checking": return qsTr("Checking…")
        case "ok": return qsTr("Ready: the file is there, and it can send parts of it")
        case "not_found": return qsTr("Not found on the server (404)")
        case "http": return qsTr("The server answered with error %1").arg(s.detail)
        case "no_ranges": return qsTr("The server can only send the whole file, not parts of it")
        case "size": return qsTr("The file on the server is a different size (%1)").arg(Theme.bytes(parseInt(s.detail) || 0))
        case "unreachable": return qsTr("Can’t connect: %1").arg(s.detail)
        case "no_host": return qsTr("Can’t connect: no server has that name")
        case "refused": return qsTr("Can’t connect: nothing answers at that address")
        case "timeout": return qsTr("Can’t connect: the server took too long to answer")
        }
        return s.own ? qsTr("Not checked yet") : qsTr("From the torrent · not checked")
    }
    function checkInk(s) {
        return s.check === "ok" ? Theme.green : s.check === "checking" || s.check === "" ? Theme.dim : Theme.err
    }

    onAboutToShow: { addError = ""; refresh() }
    Timer { interval: 1000; repeat: true; running: panel.visible; onTriggered: panel.refresh() }

    width: 460
    padding: 14
    margins: 12                          // stays inside the window
    modal: false
    focus: true
    background: Rectangle { radius: 16; color: Theme.pop; border.color: Theme.line }

    contentItem: ColumnLayout {
        spacing: 10
        Text {
            text: qsTr("Web seeds")
            font.family: Theme.font; font.pixelSize: 14; font.weight: Font.DemiBold; color: Theme.text
        }
        Text {
            Layout.fillWidth: true
            wrapMode: Text.Wrap; lineHeight: 1.25
            text: qsTr("A web server with the same file, such as your own cloud storage. When no peer has the part a viewer needs, it comes from there. Copy magnet link takes it along.")
            font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
        }

        // -- the seeds ---------------------------------------------------------------
        Repeater {
            model: panel.seeds
            Rectangle {
                id: seedRow
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: seedCol.implicitHeight + 16
                radius: 10
                color: Theme.card
                border.color: Theme.line
                RowLayout {
                    anchors { fill: parent; leftMargin: 12; rightMargin: 6 }
                    spacing: 6
                    ColumnLayout {
                        id: seedCol
                        Layout.fillWidth: true
                        spacing: 3
                        Text {
                            Layout.fillWidth: true
                            text: seedRow.modelData.url
                            font.family: Theme.mono; font.pixelSize: 11; color: Theme.text
                            elide: Text.ElideMiddle
                        }
                        Text {
                            Layout.fillWidth: true
                            text: panel.checkText(seedRow.modelData)
                            font.family: Theme.font; font.pixelSize: 11; color: panel.checkInk(seedRow.modelData)
                            elide: Text.ElideRight
                        }
                    }
                    AppButton {
                        kind: "ghost"; compact: true; implicitWidth: 30; implicitHeight: 30
                        iconName: "replay"; iconSize: 14
                        enabled: seedRow.modelData.check !== "checking"
                        Accessible.name: qsTr("Check again")
                        ToolTip.visible: hovered; ToolTip.delay: 400; ToolTip.text: qsTr("Check again")
                        onClicked: { backend.checkWebSeed(panel.lessonId, seedRow.modelData.url); panel.refresh() }
                    }
                    AppButton {
                        visible: seedRow.modelData.own
                        kind: "ghost"; compact: true; implicitWidth: 30; implicitHeight: 30
                        iconName: "close"; iconSize: 14
                        Accessible.name: qsTr("Remove this web seed")
                        ToolTip.visible: hovered; ToolTip.delay: 400; ToolTip.text: qsTr("Remove this web seed")
                        onClicked: { backend.removeWebSeed(panel.lessonId, seedRow.modelData.url); panel.refresh() }
                    }
                }
            }
        }

        // -- add one ------------------------------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            TextField {
                id: field
                Layout.fillWidth: true
                implicitHeight: 36
                placeholderText: "https://…/video.mp4"; placeholderTextColor: Theme.faint
                selectByMouse: true
                color: Theme.text
                font.family: Theme.mono; font.pixelSize: 12
                leftPadding: 10; rightPadding: 10
                Accessible.name: qsTr("Web seed address")
                background: Rectangle { radius: 10; color: Theme.card; border.color: field.activeFocus ? Theme.accent : Theme.line }
                onTextEdited: panel.addError = ""
                onAccepted: panel.add()
            }
            AppButton {
                kind: "primary"; compact: true; iconName: "plus"
                text: qsTr("Add")
                enabled: field.text.trim().length > 0
                onClicked: panel.add()
            }
        }
        Text {
            Layout.fillWidth: true
            visible: panel.addError !== ""
            wrapMode: Text.Wrap
            text: panel.addError === "exists" ? qsTr("This video already has that web seed.")
                                              : qsTr("Use a web address that starts with http:// or https://.")
            font.family: Theme.font; font.pixelSize: 12; color: Theme.err
        }
        Text {
            Layout.fillWidth: true
            wrapMode: Text.Wrap; lineHeight: 1.25
            text: qsTr("For a torrent with several files, give the folder that holds the torrent’s folder. A magnet link alone can’t start from a web seed: viewers first need one peer, or the .torrent file, to learn what is in it.")
            font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
        }
    }
}
