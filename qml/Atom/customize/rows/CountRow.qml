import QtQuick
import Atom
import Rice
import ".."
import "../../panels/parts"

// A number with too many steps for a slider: one less, one more, or typed.
SettingRow {
    id: row
    readonly property var o: row.option
    readonly property real n: Number(row.value) || 0
    function put(v) { if (!isNaN(v)) row.set(Math.max(row.o.lo, Math.min(row.o.hi, v))) }
    RowHead { id: head; row: row; now: row.c.text(row.o, row.n) }
    Row {
        y: head.height
        spacing: row.ui.d(8)
        PushChip { ui: row.ui; icon: "remove"; label: "Less: " + row.name; line: row.line; enabled: row.n > row.o.lo; onPressed: row.put(row.n - row.o.step) }
        Field {
            id: field
            width: row.ui.d(130); height: row.ui.d(40)
            pal: row.ui.pal; ui: row.ui.k * 1.1
            placeholder: row.name
            readonly property string is: String(row.n)
            onIsChanged: if (!typing) text = is
            Component.onCompleted: text = is
            onEntered: { row.put(parseFloat(text.replace(",", "."))); text = is }
            onCancelled: text = is
        }
        PushChip { ui: row.ui; icon: "add"; label: "More: " + row.name; line: row.line; enabled: row.n < row.o.hi; onPressed: row.put(row.n + row.o.step) }
    }
}
