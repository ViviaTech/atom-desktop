pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."

// What was changed, newest first: press one and all goes back to before it; its button takes back that one alone.
SettingRow {
    id: row
    readonly property var steps: row.c.steps.slice().reverse()
    function when(at) {
        const d = new Date(at * 1000), now = new Date(), day = Math.floor((new Date(now.getFullYear(), now.getMonth(), now.getDate()) - new Date(d.getFullYear(), d.getMonth(), d.getDate())) / 864e5)
        return (day < 1 ? "" : day === 1 ? "Yesterday " : Region.date(d, "ddd d MMM") + " ") + Region.time(d)
    }
    Column {
        width: row.width
        spacing: row.ui.d(6)
        Repeater {
            model: row.steps
            Press {
                id: one
                required property var modelData
                required property int index
                readonly property bool showing: one.lit || only.lit
                ui: row.ui
                width: row.width; height: row.ui.d(50)
                radius: row.ui.d(15)
                label: modelData.did
                line: index ? "Goes back to before this: it and the " + index + (index > 1 ? " changes" : " change") + " after it." : "Takes this back."
                stopLead: only.visible ? only.x : 0
                onPressed: row.host.run("undo", modelData.id)
                Rectangle { anchors.fill: parent; radius: one.radius; color: one.showing ? row.ui.g2 : row.ui.g1; Behavior on color { ColorAnimation { duration: Tokens.fast } } }
                Label { anchors { left: parent.left; leftMargin: row.ui.d(16); right: at.left; rightMargin: row.ui.d(12); verticalCenter: parent.verticalCenter } ui: row.ui; weight: Font.DemiBold; text: one.modelData.did }
                Label { id: at; anchors { right: parent.right; rightMargin: row.ui.d(16); verticalCenter: parent.verticalCenter } ui: row.ui; dim: true; size: 14.5; text: one.showing ? "" : row.when(one.modelData.last || one.modelData.at) }
                Label { anchors { right: only.left; rightMargin: row.ui.d(12); verticalCenter: parent.verticalCenter } ui: row.ui; dim: true; size: 14.5; opacity: one.showing ? 1 : 0; text: one.index ? "Back to before it" : "Take it back" }
                PushChip {
                    id: only
                    anchors { right: parent.right; rightMargin: row.ui.d(8); verticalCenter: parent.verticalCenter }
                    ui: row.ui; high: 34; symbol: 18
                    icon: "filter_1"; text: "Only this one"; label: "Take back only: " + one.modelData.did
                    line: "What came after it stays as it is."
                    visible: one.index > 0
                    width: visible ? implicitWidth : 0
                    opacity: one.showing ? 1 : 0
                    onPressed: row.host.run("undoOnly", one.modelData.id)
                }
            }
        }
    }
}
