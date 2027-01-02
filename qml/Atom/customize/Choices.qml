import QtQuick
import QtCore
import Atom
import Rice
import "words.js" as Declared

// Every setting the page shows, wherever it's kept: get(path) as it is now, set(path, v), what's declared of it (option()). A choice shows
// at once, on the page and on the desktop (Prefs.trying), and is written a moment later through the one command that checks it, applies it
// and keeps the way back (Prefs.put). What's kept elsewhere than settings.json is read from its file here.
//   "strip.look"         a setting of Atom's (words.js, made from atom/options/table.py) or of an add-on's (Things)
//   "bar.which"          which taskbar those of "bar." are of, by its id, where a screen has two
//   "bar.style"          the taskbar's: its style, "bar.option.<id>" what the style has to set, "bar.window.<key>" its place on the screen,
//                        "bar.island.<id>.zone" or ".<what a style lets each island have>" one island's (Arrangement)
//   "widget.<control>"   a KDE widget's own, the one that's open (WidgetBook)
//   "here.<name>"        only the page's own, for as long as it's open (what goes into a file, what to wear of a KDE theme)
// `target`: whose they are, a screen's name or "all".
Item {
    id: c
    visible: false
    required property Commands model            // what changes it, one at a time, and what `rice.py page` says there is
    readonly property string target: c.model.target
    readonly property bool all: c.target === "all"
    readonly property var screens: c.model.screens
    readonly property var shown: c.model.here()                 // the screen looked at: the target, or the page's own
    readonly property string display: c.shown.id || ""
    readonly property string home: String(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/^file:\/\//, "")

    // ---- what's declared ----
    // (a second widget of a kind, "desk.clock-2.face", has what the first has)
    function option(path) {
        const o = Declared.SETTINGS[path] || Things.options[path] || Things.had[path]
        if (o) return o
        const m = /^(desk\..+)-\d+(\.\w+)$/.exec(path)
        return m ? Things.options[m[1] + m[2]] || null : null
    }
    // a choice's answers: [[value, name]]
    function answers(o) {
        if (o.of) return o.of.map(v => [v, (o.names || {})[v] || v])
        if (o.there === "materials") return Prefs.materialList.map(m => [m.key, m.name])
        if (o.there === "keyMaterials") return Prefs.materialList.filter(m => Prefs.keyMaterials.indexOf(m.key) >= 0).map(m => [m.key, m.name])
        if (o.thing) return Prefs.things(o.thing).map(t => [t.key, t.name])
        return c.there(o.path)
    }
    function there(path) { return ((c.model.page || {}).there || {})[path] || [] }          // what's installed of it: `rice.py page` knows
    function said(path) { const o = c.option(path), v = c.get(path); return !o ? "" : o.kind === "choice" ? (c.answers(o).find(a => a[0] === v) || [])[1] || "" : c.text(o, v) }
    // a value in words
    function text(o, v) {
        if (v === "auto") return o && o.path && o.path.startsWith("taskbar.docked.") ? "As the bar" : "Automatic"
        if (o.shown && o.shown[v]) return o.shown[v]
        if (o.kind === "hour") { const m = /^(\d+):(\d+)$/.exec(String(v || "")); return m ? Region.time(new Date(2000, 0, 1, Number(m[1]), Number(m[2]))) : "" }
        if (o.kind === "choice" && !o.of) return (c.answers(o).find(a => a[0] === v) || ["", String(v)])[1]
        if (o.kind === "choice") return (o.names || {})[v] || String(v)
        if (o.kind === "colour") return !v ? "none of its own" : String(v)[0] === "#" ? String(v).toUpperCase() : String(v)
        if (o.kind === "number") {
            if (o.unit === "%") return Math.round(v) + "%"
            if (o.unit === "ms" && v >= 1000) return (v / 1000).toFixed(1) + " s"
            if (o.unit) return Math.round(v * 100) / 100 + " " + o.unit
            if (o.lo >= 0 && o.hi <= 1) return Math.round(v / o.hi * 100) + "%"
            return o.hi <= 4 && o.step < 1 ? (v === 0 ? "None" : "×" + (Math.round(v * 100) / 100).toFixed(Math.round(v * 100) % 10 ? 2 : 1)) : String(Math.round(v * 100) / 100)
        }
        return v === true ? "On" : v === false ? "Off" : String(v)
    }

    // ---- as they are ----
    property var drafts: ({})                   // { path: value }: chosen, on its way
    WatchedJson { id: strip; path: c.home + "/.local/state/rice/glimpse.json" }
    WatchedJson { id: colours; path: c.home + "/.local/state/rice/overrides.json" }
    WatchedJson { id: lights; path: c.home + "/.local/state/rice/rgb.json" }
    WatchedJson { id: kde; path: c.home + "/.local/state/rice/kde.json" }       // (atom/options/kdekeys.py: what KDE keeps itself, and the desktop's files)
    function stored(o, display) {
        const id = display || c.display
        if (o.store === "kde" || o.store === "files") {
            const all = kde.value || {}, v = o.store === "kde" ? all[o.path] : ((all.screens || {})[id] || {})[o.path]
            return v === undefined || v === null ? o.default : v
        }
        const f = o.store === "strip" ? strip.value : o.store === "colours" ? (colours.value || {})[id] : lights.value
        const v = o.key.split(".").reduce((d, k) => d && typeof d === "object" ? d[k] : undefined, f || {})
        for (const mine in o.says || {}) if (o.says[mine] === v) return mine
        const r = Prefs.near(o, v)
        return r === undefined ? o.default : r
    }
    property WidgetBook book: null
    function kept(path) {
        if (path.startsWith("widget.")) return c.book ? c.book.value(path.slice(7)) : undefined
        if (path.startsWith("bar.")) return c.bar(path.slice(4))
        const o = c.option(path)
        return !o ? undefined : o.store ? c.stored(o) : Prefs.chosen(o, path, c.display)
    }
    property var mine: ({})                     // "here.<name>": its value
    function get(path) { if (path.startsWith("here.")) return c.mine[path]; const v = c.drafts[path]; return v !== undefined ? v : c.kept(path) }
    // a value as `atom set` takes it
    function typed(v) { return typeof v === "string" && /^[\w.:#+-]+$/.test(v) ? v : typeof v === "boolean" || typeof v === "number" ? String(v) : "'" + (typeof v === "string" ? v : JSON.stringify(v)).replace(/'/g, "'\\''") + "'" }
    function usual(path) { const o = c.option(path); return !!o && JSON.stringify(c.get(path)) === JSON.stringify(o.default) }

    // ---- the taskbar's: Plasma keeps those with its widget; the command goes through the bar's own bridge ----
    readonly property Arrangement arrangement: Arrangement { c: c }
    readonly property var barWindow: { const b = c.arrangement.bar; return Object.assign({}, (c.barNow || {}).window, b && b.bridge ? b.bridge.state : {}) }
    readonly property var islandOptions: ((c.barStyle || {}).each || []).filter(o => o.kind === "choice")
    readonly property var barNow: c.model.barNow
    readonly property var barStyle: { const id = c.drafts["bar.style"] || (c.barNow || {}).style; return Things.all("style").find(s => s.key === id) || null }
    function bar(key) {
        const b = c.barNow
        if (key === "which") return c.arrangement.bar ? c.arrangement.bar.applet.id : undefined
        if (!b) return undefined
        if (key === "style") return b.style
        if (key.startsWith("option.")) { const o = ((c.barStyle || {}).options || []).find(x => x.id === key.slice(7)); if (!o) return undefined; const v = Prefs.near(o, (b.options || {})[o.id]); return v === undefined ? o.default : v }
        if (key.startsWith("island.")) {
            const w = key.split("."), i = c.arrangement.island(w[1]), o = c.islandOptions.find(x => x.id === w[2])
            return !i ? undefined : w[2] === "zone" ? i.zone : i.props[w[2]] !== undefined ? i.props[w[2]] : o ? o.default : undefined
        }
        if (key === "way") return c.arrangement.way
        if (key === "window.floats") return c.barWindow.floating ? "panel" : "off"
        return c.barWindow[key.slice(7)]
    }
    function setBar(key, v) {
        const say = (what, words) => c.model.run("bar:" + key, c.model.riceCmd(["bar", what].concat(c.model.barArgs(), words)))
        if (key === "style") say("style", [v])
        else if (key.startsWith("option.")) say("option", [key.slice(7) + "=" + v])
        else say("set", key === "window.floats" ? ["floating=" + (v === "panel"), "floatingApplets=false"]
                      : key === "window.maximumLength" ? ["maximumLength=" + v, "length=" + v] : [key.slice(7) + "=" + v])
    }

    // ---- choosing ----
    property var waiting: ({})                  // the drafts still to be written
    function set(path, v) {
        if (path.startsWith("here.")) { c.mine = Object.assign({}, c.mine, { [path]: v }); return }
        if (JSON.stringify(c.get(path)) === JSON.stringify(v)) return
        if (path.startsWith("bar.island.")) { const w = path.split("."); if (w[3] === "zone") c.arrangement.zone(w[2], v); else c.arrangement.props(w[2], { [w[3]]: v }); return }
        c.drafts = Object.assign({}, c.drafts, { [path]: v })
        c.waiting[path] = v
        c.wear()
        rest.restart()
    }
    // ---- one screen's, for the others: its settings whose names start with one of `of` ----
    function ownOf(of) {
        const all = Object.assign({}, Declared.SETTINGS, Things.options), own = []
        for (const path in all) if ((all[path].each || all[path].own) && of.some(p => path.startsWith(p))) own.push(path)
        for (const w of c.widgets || []) if (of.indexOf("desk.") >= 0 && w.id !== w.thing.key) for (const o of w.thing.options || []) own.push("desk." + w.id + "." + o.id)       // (a second one of its kind)
        return own
    }
    function on(path, s) { const o = c.option(path); return !o ? undefined : o.store ? c.stored(o, s.id) : Prefs.chosen(o, path, s.id) }
    function putInto(patch, path, v, screen) {
        const keys = (screen ? ["screens", screen] : []).concat(path.split("."))
        let at = patch
        for (const k of keys.slice(0, -1)) at = at[k] = at[k] || {}
        at[keys[keys.length - 1]] = v === undefined ? null : v
    }
    function alike(paths) {                     // the same on every screen as it is here
        c.write()
        const patch = {}
        for (const path of paths) {
            const o = c.option(path)
            if (!o) continue
            const v = c.get(path)
            if (o.own) for (const s of c.screens) c.putInto(patch, path, v, s.id)
            else c.putInto(patch, path, v)
        }
        c.model.patch(patch)
    }
    function take(paths, s) { for (const path of paths) c.set(path, c.on(path, s)) }           // ... as it is on screen `s`
    function reset(path) { const o = c.option(path); if (o) c.set(path, o.default) }
    // worn by the desktop before it's written
    function wear() {
        const on = {}, bar = {}
        for (const path in c.drafts) {
            const o = c.option(path)
            if (path.startsWith("bar.option.")) bar[path.slice(11)] = c.drafts[path]
            else if (o && !o.store) on[path] = c.drafts[path]
        }
        Prefs.trying = Object.keys(on).length || Object.keys(bar).length ? { on: c.target, set: on, bar: bar } : null
    }
    Timer { id: rest; interval: 260; onTriggered: c.write() }
    function write() {
        rest.stop()
        const patch = {}
        for (const path in c.waiting) {
            const v = c.waiting[path], o = c.option(path)
            if (path.startsWith("bar.")) c.setBar(path.slice(4), v)
            else if (path.startsWith("widget.")) { if (c.book) c.book.put(path.slice(7), v) }
            else if (!o) continue
            else if (o.own || o.each && !c.all) for (const s of c.model.targets) c.putInto(patch, path, v, s.id)
            else c.putInto(patch, path, v)
        }
        c.waiting = {}
        c.model.patch(patch)
        late.restart()
    }
    // a draft goes once its file says the same (or never came to: something else holds then)
    function settle(anyway) {
        const left = {}
        let n = 0
        for (const path in c.drafts)
            if (path in c.waiting || !anyway && JSON.stringify(c.kept(path)) !== JSON.stringify(c.drafts[path])) { left[path] = c.drafts[path]; n++ }
        if (n === Object.keys(c.drafts).length) return
        c.drafts = left
        c.wear()
    }
    Timer { id: late; interval: 9000; onTriggered: c.settle(true) }
    Connections { target: Prefs; function onValueChanged() { Qt.callLater(c.settle) } }
    Connections { target: strip; function onChanged() { Qt.callLater(c.settle) } }
    Connections { target: colours; function onChanged() { Qt.callLater(c.settle) } }
    Connections { target: lights; function onChanged() { Qt.callLater(c.settle) } }
    Connections { target: kde; function onChanged() { Qt.callLater(c.settle) } }
    Connections { target: c.model; function onFailed() { c.settle(true) } }
    onBarNowChanged: Qt.callLater(c.settle)
    onBarWindowChanged: Qt.callLater(c.settle)
    onTargetChanged: { c.write(); c.settle(true) }
    // (the page is going: nothing is lost)
    function finish() { c.write(); c.settle(true) }
}
