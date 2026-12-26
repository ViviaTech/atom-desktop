pragma Singleton
import QtQuick
import QtCore
import "things.js" as Own

// Everything add-ons bring, as atom/addons knows it: Atom's own (things.js), and what somebody added and has on
// (~/.local/state/rice/addons.json, atom/addons/index.py). A thing is { key, id, addon, name, line, icon, file, options, ...
// what its kind has besides (atom/addons/kinds.py) }.
//   all("face")               every one there is, Atom's first
//   get("face", "orbit")      one of them, by its key; null: there's none
//   url(thing)                where its QML is; at(path): where a file named in here is; program(["bin/x", ...]): a command to run
//   away("com.x.thing")       is that a widget of an added one that isn't used now (off, or held)?
//   addon("tiling")           what brings it: { id, name, line, icon, options, own, core, always ... }
//   auto("tiling")            is it on here while nobody chose (Atom Prefs moduleEnabled() says whether it's on)
//   options["faces.x.y"]      what's declared of an add-on's setting
// Nothing here says whether the add-on of one of Atom's own is on: that's a setting (Atom Prefs things()).
Item {
    id: things
    visible: false
    readonly property url root: Qt.resolvedUrl("../../")            // the repo's, which the files of Atom's own are named from
    readonly property string frame: Own.FRAME                       // (what a material has to be built with to be worn here)
    readonly property bool ready: file.answered                     // (the added ones are known: until then there may be one more)
    WatchedJson {
        id: file
        atOnce: true
        path: String(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/^file:\/\//, "") + "/.local/state/rice/addons.json"
    }
    readonly property var here: file.value || ({})
    readonly property var added: here.things || ({})
    readonly property var addons: Own.ADDONS.concat(here.addons || [])
    readonly property var leftOut: here.left_out || []

    function all(kind) { return (Own.THINGS[kind] || []).concat(added[kind] || []) }
    function get(kind, key) { return all(kind).find(t => t.key === key) || null }
    function at(path) { return path[0] === "/" ? "file://" + path : root + path }
    function program(run) { return run && run.length && run[0][0] !== "/" && run[0].indexOf("/") > 0 ? [String(at(run[0])).replace(/^file:\/\//, "")].concat(run.slice(1)) : run || [] }
    function away(widget) { return (here.addons || []).some(a => (a.widgets || []).indexOf(widget) >= 0) && !(added.bar || []).some(t => t.widget === widget) }
    function url(thing) { return thing && thing.file ? at(thing.file) : "" }
    function addon(id) { return addons.find(a => a.id === id) || null }
    function yours(thing) { const a = addon(thing.addon); return !a || !a.own }       // (somebody added it)
    function auto(id) {
        const a = addon(id), h = (here.auto || {})[id]
        return h !== undefined ? h : !!a && a.starts !== false
    }
    readonly property var options: {
        const out = {}
        const take = list => { for (const o of list || []) if (o.path.indexOf(".") > 0) out[o.path] = o }
        for (const a of addons) {
            if (!a.always) out["modules." + a.id + ".mode"] = { path: "modules." + a.id + ".mode", name: a.name, line: a.line, kind: "choice", of: ["auto", "on", "off"], names: ({ auto: "Automatic", on: "On", off: "Off" }), "default": "auto" }
            take(a.options)
        }
        for (const of of [Own.THINGS, added]) for (const kind in of) for (const t of of[kind]) take(t.options)
        Object.assign(had, out)
        return out
    }
    readonly property var had: ({})             // ... and what was ever declared since the shell started: QML of an add-on that's gone may still ask
}
