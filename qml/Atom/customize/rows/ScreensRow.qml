pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."
import "../../look"

// The screens as they stand on the desk: press one and its wallpaper colours everything that isn't on one screen alone.
SettingRow {
    id: row
    readonly property var list: row.c.screens
    readonly property real x0: Math.min(...row.list.map(s => s.x)); readonly property real y0: Math.min(...row.list.map(s => s.y))
    readonly property real across: Math.max(...row.list.map(s => s.x + s.w)) - row.x0
    readonly property real down: Math.max(...row.list.map(s => s.y + s.h)) - row.y0
    readonly property real by: Math.min(row.width / row.across, row.ui.d(170) / row.down)
    Item {
        width: row.width; height: Math.round(row.down * row.by) + row.ui.d(8)
        Repeater {
            model: row.list
            Press {
                id: scr
                required property var modelData
                ui: row.ui
                on: modelData.lead === true
                label: modelData.label
                line: on ? "This one leads: its wallpaper colours apps, icons and the keyboards." : "Have " + modelData.label + " lead: apps, icons and the keyboards take its colours."
                x: (row.width - row.across * row.by) / 2 + (modelData.x - row.x0) * row.by + 2; y: (modelData.y - row.y0) * row.by + 2
                width: modelData.w * row.by - 4; height: modelData.h * row.by - 4
                radius: row.ui.d(9)
                onPressed: if (!on) row.host.run("lead", modelData.id)
                RoundImage { anchors.fill: parent; radius: scr.radius; shadow: false; source: row.c.model.pic(scr.modelData.thumb); fill: row.ui.g1 }
                Rectangle { anchors { fill: parent; margins: scr.on ? -row.ui.d(2.5) : 0 } radius: scr.radius + (scr.on ? row.ui.d(2.5) : 0); color: "transparent"; border { width: scr.on ? row.ui.d(2.5) : 1; color: scr.on ? row.ui.lens : row.ui.rim } }
                Rectangle { anchors.centerIn: parent; width: Math.min(parent.width - 6, tag.implicitWidth + row.ui.d(16)); height: row.ui.d(26); radius: height / 2; color: C.alpha(row.ui.pal.surfaceLowest, 0.78); Label { id: tag; anchors.centerIn: parent; ui: row.ui; size: 13; weight: Font.DemiBold; text: scr.modelData.label; width: Math.min(implicitWidth, scr.width - row.ui.d(10)) } }
            }
        }
    }
}
