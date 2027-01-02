.pragma library
// What the places are written with: a row says which setting it's about; its name, its line, its values and how it's drawn come from what's
// declared of that setting (atom/options/table.py, an add-on's addon.json). Other rows name what draws them, rows/<t>Row.qml.

function opt(path, more) { return Object.assign({ t: "option", key: path, path: path }, more) }
function door(to, name, icon, sum, line, more) { return Object.assign({ t: "Door", key: "to " + (Array.isArray(to) ? to.join(".") : to), to: to, name: name, icon: icon, sum: sum || "", line: line || "" }, more) }
function acts(key, list, more) { return Object.assign({ t: "Acts", key: key, acts: list, name: "" }, more) }
function act(name, icon, line, run, more) { return Object.assign({ name: name, icon: icon, line: line, run: run }, more) }
function note(key, icon, name, line, acts, more) { return Object.assign({ t: "Note", key: key, icon: icon, name: name, line: line, acts: acts || [] }, more) }
function drawn(t, more) { return Object.assign({ t: t, key: t }, more) }
function group(id, name, rows, more) { return Object.assign({ id: id, name: name, rows: rows.filter(r => r) }, more) }
// is it of the screen looked at alone? A group says so (`here`), or its settings or actions do
const HERE_ROWS = { Add: true, Away: true, Online: true, Pins: true, Tiles: true }
const HERE_ACTS = { newBar: true, takeBar: true, copyBar: true, removeBar: true, addToBar: true, putBack: true, putAway: true, putIslandAway: true,
                    swapWidget: true, splitWidget: true, moveWidget: true, moveIsland: true, addWidget: true, removeWidget: true,
                    widgetPress: true, widgetFlip: true, widgetMove: true, widgetAnswer: true, widgetFont: true, widgetPage: true, widgetWindow: true,
                    wall: true, anyWall: true, addWall: true, pickUp: true, placeWidget: true, sizeWidget: true, depthApart: true }
const ONLY_HERE_ACTS = { newBar: true, takeBar: true, removeBar: true, addToBar: true, putBack: true, putAway: true, putIslandAway: true,
                         swapWidget: true, splitWidget: true, moveWidget: true, moveIsland: true,
                         widgetPress: true, widgetFlip: true, widgetMove: true, widgetAnswer: true, widgetFont: true, widgetPage: true, widgetWindow: true, pickUp: true, placeWidget: true, sizeWidget: true }
function mine(c, g) {
    return g.here === true || (g.rows || []).some(r => {
        if (!r) return false
        if (HERE_ROWS[r.t]) return true
        if ((r.t === "Acts" || r.t === "Note") && (r.acts || []).some(a => a && HERE_ACTS[a.run])) return true
        return (r.path ? [r] : r.t === "Many" ? r.of : []).some(q => {
            const p = String(q.path || "")
            if (p.startsWith("bar.") || p.startsWith("widget.")) return true
            const o = q.option || c.option(p)
            return !!o && (o.each === true || o.own === true)
        })
    })
}
function onlyHere(c, g) {
    return (g.rows || []).some(r => {
        if (!r) return false
        if (r.t === "Away" || r.t === "Pins" || r.t === "Tiles" || (r.t === "Add" && r.run === "addToBar")) return true
        if (String(r.path || "").startsWith("widget.")) return true
        return (r.t === "Acts" || r.t === "Note") && (r.acts || []).some(a => a && ONLY_HERE_ACTS[a.run])
    })
}
// what pressing a screen's tag on a sheet will copy (Sheet.qml)
function copyInfo(place, here, other) {
    const h = here || "this screen", o = other || "that screen"
    const by = {
        wall: { about: "Copies this screen's wallpaper.", put: "Every screen wears " + h + "'s wallpaper.", take: "This screen wears " + o + "'s wallpaper." },
        desktop: { about: "Copies this screen's desktop widgets, where they stand, and its file settings.", put: "Every screen gets " + h + "'s desktop widgets and file settings.", take: "This screen gets " + o + "'s desktop widgets and file settings." },
        taskbar: { about: "Copies this screen's taskbar: style, material, place and widgets. Each screen keeps its own size and shortcut.", put: "Every other screen gets " + h + "'s taskbar (each keeps its own size and shortcut).", take: "This screen gets " + o + "'s taskbar (keeps its own size and shortcut)." },
        look: { about: "Copies this screen's whole look: wallpaper, colours, materials, widgets and taskbar. Each screen keeps its own size.", put: "Every other screen wears " + h + "'s whole look (each keeps its own size).", take: "This screen wears " + o + "'s whole look (keeps its own size)." },
        colours: { about: "Copies this screen's mood, accents and strength.", put: "Every screen gets " + h + "'s colours.", take: "This screen gets " + o + "'s colours." },
        windows: { about: "Copies this screen's windows material, colour and frost.", put: "Every screen gets " + h + "'s windows material.", take: "This screen gets " + o + "'s windows material." },
        launcher: { about: "Copies this screen's launcher material, colour and frost.", put: "Every screen gets " + h + "'s launcher material.", take: "This screen gets " + o + "'s launcher material." },
        panels: { about: "Copies this screen's panels and keyboard materials, colour and frost.", put: "Every screen gets " + h + "'s panel materials.", take: "This screen gets " + o + "'s panel materials." },
        screens: { about: "Copies this screen's UI size.", put: "Every screen gets " + h + "'s UI size.", take: "This screen gets " + o + "'s UI size." }
    }
    return by[place] || { about: "Copies this screen's settings here.", put: "Every screen gets " + h + "'s settings here.", take: "This screen gets " + o + "'s settings here." }
}

// what a depth effect that's on (`on`) is waiting for: its one download, the pictures it looks at, or in words what stopped it
function depth(c, on) {
    const j = on ? c.depthNow : null, mb = n => Math.round((n || 0) / 1e6)
    if (!j) return null
    if (j.state === "error") return note("depth", "error", "The depth effect isn't ready", j.message || "It couldn't be installed.", [act("Try again", "refresh", "Without a connection it goes on by itself once there is one.", "depthAgain")], { bad: true })
    if (j.state === "setup") return note("depth", "download", "Getting the depth effect", j.step === "model" ? "What it sees with: " + mb(j.done) + " of " + mb(j.total) + " MB." : "What it runs on. This takes a minute.", [], { progress: j.progress })
    return j.state === "working" ? note("depth", "layers", "Looking at the wallpaper", "What stands in front is found once for each picture.", [], { progress: j.progress }) : null
}
// what a choice of it says while it isn't on this computer yet
function depthCost(c, line) { const d = c.depth; return d && !d.installed ? { line: line + " Turning it on downloads " + (d.modelMB + d.runtimeMB) + " MB, once." } : {} }

// Atom's settings that stand with what they change, beside those it has of its own (a widget of the desktop or the lock
// screen by its id; the taskbar's: taskbar.js OWN)
const ALSO = { clock: ["clock.hours"], lock: ["clock.hours"] }
function also(id) { return (ALSO[id] || []).map(p => opt(p)) }

// what an add-on's thing has to set; `but`: those with a row of their own
function options(thing, but) { return ((thing && thing.options) || []).filter(o => !o.hidden && o.kind !== "object" && o.kind !== "list" && (but || []).indexOf(o.id) < 0).map(o => opt(o.path, { option: o })) }

// ---- what a place is made of: the same for the taskbar, the launcher, the panels, windows and the keyboard on screen ----
function material(c, area, name, line) {
    const keys = area === "keyboard.keys", docked = area === "taskbar.docked", from = docked ? "taskbar" : area
    const mat = c.get(from + ".material"), info = c.material(mat), adds = c.addsOf(area), liquid = mat === "liquid", glass = c.glass(area)
    const tint = c.get(area + ".tint"), barTint = docked ? c.get("taskbar.tint") : "", effTint = docked && tint === "auto" ? barTint : tint, out = []
    if (!docked) {
        out.push(group("mat", "", [drawn("Materials", { path: area + ".material", area: area, none: keys })]))
        const own = options(info).map(r => Object.assign(r, { line: info.name + "'s own: it changes everywhere " + info.name + " is worn." }))
        out.push(group("own " + mat, own.length ? info.name : "", own))
    }
    const baseShade = keys ? (mat ? 0 : c.ownKeys.amount) : liquid ? glass.amount : c.tintAmount
    const barAmount = docked ? c.get("taskbar.amount") : "auto", shade = docked && typeof barAmount === "number" ? barAmount : baseShade
    const barFrost = docked ? c.get("taskbar.frost") : "auto", ownFrost = docked && typeof barFrost === "number" ? barFrost : glass.frost
    const idle = !docked && c.readableIdle ? c.readableIdle(area, mat) : null
    out.push(group("adds", docked ? "Over it then" : "On this one", [
        adds.indexOf("tint") >= 0 && opt(area + ".tint", docked
            ? { none: "None added", autoName: "As the bar", autoLine: "Follows the taskbar's own colour.", autoIcon: "dock_to_bottom", asTint: barTint, line: tint && tint !== "auto" ? "" : undefined }
            : { none: "None added", line: tint ? "" : undefined }),
        adds.indexOf("amount") >= 0 && (keys || liquid || effTint) && opt(area + ".amount", docked ? { own: shade, autoName: "As the bar" } : { own: shade }),
        adds.indexOf("frost") >= 0 && liquid && opt(area + ".frost", docked ? { own: ownFrost, autoName: "As the bar" } : { own: glass.frost }),
        adds.indexOf("outline") >= 0 && opt(area + ".outline", { own: c.ownKeys.outline }),
        adds.indexOf("readable") >= 0 && c.seesThrough(mat) && !(area === "windows" && c.blurs(mat)) && opt(area + ".readable", docked
            ? { t: "Choice", autoName: "As the bar", of: [["auto", "As the bar", "Follows the taskbar's own setting."], [true, "On", "Just enough shade behind the words when a window touches it."], [false, "Off", "No extra readability shade when a window touches it."]] }
            : idle || {})]))
    if (docked && c.touched(area))
        out.push(group("do", "", [acts("do", [act("As the bar", "restart_alt", "Follow the taskbar's own colour, strength, frost and readable text.", "plain", { with: area })])]))
    const shared = adds.filter(k => k !== "material")
    const same = c.surfaces.every(p => c.get(p + ".material") === mat
        && shared.every(k => c.addsOf(p).indexOf(k) < 0 || JSON.stringify(c.get(p + "." + k)) === JSON.stringify(c.get(area + "." + k))))
    if (!docked && !keys) out.push(group("do", "", [acts("do", [
        c.touched(area) && act("Keep as a mix", "bookmark_add", (info ? info.name : "It") + " with these choices, under a name, to wear anywhere.", "keepMix", { with: area }),
        c.touched(area) && act("As it comes", "restart_alt", (info ? info.name : "It") + " with nothing added.", "plain", { with: area }),
        !same && act("Use it everywhere", "select_all", "Its material, colour and frost on the taskbar, launcher, panels, windows and keyboard on screen.", "everywhere", { with: { area: area, material: mat } })].filter(x => x))].filter(r => r.acts.length)))
    return { name: name, icon: "texture", line: line || "What it's made of.", groups: out }
}
