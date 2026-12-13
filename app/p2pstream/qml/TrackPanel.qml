import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Effects

// The Tracks panel of an album (a torrent of music): a sidebar on the right of the player, like Download &
// sharing. Each track shows its cover (from the file's tags, a cover.jpg in its folder, or a coloured tile), its
// title and artist (tags, else the file name), its download state and what the sound is (FLAC 24/96, MP3 320k,
// length, size). The ⌄ button opens a card with all of it, and Download / Stop downloading. The playing track has
// a moving equalizer on its cover. A search box appears for long albums. Data: backend.episodes() (Library.episodes).
// A series (video: true) uses the same panel for its episodes: a wide still of each one (frames.py; its number in a
// corner) or, until it has one, a numbered tile, with the watch progress; the show's picture at the top. Fullscreen still uses PlayerPage's Episodes popup.
Rectangle {
    id: panel
    property var tracks: []           // backend.episodes(): index, no, title, artist, cover, progress, size, codec...
    property string albumName: ""
    property bool playing: false
    // a series' episodes instead of an album's tracks: a numbered tile with the watch progress for a cover,
    // the show's picture (poster) at the top, and words about watching instead of listening
    property bool video: false
    property string poster: ""
    signal pick(int index)
    signal want(int index, bool wanted)
    signal list(int index, string title)      // Add to playlist: this track or episode alone
    signal close()

    color: Theme.side

    readonly property var current: tracks.find((t) => t.current) || ({})
    // the list is fetched again every second: follow the playing track by its file index, not by the row object,
    // or every refresh scrolls the list back to it
    readonly property int currentFile: current.index !== undefined ? current.index : -1
    readonly property string albumCover: current.cover || (tracks.find((t) => t.cover) || {}).cover || ""
    readonly property int playedCount: tracks.filter((t) => t.watched).length
    readonly property int doneCount: tracks.filter((t) => t.progress >= 1).length
    readonly property real totalBytes: tracks.reduce((a, t) => a + (t.size || 0), 0)
    readonly property real doneBytes: tracks.reduce((a, t) => a + (t.size || 0) * Math.min(1, t.progress || 0), 0)
    property int openFile: -1         // the track whose details card is open
    property string query: ""
    readonly property var shown: {
        const q = query.trim().toLowerCase()
        return !q ? tracks : tracks.filter((t) => (t.title + " " + t.artist + " " + t.name).toLowerCase().indexOf(q) >= 0)
    }
    onShownChanged: rows.sync(shown, "index")
    KeptModel { id: rows }

    function showCurrent() {
        const k = shown.findIndex((t) => t.current)
        if (k >= 0) list.positionViewAtIndex(k, ListView.Contain)
    }
    onVisibleChanged: if (visible) Qt.callLater(showCurrent)
    onCurrentFileChanged: if (visible) Qt.callLater(showCurrent)

    // ---- how a track is described
    function stateOf(t) {
        const p = t.progress || 0
        if (p >= 1) return "done"
        if (t.wanted) return p > 0 ? "loading" : "queued"
        return p > 0 ? "partial" : "off"
    }
    function stateText(t) {
        const p = Math.floor((t.progress || 0) * 100)
        switch (stateOf(t)) {
        case "done": return qsTr("Downloaded")
        case "loading": return qsTr("Downloading %1%").arg(p)
        case "queued": return qsTr("Queued")
        case "partial": return qsTr("Stopped at %1%").arg(p)
        }
        return qsTr("Not downloaded")
    }
    function stateColor(t) {
        const s = stateOf(t)
        return s === "done" ? Theme.green : s === "loading" ? Theme.amber : s === "queued" ? Theme.accent : Theme.faint
    }
    function khz(rate) { return rate % 1000 ? (rate / 1000).toFixed(1) : String(rate / 1000) }
    // short: "FLAC 24/96", "MP3 320k", "M4A"
    function quality(t) {
        if (!t.codec) return ""
        if (t.bits && t.rate) return t.codec + " " + t.bits + "/" + khz(t.rate)
        if (t.codec === "MP3" && t.bitrate) return "MP3 " + t.bitrate + "k"
        return t.codec
    }
    function channelsText(n) {
        return n === 1 ? qsTr("Mono") : n === 2 ? qsTr("Stereo") : n === 6 ? "5.1" : n === 8 ? "7.1" : n ? qsTr("%1 channels").arg(n) : ""
    }
    function length(sec) {
        if (!(sec > 0)) return ""
        const s = Math.round(sec), h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60, r = s % 60
        return (h ? h + ":" + String(m).padStart(2, "0") : m) + ":" + String(r).padStart(2, "0")
    }
    // the line under the artist: "FLAC 24/96 · 4:00 · 32.1 MB"
    function metaLine(t) { return [quality(t), length(t.length), Theme.bytes(t.size || 0)].filter((x) => x).join("  ·  ") }

    // the palette of the music visualizer: a tile without a cover takes a colour from it
    readonly property var ramp: ["#8B5CFF", "#5B8CFF", "#22D3EE", "#3DDC84"]

    Rectangle { anchors { top: parent.top; bottom: parent.bottom; left: parent.left } width: 1; color: Theme.line }

    ColumnLayout {
        anchors.fill: parent
        anchors.topMargin: 18
        spacing: 0

        // ---- the album
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 18; Layout.rightMargin: 12
            spacing: 14
            Cover {
                source: panel.video ? panel.poster : panel.albumCover
                icon: panel.video ? "episodes" : "audio"
                seed: 0
                Layout.preferredWidth: 72; Layout.preferredHeight: 72
                radius: 12
                big: true
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Text {
                    text: (panel.video ? qsTr("Episodes") : qsTr("Tracks")).toUpperCase()
                    font.family: Theme.font; font.pixelSize: 10; font.weight: Font.Bold; font.letterSpacing: 1.6
                    color: Theme.accent
                }
                Text {
                    Layout.fillWidth: true
                    text: panel.albumName
                    wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                    font.family: Theme.font; font.pixelSize: 15; font.weight: Font.Bold; color: Theme.text
                }
                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: panel.video ? qsTr("%n episode(s)", "", panel.tracks.length) + "  ·  " + qsTr("%1 of %2 watched").arg(panel.playedCount).arg(panel.tracks.length)
                                     : qsTr("%n track(s)", "", panel.tracks.length) + "  ·  " + qsTr("%1 of %2 played").arg(panel.playedCount).arg(panel.tracks.length)
                    font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                }
            }
            AppButton {
                Layout.alignment: Qt.AlignTop
                kind: "ghost"; compact: true; iconName: "close"; implicitWidth: 32
                Accessible.name: qsTr("Close")
                onClicked: panel.close()
            }
        }

        // ---- how much of the album is here
        ColumnLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 18; Layout.rightMargin: 18; Layout.topMargin: 14
            spacing: 6
            readonly property bool all: panel.tracks.length > 0 && panel.doneCount === panel.tracks.length
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Icon { name: parent.parent.all ? "done" : "down"; size: 14; stroke: 2; color: parent.parent.all ? Theme.green : Theme.amber }
                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: qsTr("%1 of %2 downloaded").arg(panel.doneCount).arg(panel.tracks.length)
                    font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold
                    color: parent.parent.all ? Theme.greenInk : Theme.text
                }
                Text {
                    text: panel.doneBytes >= panel.totalBytes ? Theme.bytes(panel.totalBytes)
                                                              : Theme.bytes(panel.doneBytes) + " / " + Theme.bytes(panel.totalBytes)
                    font.family: Theme.mono; font.pixelSize: 11; color: Theme.faint
                }
            }
            Rectangle {
                Layout.fillWidth: true
                height: 4; radius: 2; color: Theme.track
                Rectangle {
                    height: parent.height; radius: 2
                    width: parent.width * (panel.totalBytes > 0 ? Math.min(1, panel.doneBytes / panel.totalBytes) : 0)
                    color: parent.parent.all ? Theme.green : Theme.amber
                    Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                }
            }
        }

        // ---- search (long albums)
        Rectangle {
            visible: panel.tracks.length > 8
            Layout.fillWidth: true
            Layout.leftMargin: 14; Layout.rightMargin: 14; Layout.topMargin: 14
            height: 38; radius: 10
            color: Theme.card
            border.width: search.activeFocus ? 2 : 1
            border.color: search.activeFocus ? Theme.accent : Theme.line
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12; anchors.rightMargin: 6
                spacing: 8
                Icon { name: "search"; size: 15; color: Theme.dim }
                TextField {
                    id: search
                    Layout.fillWidth: true
                    placeholderText: panel.video ? qsTr("Search episodes") : qsTr("Search tracks")
                    placeholderTextColor: Theme.faint
                    color: Theme.text
                    font.family: Theme.font; font.pixelSize: 13
                    background: Item {}
                    selectByMouse: true
                    Accessible.name: placeholderText
                    onTextChanged: panel.query = text
                    Keys.onEscapePressed: { text = ""; focus = false }
                }
                AppButton {
                    visible: search.text
                    kind: "ghost"; compact: true; iconName: "close"; implicitWidth: 28
                    Accessible.name: qsTr("Clear")
                    onClicked: search.text = ""
                }
            }
        }

        // ---- the tracks
        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.topMargin: 10
            clip: true
            model: rows
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: list.contentHeight > list.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
            delegate: Column {
                id: item
                required property int index
                readonly property var t: panel.shown[index] || ({})
                readonly property bool cur: !!t.current
                readonly property bool open: panel.openFile >= 0 && panel.openFile === t.index
                readonly property string st: panel.stateOf(t)
                width: list.width

                AbstractButton {
                    id: row
                    width: parent.width
                    implicitHeight: 70
                    hoverEnabled: true
                    Accessible.name: (item.t.title || "") + (item.t.artist ? ", " + item.t.artist : "") + ", " + panel.stateText(item.t)
                    onClicked: if (!item.cur) panel.pick(item.t.index)
                    background: Rectangle {
                        anchors.fill: parent
                        anchors.leftMargin: 8; anchors.rightMargin: 8
                        radius: 12
                        color: item.cur ? Qt.alpha(Theme.accent, Theme.dark ? 0.14 : 0.10)
                             : row.hovered || item.open ? Theme.hover : "transparent"
                        Rectangle {           // the playing one has an accent edge
                            visible: item.cur
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            width: 3; height: parent.height - 24; radius: 2
                            color: Theme.accent
                        }
                    }
                    contentItem: Item {
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 20; anchors.rightMargin: 14
                            spacing: 12
                            Cover {
                                // an episode: a wide still (a frame of it), an album track: its square cover
                                Layout.preferredWidth: panel.video ? 82 : 46; Layout.preferredHeight: 46
                                radius: 8
                                source: item.t.cover || ""
                                seed: item.t.no || 0
                                label: panel.video ? String(item.t.no || "") : ""
                                // how much of the episode you have watched
                                watched: panel.video && !item.t.watched && item.t.duration > 0 ? Math.min(1, item.t.position / item.t.duration) : 0
                                dimmed: item.st === "off" || item.st === "partial"
                                // the playing track: an equalizer over its cover; hovering another one: play
                                Rectangle {
                                    anchors.fill: parent
                                    radius: 8
                                    color: Qt.rgba(0.03, 0.04, 0.08, 0.55)
                                    visible: item.cur || row.hovered
                                    Row {
                                        visible: item.cur
                                        anchors.centerIn: parent
                                        height: 18
                                        spacing: 3
                                        Repeater {
                                            model: 3
                                            Rectangle {
                                                required property int index
                                                width: 4; radius: 2
                                                anchors.bottom: parent.bottom
                                                color: "#FFFFFF"
                                                height: 6
                                                SequentialAnimation on height {
                                                    running: item.cur && panel.playing && panel.visible
                                                    loops: Animation.Infinite
                                                    NumberAnimation { to: 18 - index * 3; duration: 260 + index * 90; easing.type: Easing.OutQuad }
                                                    NumberAnimation { to: 5 + index * 2; duration: 300 + index * 70; easing.type: Easing.InQuad }
                                                }
                                            }
                                        }
                                    }
                                    Icon {
                                        visible: !item.cur
                                        anchors.centerIn: parent
                                        name: "play"; filled: true; size: 16; color: "#FFFFFF"
                                    }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    Layout.fillWidth: true
                                    text: item.t.title || item.t.name || ""
                                    elide: Text.ElideRight
                                    font.family: Theme.font; font.pixelSize: 14
                                    font.weight: item.cur ? Font.Bold : Font.DemiBold
                                    color: item.cur ? Theme.accent : Theme.text
                                }
                                Text {
                                    Layout.fillWidth: true
                                    visible: text !== ""
                                    text: item.t.artist || ""
                                    elide: Text.ElideRight
                                    font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                                }
                                // download state + what the sound is
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 5
                                    StateMark { t: item.t; size: 12 }
                                    Text {
                                        visible: item.st !== "done"
                                        text: item.st === "loading" || item.st === "partial" ? Math.floor((item.t.progress || 0) * 100) + "%"
                                                                                               : panel.stateText(item.t)
                                        font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold
                                        color: panel.stateColor(item.t)
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: (item.st !== "done" ? "·  " : "") + panel.metaLine(item.t)
                                        elide: Text.ElideRight
                                        font.family: Theme.mono; font.pixelSize: 11; color: Theme.faint
                                    }
                                }
                            }
                            // number (or a tick once played); hovering: the details button
                            Item {
                                Layout.preferredWidth: 30
                                Layout.fillHeight: true
                                Icon {
                                    anchors.centerIn: parent
                                    visible: !row.hovered && !item.open && !!item.t.watched && !item.cur
                                    name: "check"; size: 15; stroke: 2.2; color: Theme.green
                                }
                                Text {
                                    anchors.centerIn: parent
                                    // an episode's number is on its tile already
                                    visible: !panel.video && !row.hovered && !item.open && (!item.t.watched || item.cur)
                                    text: item.t.no || ""
                                    font.family: Theme.mono; font.pixelSize: 11
                                    color: item.cur ? Theme.accent : Theme.faint
                                }
                                AppButton {
                                    anchors.centerIn: parent
                                    visible: row.hovered || item.open
                                    kind: "ghost"; compact: true; pill: true
                                    iconName: "chevron"; iconSize: 15
                                    implicitWidth: 30; implicitHeight: 30
                                    rotation: item.open ? 270 : 90
                                    Behavior on rotation { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                    Accessible.name: item.open ? qsTr("Hide details") : qsTr("Details")
                                    onClicked: panel.openFile = item.open ? -1 : item.t.index
                                }
                            }
                        }
                        // the bytes still coming in
                        Rectangle {
                            visible: item.st === "loading" || item.st === "partial"
                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 20; rightMargin: 20; bottomMargin: 3 }
                            height: 2; radius: 1; color: Theme.track
                            Rectangle {
                                height: parent.height; radius: 1
                                color: item.st === "loading" ? Theme.amber : Theme.faint
                                width: parent.width * Math.min(1, item.t.progress || 0)
                                Behavior on width { NumberAnimation { duration: 300 } }
                            }
                        }
                    }
                }

                // ---- the details card
                Item {
                    width: parent.width
                    height: item.open ? card.implicitHeight + 10 : 0
                    clip: true
                    visible: height > 0
                    Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Rectangle {
                        id: card
                        x: 14; y: 4
                        width: parent.width - 28
                        implicitHeight: cardCol.implicitHeight + 28
                        radius: 12
                        color: Theme.card
                        border.width: 1; border.color: Theme.line
                        ColumnLayout {
                            id: cardCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                            spacing: 12

                            // download state, with the bytes
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 7
                                    StateMark { t: item.t; size: 15 }
                                    Text {
                                        Layout.fillWidth: true
                                        text: panel.stateText(item.t)
                                        font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Bold
                                        color: panel.stateColor(item.t)
                                    }
                                    Text {
                                        text: item.st === "done" ? Theme.bytes(item.t.size || 0)
                                                                 : Theme.bytes((item.t.size || 0) * (item.t.progress || 0)) + " / " + Theme.bytes(item.t.size || 0)
                                        font.family: Theme.mono; font.pixelSize: 11; color: Theme.dim
                                    }
                                }
                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 5; radius: 2.5; color: Theme.track
                                    Rectangle {
                                        height: parent.height; radius: 2.5
                                        width: parent.width * Math.min(1, item.t.progress || 0)
                                        color: panel.stateColor(item.t)
                                        Behavior on width { NumberAnimation { duration: 300 } }
                                    }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    visible: text !== ""
                                    wrapMode: Text.Wrap
                                    text: item.cur && item.st !== "done" ? (panel.video ? qsTr("Playing: it downloads first, in the order you watch it.")
                                                                         : qsTr("Playing: it downloads first, in the order you hear it."))
                                        : item.st === "queued" || item.st === "loading" ? (item.t.ticked ? qsTr("You asked for this one: it downloads in the background.")
                                                                                                          : qsTr("Plays next, so it is downloading now."))
                                        : item.st === "off" || item.st === "partial" ? qsTr("Downloads when you play it, or now with Download.")
                                        : ""
                                    font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
                                }
                            }

                            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.line }

                            // what the sound is
                            GridLayout {
                                Layout.fillWidth: true
                                columns: 2
                                columnSpacing: 14; rowSpacing: 7
                                Repeater {
                                    model: [
                                        [qsTr("Format"), [item.t.codec, item.t.bits ? qsTr("%1-bit").arg(item.t.bits) : "",
                                                          item.t.rate ? panel.khz(item.t.rate) + " kHz" : "", panel.channelsText(item.t.channels)].filter((x) => x).join("  ·  ")],
                                        [qsTr("Length"), panel.length(item.t.length)],
                                        [qsTr("Bit rate"), item.t.bitrate ? item.t.bitrate + " kb/s" : ""],
                                        [qsTr("Size"), Theme.bytes(item.t.size || 0)],
                                        [qsTr("Album"), item.t.album || ""],
                                        [qsTr("File"), (item.t.file || item.t.name || "").split("\\").join("/")]
                                    ].filter((r) => r[1])
                                    delegate: RowLayout {
                                        required property var modelData
                                        Layout.columnSpan: 2
                                        Layout.fillWidth: true
                                        spacing: 10
                                        Text {
                                            Layout.preferredWidth: 64
                                            Layout.alignment: Qt.AlignTop
                                            text: modelData[0]
                                            font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            text: modelData[1]
                                            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                            maximumLineCount: 3; elide: Text.ElideRight
                                            font.family: modelData[0] === qsTr("File") ? Theme.mono : Theme.font
                                            font.pixelSize: modelData[0] === qsTr("File") ? 11 : 12
                                            color: Theme.text
                                        }
                                    }
                                }
                            }

                            // what you can do with it
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                AppButton {
                                    visible: !item.cur
                                    kind: "primary"; compact: true; iconName: "play"
                                    text: qsTr("Play")
                                    onClicked: panel.pick(item.t.index)
                                }
                                AppButton {
                                    visible: !item.cur && (item.st === "off" || item.st === "partial")
                                    compact: true; iconName: "down"
                                    text: qsTr("Download")
                                    onClicked: panel.want(item.t.index, true)
                                }
                                AppButton {
                                    visible: !item.cur && item.t.ticked && item.st !== "done"
                                    kind: "ghost"; compact: true; iconName: "close"
                                    text: qsTr("Stop downloading")
                                    onClicked: panel.want(item.t.index, false)
                                }
                                AppButton {
                                    kind: "ghost"; compact: true; iconName: "playlist"
                                    text: qsTr("Add to playlist…")
                                    onClicked: panel.list(item.t.index, item.t.title || item.t.name || "")
                                }
                                Item { Layout.fillWidth: true }
                            }
                        }
                    }
                }
            }
        }

        Text {
            visible: panel.shown.length === 0 && panel.query !== ""
            Layout.fillWidth: true
            Layout.margins: 20
            horizontalAlignment: Text.AlignHCenter
            text: (panel.video ? qsTr("No episode matches “%1”") : qsTr("No track matches “%1”")).arg(panel.query)
            wrapMode: Text.Wrap
            font.family: Theme.font; font.pixelSize: 13; color: Theme.dim
        }

        Rectangle { Layout.fillWidth: true; height: 1; color: Theme.line }
        Text {
            Layout.fillWidth: true
            leftPadding: 18; rightPadding: 18; topPadding: 10; bottomPadding: 12
            wrapMode: Text.Wrap
            text: panel.video ? qsTr("Only the episode you watch and the next one download. Open an episode's details to download others too.")
                             : qsTr("Only the track you play and the next one download. Open a track's details to download others too.")
            font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
        }
    }

    // the download state as a mark: a tick (here), a ring filling up (coming), an arrow (queued / not here)
    component StateMark: Item {
        id: mark
        property var t: ({})
        property real size: 12
        readonly property string st: panel.stateOf(t)
        implicitWidth: size; implicitHeight: size
        Layout.alignment: Qt.AlignVCenter
        Icon {
            anchors.centerIn: parent
            visible: mark.st === "done" || mark.st === "queued" || mark.st === "off"
            name: mark.st === "done" ? "done" : "down"
            size: mark.size + 2; stroke: 2.2
            color: panel.stateColor(mark.t)
        }
        Shape {
            anchors.fill: parent
            visible: mark.st === "loading" || mark.st === "partial"
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: Theme.track; strokeWidth: 2; fillColor: "transparent"
                PathAngleArc { centerX: mark.size / 2; centerY: mark.size / 2; radiusX: mark.size / 2 - 1; radiusY: mark.size / 2 - 1; startAngle: 0; sweepAngle: 360 }
            }
            ShapePath {
                strokeColor: panel.stateColor(mark.t); strokeWidth: 2; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                PathAngleArc {
                    centerX: mark.size / 2; centerY: mark.size / 2; radiusX: mark.size / 2 - 1; radiusY: mark.size / 2 - 1
                    startAngle: -90; sweepAngle: 360 * Math.max(0.04, Math.min(1, mark.t.progress || 0))
                }
            }
        }
    }

    // a cover picture, or a tile in the visualizer's colours with a note when there is none
    component Cover: Rectangle {
        id: cov
        property string source: ""
        property int seed: 0
        property bool big: false
        property bool dimmed: false       // not downloaded: the cover is a little faded
        property string icon: "audio"
        property string label: ""         // an episode's number, in place of a picture
        property real watched: 0          // an episode: the watch progress along the bottom
        clip: true
        opacity: dimmed ? 0.55 : 1
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0; color: panel.ramp[cov.seed % 4] }
            GradientStop { position: 1; color: Qt.darker(panel.ramp[(cov.seed + 1) % 4], 1.6) }
        }
        Icon {
            anchors.centerIn: parent
            visible: img.status !== Image.Ready && !cov.label
            name: cov.icon; size: cov.big ? 30 : 20; stroke: 1.8; color: Qt.rgba(1, 1, 1, 0.85)
        }
        Image {
            id: img
            anchors.fill: parent
            source: cov.source
            visible: false
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            sourceSize.width: cov.width * 2
            sourceSize.height: cov.height * 2
        }
        Rectangle {          // rounds the picture's corners
            id: mask
            anchors.fill: parent
            radius: cov.radius
            visible: false
            layer.enabled: true
        }
        MultiEffect {
            anchors.fill: parent
            source: img
            visible: img.status === Image.Ready
            maskEnabled: true
            maskSource: mask
        }
        Text {          // no picture: the number fills the tile
            anchors.centerIn: parent
            visible: cov.label !== "" && img.status !== Image.Ready
            text: cov.label
            font.family: Theme.font; font.pixelSize: cov.label.length > 2 ? 14 : 17; font.weight: Font.Bold
            font.features: { "tnum": 1 }
            color: "#FFFFFF"
        }
        Rectangle {     // a picture: the number in its corner
            visible: cov.label !== "" && img.status === Image.Ready
            x: 4; y: 4
            width: badge.implicitWidth + 10; height: 17; radius: 5
            color: Qt.rgba(0, 0, 0, 0.62)
            Text {
                id: badge
                anchors.centerIn: parent
                text: cov.label
                font.family: Theme.font; font.pixelSize: 11; font.weight: Font.Bold
                font.features: { "tnum": 1 }
                color: "#FFFFFF"
            }
        }
        Rectangle {
            visible: cov.watched > 0
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: 4; color: Qt.rgba(0, 0, 0, 0.45)
            Rectangle { height: parent.height; width: parent.width * cov.watched; color: "#FFFFFF" }
        }
    }
}
