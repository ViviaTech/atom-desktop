pragma ComponentBehavior: Bound
import QtQuick
import org.kde.kirigami as Kirigami
import Atom
import Rice
import ".."
import "../../panels/parts"

// An icon, from every one the icon set has, by name.
SettingRow {
    id: row
    property string sought: ""
    readonly property string worn: String(row.is || "")
    readonly property var found: { const w = row.sought.trim().toLowerCase().split(/\s+/).filter(x => x); return w.length ? row.c.icons.filter(n => w.every(x => n.toLowerCase().indexOf(x) >= 0)) : row.c.icons }
    Component.onCompleted: row.c.askIcons()
    RowHead { id: head; row: row; now: row.worn }
    Field {
        id: find
        y: head.height
        width: row.width
        pal: row.ui.pal; ui: row.ui.k * 1.1
        placeholder: row.c.icons.length ? "Find one of " + row.c.icons.length : "Looking for them…"
        onEdited: row.sought = text
        onCancelled: { text = ""; row.sought = "" }
    }
    GridView {
        id: grid
        y: find.y + find.height + row.ui.d(8)
        width: row.width + 1; height: row.ui.d(300)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        readonly property int across: 8
        cellWidth: Math.floor(width / across); cellHeight: cellWidth
        model: row.found
        reuseItems: true
        delegate: Press {
            id: one
            required property string modelData
            ui: row.ui
            on: modelData === row.worn
            width: grid.cellWidth - row.ui.d(4); height: width
            radius: row.ui.d(13)
            ringGap: 0
            label: modelData; line: modelData
            onPressed: row.give(modelData)
            Rectangle { anchors.fill: parent; radius: one.radius; color: one.on ? row.ui.g3 : one.lit ? row.ui.g2 : "transparent"; border { width: one.on ? row.ui.d(2) : 0; color: row.ui.lens } }
            Kirigami.Icon { anchors { fill: parent; margins: row.ui.d(12) } source: one.modelData; Kirigami.Theme.inherit: false; Kirigami.Theme.textColor: row.ui.ink }
        }
    }
}
