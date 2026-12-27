pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."

// The accents as they are, side by side: press one and it's changed by hand under them. `of` [[its setting, its name, what it's for]].
SettingRow {
    id: row
    property string open: ""                    // the setting of the one being changed
    readonly property var all: row.spec.of || []
    function shown(path) { return row.c.get(path) || row.c.accent(path.split(".").pop()) }
    Row {
        id: three
        width: row.width
        spacing: row.ui.d(10)
        Repeater {
            model: row.all
            Press {
                id: one
                required property var modelData
                readonly property color is: row.shown(one.modelData[0])
                readonly property color over: {
                    const palDark = row.ui.pal.light ? row.ui.pal.fg : row.ui.pal.surfaceLowest
                    const w = C.contrast("#ffffff", one.is), d = C.contrast(palDark, one.is)
                    if (Math.max(w, d) >= 4.5) return d > w ? palDark : "#ffffff"
                    return C.contrast("#000000", one.is) > w ? "#000000" : "#ffffff"
                }
                readonly property bool own: !!row.c.get(one.modelData[0])
                ui: row.ui
                on: row.open === modelData[0]
                width: (three.width - (row.all.length - 1) * three.spacing) / row.all.length; height: row.ui.d(84)
                radius: row.ui.d(18)
                label: modelData[1] + " accent"
                line: modelData[2] + (one.own ? " You chose this one." : "")
                onPressed: row.open = row.open === modelData[0] ? "" : modelData[0]
                Rectangle { visible: one.on; anchors { fill: parent; margins: -row.ui.d(4.5) } radius: one.radius + row.ui.d(4.5); color: "transparent"; border { width: row.ui.d(2.5); color: row.ui.lens } }
                Rectangle { anchors.fill: parent; radius: one.radius; color: one.is; border { width: 1; color: row.ui.rim } Behavior on color { ColorAnimation { duration: Tokens.base } } }
                Sym { visible: one.own; anchors { right: parent.right; top: parent.top; margins: row.ui.d(11) } ui: row.ui; size: 18; text: "edit"; color: one.over }
                Label { anchors { left: parent.left; leftMargin: row.ui.d(14); bottom: parent.bottom; bottomMargin: row.ui.d(12) } ui: row.ui; weight: Font.DemiBold; text: one.modelData[1]; color: one.over }
            }
        }
    }
    Loader {
        y: active ? three.height + row.ui.d(20) : 0
        active: row.open !== ""
        sourceComponent: ColourMix { width: row.width; ui: row.ui; lightness: false; shown: row.open ? row.shown(row.open) : "#808080"; onMade: hex => row.c.set(row.open, hex) }
    }
}
