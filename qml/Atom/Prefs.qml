pragma Singleton
import QtQuick
import QtCore
import Rice

// The shell's own settings, read live from the rice's settings.json (~/.config/atom-plasma, written by rice.py:
// a replaced file is one change): one object for every widget in plasmashell (Atom is one module, one engine).
//   material(pal, part)  what a screen's surfaces are made of (atom/materials.py; the palette's _materials):
//                  part "taskbar" | "launcher" | "windows" -> "solid" (Solid) | "satin" (Satin) | "aurora" (Aurora)
//                  | "matte" (Sanded glass) | "clear" (Blur) | "liquid" (Liquid glass) | "none" (Clear)
//   backdropStyle, barStyle  the settings before per-screen materials (backdrop.style, bar.style): what material()
//                  answers for a palette that has no _materials yet
//   launcherSize   the launcher's own size on each screen's standard size (rice.py launcher size F)
//   launcherStyle  which launcher opens: "simplified" (Stage.qml) or a folder of the launcher's styles/ with a
//                  Stage.qml ("atom"); rice.py launcher style NAME
//   deskBacking    the desk clock's backing (com.viviatech.desk ClockWindow): "off", "auto" (where the spot is busy:
//                  layout.py's `backing`) or "always"; rice.py desk backing MODE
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
    readonly property var materials: ["solid", "satin", "aurora", "matte", "clear", "liquid", "none"]
    // how much of the screen's darkest surface lies over a field material on a surface carrying content (the
    // bar's islands, the sheets, the keyboard): the wallpaper and the mesh stay calm behind icons and text
    function surfaceVeil(m) { return m === "matte" || m === "none" ? 0.5 : m === "aurora" ? 0.3 : 0 }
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
