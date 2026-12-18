pragma ComponentBehavior: Bound
import QtQuick
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PC3
import org.kde.draganddrop as DragDrop
import org.kde.kirigami as Kirigami
import Atom
import "model.js" as M
import "geometry.js" as G

// One Atom Bar (docs/taskbar/README.md): a Plasma panel's widgets as islands. It owns the structure (zones ->
// islands -> items + the stash, model.js, saved in the container's config), places every widget (geometry.js)
// and keeps KDE's AppletOrder in step. The container package (plasmoids/com.viviatech.bar) only connects it to
// Plasma. Styles, the editor and the bridge to Plasma's panel settings come in later phases (LEDGER.md).
Item {
    id: bar
    required property Item container           // the ContainmentItem
    required property QtObject applet           // its Plasmoid: the Plasma::Containment

    readonly property bool horizontal: bar.applet.formFactor !== PlasmaCore.Types.Vertical
    readonly property bool rtl: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property real thickness: bar.horizontal ? bar.height : bar.width
    readonly property real length: bar.horizontal ? bar.width : bar.height
    readonly property bool editing: !bar.applet.immutable && (bar.applet.userConfiguring
                                    || !!(bar.applet.containment && bar.applet.containment.corona && bar.applet.containment.corona.editMode))

    // the style's measures (P1.6 moves them to the style): gaps between islands and zones, padding inside an
    // island along and across the bar (across: only widgets that can't fill the area get it)
    property var metrics: ({ padAlong: 0, padAcross: 4, itemSpacing: 0, islandGap: 16, zoneGap: 16 })

    property var model: M.empty()               // the structure
    property var geo: ({ islands: {}, items: {}, natural: 0, fits: true })
    readonly property real naturalLength: bar.geo.natural
    // a bar with islands at its end or centre, or a widget that fills, wants its whole length
    readonly property bool fillsLength: bar.model.zones.center.length > 0 || bar.model.zones.end.length > 0 || bar.anyFill
    property bool anyFill: false

    // ---- the widgets ----
    property var slots: ({})                    // applet id -> its AppletSlot
    ListModel { id: slotModel }                 // {appletId, appletItem}
    Repeater {
        model: slotModel
        delegate: AppletSlot {
            host: bar
        }
    }
    function slotReady(s) { bar.slots[s.appletId] = s; bar.relayout() }
    function slotGone(s) { if (bar.slots[s.appletId] === s) delete bar.slots[s.appletId]; bar.relayout() }

    function appletIds() {
        return Array.prototype.map.call(bar.applet.applets, a => a.id)
    }
    function hasSlot(id) {
        for (let i = 0; i < slotModel.count; i++)
            if (slotModel.get(i).appletId === id)
                return true
        return false
    }
    function addSlot(a) {
        const item = bar.container.itemFor(a)
        if (!item || bar.hasSlot(a.id))
            return
        slotModel.append({ appletId: a.id, appletItem: item })
    }

    // ---- the structure: load, keep, save ----
    property bool restored: false
    function restore() {
        const ids = bar.appletIds()
        let l = M.parse(bar.applet.configuration.Layout)
        if (!l)
            l = M.fromOrder(String(bar.applet.configuration.AppletOrder || "").split(";"), ids)
        bar.model = M.reconcile(l, ids).layout
        for (const a of bar.applet.applets)
            bar.addSlot(a)
        bar.restored = true
        bar.save()
    }
    function save() {
        if (!bar.restored)
            return
        const layout = M.stringify(bar.model)
        const order = M.flat(bar.model).join(";")
        if (bar.applet.configuration.Layout !== layout || bar.applet.configuration.AppletOrder !== order) {
            bar.applet.configuration.Layout = layout
            bar.applet.configuration.AppletOrder = order
            bar.applet.configuration.writeConfig()
        }
        bar.relayout()
    }
    function setModel(l) {
        bar.model = l
        bar.save()
    }

    // where a point on the bar (bar coordinates) would put a new widget: into the island under it, or a new island
    // next to the nearest one, or a new island at the end of the start zone on an empty bar
    function placeAt(x, y) {
        let along = bar.horizontal ? x : y
        if (bar.rtl && bar.horizontal)
            along = bar.length - along
        let best = null
        for (const z of M.ZONES) {
            const list = bar.model.zones[z]
            for (let i = 0; i < list.length; i++) {
                const g = bar.geo.islands[list[i].id]
                if (!g || g.len <= 0)
                    continue
                const pos = bar.rtl && bar.horizontal ? bar.length - g.pos - g.len : g.pos
                const d = along < pos ? pos - along : along > pos + g.len ? along - pos - g.len : 0
                if (!best || d < best.d)
                    best = { d: d, zone: z, island: i, pos: pos, len: g.len }
            }
        }
        if (!best)
            return { zone: "start", newIsland: -1 }
        if (best.d > 0)
            return { zone: best.zone, newIsland: along < best.pos ? best.island : best.island + 1 }
        const items = bar.model.zones[best.zone][best.island].items
        let k = 0
        for (const a of items) {
            const g = bar.geo.items[a]
            if (!g || g.len <= 0) { k++; continue }
            const mid = (bar.rtl && bar.horizontal ? bar.length - g.pos - g.len : g.pos) + g.len / 2
            if (along > mid)
                k++
        }
        return { zone: best.zone, island: best.island, index: k }
    }

    // ---- Plasma's events ----
    function appletAdded(a, geometry) {
        if (!bar.restored)
            return
        if (!M.locate(bar.model, a.id)) {
            // (back from an undone removal: where it was; dropped: where it was dropped; else a new island)
            let at = a.atomPlaceBeforeDeletion || null
            if (at)
                delete a.atomPlaceBeforeDeletion
            else if (geometry && geometry.x >= 0 && geometry.y >= 0 && (geometry.x > 0 || geometry.y > 0))
                at = bar.placeAt(geometry.x, geometry.y)
            bar.model = M.insert(bar.model, a.id, at)
        }
        bar.addSlot(a)
        bar.save()
    }
    function appletRemoved(a) {
        const where = M.locate(bar.model, a.id)
        if (where)
            a.atomPlaceBeforeDeletion = where.stash ? { stash: true } : where
        for (let i = 0; i < slotModel.count; i++)
            if (slotModel.get(i).appletId === a.id) { slotModel.remove(i); break }
        bar.setModel(M.remove(bar.model, a.id))
    }
    function reorderApplets(order) {
        bar.setModel(M.reorder(bar.model, order))
    }

    // ---- layout ----
    property bool layoutQueued: false
    function relayout() {
        if (bar.layoutQueued)
            return
        bar.layoutQueued = true
        Qt.callLater(bar.doLayout)
    }
    function doLayout() {
        bar.layoutQueued = false
        const zones = {}
        let fill = false
        for (const z of M.ZONES) {
            zones[z] = bar.model.zones[z].map(isl => ({
                id: isl.id,
                items: isl.items.map(a => {
                    const s = bar.slots[a]
                    const h = s ? s.hints() : { id: a, min: 0, pref: 0, max: 0, fill: false, visible: false }
                    if (h.fill && h.visible)
                        fill = true
                    return h
                })
            }))
        }
        bar.anyFill = fill
        bar.geo = G.place({ length: bar.length, zones: zones, metrics: bar.metrics, rtl: bar.rtl && bar.horizontal })
        if (Shell.debug)
            console.warn("ATOM bar", bar.applet.id, JSON.stringify(bar.report()))
    }
    onWidthChanged: bar.relayout()
    Connections {                               // (tests turn the log on after the bar has laid out)
        target: Shell
        function onDebugChanged() { bar.relayout() }
    }
    onHeightChanged: bar.relayout()
    onHorizontalChanged: bar.relayout()
    onMetricsChanged: bar.relayout()

    // what nested tests read (Shell.debug): the islands and each widget's plugin and rect
    function report() {
        const out = { length: Math.round(bar.length), thickness: Math.round(bar.thickness), horizontal: bar.horizontal,
                      natural: Math.round(bar.geo.natural), background: bar.applet.backgroundHints, islands: [] }
        for (const z of M.ZONES) {
            for (const isl of bar.model.zones[z]) {
                const g = bar.geo.islands[isl.id] || { pos: 0, len: 0 }
                out.islands.push({ id: isl.id, zone: z, pos: Math.round(g.pos), len: Math.round(g.len),
                                   items: isl.items.map(a => {
                                       const s = bar.slots[a]
                                       return [a, s && s.applet ? s.applet.pluginName : "?", Math.round(s ? s.x : 0), Math.round(s ? s.y : 0),
                                               Math.round(s ? s.width : 0), Math.round(s ? s.height : 0)]
                                   }) })
            }
        }
        out.stash = bar.model.stash
        return out
    }

    // ---- drops from the widget explorer (and any widget dragged in) ----
    DragDrop.DropArea {
        anchors.fill: parent
        enabled: !bar.applet.immutable
        onDrop: event => {
            bar.container.processMimeData(event.mimeData, event.x, event.y)
            event.accept(event.proposedAction)
        }
    }

    // Plasma's global edit mode: a click on the bar opens the panel's settings (Atom's editor replaces this in P4)
    MouseArea {
        anchors.fill: parent
        visible: bar.editing && !bar.applet.userConfiguring
        hoverEnabled: true
        onClicked: bar.applet.internalAction("configure").trigger()
        Rectangle {
            anchors.fill: parent
            color: Kirigami.Theme.highlightColor
            opacity: parent.containsMouse ? 0.35 : 0
        }
    }

    // an empty bar offers KDE's widget explorer
    PC3.ToolButton {
        anchors.centerIn: parent
        visible: bar.restored && slotModel.count === 0
        icon.name: "list-add-symbolic"
        text: bar.horizontal ? "Add Widgets…" : ""
        onClicked: bar.applet.internalAction("add widgets").trigger()
    }

    Component.onCompleted: Qt.callLater(bar.restore)
}
