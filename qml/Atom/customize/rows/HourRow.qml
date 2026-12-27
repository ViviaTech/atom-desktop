import QtQuick
import Atom
import Rice
import ".."

// A time of the day ("07:30"), on a slider, a quarter of an hour at a time.
SettingRow {
    id: row
    readonly property int at: row.minutes(row.is)
    function minutes(t) { const m = /^(\d+):(\d+)$/.exec(String(t || "")); return m ? Number(m[1]) * 60 + Number(m[2]) : 0 }
    function text(n) { return String(Math.floor(n / 60)).padStart(2, "0") + ":" + String(n % 60).padStart(2, "0") }
    Slide {
        y: head.height
        width: row.width
        ui: row.ui
        label: row.name; line: row.line || "A quarter of an hour at a time."; now: head.now
        lo: 0; hi: 1425; step: 15
        value: row.at
        usual: row.option.default ? row.minutes(row.option.default) : undefined
        onMoved: v => row.give(row.text(v))
    }
    RowHead { id: head; row: row; now: row.c.text(row.option, row.is) }
}
