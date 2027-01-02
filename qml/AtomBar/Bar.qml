pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import QtCore
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PC3
import org.kde.draganddrop as DragDrop
import org.kde.kirigami as Kirigami
import Rice
import Atom
import Atom.Native
import AtomBar
import "model.js" as M
import "geometry.js" as G

// One Atom Bar (docs/taskbar/README.md): a Plasma panel's widgets as islands. It owns the structure (zones ->
// islands -> items + the stash, model.js, saved in the container's config), places every widget (geometry.js),
// keeps KDE's AppletOrder in step, and hosts the bar's STYLE: what gives the measures and draws the islands
// (BarStyle.qml; Atom's own in styles/<id>/, any other an add-on's: docs/ADDONS.md). The container package (plasmoids/com.viviatech.bar) only connects it to Plasma.
Item {
    id: bar
    required property Item container           // the ContainmentItem
    required property QtObject applet           // its Plasmoid: the Plasma::Containment

    // ---- where the bar is ----
    readonly property bool horizontal: bar.applet.formFactor !== PlasmaCore.Types.Vertical
    readonly property bool rtl: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property int edge: bar.applet.location             // PlasmaCore.Types.BottomEdge / TopEdge / LeftEdge / RightEdge
    // the same as a word, for Atom's looks (the styles, the Customize page): they never import Plasma's types (AGENTS.md)
    readonly property string edgeName: bar.edge === PlasmaCore.Types.TopEdge ? "top" : bar.edge === PlasmaCore.Types.LeftEdge ? "left"
                                     : bar.edge === PlasmaCore.Types.RightEdge ? "right" : "bottom"
    // the screen's edge is at the end of the cross axis for bottom and right bars (y = thickness, x = thickness)
    readonly property bool edgeAtEnd: bar.edge !== PlasmaCore.Types.TopEdge && bar.edge !== PlasmaCore.Types.LeftEdge
    readonly property real thickness: bar.horizontal ? bar.height : bar.width
    readonly property real length: bar.horizontal ? bar.width : bar.height
    // (Plasma's edit mode is on)
    readonly property bool editing: !bar.applet.immutable && (bar.applet.userConfiguring
                                    || !!(bar.applet.containment && bar.applet.containment.corona && bar.applet.containment.corona.editMode))
    // everything there is to set of this bar (Atom/customize/Page.qml): the one place, whatever asks for it
    function customize() { Shell.customize(["taskbar"], bar.screenName, bar.applet.id) }

    readonly property var win: bar.Window.window
    // the window's screen (the Screen attached property: a PanelView doesn't expose QWindow's screen to QML)
    readonly property string screenName: bar.win ? Screen.name : ""
    readonly property size screenSize: bar.win && Screen.width > 0 ? Qt.size(Screen.width, Screen.height)
                                                                   : Qt.size(Math.max(1, bar.width), Math.max(1, bar.height))
    // the bar's (0, 0) on its screen, logical px (materials cut their piece of the screen's field from it)
    property point origin: Qt.point(0, 0)
    property point scenePos: Qt.point(0, 0)     // ...and in its window
    function measureOrigin() {
        if (!bar.win)
            return
        const o = bar.mapToItem(null, 0, 0)
        if (o.x !== bar.scenePos.x || o.y !== bar.scenePos.y)
            bar.scenePos = Qt.point(o.x, o.y)
        const p = Qt.point(bar.win.x - Screen.virtualX + o.x, bar.win.y - Screen.virtualY + bar.pushed + o.y)
        if (p.x !== bar.origin.x || p.y !== bar.origin.y)
            bar.origin = p
    }
    Connections {
        target: bar.win
        function onXChanged() { bar.measureOrigin() }
        function onYChanged() { bar.measureOrigin() }
        function onWidthChanged() { bar.measureOrigin() }
        function onHeightChanged() { bar.measureOrigin() }
    }
    readonly property real pushed: Shell.pushedBy(bar.win, bar.screenName)     // (down, by the app drawer along the screen's top)
    onPushedChanged: bar.measureOrigin()
    onIslandInfoChanged: Shell.moved()
    onScreenNameChanged: bar.relayout()
    onOriginChanged: bar.relayout()             // (moved along its edge: is it in the screen's corners?)

    // it leaves when a window needs its place, or whenever the pointer isn't on it (Plasma's visibility)
    readonly property bool hides: !!bar.bridge && (bar.bridge.hiding === "autohide" || bar.bridge.hiding === "dodgewindows")
    // ...but it's there while the Customize page shows its screen: Plasma keeps a panel out that wants to be seen (one
    // that accepts input too, but that takes the keyboard from the page)
    readonly property bool lookedAt: bar.hides && Shell.looking && Shell.pictured === bar.screenName
    onLookedAtChanged: bar.applet.status = bar.lookedAt ? PlasmaCore.Types.RequiresAttentionStatus
        : Array.from(bar.applet.applets).reduce((most, a) => a.status !== PlasmaCore.Types.HiddenStatus && a.status > most ? a.status : most, PlasmaCore.Types.PassiveStatus)

    // ---- docked (README decision 4): the bar turns whole ONLY when a window overflows under it, an app is
    // maximized on its screen, or Krohnkite tiling is active with at least one non-minimized window on its screen
    // (never merely when a window touches the bar's edge). Plasma's Opacity setting overrides: Adaptive = those
    // rules, Opaque = always, Translucent = never. While the launcher or the power page has the screen (it minimizes
    // the screen's windows) the look holds, and lets go 320 ms after they leave.
    readonly property int opacityMode: bar.win && bar.win.opacityMode !== undefined ? bar.win.opacityMode : 0     // PanelView: 0 Adaptive, 1 Opaque, 2 Translucent
    readonly property bool plasmaOpaque: (bar.applet.containmentDisplayHints & PlasmaCore.Types.ContainmentPrefersOpaqueBackground) !== 0
    readonly property var globalRect: bar.win && bar.width > 0 && bar.height > 0
        ? { x: Screen.virtualX + bar.origin.x, y: Screen.virtualY + bar.origin.y, width: bar.width, height: bar.height }
        : null
    // on a side of the screen: panels and message cards stand beside it (Shell.sideBars)
    readonly property var sideRect: bar.globalRect && !bar.horizontal ? Object.assign({ screen: bar.screenName, edge: bar.edgeName }, bar.globalRect) : null
    onSideRectChanged: Shell.setSideBar(bar.applet.id, bar.sideRect)
    // the edge it has: the app drawer is never there
    readonly property var edgeInfo: bar.screenName ? { screen: bar.screenName, edge: bar.edgeName, room: bar.bridge && bar.bridge.hiding !== "none" ? 0 : Math.round(bar.thickness) } : null
    onEdgeInfoChanged: Shell.setBarEdge(bar.applet.id, bar.edgeInfo)
    readonly property string previewState: bar.screenName !== "" && Shell.looking && Shell.pictured === bar.screenName ? Shell.barPreview : ""
    readonly property bool overflowing: !!bar.globalRect && Windows.overflowsBar(bar.globalRect, bar.edgeName, 2)
    readonly property bool tiled: Windows.tiled[bar.screenName] === true
    readonly property bool docks: !bar.style || bar.style.docks
    readonly property bool windowTouches: bar.overflowing || Windows.maximized[bar.screenName] === true || bar.tiled
    readonly property bool touchedLive: bar.docks && (bar.previewState === "free" ? false
        : bar.previewState === "docked" ? bar.opacityMode !== 2
        : bar.windowTouches)
    readonly property bool dockedLive: bar.docks && (bar.previewState === "free" ? false
        : bar.previewState === "docked" ? bar.opacityMode !== 2
        : (bar.opacityMode === 1 || (bar.opacityMode === 0 && bar.windowTouches)))
    readonly property var stripInfo: (bar.pal && bar.pal.values && bar.pal.values._barStrip && bar.pal.values._barStrip[bar.edgeName])
        || ({ busy: 0.25, lum: bar.pal && bar.pal.light ? 0.75 : 0.12, spread: 0.08 })
    readonly property bool held: Shell.holdsScreen(bar.screenName)
    property bool holding: false
    Timer { id: letGo; interval: 320; onTriggered: { bar.holding = false; bar.docked = bar.dockedLive; bar.touched = bar.touchedLive } }
    onHeldChanged: {
        if (bar.held) {
            letGo.stop()
            bar.holding = true
        } else {
            letGo.restart()
        }
        if (Shell.debug)
            Qt.callLater(bar.logReport)
    }
    property bool docked: false
    property bool touched: false
    onDockedLiveChanged: if (!bar.holding || bar.previewState !== "") bar.docked = bar.dockedLive
    onTouchedLiveChanged: if (!bar.holding || bar.previewState !== "") bar.touched = bar.touchedLive
    onDockedChanged: bar.relayout()
    // 0 free .. 1 docked, eased (the old Colorizer morph: DOCK_MS 260, OutCubic): styles blend their looks on it
    property real dock: bar.docked ? 1 : 0
    Behavior on dock { NumberAnimation { duration: Tokens.ms(260); easing.type: Easing.OutCubic } }
    RicePalette {
        id: barPal
        output: bar.screenName
        live: Shell.barShown(bar.screenName) || Shell.pictured === bar.screenName || Shell.posed === bar.screenName
    }
    readonly property RicePalette pal: barPal

    // ---- the style ----
    readonly property string styleName: String(bar.applet.configuration.Style || "islands")
    property bool styleFailed: false
    onStyleNameChanged: bar.styleFailed = false
    function styleFallback() { if (styleLoader.status === Loader.Error) bar.styleFailed = true }
    // (Rice Things: an add-on's thing of the kind "style"; one that isn't there, or doesn't load: the islands)
    readonly property var styleAsked: Things.get("style", bar.styleName)
    readonly property bool styleGone: Things.ready && !bar.styleAsked
    onStyleGoneChanged: if (bar.styleGone) console.warn("Atom bar: there's no style \"" + bar.styleName + "\": using islands")
    readonly property var styleThing: (!bar.styleFailed && bar.styleAsked) || Things.get("style", "islands")
    readonly property string styleId: bar.styleThing.key
    readonly property url styleUrl: Things.url(bar.styleThing)
    readonly property var styleOptions: {
        try { return JSON.parse(String(bar.applet.configuration.StyleOptions || "{}")) || {} } catch (e) { return {} }
    }
    onStyleOptionsChanged: if (Shell.debug) Qt.callLater(bar.logReport)
    // the bar's own state on the Bus for `rice.py doctor` (atom/bar.py health(), topic "atombar:<id>"): the style it
    // runs, the one it asks for, whether that failed or isn't there, how many islands show; posted when one changes
    readonly property string healthKey: bar.styleName + "|" + (bar.style ? bar.styleId : "") + "|" + bar.styleFailed + "|" + bar.styleGone + "|" + islandModel.count
                                        + "|" + bar.screenName
    onHealthKeyChanged: Qt.callLater(bar.postHealth)
    function postHealth() {
        Bus.set("atombar:" + bar.applet.id, { style: bar.style ? bar.styleId : "", wanted: bar.styleName,
                                              failed: bar.styleFailed, gone: bar.styleGone, islands: islandModel.count, screen: bar.screenName })
    }
    Component.onDestruction: {
        Bus.set("atombar:" + bar.applet.id, null)
        Bars.remove(bar)
        Shell.setSideBar(bar.applet.id, null)
        Shell.setBarEdge(bar.applet.id, null)
    }
    Loader {
        id: styleLoader
        source: bar.styleUrl
        onStatusChanged: {
            if (status !== Loader.Error)
                return
            if (bar.styleId !== "islands")
                console.warn("Atom bar: the style \"" + bar.styleName + "\" didn't load (" + bar.styleUrl + "): using islands")
            // (later: a missing file fails while the source binding itself is being set, and turning to islands
            // there loops through styleId and leaves the bar with no style)
            Qt.callLater(bar.styleFallback)
        }
        onLoaded: {
            item.bar = bar
            item.options = Qt.binding(() => bar.styleOptions)
        }
    }
    readonly property BarStyle style: styleLoader.status === Loader.Ready ? styleLoader.item as BarStyle : null

    // the style's measures over the defaults (BarStyle.qml documents them)
    readonly property var defaultMetrics: ({ padAlong: 0, padAcross: 4, itemSpacing: 0, islandGap: 16, zoneGap: 16,
                                             insetFar: 0, insetNear: 0 })
    readonly property var metrics: Object.assign({}, bar.defaultMetrics, bar.style ? bar.style.metrics : {})
    // how far the islands reach from the screen's edge now, and in the bar's resting (not docked) look
    readonly property real reach: Math.max(0, bar.thickness - bar.metrics.insetFar)
    readonly property real restReach: Math.max(0, bar.thickness - (bar.metrics.insetFarRest ?? bar.metrics.insetFar))
    // how much bigger (or smaller) the bar was made than its screen's size asks (atom/panel.py bar_thickness: a pixel or two
    // off it is only the screen's scale): what's drawn on it grows along (Rice/BarContext.qml)
    readonly property real grow: {
        const asked = Tokens.bar.px * bar.pal.uiScale
        const made = !(bar.thickness > 0) || !(asked > 0) || Math.abs(bar.thickness - asked) < 3 ? 1 : Math.max(0.6, Math.min(2.5, bar.thickness / asked))
        return made * bar.squeeze
    }
    property real squeeze: 1                    // (less when even the last fit step is too long: geometry.js squeeze)
    // the band the islands (and their widgets) take across the bar
    readonly property real crossStart: bar.edgeAtEnd ? bar.metrics.insetFar : bar.metrics.insetNear
    readonly property real crossLength: Math.max(0, bar.thickness - bar.metrics.insetFar - bar.metrics.insetNear)

    // ---- the structure ----
    property var model: M.empty()
    property var geo: ({ islands: {}, items: {}, natural: 0, fits: true })      // where things go (the layout)
    // ...and where they are right now: islands and widgets glide to their places on critically damped springs (as
    // Rice Spring: calm, no overshoot, a new target mid-way keeps the speed), one clock for the whole bar. A new
    // island or widget opens from nothing at its place. The first layouts (the bar filling at login) land at once.
    property var live: ({ islands: {}, items: {} })
    property var springs: ({})                  // "i:<island>:p|l", "a:<applet>:p|l" -> {x, v, to}
    readonly property real springStiffness: 16  // ~0.15 s to 90 %
    property bool glides: false
    property int glideFrames: 0                 // (frames of the glide in progress or the last one: tests)
    Timer { interval: 2000; running: true; onTriggered: bar.glides = true }
    FrameAnimation {
        id: glide
        running: false
        onTriggered: bar.glideStep(frameTime)
    }
    function setTargets(g) {
        const want = {}
        for (const id in g.islands) { want["i:" + id + ":p"] = g.islands[id].pos; want["i:" + id + ":l"] = g.islands[id].len }
        for (const id in g.items) { want["a:" + id + ":p"] = g.items[id].pos; want["a:" + id + ":l"] = g.items[id].len }
        const animate = bar.glides && Tokens.speed > 0 && bar.visible
        const next = {}
        let moving = false
        for (const k in want) {
            const old = bar.springs[k]
            const s = old && animate ? old : { x: animate && k.endsWith(":l") ? 0 : want[k], v: 0 }
            s.to = want[k]
            if (!animate) { s.x = s.to; s.v = 0 }
            if (Math.abs(s.x - s.to) > 0.05 || Math.abs(s.v) > 0.05)
                moving = true
            next[k] = s
        }
        bar.springs = next
        bar.liveFromSprings()
        if (moving && !glide.running)
            bar.glideFrames = 0
        glide.running = moving
        return moving
    }
    function liveFromSprings() {
        const sp = bar.springs, g = bar.geo, out = { islands: {}, items: {} }
        for (const id in g.islands)
            out.islands[id] = { pos: sp["i:" + id + ":p"].x, len: Math.max(0, sp["i:" + id + ":l"].x), zone: g.islands[id].zone }
        for (const id in g.items)
            out.items[id] = { pos: sp["a:" + id + ":p"].x, len: Math.max(0, sp["a:" + id + ":l"].x) }
        bar.live = out
    }
    function glideStep(frameTime) {
        const dt = frameTime > 0 ? Math.min(frameTime, 0.02) : 1 / 120
        const w = bar.springStiffness / Math.max(Tokens.speed, 0.01), e = Math.exp(-w * dt)
        let moving = false
        for (const k in bar.springs) {
            const s = bar.springs[k], d = s.x - s.to, c = s.v + w * d
            const x = s.to + (d + c * dt) * e, v = (s.v - w * c * dt) * e
            if (Math.abs(x - s.to) < 0.05 && Math.abs(v) < 0.05 * w) { s.x = s.to; s.v = 0 }
            else { s.x = x; s.v = v; moving = true }
        }
        bar.liveFromSprings()
        bar.syncIslands()
        bar.glideFrames++
        if (!moving) {
            glide.running = false
            bar.logReport()
        }
    }
    readonly property real naturalLength: bar.geo.natural
    // a bar with islands at its end or centre, or a widget that fills, wants its whole length (a packed style's doesn't, nor one that's asked to be
    // only as long as it needs)
    readonly property bool fits: !!bar.bridge && bar.bridge.lengthMode === "fit"
    readonly property bool fillsLength: !(bar.style && bar.style.packed) && !bar.fits
        && (bar.model.zones.center.length > 0 || bar.model.zones.end.length > 0 || bar.anyFill)
    property bool anyFill: false

    // ---- the widgets ----
    property var slots: ({})                    // applet id -> its AppletSlot
    property int slotsRev: 0                    // (bumped when slots come and go: bindings over them re-read)
    ListModel { id: slotModel }                 // {appletId, appletItem}
    function slotReady(s) { bar.slots[s.appletId] = s; bar.slotsRev++; bar.relayout(); if (bar.doors) bar.doors.take(s.applet) }
    function slotGone(s) { if (bar.slots[s.appletId] === s) delete bar.slots[s.appletId]; bar.slotsRev++; bar.relayout() }

    // their settings, on the Customize page
    readonly property QtObject doors: { const f = Qt.createComponent("WidgetDoors.qml"); return f.status === Component.Ready ? f.createObject(bar, { host: bar }) : null }

    function appletIds() {
        return Array.prototype.map.call(bar.applet.applets, a => a.id)
    }
    function hasSlot(id) {
        for (let i = 0; i < slotModel.count; i++)
            if (slotModel.get(i).appletId === id)
                return true
        return false
    }
    // A widget in the stash gets none until it comes out: its item (Plasma makes one for every widget) stays out of
    // the window, so it draws nothing, builds nothing and answers for no screen. One put away since keeps its slot, so
    // Undo is instant.
    function addSlot(a) {
        if (bar.hasSlot(a.id))
            return
        const item = bar.container.itemFor(a)
        if (!item)
            return
        const at = M.locate(bar.model, a.id)
        if (at && at.stash) {
            item.visible = false
            item.parent = null
        } else
            slotModel.append({ appletId: a.id, appletItem: item })
    }
    function fillSlots() {
        for (const a of bar.applet.applets)
            bar.addSlot(a)
    }
    onModelChanged: if (bar.restored) bar.fillSlots()

    // ---- load, keep, save ----
    property bool restored: false
    function restore() {
        const ids = bar.appletIds()
        let l = M.parse(bar.applet.configuration.Layout)
        if (!l)
            l = M.fromOrder(String(bar.applet.configuration.AppletOrder || "").split(";"), ids)
        bar.model = M.reconcile(l, ids).layout
        bar.fillSlots()
        bar.restored = true
        bar.measureOrigin()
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
    // a layout shown but not saved (a drag on the Customize page: `atom bar arrange` keeps where it ends)
    function preview(l) {
        bar.model = l
        bar.relayout()
    }
    // the container's config changed under it (Plasma's scripting writes a key of main.xml and the property map
    // reloads: atom/bar.py, a layout template): a new Layout is taken whole, else a new AppletOrder reorders
    Connections {
        target: bar.applet.configuration
        function onValueChanged(key, value) {
            if (bar.restored && (key === "Layout" || key === "AppletOrder"))
                Qt.callLater(bar.configChanged)
        }
    }
    function configChanged() {
        const layout = String(bar.applet.configuration.Layout || "")
        if (layout && layout !== M.stringify(bar.model)) {
            const l = M.parse(layout)
            if (l) {
                bar.setModel(M.reconcile(l, bar.appletIds()).layout)
                return
            }
            console.warn("Atom bar", bar.applet.id, "can't read the layout it was given:", layout.slice(0, 200))
        }
        const order = String(bar.applet.configuration.AppletOrder || "")
        if (order && order !== M.flat(bar.model).join(";"))
            bar.setModel(M.reorder(bar.model, order.split(";")))
        else if (layout !== M.stringify(bar.model))
            bar.save()                              // (put back what it couldn't read)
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
        if (Shell.debug)
            console.warn("ATOM bar", bar.applet.id, "applet added", a.id, a.pluginName, JSON.stringify(geometry), bar.restored)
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
    // how much the widgets give up to fit (Rice/BarFit.qml: 0 everything .. 4), and the length each step needs
    property int fitStep: 0
    property var fitNeeds: []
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
            zones[z] = bar.model.zones[z].map(isl => {
                const items = isl.items.map(a => {
                    const s = bar.slots[a]
                    const h = s ? s.hints() : { id: a, min: 0, pref: 0, max: 0, fill: false, visible: false }
                    if (h.fill && h.visible)
                        fill = true
                    return h
                })
                return { id: isl.id, items: items, pad: bar.padOf(isl, items) }
            })
        }
        bar.anyFill = fill
        bar.measureOrigin()
        bar.geo = G.place({ length: bar.length, zones: zones, metrics: bar.metrics, rtl: bar.rtl && bar.horizontal })
        // the fit step (Rice/BarFit.qml), from the widgets' riceFit lengths along the bar
        const fit = G.fitStep({ length: bar.length, zones: zones, metrics: bar.metrics }, id => bar.slots[id] ? bar.slots[id].fitWidths : null)
        if (fit.step !== bar.fitStep)
            bar.fitStep = fit.step
        bar.fitNeeds = fit.needs
        const squeeze = G.squeeze(bar.length, fit.needs[fit.needs.length - 1], bar.squeeze)
        if (squeeze !== bar.squeeze)
            bar.squeeze = squeeze
        const moving = bar.setTargets(bar.geo)
        bar.syncIslands()
        if (!moving)
            bar.logReport()             // (else once it has glided there)
    }
    // an island's padding along the bar: its own (props.pad), else the style's for a widget alone in its island
    // (metrics.lonePads: KDE's clock would touch the island's edges), else the style's padAlong (undefined)
    function padOf(isl, hints) {
        const own = isl.props ? Number(isl.props.pad) : NaN
        if (isFinite(own) && own >= 0)
            return own
        const shown = hints.filter(h => G.itemLength(h) > 0 || (h.fill && h.visible !== false))
        const s = shown.length === 1 ? bar.slots[shown[0].id] : null
        const pad = s && s.applet ? Number((bar.metrics.lonePads || {})[s.applet.pluginName]) : NaN
        return isFinite(pad) && pad >= 0 ? pad : undefined
    }
    function logReport() {
        if (Shell.debug)
            console.warn("ATOM bar", bar.applet.id, JSON.stringify(bar.report()))
    }
    Connections {                               // (the log: a change of blur needs no new layout)
        target: bar.style
        function onBlurShapesChanged() { if (Shell.debug) Qt.callLater(bar.logReport) }
    }
    onWidthChanged: bar.relayout()
    onHeightChanged: bar.relayout()
    onHorizontalChanged: bar.relayout()
    onMetricsChanged: bar.relayout()
    Connections {                               // (tests turn the log on after the bar has laid out)
        target: Shell
        function onDebugChanged() { bar.relayout() }
    }

    // ---- the islands as styles see them ----
    // islandInfo: island id -> {id, zone, order, count, t, x, y, w, h, atStart, atEnd, items, shownItems, props}
    //   order / count: its place among the islands that show (t = order / (count - 1): 0 at the bar's start, 1 at
    //   its end); x, y, w, h: its rect on the bar (across: the islands' band); atStart / atEnd: it touches the bar's
    //   start / end; cornerStart / cornerEnd: ...and that end of the bar is the screen's corner (a corner notch);
    //   items: its applet ids; shownItems: how many of them show, first / last: the first and the last of those.
    property var islandInfo: ({})
    ListModel { id: islandModel }               // {islandId}: one surface per island that shows, kept by id
    function syncIslands() {
        const info = {}
        const shown = []
        for (const z of M.ZONES)
            for (const isl of bar.model.zones[z]) {
                const g = bar.live.islands[isl.id]
                if (g && g.len > 0.5)
                    shown.push({ isl: isl, zone: z, g: g })
            }
        const n = shown.length
        // does the bar run into the screen's corners? (a bar shorter than its screen doesn't)
        const lo = bar.horizontal ? bar.origin.x : bar.origin.y
        const span = bar.horizontal ? bar.screenSize.width : bar.screenSize.height
        const touchesLo = lo - (bar.horizontal ? 0 : bar.pushed) <= 0.5, touchesHi = lo + bar.length >= span - 0.5
        shown.forEach((s, i) => {
            const along = s.g.pos, len = s.g.len
            const on = s.isl.items.filter(a => { const g = bar.geo.items[a]; return g && g.len > 0 })
            info[s.isl.id] = {
                id: s.isl.id, zone: s.zone, order: i, count: n, t: n > 1 ? i / (n - 1) : 0,
                x: bar.horizontal ? along : bar.crossStart, y: bar.horizontal ? bar.crossStart : along,
                w: bar.horizontal ? len : bar.crossLength, h: bar.horizontal ? bar.crossLength : len,
                atStart: along <= 0.5, atEnd: along + len >= bar.length - 0.5,
                cornerStart: along <= 0.5 && touchesLo, cornerEnd: along + len >= bar.length - 0.5 && touchesHi,
                items: s.isl.items.slice(),
                shownItems: on.length, first: on.length ? on[0] : -1, last: on.length ? on[on.length - 1] : -1,
                props: s.isl.props || {}
            }
        })
        bar.islandInfo = info
        const want = shown.map(s => s.isl.id)
        for (let i = islandModel.count - 1; i >= 0; i--)
            if (want.indexOf(islandModel.get(i).islandId) < 0)
                islandModel.remove(i)
        want.forEach((id, i) => {
            let at = -1
            for (let k = 0; k < islandModel.count; k++)
                if (islandModel.get(k).islandId === id) { at = k; break }
            if (at < 0)
                islandModel.insert(i, { islandId: id })
            else if (at !== i)
                islandModel.move(at, i, 1)
        })
    }
    // an island's states, from its widgets (styles decide what to show: e.g. only lone widgets react to hover)
    function islandHovered(id) {
        void bar.slotsRev
        const info = bar.islandInfo[id]
        return !!info && info.items.some(a => !!bar.slots[a] && bar.slots[a].hovered)
    }
    function islandExpanded(id) {
        void bar.slotsRev
        const info = bar.islandInfo[id]
        return !!info && info.items.some(a => !!bar.slots[a] && bar.slots[a].expanded)
    }
    function islandAttention(id) {
        void bar.slotsRev
        const info = bar.islandInfo[id]
        return !!info && info.items.some(a => !!bar.slots[a] && bar.slots[a].attention)
    }

    // (the log again when an island's state changes: nested tests hover and open them)
    readonly property string statesKey: Shell.debug
        ? Object.keys(bar.islandInfo).map(id => id + ":" + (bar.islandExpanded(id) ? "e" : "") + (bar.islandAttention(id) ? "a" : "")
                                                + (bar.islandHovered(id) ? "h" : "")).join(" ") : ""
    onStatesKeyChanged: if (Shell.debug) Qt.callLater(bar.logReport)

    // what nested tests read (Shell.debug): the islands and each widget's plugin and rect
    function report() {
        const out = { length: Math.round(bar.length), thickness: Math.round(bar.thickness), horizontal: bar.horizontal,
                      natural: Math.round(bar.geo.natural), background: bar.applet.backgroundHints,
                      style: bar.style ? bar.styleId : "", options: bar.styleOptions, screen: bar.screenName,
                      docked: bar.docked, touched: bar.touched, held: bar.holding, immutable: bar.applet.immutable, opacityMode: bar.opacityMode,
                      plasmaOpaque: bar.plasmaOpaque, overflowing: bar.overflowing, tiled: bar.tiled,
                      blur: bar.style ? bar.style.blurShapes.length : 0, fitStep: bar.fitStep, squeeze: bar.squeeze, glideFrames: bar.glideFrames,
                      fitNeeds: bar.fitNeeds.map(n => Math.round(n)),
                      origin: [Math.round(bar.origin.x), Math.round(bar.origin.y)],
                      panel: bar.bridge ? bar.bridge.state : null, islands: [] }
        for (const z of M.ZONES) {
            for (const isl of bar.model.zones[z]) {
                const g = bar.geo.islands[isl.id] || { pos: 0, len: 0 }
                const st = (bar.islandExpanded(isl.id) ? "e" : "") + (bar.islandAttention(isl.id) ? "a" : "") + (bar.islandHovered(isl.id) ? "h" : "")
                const inf = bar.islandInfo[isl.id]
                const corner = inf ? (inf.cornerStart ? "s" : "") + (inf.cornerEnd ? "e" : "") : ""
                out.islands.push({ id: isl.id, zone: z, pos: Math.round(g.pos), len: Math.round(g.len), states: st, corner: corner,
                                   items: isl.items.map(a => {
                                       const s = bar.slots[a]
                                       return [a, s && s.applet ? s.applet.pluginName : "?", Math.round(s ? s.x : 0), Math.round(s ? s.y : 0),
                                               Math.round(s ? s.width : 0), Math.round(s ? s.height : 0)]
                                   }) })
            }
        }
        out.stash = bar.model.stash
        // widgets whose item isn't in this bar's window (they'd lay out and draw nothing: AppletSlot.rehome())
        out.lost = Object.keys(bar.slots).filter(id => {
            const it = bar.slots[id].appletItem
            return !!it && it.Window.window !== bar.Window.window
        }).map(Number)
        return out
    }

    // ---- what draws: the style's backdrop and island surfaces under the widgets, its overlay over them ----
    Item {
        id: under
        anchors.fill: parent
        Loader {
            anchors.fill: parent
            sourceComponent: bar.style ? bar.style.backdrop : null
        }
        Repeater {
            model: bar.style && bar.style.surface ? islandModel : 0
            delegate: bar.style ? bar.style.surface : null
        }
    }
    Repeater {
        model: slotModel
        delegate: AppletSlot {
            host: bar
        }
    }
    Loader {
        anchors.fill: parent
        sourceComponent: bar.style ? bar.style.overlay : null
    }
    // KWin's blur where the style asks (BarStyle.blurShapes)
    Loader {
        source: Qt.resolvedUrl("BarBlur.qml")
        onLoaded: item.bar = bar
        onStatusChanged: if (status === Loader.Error) console.warn("Atom bar: no blur (Atom.Native didn't load)")
    }

    // ---- Plasma's window settings (PanelBridge.qml) and the bar's commands over the Bus ----
    readonly property PanelBridge bridge: PanelBridge { bar: bar }
    Connections {
        target: bar.bridge
        function onWrote(result, values) {
            if (Shell.debug)
                console.warn("ATOM bar", bar.applet.id, "wrote", result, JSON.stringify(values))
        }
        function onStateChanged() {
            if (Shell.debug)
                Qt.callLater(bar.logReport)
        }
    }
    // Bus topic "atombar" ({bar: id | "all" | "here", op, ...}; atom/bar.py; "here" = the bar where the islands are, else
    // the main screen's): "edit" = the Customize page, at this bar; "set" = Plasma's window settings through the
    // bridge ({values}); "adopt" = take widgets from another panel ({from: its containment id, applets: [ids]}) the way
    // Plasma's panel-to-panel drop does: each applet object moves here with its id, config and shortcut, and lands at
    // the end of the start zone (atom/bar.py convert() writes the layout once they're all here); "widget" = a widget's own settings ({id, values}); "rehome" = every
    // widget back in this bar's window (convert() sends it once the old panel is gone)
    function command(d) {
        const here = d && d.bar === "here" && (Shell.bar && Shell.bar.screen ? Shell.bar.screen === bar.screenName : bar.applet.screen === 0)
        if (!d || !(d.bar === "all" || here || Number(d.bar) === bar.applet.id))
            return
        if (d.op === "edit")
            bar.customize()
        else if (d.op === "set" && bar.bridge)
            bar.bridge.set(d.values)
        else if (d.op === "adopt")
            bar.adopt(Number(d.from), d.applets || [])
        else if (d.op === "rehome")
            bar.rehome()
        else if (d.op === "widget")
            bar.tellWidget(Number(d.id), d.values || {})
        else if (d.op !== "set")
            console.warn("Atom bar", bar.applet.id, "doesn't know the command", JSON.stringify(d.op))
    }
    // a widget's own settings, as they were (atom/undo.py)
    function tellWidget(id, values) {
        const a = Array.from(bar.applet.applets).find(x => x.id === id)
        if (!a)
            return
        for (const k in values)
            a.configuration[k] = values[k]
        a.configuration.writeConfig()
    }
    MimeData { id: moving }
    // every widget back in this bar's window (after the panel they came from is gone: AppletSlot.rehome())
    function rehome() {
        let n = 0
        for (const id in bar.slots)
            if (bar.slots[id].rehome())
                n++
        if (Shell.debug)
            console.warn("ATOM bar", bar.applet.id, "rehomed", n)
    }
    function adopt(from, applets) {
        if (bar.applet.immutable) {
            console.warn("Atom bar", bar.applet.id, "can't take widgets: its widgets are locked")
            return
        }
        for (const a of applets) {
            moving.set("text/x-plasmoidinstanceid", from + ":" + Math.round(Number(a)))
            bar.container.processMimeData(moving, -1, -1)
        }
        if (Shell.debug)
            console.warn("ATOM bar", bar.applet.id, "adopted", JSON.stringify(applets), "from", from)
    }
    Connections {
        target: Bus
        function onMessage(topic, data) {
            if (topic === "atombar")
                bar.command(data)
        }
    }

    // ---- drops from the widget explorer (and any widget dragged in) ----
    DragDrop.DropArea {
        anchors.fill: parent
        enabled: !bar.applet.immutable
        onDragEnter: event => {
            if (bar.container.appletRequestsInhibitDnD === true) {
                event.ignore()
                return
            }
            if (Shell.debug)
                console.warn("ATOM bar", bar.applet.id, "drag enter", event.x, event.y)
        }
        onDrop: event => {
            if (Shell.debug)
                console.warn("ATOM bar", bar.applet.id, "drop at", event.x, event.y, JSON.stringify(event.mimeData.formats), String(event.mimeData.getDataAsByteArray("text/x-plasmoidservicename")))
            bar.container.processMimeData(event.mimeData, event.x, event.y)
            event.accept(event.proposedAction)
        }
    }

    // Plasma's global edit mode: a click on the bar opens the Customize page (KDE's panel opens its Panel Settings)
    MouseArea {
        anchors.fill: parent
        visible: bar.editing && !bar.applet.userConfiguring
        hoverEnabled: true
        onClicked: {
            const corona = bar.applet.containment ? bar.applet.containment.corona : null
            if (corona && corona.editMode)
                corona.editMode = false             // (Plasma's edit mode ends: the page takes over)
            bar.customize()
        }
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

    // the bar's docked floor, kept while the islands are on another screen: KWin's rice_islands fades this whole
    // window then, and a maximized window would sit over a bare strip. Bottom bars only (rice_islands' bars)
    readonly property var screenObj: bar.screenName ? (Array.prototype.slice.call(Qt.application.screens).find(s => s.name === bar.screenName) ?? null) : null
    Instantiator {
        model: bar.screenObj && bar.edge === PlasmaCore.Types.BottomEdge ? [bar.screenObj] : []
        delegate: FloorWindow {
            required property var modelData
            screenObj: modelData
            barH: bar.win ? bar.win.height : 0
            barAt: bar.origin.x
            barLen: bar.width
            docks: bar.docks
            whole: !!bar.style && bar.style.whole
            opacityMode: bar.opacityMode
        }
    }

    Component.onCompleted: {
        Bars.add(bar)
        Shell.host(bar.applet.corona)                            // the shell's sheet, power overlay, game menu: one set per screen
        bar.docked = bar.dockedLive
        bar.touched = bar.touchedLive
        Qt.callLater(bar.restore)
    }
}
