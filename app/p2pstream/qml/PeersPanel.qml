import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// Who we are connected to: every peer (and web seed) of every video that has some, or of one video (lessonId).
// Each row: address and program, how we are connected and where we heard of it, how much of the video the peer
// has, and the speed both ways. Opened from the sidebar's Online card and from the details dialog's Peers tile.
// Only what libtorrent already knows: nothing is looked up on the internet.
Popup {
    id: panel
    property string lessonId: ""         // "" = every video with peers
    property var groups: []              // backend.peers(lessonId)
    property var rows: []                // groups flattened: a header row per video (all videos only), then its peers
    readonly property int peerCount: groups.reduce((n, g) => n + g.rows.length, 0)
    readonly property int sendingCount: groups.reduce((n, g) => n + g.sending, 0)
    readonly property int receivingCount: groups.reduce((n, g) => n + g.receiving, 0)

    function refresh() {
        const g = backend.peers(lessonId)
        const out = []
        for (const x of g) {
            if (!lessonId)
                out.push({ k: "g:" + x.id, group: true, title: x.title, count: x.rows.length })
            for (const r of x.rows)
                out.push(Object.assign({ k: x.id + "|" + r.address, group: false }, r))
        }
        groups = g
        rows = out
        kept.sync(out, "k")
    }
    function sourceName(s) {
        switch (s) {
        case "tracker": return qsTr("Tracker")
        case "dht": return qsTr("DHT")
        case "pex": return qsTr("Peer exchange")
        case "lsd": return qsTr("Local network")
        case "resume": return qsTr("Link or saved list")
        }
        return s
    }
    function howText(r) {
        if (r.web) return qsTr("Web seed · HTTP")
        const parts = [r.transport === "utp" ? "uTP" : "TCP"]
        if (r.encrypted) parts.push(qsTr("Encrypted"))
        parts.push(r.incoming ? qsTr("They connected") : qsTr("We connected"))
        if (r.lan) parts.push(qsTr("On your network"))
        else if (r.sources.length) parts.push(qsTr("Found by %1").arg(r.sources.map(sourceName).join(", ")))
        return parts.join(" · ")
    }

    KeptModel { id: kept }
    onAboutToShow: refresh()
    Timer { interval: 1000; repeat: true; running: panel.visible; onTriggered: panel.refresh() }

    width: 560
    height: Math.min(implicitHeight, (parent && parent.Window.height ? parent.Window.height : 800) - 24)
    padding: 14
    margins: 12
    modal: false
    focus: true
    background: Rectangle { radius: 16; color: Theme.pop; border.color: Theme.line }

    contentItem: ColumnLayout {
        spacing: 10
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    text: qsTr("Peers")
                    font.family: Theme.font; font.pixelSize: 14; font.weight: Font.DemiBold; color: Theme.text
                }
                Text {
                    Layout.fillWidth: true
                    text: qsTr("%n peer(s)", "", panel.peerCount) + "  ·  "
                          + qsTr("Sending to you: %1").arg(panel.sendingCount) + "  ·  "
                          + qsTr("Getting from you: %1").arg(panel.receivingCount)
                    font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                    elide: Text.ElideRight
                }
            }
            AppButton {
                Layout.alignment: Qt.AlignTop
                kind: "ghost"; compact: true; implicitWidth: 30; implicitHeight: 30
                iconName: "close"; iconSize: 14
                Accessible.name: qsTr("Close")
                onClicked: panel.close()
            }
        }

        Text {
            Layout.fillWidth: true
            Layout.topMargin: 6
            Layout.bottomMargin: 6
            visible: panel.rows.length === 0
            wrapMode: Text.Wrap; lineHeight: 1.25
            text: qsTr("No one is connected right now. Peers show up here as they connect.")
            font.family: Theme.font; font.pixelSize: 12; color: Theme.faint
        }

        ListView {
            id: list
            objectName: "peerList"
            visible: panel.rows.length > 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            implicitHeight: Math.min(contentHeight, 440)
            clip: true
            model: kept
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: list.contentHeight > list.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
            delegate: Item {
                id: row
                required property int index
                readonly property var r: panel.rows[index] || ({})
                width: list.width
                height: r.group ? 34 : 52

                // a video's heading (only when every video is listed)
                RowLayout {
                    visible: !!row.r.group
                    anchors { fill: parent; leftMargin: 2; rightMargin: 4; topMargin: row.index > 0 ? 8 : 0 }
                    spacing: 8
                    Text {
                        Layout.fillWidth: true
                        text: row.r.title || ""
                        font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.text
                        elide: Text.ElideRight
                    }
                    Text {
                        text: qsTr("%n peer(s)", "", row.r.count || 0)
                        font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
                    }
                }

                // a peer
                Rectangle {
                    visible: !row.r.group
                    anchors { fill: parent; topMargin: 2; bottomMargin: 2 }
                    radius: 10
                    color: peerHover.hovered ? Theme.card2 : Theme.card
                    border.color: Theme.line
                    HoverHandler { id: peerHover }
                    ToolTip.visible: peerHover.hovered && !row.r.group
                    ToolTip.delay: 600
                    ToolTip.text: qsTr("Got %1 · sent %2 since connecting").arg(Theme.bytes(row.r.got || 0)).arg(Theme.bytes(row.r.sent || 0))
                    RowLayout {
                        anchors { fill: parent; leftMargin: 10; rightMargin: 12 }
                        spacing: 10
                        Rectangle {
                            implicitWidth: 28; implicitHeight: 28; radius: 8
                            color: row.r.down > 0 || row.r.up > 0 ? Theme.accentSoft : Theme.tile
                            Icon {
                                anchors.centerIn: parent; size: 15
                                name: row.r.web ? "globe" : row.r.lan ? "screen" : "users"
                                color: row.r.down > 0 || row.r.up > 0 ? Theme.accent : Theme.dim
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                Text {
                                    Layout.maximumWidth: row.r.web ? 320 : 230
                                    text: row.r.address || ""
                                    font.family: Theme.mono; font.pixelSize: 12; color: Theme.text
                                    elide: Text.ElideMiddle
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: row.r.connecting ? qsTr("Connecting…") : (row.r.client || "")
                                    font.family: Theme.font; font.pixelSize: 11; color: Theme.dim
                                    elide: Text.ElideRight
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                text: row.r.group === false ? panel.howText(row.r) : ""
                                font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
                                elide: Text.ElideRight
                            }
                        }
                        // how much of the video the peer has
                        ColumnLayout {
                            Layout.preferredWidth: 64
                            Layout.minimumWidth: 64
                            Layout.maximumWidth: 64
                            spacing: 4
                            Text {
                                Layout.alignment: Qt.AlignRight
                                text: row.r.seed ? qsTr("Whole") : Math.floor((row.r.progress || 0) * 100) + "%"
                                font.family: Theme.font; font.pixelSize: 11; color: row.r.seed ? Theme.green : Theme.dim
                                font.features: { "tnum": 1 }
                            }
                            Rectangle {
                                Layout.preferredWidth: 64
                                height: 4; radius: 2; color: Theme.track
                                Rectangle {
                                    height: parent.height; radius: 2
                                    width: parent.width * (row.r.progress || 0)
                                    color: row.r.seed ? Theme.green : Theme.accent
                                }
                            }
                        }
                        // speed both ways
                        ColumnLayout {
                            Layout.preferredWidth: 86
                            spacing: 2
                            Text {
                                Layout.alignment: Qt.AlignRight
                                text: "↓ " + Theme.rate(row.r.down || 0)
                                font.family: Theme.mono; font.pixelSize: 11
                                color: row.r.down > 0 ? Theme.accent : Theme.faint
                            }
                            Text {
                                Layout.alignment: Qt.AlignRight
                                text: "↑ " + Theme.rate(row.r.up || 0)
                                font.family: Theme.mono; font.pixelSize: 11
                                color: row.r.up > 0 ? Theme.green : Theme.faint
                            }
                        }
                    }
                }
            }
        }
    }
}
