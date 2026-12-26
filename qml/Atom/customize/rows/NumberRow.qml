import QtQuick
import Atom
import Rice
import ".."

// A number, on a slider. One that can be left to Atom ("auto") shows what that comes to, and goes back to it with the dot.
SettingRow {
    id: row
    readonly property var o: row.option
    readonly property real own: row.spec.own !== undefined ? row.spec.own : typeof row.o.default === "number" ? row.o.default : row.o.lo || 0
    readonly property bool byItself: row.is === "auto" || row.is === undefined
    RowHead { id: head; row: row; now: row.c.text(row.o, row.byItself ? row.own : row.is) }
    Slide {
        y: head.height
        width: row.width
        ui: row.ui
        label: row.name; line: row.line; now: head.now
        lo: row.o.lo ?? 0; hi: row.o.hi ?? 1; step: row.o.step ?? 0.05
        value: row.byItself ? row.own : row.is
        usual: row.own
        onMoved: v => row.o.auto && Math.abs(v - row.own) < row.o.step / 2 ? row.give("auto") : row.give(v)
    }
}
