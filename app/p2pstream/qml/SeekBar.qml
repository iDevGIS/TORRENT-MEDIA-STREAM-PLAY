import QtQuick

// Seek bar that shows what is downloaded (segments) as well as what is played.
Item {
    id: bar
    property real position: 0
    property real duration: 0
    property var segments: []      // [[start, end], ...] fractions
    property bool onVideo: false   // drawn over the picture (fullscreen)
    signal seek(real seconds)

    // Pictures along the video (filmstrip.py, the sheets the phones get): `film` is the address they are asked at
    // ("" = none). One sheet of twenty over the whole video makes the strip over the line; the fine sheets
    // (twenty-five pictures a sheet, `filmStep` ms apart) are asked for only where the mouse points (FilmPeek).
    property string film: ""
    readonly property int filmTotal: Math.floor(duration) * 1000
    readonly property int filmWide: Math.max(1, Math.min(20, Math.floor(duration)))
    readonly property int filmEvery: Math.floor(filmTotal / filmWide)
    readonly property string filmWideUrl: film !== "" && filmTotal > 0
        ? film + "/" + Math.floor(filmEvery / 2) + "-" + (filmWide > 1 ? filmEvery : 0) + "-" + filmWide : ""
    readonly property bool filmReady: filmWideUrl !== "" && wideProbe.status === Image.Ready
    // how wide a picture is for its height
    readonly property real filmAspect: {
        if (!filmReady || wideProbe.sourceSize.height <= 0) return 16 / 9
        const cols = Math.min(filmWide, 5), rows = Math.ceil(filmWide / 5)
        return (wideProbe.sourceSize.width / cols) / (wideProbe.sourceSize.height / rows)
    }
    readonly property int filmStep: {
        const steps = [1, 2, 5, 10, 15, 30, 60, 120]
        for (let i = 0; i < steps.length; i++) if (duration / steps[i] <= 400) return steps[i] * 1000
        return 240000
    }
    readonly property int filmCount: {
        const room = filmTotal - 500 - Math.floor(filmStep / 2)
        return room < 0 ? 1 : Math.floor(room / filmStep) + 1
    }
    /** The fine picture nearest `seconds`: its sheet's address, how many pictures the sheet has, which one it is. */
    function filmNear(seconds) {
        const ms = Math.max(0, Math.min(filmTotal, Math.floor(seconds * 1000)))
        const i = Math.max(0, Math.min(filmCount - 1, Math.floor(ms / filmStep))), sheet = Math.floor(i / 25)
        const n = Math.min(25, filmCount - sheet * 25)
        return { url: film + "/" + (sheet * 25 * filmStep + Math.floor(filmStep / 2)) + "-" + filmStep + "-" + n, n: n, i: i - sheet * 25 }
    }
    /** Which picture of the whole-video sheet is nearest f (0..1). */
    function filmWideAt(f) { return Math.max(0, Math.min(filmWide - 1, Math.floor(f * filmWide))) }

    // what the mouse points at: -1 = nothing
    property real devHover: -1     // dev: P2PSTREAM_DEV_SHOW=film
    readonly property real hoverFrac: duration <= 0 ? -1 : mouse.containsMouse ? Math.max(0, Math.min(1, mouse.mouseX / width)) : devHover
    readonly property real hoverX: mouse.containsMouse ? mouse.mouseX : devHover * width
    property bool tipOn: true      // the small time over the mouse (off while FilmPeek shows it with a picture)

    readonly property int stripH: 34
    implicitHeight: 22 + (filmReady ? stripH + 6 : 0)
    Behavior on implicitHeight { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

    Image { id: wideProbe; visible: false; asynchronous: true; source: bar.filmWideUrl }

    // the strip: as many pictures as fit at their own shape, each the middle of its part of the video
    Rectangle {
        id: strip
        visible: bar.filmReady && bar.height >= 22 + bar.stripH
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: bar.stripH
        radius: 6
        color: "#0B0C12"
        clip: true
        readonly property int slots: Math.max(1, Math.round(width / (height * bar.filmAspect)))
        readonly property int cols: Math.min(bar.filmWide, 5)
        readonly property int rows: Math.ceil(bar.filmWide / 5)
        Repeater {
            model: strip.visible ? strip.slots : 0
            Item {
                readonly property int at: bar.filmWideAt((index + 0.5) / strip.slots)
                x: index * strip.width / strip.slots
                width: strip.width / strip.slots + 0.5
                height: strip.height
                clip: true
                Image {
                    source: bar.filmWideUrl
                    asynchronous: true
                    smooth: true
                    width: parent.width * strip.cols
                    height: parent.height * strip.rows
                    x: -(parent.at % 5) * parent.width
                    y: -Math.floor(parent.at / 5) * parent.height
                }
            }
        }
        // what is still to come is dimmed; a white line where it plays
        Rectangle {
            readonly property real f: bar.dragFrac >= 0 ? bar.dragFrac : bar.frac
            x: strip.width * f; width: strip.width - x; height: strip.height
            color: Qt.rgba(0, 0, 0, 0.3)
            Rectangle { width: 2; height: parent.height; x: -1; color: "white" }
        }
        Rectangle { anchors.fill: parent; radius: parent.radius; color: "transparent"; border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.16) }
    }
    readonly property real frac: duration > 0 ? Math.min(1, position / duration) : 0
    readonly property bool active: mouse.containsMouse || mouse.pressed
    property real dragFrac: -1

    Rectangle {
        id: track
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.bottom; verticalCenterOffset: -11 }
        height: bar.active ? 8 : 5
        radius: height / 2
        color: bar.onVideo ? Qt.rgba(1, 1, 1, 0.22) : Theme.track
        Behavior on height { NumberAnimation { duration: 90 } }

        Repeater {
            model: bar.segments
            Rectangle {
                x: track.width * modelData[0]
                width: Math.max(2, track.width * (modelData[1] - modelData[0]))
                height: track.height
                radius: track.radius
                color: bar.onVideo ? Qt.rgba(1, 1, 1, 0.45) : Theme.have
            }
        }
        Rectangle {
            width: track.width * (bar.dragFrac >= 0 ? bar.dragFrac : bar.frac)
            height: track.height
            radius: track.radius
            color: Theme.accent
        }
    }
    Rectangle {
        width: 16; height: 16; radius: 8
        x: track.width * (bar.dragFrac >= 0 ? bar.dragFrac : bar.frac) - 8
        anchors.verticalCenter: track.verticalCenter
        color: "white"
        border.width: 3
        border.color: Theme.accent
        visible: bar.active && bar.duration > 0
    }

    // time under the mouse
    Rectangle {
        visible: bar.tipOn && mouse.containsMouse && bar.duration > 0
        readonly property real f: Math.max(0, Math.min(1, mouse.mouseX / bar.width))
        x: Math.max(0, Math.min(bar.width - width, mouse.mouseX - width / 2))
        y: -height - 8
        implicitWidth: tip.implicitWidth + 14
        height: 24; radius: 7
        color: "#0E1116"
        Text {
            id: tip
            anchors.centerIn: parent
            text: Theme.time(parent.f * bar.duration)
            font.family: Theme.mono; font.pixelSize: 11; color: "white"
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        anchors.topMargin: -6
        anchors.bottomMargin: -6
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        function f(x) { return Math.max(0, Math.min(1, x / bar.width)) }
        onPressed: (m) => bar.dragFrac = f(m.x)
        onPositionChanged: (m) => { if (pressed) bar.dragFrac = f(m.x) }
        onReleased: (m) => {
            if (bar.duration > 0) bar.seek(f(m.x) * bar.duration)
            bar.dragFrac = -1
        }
    }
}
