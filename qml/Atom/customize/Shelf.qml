pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice

// What could be on a layer and isn't, under its picture: press one and it comes on, or drag it where it should go. Two lines of them; the
// rest is a press away (`more`).
Item {
    id: shelf
    required property Ui ui
    required property Carry carry
    required property Item taker                // where one may be dropped (Carry.qml)
    property string name: ""
    property string hint: ""
    property var chips: []                      // [{ key, name, icon, symbol, from: whose it is, line, kind, id }]
    property string more: ""
    signal chosen(var chip)
    signal all()
    readonly property int lines: 2
    height: flow.y + flow.height
    onChipsChanged: keys.sync(shelf.chips.map(q => q.key))
    Component.onCompleted: keys.sync(shelf.chips.map(q => q.key))
    readonly property var of: { const out = {}; for (const q of shelf.chips) out[q.key] = q; return out }
    KeyedList { id: keys }

    Label { id: head; x: shelf.ui.d(4); ui: shelf.ui; size: 15.5; weight: Font.DemiBold; text: shelf.name }
    PushChip { id: rest; visible: shelf.more !== ""; anchors { right: parent.right; verticalCenter: head.verticalCenter } ui: shelf.ui; high: 32; symbol: 18; quiet: true; icon: "apps"; text: shelf.more; line: "Everything that could be here, by name."; onPressed: shelf.all() }
    Label { anchors { right: rest.visible ? rest.left : parent.right; rightMargin: shelf.ui.d(10); verticalCenter: head.verticalCenter } ui: shelf.ui; dim: true; size: 15; text: shelf.hint; width: Math.min(implicitWidth, parent.width - head.width - rest.width - shelf.ui.d(40)); horizontalAlignment: Text.AlignRight }
    Flow {
        id: flow
        y: shelf.ui.d(32)
        width: shelf.width
        height: Math.min(implicitHeight, shelf.lines * shelf.ui.d(46) + (shelf.lines - 1) * spacing)
        spacing: shelf.ui.d(8)
        Repeater {
            model: keys
            Press {
                id: one
                required property string key
                property var q: ({ name: "" })
                readonly property var now: shelf.of[one.key]
                onNowChanged: if (now) q = now
                Component.onCompleted: if (now) q = now
                ui: shelf.ui
                enabled: y + height <= flow.height + 1
                opacity: !enabled ? 0 : keys.keep === one.key ? 0.4 : 1
                width: row.width + shelf.ui.d(28); height: shelf.ui.d(46)
                radius: shelf.ui.d(14)
                label: q.name + (q.from ? ", " + q.from : "")
                line: q.line || ""
                drags: true
                onPressed: shelf.chosen(q)
                onLifted: at => { keys.keep = one.key; shelf.carry.lift({ kind: q.kind, id: q.id, name: q.name, icon: q.icon, symbol: q.symbol }, shelf.taker, at) }
                onMoved: at => shelf.carry.move(at)
                onDropped: at => { shelf.carry.drop(at); keys.keep = "" }
                onKept: { shelf.carry.cancel(); keys.keep = "" }
                Rectangle { anchors.fill: parent; radius: one.radius; color: one.lit ? shelf.ui.g2 : shelf.ui.g1; Behavior on color { ColorAnimation { duration: Tokens.fast } } }
                Row {
                    id: row
                    x: shelf.ui.d(14)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: shelf.ui.d(9)
                    Glyph { anchors.verticalCenter: parent.verticalCenter; ui: shelf.ui; size: 20; symbol: one.q.symbol || ""; icon: one.q.icon || "" }
                    Label { anchors.verticalCenter: parent.verticalCenter; ui: shelf.ui; size: 15; weight: Font.DemiBold; text: one.q.name }
                    Label { anchors.verticalCenter: parent.verticalCenter; visible: text !== ""; ui: shelf.ui; size: 14; dim: true; text: one.q.from || "" }
                }
            }
        }
    }
}
