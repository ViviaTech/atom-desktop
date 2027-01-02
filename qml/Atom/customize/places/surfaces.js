.pragma library
.import "rows.js" as R

// The layers that are mostly a material: windows, the launcher, the panels and what's in them; and the pointer over them all.
const windows = {
    id: "windows", layer: true, name: "Windows", icon: "select_window", line: "Their material, corners, buttons and shadow.", words: "title bar decoration frame material glass blur transparent", pose: "open", owns: ["windows."],
    sum: c => c.said("windows.material"),
    groups: c => {
        const own = c.get("windows.frame") === c.option("windows.frame").default       // (the frame whose measures are chosen here: atom/options/kdekeys.py)
        return [
            R.group("mat", "", [R.door("material", "Material", "texture", c.said("windows.material"), "Of the windows that let it through.", { mat: "windows" })]),
            R.group("frame", "Frame", [R.opt("windows.bar", own ? {} : { of: [["normal", "Normal"], ["none", "None"]] }), R.opt("windows.side"), R.opt("windows.buttons"), R.opt("windows.corners"), own && R.opt("windows.shadow"), R.opt("windows.border"), R.opt("windows.frame")])]
    },
    parts: { material: c => R.material(c, "windows", "Material", "Of the windows that let it through.") }
}
const launcher = {
    id: "launcher", layer: true, name: "Launcher", icon: "blur_on", line: "Its style, its material and its size.", words: "start menu apps search", pose: "open", owns: ["launcher."],
    sum: c => c.said("launcher.style") + ", " + c.said("launcher.material").toLowerCase(),
    groups: c => [R.group("mat", "", [R.door("material", "Material", "texture", c.said("launcher.material"), "What it's made of, its colour and its frost.", { mat: "launcher" })]),
        R.group("g", "Style", [R.drawn("Launchers", { path: "launcher.style", name: "" }), c.get("launcher.style") === "atom" && R.opt("launcher.rings"), R.opt("launcher.size", { wide: true })])],
    parts: { material: c => R.material(c, "launcher", "Material") }
}
// what some of them have of Atom's own settings, beside their add-on's
const OF = {
    notifications: () => [R.opt("notices.corner"), R.opt("notices.stay", { wide: true })],
    clipboard: () => [R.opt("clipboard.keeps", { wide: true }), R.opt("clipboard.pictures", { wide: true })]
}
const SWITCHER = "Going through your windows, with the key held.", OSD = "What shows for a moment while you turn them."
const panels = {
    id: "panels", layer: true, name: "Panels", icon: "dashboard", line: "What opens over the desktop: the Control Center, the calendar, notifications, the window switcher.", words: "popups sheets", pose: "open", owns: ["panels.", "keyboard."],
    sum: c => c.said("panels.material") + ", " + c.panels.length + " of them",
    groups: c => [
        R.group("g", "Every panel", [R.door("material", "Material", "texture", c.said("panels.material"), "Every panel wears it, and widgets on glass.", { mat: "panels" })]),
        R.group("each", "One by one", c.panels.map(p => R.door(p.key, p.name, p.icon, "", p.line, { keys: c.keysOf(p) })).concat([
            R.door("switcher", "Window switcher", "select_window", c.said("switcher.shows"), SWITCHER, { keys: c.keysOf({ key: "switcher" }) }),
            R.door("osd", "Volume and brightness", "volume_up", c.get("osd.on") ? c.said("osd.place") : "Off", OSD),
            R.door("keyboard", "Keyboard on screen", "keyboard", c.said("keyboard.material"), "Its material, its keys and when it opens.")]))],
    parts: {
        material: c => R.material(c, "panels", "Material"),
        switcher: c => ({ name: "Window switcher", icon: "select_window", line: SWITCHER, words: "alt tab task", groups: [
            R.group("open", "", [R.drawn("Key", { panel: { key: "switcher", name: "the window switcher" }, name: "Opens with" })]),
            R.group("own", "Its own settings", [R.opt("switcher.shows"), R.opt("switcher.all", { wide: true })])] }),
        osd: c => ({ name: "Volume and brightness", icon: "volume_up", line: OSD, words: "osd pop-up", groups: [
            R.group("g", "", [R.opt("osd.on", { wide: true }), c.get("osd.on") && R.opt("osd.place"), c.get("osd.on") && R.opt("osd.number", { wide: true })]),
            c.get("osd.on") ? R.group("see", "", [R.acts("see", [R.act("See it now", "visibility", "Where it stands and how it looks, on this screen.", "announce")])]) : null].filter(g => g) }),
        keyboard: c => ({ name: "Keyboard on screen", icon: "keyboard", line: "Its material, its keys and when it opens.", groups: [
            R.group("g", "", [R.door("material", "Material", "texture", c.said("keyboard.material"), "What it's made of.", { mat: "keyboard" }), R.door("keys", "Its keys", "keyboard_keys", c.said("keyboard.keys.material") || "Plain", "What the keys are made of."), R.opt("keyboard.size", { wide: true })]),
            R.group("open", "When it opens", [R.opt("pad.osk_auto", { wide: true }), R.opt("pad.osk_position")])] })
    },
    part: (c, id) => {
        const p = c.panels.find(x => x.key === id)
        if (!p) return null
        return { name: p.name, icon: p.icon, line: p.line, groups: [
            R.group("open", "", [R.drawn("Key", { panel: p, name: "Opens with" })]),
            id === "control" ? R.group("switches", "", [R.drawn("Switches", { name: "Its switches" })]) : null,
            R.group("own", id === "control" ? "" : "Its own settings", (OF[id] ? OF[id](c) : []).concat(R.options(p), R.options(c.module(p.addon)))),
            R.group("see", "", [!c.canOpenPanel || c.canOpenPanel(p)
                ? R.acts("see", [R.act("Open it", "open_in_new", "On this screen, as its key would.", "openPanel", { with: p.key })])
                : R.note("need", "widgets", "Not on the taskbar", "Put its widget on the taskbar to open this panel.")])].filter(g => g && g.rows.length) }
    },
    // (a panel's part can have the keyboard's material and keys under it)
    deeper: (c, ids) => ids[0] !== "keyboard" ? null : ids[1] === "material" ? R.material(c, "keyboard", "Material") : ids[1] === "keys" ? R.material(c, "keyboard.keys", "Its keys", "What the keys are made of.") : null
}
const pointer = {
    id: "pointer", layer: true, name: "Pointer", icon: "arrow_selector_tool", line: "Which one, how big, and how you find it again.", words: "cursor mouse arrow", pose: "near", tray: "Pointer",
    sum: c => c.said("pointer.theme"),
    groups: c => [R.group("g", "", [R.drawn("Pointers", { path: "pointer.theme" }), R.opt("pointer.size", { wide: true }), R.opt("pointer.shake", { wide: true })])]
}
