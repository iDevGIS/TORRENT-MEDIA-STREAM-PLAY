import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// The Peers page's list: every peer and web seed, under a heading per video (when every video is listed). Each row:
// address and program, how we are connected and where we heard of it, how much of the video the peer has, the speed
// both ways and what went each way since connecting. The search on the bar filters it; a click shows the peer on
// the map.
Item {
    id: lst
    property var page: null
    property var rows: []                // groups flattened: a heading per video, then its peers

    function refresh() {
        const out = []
        for (const x of (page ? page.groups : [])) {
            const mine = x.rows.filter((r) => page.matches(r, x.title))
            if (!mine.length) continue
            if (!page.lessonId)
                out.push({ k: "g:" + x.id, group: true, title: x.title, count: mine.length })
            for (const r of mine)
                out.push(Object.assign({ k: x.id + "|" + r.address, group: false }, r))
        }
        rows = out
        kept.sync(out, "k")
    }
    Connections {
        target: lst.page
        function onGroupsChanged() { lst.refresh() }
        function onQueryChanged() { lst.refresh() }
    }
    Component.onCompleted: refresh()
    KeptModel { id: kept }

    Text {
        anchors.centerIn: parent
        visible: lst.rows.length === 0 && lst.page && lst.page.peerCount > 0
        text: qsTr("No peer matches “%1”.").arg(lst.page ? lst.page.query : "")
        font.family: Theme.font; font.pixelSize: 13; color: Theme.faint
    }

    // the column heads
    RowLayout {
        id: head
        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 34; rightMargin: 38; topMargin: 14 }
        height: 18
        spacing: 14
        visible: lst.rows.length > 0
        Text { Layout.fillWidth: true; text: qsTr("Peer"); font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.faint; leftPadding: 38 }
        Text { Layout.preferredWidth: 96; text: qsTr("Has"); font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.faint; horizontalAlignment: Text.AlignRight }
        Text { Layout.preferredWidth: 96; text: qsTr("Speed"); font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.faint; horizontalAlignment: Text.AlignRight }
        Text { Layout.preferredWidth: 112; text: qsTr("Since connecting"); font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.faint; horizontalAlignment: Text.AlignRight }
    }

    ListView {
        id: list
        objectName: "peerList"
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
            height: r.group ? 40 : 58

            // a video's heading (only when every video is listed)
            RowLayout {
                visible: !!row.r.group
                anchors { fill: parent; leftMargin: 4; rightMargin: 6; topMargin: row.index > 0 ? 12 : 2 }
                spacing: 8
                Text {
                    Layout.fillWidth: true
                    text: row.r.title || ""
                    font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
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
                radius: 12
                color: peerHover.hovered ? Theme.card2 : Theme.card
                border.color: peerHover.hovered ? Qt.alpha(Theme.accent, 0.45) : Theme.line
                HoverHandler { id: peerHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: lst.page.showInGraph(lst.page.peerKey(row.r)) }
                ToolTip.visible: peerHover.hovered && !row.r.group
                ToolTip.delay: 700
                ToolTip.text: qsTr("Show on the map")
                RowLayout {
                    anchors { fill: parent; leftMargin: 12; rightMargin: 16 }
                    spacing: 14
                    Rectangle {
                        implicitWidth: 30; implicitHeight: 30; radius: 9
                        color: row.r.down > 0 || row.r.up > 0 ? Theme.accentSoft : Theme.tile
                        Icon {
                            anchors.centerIn: parent; size: 15
                            name: row.r.web ? "globe" : row.r.lan ? "screen" : "users"
                            color: row.r.down > 0 || row.r.up > 0 ? Theme.accent : Theme.dim
                        }
                        // the program, in its colour on the map
                        Rectangle {
                            visible: row.r.group === false && !row.r.web
                            anchors { right: parent.right; bottom: parent.bottom; margins: -4 }
                            width: 16; height: 16; radius: 5
                            color: Theme.card
                            ClientBadge {
                                anchors.centerIn: parent
                                size: 13
                                family: row.r.group === false ? lst.page.family(row.r) : "other"
                                tint: lst.page.familyColor(family)
                            }
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10
                            Flag {
                                code: row.r.group === false ? row.r.country || "" : ""
                                ToolTip.visible: flagHover.hovered && ok
                                ToolTip.text: lst.page.countryName(code)
                                ToolTip.delay: 300
                                HoverHandler { id: flagHover }
                            }
                            Text {
                                Layout.maximumWidth: row.r.web ? 520 : 300
                                text: row.r.address || ""
                                font.family: Theme.mono; font.pixelSize: 12; color: Theme.text
                                elide: Text.ElideMiddle
                            }
                            Text {
                                Layout.fillWidth: true
                                text: row.r.client || ""
                                font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                                elide: Text.ElideRight
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            text: row.r.group !== false ? "" : (row.r.country ? lst.page.countryName(row.r.country) + " · " : "") + lst.page.howText(row.r)
                            font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
                            elide: Text.ElideRight
                        }
                    }
                    // how much of the video the peer has
                    ColumnLayout {
                        Layout.preferredWidth: 96
                        Layout.minimumWidth: 96
                        Layout.maximumWidth: 96
                        spacing: 5
                        Text {
                            Layout.alignment: Qt.AlignRight
                            text: row.r.seed ? qsTr("Whole") : Math.floor((row.r.progress || 0) * 100) + "%"
                            font.family: Theme.font; font.pixelSize: 11; color: row.r.seed ? Theme.green : Theme.dim
                            font.features: { "tnum": 1 }
                        }
                        Rectangle {
                            Layout.preferredWidth: 96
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
                        Layout.preferredWidth: 96
                        Layout.minimumWidth: 96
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
                    // what went each way since connecting
                    ColumnLayout {
                        Layout.preferredWidth: 112
                        Layout.minimumWidth: 112
                        spacing: 2
                        Text {
                            Layout.alignment: Qt.AlignRight
                            text: qsTr("got %1").arg(Theme.bytes(row.r.got || 0))
                            font.family: Theme.font; font.pixelSize: 11; color: Theme.dim
                        }
                        Text {
                            Layout.alignment: Qt.AlignRight
                            text: qsTr("sent %1").arg(Theme.bytes(row.r.sent || 0))
                            font.family: Theme.font; font.pixelSize: 11; color: Theme.dim
                        }
                    }
                }
            }
        }
    }
}
