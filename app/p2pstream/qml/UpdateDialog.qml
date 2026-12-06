import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// Updates (design board 01d): this version, the update state from `updater` (updater.py), what changed, and
// the switch for daily checks. showWhatsNew(since) opens it after an update with every change since `since`.
Dialog {
    id: dlg
    property string mode: "updates"          // updates | whatsnew
    property var sinceNotes: []              // whatsnew: [{version, date, text}] from the bundled CHANGELOG.md
    readonly property string st: updater.state

    function showUpdates() {
        mode = "updates"
        // always ask GitHub again: an offer found earlier may be older than the latest release by now
        if (st !== "checking" && st !== "downloading") updater.check()
        open()
    }
    function showWhatsNew(since) {
        sinceNotes = updater.notesSince(since)
        if (!sinceNotes.length) return
        mode = "whatsnew"
        open()
    }
    // CHANGELOG / release text as Markdown, with its "### Added" headings as bold lines
    function md(text) { return (text || "").replace(/^###\s+(.+)$/gm, "**$1**").replace(/`([^`]+)`/g, "$1") }
    function notesText() {
        if (mode === "whatsnew")
            return sinceNotes.map(n => (sinceNotes.length > 1 ? "#### " + qsTr("Version %1").arg(n.version) + "\n\n" : "") + md(n.text)).join("\n\n")
        if (st === "available" || st === "downloading" || st === "ready") return md(updater.notes)
        const here = updater.notesSince("")
        return here.length ? md(here[0].text) : ""
    }

    parent: Overlay.overlay
    anchors.centerIn: parent
    modal: true
    width: Math.min(580, parent ? parent.width - 48 : 580)
    padding: 24
    background: Rectangle { radius: 20; color: Theme.pop; border.color: Theme.line }
    Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.5) }

    contentItem: ColumnLayout {
        spacing: 16

        // -- header: the app and its version -------------------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: 14
            Image { source: "logo.svg"; sourceSize: Qt.size(88, 88); Layout.preferredWidth: 44; Layout.preferredHeight: 44; smooth: true }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    Layout.fillWidth: true
                    text: dlg.mode === "whatsnew" ? qsTr("Updated to %1").arg(updater.current) : appName
                    elide: Text.ElideRight
                    font.family: Theme.font; font.pixelSize: dlg.mode === "whatsnew" ? 20 : 16; font.weight: Font.Bold; color: Theme.text
                }
                Text {
                    text: dlg.mode === "whatsnew" ? qsTr("Here’s what changed.") : qsTr("Version %1").arg(updater.current)
                    font.family: Theme.font; font.pixelSize: 13; color: Theme.dim
                }
            }
            AppButton { kind: "ghost"; compact: true; implicitWidth: 34; implicitHeight: 34; Layout.alignment: Qt.AlignTop; iconName: "close"; Accessible.name: qsTr("Close"); onClicked: dlg.close() }
        }

        // -- the update state ------------------------------------------------------------------------
        Rectangle {
            visible: dlg.mode === "updates"
            Layout.fillWidth: true
            implicitHeight: stateCol.implicitHeight + 28
            radius: 14
            color: dlg.st === "available" || dlg.st === "ready" ? Theme.accentSoft : dlg.st === "error" ? Theme.errSoft : Theme.card
            border.color: dlg.st === "available" || dlg.st === "ready" ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35) : Theme.line
            ColumnLayout {
                id: stateCol
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 16 }
                spacing: 10
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    Rectangle {
                        Layout.preferredWidth: 36; Layout.preferredHeight: 36; radius: 10
                        color: dlg.st === "latest" ? Theme.greenSoft : dlg.st === "error" ? "transparent" : Theme.tile
                        Icon {
                            id: stateIcon
                            anchors.centerIn: parent
                            size: 19
                            name: dlg.st === "latest" ? "check" : dlg.st === "error" ? "alert" : dlg.st === "ready" ? "sparkle" : dlg.st === "downloading" ? "down" : "update"
                            color: dlg.st === "latest" ? Theme.green : dlg.st === "error" ? Theme.err : Theme.accent
                            RotationAnimator on rotation {
                                running: dlg.st === "checking"; from: 0; to: 360; duration: 1100; loops: Animation.Infinite
                                onRunningChanged: if (!running) stateIcon.rotation = 0
                            }
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: dlg.st === "checking" ? qsTr("Checking for updates…")
                                : dlg.st === "latest" ? qsTr("You have the latest version")
                                : dlg.st === "available" ? qsTr("Version %1 is available").arg(updater.version)
                                : dlg.st === "downloading" ? qsTr("Downloading version %1…").arg(updater.version)
                                : dlg.st === "ready" ? qsTr("Version %1 is ready to install").arg(updater.version)
                                : dlg.st === "error" ? (updater.error === "bad_file" ? qsTr("The download was damaged")
                                                      : updater.error === "offline" ? qsTr("Can’t reach GitHub")
                                                      : qsTr("Couldn’t check for updates"))
                                : qsTr("Check for a new version")
                            font.family: Theme.font; font.pixelSize: 14; font.weight: Font.DemiBold
                            color: dlg.st === "error" ? Theme.err : Theme.text
                        }
                        Text {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            visible: text !== ""
                            text: dlg.st === "latest" && updater.lastCheck > 0 ? qsTr("Checked %1").arg(Qt.formatDateTime(new Date(updater.lastCheck * 1000), Qt.locale(Theme.lang), Locale.ShortFormat))
                                : dlg.st === "available" ? (updater.canInstall ? qsTr("%1 download. The app updates itself and opens again.").arg(Theme.bytes(updater.size))
                                                                               : qsTr("This copy wasn’t installed with Setup, so get the new one from GitHub."))
                                : dlg.st === "downloading" ? qsTr("%1 of %2").arg(Theme.bytes(updater.done)).arg(Theme.bytes(updater.total))
                                : dlg.st === "ready" ? qsTr("The app closes, installs it and opens again. Your videos and where you stopped stay as they are.")
                                : dlg.st === "error" ? (updater.error === "bad_file" ? qsTr("It didn’t match the file on GitHub, so it was thrown away. Try again.")
                                                      : qsTr("Check your internet connection and try again."))
                                : ""
                            font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                            font.features: { "tnum": 1 }
                        }
                    }
                    AppButton {
                        visible: dlg.st !== "checking"
                        kind: dlg.st === "available" || dlg.st === "ready" ? "primary" : "soft"
                        enabled: !updater.busy || dlg.st === "downloading"     // a quiet check runs
                        compact: true
                        iconName: dlg.st === "available" ? (updater.canInstall ? "down" : "external") : dlg.st === "ready" ? "update" : dlg.st === "downloading" ? "close" : "update"
                        text: dlg.st === "available" ? (updater.canInstall ? qsTr("Update now") : qsTr("Get it on GitHub"))
                            : dlg.st === "ready" ? qsTr("Restart to update")
                            : dlg.st === "downloading" ? qsTr("Cancel")
                            : dlg.st === "error" ? qsTr("Try again")
                            : qsTr("Check now")
                        onClicked: {
                            if (dlg.st === "available") updater.download()
                            else if (dlg.st === "ready") updater.install()
                            else if (dlg.st === "downloading") updater.cancel()
                            else if (dlg.st === "error") updater.retry()
                            else updater.check()
                        }
                    }
                }
                Rectangle {
                    visible: dlg.st === "downloading"
                    Layout.fillWidth: true
                    height: 6; radius: 3; color: Theme.track
                    Rectangle {
                        height: parent.height; radius: 3; color: Theme.accent
                        width: parent.width * (updater.total > 0 ? Math.min(1, updater.done / updater.total) : 0)
                    }
                }
            }
        }

        // -- what changed --------------------------------------------------------------------------
        Text {
            visible: notes.text !== "" && dlg.mode === "updates"
            text: (dlg.st === "available" || dlg.st === "downloading" || dlg.st === "ready")
                  ? qsTr("What’s new in %1").arg(updater.version) : qsTr("What’s new in this version")
            font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
            Layout.bottomMargin: -6
        }
        Rectangle {
            visible: notes.text !== ""
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(notes.implicitHeight + 28, dlg.mode === "whatsnew" ? 420 : 280)
            radius: 12
            color: Theme.card
            border.color: Theme.line
            Flickable {
                id: notesFlick
                anchors.fill: parent
                anchors.margins: 1
                contentHeight: notes.implicitHeight + 26
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}
                Text {
                    id: notes
                    x: 14; y: 13
                    width: notesFlick.width - 28
                    text: dlg.notesText()
                    textFormat: Text.MarkdownText
                    wrapMode: Text.Wrap
                    lineHeight: 1.25
                    font.family: Theme.font; font.pixelSize: 13; color: Theme.dim
                    linkColor: Theme.link
                    onLinkActivated: (link) => Qt.openUrlExternally(link)
                }
            }
        }

        // -- daily checks ------------------------------------------------------------------------
        AbstractButton {
            id: auto
            visible: dlg.mode === "updates"
            Layout.fillWidth: true
            implicitHeight: autoCol.implicitHeight + 12
            hoverEnabled: true
            onClicked: updater.autoCheck = !updater.autoCheck
            Accessible.role: Accessible.CheckBox
            Accessible.checked: updater.autoCheck
            background: Item {}
            contentItem: RowLayout {
                spacing: 12
                Rectangle {
                    Layout.alignment: Qt.AlignTop
                    Layout.topMargin: 1
                    width: 36; height: 20; radius: 10
                    color: updater.autoCheck ? Theme.primary : Theme.track
                    Rectangle {
                        width: 16; height: 16; radius: 8; y: 2
                        x: updater.autoCheck ? 18 : 2
                        color: "white"
                        Behavior on x { NumberAnimation { duration: 120 } }
                    }
                }
                ColumnLayout {
                    id: autoCol
                    Layout.fillWidth: true
                    spacing: 2
                    Text { Layout.fillWidth: true; text: qsTr("Check for updates automatically"); wrapMode: Text.Wrap; font.family: Theme.font; font.pixelSize: 13; color: Theme.text }
                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: qsTr("Once a day the app asks GitHub for the latest version. GitHub sees your IP address, nothing else.")
                        font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            AppButton {
                kind: "ghost"; compact: true
                iconName: "external"
                text: qsTr("All releases")
                onClicked: updater.openPage()
            }
            Item { Layout.fillWidth: true }
            AppButton {
                kind: dlg.mode === "whatsnew" ? "primary" : "soft"
                compact: true
                text: dlg.mode === "whatsnew" ? qsTr("Got it") : qsTr("Close")
                onClicked: dlg.close()
            }
        }
    }
}
