pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."

// Where a widget stands: by itself on a calm spot of each picture, or at one of nine places of the screen, which it keeps on every picture.
SettingRow {
    id: row
    readonly property bool auto: row.value === "auto" || !row.value
    readonly property string at: row.auto ? "" : (row.value.at || "")
    readonly property var rest: row.option.rest || ({})
    readonly property var box: { const s = row.c.stand, w = ((s && s.widgets) || []).find(x => x.id === row.spec.widget); return w && w.box && s.screen ? { x: w.box.x / s.screen.w, y: w.box.y / s.screen.h, w: w.box.w / s.screen.w, h: w.box.h / s.screen.h } : null }
    function cap(s) { return s ? s[0].toUpperCase() + s.slice(1) : "" }
    Row {
        y: head.height
        spacing: row.ui.d(14)
        Bare {
            id: pic
            host: row.host
            width: row.ui.d(340); height: Math.round(width * (row.c.shown.h || 9) / (row.c.shown.w || 16))
            veil: 0.2
            Rectangle {         // where it stands now
                visible: !!row.box
                x: row.box ? row.box.x * pic.width : 0; y: row.box ? row.box.y * pic.height : 0
                width: row.box ? row.box.w * pic.width : 0; height: row.box ? row.box.h * pic.height : 0
                radius: row.ui.d(6)
                color: C.alpha(row.ui.pal.primary, 0.42)
                border { width: 1; color: row.ui.pal.primary }
                Behavior on x { NumberAnimation { duration: Tokens.morph; easing.type: Easing.OutCubic } }
                Behavior on y { NumberAnimation { duration: Tokens.morph; easing.type: Easing.OutCubic } }
            }
            Repeater {
                model: Object.keys(row.rest)
                Press {
                    id: spot
                    required property string modelData
                    ui: row.ui
                    on: row.at === modelData
                    label: "Place: " + modelData
                    line: "It stays at the " + modelData + ", whatever the picture. Drag it on the desktop for anywhere else."
                    width: row.ui.d(34); height: width; radius: width / 2
                    readonly property real sx: modelData.indexOf("left") >= 0 ? 0 : modelData.indexOf("right") >= 0 ? 1 : 0.5
                    readonly property real sy: modelData.indexOf("top") >= 0 ? 0 : modelData.indexOf("bottom") >= 0 ? 1 : 0.5
                    x: row.ui.d(8) + sx * (pic.width - width - row.ui.d(16)); y: row.ui.d(6) + sy * (pic.height - height - row.ui.d(12))
                    ringGap: 0
                    onPressed: row.set({ at: modelData, x: row.rest[modelData][0], y: row.rest[modelData][1] })
                    Rectangle { anchors.centerIn: parent; width: row.ui.d(spot.on ? 18 : spot.lit ? 16 : 9); height: width; radius: width / 2; color: spot.on ? row.ui.lens : "#ffffff"; border { width: 1; color: Qt.rgba(0, 0, 0, 0.4) } Behavior on width { NumberAnimation { duration: Tokens.fast } } }
                }
            }
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            spacing: row.ui.d(8)
            PushChip { ui: row.ui; icon: "auto_awesome"; text: "Find a calm spot"; line: "In each picture, by itself."; on: row.auto; onPressed: row.set("auto") }
            PushChip { visible: row.c.pictured; ui: row.ui; icon: "open_with"; text: "Pick it up"; line: "It goes with the pointer: a click leaves it there. Or the arrows, then Enter; Esc puts it back."; onPressed: row.host.run("pickUp", ["widget", row.spec.widget]) }
        }
    }
    RowHead { id: head; row: row; now: row.auto ? "Automatic" : row.cap(row.at) }
}
