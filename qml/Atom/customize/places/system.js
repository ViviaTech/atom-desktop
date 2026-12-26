.pragma library
.import "rows.js" as R

// What holds everywhere: motion, the lock screen, the screens themselves, what others made, and what was changed.
const motion = {
    id: "motion", name: "Motion", icon: "animation", line: "How what you're on is shown.", words: "animation animations effects selection highlight ring", pose: "open",
    sum: c => c.said("motion.ring"),
    groups: c => [R.group("speed", "", [R.opt("motion.page")]), R.group("ring", "The focus ring", [R.opt("motion.ring", { name: "It goes by", line: "What shows where the keys or the controller are: in the launcher, the panels, here and in Settings." })]),
        R.group("own", (c.thing("ring", c.get("motion.ring")) || {}).name || "", R.options(c.thing("ring", c.get("motion.ring"))))]
}
const lock = {
    id: "lock", name: "Lock screen", icon: "lock", line: "What greets you.", words: "lock screen screensaver password", pose: "open",
    sum: c => c.lockName,
    groups: c => [R.group("g", "", [R.drawn("Faces", { path: "lock.face", lock: true }), c.get("lock.face") !== "plasma" && R.opt("lock.depth", R.depthCost(c, c.option("lock.depth").line)),
            c.get("lock.face") !== "plasma" && R.depth(c, c.get("lock.depth") === "on" || c.get("lock.depth") === "auto" && c.depthOn)].concat(c.get("lock.face") !== "plasma" ? R.also("lock") : [])),
        R.group("face", (c.thing("face", c.get("lock.face")) || {}).name || "", R.options(c.thing("face", c.get("lock.face")))),
        R.group("try", "", [R.acts("try", [R.act("Lock it now", "lock", "To see it. Your password opens it again, as always.", "lockNow")])])]
}
const screens = {
    id: "screens", name: "Screens", icon: "desktop_windows", line: "Which one leads, how big things are on each, and what a new one gets.", words: "monitor display second screen resolution scale", pose: "side",
    sum: c => c.many ? c.screens.length + ", " + c.leadName.toLowerCase() + " leads" : c.said("ui.size"),
    groups: c => [
        c.overlap ? R.group("fix", "", [R.note("overlap", "error", "Two of them overlap", c.overlap, [R.act("Fix it", "auto_fix", "", "fixScreens", { strong: true })], { bad: true })]) : null,
        c.many ? R.group("lead", "The one that leads", [R.drawn("Screens", { name: "", line: "Its wallpaper colours what isn't on one screen alone: apps, icons, keyboards." })]) : null,
        R.group("size", "Size", [R.opt("ui.size", { name: c.all || !c.many ? "Of all that Atom draws" : "On " + (c.shown.label || "this one") }), R.opt("ui.fit")]),
        R.group("new", "When you plug in another", [R.opt("taskbar.new", { line: "A screen plugged in for the first time gets a taskbar like the main one's." })])].filter(g => g)
}
const addons = {
    id: "addons", name: "Add-ons", icon: "extension", line: "What comes with Atom and can be left out, and what others made.", words: "plugin plugins extension install import download modules", pose: "flat",
    sum: c => c.modules.filter(m => m.on).length + " on",
    groups: c => [
        R.group("yours", "Added", c.modules.filter(m => !m.own).map(m => mod(c, m))),
        R.group("own", "Atom's", c.modules.filter(m => m.own).map(m => mod(c, m)))],
    part: (c, id) => {
        const m = c.modules.find(x => x.id === id)
        if (!m) return null
        return { name: m.name, icon: m.icon || "extension", line: m.line, groups: [
            m.here ? null : R.group("needs", "", [R.note("needs", "error", "Not all it needs is here", (m.needs || m.line) + ".")]),
            R.group("on", "", [m.own ? R.opt("modules." + id + ".mode", { t: "Choice", name: "Use it", line: m.line, of: [["auto", "Automatic", "On where it has something to show" + (m.auto ? ": here it does." : ": here it hasn't.")], ["on", "On", m.line], ["off", "Off", "Nothing of it runs, and nothing of it shows."]] })
                : R.opt("modules." + id + ".mode", { t: "Switch", name: "On", line: m.line, is: c.moduleOn(id), run: "module:" + id })]),
            c.moduleOn(id) ? R.group("own", "", R.options(c.module(id))) : null].filter(g => g) }
    }
}
function mod(c, m) { return R.door(m.id, m.name, m.icon || "extension", c.moduleOn(m.id) ? "On" : "Off", m.line) }
const past = {
    id: "past", hidden: true, name: "Changes", icon: "history", line: "Everything you changed, newest first.", words: "undo history regret back reset restore revert", pose: "flat",
    sum: c => c.steps.length + " changes",
    groups: c => [R.group("g", "", c.steps.length ? [R.drawn("Steps", { name: "" })] : [R.note("none", "history", "Nothing changed yet", "What you change here can be taken back, one thing at a time.")])]
}
