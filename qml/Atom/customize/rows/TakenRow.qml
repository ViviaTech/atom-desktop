pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."

// What the picture has in it, to take one for the setting at `path`.
SettingRow {
    id: row
    readonly property var of: {
        const v = row.host.shownPal.values || {}, seen = {}
        return ["primary", "secondary", "tertiary", "primary_container", "secondary_container", "tertiary_container", "surface_highest", "outline"].filter(k => v[k] && !seen[v[k]] && (seen[v[k]] = true)).map(k => [k.replace("_", " "), String(v[k])])
    }
    Flow {
        width: row.width
        spacing: row.ui.d(12)
        Repeater {
            model: row.of
            Press {
                id: dot
                required property var modelData
                ui: row.ui
                on: String(row.is).toLowerCase() === modelData[1].toLowerCase()
                label: modelData[0] + ", from the picture"
                line: modelData[1].toUpperCase() + "."
                width: row.ui.d(46); height: width; radius: width / 2
                onPressed: row.give(modelData[1])
                Rectangle { anchors.fill: parent; radius: width / 2; color: "transparent"; border { width: dot.on ? row.ui.d(2.5) : 0; color: row.ui.lens } }
                Rectangle { anchors.centerIn: parent; width: row.ui.d(dot.on ? 35 : dot.lit ? 44 : 40); height: width; radius: width / 2; color: dot.modelData[1]; border { width: 1; color: C.alpha(row.ui.ink, 0.25) } Behavior on width { NumberAnimation { duration: Tokens.fast } } }
            }
        }
    }
}
