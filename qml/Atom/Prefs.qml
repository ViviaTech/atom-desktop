pragma Singleton
import QtQuick
import QtCore
import Rice
import "materials/builtin.js" as BuiltinMaterials

// The shell's own settings, read live from the rice's settings.json (~/.config/atom-plasma, written by rice.py:
// a replaced file is one change): one object for every widget in plasmashell (Atom is one module, one engine).
//   material(pal, part)  what a screen's surfaces are made of (atom/materials.py; the palette's _materials):
//                  part "taskbar" | "launcher" | "windows" -> "solid" (Solid) | "satin" (Satin) | "aurora" (Aurora)
//                  | "matte" (Sanded glass) | "clear" (Blur) | "liquid" (Liquid glass) | "none" (Clear) | yours
//   materialInfo(id)  a field material's manifest and build (qml/Atom/materials: builtin.js for Atom's own, yours
//                  from ~/.local/state/rice/materials.json, `rice.py material add`), or null (liquid, unknown)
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
    function materialParams(id) {
        const i = materialInfo(id)
        const own = (value.material_params || {})[id] || {}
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
    // whether owners keep KWin's live blur under it (Blur, and materials of the "live" kind)
    function materialBlurs(m) { const i = materialInfo(m); return !!i && i.kind === "live" }
    function material(pal, part) {
        const m = pal && pal.values && pal.values._materials ? pal.values._materials[part] : undefined
        if (materials.indexOf(m) >= 0)
            return m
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
