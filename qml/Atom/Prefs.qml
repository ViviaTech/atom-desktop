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
    // whether owners keep KWin's live blur under it (Blur, Sanded glass, and user materials of the "live" kind)
    function materialBlurs(m) { const i = materialInfo(m); return !!i && i.kind === "live" }
    // true transparency (Clear, and user materials of the "transparent" kind): no fill and no KWin blur
    function materialTransparent(m) { const i = materialInfo(m); return !!i && i.kind === "transparent" }
    // see-through materials where content behind is visible (Clear, Blur, Sanded glass, Liquid glass, user live/transparent)
    function materialSeeThrough(m) { return m === "liquid" || materialBlurs(m) || materialTransparent(m) }
    // composable local surface modifiers (settings `surface_modifiers.<area>`): explicit per-area layers over the
    // pure base material. Only `taskbar_docked` defaults to adaptive readability; every other area defaults to pure.
    readonly property var surfaceModifierMap: value.surface_modifiers || ({})
    function surfaceModifiers(area) {
        const defAdaptive = area === "taskbar_docked"
        const raw = surfaceModifierMap && surfaceModifierMap[area] ? surfaceModifierMap[area] : ({})
        const adaptive = typeof raw.adaptive === "boolean" ? raw.adaptive : defAdaptive
        const clamp = (x, lo, hi) => { const n = Number(x); return isFinite(n) ? Math.max(lo, Math.min(hi, n)) : lo }
        const t = String(raw.tint || "").trim()
        return {
            adaptive: adaptive,
            scrim: raw.scrim !== undefined ? clamp(raw.scrim, 0, 1) : 0,
            tint: t,
            tintAlpha: raw.tintAlpha !== undefined ? clamp(raw.tintAlpha, 0, 1) : 0,
            frost: raw.frost !== undefined ? clamp(raw.frost, 0, 24) : 0
        }
    }
    function hasLocalModifiers(area) {
        const m = surfaceModifiers(area)
        return m.adaptive || m.scrim > 0.001 || (!!m.tint && m.tintAlpha > 0.001) || m.frost > 0.01
    }
    function localModifierLabel(area) {
        const m = surfaceModifiers(area), parts = []
        if (m.adaptive) parts.push("Adaptive")
        if (m.scrim > 0.001) parts.push("Scrim " + Math.round(m.scrim * 100) + "%")
        if (m.tint && m.tintAlpha > 0.001) parts.push("Tint " + Math.round(m.tintAlpha * 100) + "%")
        if (m.frost > 0.01) parts.push("Frost " + Math.round(m.frost) + "px")
        return parts.join(" · ")
    }
    function resolveTintColor(tintKey, pal) {
        const k = String(tintKey || "").trim()
        if (k === "surface") return pal ? pal.surfaceLowest : "#0d0f18"
        if (k === "primary") return pal ? pal.primary : "#7aa2f7"
        if (k === "tertiary") return pal ? pal.tertiary : "#7dcfff"
        if (k === "accent") return pal ? C.mix(pal.surfaceLowest, pal.primary, 0.25) : "#182038"
        if (/^#[0-9a-fA-F]{6}$/.test(k)) return k
        return pal ? pal.surfaceLowest : "#0d0f18"
    }
    // Composes two tint/scrim layers (bottom `a` then top `b`) into a single {color, alpha} for single-pass shaders.
    function combineTint(aColor, aAlpha, bColor, bAlpha) {
        const a1 = Math.max(0, Math.min(1, Number(aAlpha) || 0))
        const a2 = Math.max(0, Math.min(1, Number(bAlpha) || 0))
        if (a1 <= 0.001 && a2 <= 0.001) return { color: "transparent", alpha: 0 }
        if (a1 <= 0.001) return { color: C.rgb(bColor), alpha: a2 }
        if (a2 <= 0.001) return { color: C.rgb(aColor), alpha: a1 }
        const outA = a2 + a1 * (1 - a2)
        const c1 = C.rgb(aColor), c2 = C.rgb(bColor)
        const w1 = a1 * (1 - a2) / outA, w2 = a2 / outA
        return { color: Qt.rgba(c1.r * w1 + c2.r * w2, c1.g * w1 + c2.g * w2, c1.b * w1 + c2.b * w2, 1), alpha: outA }
    }
    // resolves a surface modifier's fixed scrim + hue tint into {color, alpha} (adaptive layers compose on top)
    function modifierTint(area, pal) {
        const m = surfaceModifiers(area)
        const sc = m.scrim > 0.001 ? { color: pal ? pal.surfaceLowest : "#0d0f18", alpha: m.scrim } : { color: "transparent", alpha: 0 }
        const tn = m.tint && m.tintAlpha > 0.001 ? { color: resolveTintColor(m.tint, pal), alpha: m.tintAlpha } : { color: "transparent", alpha: 0 }
        return combineTint(sc.color, sc.alpha, tn.color, tn.alpha)
    }
    // Composable readability + local modifier layer for the docked taskbar (shared identically by Style.qml and
    // FloorWindow.qml). Opaque materials keep zero adaptive overlay; see-through materials (Clear, Blur, Sanded
    // glass, Liquid glass) scale an accent-harmonized tint (and glass frost) with wallpaper busyness / overflow.
    function dockedLayer(mat, pal, stripInfo, overflowing, dockFactor) {
        const k = Math.max(0, Math.min(1, dockFactor === undefined ? 1 : Number(dockFactor)))
        if (k <= 0.001) return { color: "transparent", alpha: 0, frost: 0 }
        const dm = surfaceModifiers("taskbar_docked")
        const fixed = modifierTint("taskbar_docked", pal)
        let adaColor = "transparent", adaAlpha = 0, adaFrost = 0
        if (dm.adaptive && materialSeeThrough(mat)) {
            const busy = stripInfo && stripInfo.busy !== undefined && isFinite(Number(stripInfo.busy))
                ? Math.max(0, Math.min(1, Number(stripInfo.busy))) : 0.25
            const baseSurface = pal ? pal.surfaceLowest : "#0d0f18"
            const accMid = pal ? C.mix(pal.primary, pal.tertiary, 0.5) : "#7aa2f7"
            adaColor = C.mix(baseSurface, accMid, pal && pal.light ? 0.14 : 0.12)
            const rawA = overflowing ? Math.max(0.60, 0.34 + 0.36 * busy) : Math.min(0.66, 0.24 + 0.44 * busy)
            adaAlpha = mat === "liquid" ? rawA * 0.72 : rawA
            if (mat === "liquid")
                adaFrost = overflowing ? 12 : Math.round(4 + 10 * busy)
        }
        const comb = combineTint(adaColor, adaAlpha * k, fixed.color, fixed.alpha * k)
        return { color: comb.color, alpha: comb.alpha, frost: (dm.frost + adaFrost) * k }
    }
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
