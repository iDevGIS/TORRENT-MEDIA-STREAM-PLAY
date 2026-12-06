import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtQuick.Layouts

// Storage (design board "Storage"): the drive and folder new videos go to, moving the ones you have,
// and a space limit for everything the app downloads (default: no limit).
Dialog {
    id: dlg
    property var drives: []
    property string path: ""
    property bool limited: false
    property bool move: false
    property var info: ({ free: -1, toMove: 0, same: true })
    property string error: ""
    readonly property real gb: 1024 * 1024 * 1024
    readonly property real used: backend.totals.used || 0

    function driveOf(p) { const m = /^([A-Za-z]:)/.exec(p || ""); return m ? m[1].toUpperCase() : "/" }
    function show() {
        drives = backend.drives()
        path = backend.downloadDir
        const lim = backend.totals.storageLimit || 0
        limited = lim > 0
        limitField.text = lim > 0 ? String(Math.max(1, Math.round(lim / gb))) : String(Math.max(10, Math.ceil(used / gb / 10) * 10 + 50))
        move = false
        error = ""
        refresh()
        open()
    }
    function refresh() { info = backend.folderInfo(path) }
    function save() {
        const lim = limited ? Math.max(1, parseInt(limitField.text) || 0) * gb : 0
        const err = backend.setStorage(path, move && !info.same, lim)
        if (err === "not_writable") error = qsTr("Videos can’t be saved in this folder. Pick another one.")
        else if (err === "bad_path") error = qsTr("Type a full folder path, like %1.").arg("D:\\Videos")
        else close()
    }

    parent: Overlay.overlay
    anchors.centerIn: parent
    modal: true
    width: Math.min(600, parent ? parent.width - 48 : 600)
    padding: 24
    background: Rectangle { radius: 20; color: Theme.pop; border.color: Theme.line }
    Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.5) }

    contentItem: ColumnLayout {
        spacing: 16

        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: qsTr("Storage")
                font.family: Theme.font; font.pixelSize: 20; font.weight: Font.Bold; color: Theme.text
            }
            AppButton { kind: "ghost"; compact: true; implicitWidth: 34; implicitHeight: 34; iconName: "close"; Accessible.name: qsTr("Close"); onClicked: dlg.close() }
        }

        // -- where new videos go --------------------------------------------------------------
        Text { text: qsTr("Save videos to"); font.family: Theme.font; font.pixelSize: 14; font.weight: Font.DemiBold; color: Theme.text }
        Flow {
            Layout.fillWidth: true
            spacing: 8
            Repeater {
                model: dlg.drives
                AbstractButton {
                    id: drv
                    readonly property bool sel: dlg.driveOf(dlg.path) === dlg.driveOf(modelData.root)
                    width: 172; height: 64
                    hoverEnabled: true
                    onClicked: { dlg.path = backend.folderOnDrive(modelData.root); dlg.error = ""; dlg.refresh() }
                    background: Rectangle {
                        radius: 12
                        color: drv.sel ? Theme.accentSoft : drv.hovered ? Theme.hover : Theme.card
                        border.width: drv.sel ? 2 : 1
                        border.color: drv.sel ? Theme.accent : Theme.line
                    }
                    contentItem: ColumnLayout {
                        spacing: 5
                        Text {
                            Layout.fillWidth: true
                            Layout.leftMargin: 12; Layout.rightMargin: 12
                            text: modelData.root.replace(/\\$/, "") + (modelData.name ? "  " + modelData.name : "")
                            elide: Text.ElideRight
                            font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold
                            color: drv.sel ? Theme.accent : Theme.text
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.leftMargin: 12; Layout.rightMargin: 12
                            height: 4; radius: 2; color: Theme.track
                            Rectangle {
                                height: parent.height; radius: 2
                                width: parent.width * (1 - modelData.free / Math.max(1, modelData.total))
                                color: modelData.free < 10 * dlg.gb ? Theme.amberDot : Theme.accent
                            }
                        }
                        Text {
                            Layout.leftMargin: 12
                            text: qsTr("%1 free of %2").arg(Theme.bytes(modelData.free)).arg(Theme.bytes(modelData.total))
                            font.family: Theme.font; font.pixelSize: 11; color: Theme.dim
                            font.features: { "tnum": 1 }
                        }
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            TextField {
                id: pathField
                Layout.fillWidth: true
                implicitHeight: 40
                text: dlg.path
                onTextEdited: { dlg.path = text; dlg.error = ""; dlg.refresh() }
                selectByMouse: true
                color: Theme.text
                font.family: Theme.font; font.pixelSize: 13
                leftPadding: 12
                Accessible.name: qsTr("Folder")
                background: Rectangle { radius: 10; color: Theme.card; border.color: dlg.error ? Theme.err : pathField.activeFocus ? Theme.accent : Theme.line }
            }
            AppButton { kind: "soft"; compact: true; implicitHeight: 40; iconName: "folder"; text: qsTr("Browse…"); onClicked: folderDialog.open() }
        }
        Text {
            Layout.fillWidth: true
            visible: dlg.error !== "" || dlg.info.free >= 0
            text: dlg.error || qsTr("%1 free on %2").arg(Theme.bytes(dlg.info.free)).arg(dlg.driveOf(dlg.path))
            color: dlg.error ? Theme.err : Theme.dim
            font.family: Theme.font; font.pixelSize: 12
            wrapMode: Text.Wrap
        }
        // move what is already downloaded
        CheckRow {
            visible: !dlg.info.same && dlg.info.toMove > 0
            checked: dlg.move
            onFlip: dlg.move = !dlg.move
            text: qsTr("Move the videos I already have (%1)").arg(Theme.bytes(dlg.info.toMove))
            note: qsTr("Otherwise they stay where they are, and only new videos go to the new folder. Moving between drives takes a while.")
        }

        Rectangle { Layout.fillWidth: true; height: 1; color: Theme.line }

        // -- space limit ---------------------------------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            Text { Layout.fillWidth: true; text: qsTr("Space limit"); font.family: Theme.font; font.pixelSize: 14; font.weight: Font.DemiBold; color: Theme.text }
            Text {
                text: qsTr("Using %1 now").arg(Theme.bytes(dlg.used))
                font.family: Theme.font; font.pixelSize: 12; color: Theme.dim; font.features: { "tnum": 1 }
            }
        }
        RowLayout {
            spacing: 8
            Segment { text: qsTr("No limit"); on: !dlg.limited; onClicked: dlg.limited = false }
            Segment { text: qsTr("Up to"); on: dlg.limited; onClicked: { dlg.limited = true; limitField.forceActiveFocus() } }
            TextField {
                id: limitField
                enabled: dlg.limited
                opacity: enabled ? 1 : 0.5
                implicitWidth: 90; implicitHeight: 38
                horizontalAlignment: TextInput.AlignRight
                validator: IntValidator { bottom: 1; top: 999999 }
                inputMethodHints: Qt.ImhDigitsOnly
                selectByMouse: true
                color: Theme.text
                font.family: Theme.mono; font.pixelSize: 14
                rightPadding: 10
                Accessible.name: qsTr("Space limit in GB")
                background: Rectangle { radius: 10; color: Theme.card; border.color: limitField.activeFocus ? Theme.accent : Theme.line }
            }
            Text { text: "GB"; font.family: Theme.font; font.pixelSize: 13; color: Theme.dim; opacity: dlg.limited ? 1 : 0.5 }
        }
        Text {
            Layout.fillWidth: true
            wrapMode: Text.Wrap; lineHeight: 1.3
            text: dlg.limited && (parseInt(limitField.text) || 0) * dlg.gb <= dlg.used
                  ? qsTr("Your videos already use more than this, so downloads pause right away. Remove videos you’ve finished to make room.")
                  : qsTr("When your videos reach the limit, downloads pause until you remove some or raise the limit. Videos you have keep playing and sharing.")
            font.family: Theme.font; font.pixelSize: 12
            color: dlg.limited && (parseInt(limitField.text) || 0) * dlg.gb <= dlg.used ? Theme.amber : Theme.dim
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 4
            spacing: 8
            Item { Layout.fillWidth: true }
            AppButton { kind: "soft"; compact: true; text: qsTr("Cancel"); onClicked: dlg.close() }
            AppButton { kind: "primary"; compact: true; iconName: "check"; text: qsTr("Save"); onClicked: dlg.save() }
        }
    }

    FolderDialog {
        id: folderDialog
        title: qsTr("Choose a folder for your videos")
        currentFolder: "file:///" + dlg.path.replace(/\\/g, "/")
        onAccepted: {
            let p = decodeURIComponent(selectedFolder.toString().replace(/^file:\/{2,3}/, ""))
            if (/^[A-Za-z]:/.test(p)) p = p.replace(/\//g, "\\")
            else p = "/" + p.replace(/^\/+/, "")
            dlg.path = p; dlg.error = ""; dlg.refresh()
        }
    }

    component Segment: AbstractButton {
        id: seg
        property bool on: false
        implicitHeight: 38
        leftPadding: 14; rightPadding: 14
        hoverEnabled: true
        background: Rectangle {
            radius: 10
            color: seg.on ? Theme.accentSoft : seg.hovered ? Theme.hover : Theme.card
            border.width: seg.on ? 2 : 1
            border.color: seg.on ? Theme.accent : Theme.line
        }
        contentItem: Text {
            text: seg.text
            verticalAlignment: Text.AlignVCenter
            font.family: Theme.font; font.pixelSize: 13; font.weight: seg.on ? Font.DemiBold : Font.Normal
            color: seg.on ? Theme.accent : Theme.text
        }
    }

    component CheckRow: AbstractButton {
        id: cr
        property string note: ""
        signal flip()
        Layout.fillWidth: true
        implicitHeight: crCol.implicitHeight + 16
        hoverEnabled: true
        onClicked: flip()
        background: Rectangle { radius: 12; color: cr.hovered ? Theme.hover : "transparent" }
        contentItem: RowLayout {
            spacing: 10
            Rectangle {
                Layout.alignment: Qt.AlignTop
                Layout.topMargin: 2; Layout.leftMargin: 6
                width: 20; height: 20; radius: 6
                color: cr.checked ? Theme.accent : "transparent"
                border.width: cr.checked ? 0 : 1.5
                border.color: Theme.have
                Icon { anchors.centerIn: parent; name: cr.checked ? "check" : ""; size: 14; stroke: 2.6; color: "white" }
            }
            ColumnLayout {
                id: crCol
                Layout.fillWidth: true
                spacing: 2
                Text { Layout.fillWidth: true; text: cr.text; wrapMode: Text.Wrap; font.family: Theme.font; font.pixelSize: 13; color: Theme.text }
                Text { Layout.fillWidth: true; text: cr.note; wrapMode: Text.Wrap; font.family: Theme.font; font.pixelSize: 12; color: Theme.dim }
            }
        }
    }
}
