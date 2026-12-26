pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."
import "../../panels/parts"

// The Control Center's switches: which show, and in what order.
SettingRow {
    id: row
    readonly property var hidden: row.c.get("control.hidden") || []
    readonly property var sorted: {
        const order = row.c.get("control.order") || [], all = row.c.things("switch"), at = t => { const i = order.indexOf(t.key); return i < 0 ? 1000 + (t.order || 500) : i }
        return all.filter(t => t.wide).concat(all.filter(t => !t.wide).sort((a, b) => at(a) - at(b)))
    }
    function move(t, by) {
        const keys = row.sorted.filter(x => !x.wide).map(x => x.key), i = keys.indexOf(t.key), to = i + by
        if (i < 0 || to < 0 || to >= keys.length) return
        keys.splice(i, 1); keys.splice(to, 0, t.key)
        row.c.set("control.order", keys)
    }
    Column {
        width: row.width
        spacing: row.ui.d(6)
        Repeater {
            model: row.sorted
            Press {
                id: one
                required property var modelData
                readonly property bool shows: row.hidden.indexOf(modelData.key) < 0
                ui: row.ui
                width: row.width; height: row.ui.d(50)
                radius: row.ui.d(15)
                label: modelData.name
                line: modelData.wide ? modelData.line : modelData.line + " Left and Right move it."
                stopKind: modelData.wide ? "button" : "level"
                function stepBy(n) { row.move(modelData, n) }
                Accessible.role: Accessible.CheckBox
                Accessible.checked: shows
                onPressed: row.c.set("control.hidden", shows ? row.hidden.concat([modelData.key]) : row.hidden.filter(k => k !== modelData.key))
                Rectangle { anchors.fill: parent; radius: one.radius; color: one.lit ? row.ui.g2 : row.ui.g1 }
                Sym { id: sign; anchors { left: parent.left; leftMargin: row.ui.d(16); verticalCenter: parent.verticalCenter } ui: row.ui; text: one.modelData.icon || "toggle_on"; opacity: one.shows ? 1 : 0.5 }
                Label { anchors { left: sign.right; leftMargin: row.ui.d(12); right: arrows.left; verticalCenter: parent.verticalCenter } ui: row.ui; weight: Font.DemiBold; dim: !one.shows; text: one.modelData.name }
                Row {
                    id: arrows
                    anchors { right: tog.left; rightMargin: row.ui.d(8); verticalCenter: parent.verticalCenter }
                    visible: !one.modelData.wide
                    PushChip { ui: row.ui; focusStop: false; quiet: true; high: 32; symbol: 19; icon: "keyboard_arrow_up"; label: "Up"; line: "One place up."; onPressed: row.move(one.modelData, -1) }
                    PushChip { ui: row.ui; focusStop: false; quiet: true; high: 32; symbol: 19; icon: "keyboard_arrow_down"; label: "Down"; line: "One place down."; onPressed: row.move(one.modelData, 1) }
                }
                Toggle { id: tog; anchors { right: parent.right; rightMargin: row.ui.d(14); verticalCenter: parent.verticalCenter } pal: row.ui.pal; ui: row.ui.k * 1.16; on: one.shows }
            }
        }
    }
}
