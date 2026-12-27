.pragma library
.import "rows.js" as R
.import "kde.js" as Kde

// The taskbar: its style, where it stands, what it's made of, how it behaves, what's on it; and the app drawer ("strip" inside).
const EDGES = [["bottom", "Bottom"], ["top", "Top"], ["left", "Left"], ["right", "Right"]]
const LENGTHS = [["fill", "Whole edge"], ["fit", "As needed"], ["custom", "By hand"]]
const HIDES = [["none", "It stays", "Windows stop at its edge."], ["dodgewindows", "It gives way", "To a window that needs its room."], ["autohide", "It hides", "Until the pointer reaches its edge."], ["windowsgobelow", "It goes over", "Windows go on under it."]]

const DOCKS = [["adaptive", "Under a window"], ["opaque", "Always"], ["translucent", "Never"]]
const ZONES = [["start", "Start"], ["center", "Centre"], ["end", "End"]]
const KINDS = [["atom", "Atom's"], ["module", "Add-ons"], ["button", "Buttons"], ["kde", "KDE's and others'"]]
// what Atom's own widgets open, where that's set
const OPENS = { "com.viviatech.launcher": ["launcher"], "com.viviatech.status": ["panels", "control"], "com.viviatech.clock": ["panels", "calendar"], "com.viviatech.glimpse": ["taskbar", "strip"], "com.viviatech.sysstats": ["panels", "stats"],
                "com.viviatech.storage": ["panels", "stats"], "com.viviatech.network": ["panels", "stats"], "com.viviatech.button#atom/clipboard": ["panels", "clipboard"] }
// how thick it can be: things on it grow along, and past this their proportions go
const thick = c => { const n = c.arrangement.usualThickness || 52, now = Number(c.get("bar.window.thickness")) || n; return [Math.min(now, Math.round(Math.min(n, 52) * 0.65)), Math.max(now, Math.round(Math.max(n, 52) * 1.8))] }
// what the style worn there follows, of what a panel can do (its addon.json: `honours`)
const does = c => (c.thing("style", c.get("bar.style")) || {}).honours || ["position", "alignment", "length", "opacity"]
const px = (key, name, line, lo, hi, step) => R.opt("bar.window." + key, { t: "Number", name: name, line: line, option: { kind: "number", lo: lo, hi: hi, step: step, unit: "px" } })

const place = {
    id: "taskbar", layer: true, name: "Taskbar", icon: "bottom_navigation", line: "Its look, its place, everything on it, and the app drawer.", words: "panel dock bar islands widgets pins",
    pose: c => c.arrangement.bar && c.pictured ? "bar" : "flat",
    sum: c => c.barNow ? [c.nameOf("style", c.get("bar.style")), c.said("taskbar.material").toLowerCase()].join(", ") : "None here",
    groups: c => {
        const theirs = R.group("kde", "", c.kdePanels.map(k => R.note("kde " + k.bar, "swap_horiz", "There's a panel of KDE's here", "Atom can take it over: what's on it stays, with its settings. Undo gives it back.", [R.act("Make it Atom's", "auto_fix", "", "takeBar", { with: k.bar, strong: !c.barNow })])))
        if (!c.barNow) return [theirs, c.kdePanels.length ? null : R.group("none", "", [R.note("none", "info", "No taskbar of Atom's here", "It could get one like the other screens'.", [R.act("Add one", "add", "", "newBar", { strong: true })])]), strip(c)].filter(g => g)
        const style = c.thing("style", c.get("bar.style")) || {}, follows = does(c)
        const bars = c.arrangement.named, second = c.arrangement.second
        return [
            R.group("which", "", [bars.length > 1 && R.opt("bar.which", { t: "Choice", name: "Which one", line: "This screen has " + (bars.length === 2 ? "two" : bars.length) + ". Or press it in the picture.", of: bars.map(b => [b.id, b.name]), run: "pickBar" })]),
            theirs,
            R.group("style", "", [R.drawn("Styles", { path: "bar.style", name: "Style" })].concat((style.options || []).map(o => R.opt("bar.option." + o.id, { option: o })))),
            R.group("where", "Where it stands", [
                follows.indexOf("position") >= 0 && R.opt("bar.window.location", { half: follows.indexOf("length") >= 0, t: "Edge", name: "Edge", line: "The side of the screen it's on.", of: EDGES }),
                follows.indexOf("length") >= 0 && R.opt("bar.window.lengthMode", { half: follows.indexOf("position") >= 0, t: "Choice", name: "Length", line: "How much of its edge it takes.", of: LENGTHS.filter(l => l[0] !== "custom" || c.get("bar.window.lengthMode") === "custom") }),
                follows.indexOf("alignment") >= 0 && c.get("bar.window.lengthMode") !== "fill" && R.opt("bar.window.alignment", { t: "Choice", name: "Where on it", line: "Along its edge.", of: [["left", "Start"], ["center", "Centre"], ["right", "End"]] }),
                px("thickness", "Thickness", "What's on it grows along.", thick(c)[0], thick(c)[1], 1)]),
            R.group("more", "", [
                R.door("material", "Material", "texture", c.said("taskbar.material"), "What it's made of.", { mat: "taskbar" }),
                R.door("behaves", "How it behaves", "motion_mode", (HIDES.find(h => h[0] === c.get("bar.window.hiding")) || ["", ""])[1], "When it hides, and on which screen it is."),
                follows.indexOf("opacity") >= 0 && R.door("docked", "When a window touches it", "vertical_align_bottom", (DOCKS.find(d => d[0] === c.get("bar.window.opacity")) || ["", ""])[1], "When it becomes one calm plate, and what lies over it."),
                R.door("exact", "Exact measures", "straighten", "", "How long it is, and how far along its edge.")]),
            R.group("on", "What's on it", [c.arrangement.ways.length > 1 && R.opt("bar.way", { t: "Choice", name: "Start from", line: "What it doesn't have waits under the picture, with its settings.", of: c.arrangement.ways.map(w => [w.id, w.name, (w.line || "") + (w.id === style.layout ? " It goes well with " + style.name + "." : "")]), run: "arrangeBar" }),
                R.drawn("Things", { key: "islands", name: "", of: c.arrangement.islands.map(i => ({ key: i.id, to: [i.id], name: i.name, sum: i.items.length > 1 ? i.items.length + " widgets" : "", icon: "crop_7_5" })) })]),
            strip(c),
            R.group("more of them", "", [R.acts("bars", [
                bars.length < 2 && !c.all && R.act("A second one here", "add", "Small, on another edge, with what you like on it.", "newBar"),
                c.many && !second && R.act("Copy it to the other screens", "content_copy", "Its look, its place and what's on it, on each of them.", "copyBar")].filter(a => a))].filter(r => r.acts.length))]
    },
    tools: c => c.arrangement.second || c.many && !c.all && c.barNow ? [R.act("Remove", "delete", (c.arrangement.second ? "This one goes, with what's on it." : "This screen has none then.") + " Undo brings it back as it was.", "removeBar", { quiet: true })] : [],
    parts: {
        material: c => R.material(c, "taskbar", "Material"),
        docked: c => { const m = R.material(c, "taskbar.docked", "When a window touches it", "When it becomes one calm plate, and what lies over it.")
            return Object.assign(m, { groups: [R.group("when", "", [R.opt("bar.window.opacity", { t: "Choice", name: "It becomes one plate", line: "The gaps close and its islands become one.", of: DOCKS })]), R.group("over", "Over it then", [])].concat(m.groups) }) },
        exact: c => { const w = c.shown.w || 2560, h = c.shown.h || 1440, side = ["left", "right"].indexOf(c.get("bar.window.location")) >= 0, edge = side ? h : w, own = c.get("bar.window.lengthMode") === "custom"
            return { name: "Exact measures", icon: "straighten", line: "How long it is, and how far along its edge.", groups: [R.group("g", "", [
                R.opt("bar.window.lengthMode", { t: "Choice", name: "Length", line: "By hand: as long as you say.", of: LENGTHS }),
                own && px("minimumLength", "Shortest", "However little is on it.", 160, edge, 10), own && px("maximumLength", "Longest", "Past it, things fold.", 160, edge, 10),
                c.get("bar.window.lengthMode") !== "fill" && px("offset", "Moved along it", "From where it would stand.", 0, Math.round(edge / 2), 5),
                (does(c).indexOf("floating") >= 0 || c.get("bar.window.floats") === "panel") && R.opt("bar.window.floats", { t: "Choice", name: "Off its edge", line: "A small gap between it and the edge of the screen.", of: [["off", "On the edge"], ["panel", "It floats"]] })])] } },
        all: c => ({ name: "Add a widget", icon: "add_circle", line: "It gets an island of its own; drag it from there, or drag it straight onto one.", groups: [
            R.group("away", c.arrangement.away.length ? "Put away" : "", c.arrangement.away.map(w => R.drawn("Away", { key: "away " + w.id, name: w.name, line: w.line, symbol: w.symbol, icon: w.icon, id: w.id })))]
            .concat(KINDS.map(k => R.group(k[0], k[1], c.arrangement.more.filter(w => w.group === k[0]).map(w => R.drawn("Add", { key: "add " + w.id, name: w.name, line: w.description || "", symbol: w.symbol, theme: w.icon, run: "addToBar", with: w.id }))))) }),
        behaves: c => ({ name: "How it behaves", icon: "motion_mode", line: "When it hides, and on which screen it is.", groups: [R.group("g", "", [
            R.opt("bar.window.hiding", { t: "Choice", name: "With windows", line: "What it does when a window needs the room.", of: HIDES }),
            !c.arrangement.every && R.opt("bar.window.focusShortcut", { t: "Key", name: "The key that goes to it", line: "The keyboard is on it then: Tab walks along." }),
            c.many && R.opt("taskbar.follow")])] }),
        strip: c => ({ name: "App drawer", icon: drawn(c), line: "The open windows of every screen, along an edge of its own.", pose: c.arrangement.drawer === "top" ? "lean2" : "flat", groups: [
            R.group("where", "", [R.opt("strip.edge", { t: "Edge", of: EDGES, is: c.arrangement.drawer, taken: c.arrangement.edges, says: "The app drawer" })]),
            R.group("rest", "At rest", [R.opt("strip.show"), c.get("strip.show") && R.opt("strip.look"), c.get("strip.show") && R.opt("strip.height"), R.opt("strip.hold")]),
            R.group("open", "Open", [R.opt("strip.size"), R.opt("strip.order"), R.opt("strip.pictures"), ["left", "right"].indexOf(c.arrangement.drawer) < 0 && R.opt("strip.names"), R.opt("strip.music")])] })
    },
    // an island, and a widget on it. One alone on its island: both on one sheet.
    part: (c, id) => {
        const i = c.arrangement.island(id), one = i && i.items.length === 1 ? i.items[0] : null
        if (!i) return null
        const p = "bar.island." + id + "."
        return { name: i.name, icon: "crop_7_5", line: one ? one.line : "Its place, its look, and what's on it.", tools: [R.act("Put away", "do_not_disturb_on", "Off the taskbar. It waits under the picture, with its settings.", "putIslandAway", { with: id, quiet: true })],
            groups: (one ? ownOf(c, one) : [R.group("things", "", [R.drawn("Things", { key: "widgets", name: "", moves: true, of: i.items.map(w => ({ key: String(w.id), to: [String(w.id)], name: w.name, sum: w.shows ? "" : "Shows when there's something", symbol: w.symbol, icon: w.icon })) })])]).concat([
                R.group("look", one ? "On the taskbar" : "", c.islandOptions.map(o => R.opt(p + o.id, { option: o }))),
                R.group("where", one && c.islandOptions.length ? "" : "On the taskbar", [R.opt(p + "zone", { t: "Choice", name: "Where", line: "Or drag it along the bar.", of: ZONES }), moves("moveIsland", id, one ? [instead(one.id)] : [])])]) }
    },
    deeper: (c, ids) => {
        const i = c.arrangement.island(ids[0]), w = i && i.items.find(x => String(x.id) === ids[1])
        if (!w || ids.length > 2) return null
        return { name: w.name, icon: w.symbol || "widgets", line: w.line, tools: [R.act("Put away", "do_not_disturb_on", "Off the taskbar. It waits under the picture, with its settings.", "putAway", { with: w.id, quiet: true })],
            groups: ownOf(c, w).concat([R.group("where", "On the taskbar", [moves("moveWidget", w.id, [R.act("Its own island", "call_split", "Right beside this one.", "splitWidget", { with: w.id }), instead(w.id)])])]) }
    },
    adding: "Put it on the taskbar",
    adds: c => c.arrangement.away.map(w => R.drawn("Add", { name: w.name, line: w.line, symbol: w.symbol, run: "putBack", with: w.id })).concat(c.arrangement.more.map(w => R.drawn("Add", { name: w.name, line: w.description || "", symbol: w.symbol, run: "addToBar", with: w.id }))),
    // (a widget by its number alone, or one that's on another island by now)
    way: (c, at) => { const w = at[at.length - 1], i = at.length === 3 ? c.arrangement.island(at[1]) : null
        return at.length === 2 && w in c.arrangement.things && !c.arrangement.island(w) || at.length === 3 && w in c.arrangement.things && !(i && i.items.length > 1 && i.items.some(x => String(x.id) === w)) ? c.arrangement.path(w) : at },
    applet: (c, at) => {
        const i = at.length > 1 ? c.arrangement.island(at[1]) : null, w = !i ? null : at.length === 3 ? c.arrangement.things[at[2]] : i.items.length === 1 ? i.items[0] : null
        return w && w.own ? w.applet : null
    }
}
// what each of Atom's own widgets has to set
const ICONS = [["bell", "notifications"], ["mic", "mic"], ["wifi", "wifi"], ["bt", "bluetooth"], ["vol", "volume_up"], ["bat", "battery_full"]]
const icons = but => R.drawn("Many", { key: "icons", name: "Shown", line: "What's on the taskbar. The rest stays in the Control Center.", words: "tray volume wifi battery", across: 3, says: ["on the taskbar", "only in its panel"],
    of: ICONS.filter(i => i[0] !== but).map(i => ({ path: "taskbar.tray." + i[0], icon: i[1] })) })
const OWN = {
    "com.viviatech.launcher": c => {
        const yours = c.get("taskbar.launcher.mark") === "yours"
        return [R.opt("taskbar.launcher.mark", { of: [["atom", "Atom"], ["os", c.system], ["yours", "Yours"]] }), yours && R.opt("taskbar.launcher.own", { t: "Icon" }),
            yours && R.acts("file", [R.act("A picture of yours", "add_photo_alternate", "From your files instead.", "markFile")]), R.opt("taskbar.launcher.opens")]
    },
    "com.viviatech.glimpse": (c, w) => [R.drawn("Pins", { key: "pins", name: "Pinned", line: "Drag one to its place, or press it for more.", words: "favourites favorites dock apps", with: w.id }), R.opt("taskbar.pins.run"),
        R.opt("taskbar.pins.badge"), R.opt("taskbar.pins.fold")],
    "com.viviatech.sysstats": c => [R.opt("taskbar.sys.cpu"), R.opt("taskbar.sys.mem"), c.gpus > 0 && R.opt("taskbar.sys.gpu"), c.gpus > 1 && c.get("taskbar.sys.gpu") && R.opt("taskbar.gpus")],
    "com.viviatech.status": () => [icons(), R.opt("taskbar.tray.apps"), R.opt("taskbar.tray.opens")],
    "com.viviatech.quick": () => [icons("bell")],
    "com.viviatech.session": () => [R.opt("taskbar.power.opens")],
    "com.viviatech.clock": () => [R.opt("taskbar.clock.date"), R.opt("taskbar.clock.secs"), R.opt("clock.hours")]
}
// what a widget has to set of its own
function ownOf(c, w) {
    const adds = w.module ? R.options(c.module(w.module)) : [], theirs = w.module ? c.panels.find(x => x.addon === w.module) : null
    const opens = theirs ? ["panels", theirs.key] : OPENS[w.plugin], p = theirs || (opens && opens[0] === "panels" ? c.panels.find(x => x.key === opens[1]) : null)
    return (w.own ? Kde.groups(c.book) : []).concat([
        R.group("own", "", (OWN[w.plugin] ? OWN[w.plugin](c, w) : []).concat(adds)),
        R.group("opens", "", [opens && (p ? R.door(opens, p.name, p.icon, "", "What it opens: " + p.line[0].toLowerCase() + p.line.slice(1), { whole: true, keys: c.keysOf(p) })
            : opens[0] === "launcher" ? R.door(opens, "The launcher", "blur_on", c.said("launcher.style"), "What it opens: its style, its material and its size.", { whole: true })
            : opens[1] === "strip" ? R.door(opens, "App drawer", drawn(c), sum(c), "Their windows, along an edge of its own.", { whole: true }) : null)])])
}
function moves(run, id, more) { return R.acts("move", [R.act("Earlier", "arrow_back", "One place towards the start.", run, { with: [id, -1] }), R.act("Later", "arrow_forward", "One place towards the end.", run, { with: [id, 1] }), R.act("Pick it up", "open_with", "The arrows move it, Enter leaves it there, Esc puts it back.", "pickUp", { with: [run === "moveWidget" ? "item" : "island", id] })].concat(more || []), { name: "Move it" }) }
function instead(id) { return R.act("Another instead", "swap_horiz", "Something else in the same place. This one waits under the picture.", "swapWidget", { with: id }) }
// the app drawer: the edge it's on here, as its sign and in words
const drawn = c => "border_" + (c.arrangement.drawer || "top")
const sum = c => (EDGES.find(e => e[0] === c.arrangement.drawer) || ["", "No room"])[1] + (c.get("strip.show") ? "" : ", hidden")
function strip(c) { return R.group("strip", "The open windows", [R.opt("taskbar.windows", { name: "" }), c.get("taskbar.windows") !== "bar" && R.door("strip", "App drawer", drawn(c), sum(c), "The open windows of every screen, along an edge of its own.")]) }
