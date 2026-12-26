.pragma library
.import "rows.js" as R

// The layers that are mostly a material: windows, the launcher, the panels and what's in them.
const windows = {
    id: "windows", layer: true, name: "Windows", icon: "select_window", line: "What they're made of, where they let it through.", words: "title bar decoration frame material glass blur transparent", pose: "near",
    sum: c => c.said("windows.material"), groups: c => R.material(c, "windows").groups
}
const launcher = {
    id: "launcher", layer: true, name: "Launcher", icon: "blur_on", line: "Its style, its material and its size.", words: "start menu apps search", pose: "near",
    sum: c => c.said("launcher.style") + ", " + c.said("launcher.material").toLowerCase(),
    groups: c => [R.group("g", "", [R.opt("launcher.style"), R.opt("launcher.size"), R.door("material", "Material", "texture", c.said("launcher.material"), "What it's made of.")])],
    parts: { material: c => R.material(c, "launcher", "Material") }
}
const panels = {
    id: "panels", layer: true, name: "Panels", icon: "dashboard", line: "What opens over the desktop: the Control Center, the calendar, notifications, the keyboard on screen.", words: "popups sheets", pose: "near",
    sum: c => c.said("panels.material") + ", " + c.panels.length + " of them",
    groups: c => [
        R.group("g", "", [R.door("material", "Material", "texture", c.said("panels.material"), "Every panel wears it, and widgets on glass.")]),
        R.group("each", "One by one", c.panels.map(p => R.door(p.key, p.name, p.icon, c.keysOf(p), p.line)).concat([R.door("keyboard", "Keyboard on screen", "keyboard", c.said("keyboard.material"), "Its material, its keys and when it opens.")]))],
    parts: {
        material: c => R.material(c, "panels", "Material"),
        keyboard: c => ({ name: "Keyboard on screen", icon: "keyboard", line: "Its material, its keys and when it opens.", groups: [
            R.group("g", "", [R.door("material", "Material", "texture", c.said("keyboard.material"), "What it's made of."), R.door("keys", "Its keys", "keyboard_keys", c.said("keyboard.keys.material") || "Plain", "What the keys are made of."), R.opt("keyboard.size")]),
            R.group("open", "When it opens", [R.opt("pad.osk_auto"), R.opt("pad.osk_position")])] })
    },
    part: (c, id) => {
        const p = c.panels.find(x => x.key === id)
        if (!p) return null
        return { name: p.name, icon: p.icon, line: p.line, groups: [
            R.group("open", "", [R.drawn("Key", { panel: p, name: "What opens it" }), R.acts("see", [R.act("Open it", "open_in_new", "On this screen, as its key would.", "openPanel", { with: p.key })])]),
            id === "control" ? R.group("switches", "Its switches", [R.drawn("Switches", { name: "" })]) : null,
            R.group("own", "", R.options(c.module(p.addon)))].filter(g => g) }
    },
    // (a panel's part can have the keyboard's material and keys under it)
    deeper: (c, ids) => ids[0] !== "keyboard" ? null : ids[1] === "material" ? R.material(c, "keyboard", "Material") : ids[1] === "keys" ? R.material(c, "keyboard.keys", "Its keys", "What the keys are made of.") : null
}
