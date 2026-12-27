.pragma library
.import "rows.js" as R
.import "kde.js" as Kde

// The desktop: the widgets on the wallpaper, each with its own sheet: what its addon.json has to set, or KDE's own settings of one of KDE's.
const could = c => c.things("widget").map(t => R.drawn("Add", { key: "add " + t.key, name: t.name, line: t.line, icon: t.icon, run: "addWidget", with: t.key }))
const theirs = c => c.kdeCould.map(w => R.drawn("Add", { key: "add " + w.id, name: w.name, line: w.description || "", symbol: w.symbol, theme: w.icon, run: "addWidget", with: w.id }))
const place = {
    id: "desktop", layer: true, name: "Desktop", icon: "widgets", line: "What stands on the wallpaper: the clock, widgets, your files.", words: "widgets add gadgets files icons", pose: "flat", owns: ["desk.", "files."],
    sum: c => { const all = c.widgets.concat(c.kdeThere); return all.map(w => w.name).slice(0, 2).join(", ") + (all.length > 2 ? " +" + (all.length - 2) : "") || "Nothing on it" },
    groups: c => [
        R.group("things", c.widgets.length + c.kdeThere.length ? "Widgets" : "", c.widgets.map(w => R.door(w.id, w.name, w.thing.icon || "widgets", w.sum, w.thing.line))
            .concat(c.kdeThere.map(w => R.door(w.id, w.name, "", "KDE's", w.line, { theme: w.icon })))),
        c.widgets.length + c.kdeThere.length ? null : R.group("none", "", [R.note("none", "widgets", "Nothing on it", c.pictured ? "Drag something onto the picture, or press it under there." : "The clock, a calendar, sticky notes: it's all in the list.")]),
        R.group("more", "", [R.door("all", "Add a widget", "add_circle", "", "Atom's, add-ons' and KDE's, by name.")]),
        R.group("files", "Files", [R.opt("files.show", { wide: true })].concat(c.get("files.show") !== true ? [] : [R.opt("files.size", { wide: true }), R.opt("files.order"), R.opt("files.across"), R.opt("files.gap"), R.opt("files.names"), R.opt("files.locked")]))].filter(g => g),
    adding: "Put it on the desktop",
    adds: c => could(c).concat(theirs(c)),
    parts: {
        all: c => ({ name: "Add a widget", icon: "add_circle", line: "Press one and it finds a calm spot; drag it from there.", groups: [
            R.group("atom", "Atom's and add-ons'", could(c)), R.group("kde", "KDE's and others'", theirs(c))] })
    },
    applet: (c, at) => { const k = at.length === 2 ? c.kdeThere.find(x => x.id === at[1]) : null; return k ? k.applet : null },
    part: (c, id) => {
        const w = c.widgets.find(x => x.id === id), k = w ? null : c.kdeThere.find(x => x.id === id)
        if (k) return { name: k.name, icon: "widgets", theme: k.icon, line: k.line, tools: [R.act("Remove", "delete", "Takes it off this desktop. Undo brings it back as it was.", "removeWidget", { with: id, quiet: true })],
            groups: [R.group("where", "On the desktop", [R.acts("move", [c.pictured && R.act("Pick it up", "open_with", "The arrows move it, Enter leaves it there, Esc puts it back.", "pickUp", { with: ["widget", id] }),
                R.act("Smaller", "remove", "It keeps its shape.", "sizeWidget", { with: [id, 0.85] }), R.act("Bigger", "add", "It keeps its shape.", "sizeWidget", { with: [id, 1.18] })].filter(a => a), { name: "Its place and size" })])].concat(Kde.groups(c.book)) }
        if (!w) return null
        const has = k => (w.thing.options || []).some(o => o.id === k), p = "desk." + id + "."
        const own = R.options(w.thing, ["face", "place", "size", "back", "depth"]).map(r => Object.assign(r, { path: p + r.option.id, key: p + r.option.id }))
        const face = has("face") && c.thing("face", c.get(p + "face"))
        return { name: w.name, icon: w.thing.icon, line: w.thing.line, tools: [R.act("Remove", "delete", "Takes it off this desktop. What you set of it is kept.", "removeWidget", { with: id, quiet: true })], groups: [
            R.group("own", "", [has("face") && R.drawn("Faces", { path: p + "face", desk: true })].concat(own, R.also(w.thing.key))),
            R.group("face", face && (face.options || []).length ? face.name : "", R.options(face)),
            R.group("where", "On the desktop", [has("place") && R.drawn("Spot", { path: p + "place", widget: id }), has("size") && R.opt(p + "size"), has("back") && R.opt(p + "back"), has("depth") && !c.pictured && R.opt(p + "depth", R.depthCost(c, c.option(p + "depth").line))])],
            tray: has("depth") ? "Depth" : "", under: has("depth") ? [R.opt(p + "depth")] : [] }
    }
}
