import QtQuick
import Rice
import ".."

// A widget that was put away: it comes back as it was, or goes for good (a second press says so).
SettingRow {
    id: row
    property bool sure: false
    Timer { running: row.sure; interval: 4000; onTriggered: row.sure = false }
    Rectangle {
        width: row.width; height: row.ui.d(62)
        radius: row.ui.d(16)
        color: row.ui.g1
        Glyph { id: sign; anchors { left: parent.left; leftMargin: row.ui.d(16); verticalCenter: parent.verticalCenter } ui: row.ui; symbol: row.spec.symbol || ""; icon: row.spec.icon || "" }
        Label { anchors { left: sign.right; leftMargin: row.ui.d(13); right: acts.left; rightMargin: row.ui.d(10); verticalCenter: parent.verticalCenter } ui: row.ui; size: 15.5; weight: Font.DemiBold; text: row.name }
        Row {
            id: acts
            anchors { right: parent.right; rightMargin: row.ui.d(12); verticalCenter: parent.verticalCenter }
            spacing: row.ui.d(6)
            PushChip { ui: row.ui; high: 36; symbol: 19; icon: "add"; text: "Put back"; line: "On an island of its own, as it was."; onPressed: row.host.run("putBack", row.spec.id) }
            PushChip { ui: row.ui; high: 36; symbol: 19; quiet: true; on: row.sure; icon: "delete"; text: row.sure ? "For good?" : ""; label: row.sure ? "Remove " + row.name + " for good" : "Remove " + row.name; line: "It goes, and what you set of it with it."; onPressed: { if (row.sure) row.host.run("removeFromBar", row.spec.id); else row.sure = true } }
        }
    }
}
