import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// Peers, as a page of its own (like the player: the whole window, Back or Esc returns): everyone we are connected
// to, for every video that has peers or for one video (lessonId). Three views of the same data: a graph of who is
// linked to what (PeerGraph: you in the middle, your videos around you, each peer linked to the videos it shares with
// you, the traffic flowing along the links), a world map of where they are (WorldMap: a line from you to each peer's
// country) and a list (PeerList); a fourth lists the trackers that find them (TrackerList). Opened from the sidebar's
// Online card and from the details dialog's Peers tile (Main.openPeers). Only what libtorrent already knows, and each
// address's country from a table in the app: nothing is looked up online.
Rectangle {
    id: page
    color: Theme.bg
    property var appWindow: null
    property string lessonId: ""          // "" = every video with peers
    property var groups: []               // backend.peers(lessonId), refreshed every second
    property var trackerGroups: []        // backend.trackers(lessonId): on the Trackers view, and while nobody is here
    property string view: appWindow ? appWindow.peerView : "graph"   // graph | world | list | trackers (kept for the session)
    property string query: search.text.trim().toLowerCase()
    property var countryNames: JSON.parse(backend.countryNames())   // { code: name } in the app's language
    Connections {
        target: backend
        function onLangChanged() { page.countryNames = JSON.parse(backend.countryNames()) }
    }
    function countryName(code) { return code ? countryNames[code] || code : "" }
    readonly property int peerCount: groups.reduce((n, g) => n + g.rows.length, 0)
    readonly property int sendingCount: groups.reduce((n, g) => n + g.sending, 0)
    readonly property int receivingCount: groups.reduce((n, g) => n + g.receiving, 0)
    readonly property real downTotal: groups.reduce((n, g) => n + g.rows.reduce((m, r) => m + r.down, 0), 0)
    readonly property real upTotal: groups.reduce((n, g) => n + g.rows.reduce((m, r) => m + r.up, 0), 0)
    // the one video the page shows (its status), and the limit the button names: its own, else all videos'
    readonly property var lesson: lessonId ? (backend.lessons.find((l) => l.id === lessonId) || null) : null
    readonly property int limitNow: (lesson && lesson.peer_limit) || backend.totals.peerLimit || 0
    readonly property string filterTitle: lessonId && groups.length ? groups[0].title : ""
    readonly property int trackerCount: trackerGroups.reduce((n, g) => n + g.rows.length, 0)
    readonly property int trackersWorking: trackerGroups.reduce((n, g) => n + g.rows.filter((r) => r.state === "working").length, 0)
    readonly property int trackersFailing: trackerGroups.reduce((n, g) => n + g.rows.filter((r) => r.state === "error").length, 0)
    readonly property bool privateOnly: trackerGroups.length > 0 && trackerGroups.every((g) => g.private)
    signal back()

    function refresh() {
        groups = backend.peers(lessonId)
        if (view === "trackers" || peerCount === 0) trackerGroups = backend.trackers(lessonId)
    }
    onLessonIdChanged: refresh()
    function openLimit() { (lessonId !== "" ? videoPeerLimit : allPeerLimit).popup(limitBtn, 0, limitBtn.height + 6) }
    function setView(v) { view = v; if (appWindow) appWindow.peerView = v; refresh() }
    // a row of the list was clicked: the same peer on the map
    function showInGraph(key) { setView("graph"); graph.select(key, true) }

    // a peer is one node on the map whatever its port and however many videos it shares: its address without the port
    function host(address) {
        if (address.startsWith("[")) return address.slice(1, address.indexOf("]"))
        const i = address.lastIndexOf(":")
        return i > 0 && address.indexOf(":") === i ? address.slice(0, i) : address
    }
    function peerKey(r) { return r.web ? "w:" + r.address : "p:" + host(r.address) }

    // -- words shared by the map and the list ---------------------------------------------------------------------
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
    // the program a peer runs, in a few families (the map's colours and legend). Product names stay as they are.
    function family(r) {
        if (r.web) return "web"
        const c = r.client || ""
        const l = c.toLowerCase()
        // ours: the name in the handshake (before 1.12: "P2P Stream Play/"), or only our peer ID code ("BZ 1.11.0")
        if (l.startsWith("budtozai-p2p stream play") || l.startsWith("p2p stream play") || /^BZ \d/.test(c)) return "ours"
        if (l.startsWith("qbittorrent")) return "qbit"
        if (l.startsWith("µtorrent") || l.startsWith("utorrent") || l.startsWith("bittorrent")) return "utorrent"
        if (l.startsWith("transmission")) return "transmission"
        if (c.startsWith("libTorrent") || l.startsWith("rtorrent")) return "rtorrent"
        if (l.startsWith("deluge")) return "deluge"
        if (l.startsWith("biglybt") || l.startsWith("vuze") || l.startsWith("azureus")) return "biglybt"
        return "other"
    }
    readonly property var families: ["ours", "qbit", "utorrent", "transmission", "rtorrent", "deluge", "biglybt", "web", "other"]
    function familyName(f) {
        switch (f) {
        case "ours": return "BudToZai-P2P Stream Play"
        case "qbit": return "qBittorrent"
        case "utorrent": return "µTorrent / BitTorrent"
        case "transmission": return "Transmission"
        case "rtorrent": return "rTorrent"
        case "deluge": return "Deluge"
        case "biglybt": return "BiglyBT / Vuze"
        case "web": return qsTr("Web seed")
        }
        return qsTr("Other programs")
    }
    // neon on the map's dark sky (the map is dark in both themes, like the player)
    function familyColor(f) {
        switch (f) {
        case "ours": return "#FF5FA2"
        case "qbit": return "#4FC3F7"
        case "utorrent": return "#FFC145"
        case "transmission": return "#FF6B6B"
        case "rtorrent": return "#5FE3A1"
        case "deluge": return "#7A9BFF"
        case "biglybt": return "#C08BFF"
        case "web": return "#3EF0DC"
        }
        return "#C9CED8"
    }
    function matches(r, title) {
        if (!query) return true
        return (r.address || "").toLowerCase().indexOf(query) >= 0 || (r.client || "").toLowerCase().indexOf(query) >= 0
            || familyName(family(r)).toLowerCase().indexOf(query) >= 0 || (title || "").toLowerCase().indexOf(query) >= 0
            || (r.country ? countryName(r.country).toLowerCase().indexOf(query) >= 0 || r.country.toLowerCase() === query : false)
    }

    Component.onCompleted: refresh()
    Timer { interval: 1000; repeat: true; running: page.visible; onTriggered: page.refresh() }

    function leave() {
        if (appWindow && appWindow.isFull) appWindow.showNormal()
        back()
    }
    function toggleFull() {
        if (!appWindow) return
        if (appWindow.isFull) appWindow.showNormal(); else appWindow.showFull()
    }
    Shortcut {
        sequence: "Esc"
        onActivated: if (search.activeFocus && search.text) search.text = ""
                     else if (page.view === "world" && world.selectedCode) world.select("")
                     else if (page.view === "graph" && graph.selectedKey) graph.select("")
                     else page.leave()
    }
    Shortcut { sequence: "F"; enabled: !search.activeFocus; onActivated: page.toggleFull() }
    Shortcut { sequence: "G"; enabled: !search.activeFocus; onActivated: page.setView(page.view === "graph" ? "list" : "graph") }
    Shortcut { sequence: "T"; enabled: !search.activeFocus; onActivated: page.setView("trackers") }
    Shortcut { sequence: "W"; enabled: !search.activeFocus; onActivated: page.setView("world") }
    Shortcut { sequence: "Ctrl+F"; onActivated: search.forceActiveFocus() }

    // -- the bar -----------------------------------------------------------------------------------------------------
    Rectangle {
        id: bar
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 64
        color: Theme.bar
        z: 2
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Theme.line }
        RowLayout {
            anchors { fill: parent; leftMargin: 16; rightMargin: 16 }
            spacing: 12
            // back: the same pill as the player's
            Button {
                id: backBtn
                objectName: "peersBack"
                implicitHeight: 36
                leftPadding: 5; rightPadding: 15; topPadding: 0; bottomPadding: 0
                hoverEnabled: true
                focusPolicy: Qt.StrongFocus
                text: qsTr("Back")
                Accessible.name: text
                onClicked: page.leave()
                contentItem: Row {
                    spacing: 9
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 26; height: 26; radius: 13
                        color: backBtn.hovered ? Theme.accent : Qt.alpha(Theme.accent, 0.16)
                        Behavior on color { ColorAnimation { duration: 140 } }
                        Icon {
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: backBtn.hovered ? -2 : 0
                            Behavior on anchors.horizontalCenterOffset { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                            name: "back"; size: 15; stroke: 2.2
                            color: backBtn.hovered ? "white" : Theme.accent
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: backBtn.text
                        font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold
                        color: Theme.text
                    }
                }
                background: Rectangle {
                    radius: height / 2
                    color: backBtn.down ? Qt.tint(Theme.card, Qt.alpha(Theme.accent, 0.12))
                         : backBtn.hovered ? Qt.tint(Theme.card, Theme.hover) : Theme.card
                    border.width: 1
                    border.color: backBtn.hovered || backBtn.visualFocus ? Qt.alpha(Theme.accent, 0.55) : Theme.line
                }
            }
            Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 26; color: Theme.line }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                RowLayout {
                    spacing: 10
                    Text {
                        text: qsTr("Peers")
                        font.family: Theme.font; font.pixelSize: 15; font.weight: Font.DemiBold; color: Theme.text
                    }
                    // one video only (from its details): a chip that goes back to every video
                    Rectangle {
                        visible: page.lessonId !== ""
                        implicitHeight: 22
                        implicitWidth: chipRow.implicitWidth + 16
                        Layout.maximumWidth: 360
                        radius: 11
                        color: chipHover.hovered ? Theme.accentSoft : Qt.alpha(Theme.accent, 0.12)
                        HoverHandler { id: chipHover; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: page.lessonId = "" }
                        Row {
                            id: chipRow
                            anchors.centerIn: parent
                            spacing: 6
                            Text {
                                width: Math.min(implicitWidth, 300)
                                anchors.verticalCenter: parent.verticalCenter
                                text: page.filterTitle
                                font.family: Theme.font; font.pixelSize: 11; font.weight: Font.Medium; color: Theme.accent
                                elide: Text.ElideRight
                            }
                            Icon { anchors.verticalCenter: parent.verticalCenter; name: "close"; size: 11; color: Theme.accent }
                        }
                    }
                }
                Text {
                    Layout.fillWidth: true
                    objectName: "peersSummary"
                    text: page.view === "trackers"
                          ? qsTr("%n tracker(s)", "", page.trackerCount) + "  ·  "
                            + qsTr("Working: %1").arg(page.trackersWorking) + "  ·  "
                            + qsTr("With errors: %1").arg(page.trackersFailing)
                          : qsTr("%n peer(s)", "", page.peerCount) + "  ·  "
                            + qsTr("Sending to you: %1").arg(page.sendingCount) + "  ·  "
                            + qsTr("Getting from you: %1").arg(page.receivingCount) + "  ·  "
                            + "↓ " + Theme.rate(page.downTotal) + "  ↑ " + Theme.rate(page.upTotal)
                    font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                    elide: Text.ElideRight
                }
            }
            // how many peers at once: this video's own number when the page shows one video, else all videos'
            AppButton {
                id: limitBtn
                objectName: "peerLimitButton"
                kind: "ghost"; compact: true; implicitHeight: 36
                iconName: "users"; iconSize: 16
                text: page.limitNow > 0 ? qsTr("Peer limit: %1").arg(page.limitNow) : qsTr("Peer limit")
                ink: page.limitNow > 0 ? Theme.accent : Theme.text
                Accessible.name: qsTr("Limit the number of peers")
                onClicked: page.openLimit()
            }
            // search: dims everything else on the map, filters the list
            TextField {
                id: search
                objectName: "peerSearch"
                Layout.preferredWidth: 240
                implicitHeight: 36
                placeholderText: qsTr("Find an address, program or video"); placeholderTextColor: Theme.faint
                selectByMouse: true
                color: Theme.text
                font.family: Theme.font; font.pixelSize: 12
                leftPadding: 32; rightPadding: 10
                Accessible.name: qsTr("Find a peer")
                background: Rectangle {
                    radius: 10; color: Theme.card; border.color: search.activeFocus ? Theme.accent : Theme.line
                    Icon { anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter } name: "search"; size: 14; color: Theme.faint }
                }
                onAccepted: graph.selectFirstMatch()
            }
            // Graph | World | List | Trackers
            Rectangle {
                implicitWidth: seg.implicitWidth + 6
                implicitHeight: 36
                radius: 10
                color: Theme.card
                border.color: Theme.line
                Row {
                    id: seg
                    anchors.centerIn: parent
                    spacing: 2
                    Repeater {
                        model: [{ v: "graph", icon: "graph", label: qsTr("Graph"), key: "G" }, { v: "world", icon: "globe", label: qsTr("World"), key: "W" },
                                { v: "list", icon: "list", label: qsTr("List"), key: "G" }, { v: "trackers", icon: "tracker", label: qsTr("Trackers"), key: "T" }]
                        Rectangle {
                            id: segBtn
                            required property var modelData
                            readonly property bool on: page.view === modelData.v
                            objectName: "peerView_" + modelData.v
                            width: segRow.implicitWidth + 20; height: 30; radius: 8
                            color: on ? Theme.accentSoft : segHover.hovered ? Theme.hover : "transparent"
                            HoverHandler { id: segHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: page.setView(segBtn.modelData.v) }
                            Row {
                                id: segRow
                                anchors.centerIn: parent
                                spacing: 6
                                Icon { anchors.verticalCenter: parent.verticalCenter; name: segBtn.modelData.icon; size: 14; color: segBtn.on ? Theme.accent : Theme.dim }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: segBtn.modelData.label
                                    font.family: Theme.font; font.pixelSize: 12; font.weight: Font.Medium
                                    color: segBtn.on ? Theme.accent : Theme.dim
                                }
                            }
                        }
                    }
                }
            }
            AppButton {
                kind: "ghost"; compact: true; implicitWidth: 36; implicitHeight: 36
                iconName: page.appWindow && page.appWindow.isFull ? "exitFull" : "full"; iconSize: 16
                Accessible.name: page.appWindow && page.appWindow.isFull ? qsTr("Exit full screen") : qsTr("Full screen")
                onClicked: page.toggleFull()
            }
        }
    }

    PeerLimitMenu { id: allPeerLimit; objectName: "allPeerLimit" }
    PeerLimitMenu { id: videoPeerLimit; objectName: "videoPeerLimit"; video: true; lesson: page.lesson }

    // -- the views ---------------------------------------------------------------------------------------------------
    PeerGraph {
        id: graph
        objectName: "peerGraph"
        anchors { left: parent.left; right: parent.right; top: bar.bottom; bottom: parent.bottom }
        visible: page.view === "graph"
        page: page
        cfg: page.appWindow ? page.appWindow.peerGraphCfg : null
    }
    WorldMap {
        id: world
        objectName: "peerWorld"
        anchors { left: parent.left; right: parent.right; top: bar.bottom; bottom: parent.bottom }
        visible: page.view === "world"
        page: page
    }
    PeerList {
        id: list
        objectName: "peerListView"
        anchors { left: parent.left; right: parent.right; top: bar.bottom; bottom: parent.bottom }
        visible: page.view === "list"
        page: page
    }
    TrackerList {
        id: trackerList
        objectName: "trackerListView"
        anchors { left: parent.left; right: parent.right; top: bar.bottom; bottom: parent.bottom }
        visible: page.view === "trackers"
        page: page
    }

    // nobody yet: on the map the words sit under you (the map sends rings out from you, looking), in the list in
    // the middle; what we are looking through, and the way to the trackers
    Column {
        id: lonely
        objectName: "peersEmpty"
        readonly property bool onMap: page.view === "graph" || page.view === "world"
        readonly property var mapView: page.view === "world" ? world : graph
        visible: page.peerCount === 0 && page.view !== "trackers"
        width: Math.min(page.width - 80, 520)
        x: onMap ? Math.max(20, Math.min(page.width - width - 20, mapView.youX - width / 2)) : (page.width - width) / 2
        y: onMap ? Math.min(mapView.y + mapView.youY + 52, page.height - height - 70) : list.y + (list.height - height) / 2
        spacing: 6
        Icon { visible: !lonely.onMap; anchors.horizontalCenter: parent.horizontalCenter; name: "users"; size: 34; color: Theme.faint }
        Item { visible: !lonely.onMap; width: 1; height: 4 }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: qsTr("No one is connected yet")
            font.family: Theme.font; font.pixelSize: 15; font.weight: Font.DemiBold
            color: lonely.onMap ? "#E4E7EF" : Theme.text
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: page.trackerCount === 0 ? qsTr("Looking for peers through DHT and peer exchange.")
                  : page.privateOnly ? qsTr("Looking for peers through %n tracker(s).", "", page.trackerCount)
                  : qsTr("Looking for peers through %n tracker(s), DHT and peer exchange.", "", page.trackerCount)
            font.family: Theme.font; font.pixelSize: 12; color: lonely.onMap ? "#AEB5C3" : Theme.dim
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: qsTr("Peers show up here as they connect.")
            font.family: Theme.font; font.pixelSize: 12; color: lonely.onMap ? "#7C8494" : Theme.faint
        }
        Item { width: 1; height: 6; visible: trackersBtn.visible }
        // to the trackers: are they answering?
        Rectangle {
            id: trackersBtn
            objectName: "peersSeeTrackers"
            visible: page.trackerCount > 0
            anchors.horizontalCenter: parent.horizontalCenter
            implicitWidth: tbRow.implicitWidth + 26; implicitHeight: 32; radius: 16
            color: tbHover.hovered ? (lonely.onMap ? Qt.rgba(1, 1, 1, 0.1) : Theme.accentSoft) : (lonely.onMap ? Qt.rgba(1, 1, 1, 0.05) : Theme.card)
            border.color: lonely.onMap ? Qt.rgba(1, 1, 1, 0.14) : Theme.line
            HoverHandler { id: tbHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: page.setView("trackers") }
            Accessible.role: Accessible.Button
            Accessible.name: tbText.text
            Row {
                id: tbRow
                anchors.centerIn: parent
                spacing: 7
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "tracker"; size: 14; color: lonely.onMap ? "#AAB0FF" : Theme.accent }
                Text {
                    id: tbText
                    anchors.verticalCenter: parent.verticalCenter
                    text: page.trackersWorking > 0 ? qsTr("Trackers: %1 of %2 answering").arg(page.trackersWorking).arg(page.trackerCount)
                                                   : qsTr("See the trackers")
                    font.family: Theme.font; font.pixelSize: 12; font.weight: Font.Medium
                    color: lonely.onMap ? "#D5DAE3" : Theme.text
                }
            }
        }
    }
}
