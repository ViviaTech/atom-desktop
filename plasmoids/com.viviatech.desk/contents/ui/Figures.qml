import QtQuick
import Rice

// What add-ons have on the desktop's clock (docs/ADDONS.md, "On the desktop's clock"), the same in its two windows. Each is
// handed what it has a property for: clockWindow, desk, hovered, and col, timeRow, anchorItem, whose places add up to its own.
// One with an `anchorItem` stands there: each on a digit of its own, `tops` in turn, then on a share of one.
Repeater {
    id: figs
    required property var clockWindow
    required property var desk
    required property Item column
    required property Item row
    required property list<Item> tops
    property bool hovered: false
    property bool ready: true
    property var standing: []
    function look() {
        const out = []
        for (let i = 0; i < count; i++) { const o = itemAt(i); if (o && o.item && "anchorItem" in o.item) out.push(o.modelData) }
        if (out.join() !== standing.join()) standing = out
    }
    delegate: Loader {
        id: one
        required property string modelData
        readonly property int turn: Math.max(0, figs.standing.indexOf(modelData))
        readonly property Item top_: figs.tops[turn % figs.tops.length]
        readonly property int share: Math.floor(turn / figs.tops.length)
        readonly property int sharers: Math.max(1, Math.ceil((figs.standing.length - turn % figs.tops.length) / figs.tops.length))
        readonly property Item spot: Item {
            x: one.top_.x + one.top_.width * one.share / one.sharers
            width: one.top_.width / one.sharers
        }
        anchors.fill: parent
        active: figs.ready
        source: Things.url(Things.get("figure", modelData))
        onLoaded: {
            const has = { clockWindow: () => figs.clockWindow, desk: () => figs.desk, col: () => figs.column, timeRow: () => figs.row, anchorItem: () => one.spot, hovered: () => figs.hovered }
            for (const k in has) if (k in item) item[k] = Qt.binding(has[k])
            figs.look()
        }
    }
    onItemRemoved: Qt.callLater(look)
}
