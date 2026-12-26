import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// Lesson details: size, progress, speeds, peers, location, and the files inside
// (untick a file to skip it). Remove / delete from here too.
Dialog {
    id: dlg
    property string lessonId: ""
    property var stateText: function (l) { return "" }
    property var stateIcon: function (l) { return "info" }
    // live copy of the lesson from Lessons.all (refreshes every tick)
    readonly property var lesson: lessonId ? Lessons.all.find((l) => l.id === lessonId) || null : null
    readonly property bool own: !!lesson && !!lesson.local      // the user's own files, no torrent
    property var files: []

    function show(id) { lessonId = id; refreshFiles(); open() }
    function refreshFiles() { files = lessonId ? backend.lessonFiles(lessonId) : []; fileRows.sync(files, "index") }
    KeptModel { id: fileRows }
    function fileIcon(f) {
        const p = f.path.toLowerCase()
        if (f.video || f.episode) return "play"
        if (/\.(srt|vtt|ass|ssa)$/.test(p)) return "cc"
        return "file"
    }
    function addedText(t) {
        return t > 0 ? new Date(t * 1000).toLocaleDateString(Qt.locale(backend.lang), Locale.ShortFormat) : "–"
    }

    onLessonChanged: if (visible && lesson === null) close()   // removed elsewhere
    Timer { interval: 1000; repeat: true; running: dlg.visible; onTriggered: dlg.refreshFiles() }

    parent: Overlay.overlay
    anchors.centerIn: parent
    modal: true
    width: Math.min(680, parent ? parent.width - 48 : 680)
    height: Math.min(implicitHeight, parent ? parent.height - 48 : 720)
    padding: 24
    background: Rectangle { radius: 20; color: Theme.pop; border.color: Theme.line }
    Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.5) }

    contentItem: ColumnLayout {
        spacing: 18
        visible: dlg.lesson !== null

        // -- title ------------------------------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    text: qsTr("Video details")
                    font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.accent
                }
                Text {
                    Layout.fillWidth: true
                    text: dlg.lesson ? (dlg.lesson.title || dlg.lesson.name) : ""
                    font.family: Theme.font; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.text
                    wrapMode: Text.WrapAnywhere; maximumLineCount: 2; elide: Text.ElideRight
                }
                // the torrent's own name, when the title above was cleaned up from it
                Text {
                    Layout.fillWidth: true
                    visible: !!dlg.lesson && !!dlg.lesson.title && dlg.lesson.title !== dlg.lesson.name
                    text: dlg.lesson ? dlg.lesson.name : ""
                    font.family: Theme.mono; font.pixelSize: 11; color: Theme.dim
                    wrapMode: Text.WrapAnywhere; maximumLineCount: 2; elide: Text.ElideRight
                }
                RowLayout {
                    spacing: 6
                    Icon {
                        name: dlg.lesson ? dlg.stateIcon(dlg.lesson) : ""; size: 14
                        color: !dlg.lesson ? Theme.dim : dlg.lesson.state === "seeding" || dlg.lesson.state === "local" ? Theme.green
                             : dlg.lesson.state === "error" ? Theme.err : dlg.lesson.state === "paused" || dlg.lesson.state === "full" || dlg.lesson.state === "away" ? Theme.amber : Theme.accent
                    }
                    Text {
                        text: dlg.lesson ? dlg.stateText(dlg.lesson) : ""
                        font.family: Theme.font; font.pixelSize: 13; color: Theme.dim
                    }
                }
            }
            AppButton {
                Layout.alignment: Qt.AlignTop
                kind: "ghost"; compact: true; implicitWidth: 34; implicitHeight: 34
                iconName: "close"; Accessible.name: qsTr("Close")
                onClicked: dlg.close()
            }
        }

        // -- progress -----------------------------------------------------------------
        ColumnLayout {
            Layout.fillWidth: true
            visible: !dlg.own
            spacing: 8
            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: dlg.lesson ? Math.floor(dlg.lesson.progress * 100) + "%" : ""
                    font.family: Theme.font; font.pixelSize: 26; font.weight: Font.Bold; color: Theme.text
                    font.features: { "tnum": 1 }
                }
                Text {
                    Layout.leftMargin: 6
                    Layout.alignment: Qt.AlignBottom
                    Layout.bottomMargin: 4
                    text: dlg.lesson ? qsTr("%1 of %2").arg(Theme.bytes(dlg.lesson.done)).arg(Theme.bytes(dlg.lesson.size)) : ""
                    font.family: Theme.font; font.pixelSize: 13; color: Theme.dim
                    font.features: { "tnum": 1 }
                }
                Item { Layout.fillWidth: true }
                Text {
                    Layout.alignment: Qt.AlignBottom
                    Layout.bottomMargin: 4
                    visible: dlg.lesson && dlg.lesson.eta >= 0
                    text: dlg.lesson ? qsTr("%1 left").arg(Theme.time(dlg.lesson.eta)) : ""
                    font.family: Theme.font; font.pixelSize: 13; color: Theme.dim
                    font.features: { "tnum": 1 }
                }
            }
            Rectangle {
                Layout.fillWidth: true
                height: 6; radius: 3; color: Theme.track
                Rectangle {
                    height: parent.height; radius: 3
                    width: parent.width * (dlg.lesson ? dlg.lesson.progress : 0)
                    color: !dlg.lesson ? Theme.accent : dlg.lesson.progress >= 1 ? Theme.green
                         : dlg.lesson.state === "paused" || dlg.lesson.state === "full" ? Theme.amberDot : Theme.accent
                    Behavior on width { NumberAnimation { duration: 300 } }
                }
            }
        }

        // -- numbers ------------------------------------------------------------------
        GridLayout {
            Layout.fillWidth: true
            columns: 4
            columnSpacing: 10
            rowSpacing: 10
            Stat { visible: !dlg.own; iconName: "down"; label: qsTr("Download speed"); value: dlg.lesson ? Theme.rate(dlg.lesson.down) : "" }
            Stat { visible: !dlg.own; iconName: "up"; label: qsTr("Upload speed"); value: dlg.lesson ? Theme.rate(dlg.lesson.up) : "" }
            Stat {
                objectName: "peersStat"
                visible: !dlg.own
                iconName: "users"; label: qsTr("Peers"); value: dlg.lesson ? dlg.lesson.peers + "" : ""
                hint: qsTr("See the peers")
                onTapped: { const lid = dlg.lessonId; dlg.close(); ApplicationWindow.window.openPeers(lid) }   // the Peers page
            }
            Stat { visible: !dlg.own; iconName: "share"; label: qsTr("Shared with others"); value: dlg.lesson ? Theme.bytes(dlg.lesson.uploaded) : "" }
            Stat { iconName: "file"; label: qsTr("Size"); value: dlg.lesson ? Theme.bytes(dlg.lesson.size) : "" }
            Stat { iconName: "library"; label: qsTr("Files"); value: dlg.lesson ? dlg.lesson.files + "" : "" }
            Stat { iconName: "recent"; label: qsTr("Added"); value: dlg.lesson ? dlg.addedText(dlg.lesson.added) : "" }
            Stat { iconName: "play"; label: qsTr("Watched"); value: !dlg.lesson ? "–"
                   : dlg.lesson.episodes > 1 ? qsTr("%1 of %2 episodes").arg(dlg.lesson.episodesWatched).arg(dlg.lesson.episodes)
                   : dlg.lesson.duration > 0 ? Theme.time(dlg.lesson.position) + " / " + Theme.time(dlg.lesson.duration) : "–" }
        }

        // -- location, and the web seeds beside it ---------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 48
                radius: 12
                color: Theme.card
                border.color: Theme.line
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 6
                    spacing: 10
                    Icon { name: "folder"; size: 16; color: Theme.dim }
                    Text {
                        Layout.fillWidth: true
                        text: dlg.lesson ? dlg.lesson.location : ""
                        font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                        elide: Text.ElideMiddle
                    }
                    AppButton {
                        kind: "ghost"; compact: true; implicitHeight: 36
                        text: qsTr("Open folder")
                        onClicked: backend.openFolder(dlg.lessonId)
                    }
                }
            }
            AbstractButton {
                id: seedCard
                objectName: "webSeedCard"
                visible: !dlg.own
                readonly property int count: dlg.lesson ? (dlg.lesson.webSeeds || 0) : 0
                readonly property int sending: dlg.lesson ? (dlg.lesson.webSeedDown || 0) : 0
                Layout.preferredWidth: 210
                implicitHeight: 48
                hoverEnabled: true
                Accessible.name: qsTr("Web seeds")
                onClicked: { seedPanel.lessonId = dlg.lessonId; seedPanel.videoName = dlg.lesson ? dlg.lesson.name : ""; seedPanel.open() }
                background: Rectangle {
                    radius: 12
                    color: seedCard.hovered ? Theme.card2 : Theme.card
                    border.color: seedCard.hovered ? Theme.accent : Theme.line
                }
                contentItem: RowLayout {
                    spacing: 10
                    anchors { fill: parent; leftMargin: 14; rightMargin: 10 }
                    Icon { name: "globe"; size: 16; color: seedCard.sending > 0 ? Theme.accent : Theme.dim }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text { text: qsTr("Web seed"); font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.text }
                        Text {
                            Layout.fillWidth: true
                            text: seedCard.sending > 0 ? qsTr("Sending %1").arg(Theme.rate(seedCard.sending))
                                : seedCard.count > 0 ? qsTr("%n web seed(s)", "", seedCard.count)
                                : qsTr("None · add one")
                            font.family: Theme.font; font.pixelSize: 11; color: seedCard.sending > 0 ? Theme.accent : Theme.dim
                            elide: Text.ElideRight
                        }
                    }
                    Icon { name: "chevron"; size: 14; color: Theme.dim }
                }
                WebSeedPanel {
                    id: seedPanel
                    objectName: "webSeedPanel"
                    x: seedCard.width - width
                    y: seedCard.height + 6
                }
            }
        }

        // -- files --------------------------------------------------------------------
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8
            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: dlg.own ? qsTr("Files") : qsTr("Files in this torrent")
                    font.family: Theme.font; font.pixelSize: 14; font.weight: Font.DemiBold; color: Theme.text
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: dlg.lesson && dlg.lesson.episodes > 1 ? qsTr("Tick an episode to download it in the background")
                                                                : qsTr("Untick a file to skip it")
                    font.family: Theme.font; font.pixelSize: 12; color: Theme.faint
                    visible: dlg.files.length > 1 && !dlg.own
                }
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(fileList.contentHeight + 2, 46 * 5 + 2)
                radius: 12
                color: Theme.card
                border.color: Theme.line
                clip: true
                Text {
                    anchors.centerIn: parent
                    visible: dlg.files.length === 0
                    text: qsTr("Getting video info…")
                    font.family: Theme.font; font.pixelSize: 13; color: Theme.faint
                }
                ListView {
                    id: fileList
                    anchors.fill: parent
                    anchors.margins: 1
                    model: fileRows
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollBar { policy: fileList.contentHeight > fileList.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
                    delegate: Rectangle {
                        id: row
                        required property int index
                        readonly property var modelData: dlg.files[index] || ({})
                        width: fileList.width
                        height: 46
                        color: rowHover.hovered ? Theme.hover : "transparent"
                        HoverHandler { id: rowHover }
                        Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: Theme.line; visible: row.index > 0 }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 14
                            spacing: 10
                            // tick box: download this file or skip it (the video is always downloaded)
                            AbstractButton {
                                id: tick
                                visible: !dlg.own
                                implicitWidth: 20; implicitHeight: 20
                                padding: 0
                                enabled: !row.modelData.video
                                checked: row.modelData.wanted
                                hoverEnabled: true
                                onClicked: { backend.setFileWanted(dlg.lessonId, row.modelData.index, !row.modelData.wanted); dlg.refreshFiles() }
                                background: Rectangle {
                                    radius: 6
                                    color: tick.checked ? (tick.enabled ? Theme.accent : Theme.have) : "transparent"
                                    border.width: tick.checked ? 0 : 1.5
                                    border.color: tick.hovered ? Theme.accent : Theme.have
                                }
                                contentItem: Item {
                                    Icon { anchors.centerIn: parent; name: tick.checked ? "check" : ""; size: 14; stroke: 2.6; color: "white" }
                                }
                            }
                            Icon { name: dlg.fileIcon(row.modelData); size: 16; color: row.modelData.wanted ? Theme.dim : Theme.faint }
                            Text {
                                Layout.fillWidth: true
                                text: row.modelData.path
                                font.family: Theme.font; font.pixelSize: 13
                                color: row.modelData.wanted ? Theme.text : Theme.faint
                                font.strikeout: !row.modelData.wanted
                                elide: Text.ElideMiddle
                            }
                            // play this episode
                            AppButton {
                                visible: row.modelData.episode
                                kind: "ghost"; compact: true; implicitWidth: 30; implicitHeight: 30
                                iconName: "play"
                                Accessible.name: qsTr("Play this episode")
                                onClicked: { dlg.close(); backend.playEpisode(dlg.lessonId, row.modelData.index, 0, 0) }
                            }
                            Text {
                                text: Theme.bytes(row.modelData.size)
                                font.family: Theme.font; font.pixelSize: 12; color: Theme.faint
                                font.features: { "tnum": 1 }
                            }
                            // per-file progress
                            Item {
                                visible: !dlg.own
                                implicitWidth: 92; implicitHeight: 16
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 56; height: 4; radius: 2; color: Theme.track
                                    Rectangle {
                                        height: parent.height; radius: 2
                                        width: parent.width * row.modelData.progress
                                        color: row.modelData.progress >= 1 ? Theme.green : Theme.accent
                                    }
                                }
                                Text {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: row.modelData.wanted || row.modelData.progress > 0 ? Math.floor(row.modelData.progress * 100) + "%" : qsTr("Skipped")
                                    font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                                    font.features: { "tnum": 1 }
                                }
                            }
                        }
                    }
                }
            }
        }

        // -- actions ------------------------------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 4
            spacing: 8
            AppButton {
                visible: !dlg.own
                kind: "soft"; compact: true; iconName: "link"; text: qsTr("Copy magnet link")
                onClicked: backend.copyLink(dlg.lessonId)
            }
            AppButton {
                visible: !dlg.own
                kind: "soft"; compact: true
                iconName: dlg.lesson && dlg.lesson.state === "paused" ? "share" : "pause"
                text: !dlg.lesson ? "" : dlg.lesson.state === "paused" ? qsTr("Continue")
                      : dlg.lesson.progress >= 1 ? qsTr("Pause sharing") : qsTr("Pause download")
                onClicked: backend.setPaused(dlg.lessonId, dlg.lesson.state !== "paused")
            }
            AppButton {
                id: limitBtn
                visible: !dlg.own
                kind: "soft"; compact: true; iconName: "speed"
                text: qsTr("Speed limits")
                ink: dlg.lesson && ((dlg.lesson.down_limit || 0) > 0 || (dlg.lesson.up_limit || 0) > 0) ? Theme.accent : Theme.text
                onClicked: detailLimits.popup(limitBtn, 0, limitBtn.height + 6)
            }
            Text {
                Layout.fillWidth: true
                visible: dlg.own
                text: qsTr("Your own files. They play from where they are. The app never copies or deletes them, and peers don’t get them.")
                wrapMode: Text.Wrap
                font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
            }
            Item { Layout.fillWidth: true; visible: !dlg.own }
            AppButton {
                id: removeBtn
                kind: "soft"; compact: true; iconName: "trash"; text: qsTr("Remove…")
                ink: Theme.err
                onClicked: removeMenu.popup(removeBtn, 0, removeBtn.height + 6)
            }
        }
    }

    VideoLimitMenu { id: detailLimits; objectName: "detailLimits"; lesson: dlg.lesson }

    StyledMenu {
        id: removeMenu
        StyledMenuItem {
            iconName: "close"; text: qsTr("Remove from library")
            onTriggered: { backend.remove(dlg.lessonId, false); dlg.close() }
        }
        StyledMenuItem {
            visible: !dlg.own
            height: visible ? implicitHeight : 0
            iconName: "trash"; danger: true; text: qsTr("Remove and delete files")
            onTriggered: confirmDelete.open()
        }
    }

    Dialog {
        id: confirmDelete
        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        width: 420
        padding: 22
        background: Rectangle { radius: 18; color: Theme.pop; border.color: Theme.line }
        contentItem: ColumnLayout {
            spacing: 12
            Text { text: qsTr("Delete this video?"); font.family: Theme.font; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.text }
            Text {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("“%1” will be deleted from this computer and you stop sharing it.").arg(dlg.lesson ? (dlg.lesson.title || dlg.lesson.name) : "")
                font.family: Theme.font; font.pixelSize: 14; color: Theme.dim
            }
            RowLayout {
                Layout.topMargin: 8
                Layout.alignment: Qt.AlignRight
                spacing: 8
                AppButton { kind: "soft"; compact: true; text: qsTr("Cancel"); onClicked: confirmDelete.close() }
                AppButton {
                    kind: "primary"; compact: true; iconName: "trash"; text: qsTr("Delete")
                    onClicked: { confirmDelete.close(); backend.remove(dlg.lessonId, true); dlg.close() }
                }
            }
        }
    }

    // a number tile; one with a hint opens something when clicked
    component Stat: Rectangle {
        id: stat
        property string iconName: ""
        property string label: ""
        property string value: ""
        property string hint: ""
        signal tapped()
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: 66
        radius: 12
        color: hint && statHover.hovered ? Theme.card2 : Theme.card
        border.color: hint && statHover.hovered ? Theme.accent : Theme.line
        HoverHandler { id: statHover; enabled: stat.hint !== ""; cursorShape: Qt.PointingHandCursor }
        TapHandler { enabled: stat.hint !== ""; onTapped: stat.tapped() }
        Icon {
            visible: stat.hint !== ""
            anchors { right: parent.right; top: parent.top; margins: 12 }
            name: "chevron"; size: 13; color: statHover.hovered ? Theme.accent : Theme.faint
        }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 4
            RowLayout {
                spacing: 6
                Icon { name: iconName; size: 13; color: Theme.faint }
                Text {
                    Layout.fillWidth: true
                    text: label; elide: Text.ElideRight
                    font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
                }
            }
            Text {
                Layout.fillWidth: true
                text: value; elide: Text.ElideRight
                font.family: Theme.font; font.pixelSize: 15; font.weight: Font.DemiBold; color: Theme.text
                font.features: { "tnum": 1 }
            }
        }
    }
}
