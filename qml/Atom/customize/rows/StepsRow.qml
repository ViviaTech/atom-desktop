pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."

// What was changed, newest first, when and on which screen: back to before one of them, or that one alone.
SettingRow {
    id: row
    readonly property var steps: row.c.steps.slice().reverse()
    function when(at) {
        const d = new Date(at * 1000), now = new Date(), day = Math.floor((new Date(now.getFullYear(), now.getMonth(), now.getDate()) - new Date(d.getFullYear(), d.getMonth(), d.getDate())) / 864e5)
        return (day < 1 ? "" : day === 1 ? "Yesterday " : Region.date(d, "ddd d MMM") + " ") + Region.time(d)
    }
    // "5 min ago, 4K"
    property date now: new Date()
    Timer { interval: 20000; repeat: true; running: row.visible; onTriggered: row.now = new Date() }
    function ago(at) { const m = Math.max(0, Math.round((row.now.getTime() / 1000 - at) / 60)); return m < 1 ? "Just now" : m < 60 ? m + " min ago" : row.when(at) }
    function where(s) { return !s.on || !row.c.many ? "" : s.on === "all" ? ", every screen" : ", " + ((row.c.screens.find(x => x.id === s.on || x.name === s.on) || {}).label || "a screen that isn't here") }
    Column {
        width: row.width
        spacing: row.ui.d(8)
        Repeater {
            model: row.steps
            Press {
                id: one
                required property var modelData
                required property int index
                ui: row.ui
                width: row.width; height: row.ui.d(64)
                radius: row.ui.d(16)
                label: modelData.did
                line: index ? "Back to how it was before this: takes back " + index + (index > 1 ? " later changes" : " later change") + " too." : "Back to how it was before this."
                stopLead: back.x
                onPressed: row.host.run("undo", modelData.id)
                Rectangle { anchors.fill: parent; radius: one.radius; color: one.lit ? row.ui.g2 : row.ui.g1; Behavior on color { ColorAnimation { duration: Tokens.fast } } }
                Column {
                    anchors { left: parent.left; leftMargin: row.ui.d(16); right: back.left; rightMargin: row.ui.d(12); verticalCenter: parent.verticalCenter }
                    spacing: row.ui.d(4)
                    Label { ui: row.ui; width: parent.width; weight: Font.DemiBold; text: one.modelData.did }
                    Label { ui: row.ui; width: parent.width; dim: true; text: row.ago(one.modelData.at) + row.where(one.modelData) }
                }
                PushChip {
                    id: back
                    anchors { right: only.visible ? only.left : parent.right; rightMargin: row.ui.d(only.visible ? 2 : 8); verticalCenter: parent.verticalCenter }
                    ui: row.ui; high: 38; symbol: 18; quiet: true; icon: "undo"
                    text: one.index ? "From here on" : "Take it back"; label: text + ": " + one.modelData.did; line: one.line
                    onPressed: row.host.run("undo", one.modelData.id)
                }
                PushChip {
                    id: only
                    anchors { right: parent.right; rightMargin: row.ui.d(8); verticalCenter: parent.verticalCenter }
                    ui: row.ui; high: 38; quiet: true
                    text: "Only this"; label: "Only this: " + one.modelData.did
                    line: "Takes back this one and keeps what came after."
                    visible: one.index > 0
                    onPressed: row.host.run("undoOnly", one.modelData.id)
                }
            }
        }
    }
}
