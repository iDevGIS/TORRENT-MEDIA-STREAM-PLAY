import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects

Item {
    id: page
    property string filter: "all"      // the sidebar's choice (Sidebar.qml, in Main.qml)

    function errorText(code) {
        switch (code) {
        case "empty": return qsTr("Paste a magnet link first.")
        case "not_magnet": return qsTr("This isn’t a magnet link — it must start with magnet:?")
        case "bad_magnet": return qsTr("This magnet link is broken. Check that it was copied in full.")
        case "not_found": return qsTr("That .torrent file can’t be found.")
        case "bad_torrent": return qsTr("That file isn’t a valid .torrent.")
        case "not_media": return qsTr("That file isn’t a video or music this app can play.")
        case "file_gone": return qsTr("The file isn’t there now. It was moved, or its drive is off.")
        case "folder_gone": return qsTr("That folder can’t be opened.")
        }
        return code
    }

    function stateText(l) {
        switch (l.state) {
        case "metadata": return qsTr("Getting video info…")
        case "checking": return qsTr("Checking files…")
        case "downloading": return qsTr("Downloading %1%").arg(Math.floor(l.progress * 100))
        case "seeding":
            if (page.uploadOff) return l.watched ? qsTr("Watched · Not sharing") : qsTr("Ready · Not sharing")
            return l.watched ? qsTr("Watched · Sharing") : qsTr("Ready · Sharing with peers")
        case "local": return l.watched ? qsTr("Watched · On this PC") : qsTr("On this PC")
        case "away": return qsTr("Not there now · Its drive is off, or it was moved")
        case "paused": return l.progress >= 1 ? qsTr("Sharing paused") : qsTr("Download paused")
        case "error": return qsTr("Problem: %1").arg(l.error)
        case "full": return qsTr("Paused · Storage limit reached")
        case "moving": return qsTr("Moving to the new folder…")
        }
        return ""
    }
    function stateIcon(l) {
        return l.state === "local" ? (l.watched ? "done" : "folder")
             : l.state === "seeding" ? (l.watched || page.uploadOff ? "done" : "up")
             : l.state === "paused" ? "pause" : l.state === "error" || l.state === "full" || l.state === "away" ? "alert"
             : l.state === "moving" ? "folder" : "down"
    }
    function inFilter(l, f) {
        if (f === "downloading") return ["metadata", "checking", "downloading", "full", "moving"].indexOf(l.state) >= 0
        if (f === "sharing") return l.state === "seeding"
        if (f === "watched") return l.watched
        return true
    }
    function count(f) {
        return Lessons.all.filter((l) => inFilter(l, f)).length
    }
    function stateColor(l) {
        return l.state === "seeding" || l.state === "local" ? Theme.green : l.state === "error" ? Theme.err
             : l.state === "paused" || l.state === "full" || l.state === "away" ? Theme.amber : Theme.accent
    }
    function addedText(t) {
        return t > 0 ? new Date(t * 1000).toLocaleDateString(Qt.locale(backend.lang), Locale.ShortFormat) : "–"
    }

    // ---- views (settings libraryView / libraryGroups): the same videos as cards, small pictures, rows, a table
    // or a tree, in one run or under a heading for each kind
    readonly property bool low: height < 900      // a short window: a smaller Continue watching card
    readonly property string view: backend.libraryView
    readonly property bool grouped: backend.libraryGroups
    // the Details view's order: a click on a heading sorts by it, a second click turns it round, a third goes
    // back to the library's own order (opened last first). Kept for the session.
    property string sortKey: ""
    property bool sortDown: false
    function sortBy(key) {
        if (sortKey !== key) { sortKey = key; sortDown = key !== "name" && key !== "state" }
        else if (sortDown === (key !== "name" && key !== "state")) sortDown = !sortDown
        else sortKey = ""
    }
    function sortValue(l, key) {
        switch (key) {
        case "name": return String(l.title || l.name || "").toLowerCase()
        case "state": return String(l.state || "")
        case "files": return (l.episodes || 0) > 1 ? l.episodes : (l.files || 0)
        case "speed": return (l.down || 0) + (l.up || 0)
        case "shared": return l.uploaded || 0
        }
        return l[key] || 0
    }
    function kindOf(l) { return l.music ? "music" : (l.episodes || 0) > 1 ? "series" : "movies" }
    readonly property var shown: {
        const a = Lessons.all.filter(l => inFilter(l, filter))
        if (view !== "details" || !sortKey) return a
        const key = sortKey, dir = sortDown ? -1 : 1
        return a.map((l, i) => [sortValue(l, key), i, l])
                .sort((x, y) => (x[0] < y[0] ? -dir : x[0] > y[0] ? dir : x[1] - y[1])).map(x => x[2])
    }
    readonly property var kinds: [
        { key: "series", name: qsTr("Series"), icon: "telly", ink: Theme.faceColors[1] },
        { key: "movies", name: qsTr("Movies"), icon: "film", ink: Theme.faceColors[4] },
        { key: "music", name: qsTr("Music"), icon: "note", ink: Theme.faceColors[2] }
    ]
    // what is drawn: one section, or one for each kind that has videos. Delegates read their video from here
    // by index (models are plain counts), so the backend's update every second rebuilds nothing.
    readonly property var sections: {
        if (!grouped) return [{ key: "all", items: shown }]
        const out = []
        for (const k of kinds) {
            const items = shown.filter(l => kindOf(l) === k.key)
            if (items.length) out.push({ key: k.key, name: k.name, icon: k.icon, ink: k.ink, items: items })
        }
        return out
    }
    // the Tree view: the videos that are open (ids), kept while the app runs
    property var openIds: ({})
    function toggleOpen(id) {
        const o = Object.assign({}, openIds)
        if (o[id]) delete o[id]; else o[id] = true
        openIds = o
    }
    // the Details view's columns: the narrower the page, the fewer of them
    readonly property var cols: {
        const w = mainCol.width
        return { state: w > 700 ? (w > 1100 ? 220 : 170) : 0, progress: w > 560 ? 120 : 0, size: 70,
                 files: w > 820 ? 86 : 0, peers: w > 1240 ? 48 : 0, speed: w > 980 ? 84 : 0,
                 shared: w > 1100 ? 70 : 0, added: w > 1340 ? 84 : 0 }
    }
    readonly property var hero: Lessons.all.find((l) => l.last_opened > 0) || null

    // Only the videos near the window's part of the page are built (Cell): a media folder can hold thousands, and a
    // card takes milliseconds to make. In steps of 200 px, so that scrolling doesn't ask every cell on every frame.
    // Told by a signal once the layout is done, not by a binding: a built cell's height moves the ones after it.
    readonly property real seenTop: Math.floor((flick.contentY - 400) / 200) * 200
    readonly property real seenBottom: Math.ceil((flick.contentY + flick.height + 400) / 200) * 200
    signal look()
    onSeenTopChanged: Qt.callLater(look)
    onSeenBottomChanged: Qt.callLater(look)
    onSectionsChanged: Qt.callLater(look)
    onViewChanged: Qt.callLater(look)
    component Cell: Item {
        id: cell
        property real from: 0            // where its view begins in the scrolled page
        property real guess: 60          // its height until it is built
        property bool uniform: true      // every cell as tall as the others; false = it remembers its own (an open tree row)
        property real seen: 0
        property Component body
        implicitHeight: made.item ? made.item.implicitHeight : !uniform && seen > 0 ? seen : guess
        height: implicitHeight
        onImplicitHeightChanged: if (made.item) seen = implicitHeight
        Loader {
            id: made
            width: cell.width
            active: false
            sourceComponent: cell.body
        }
        Connections {
            target: page
            function onLook() {
                const near = cell.from + cell.y < page.seenBottom && cell.from + cell.y + cell.height > page.seenTop
                if (made.active !== near) made.active = near
            }
        }
    }

    Rectangle { anchors.fill: parent; color: Theme.bg }

    // ---------------------------------------------------------------- main
    // Continue watching and the "Videos on this computer" line (its count, Groups, the views) stay where they are;
    // only the videos under them scroll (เฮีย 2026-12-13: the whole page used to scroll, heading and all)
    Item {
        id: frame
        anchors { top: parent.top; bottom: parent.bottom; left: parent.left; right: parent.right }

        ColumnLayout {
            id: mainCol
            x: 32
            y: 28
            width: frame.width - 64
            height: frame.height - 28
            spacing: 24

            // Continue watching / first-run hero
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: page.low ? 172 : 248
                radius: 20
                color: Theme.card
                border.color: Theme.line
                visible: page.hero !== null
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 28
                    Thumb {
                        Layout.preferredWidth: page.low ? 249 : 384
                        Layout.fillHeight: true
                        tone: 0
                        lesson: page.hero
                        big: true
                        onClicked: backend.play(page.hero.id)
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Text { text: qsTr("Continue watching"); font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.accent }
                        Text {
                            Layout.fillWidth: true
                            text: page.hero ? (page.hero.title || page.hero.name) : ""
                            font.family: Theme.font; font.pixelSize: 24; font.weight: Font.Bold; color: Theme.text
                            elide: Text.ElideRight; maximumLineCount: page.low ? 1 : 2; wrapMode: Text.Wrap
                        }
                        StatusChip { lesson: page.hero; Layout.topMargin: 2 }
                        Text {
                            Layout.fillWidth: true
                            visible: page.hero !== null && page.hero.size > 0 && !page.low
                            text: !page.hero ? "" : [
                                qsTr("%1 of %2").arg(Theme.bytes(page.hero.done)).arg(Theme.bytes(page.hero.size)) + " (" + Math.floor(page.hero.progress * 100) + "%)",
                                page.hero.episodes > 1 ? qsTr("Episode %1 of %2").arg(page.hero.episodeNo).arg(page.hero.episodes)
                                                       : qsTr("%n file(s)", "", page.hero.files),
                                qsTr("%n peer(s)", "", page.hero.peers),
                                page.hero.uploaded > 0 ? qsTr("shared %1").arg(Theme.bytes(page.hero.uploaded)) : ""
                            ].filter(x => x).join("  ·  ")
                            font.family: Theme.font; font.pixelSize: 13; color: Theme.dim
                            font.features: { "tnum": 1 }
                            elide: Text.ElideRight
                        }
                        RowLayout {
                            Layout.topMargin: page.low ? 2 : 12
                            spacing: 10
                            AppButton { kind: "primary"; iconName: "play"; text: qsTr("Resume"); onClicked: backend.play(page.hero.id) }
                            AppButton {
                                kind: "soft"; iconName: "info"; text: qsTr("Details and files")
                                onClicked: details.show(page.hero.id)
                            }
                            AppButton {
                                kind: "soft"; iconName: "folder"; text: qsTr("Open folder")
                                onClicked: backend.openFolder(page.hero.id)
                            }
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 230
                radius: 20
                color: Theme.card
                border.color: Theme.line
                visible: Lessons.all.length === 0
                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 12
                    Image {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 64; Layout.preferredHeight: 64
                        source: "logo.svg"
                        sourceSize: Qt.size(128, 128)
                        smooth: true
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: qsTr("Open your first video")
                        font.family: Theme.font; font.pixelSize: 20; font.weight: Font.Bold; color: Theme.text
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.maximumWidth: 520
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        text: qsTr("Paste a magnet link or drop a .torrent file here. The video starts playing while it downloads, and you share it with others at the same time.")
                        font.family: Theme.font; font.pixelSize: 14; color: Theme.dim
                        lineHeight: 1.3
                    }
                }
            }

            // Lessons
            RowLayout {
                Layout.fillWidth: true
                visible: Lessons.all.length > 0
                Text {
                    text: qsTr("Videos on this computer")
                    font.family: Theme.font; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.text
                }
                Text {
                    text: page.shown.length
                    font.family: Theme.mono; font.pixelSize: 13; color: Theme.faint
                    Layout.leftMargin: 6
                }
                Item { Layout.fillWidth: true }
                // under a heading for each kind, or all in one run
                AbstractButton {
                    id: groupsBtn
                    objectName: "groupsToggle"
                    hoverEnabled: true
                    implicitHeight: 38
                    implicitWidth: groupsRow.implicitWidth + 26
                    Accessible.name: qsTr("Groups")
                    onClicked: backend.libraryGroups = !page.grouped
                    background: Rectangle {
                        radius: 12
                        color: page.grouped ? Theme.accentSoft : groupsBtn.hovered ? Theme.card2 : Theme.card
                        border.color: page.grouped ? Qt.alpha(Theme.accent, 0.45) : Theme.line
                    }
                    contentItem: Item {
                        Row {
                            id: groupsRow
                            anchors.centerIn: parent
                            spacing: 8
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "layers"; size: 17
                                color: page.grouped ? Theme.accent : Theme.dim
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: qsTr("Groups")
                                font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold
                                color: page.grouped ? Theme.link : Theme.dim
                            }
                            // a little switch, so the button reads as on or off
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 26; height: 14; radius: 7
                                color: page.grouped ? Theme.accent : Theme.track
                                Rectangle {
                                    width: 10; height: 10; radius: 5
                                    y: 2
                                    x: page.grouped ? 14 : 2
                                    Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                    color: page.grouped ? "white" : Theme.dim
                                }
                            }
                        }
                    }
                }
                ViewSwitch {
                    objectName: "viewSwitch"
                    view: page.view
                    onPicked: (v) => backend.libraryView = v
                }
            }

            Text {
                visible: Lessons.all.length > 0 && page.shown.length === 0
                text: qsTr("Nothing here yet.")
                font.family: Theme.font; font.pixelSize: 14; color: Theme.dim
            }

            Flickable {
                id: flick
                onContentHeightChanged: Qt.callLater(page.look)
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.topMargin: -6
                Layout.rightMargin: -24            // the scroll bar sits in the page's margin, clear of the cards
                contentWidth: width
                contentHeight: listCol.implicitHeight + 36
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}

                ColumnLayout {
                    id: listCol
                    y: 6
                    width: flick.width - 24
                    spacing: 24
                    Repeater {
                        model: page.sections.length
                        ColumnLayout {
                            id: sect
                            required property int index
                            readonly property var sec: page.sections[index] || ({ key: "", items: [] })
                            readonly property var items: sec.items || []
                            Layout.fillWidth: true
                            Layout.topMargin: page.grouped && index > 0 ? 8 : 0
                            spacing: 14

                            // the group's heading: its picture in its own colour, its name, how many, a line to the edge
                            RowLayout {
                                Layout.fillWidth: true
                                visible: page.grouped
                                spacing: 10
                                Rectangle {
                                    width: 30; height: 30; radius: 9
                                    color: Qt.alpha(sect.sec.ink || Theme.accent, Theme.dark ? 0.16 : 0.22)
                                    border.color: Qt.alpha(sect.sec.ink || Theme.accent, 0.35)
                                    Icon {
                                        anchors.centerIn: parent
                                        name: sect.sec.icon || ""; size: 16
                                        color: Theme.dark ? (sect.sec.ink || Theme.accent) : Qt.darker(sect.sec.ink || Theme.accent, 1.9)
                                    }
                                }
                                Text {
                                    text: sect.sec.name || ""
                                    font.family: Theme.font; font.pixelSize: 15; font.weight: Font.Bold; color: Theme.text
                                }
                                Rectangle {
                                    implicitWidth: nText.implicitWidth + 14; implicitHeight: 20; radius: 10
                                    color: Theme.tile
                                    Text {
                                        id: nText
                                        anchors.centerIn: parent
                                        text: sect.items.length
                                        font.family: Theme.mono; font.pixelSize: 11; color: Theme.dim
                                    }
                                }
                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 1
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0; color: Qt.alpha(sect.sec.ink || Theme.accent, 0.45) }
                                        GradientStop { position: 1; color: "transparent" }
                                    }
                                }
                            }

                            Loader {
                                id: viewLoader
                                readonly property real from: listCol.y + sect.y + y
                                Layout.fillWidth: true
                                sourceComponent: page.view === "tiles" ? tilesView : page.view === "list" ? listView
                                               : page.view === "details" ? detailsView : page.view === "tree" ? treeView : gridView
                            }

                            Component {
                                id: gridView
                                Flow {
                                    id: grid
                                    spacing: 16
                                    // cards between 200 and 260 px wide; a wide window gets more columns, not bigger cards
                                    readonly property int cols: Math.max(1, Math.floor((width + spacing) / (200 + spacing)))
                                    readonly property real cardW: Math.min(260, (width - spacing * (cols - 1)) / cols)
                                    Repeater {
                                        model: sect.items.length
                                        Cell {
                                            id: cell
                                            required property int index
                                            readonly property var info: sect.items[index] || null
                                            visible: info !== null
                                            width: grid.cardW
                                            from: viewLoader.from
                                            guess: grid.cardW * 0.5625 + 130
                                            body: LessonCard {
                                                onDetailsRequested: details.show(cell.info.id)
                                                lesson: cell.info || ({})
                                                tone: cell.index % 4
                                                statusText: cell.info ? page.stateText(cell.info) : ""
                                                statusIcon: cell.info ? page.stateIcon(cell.info) : ""
                                            }
                                        }
                                    }
                                }
                            }
                            Component {
                                id: tilesView
                                Flow {
                                    id: tiles
                                    spacing: 14
                                    readonly property int cols: Math.max(2, Math.floor((width + spacing) / (132 + spacing)))
                                    readonly property real tileW: Math.min(170, (width - spacing * (cols - 1)) / cols)
                                    Repeater {
                                        model: sect.items.length
                                        Cell {
                                            id: cell
                                            required property int index
                                            readonly property var info: sect.items[index] || null
                                            visible: info !== null
                                            width: tiles.tileW
                                            from: viewLoader.from
                                            guess: tiles.tileW * 0.5625 + 40
                                            body: LessonTile {
                                                lesson: cell.info || ({})
                                                tone: cell.index % 4
                                                stateColor: cell.info ? page.stateColor(cell.info) : Theme.accent
                                                onDetailsRequested: details.show(cell.info.id)
                                            }
                                        }
                                    }
                                }
                            }
                            Component {
                                id: listView
                                Rectangle {
                                    implicitHeight: rowsCol.implicitHeight
                                    radius: 16
                                    color: Theme.card
                                    border.color: Theme.line
                                    clip: true
                                    Column {
                                        id: rowsCol
                                        width: parent.width
                                        Repeater {
                                            model: sect.items.length
                                            Cell {
                                                id: cell
                                                required property int index
                                                readonly property var info: sect.items[index] || null
                                                visible: info !== null
                                                width: rowsCol.width
                                                from: viewLoader.from
                                                guess: 68
                                                body: LessonRow {
                                                    lesson: cell.info || ({})
                                                    tone: cell.index % 4
                                                    last: cell.index === sect.items.length - 1
                                                    statusText: cell.info ? page.stateText(cell.info) : ""
                                                    statusIcon: cell.info ? page.stateIcon(cell.info) : ""
                                                    stateColor: cell.info ? page.stateColor(cell.info) : Theme.accent
                                                    onDetailsRequested: details.show(cell.info.id)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            Component {
                                id: treeView
                                Rectangle {
                                    implicitHeight: treeCol.implicitHeight
                                    radius: 16
                                    color: Theme.card
                                    border.color: Theme.line
                                    clip: true
                                    Column {
                                        id: treeCol
                                        width: parent.width
                                        Repeater {
                                            model: sect.items.length
                                            Cell {
                                                id: cell
                                                required property int index
                                                readonly property var info: sect.items[index] || null
                                                visible: info !== null
                                                width: treeCol.width
                                                from: viewLoader.from
                                                guess: 52
                                                uniform: false
                                                body: LessonRow {
                                                    tree: true
                                                    open: cell.info !== null && page.openIds[cell.info.id] === true
                                                    onToggled2: page.toggleOpen(cell.info.id)
                                                    lesson: cell.info || ({})
                                                    tone: cell.index % 4
                                                    last: cell.index === sect.items.length - 1
                                                    statusText: cell.info ? page.stateText(cell.info) : ""
                                                    statusIcon: cell.info ? page.stateIcon(cell.info) : ""
                                                    stateColor: cell.info ? page.stateColor(cell.info) : Theme.accent
                                                    onDetailsRequested: details.show(cell.info.id)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            Component {
                                id: detailsView
                                Rectangle {
                                    implicitHeight: tableCol.implicitHeight
                                    radius: 16
                                    color: Theme.card
                                    border.color: Theme.line
                                    clip: true
                                    Column {
                                        id: tableCol
                                        width: parent.width
                                        // the headings: a click sorts by that column
                                        Rectangle {
                                            width: parent.width
                                            height: 36
                                            color: Theme.dark ? Qt.rgba(1, 1, 1, 0.03) : Qt.rgba(0, 0, 0, 0.025)
                                            RowLayout {
                                                anchors { fill: parent; leftMargin: 12; rightMargin: 8 }
                                                spacing: 14
                                                ColHead { Layout.fillWidth: true; key: "name"; text: qsTr("Name"); leftSide: true }
                                                ColHead { w: page.cols.state; key: "state"; text: qsTr("Status"); leftSide: true }
                                                ColHead { w: page.cols.progress; key: "progress"; text: qsTr("Progress"); leftSide: true }
                                                ColHead { w: page.cols.size; key: "size"; text: qsTr("Size") }
                                                ColHead { w: page.cols.files; key: "files"; text: qsTr("Files") }
                                                ColHead { w: page.cols.peers; key: "peers"; text: qsTr("Peers") }
                                                ColHead { w: page.cols.speed; key: "speed"; text: qsTr("Speed") }
                                                ColHead { w: page.cols.shared; key: "shared"; text: qsTr("Shared") }
                                                ColHead { w: page.cols.added; key: "added"; text: qsTr("Added") }
                                                Item { Layout.preferredWidth: 88 }
                                            }
                                            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.line }
                                        }
                                        Repeater {
                                            model: sect.items.length
                                            Cell {
                                                id: cell
                                                required property int index
                                                readonly property var info: sect.items[index] || null
                                                visible: info !== null
                                                width: tableCol.width
                                                from: viewLoader.from
                                                guess: 42
                                                body: LessonLine {
                                                    lesson: cell.info || ({})
                                                    cols: page.cols
                                                    last: cell.index === sect.items.length - 1
                                                    added: cell.info ? page.addedText(cell.info.added) : ""
                                                    statusText: cell.info ? page.stateText(cell.info) : ""
                                                    statusIcon: cell.info ? page.stateIcon(cell.info) : ""
                                                    stateColor: cell.info ? page.stateColor(cell.info) : Theme.accent
                                                    onDetailsRequested: details.show(cell.info.id)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // a heading of the Details view: its name, and an arrow while the table is sorted by it
    component ColHead: AbstractButton {
        id: ch
        property int w: -1
        property string key: ""
        property bool leftSide: false
        readonly property bool on: page.sortKey === key
        visible: w !== 0
        Layout.preferredWidth: w > 0 ? w : -1
        Layout.fillHeight: true
        hoverEnabled: true
        onClicked: page.sortBy(key)
        background: Item {}
        contentItem: Item {
            Row {
                anchors.verticalCenter: parent.verticalCenter
                x: ch.leftSide ? 0 : parent.width - width
                spacing: 4
                Text {
                    text: ch.text
                    font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold
                    font.capitalization: Font.AllUppercase; font.letterSpacing: 0.6
                    color: ch.on ? Theme.link : ch.hovered ? Theme.text : Theme.faint
                }
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: ch.on
                    name: "chevron"; size: 11; stroke: 2.4
                    rotation: page.sortDown ? 90 : -90
                    color: Theme.accent
                }
            }
        }
    }

    LessonDetails {
        id: details
        objectName: "details"
        stateText: page.stateText
        stateIcon: page.stateIcon
    }

    readonly property bool uploadOff: (backend.totals.upLimit || 0) < 0

    component StatusChip: Rectangle {
        id: chip
        property var lesson: null
        readonly property color ink: !lesson ? Theme.dim : good ? Theme.greenInk : lesson.state === "paused" || lesson.state === "away" ? Theme.amber : Theme.link
        implicitWidth: chipRow.implicitWidth + 20
        implicitHeight: 28
        radius: 14
        readonly property bool good: lesson && (lesson.state === "seeding" || lesson.state === "local")
        color: !lesson ? "transparent" : good ? Theme.greenSoft : lesson.state === "paused" || lesson.state === "away" ? Theme.amberSoft : Theme.accentSoft
        Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: 6
            Icon {
                name: chip.lesson ? page.stateIcon(chip.lesson) : ""
                size: 14
                color: chip.ink
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: lesson ? page.stateText(lesson) + (lesson.state === "downloading" ? " · " + qsTr("Watch now, no waiting") : "") : ""
                font.family: Theme.font; font.pixelSize: 12; font.weight: Font.Medium
                color: chip.ink
            }
        }
    }
}
