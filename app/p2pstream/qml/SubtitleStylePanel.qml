import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// Subtitle style (the player's right panel, Subtitles menu ▸ Subtitle style…): font, size, colour, outline, a shadow or
// a box behind, and how high on the picture; presets built in and your own (Save as preset). backend.subStyle keeps it
// for every video and MpvVideo.subStyle applies it live (subtitles.mpv_options), so the video itself is the preview;
// the picture at the top shows it when no line is on screen.
Item {
    id: ss
    property bool casting: false
    signal close()

    readonly property var st: backend.subStyle
    readonly property var builtins: backend.subBuiltinPresets()
    property bool naming: false

    function set(k, v) {
        const s = Object.assign({}, backend.subStyle)
        s[k] = v
        backend.subStyle = s
    }
    function same(a, b) { return JSON.stringify(a) === JSON.stringify(b) }
    function presetName(id) {
        switch (id) {
        case "default": return qsTr("Default")
        case "large": return qsTr("Large")
        case "yellow": return qsTr("Yellow")
        case "box": return qsTr("Box")
        case "shadow": return qsTr("Soft shadow")
        case "cinema": return qsTr("Cinema")
        }
        return id
    }
    readonly property var fonts: ["", ...Qt.fontFamilies().filter((f) => !f.startsWith("@"))]

    Rectangle { anchors { top: parent.top; bottom: parent.bottom; left: parent.left } width: 1; color: Theme.line }

    ColumnLayout {
        anchors.fill: parent
        anchors.topMargin: 16
        spacing: 0

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 20; Layout.rightMargin: 12
            Icon { name: "cc"; size: 17; color: Theme.accent }
            Text {
                Layout.fillWidth: true
                Layout.leftMargin: 4
                text: qsTr("Subtitle style")
                font.family: Theme.font; font.pixelSize: 16; font.weight: Font.Bold; color: Theme.text
            }
            AppButton { kind: "ghost"; compact: true; iconName: "close"; implicitWidth: 32; Accessible.name: qsTr("Close"); onClicked: ss.close() }
        }

        Flickable {
            Layout.fillWidth: true; Layout.fillHeight: true
            Layout.topMargin: 14
            contentHeight: col.implicitHeight + 24
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
            ColumnLayout {
                id: col
                width: parent.width
                spacing: 12

                // ---- the preview: a dusk scene with two lines on it, drawn the way mpv will
                Rectangle {
                    id: preview
                    Layout.fillWidth: true
                    Layout.leftMargin: 18; Layout.rightMargin: 18
                    implicitHeight: width * 9 / 16
                    radius: 12
                    clip: true
                    gradient: Gradient {
                        GradientStop { position: 0; color: "#2B3A67" }
                        GradientStop { position: 0.55; color: "#8E5B7A" }
                        GradientStop { position: 0.8; color: "#E0A26B" }
                        GradientStop { position: 1; color: "#3A2E2A" }
                    }
                    Rectangle {      // a hill, so a box or a shadow has something to sit on
                        width: parent.width * 1.6; height: parent.height * 0.5; radius: height / 2
                        x: -parent.width * 0.55; y: parent.height * 0.8
                        color: "#2A2230"
                    }
                    Sample {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: preview.height * (0.06 + ss.st.lift / 100)
                        width: parent.width - 24
                        text: qsTr("This is how subtitles will look") + "\n" + qsTr("on every video you play")
                    }
                }

                // ---- presets: built in, then yours (× to delete)
                Text {
                    Layout.leftMargin: 18
                    text: qsTr("Presets")
                    font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.dim
                }
                Flow {
                    Layout.fillWidth: true
                    Layout.leftMargin: 18; Layout.rightMargin: 18
                    spacing: 8
                    Repeater {
                        model: ss.builtins
                        Chip {
                            required property var modelData
                            text: ss.presetName(modelData[0])
                            on: ss.same(ss.st, modelData[1])
                            onClicked: backend.subStyle = modelData[1]
                        }
                    }
                    Repeater {
                        model: backend.subPresets
                        Chip {
                            required property var modelData
                            text: modelData.name
                            on: ss.same(ss.st, modelData.style)
                            removable: true
                            onClicked: backend.subStyle = modelData.style
                            onRemove: backend.deleteSubPreset(modelData.name)
                        }
                    }
                    Chip {
                        text: qsTr("Save as preset…")
                        iconName: "plus"
                        visible: !ss.naming
                        onClicked: { ss.naming = true; nameField.text = ""; nameField.forceActiveFocus() }
                    }
                }
                RowLayout {
                    visible: ss.naming
                    Layout.fillWidth: true
                    Layout.leftMargin: 18; Layout.rightMargin: 18
                    spacing: 8
                    TextField {
                        id: nameField
                        Layout.fillWidth: true
                        placeholderText: qsTr("Preset name")
                        maximumLength: 40
                        font.family: Theme.font; font.pixelSize: 13
                        color: Theme.text
                        placeholderTextColor: Theme.faint
                        background: Rectangle { radius: 8; color: Theme.tile; border.width: 1; border.color: nameField.activeFocus ? Theme.accent : Theme.line }
                        onAccepted: saveBtn.clicked()
                        Keys.onEscapePressed: ss.naming = false
                    }
                    AppButton {
                        id: saveBtn
                        kind: "primary"; compact: true
                        text: qsTr("Save")
                        enabled: nameField.text.trim() !== ""
                        onClicked: { backend.saveSubPreset(nameField.text.trim()); ss.naming = false }
                    }
                    AppButton { kind: "ghost"; compact: true; iconName: "close"; implicitWidth: 32; Accessible.name: qsTr("Cancel"); onClicked: ss.naming = false }
                }

                // ---- the text
                Head { text: qsTr("Font") }
                ComboBox {
                    id: fontBox
                    Layout.fillWidth: true
                    Layout.leftMargin: 18; Layout.rightMargin: 18
                    model: ss.fonts
                    currentIndex: Math.max(0, ss.fonts.indexOf(ss.st.font))
                    displayText: ss.st.font || qsTr("Default")
                    onActivated: (i) => ss.set("font", ss.fonts[i])
                    font.family: Theme.font; font.pixelSize: 13
                    delegate: ItemDelegate {
                        required property var modelData
                        required property int index
                        width: fontBox.width
                        highlighted: fontBox.highlightedIndex === index
                        contentItem: Text {
                            text: modelData || qsTr("Default")
                            font.family: modelData || Theme.font; font.pixelSize: 14
                            color: Theme.text; elide: Text.ElideRight
                        }
                        background: Rectangle { color: highlighted ? Theme.hover : "transparent" }
                    }
                    contentItem: Text {
                        leftPadding: 12
                        text: fontBox.displayText
                        font.family: ss.st.font || Theme.font; font.pixelSize: 13
                        color: Theme.text; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight
                    }
                    background: Rectangle { implicitHeight: 36; radius: 8; color: Theme.tile; border.width: 1; border.color: fontBox.hovered ? Qt.alpha(Theme.accent, 0.5) : Theme.line }
                    popup.background: Rectangle { color: Theme.pop; radius: 8; border.width: 1; border.color: Theme.line }
                }
                Row2 {
                    label: qsTr("Size")
                    value: Math.round(ss.st.size * 100) + " %"
                    Line { from: 0.5; to: 2.5; stepSize: 0.05; value: ss.st.size; onMoved: ss.set("size", value); Accessible.name: qsTr("Size") }
                }
                Head { text: qsTr("Colour") }
                Swatches {
                    colors: ["#FFFFFF", "#FFE14D", "#FFF4B0", "#7FE3FF", "#8CF0A6", "#FF9ECF", "#C9C9C9"]
                    current: ss.st.color
                    onPicked: (c) => ss.set("color", c)
                    Chip {
                        text: "B"
                        bold: true
                        on: ss.st.bold
                        Accessible.name: qsTr("Bold")
                        onClicked: ss.set("bold", !ss.st.bold)
                    }
                }

                // ---- the outline (none with a box: the box is the edge)
                Row2 {
                    label: qsTr("Outline")
                    value: ss.st.back === "box" ? qsTr("With a box, none") : ss.st.outline.toFixed(1)
                    enabled: ss.st.back !== "box"
                    Line { from: 0; to: 5; stepSize: 0.5; value: ss.st.outline; onMoved: ss.set("outline", value); Accessible.name: qsTr("Outline") }
                }
                Swatches {
                    enabled: ss.st.back !== "box" && ss.st.outline > 0
                    colors: ["#000000", "#3A3A3A", "#1B2A6B", "#5A1A1A", "#FFFFFF"]
                    current: ss.st.outlineColor
                    onPicked: (c) => ss.set("outlineColor", c)
                }

                // ---- behind the text
                Head { text: qsTr("Behind the text") }
                Flow {
                    Layout.fillWidth: true
                    Layout.leftMargin: 18; Layout.rightMargin: 18
                    spacing: 8
                    Repeater {
                        model: [["none", qsTr("Nothing")], ["shadow", qsTr("Shadow")], ["box", qsTr("Box")]]
                        Chip {
                            required property var modelData
                            text: modelData[1]
                            on: ss.st.back === modelData[0]
                            onClicked: ss.set("back", modelData[0])
                        }
                    }
                }
                Swatches {
                    visible: ss.st.back !== "none"
                    colors: ["#000000", "#1B2A6B", "#3A3A3A", "#FFFFFF"]
                    current: ss.st.backColor
                    onPicked: (c) => ss.set("backColor", c)
                }
                Row2 {
                    visible: ss.st.back !== "none"
                    label: qsTr("Opacity")
                    value: Math.round(ss.st.backOpacity * 100) + " %"
                    Line { from: 0.1; to: 1; stepSize: 0.05; value: ss.st.backOpacity; onMoved: ss.set("backOpacity", value); Accessible.name: qsTr("Opacity") }
                }

                // ---- where
                Row2 {
                    label: qsTr("Height on the picture")
                    value: ss.st.lift > 0 ? qsTr("+%1 %").arg(Math.round(ss.st.lift)) : qsTr("Bottom")
                    Line { from: 0; to: 40; stepSize: 1; value: ss.st.lift; onMoved: ss.set("lift", value); Accessible.name: qsTr("Height on the picture") }
                }
                AbstractButton {
                    id: forceRow
                    Layout.fillWidth: true
                    Layout.leftMargin: 18; Layout.rightMargin: 18
                    implicitHeight: forceCol.implicitHeight + 20
                    hoverEnabled: true
                    Accessible.role: Accessible.CheckBox
                    Accessible.name: forceTitle.text
                    Accessible.checked: ss.st.force
                    onClicked: ss.set("force", !ss.st.force)
                    background: Rectangle { radius: 12; color: forceRow.hovered ? Theme.hover : Theme.card; border.width: 1; border.color: Theme.line }
                    contentItem: RowLayout {
                        spacing: 10
                        ColumnLayout {
                            id: forceCol
                            Layout.fillWidth: true
                            Layout.leftMargin: 14
                            spacing: 2
                            Text {
                                id: forceTitle
                                Layout.fillWidth: true
                                text: qsTr("Also restyle styled subtitles")
                                font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
                                wrapMode: Text.Wrap
                            }
                            Text {
                                Layout.fillWidth: true
                                text: qsTr("Anime and karaoke subtitles (.ass) bring their own fonts, colours and places. On: they look like the rest.")
                                font.family: Theme.font; font.pixelSize: 11; color: Theme.dim; wrapMode: Text.Wrap
                            }
                        }
                        Rectangle {      // the switch
                            Layout.rightMargin: 14
                            width: 40; height: 22; radius: 11
                            color: ss.st.force ? Theme.primary : Theme.track
                            Rectangle {
                                width: 16; height: 16; radius: 8; color: "white"
                                y: 3; x: ss.st.force ? parent.width - width - 3 : 3
                                Behavior on x { NumberAnimation { duration: 120 } }
                            }
                        }
                    }
                }
                AppButton {
                    Layout.leftMargin: 18; Layout.topMargin: 2
                    kind: "soft"
                    iconName: "replay"
                    text: qsTr("Back to default")
                    enabled: !ss.same(ss.st, ss.builtins.length ? ss.builtins[0][1] : ss.st)
                    onClicked: backend.subStyle = ss.builtins[0][1]
                }
                Text {
                    Layout.fillWidth: true
                    Layout.leftMargin: 18; Layout.rightMargin: 18
                    wrapMode: Text.Wrap
                    font.family: Theme.font; font.pixelSize: 11; color: Theme.faint; lineHeight: 1.25
                    text: (ss.casting ? qsTr("While you cast, the TV shows subtitles its own way.") + " " : "")
                          + qsTr("The video shows each change as you make it. Kept for every video.")
                }
            }
        }
    }

    // ---- parts

    // two lines of sample text, drawn like mpv draws them: an outline, a shadow or a box behind
    component Sample: Item {
        id: smp
        property string text: ""
        readonly property real px: 15 * ss.st.size
        readonly property real edge: ss.st.back === "box" ? 0 : ss.st.outline * 0.75
        implicitHeight: body.implicitHeight
        height: body.implicitHeight
        Rectangle {          // the box, around the text
            visible: ss.st.back === "box"
            anchors.centerIn: body
            width: body.contentWidth + smp.px * 0.7; height: body.contentHeight + smp.px * 0.35
            radius: 3
            color: Qt.alpha(ss.st.backColor, ss.st.backOpacity)
        }
        Text {               // the shadow
            visible: ss.st.back === "shadow"
            x: body.x + Math.max(1.5, smp.px * 0.12); y: body.y + Math.max(1.5, smp.px * 0.12)
            width: body.width
            text: smp.text; font: body.font; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
            color: Qt.alpha(ss.st.backColor, ss.st.backOpacity)
            style: smp.edge > 0 ? Text.Outline : Text.Normal
            styleColor: Qt.alpha(ss.st.backColor, ss.st.backOpacity)
        }
        Repeater {           // the outline: the text again in eight directions
            model: smp.edge > 0 ? 8 : 0
            Text {
                required property int index
                readonly property real a: index * Math.PI / 4
                x: body.x + Math.cos(a) * smp.edge; y: body.y + Math.sin(a) * smp.edge
                width: body.width
                text: smp.text; font: body.font; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                color: ss.st.outlineColor
            }
        }
        Text {
            id: body
            width: parent.width
            text: smp.text
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            font.family: ss.st.font || "Segoe UI"; font.pixelSize: smp.px; font.bold: ss.st.bold
            color: ss.st.color
            lineHeight: 1.05
        }
    }

    component Head: Text {
        Layout.leftMargin: 18; Layout.topMargin: 4
        font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.dim
    }

    // a label and its value over a slider
    component Row2: ColumnLayout {
        id: r2
        property string label: ""
        property string value: ""
        default property alias content: holder.data
        Layout.fillWidth: true
        Layout.leftMargin: 18; Layout.rightMargin: 18
        Layout.topMargin: 4
        spacing: 2
        opacity: enabled ? 1 : 0.45
        RowLayout {
            Layout.fillWidth: true
            Text { Layout.fillWidth: true; text: r2.label; font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.dim }
            Text { text: r2.value; font.family: Theme.mono; font.pixelSize: 12; color: Theme.text }
        }
        Item {
            id: holder
            Layout.fillWidth: true
            implicitHeight: 26
        }
    }

    component Line: Slider {
        id: ln
        anchors.left: parent ? parent.left : undefined
        anchors.right: parent ? parent.right : undefined
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        background: Rectangle {
            x: ln.leftPadding; y: ln.topPadding + ln.availableHeight / 2 - height / 2
            width: ln.availableWidth; height: 4; radius: 2
            color: Theme.track
            Rectangle { width: ln.visualPosition * parent.width; height: parent.height; radius: 2; color: Theme.accent }
        }
        handle: Rectangle {
            x: ln.leftPadding + ln.visualPosition * (ln.availableWidth - width)
            y: ln.topPadding + ln.availableHeight / 2 - height / 2
            width: 16; height: 16; radius: 8; color: "white"
            border.color: Theme.accent; border.width: 3
        }
    }

    // round colour buttons; extra items (the Bold chip) go after them
    component Swatches: Flow {
        id: sw
        property var colors: []
        property string current: ""
        default property alias extra: tail.data
        signal picked(string c)
        Layout.fillWidth: true
        Layout.leftMargin: 18; Layout.rightMargin: 18
        spacing: 8
        opacity: enabled ? 1 : 0.4
        Repeater {
            model: sw.colors
            AbstractButton {
                id: dot
                required property string modelData
                readonly property bool on: sw.current.toUpperCase() === modelData.toUpperCase()
                implicitWidth: 30; implicitHeight: 30
                hoverEnabled: true
                Accessible.name: modelData
                Accessible.role: Accessible.RadioButton
                Accessible.checked: on
                onClicked: sw.picked(modelData)
                background: Rectangle {
                    radius: 15
                    color: dot.modelData
                    border.width: dot.on ? 3 : 1
                    border.color: dot.on ? Theme.accent : dot.hovered ? Theme.dim : Theme.line
                    Rectangle {       // a ring between, so white on white still shows the pick
                        visible: dot.on
                        anchors.fill: parent; anchors.margins: 3
                        radius: width / 2; color: "transparent"
                        border.width: 1.5; border.color: Theme.side
                    }
                }
            }
        }
        Row { id: tail; spacing: 8 }
    }

    component Chip: AbstractButton {
        id: chip
        property bool on: false
        property bool bold: false
        property bool removable: false
        property string iconName: ""
        signal remove()
        implicitWidth: chipRow.implicitWidth + 24; implicitHeight: 30
        hoverEnabled: true
        Accessible.name: text
        Accessible.role: Accessible.RadioButton
        Accessible.checked: on
        background: Rectangle {
            radius: 15
            color: chip.on ? Theme.accentSoft : chip.hovered ? Theme.hover : "transparent"
            border.width: 1; border.color: chip.on ? Qt.alpha(Theme.accent, 0.6) : Theme.line
        }
        contentItem: Item {
            Row {
                id: chipRow
                anchors.centerIn: parent
                spacing: 5
                Icon { visible: chip.iconName !== ""; name: chip.iconName; size: 13; color: Theme.accent; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    text: chip.text
                    anchors.verticalCenter: parent.verticalCenter
                    font.family: Theme.font; font.pixelSize: 12
                    font.weight: chip.on || chip.bold ? Font.Bold : Font.Normal
                    color: chip.on ? Theme.accent : Theme.text
                }
                AbstractButton {       // delete one of yours
                    visible: chip.removable && chip.hovered
                    width: 14; height: 14
                    anchors.verticalCenter: parent.verticalCenter
                    Accessible.name: qsTr("Delete %1").arg(chip.text)
                    onClicked: chip.remove()
                    contentItem: Icon { name: "close"; size: 12; color: Theme.dim }
                    background: Item {}
                }
            }
        }
    }
}
