pragma Singleton
import QtQuick
import QtCore
import Rice
import "materials/builtin.js" as BuiltinMaterials

// The shell's own settings, read live from the rice's settings.json (~/.config/atom-plasma, written by rice.py:
// a replaced file is one change): one object for every widget in plasmashell (Atom is one module, one engine).
//   material(pal, part)  what a screen's surfaces are made of (atom/materials.py; the palette's _materials):
//                  part "taskbar" | "launcher" | "sheets" | "windows" | "keyboard" -> "solid" (Solid) | "satin" (Satin) | "aurora" (Aurora)
//                  | "matte" (Sanded glass) | "clear" (Blur) | "liquid" (Liquid glass) | "none" (Clear) | yours
//   materialInfo(id)  a field material's manifest and build (qml/Atom/materials: builtin.js for Atom's own, yours
//                  from ~/.local/state/rice/materials.json, `rice.py material add`), or null (liquid, unknown)
//   adds(area, pal), coat(...), glass(...)  what a place adds to its material: its colour, the frost of Liquid glass,
//                  and what keeps text readable there (settings material_places)
//   materialParams(id)  its parameters' values as a vector4d (settings material_params.<id> over its defaults)
//   backdropStyle, barStyle  the settings before per-screen materials (backdrop.style, bar.style): what material()
//                  answers for a palette that has no _materials yet
//   launcherSize   the launcher's own size on each screen's standard size (rice.py launcher size F)
//   launcherStyle  which launcher opens: "simplified" (Stage.qml) or a folder of the launcher's styles/ with a
//                  Stage.qml ("atom"); rice.py launcher style NAME
//   deskBacking    the desk clock's backing (com.viviatech.desk ClockWindow): "off", "auto" (where the spot is busy:
//                  layout.py's `backing`) or "always"; rice.py desk backing MODE
//   deskDate       the desk clock's date: "auto" (full; short on a stacked clock or where the full one doesn't fit),
//                  "short", "long" (wherever it fits) or "off"; rice.py desk date MODE
//   barFollow      the taskbar's islands on the pointer's screen alone (true), or on every screen
//   barGpus        the taskbar's GPU rings (com.viviatech.sysstats): "busiest" (one ring, the busiest awake GPU's) or
//                  "each" (a ring per GPU); rice.py bar gpus MODE
Item {
    id: prefs
    visible: false
    WatchedJson {
        id: file
        path: String(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/^file:\/\//, "") + "/.config/atom-plasma/settings.json"
    }
    readonly property var value: file.value || ({})
    readonly property url grain: Qt.resolvedUrl("grain.png")       // the matte finish's grain (Backdrop, previews)
    // The two styles, the same on every surface that wears them (measured on screenshots: the launcher and the
    // power page must match): the grain is always the TOP layer of a backdrop (over its veil and any scrim:
    // under a veil it faded to half), at this strength; the glass's veil is the power page's.
    readonly property real grainAlpha: 0.05
    readonly property real glassVeil: 0.52
    readonly property string backdropStyle: {
        const st = (value.backdrop || value.blur || {}).style
        return ["solid", "satin", "aurora", "clear", "liquid", "noise", "none"].indexOf(st) >= 0 ? st : "matte"
    }
    readonly property string barStyle: value.bar && ["satin", "aurora", "matte", "clear", "liquid", "none"].indexOf(value.bar.style) >= 0 ? value.bar.style : "solid"
    // your materials, as `rice.py material add/sync` built them: only the ones built against this frame
    WatchedJson {
        id: userMaterialsFile
        path: String(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/^file:\/\//, "") + "/.local/state/rice/materials.json"
    }
    readonly property var userMaterials: {
        const v = userMaterialsFile.value
        const out = {}
        if (v && v.materials)
            for (const id in v.materials) {
                const i = v.materials[id]
                if (i && i.frame === BuiltinMaterials.FRAME && !BuiltinMaterials.MATERIALS[id] && String(i.qsb || "").startsWith("file://"))
                    out[id] = i
            }
        return out
    }
    readonly property var materials: ["solid", "satin", "aurora", "matte", "clear", "liquid", "none"].concat(Object.keys(userMaterials))
    function materialInfo(id) { return BuiltinMaterials.MATERIALS[id] || userMaterials[id] || null }
    // What's being tried on (look/LookWindow.qml), worn at once: the command that keeps it follows, and then this goes.
    // { on: a screen's name or "all", materials: { part: id }, adds: { area: all that's chosen there }, bar: { option: value },
    //   params: { material: { param: value } } }, or null
    property var trying: null
    function tried(what, screen) { return trying && trying[what] && screen && (trying.on === "all" || trying.on === screen) ? trying[what] : null }
    function materialParams(id) {
        const i = materialInfo(id)
        const own = Object.assign({}, (value.material_params || {})[id] || {}, (trying && trying.params || {})[id] || {})
        const v = [0, 0, 0, 0]
        const ps = i && i.params ? i.params : []
        for (let k = 0; k < ps.length && k < 4; k++) {
            const x = Number(own[ps[k].id])
            v[k] = own[ps[k].id] !== undefined && isFinite(x) ? Math.max(ps[k].min, Math.min(ps[k].max, x)) : ps[k].default
        }
        return Qt.vector4d(v[0], v[1], v[2], v[3])
    }
    // how much of the screen's darkest surface lies over a field material on a surface carrying content (the
    // bar's islands, the sheets, the keyboard): the wallpaper and the mesh stay calm behind icons and text
    // (the manifests' surfaces.veil: Sanded glass and Clear 0.5, Aurora 0.3)
    function surfaceVeil(m) { const i = materialInfo(m); return i ? i.surfaceVeil : 0 }
    // the grain a material wears (Sanded glass 0.05, Satin 0.075; 0: none)
    function materialGrain(m) { const i = materialInfo(m); return i ? i.grain : 0 }
    // whether owners keep KWin's live blur under it (Blur, Sanded glass, and user materials of the "live" kind)
    function materialBlurs(m) { const i = materialInfo(m); return !!i && i.kind === "live" }
    // true transparency (Clear, and user materials of the "transparent" kind): no fill and no KWin blur
    function materialTransparent(m) { const i = materialInfo(m); return !!i && i.kind === "transparent" }
    // see-through materials where content behind is visible (Clear, Blur, Sanded glass, Liquid glass, user live/transparent)
    function materialSeeThrough(m) { return m === "liquid" || materialBlurs(m) || materialTransparent(m) }
    // ---- what a place adds to its material (atom/materials.py AREAS, MODIFIERS): settings material_places.<area>, and
    // material_places.<display id>.<area> over it for the screen whose palette `pal` is. null: the material's own.
    readonly property var places: {
        if (value.material_places) return value.material_places
        // (surface_modifiers, before 2.0's alpha 3: a 0 or "" in it is nothing chosen; atom/materials.py _places)
        const out = {}, old = value.surface_modifiers || {}
        for (const a in old) {
            const e = old[a] || {}, now = out[a] = {}
            if (e.adaptive === false) now.readable = false
            if (e.tint && e.tintAlpha) { now.tint = e.tint; now.amount = e.tintAlpha }
            if (e.frost) now.frost = e.frost
        }
        return out
    }
    function adds(area, pal) {
        const v = (pal && pal.values) || ({}), t = v._places || places, d = v._display ? v._display.id : ""     // (_places: a mix's picture, tools/nested)
        const on = tried("adds", pal && pal.output)
        const raw = on && on[area] ? on[area] : Object.assign({}, t[area] || {}, d && t[d] && t[d][area] ? t[d][area] : {})
        const num = (v, hi) => typeof v === "number" && isFinite(v) ? Math.max(0, Math.min(hi, v)) : null
        const s = String(raw.tint || ""), m = raw.material ? materialInfo(raw.material) : null
        return {
            readable: raw.readable !== false,
            tint: ["surface", "accent", "primary", "tertiary"].indexOf(s) >= 0 || /^#[0-9a-fA-F]{6}$/.test(s) ? s : "",
            amount: num(raw.amount, 1), frost: num(raw.frost, 24), outline: num(raw.outline, 1),
            material: m && (m.kind === "opaque" || m.kind === "wallpaper") ? raw.material : ""
        }
    }
    // The mixes: a material and what a place adds to it, under a name (settings material_mixes; atom/materials.py mixes()).
    // [{ id, name, material, adds }]
    readonly property var mixes: {
        const t = value.material_mixes || {}, out = []
        for (const id in t) {
            const m = t[id]
            if (m && typeof m === "object" && materials.indexOf(m.material) >= 0) out.push({ id: id, name: String(m.name || id), material: m.material, adds: m.adds || {} })
        }
        return out
    }
    // the values of a palette whose `area` has a mix's choices instead of its own (to draw one)
    function valuesWith(pal, area, mix) {
        const v = (pal && pal.values) || {}, d = v._display ? v._display.id : "", t = Object.assign({}, v._places || places)
        t[area] = mix.adds
        if (t[d]) { t[d] = Object.assign({}, t[d]); delete t[d][area] }
        return Object.assign({}, v, { _places: t })
    }
    function wearsMix(mix, area, pal, mat) {
        return mat === mix.material && JSON.stringify(adds(area, pal)) === JSON.stringify(adds(area, { values: valuesWith(pal, area, mix) }))
    }
    // it's anything but the material as it comes
    function isModified(area, pal) {
        const a = adds(area, pal)
        return !a.readable || !!a.tint || a.amount !== null || a.frost !== null || a.outline !== null || !!a.material
    }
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
        const own = (control ? controlGlass : cardGlass)[pal && pal.light ? "light" : "dark"], a = adds(area, pal)
        return { color: a.tint ? tintColor(a.tint, pal) : own.color, amount: a.amount !== null ? a.amount : own.amount,
                 frost: a.frost !== null ? a.frost : own.frost }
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
    // What lies over a place's material `mat`: its tint (Liquid glass takes that as its own: glass()), then what keeps text
    // readable. `behind`: the worst that can show through (undefined: a window as bright as the text). -> { color, alpha }
    function coat(area, mat, pal, behind, control) {
        const a = adds(area, pal), liquid = mat === "liquid"
        const tint = !liquid && a.tint ? { color: tintColor(a.tint, pal), alpha: a.amount !== null ? a.amount : tintAmount } : { color: "transparent", alpha: 0 }
        if (!a.readable || !pal || !materialSeeThrough(mat)) return tint
        let bg = C.rgb(behind !== undefined ? behind : pal.light ? "#000000" : "#ffffff")
        if (liquid) { const g = glass(area, pal, control); bg = C.mix(bg, C.rgb(g.color), g.amount) }
        else if (tint.alpha > 0) bg = C.mix(bg, C.rgb(tint.color), tint.alpha)
        return over(tint, { color: pal.surfaceLowest, alpha: readable(pal, bg) })
    }
    // What a place's text lies on at its worst (a window as bright as the text behind see-through glass), with what the place adds
    // and a card's own veil over it; null where nothing shows through, or what keeps text readable is off (RicePalette.ground)
    function ground(area, mat, pal) {
        if (!pal || !materialSeeThrough(mat) || !adds(area, pal).readable) return null
        let bg = C.rgb(pal.light ? "#000000" : "#ffffff")
        if (mat === "liquid") { const g = glass(area, pal, false); bg = C.mix(bg, C.rgb(g.color), g.amount) }
        const c = coat(area, mat, pal)
        return C.mix(C.mix(bg, C.rgb(c.color), c.alpha), pal.fg, 0.055)
    }
    // The on-screen keyboard's keys (area "keys"), over its material: a fill (`color` at `alpha`; the special keys a little
    // less), an outline, a material of their own ("": none), and the ink that reads on them.
    readonly property var ownKeys: ({ amount: 0.45, outline: 0.1 })
    function keys(pal) {
        const a = adds("keys", pal), light = !!pal && pal.light
        const own = pal ? C.mix(light ? pal.surfaceLowest : pal.surfaceHigh, pal.fg, 0.1) : Qt.color("#30323c")
        const color = C.rgb(a.tint ? tintColor(a.tint, pal) : own)
        const alpha = a.amount !== null ? a.amount : a.material ? 0 : ownKeys.amount
        const under = C.mix(pal ? pal.surfaceLowest : "#0d0f18", color, alpha)
        const flip = !!pal && C.contrast(pal.fg, under) < 4.5 && C.contrast(pal.surfaceLowest, under) > C.contrast(pal.fg, under)
        return { material: a.material, color: color, alpha: alpha, outline: a.outline !== null ? a.outline : ownKeys.outline,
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
        const a = adds("taskbar_docked", pal), none = { color: "transparent", alpha: 0, frost: 0 }
        if (!(k > 0.001)) return none
        const own = coat("taskbar_docked", mat, pal, overflowing ? undefined : behindStrip(strip, pal), true)
        if (!a.readable || !pal || !materialSeeThrough(mat)) return { color: own.color, alpha: own.alpha * k, frost: 0 }
        const busy = strip && isFinite(Number(strip.busy)) ? Math.max(0, Math.min(1, Number(strip.busy))) : 0.25
        const calm = (overflowing ? Math.max(0.60, 0.34 + 0.36 * busy) : Math.min(0.66, 0.24 + 0.44 * busy)) * (mat === "liquid" ? 0.72 : 1)
        const col = C.mix(pal.surfaceLowest, C.mix(pal.primary, pal.tertiary, 0.5), pal.light ? 0.14 : 0.12)
        const l = own.alpha >= calm ? own : over(own, { color: col, alpha: (calm - own.alpha) / Math.max(0.001, 1 - own.alpha) })
        return { color: l.color, alpha: l.alpha * k, frost: mat === "liquid" && a.frost === null ? (overflowing ? 12 : Math.round(4 + 10 * busy)) * k : 0 }
    }
    function material(pal, part) {
        const on = tried("materials", pal && pal.output)
        if (on && materials.indexOf(on[part]) >= 0)
            return on[part]
        const all = pal && pal.values && pal.values._materials ? pal.values._materials : ({})
        // (a palette from before the panels and the keyboard had their own)
        const m = all[part] || all[part === "sheets" ? "taskbar" : part === "keyboard" ? "windows" : part]
        if (materials.indexOf(m) >= 0)
            return m
        if (part === "sheets")
            return barStyle
        return part === "taskbar" ? barStyle : part === "launcher" ? (backdropStyle === "noise" ? "none" : backdropStyle) : "clear"
    }
    readonly property string launcherStyle: {
        const v = value.launcher ? String(value.launcher.style || "") : ""
        return /^[a-z0-9-]+$/.test(v) ? v : "simplified"
    }
    // the selector (the focus's highlight: the launcher's pages, Atom Settings): a style of Rice Selector, built in
    // (fade, glide) or ~/.config/atom-plasma/selectors/<id>; rice.py selector NAME
    readonly property string selectorStyle: {
        const v = value.selector ? String(value.selector.style || "") : ""
        return /^[a-z0-9-]+$/.test(v) ? v : "fade"
    }
    readonly property string deskBacking: {
        const v = value.desk ? String(value.desk.backing || "") : ""
        return ["off", "auto", "always"].indexOf(v) >= 0 ? v : "auto"
    }
    readonly property string deskDate: {
        const v = value.desk ? String(value.desk.date || "") : ""
        return ["auto", "short", "long", "off"].indexOf(v) >= 0 ? v : "auto"
    }
    readonly property bool barFollow: !(value.bar && value.bar.follow === false)
    readonly property string barGpus: value.bar && String(value.bar.gpus || "") === "each" ? "each" : "busiest"
    readonly property real launcherSize: {
        const v = value.launcher ? Number(value.launcher.size) : 1
        return v > 0 ? Math.max(0.6, Math.min(2, v)) : 1
    }
    // Unified Modules (settings.json `modules.<id>.{mode, enabled, config}` + legacy `features.<id>`):
    // live-watched across every plasmoid
    readonly property var modules: value.modules || ({})
    readonly property var features: value.features || ({})
    function moduleMode(id) {
        const m = modules[id]
        if (m) {
            const mm = String(m.mode || "").toLowerCase()
            if (mm === "on" || mm === "off" || mm === "auto") return mm
            if (typeof m.enabled === "boolean") return m.enabled ? "on" : "off"
        }
        const f = features[id]
        if (f !== undefined && f !== null) {
            const fs = String(f).toLowerCase()
            if (fs === "on" || fs === "true" || fs === "1") return "on"
            if (fs === "off" || fs === "false" || fs === "0") return "off"
            if (fs === "auto") return "auto"
        }
        return "auto"
    }
    function moduleEnabled(id, fallback) {
        const mm = moduleMode(id)
        if (mm === "on") return true
        if (mm === "off") return false
        return fallback === undefined ? true : !!fallback
    }
    function moduleOpt(id, key, fallback) {
        const m = modules[id]
        const c = m && m.config ? m.config : null
        if (c && c[key] !== undefined && c[key] !== null) return c[key]
        return fallback
    }
}
