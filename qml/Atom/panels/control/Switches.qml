import QtQuick
import Atom
import Rice
import "order.js" as Order

// The Control Center's switches: every one that's declared (Rice Things, the kind "switch"), each made from its own file
// (qml/Atom/ControlSwitch.qml), or, with none, its add-on's on and off. Which ones show and in what order is the person's: the
// settings control.order and control.hidden, arranged on the pencil's page.
Item {
    id: sw
    visible: false
    required property RicePalette pal
    property real ui: 1
    property string screenName: ""
    property string paged: ""                   // whose page is open
    signal asked(string key, bool open)         // one opens its page, or leaves it

    readonly property var declared: Things.all("switch").map((t, i) => [t, i]).sort((p, q) => p[0].order - q[0].order || p[1] - q[1]).map(p => p[0])
    readonly property string keys: JSON.stringify(declared.map(t => t.key))
    property var made: ({})                     // key -> its ControlSwitch
    Repeater {          // (by key: one that's declared anew, its add-on's settings saved, stays the same one)
        id: rep
        model: JSON.parse(sw.keys)
        delegate: Loader {
            id: one
            required property string modelData
            readonly property var thing: Things.get("switch", modelData) || ({})
            Component.onCompleted: {
                const url = Things.url(thing)
                setSource(url || Qt.resolvedUrl("../../switches/AddonSwitch.qml"),
                          { thing: thing, pal: sw.pal, ui: sw.ui, screenName: sw.screenName, live: Prefs.moduleEnabled(thing.addon), options: Prefs.optionsOf(thing) })
                if (!item || !item.press) { console.warn("Atom: the switch", modelData, "of", url, "doesn't work"); return }
                item.thing = Qt.binding(() => one.thing)
                item.ui = Qt.binding(() => sw.ui)
                item.live = Qt.binding(() => Prefs.moduleEnabled(one.thing.addon))
                item.options = Qt.binding(() => Prefs.optionsOf(one.thing))
                item.paged = Qt.binding(() => sw.paged === one.modelData)
            }
            Connections { target: one.item; ignoreUnknownSignals: true; function onAsked(open) { sw.asked(one.modelData, open) } }
        }
        onItemRemoved: Qt.callLater(sw.gather)
        onItemAdded: Qt.callLater(sw.gather)
    }
    Component.onCompleted: gather()
    function gather() {
        const out = {}
        for (let i = 0; i < rep.count; i++) { const l = rep.itemAt(i); if (l && l.item && l.item.press) out[l.modelData] = l.item }
        made = out
    }
    function enter(only) { for (const k of only || Object.keys(made)) if (made[k]) made[k].enter() }

    // ---- which show, in what order (what's just been arranged shows at once)
    property var want: null
    readonly property var kept: want || ({ order: Prefs.get("control.order"), hidden: Prefs.get("control.hidden") })
    readonly property var there: declared.filter(t => made[t.key])
    readonly property var order: Order.arrange(there.filter(t => !t.wide).map(t => t.key), kept.order, kept.hidden)      // [{ id, shown }]
    function worn(k) { return kept.hidden.indexOf(k) < 0 }
    // (as text: what's drawn stays the same item while only what it says changes)
    readonly property string wideKeys: JSON.stringify(there.filter(t => t.wide && worn(t.key)).map(t => t.key))
    readonly property string roundKeys: JSON.stringify(order.filter(e => made[e.id] && (made[e.id].must || (e.shown && made[e.id].here))).map(e => e.id))
    readonly property var wide: JSON.parse(wideKeys)
    readonly property var rounds: JSON.parse(roundKeys)

    // the arranging page's rows
    function rows() {
        const row = (t, shown, note) => ({ id: t.key, icon: made[t.key].icon, label: t.name, note: note, shown: shown, fixed: !!t.wide })
        return there.filter(t => t.wide).map((t, i) => row(t, worn(t.key), i === 0 ? "always first" : ""))
            .concat(order.map(e => row(there.find(t => t.key === e.id), e.shown, made[e.id].here ? "" : made[e.id].why)))
    }
    function arrange(change) {
        want = Object.assign({ order: order.map(e => e.id), hidden: kept.hidden }, change)
        soon.restart()
    }
    function show(k, on) { arrange({ hidden: Order.toggle(kept.hidden, k, on) }) }
    function fresh() { if (!soon.running) want = null }         // (the settings have it by now)
    Timer {
        id: soon
        interval: 600
        onTriggered: {
            const w = sw.want
            if (!w) return
            Prefs.put("control.order", w.order.length ? w.order : null)
            Prefs.put("control.hidden", w.hidden.length ? w.hidden : null)
        }
    }
}
