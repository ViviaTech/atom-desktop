.pragma library
.import "rows.js" as R

// The desktop: the widgets on the wallpaper, each with its own sheet (what its addon.json has to set).
const place = {
    id: "desktop", layer: true, name: "Desktop", icon: "widgets", line: "What stands on the wallpaper: the clock, widgets, your files.", words: "widgets add gadgets files icons", pose: "flat", owns: ["desk.", "files."],
    sum: c => c.widgets.map(w => w.name).slice(0, 2).join(", ") + (c.widgets.length > 2 ? " +" + (c.widgets.length - 2) : "") || "Nothing on it",
    groups: c => [
        R.group("things", c.widgets.length ? "Widgets" : "", c.widgets.map(w => R.door(w.id, w.name, w.thing.icon || "widgets", w.sum, w.thing.line))),
        c.pictured ? (c.widgets.length ? null : R.group("none", "", [R.note("none", "widgets", "Nothing on it", "Drag something onto the picture, or press it under there.")])) : R.group("more", c.widgets.length ? "One more" : "Put something on it", c.things("widget").map(t => R.door(t.key, t.name, t.icon || "widgets", "", t.line, { t: "Add", key: "add " + t.key, run: "addWidget", with: t.key }))),
        R.group("files", "Files", [R.opt("files.show", { wide: true })].concat(c.get("files.show") !== true ? [] : [R.opt("files.size", { wide: true }), R.opt("files.order"), R.opt("files.across"), R.opt("files.gap"), R.opt("files.names"), R.opt("files.locked")]))].filter(g => g),
    adding: "Put it on the desktop",
    adds: c => c.things("widget").map(t => R.drawn("Add", { name: t.name, line: t.line, icon: t.icon, run: "addWidget", with: t.key })),
    part: (c, id) => {
        const w = c.widgets.find(x => x.id === id)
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
