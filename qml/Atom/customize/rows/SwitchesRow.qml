pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."

// The Control Center's switches, as tiles: which show, and in what order. One is dragged to its place, or moved from its menu; those at the
// start have a place of their own there.
SettingRow {
    id: row
    readonly property var hidden: row.c.get("control.hidden") || []
    readonly property var sorted: {
        const order = row.c.get("control.order") || [], all = row.c.things("switch"), at = t => { const i = order.indexOf(t.key); return i < 0 ? 1000 + (t.order || 500) : i }
        return all.filter(t => t.wide).concat(all.filter(t => !t.wide).sort((a, b) => at(a) - at(b)))
    }
    readonly property int fixed: row.sorted.filter(t => t.wide).length
    function shows(t) { return row.hidden.indexOf(t.key) < 0 }
    function flip(t) { row.c.set("control.hidden", row.shows(t) ? row.hidden.concat([t.key]) : row.hidden.filter(k => k !== t.key)) }
    // `to`: its place among all of them
    function put(key, to) {
        const keys = row.sorted.filter(x => !x.wide).map(x => x.key), i = keys.indexOf(key), n = Math.max(0, Math.min(keys.length - 1, to - row.fixed))
        if (i < 0 || n === i) return
        keys.splice(i, 1); keys.splice(n, 0, key)
        row.c.set("control.order", keys)
    }
    onSortedChanged: tiles.sync(row.sorted.map(t => t.key))
    Component.onCompleted: tiles.sync(row.sorted.map(t => t.key))
    KeyedList { id: tiles }
    Item {
        id: grid
        readonly property int across: 4
        readonly property real gap: row.ui.d(8)
        readonly property real one: Math.floor((row.width - (across - 1) * gap) / across)
        readonly property real high: row.ui.d(76)
        property string held: ""                // the key of the one in hand, and the place it's over
        property int over: -1
        y: head.height
        width: row.width; height: Math.ceil(row.sorted.length / across) * (high + gap) - gap
        function placeAt(x, y) { return Math.max(row.fixed, Math.min(row.sorted.length - 1, Math.max(0, Math.min(across - 1, Math.floor(x / (one + gap)))) + across * Math.max(0, Math.floor(y / (high + gap))))) }
        Repeater {
            model: tiles
            Press {
                id: one
                required property string key
                readonly property var q: row.sorted.find(t => t.key === one.key) || ({ name: "", wide: true })
                readonly property int place: row.sorted.indexOf(one.q)
                // (the others make room for the one in hand)
                readonly property int shown: { const from = row.sorted.findIndex(t => t.key === grid.held); return from < 0 || one.key === grid.held ? one.place : one.place > from && one.place <= grid.over ? one.place - 1 : one.place < from && one.place >= grid.over ? one.place + 1 : one.place }
                readonly property bool mine: grid.held === one.key
                property point from: Qt.point(0, 0)         // (in hand: where it stood, where it was taken, where it is)
                property point taken: Qt.point(0, 0)
                property point spot: Qt.point(0, 0)
                drags: !one.q.wide
                onLifted: at => { one.from = Qt.point(one.x, one.y); one.spot = one.from; one.taken = at; grid.over = one.place; grid.held = one.key }
                onMoved: at => { one.spot = Qt.point(one.from.x + at.x - one.taken.x, one.from.y + at.y - one.taken.y); grid.over = grid.placeAt(one.spot.x + one.width / 2, one.spot.y + one.height / 2) }
                onDropped: { const to = grid.over; one.kept(); row.put(one.key, to) }
                onKept: { grid.held = ""; grid.over = -1 }
                ui: row.ui
                on: row.shows(one.q)
                width: grid.one; height: grid.high
                radius: row.ui.d(16)
                x: one.mine ? one.spot.x : Math.max(0, one.shown) % grid.across * (grid.one + grid.gap)
                y: one.mine ? one.spot.y : Math.floor(Math.max(0, one.shown) / grid.across) * (grid.high + grid.gap)
                z: one.mine ? 2 : 0
                scale: one.mine ? 1.05 : 1
                Behavior on x { enabled: !one.mine; NumberAnimation { duration: row.ui.ms(260); easing.type: Easing.OutCubic } }
                Behavior on y { enabled: !one.mine; NumberAnimation { duration: row.ui.ms(260); easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: Tokens.base } }
                label: q.name
                line: q.name + ": " + (one.on ? "shown" : "not shown") + (q.wide ? ". Its place is at the start." : ". Drag it to move it.")
                menus: false
                Accessible.role: Accessible.CheckBox
                Accessible.checked: on
                onPressed: row.flip(one.q)
                onAsked: row.host.menu({ from: one, name: one.q.name, items: [{ name: one.on ? "Don't show it" : "Show it", icon: one.on ? "visibility_off" : "visibility", act: () => row.flip(one.q) }].concat(one.q.wide ? [] :
                    [one.place > row.fixed && { name: "One place earlier", icon: "arrow_back", act: () => row.put(one.key, one.place - 1) }, one.place < row.sorted.length - 1 && { name: "One place later", icon: "arrow_forward", act: () => row.put(one.key, one.place + 1) }].filter(i => i)) })
                Tile { anchors.fill: parent; ui: row.ui; radius: one.radius; on: one.on; lit: one.lit || one.mine; icon: one.q.icon || "toggle_on"; name: one.q.name }
            }
        }
    }
    RowHead { id: head; row: row; now: row.sorted.filter(t => row.shows(t)).length + " on" }
}
