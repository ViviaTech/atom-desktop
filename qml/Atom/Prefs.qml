pragma Singleton
import QtQuick
import QtCore
import Rice
import "options.js" as Options

// Atom's settings as the shell uses them, read live from settings.json (~/.config/atom-plasma, written by atom/options: a
// replaced file is one change): one object for every widget in plasmashell (Atom is one module, one engine). What there is to
// set, what it can be and what it is until then is options.js, made from atom/options/table.py.
//   get("strip.look")           a setting, as it holds on every screen
//   get("taskbar.tint", pal)    ... on the screen whose palette `pal` is (or: whose display id it is): what's being tried on
//                               there, else its own, else everybody's, else the default
//   put("strip.look", "line")   chooses it, for everybody or for the screen whose display id comes last; null: as if nobody had
//   material(pal, part)         what a place is made of: "taskbar" | "launcher" | "panels" | "windows" | "keyboard" -> "solid"
//                               (Solid) | "satin" (Satin) | "aurora" (Aurora) | "matte" (Sanded glass) | "clear" (Blur) |
//                               "liquid" (Liquid glass) | "none" (Clear) | one somebody added
//   adds(place, pal)            what a place adds to it: its colour, the frost of Liquid glass, what keeps text readable there;
//                               also "taskbar.docked" (a window touches it) and "keyboard.keys". coat(), glass(): drawn
//   materialInfo(id)            the material as its add-on declares it, with its build (`qsb`: a url); null: Atom draws that one
//                               itself (Liquid glass), or there's none of that name
//   materialParams(id)          its options' values as a vector4d
//   moduleEnabled("marta.tides"), moduleOpt("marta.tides", "sea")  is an add-on on, and one of its options as it is;
//   setModuleOpt("marta.tides", "sea", 4)
//   things("button")            what the add-ons that are on bring (Rice Things has them all); optionsOf(thing): what one has to set
Item {
    id: prefs
    visible: false
    WatchedJson {
        id: file
        atOnce: true
        path: String(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/^file:\/\//, "") + "/.config/atom-plasma/settings.json"
    }
    readonly property var value: file.value || ({})             // the file as it is: only what was chosen
    readonly property string hours: get("clock.hours")          // (Rice Region counts by it)
    Component.onCompleted: Region.follow(prefs)
    // ---- a setting ----
    function at(data, path) {
        for (const k of path.split(".")) { if (data === null || typeof data !== "object") return undefined; data = data[k] }
        return data
    }
    // what's declared of it: { kind, default, each (a screen can have its own) ... }, null when there's none of that name
    function option(path) { return Options.OPTIONS[path] || Things.options[path] || Things.had[path] || null }
    // `v` as option `o` can have it (a number past an end is that end), undefined where it makes no sense: atom/options/kinds.py near()
    function near(o, v) {
        switch (o.kind) {
        case "switch": return (o.auto && v === "auto") || typeof v === "boolean" ? v : undefined
        case "number": {
            if (o.auto && v === "auto") return v
            if (typeof v !== "number" || !isFinite(v)) return undefined
            const n = Math.max(o.lo, Math.min(o.hi, v)), whole = [o.lo, o.hi, o.step].every(Number.isInteger)
            return whole ? Math.round(n) : Math.round(n * 1e4) / 1e4
        }
        case "choice": {
            const of = o.of || (o.there ? prefs[o.there] : null)
            return typeof v === "string" && (of ? of.indexOf(v) >= 0 : /^[\w./-]+$/.test(v)) ? v : undefined
        }
        case "colour": {
            const s = typeof v === "string" ? v.trim().toLowerCase() : null
            return s !== null && (s === "" || (o.auto && s === "auto") || o.roles.indexOf(s) >= 0 || /^#[0-9a-f]{6}$/.test(s)) ? s : undefined
        }
        case "text": return typeof v === "string" ? v.trim() : undefined
        case "list": return Array.isArray(v) ? v : undefined
        case "spot": {
            const rest = v !== null && typeof v === "object" ? o.rest[v.at] : undefined
            if (!rest) return v === "auto" ? v : undefined
            const far = [v.x === undefined ? rest[0] : v.x, v.y === undefined ? rest[1] : v.y]
            if (!far.every(n => typeof n === "number" && isFinite(n))) return undefined
            const [x, y] = far.map(n => Math.round(Math.max(-o.far, Math.min(o.far, n))))
            return { at: v.at, x: x, y: y }
        }
        }
        return v !== null && typeof v === "object" && !Array.isArray(v) ? v : undefined
    }
    // (a palette with a `_set` of its own, { setting: value }, wears that whatever is chosen: a picture of something else)
    function get(path, on) {
        const o = option(path)
        if (!o) { console.warn("Atom has no setting called", path); return undefined }
        return chosen(o, path, on)
    }
    // (a settings.json from before format 6 had "" and true as taskbar.docked's own defaults: treat them as "auto" until migrated)
    function fromFile(path, x, isScreen) {
        if ((value.version || 1) >= 6 || !path.startsWith("taskbar.docked.")) return x
        if (path === "taskbar.docked.tint" && x === "") return "auto"
        if (path === "taskbar.docked.readable" && x === true) return isScreen && at(value, path) === false ? true : "auto"
        return x
    }
    // (what's declared of it in hand: the options of a thing that's just going aren't in `option()` any more)
    function chosen(o, path, on) {
        const pal = on && typeof on === "object" ? on : null, v = (pal && pal.values) || ({})
        const id = pal ? (v._display ? v._display.id : "") : on || ""
        const worn = o.each ? tried("set", pal && pal.output) : trying && trying.set
        for (const x of [v._set && v._set[path], worn && worn[path], o.each && id ? fromFile(path, at((value.screens || {})[id], path), true) : undefined, fromFile(path, at(value, path), false)]) {
            const r = near(o, x)
            if (r !== undefined) return r
        }
        return o.default
    }
    // The choices go to atom/options, which looks at them, writes them and has the desktop follow; several made at once, or while
    // the last ones are being written, go together.
    property var unsaved: null
    property bool saving: false
    function put(path, v, screen) {
        const patch = unsaved || {}, keys = (screen ? ["screens", screen] : []).concat(path.split("."))
        let at = patch
        for (const k of keys.slice(0, -1)) at = at[k] = at[k] || {}
        at[keys[keys.length - 1]] = v === undefined ? null : v
        unsaved = patch
        Qt.callLater(save)
    }
    function save() {
        if (saving || !unsaved) return
        const patch = JSON.stringify(unsaved)
        unsaved = null
        Shell.act("settings", patch, () => { saving = true; sh.exec("prefs", [sh.home + "/.config/plasma-rice/rice.py", "settings", "patch", patch]) })
    }
    RiceShell {
        id: sh
        onNewData: (source, data) => {
            if (data["exit code"] !== 0) console.warn("Atom: a setting:", String(data["stderr"]).trim())
            prefs.saving = false
            prefs.save()
        }
    }

    // What's being tried on (customize/Choices.qml), worn at once: the command that keeps it follows, and then this goes.
    // { on: a screen's name or "all", set: { setting: value }, bar: { a bar style's option: value } }, or null
    property var trying: null
    function tried(what, screen) { return trying && trying[what] && (trying.on === "all" || (screen && trying.on === screen)) ? trying[what] : null }

    // ---- the materials ----
    readonly property url grain: Qt.resolvedUrl("grain.png")       // the matte finish's grain (Backdrop, previews)
    // The two styles, the same on every surface that wears them (measured on screenshots: the launcher and the
    // power page must match): the grain is always the TOP layer of a backdrop (over its veil and any scrim:
    // under a veil it faded to half), at this strength; the glass's veil is the power page's.
    readonly property real grainAlpha: 0.05
    readonly property real glassVeil: 0.52
    // the ones there are (an added one built for another frame than this one waits for its new build: atom/material_kit.py)
    readonly property var materialList: Things.all("material").filter(t => !t.frame || t.frame === Things.frame)
    readonly property var materials: materialList.map(t => t.key)
    readonly property var keyMaterials: [""].concat(materialList.filter(t => t.ground === "opaque" || t.ground === "wallpaper").map(t => t.key))
    readonly property var fields: {
        const out = {}
        for (const t of materialList) if (t.qsb) out[t.key] = Object.assign({}, t, { qsb: Things.at(t.qsb) })
        return out
    }
    function materialInfo(id) { return fields[id] || null }
    function material(pal, part) { return get(part + ".material", pal) }
    function materialParams(id) {
        const i = materialInfo(id), v = [0, 0, 0, 0]
        for (const [k, o] of ((i && i.options) || []).slice(0, 4).entries()) v[k] = chosen(o, o.path)
        return Qt.vector4d(v[0], v[1], v[2], v[3])
    }
    // how much of the screen's darkest surface lies over a field material on a surface carrying content (the
    // bar's islands, the sheets, the keyboard): the wallpaper and the mesh stay calm behind icons and text
    // (their surfaces.veil: Sanded glass and Clear 0.5, Aurora 0.3)
    function surfaceVeil(m) { const i = materialInfo(m); return i ? i.surfaces.veil : 0 }
    // the grain a material wears (Sanded glass 0.05, Satin 0.075; 0: none)
    function materialGrain(m) { const i = materialInfo(m); return i ? i.grain : 0 }
    // whether owners keep KWin's live blur under it (laid on what's live: Blur, Sanded glass)
    function materialBlurs(m) { const i = materialInfo(m); return !!i && i.ground === "live" }
    // true transparency (Clear): no fill and no KWin blur
    function materialTransparent(m) { const i = materialInfo(m); return !!i && i.ground === "transparent" }
    // see-through materials where content behind is visible (Clear, Blur, Sanded glass, Liquid glass, user live/transparent)
    function materialSeeThrough(m) { return m === "liquid" || materialBlurs(m) || materialTransparent(m) }
    // ---- what a place adds to its material ----
    // place -> which of them it has
    readonly property var addsOf: {
        const out = {}
        for (const path in Options.OPTIONS)
            if (path.endsWith(".tint")) {
                const place = path.slice(0, -5)
                out[place] = ["tint", "amount", "frost", "readable", "outline", "material"].filter(k => { const o = Options.OPTIONS[place + "." + k]; return !!o && o.there !== "materials" })
            }
        return out
    }
    function adds(place, pal) {
        const out = {}
        for (const k of addsOf[place] || []) out[k] = get(place + "." + k, pal)
        return out
    }
    // what `area` actually wears: for `taskbar.docked`, anything left as "auto" ("as the bar") follows `taskbar`
    function wornAdds(area, pal) {
        const a = adds(area, pal)
        if (area !== "taskbar.docked") return a
        const b = adds("taskbar", pal), out = {}
        for (const k in a) out[k] = a[k] === "auto" ? b[k] : a[k]
        return out
    }
    // nothing added: { setting: how it is until chosen }
    function asItComes(place) {
        const out = {}
        for (const k of addsOf[place] || []) out[place + "." + k] = Options.OPTIONS[place + "." + k].default
        return out
    }
    function isModified(place, pal) { const as = asItComes(place); return Object.keys(as).some(path => get(path, pal) !== as[path]) }
    // how much, where nothing was chosen `own`
    function amount(v, own) { return typeof v === "number" ? v : own }
    // The mixes: a material and what a place adds to it, under a name (atom/materials.py mixes()). [{ id, name, material, adds }]
    readonly property var mixes: {
        const t = get("mixes"), out = []
        for (const id in t) {
            const m = t[id], adds = {}
            if (!m || materials.indexOf(m.material) < 0) continue
            for (const k of addsOf.taskbar) {
                const o = Options.OPTIONS["taskbar." + k], v = near(o, (m.adds || {})[k])
                if (v !== undefined && v !== o.default) adds[k] = v
            }
            out.push({ id: id, name: String(m.name || id), material: m.material, adds: adds })
        }
        return out
    }
    // what wearing one on `place` sets
    function mixOn(mix, place) {
        const out = Object.assign({ [(place === "taskbar.docked" ? "taskbar" : place) + ".material"]: mix.material }, asItComes(place))
        for (const k in mix.adds) out[place + "." + k] = mix.adds[k]
        return out
    }
    function wearsMix(mix, place, pal) { const on = mixOn(mix, place); return Object.keys(on).every(path => get(path, pal) === on[path]) }
    function tintColor(tint, pal) {
        const base = pal ? pal.surfaceLowest : "#0d0f18"
        return tint === "surface" ? base : tint === "primary" ? (pal ? pal.primary : "#7aa2f7") : tint === "tertiary" ? (pal ? pal.tertiary : "#7dcfff")
             : tint === "accent" ? C.mix(base, pal ? pal.primary : "#7aa2f7", 0.25) : tint
    }
    readonly property real tintAmount: 0.25         // (a tint chosen without saying how much: atom/materials.py TINT_AMOUNT)
    // Liquid glass under text: its own tint and frost (LiquidGlass's "card", the reference's GlassCard)
    readonly property var cardGlass: ({ light: { color: "#ffffff", amount: 0.85, frost: 3 }, dark: { color: "#282828", amount: 0.62, frost: 3 } })
    // ...and as a control (the taskbar's islands: LiquidGlass's "glass")
    readonly property var controlGlass: ({ light: { color: "#ffffff", amount: 0.6, frost: 0 }, dark: { color: "#000000", amount: 0.6, frost: 0 } })
    // the glass a place wears: its own, but for what was chosen there. `control`: the taskbar's
    function glass(area, pal, control) {
        const own = (control ? controlGlass : cardGlass)[pal && pal.light ? "light" : "dark"], a = wornAdds(area, pal)
        return { color: a.tint ? tintColor(a.tint, pal) : own.color, amount: amount(a.amount, own.amount), frost: amount(a.frost, own.frost) }
    }
    // How much of the palette's darkest surface (the lightest, in a light one) must lie over `behind` (the worst that can
    // show there) for the text on it to reach 4.5:1, and the dim text 3:1 (atom/materials.py readable()).
    function readable(pal, behind) {
        if (!pal) return 0
        const reads = a => { const bg = C.mix(C.rgb(behind), C.rgb(pal.surfaceLowest), a); return C.contrast(pal.fg, bg) >= 4.5 && C.contrast(pal.fgDim, bg) >= 3 }
        if (reads(0)) return 0
        let lo = 0, hi = 0.94
        for (let i = 0; i < 10; i++) { const mid = (lo + hi) / 2; if (reads(mid)) hi = mid; else lo = mid }
        return hi
    }
    // How much shade "Keep text readable" would add over `behind` after the place's own colour/glass (0: text already reads)
    function readableNeed(area, mat, pal, behind, control) {
        if (!pal || !materialSeeThrough(mat)) return 0
        const a = wornAdds(area, pal), liquid = mat === "liquid"
        let bg = C.rgb(behind !== undefined ? behind : pal.light ? "#000000" : "#ffffff")
        if (liquid) { const g = glass(area, pal, control); bg = C.mix(bg, C.rgb(g.color), g.amount) }
        else if (a.tint) bg = C.mix(bg, C.rgb(tintColor(a.tint, pal)), amount(a.amount, tintAmount))
        return readable(pal, bg)
    }
    // What lies over a place's material `mat`: its tint (Liquid glass takes that as its own: glass()), then what keeps text
    // readable. `behind`: the worst that can show through (undefined: a window as bright as the text). -> { color, alpha }
    function coat(area, mat, pal, behind, control) {
        const a = wornAdds(area, pal), liquid = mat === "liquid"
        const tint = !liquid && a.tint ? { color: tintColor(a.tint, pal), alpha: amount(a.amount, tintAmount) } : { color: "transparent", alpha: 0 }
        if (!a.readable || !pal || !materialSeeThrough(mat)) return tint
        return over(tint, { color: pal.surfaceLowest, alpha: readableNeed(area, mat, pal, behind, control) })
    }
    // What a place's text lies on at its worst (a window as bright as the text behind see-through glass), with what the place adds
    // and a card's own veil over it; null where nothing shows through, or what keeps text readable is off (RicePalette.ground)
    function ground(area, mat, pal) {
        if (!pal || !materialSeeThrough(mat) || !wornAdds(area, pal).readable) return null
        let bg = C.rgb(pal.light ? "#000000" : "#ffffff")
        if (mat === "liquid") { const g = glass(area, pal, false); bg = C.mix(bg, C.rgb(g.color), g.amount) }
        const c = coat(area, mat, pal)
        return C.mix(C.mix(bg, C.rgb(c.color), c.alpha), pal.fg, 0.055)
    }
    // The on-screen keyboard's keys, over its material: a fill (`color` at `alpha`; the special keys a little
    // less), an outline, a material of their own ("": none), and the ink that reads on them.
    readonly property var ownKeys: ({ amount: 0.45, outline: 0.1 })
    function keys(pal) {
        const a = adds("keyboard.keys", pal), light = !!pal && pal.light
        const own = pal ? C.mix(light ? pal.surfaceLowest : pal.surfaceHigh, pal.fg, 0.1) : Qt.color("#30323c")
        const color = C.rgb(a.tint ? tintColor(a.tint, pal) : own)
        const alpha = amount(a.amount, a.material ? 0 : ownKeys.amount)
        const under = C.mix(pal ? pal.surfaceLowest : "#0d0f18", color, alpha)
        const flip = !!pal && C.contrast(pal.fg, under) < 4.5 && C.contrast(pal.surfaceLowest, under) > C.contrast(pal.fg, under)
        return { material: a.material, color: color, alpha: alpha, outline: amount(a.outline, ownKeys.outline),
                 ink: flip ? pal.surfaceLowest : pal ? pal.fg : "#ffffff", inkDim: flip ? C.alpha(pal.surfaceLowest, 0.75) : pal ? pal.fgDim : "#c0c0c0" }
    }
    // two layers, `b` over `a`, as one
    function over(a, b) {
        const out = b.alpha + a.alpha * (1 - b.alpha)
        if (out <= 0.001) return { color: "transparent", alpha: 0 }
        return { color: C.mix(C.alpha(a.alpha > 0 ? a.color : b.color, 1), C.alpha(b.alpha > 0 ? b.color : a.color, 1), b.alpha / out), alpha: out }
    }
    // the worst of the wallpaper under a taskbar (the palette's _barStrip, measured per edge)
    function behindStrip(strip, pal) {
        const s = strip || ({}), y = pal && pal.light ? s.lo : s.hi
        return y !== undefined ? C.grey(y) : s.lum !== undefined ? C.grey(s.lum) : undefined
    }
    // The docked taskbar's layer (the bar's plate, qml/AtomBar/GlassStyle.qml, and FloorWindow), `k` 0..1 as it docks. Over a material
    // that shows what's behind it follows how busy the wallpaper is there, and more once a window goes under the bar.
    function dockedLayer(mat, pal, strip, overflowing, k) {
        const a = wornAdds("taskbar.docked", pal), none = { color: "transparent", alpha: 0, frost: 0 }
        if (!(k > 0.001)) return none
        const own = coat("taskbar.docked", mat, pal, overflowing ? undefined : behindStrip(strip, pal), true)
        if (!a.readable || !pal || !materialSeeThrough(mat)) return { color: own.color, alpha: own.alpha * k, frost: 0 }
        const busy = strip && isFinite(Number(strip.busy)) ? Math.max(0, Math.min(1, Number(strip.busy))) : 0.25
        const calm = (overflowing ? Math.max(0.60, 0.34 + 0.36 * busy) : Math.min(0.66, 0.24 + 0.44 * busy)) * (mat === "liquid" ? 0.72 : 1)
        const col = C.mix(pal.surfaceLowest, C.mix(pal.primary, pal.tertiary, 0.5), pal.light ? 0.14 : 0.12)
        const l = own.alpha >= calm ? own : over(own, { color: col, alpha: (calm - own.alpha) / Math.max(0.001, 1 - own.alpha) })
        return { color: l.color, alpha: l.alpha * k, frost: mat === "liquid" && a.frost === "auto" ? (overflowing ? 12 : Math.round(4 + 10 * busy)) * k : 0 }
    }
    // ---- the add-ons: is one on ("on" | "off" | "auto": as it is by itself here), its options, what the ones that are on bring ----
    function moduleMode(id) { const m = at(value, "modules." + id + ".mode"); return m === "on" || m === "off" ? m : "auto" }
    function moduleEnabled(id) { const m = moduleMode(id), a = Things.addon(id); return !!a && (a.always || (m === "auto" ? Things.auto(id) : m === "on")) }
    function moduleOpt(id, key) { return get("modules." + id + ".config." + key) }
    function setModuleOpt(id, key, v) { put("modules." + id + ".config." + key, v) }
    function optionsOf(thing) { const out = {}; for (const o of thing.options || []) out[o.id] = chosen(o, o.path); return out }
    function things(kind) { return Things.all(kind).filter(t => moduleEnabled(t.addon)) }
}
