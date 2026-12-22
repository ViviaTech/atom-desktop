pragma Singleton
import QtQuick
import Rice
import Atom
import "model.js" as L
import "editor/edit.js" as E
import "editor"

// Atom's taskbar editor (docs/taskbar/README.md 4.7; the lab's "Showroom"): one session at a time, on one bar. The
// screen steps back (its windows go, as under the power page) and its real bar becomes the workbench: the editor's
// window (editor/EditorWindow.qml, Shell kind "bareditor") covers everything else with the room (every screen and its
// bars), the Widgets shelf and the deck (Style, Bar, the selection), and draws its handles over the bar, whose own
// widgets and style change live underneath.
//
// Here: which bar, the shelves' catalog (`rice.py bar catalog --json`), the history (undo, redo, back to how it
// was), and the session's end. Widgets removed while editing wait in the bar's stash (so undo is instant) and leave
// for good when the editor closes, through Plasma's own "remove" (its notification still offers to undo it).
//
//   Editor.edit(bar)        open it on a Bar (the bar's "Edit Taskbar…", Plasma's edit mode, `rice.py bar edit`)
//   Editor.done()           close it (Esc, B, Done)
QtObject {
    id: ed

    property Item bar: null
    readonly property bool wanted: Shell.kind === "bareditor"
    property bool showing: false                // its window is up (opening, open or closing)
    readonly property string screen: ed.bar ? ed.bar.screenName : ""
    readonly property var screenObj: ed.screen ? (Array.prototype.slice.call(Qt.application.screens).find(s => s.name === ed.screen) ?? null) : null

    function edit(b) {
        if (!b || !b.applet)
            return false
        if (b.applet.immutable) {
            console.warn("Atom bar", b.applet.id, "can't be edited: its widgets are locked")
            return false
        }
        if (ed.bar && ed.bar !== b && ed.wanted)
            ed.finish()
        if (ed.bar !== b || !ed.wanted) {
            ed.bar = b
            ed.begin()
        }
        ed.showing = true
        Shell.open("bareditor", b.screenName, null, { bar: b.applet.id })
        if (Shell.debug)
            console.warn("ATOM editor open", b.applet.id, b.screenName)
        return true
    }
    // its window, on the bar's screen while it shows (EditorWindow sets `showing` false once it has faded away)
    property Instantiator windows: Instantiator {
        model: ed.showing && ed.screenObj && !Shell.quitting ? [ed.screenObj] : []
        delegate: EditorWindow {
            required property var modelData
            screenObj: modelData
        }
    }
    function done() {
        if (ed.wanted)
            Shell.close("bareditor", true)
    }
    onWantedChanged: if (!ed.wanted && ed.bar && ed.open) ed.finish()
    property bool open: false                   // a session runs (begun, not finished)

    // (this copy of Atom's own command: a nested test runs its checkout's, not the installed one's)
    readonly property string riceCmd: decodeURIComponent(String(Qt.resolvedUrl("../../rice.py")).replace(/^file:\/\//, ""))

    // ---- the catalog: what the shelves offer ----
    property var catalog: ({ widgets: [], styles: [], materials: [] })
    property bool catalogReady: false
    readonly property RiceShell sh: RiceShell {
        onNewData: (source, data) => {
            if (source.indexOf("#bararrange") >= 0) {
                if ((data["exit code"] ?? 0) !== 0)
                    console.warn("Atom editor: no arrangement:", String(data["stderr"] || data["stdout"] || "").slice(0, 300))
                Qt.callLater(ed.arranged)
                return
            }
            if (source.indexOf("#barcatalog") < 0)
                return
            try {
                const c = JSON.parse(String(data["stdout"] || "{}"))
                if (c && c.widgets) {
                    ed.catalog = c
                    ed.catalogReady = true
                    if (Shell.debug)
                        console.warn("ATOM editor catalog", JSON.stringify(c.widgets.map(w => w.id)))
                }
            } catch (e) {
                console.warn("Atom editor: no catalog:", e, String(data["stderr"] || "").slice(0, 300))
            }
        }
    }
    function fetchCatalog() {
        ed.sh.exec("barcatalog", ["python3", ed.riceCmd, "bar", "catalog", "--json"])
    }
    // a command the editor runs (a material, a setting); under the nested tests only logged
    function run(tag, argv) {
        if (Shell.debug) {
            console.warn("ATOM editor run", JSON.stringify(argv))
            return
        }
        ed.sh.exec(tag, argv)
    }
    function rice(tag, args) {
        ed.run(tag, ["python3", ed.riceCmd].concat(args))
    }

    // ---- history ----
    property var history: []                    // snapshots, each taken before a change
    property var future: []
    property var first: null                    // the bar as the editor found it
    property var startStash: []
    property var removed: []                    // widgets the editor put away this time (gone at the end)
    property var added: []                      // widgets the editor brought in this time
    property int rev: 0                         // (bumped at every change: the window's views re-read)
    readonly property bool canUndo: ed.history.length > 0
    readonly property bool canRedo: ed.future.length > 0

    function snap() {
        const c = ed.bar.applet.configuration
        return { layout: L.stringify(ed.bar.model), style: String(c.Style || ""), options: String(c.StyleOptions || ""), win: ed.windowNow() }
    }
    function same(a, b) {
        return a.layout === b.layout && a.style === b.style && a.options === b.options
            && ed.windowKeys.every(k => a.win[k] === b.win[k])
    }
    // Plasma's window settings of the bar, with what was asked of it and is still on its way
    readonly property var windowKeys: ["location", "alignment", "lengthMode", "offset", "minimumLength", "maximumLength",
                                       "thickness", "hiding", "opacity", "floating", "floatingApplets"]
    function windowNow() {
        const g = ed.bar.bridge, out = {}
        if (!g)
            return out
        const now = Object.assign({}, g.state, g.sending, g.pending)
        for (const k of ed.windowKeys)
            out[k] = now[k]
        return out
    }
    function begin() {
        ed.history = []
        ed.future = []
        ed.first = ed.snap()
        ed.startStash = ed.bar.model.stash.slice()
        ed.removed = []
        ed.added = []
        ed.open = true
        ed.rev++
        ed.fetchCatalog()
    }
    // a change: `fn` makes it; `before` (optional) is the snapshot from before it began (a drag's preview started
    // earlier). Kept in the history only when something changed.
    function change(fn, before) {
        const b = before || ed.snap()
        fn()
        if (!ed.same(b, ed.snap())) {
            ed.history = ed.history.concat([b])
            ed.future = []
        }
        ed.rev++
    }
    function restoreSnap(s) {
        const c = ed.bar.applet.configuration
        if (String(c.Style || "") !== s.style || String(c.StyleOptions || "") !== s.options) {
            c.Style = s.style
            c.StyleOptions = s.options
            c.writeConfig()
        }
        const now = ed.windowNow(), win = {}
        for (const k of ed.windowKeys)
            if (s.win && s.win[k] !== undefined && s.win[k] !== now[k])
                win[k] = s.win[k]
        if (Object.keys(win).length && ed.bar.bridge)
            ed.bar.bridge.set(win)
        const l = L.parse(s.layout)
        if (!l)
            return
        // a widget the editor brought in after that snapshot goes back to the stash (and leaves at the end), not
        // into a new island as a stranger would
        for (const a of ed.added) {
            if (!L.locate(l, a) && ed.bar.appletIds().indexOf(a) >= 0) {
                l.stash.push(a)
                if (ed.removed.indexOf(a) < 0)
                    ed.removed = ed.removed.concat([a])
            }
        }
        ed.bar.setModel(L.reconcile(l, ed.bar.appletIds()).layout)
    }
    function undo() {
        if (!ed.canUndo)
            return
        ed.future = ed.future.concat([ed.snap()])
        const h = ed.history.slice()
        ed.restoreSnap(h.pop())
        ed.history = h
        ed.rev++
    }
    function redo() {
        if (!ed.canRedo)
            return
        ed.history = ed.history.concat([ed.snap()])
        const f = ed.future.slice()
        ed.restoreSnap(f.pop())
        ed.future = f
        ed.rev++
    }
    function revert() {
        if (ed.first)
            ed.change(() => ed.restoreSnap(ed.first))
    }

    // ---- what the editor does to the bar ----
    function setLayout(l, before) {
        ed.change(() => ed.bar.setModel(l), before)
    }
    // Plasma's window settings (bridge.js's values), in the history like everything else
    function setWindow(values) {
        if (ed.bar.bridge)
            ed.change(() => ed.bar.bridge.set(values))
    }
    // a widget as a template names it (atom/buttons.py named()), wherever it is on the bar
    function pluginOf(id) {
        const a = Array.from(ed.bar.applet.applets).find(x => x.id === Number(id))
        const which = a && a.pluginName === "com.viviatech.button" ? String(a.configuration.button || "") : ""
        return a ? a.pluginName + (which ? "#" + which : "") : ""
    }
    // Another arrangement of the whole bar (atom/bar.py arrangements()), by script as `rice.py bar layout` does: its own
    // widgets move, missing ones come in, the rest waits in the stash for the next one (and stays there: it wasn't
    // removed). Undone like any change.
    property var arranging: null
    function arrange(id) {
        if (ed.arranging)
            return
        ed.arranging = { before: ed.snap(), ids: ed.bar.appletIds() }
        if (Shell.debug)
            console.warn("ATOM editor arrange", id)
        ed.sh.exec("bararrange", ["python3", ed.riceCmd, "bar", "layout", "--bar", String(ed.bar.applet.id), id])
    }
    function arranged() {
        const a = ed.arranging
        ed.arranging = null
        if (!a || !ed.bar)
            return
        const fresh = ed.bar.appletIds().filter(i => a.ids.indexOf(i) < 0 && ed.added.indexOf(i) < 0)
        if (fresh.length)
            ed.added = ed.added.concat(fresh)
        ed.change(() => {}, a.before)
    }
    // a widget off the bar: into the stash now, gone at the end
    function removeItem(id) {
        const a = Number(id)
        ed.change(() => ed.bar.setModel(L.insert(ed.bar.model, a, { stash: true })))
        if (ed.startStash.indexOf(a) < 0 && ed.removed.indexOf(a) < 0)
            ed.removed = ed.removed.concat([a])
    }
    // a whole island off the bar (its widgets as removeItem's)
    function removeIsland(islandId) {
        const isl = L.islands(ed.bar.model).find(x => x.id === islandId)
        if (!isl)
            return
        const ids = isl.items.slice()
        ed.change(() => ed.bar.setModel(E.removeIsland(ed.bar.model, islandId)))
        ed.removed = ed.removed.concat(ids.filter(a => ed.startStash.indexOf(a) < 0 && ed.removed.indexOf(a) < 0))
    }
    // a widget the editor brought in (Bar.placeNext's done)
    function broughtIn(id) {
        if (ed.added.indexOf(Number(id)) < 0)
            ed.added = ed.added.concat([Number(id)])
    }
    function setStyle(id) {
        const c = ed.bar.applet.configuration
        if (String(c.Style || "islands") === id)
            return
        // a style sets the Plasma values it needs when picked (README decision 3), and only then
        // (and the old one's go with it)
        const of = x => ((ed.catalog.styles || []).find(s => s.id === x) || {}).panel
        const win = E.styleWindow(of(String(c.Style || "islands")), of(id))
        ed.change(() => {
            c.Style = id
            c.writeConfig()
            if (Object.keys(win).length && ed.bar.bridge)
                ed.bar.bridge.set(win)
        })
    }
    // one of the style's options (style.json `options`)
    function setOption(key, value) {
        const c = ed.bar.applet.configuration
        const o = Object.assign({}, ed.bar.styleOptions)
        o[key] = value
        ed.change(() => {
            c.StyleOptions = JSON.stringify(o)
            c.writeConfig()
        })
    }

    // ---- the end ----
    function finish() {
        if (!ed.open || !ed.bar)
            return
        ed.open = false
        const b = ed.bar
        const gone = [], fresh = []
        for (const a of ed.removed) {
            const where = L.locate(b.model, a)
            if (!where || !where.stash)
                continue                            // (undone: back on the bar)
            const s = b.slots[a]
            if (!s || !s.applet)
                continue
            gone.push(a)
            if (ed.added.indexOf(a) >= 0) {
                fresh.push(a)                       // (brought in and taken out again: nothing to undo)
            } else {
                const act = s.applet.internalAction("remove")
                if (act)
                    act.trigger()
            }
        }
        if (fresh.length && b.bridge)
            b.bridge.removeWidgets(fresh)
        if (Shell.debug)
            console.warn("ATOM editor done", b.applet.id, JSON.stringify({ removed: gone, changes: ed.history.length }))
    }
}
