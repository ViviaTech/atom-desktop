pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."

// One of a few: side by side on a plate where they fit, else one after the other over as many lines as it takes.
SettingRow {
    id: row
    readonly property var answers: row.spec.of || c.answers(row.option)
    readonly property real each: (row.width - row.ui.d(8)) / Math.max(1, row.answers.length)
    // (as wide as the longest needs)
    TextMetrics { id: wide; font { family: Tokens.font.ui; pixelSize: row.ui.d(15); weight: Font.DemiBold } text: row.answers.reduce((l, a) => a[1].length > l.length ? a[1] : l, "") }
    readonly property bool fits: wide.advanceWidth + row.ui.d(18) <= row.each
    RowHead { id: head; row: row }
    Rectangle {
        y: head.height
        width: row.width
        height: row.fits ? row.ui.d(45) : 0
        visible: row.fits
        radius: row.ui.d(15)
        color: row.ui.g1
        Rectangle {
            readonly property int at: row.answers.findIndex(a => a[0] === row.is)
            visible: at >= 0
            x: row.ui.d(4) + Math.max(0, at) * row.each; y: row.ui.d(4)
            width: row.each; height: parent.height - row.ui.d(8)
            radius: row.ui.d(11)
            color: row.ui.lens
            Behavior on x { NumberAnimation { duration: Tokens.base; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: Tokens.base } }
        }
    }
    Flow {
        x: row.fits ? row.ui.d(4) : 0
        y: head.height + (row.fits ? row.ui.d(4) : 0)
        width: row.width - 2 * x + 1
        spacing: row.fits ? 0 : row.ui.d(7)
        Repeater {
            model: row.answers
            Press {
                id: one
                required property var modelData
                ui: row.ui
                on: modelData[0] === row.is
                label: row.name + ": " + modelData[1]
                line: modelData[2] || row.line
                Accessible.role: Accessible.RadioButton
                Accessible.checked: on
                width: row.fits ? row.each : words.implicitWidth + row.ui.d(30); height: row.ui.d(row.fits ? 37 : 38)
                radius: row.ui.d(11)
                ringGap: 2
                onPressed: row.give(modelData[0])
                Rectangle { anchors.fill: parent; radius: one.radius; visible: !row.fits || !one.on; color: !row.fits && one.on ? row.ui.lens : one.lit ? row.ui.g2 : row.fits ? "transparent" : row.ui.g1; Behavior on color { ColorAnimation { duration: Tokens.fast } } }
                Label { id: words; anchors.centerIn: parent; ui: row.ui; weight: Font.DemiBold; text: one.modelData[1]; color: one.on ? row.ui.lensInk : one.lit ? row.ui.ink : row.ui.dim; Behavior on color { ColorAnimation { duration: Tokens.base } } }
            }
        }
    }
}
