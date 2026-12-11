pragma Singleton
import QtQuick

// Colours from the design canvas (DESIGN/project/Main.dc.html + Player.dc.html).
QtObject {
    id: t
    property bool dark: false

    readonly property color bg: dark ? "#0B0D12" : "#F3F4F7"
    readonly property color side: dark ? "#0F1218" : "#FAFAFC"
    readonly property color card: dark ? "#151922" : "#FFFFFF"
    readonly property color card2: dark ? "#1B2029" : "#FFFFFF"
    readonly property color tile: dark ? "#1E232D" : "#EDEFF4"
    readonly property color line: dark ? Qt.rgba(1, 1, 1, 0.07) : "#E4E7ED"
    readonly property color text: dark ? "#F1F3F7" : "#0E1116"
    readonly property color dim: dark ? "#9CA4B3" : "#5B6372"
    readonly property color faint: dark ? "#8A93A3" : "#6B7383"
    readonly property color accent: dark ? "#8B93FF" : "#4F5BD5"
    readonly property color accentSoft: dark ? "#232853" : "#ECEEFC"
    readonly property color link: dark ? "#B4B9FF" : "#3B47C2"
    // Primary buttons are flat: one solid colour, no gradient or glow (white text stays readable on both)
    readonly property color primary: dark ? "#5A63E6" : "#4F5BD5"
    readonly property color primaryHover: dark ? "#6871EE" : "#5D68DE"
    readonly property color primaryTop: dark ? "#8F97FF" : "#6470EA"
    readonly property color primaryBottom: dark ? "#6E77EE" : "#4A55CF"
    readonly property color glow: dark ? Qt.rgba(124/255, 132/255, 245/255, 0.40) : Qt.rgba(79/255, 91/255, 213/255, 0.38)
    readonly property color shadow: dark ? Qt.rgba(0, 0, 0, 0.35) : Qt.rgba(14/255, 17/255, 22/255, 0.08)
    // phone tiles (Phones card and page): the accent's indigo for Android, lavender for iPhone/iPad
    readonly property color phoneAndroid: accent
    readonly property color phoneApple: dark ? "#B79CFF" : "#7A4FD6"
    function phoneHue(apple) { return apple ? phoneApple : phoneAndroid }
    function phoneInk(c) { return dark ? Qt.lighter(c, 1.12) : c }
    readonly property color green: dark ? "#5FD39A" : "#1E9E5A"
    readonly property color greenSoft: dark ? "#173326" : "#E3F5EA"
    readonly property color greenInk: dark ? "#7EE2AE" : "#146B3B"
    readonly property color amber: dark ? "#F5B64A" : "#8F5400"
    readonly property color amberSoft: dark ? "#33270F" : "#FFF0D6"
    readonly property color amberDot: dark ? "#F5B64A" : "#E39A1B"
    // Live (TMSP Deck's live room): DESIGN/project/LiveConsole.dc.html
    readonly property color live: dark ? "#E0475E" : "#D93B52"
    readonly property color liveInk: dark ? "#FF9AA8" : "#B4233A"
    readonly property color liveSoft: dark ? Qt.rgba(224/255, 71/255, 94/255, 0.10) : "#FDECEF"
    readonly property color liveLine: dark ? Qt.rgba(1, 154/255, 168/255, 0.3) : Qt.rgba(180/255, 35/255, 58/255, 0.25)
    readonly property color track: dark ? "#262B36" : "#E6E8EE"
    readonly property color have: dark ? "#5A6477" : "#A9B2C4"
    readonly property color err: dark ? "#FFB4A8" : "#B42318"
    readonly property color errSoft: dark ? "#3A1A16" : "#FDECEA"
    readonly property color hover: dark ? Qt.rgba(1, 1, 1, 0.06) : Qt.rgba(14/255, 17/255, 22/255, 0.05)
    readonly property color pop: dark ? "#1A1E27" : "#FFFFFF"
    readonly property color bar: dark ? "#13161D" : "#FFFFFF"
    // a live room's faces: the same 8 colours as the phone (live_screen.dart kFaceColors), by live.profile's index
    readonly property var faceColors: ["#A78BFA", "#7FC8F8", "#8CF0A6", "#F5A98A", "#F2788C", "#FFD27A", "#5EEAD4", "#F0ABFC"]
    readonly property var tones: dark ? ["#262C66", "#4A2F1C", "#163A2C", "#35244D"] : ["#C9CFFF", "#FFD9BD", "#BFE8D3", "#E3D2F7"]
    readonly property var inks: dark ? ["#C7CCFF", "#FFD2AE", "#A6E8C7", "#DCC6FA"] : ["#26306E", "#6B3A12", "#174A33", "#4A2A6E"]

    // Per-language font stacks. Qt falls back per glyph, so Latin stays in the UI font.
    property string lang: "th"
    readonly property string font: {
        if (Qt.platform.os === "osx")
            return lang === "ja" ? "Hiragino Sans" : lang === "ko" ? "Apple SD Gothic Neo"
                 : lang === "zh" ? "PingFang SC" : lang === "zh_TW" ? "PingFang TC" : lang === "th" ? "Thonburi" : "SF Pro Text"
        return lang === "ja" ? "Yu Gothic UI" : lang === "ko" ? "Malgun Gothic"
             : lang === "zh" ? "Microsoft YaHei UI" : lang === "zh_TW" ? "Microsoft JhengHei UI" : lang === "th" ? "Leelawadee UI" : "Segoe UI"
    }
    readonly property string mono: Qt.platform.os === "osx" ? "Menlo" : "Cascadia Mono"

    function bytes(n) {
        if (n === undefined || n < 0) return "–"
        const u = ["B", "KB", "MB", "GB", "TB"]
        let i = 0
        while (n >= 1024 && i < u.length - 1) { n /= 1024; i++ }
        return (i === 0 ? n.toFixed(0) : n.toFixed(n < 10 ? 1 : 0)) + " " + u[i]
    }
    function rate(n) { return bytes(n) + "/s" }
    function time(sec) {
        if (!(sec >= 0)) sec = 0
        sec = Math.floor(sec)
        const h = Math.floor(sec / 3600), m = Math.floor(sec % 3600 / 60), s = sec % 60
        const mm = h > 0 && m < 10 ? "0" + m : "" + m
        return (h > 0 ? h + ":" : "") + mm + ":" + (s < 10 ? "0" + s : s)
    }
}
