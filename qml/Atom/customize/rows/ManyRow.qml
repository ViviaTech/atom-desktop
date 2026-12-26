pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."

// Several that are each on or off, as tiles: `of` [{ path: the setting, icon, name, line }], `says` what on and off are called. `run`: what a press does
// besides (it gets the setting's path).
SettingRow {
    id: row
    readonly property var of: (row.spec.of || []).map(q => { const o = row.c.option(q.path) || {}; return Object.assign({ name: o.name, line: o.line, on: row.c.get(q.path) === true }, q) })
    readonly property var says: row.spec.says || ["on", "off"]
    readonly property int across: row.spec.across || 4
    RowHead { id: head; row: row; now: row.of.filter(q => q.on).length + " on" }
    Grid {
        id: grid
        y: head.height
        columns: row.across
        spacing: row.ui.d(8)
        readonly property real one: Math.floor((row.width - (row.across - 1) * spacing) / row.across)
        Repeater {
            model: row.of.length
            Press {
                id: one
                required property int index
                readonly property var q: row.of[one.index] || ({ name: "" })
                ui: row.ui
                on: q.on === true
                width: grid.one; height: row.ui.d(76)
                radius: row.ui.d(16)
                label: q.name
                line: q.name + ": " + row.says[q.on ? 0 : 1] + (q.line ? ". " + q.line : ".")
                Accessible.role: Accessible.CheckBox
                Accessible.checked: on
                onPressed: { const to = !q.on; row.c.set(q.path, to); if (row.spec.run) row.host.run(row.spec.run, q.path, to) }
                Tile { anchors.fill: parent; ui: row.ui; radius: one.radius; on: one.on; lit: one.lit; icon: one.q.icon || ""; name: one.q.name || "" }
            }
        }
    }
}
