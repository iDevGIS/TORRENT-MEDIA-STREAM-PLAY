import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// The Peers page's trackers: every tracker of a video (of every video that has any), in the order libtorrent asks
// them. Each row: the address (a passkey in it hidden, Library.hide_secrets), whether it works and what it said,
// how many peers its last answer gave, what its last scrape counted and when it is asked next. Under a heading per
// video: how many connected peers came from a tracker, and "Private" when the video may use trackers only.
Item {
    id: lst
    property var page: null
    property var rows: []                // groups flattened: a heading per video, then its trackers

    function refresh() {
        const out = []
        for (const x of (page ? page.trackerGroups : [])) {
            const q = page.query
            const mine = x.rows.filter((r) => !q || r.address.toLowerCase().indexOf(q) >= 0 || x.title.toLowerCase().indexOf(q) >= 0)
            if (!mine.length && q) continue
            out.push({ k: "g:" + x.id, group: true, title: x.title, count: x.rows.length, found: x.fromTrackers,
                       priv: x.private, one: !!page.lessonId })
            for (const r of mine)
                out.push(Object.assign({ k: x.id + "|" + r.tier + "|" + r.address, group: false }, r))
        }
        rows = out
        kept.sync(out, "k")
    }
    Connections {
        target: lst.page
        function onTrackerGroupsChanged() { lst.refresh() }
        function onQueryChanged() { lst.refresh() }
    }
    Component.onCompleted: refresh()
    KeptModel { id: kept }

    readonly property int trackerCount: (page ? page.trackerGroups : []).reduce((n, g) => n + g.rows.length, 0)

    function stateColor(s) {
        return s === "working" ? Theme.green : s === "error" ? Theme.err : s === "announcing" ? Theme.accent : Theme.faint
    }
    function stateText(r) {
        if (r.state === "error")
            return r.error ? qsTr("Not working: %1").arg(r.error) : qsTr("Not working")
        if (r.state === "announcing") return qsTr("Asking…")
        if (r.state === "waiting") return qsTr("Not asked yet")
        if (r.peers >= 0 && r.ago >= 0)
            return qsTr("Working · gave %n peer(s)", "", r.peers) + " · " + lst.ago(r.ago)
        return qsTr("Working")
    }
    function ago(s) {
        if (s < 60) return qsTr("just now")
        if (s < 3600) return qsTr("%n min ago", "", Math.floor(s / 60))
        return qsTr("%n h ago", "", Math.floor(s / 3600))
    }
    function count(n) { return n >= 0 ? "" + n : "–" }

    // no tracker at all (a magnet with none, or no video has any)
    Column {
        anchors.centerIn: parent
        visible: lst.trackerCount === 0 && !(lst.page && lst.page.query)
        spacing: 10
        width: Math.min(parent.width - 80, 460)
        Icon { anchors.horizontalCenter: parent.horizontalCenter; name: "tracker"; size: 34; color: Theme.faint }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: lst.page && lst.page.lessonId ? qsTr("This video has no trackers.") : qsTr("None of your videos has a tracker.")
            font.family: Theme.font; font.pixelSize: 14; font.weight: Font.DemiBold; color: Theme.text
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: qsTr("Peers are found through DHT and peer exchange instead, and through the people you share the link with.")
            font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
        }
    }
    Text {
        anchors.centerIn: parent
        visible: lst.rows.length === 0 && lst.page && lst.page.query !== "" && lst.trackerCount > 0
        text: qsTr("No tracker matches “%1”.").arg(lst.page ? lst.page.query : "")
        font.family: Theme.font; font.pixelSize: 13; color: Theme.faint
    }

    // the column heads
    RowLayout {
        id: head
        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 34; rightMargin: 38; topMargin: 14 }
        height: 18
        spacing: 14
        visible: lst.rows.length > 0
        Text { Layout.fillWidth: true; text: qsTr("Tracker"); font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.faint; leftPadding: 38 }
        Text { Layout.preferredWidth: 150; text: qsTr("Seeds · Downloading"); font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.faint; horizontalAlignment: Text.AlignRight }
        Text { Layout.preferredWidth: 96; text: qsTr("Next ask"); font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.faint; horizontalAlignment: Text.AlignRight }
    }

    ListView {
        id: list
        objectName: "trackerList"
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; leftMargin: 20; rightMargin: 20; topMargin: 6 }
        clip: true
        model: kept
        spacing: 0
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: list.contentHeight > list.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
        footer: Item { height: 16 }
        delegate: Item {
            id: row
            required property int index
            readonly property var r: lst.rows[index] || ({})
            width: list.width - 12
            height: r.group ? (r.one ? 34 : 44) : 58

            // a video's heading: its title (when every video is listed), how many peers its trackers found
            RowLayout {
                visible: !!row.r.group
                anchors { fill: parent; leftMargin: 4; rightMargin: 6; topMargin: row.index > 0 ? 12 : 2 }
                spacing: 8
                Text {
                    Layout.fillWidth: !row.r.one
                    visible: !row.r.one
                    text: row.r.title || ""
                    font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
                    elide: Text.ElideRight
                }
                Rectangle {
                    visible: !!row.r.priv
                    implicitWidth: privText.implicitWidth + 14; implicitHeight: 20; radius: 10
                    color: Theme.amberSoft
                    Text { id: privText; anchors.centerIn: parent; text: qsTr("Private: trackers only"); font.family: Theme.font; font.pixelSize: 11; font.weight: Font.Medium; color: Theme.amber }
                }
                Text {
                    Layout.fillWidth: !!row.r.one
                    text: qsTr("%n tracker(s)", "", row.r.count || 0) + "  ·  "
                          + qsTr("Peers connected through a tracker: %1").arg(row.r.found || 0)
                    font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
                    elide: Text.ElideRight
                }
            }

            // a tracker
            Rectangle {
                visible: !row.r.group
                anchors { fill: parent; topMargin: 2; bottomMargin: 2 }
                radius: 12
                color: Theme.card
                border.color: Theme.line
                RowLayout {
                    anchors { fill: parent; leftMargin: 12; rightMargin: 16 }
                    spacing: 14
                    Rectangle {
                        implicitWidth: 30; implicitHeight: 30; radius: 9
                        color: row.r.state === "working" ? Theme.greenSoft : row.r.state === "error" ? Theme.errSoft : Theme.tile
                        Icon {
                            anchors.centerIn: parent; size: 15
                            name: "tracker"
                            color: lst.stateColor(row.r.state)
                            SequentialAnimation on opacity {
                                running: row.r.state === "announcing"; loops: Animation.Infinite
                                alwaysRunToEnd: true
                                NumberAnimation { to: 0.35; duration: 600 }
                                NumberAnimation { to: 1; duration: 600 }
                            }
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Text {
                                Layout.maximumWidth: Math.max(160, list.width - 520)   // room for the chips and columns
                                text: row.r.address || ""
                                font.family: Theme.mono; font.pixelSize: 12; color: Theme.text
                                elide: Text.ElideMiddle
                            }
                            // UDP / HTTP / HTTPS / WebSocket
                            Rectangle {
                                visible: !row.r.group
                                implicitWidth: kindText.implicitWidth + 10; implicitHeight: 17; radius: 5
                                color: Theme.tile
                                Text { id: kindText; anchors.centerIn: parent; text: row.r.kind || ""; font.family: Theme.font; font.pixelSize: 10; font.weight: Font.DemiBold; color: Theme.dim }
                            }
                            Text {
                                text: row.r.group === false ? qsTr("Tier %1").arg((row.r.tier || 0) + 1) : ""
                                font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
                            }
                            Item { Layout.fillWidth: true }
                        }
                        Text {
                            Layout.fillWidth: true
                            text: row.r.group === false ? lst.stateText(row.r) + (row.r.message ? "  ·  “" + row.r.message + "”" : "") : ""
                            font.family: Theme.font; font.pixelSize: 11
                            color: row.r.state === "error" ? Theme.err : row.r.state === "working" ? Theme.greenInk : Theme.faint
                            elide: Text.ElideRight
                            HoverHandler { id: msgHover }
                            ToolTip.visible: msgHover.hovered && truncated
                            ToolTip.delay: 500
                            ToolTip.text: text
                        }
                    }
                    // what the last scrape counted
                    ColumnLayout {
                        Layout.preferredWidth: 150
                        Layout.minimumWidth: 150
                        spacing: 2
                        Text {
                            Layout.alignment: Qt.AlignRight
                            text: lst.count(row.r.seeds) + "  ·  " + lst.count(row.r.leechers)
                            font.family: Theme.mono; font.pixelSize: 12; color: row.r.seeds > 0 ? Theme.text : Theme.dim
                        }
                        Text {
                            Layout.alignment: Qt.AlignRight
                            visible: row.r.done >= 0
                            text: qsTr("%1 finished").arg(row.r.done)
                            font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
                        }
                    }
                    // when it is asked next
                    Text {
                        Layout.preferredWidth: 96
                        Layout.minimumWidth: 96
                        horizontalAlignment: Text.AlignRight
                        text: row.r.updating ? qsTr("Now") : row.r.nextIn >= 0 ? qsTr("in %1").arg(Theme.time(row.r.nextIn)) : "–"
                        font.family: Theme.font; font.pixelSize: 11; color: Theme.dim
                        font.features: { "tnum": 1 }
                    }
                }
            }
        }
    }
}
