pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."

// One of a few: side by side on a plate where they fit; else its name with what it is now beside it, which opens the list.
SettingRow {
    id: row
    readonly property var answers: row.spec.of || c.answers(row.option)
    readonly property real each: (row.width - row.ui.d(6)) / Math.max(1, row.answers.length)
    // (as wide as the longest needs)
    TextMetrics { id: wide; font { family: Tokens.font.ui; pixelSize: row.ui.d(15); weight: Font.DemiBold } text: row.answers.reduce((l, a) => a[1].length > l.length ? a[1] : l, "") }
    readonly property bool fits: row.answers.length > 0 && row.answers.length < 6 && wide.advanceWidth + row.ui.d(16) <= row.each
    readonly property var now: row.answers.find(a => a[0] === row.is) || null
    function pick(from) { row.host.menu({ from: from, wide: from.width, items: row.answers.map(a => ({ name: a[1], line: a[2] || row.line, on: a[0] === row.is, act: () => row.give(a[0]) })) }) }

    Rectangle {
        y: head.height
        width: row.width
        height: row.fits ? row.ui.d(43) : 0
        visible: row.fits
        radius: row.ui.d(15)
        color: row.ui.g1
        Rectangle {
            readonly property int at: row.answers.findIndex(a => a[0] === row.is)
            visible: at >= 0
            x: row.ui.d(3) + Math.max(0, at) * row.each; y: row.ui.d(3)
            width: row.each; height: parent.height - row.ui.d(6)
            radius: row.ui.d(12)
            color: row.ui.lens
            Behavior on x { NumberAnimation { duration: Tokens.base; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: Tokens.base } }
        }
        Row {
            x: row.ui.d(3); y: row.ui.d(3)
            Repeater {
                model: row.fits ? row.answers : []
                Press {
                    id: one
                    required property var modelData
                    ui: row.ui
                    on: modelData[0] === row.is
                    label: (row.name ? row.name + ": " : "") + modelData[1]
                    line: modelData[2] || row.line
                    Accessible.role: Accessible.RadioButton
                    Accessible.checked: on
                    width: row.each; height: row.ui.d(37)
                    radius: row.ui.d(12)
                    ringGap: 2
                    onPressed: row.give(modelData[0])
                    Rectangle { anchors.fill: parent; radius: one.radius; visible: !one.on; color: one.lit ? row.ui.g1 : "transparent"; Behavior on color { ColorAnimation { duration: Tokens.fast } } }
                    Label { anchors.centerIn: parent; ui: row.ui; weight: Font.DemiBold; text: one.modelData[1]; color: one.on ? row.ui.lensInk : one.lit ? row.ui.ink : row.ui.dim; Behavior on color { ColorAnimation { duration: Tokens.base } } }
                }
            }
        }
    }
    RowHead { id: head; visible: row.fits && row.name !== "" && !row.spec.again; row: row }
    Item {
        visible: !row.fits
        width: row.width; height: row.fits ? 0 : row.ui.d(44)
        readonly property bool named: row.name !== "" && !row.spec.again
        Label { id: name; visible: parent.named; anchors.verticalCenter: parent.verticalCenter; ui: row.ui; weight: Font.DemiBold; text: row.name; width: Math.min(implicitWidth, row.width / 2 - row.ui.d(30)) }
        Press {
            id: field
            anchors.right: parent.right
            ui: row.ui
            width: parent.named ? row.width / 2 - row.ui.d(9) : row.width; height: row.ui.d(44)
            radius: row.ui.d(15)
            label: (row.name ? row.name + ": " : "") + (row.now ? row.now[1] : "")
            stopLabel: row.name
            line: (row.now && row.now[2]) || row.line
            Accessible.role: Accessible.ComboBox
            onPressed: row.pick(field)
            Rectangle { anchors.fill: parent; radius: field.radius; color: field.lit ? row.ui.g2 : row.ui.g1; Behavior on color { ColorAnimation { duration: Tokens.fast } } }
            Label { anchors { left: parent.left; leftMargin: row.ui.d(15); right: more.left; rightMargin: row.ui.d(6); verticalCenter: parent.verticalCenter } ui: row.ui; weight: Font.DemiBold; text: row.now ? row.now[1] : row.spec.empty || "Choose" }
            Sym { id: more; anchors { right: parent.right; rightMargin: row.ui.d(10); verticalCenter: parent.verticalCenter } ui: row.ui; size: 20; text: "expand_more"; color: row.ui.dim }
        }
        BackDot { visible: parent.named && !row.usual; anchors { left: name.right; leftMargin: row.ui.d(3); verticalCenter: parent.verticalCenter } row: row }
    }
}
