pragma ComponentBehavior: Bound
import QtQuick
import Rice
import "places/rows.js" as R

// The rows of a sheet, from its groups ([{ id, name, rows: [spec] }], places/). A row is told by its key, so it lives on, with its focus and
// the hand on it, while the values change; only what comes or goes is made or taken away. A row is drawn by rows/<its kind>Row.qml. Switches
// and sliders stand two to a line, where one has a neighbour of its kind.
Flow {
    id: list
    required property Ui ui
    required property Here c
    required property var host
    property var groups: []
    property var specs: ({})                    // key -> spec
    spacing: ui.d(18)

    readonly property var kinds: ({ "switch": "Switch", choice: "Choice", number: "Number", colour: "Colour", text: "Text", font: "Font", hour: "Hour" })
    readonly property var pairs: ({ Switch: "Switch", Number: "Slide", Hour: "Slide" })
    function kindOf(spec) { return spec.t !== "option" ? spec.t : list.kinds[(spec.option || list.c.option(spec.path) || {}).kind] || "" }
    onGroupsChanged: list.sync()
    Component.onCompleted: list.sync()
    function sync() {
        const want = [], specs = {}
        const all = (list.groups || []).map(g => ({ g: g, rows: (g.rows || []).filter(r => r && list.kindOf(r)) })).filter(x => x.rows.length)
        // (where some of it is one screen's, what isn't says so)
        const mixed = list.c.many && all.some(x => R.mine(list.c, x.g)) && all.some(x => !R.mine(list.c, x.g))
        for (const { g, rows } of all) {
            const scope = mixed && !R.mine(list.c, g) && rows.some(r => r.path) ? "Every screen" : ""
            if (g.name || scope || want.length) { want.push("title " + g.id); specs["title " + g.id] = { t: "Title", name: g.name, scope: scope, first: want.length === 1 } }
            const half = rows.map(r => r.wide || r.note ? "" : list.pairs[list.kindOf(r)] || "")
            for (let i = 0; i < rows.length;) {              // (a run of the same kind: two and two, the last odd one alone)
                let n = 1
                while (half[i] && half[i + n] === half[i]) n++
                rows.slice(i, i + n).forEach((r, at) => {
                    const k = g.id + " " + (r.key || r.path || r.t)
                    if (!specs[k]) want.push(k)
                    specs[k] = Object.assign({ half: !!half[i] && n > 1 && !(n % 2 && at === n - 1) }, r)
                })
                i += n
            }
        }
        list.specs = specs
        keys.sync(want)
    }
    KeyedList { id: keys }
    // the row somebody looked for: it lights up a moment
    property string lit: ""
    Timer { id: glow; interval: 1100; onTriggered: list.lit = "" }
    function light(key) { list.lit = key; glow.restart() }
    function at(key) { for (let i = 0; i < all.count; i++) { const one = all.itemAt(i); if (one && one.key === key) return one } return null }
    // the row whose key ends in one of `names`, once it's there
    function find(names) { for (let i = 0; i < all.count; i++) { const one = all.itemAt(i); if (one && names.some(n => one.key.endsWith(" " + n))) return one } return null }
    Repeater {
        id: all
        model: keys
        Loader {
            id: one
            required property string key
            readonly property var spec: list.specs[one.key] || null
            readonly property string kind: one.spec ? list.kindOf(one.spec) : ""
            width: one.last.half ? Math.floor((list.width - list.spacing) / 2) : list.width
            property var last: ({})             // (a row that goes keeps what it showed)
            onSpecChanged: if (one.spec) one.last = one.spec
            onKindChanged: if (one.kind) one.make()
            Component.onCompleted: { if (one.spec) one.last = one.spec; one.make() }
            property string made: ""
            Rectangle {
                z: -1
                anchors { fill: parent; margins: -list.ui.d(9) }
                radius: list.ui.d(18)
                color: C.alpha(list.ui.pal.primary, 0.34)
                opacity: list.lit !== "" && list.lit === one.key ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { NumberAnimation { duration: Tokens.ms(list.lit ? 200 : 900); easing.type: Easing.OutCubic } }
            }
            function make() {
                if (!one.kind || one.made === one.kind) return
                one.made = one.kind
                one.setSource("rows/" + one.kind + "Row.qml", { ui: list.ui, c: list.c, host: list.host, spec: one.last })
            }
            onLoaded: one.item.spec = Qt.binding(() => one.last)
            onStatusChanged: if (one.status === Loader.Error) console.warn("Atom customize: no row for", one.kind)
        }
    }
}
