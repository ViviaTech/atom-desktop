.pragma library
.import "rows.js" as R

// What holds everywhere: the fonts, the sounds, motion, what greets you, the apps, the screens themselves, what others made, and what was changed.
const fonts = {
    id: "fonts", name: "Fonts", icon: "match_case", line: "What everything is written in.", words: "text typeface letters", pose: "open", lifts: "windows", tray: "Fonts",
    sum: c => c.get("fonts.ui") + ", " + c.said("fonts.size"),
    groups: c => [R.group("g", "", [R.opt("fonts.ui"), R.opt("fonts.wide"), R.opt("fonts.mono", { mono: true }), R.opt("fonts.size", { wide: true })])]
}
const MOMENTS = [["login", "login"], ["notice", "notifications"], ["plugged", "power"], ["unplugged", "power_off"], ["device", "usb"], ["trash", "delete"], ["error", "error"], ["done", "task_alt"], ["battery", "battery_alert"], ["shot", "screenshot_region"], ["level", "volume_up"], ["logout", "logout"]]
const sounds = {
    id: "sounds", name: "Sounds", icon: "music_note", line: "What makes one, and how loud.", words: "volume audio mute beep", pose: "flat", lifts: "windows", tray: "Sounds", moments: MOMENTS,
    sum: c => c.get("sounds.on") ? c.said("sounds.set") : "Off",
    groups: c => [R.group("g", "", [R.opt("sounds.on", { wide: true })].concat(!c.get("sounds.on") ? [] : [
        c.there("sounds.set").length > 0 && R.opt("sounds.set", { t: "Choice", of: c.there("sounds.set"), run: "hearSet", is: c.get("sounds.set") }), R.opt("sounds.volume", { wide: true }),
        R.drawn("Many", { key: "moments", name: "What makes one", line: "Every moment there's a sound for.", words: "notification login battery screenshot", of: MOMENTS.map(m => ({ path: "sounds." + m[0], icon: m[1] })), says: ["it makes a sound", "silent"], run: "hearOne" })]))]
}
const motion = {
    id: "motion", name: "Motion", icon: "animation", line: "How things move, and how fast.", words: "animation animations effects reduce selection highlight ring", pose: "open", lifts: "windows",
    sum: c => { const v = c.get("motion.speed"), f = FEEL.find(x => x[0] === feel(v)); return v === 0 ? "None" : f[1] + ", " + c.said("motion.speed") },
    groups: c => [
        R.group("speed", "", [R.drawn("Choice", { key: "feel", name: "How it feels", line: "One speed for everything that moves. None: nothing moves.", words: "reduce motion animation speed accessibility off disable", of: FEEL.slice(0, feel(c.get("motion.speed")) === "own" ? 5 : 4), is: feel(c.get("motion.speed")), run: "feel" }),
            R.opt("motion.speed", { wide: true }), R.opt("motion.page", { wide: true })]),
        R.group("win", "Windows", [R.opt("motion.open"), R.opt("motion.minimize"), R.opt("motion.move"), R.opt("motion.desks")]),
        R.group("ring", "The focus ring", [R.opt("motion.ring", { name: "It goes by", line: "What shows where the keys or the controller are: in the launcher, the panels, here and in Settings." })]),
        R.group("own", (c.thing("ring", c.get("motion.ring")) || {}).name || "", R.options(c.thing("ring", c.get("motion.ring"))))]
}
const FEEL = [["calm", "Calm"], ["normal", "Normal"], ["quick", "Quick"], ["none", "None"], ["own", "Yours"]], SPEEDS = { calm: 0.6, normal: 1, quick: 1.5, none: 0 }
function feel(v) { return Object.keys(SPEEDS).find(f => SPEEDS[f] === v) || "own" }
const lock = {
    id: "lock", name: "Lock and login", icon: "lock", line: "What greets you: locked, signing in, starting up.", words: "lock screen screensaver password boot splash login", pose: "flat", tray: "Lock",
    sum: c => c.lockName,
    groups: c => [R.group("g", "Lock screen", [R.drawn("Faces", { path: "lock.face", lock: true }), c.get("lock.face") !== "plasma" && R.opt("lock.depth", R.depthCost(c, c.option("lock.depth").line)),
            c.get("lock.face") !== "plasma" && R.depth(c, c.get("lock.depth") === "on" || c.get("lock.depth") === "auto" && c.depthOn)].concat(c.get("lock.face") !== "plasma" ? R.also("lock") : [])),
        R.group("face", (c.thing("face", c.get("lock.face")) || {}).name || "", R.options(c.thing("face", c.get("lock.face")))),
        R.group("try", "", [R.acts("try", [R.act("Lock now, to see it", "lock", "The real thing. Your password opens it again, as always.", "lockNow")])]),
        R.group("in", "Login and boot", [
            c.greets.can.login && R.drawn("Switch", { key: "login", name: "Signing in looks like Atom", line: "Your picture and colours there too.", note: "Asks for your password once.", words: "login screen sddm", is: c.greets.login, run: "greets:login", wide: true }),
            c.greets.can.start && R.drawn("Switch", { key: "start", name: "Starting up too", line: "The computer's start in these colours.", note: "Asks for your password once.", words: "boot plymouth", is: c.greets.start, run: "greets:start", wide: true }),
            R.opt("login.splash")])]
}
const apps = {
    id: "apps", name: "Apps", icon: "deployed_code", line: "How far the wallpaper's colours go.", words: "terminal gtk qt style", pose: "flat",
    sum: c => FOLLOW.filter(f => c.get("apps." + f)).length + " follow the colours",
    groups: c => [R.group("g", "In the wallpaper's colours", FOLLOW.map(f => R.opt("apps." + f))), R.group("style", "Buttons and lists", [R.opt("apps.style")])]
}
const FOLLOW = ["terminal", "editor", "browser", "btop", "game"]
const screens = {
    id: "screens", name: "Screens", icon: "desktop_windows", line: "Which one leads, how big things are on each, and what a new one gets.", words: "monitor display second screen resolution scale", pose: "flat", owns: ["ui."],
    sum: c => c.many ? c.screens.length + ", " + c.leadName.toLowerCase() + " leads" : c.said("ui.size"),
    groups: c => [
        c.overlap ? R.group("fix", "", [R.note("overlap", "error", "Two of them overlap", c.overlap, [R.act("Fix it", "auto_fix", "", "fixScreens", { strong: true })], { bad: true })]) : null,
        c.many ? R.group("lead", "", [R.drawn("Screens", { name: "", line: "As they stand on your desk. Click one to change it." }),
            R.drawn("Choice", { key: "lead", name: "The one that leads", line: "Its wallpaper colours the apps, the keyboards and the login.", words: "main primary theme colours", of: c.screens.map(s => [s.id, s.label]), is: c.leading.id, run: "lead" })]) : null,
        R.group("size", "Size", [R.opt("ui.size", { name: c.all || !c.many ? "Of all that Atom draws" : "On " + (c.shown.label || "this one"), line: "The taskbar, panels and widgets there.", wide: true })]),
        R.group("fit", "", [R.opt("ui.fit", { name: c.many ? "Fit each screen by itself" : "Fit the screen by itself", wide: true })]),
        R.group("new", "When you plug in another", [R.opt("displays.new")])].filter(g => g)
}
const addons = {
    id: "addons", name: "Add-ons", icon: "extension", line: "What others made, and what you can make: widgets, faces, materials, panels.", words: "plugin plugins extension install import download modules friend", pose: "flat", tray: "Addons",
    sum: c => { const mine = c.modules.filter(m => !m.own), odd = c.modules.filter(m => wrong(c, m)).length; return (mine.length ? mine.length + " added" : c.modules.filter(m => m.on).length + " on") + (odd ? ", look at " + odd : "") },
    groups: c => {
        const odd = c.modules.filter(m => wrong(c, m)), ok = c.modules.filter(m => !wrong(c, m)), mine = ok.filter(m => !m.own)
        return [
            R.group("odd", "Look at these", odd.map(m => mod(c, m))),
            R.group("yours", "Added", (mine.length ? mine.map(m => mod(c, m)) : [R.drawn("Says", { key: "none", name: "None yet. A folder or a zip from a friend, or one you downloaded, comes in here." })])
                .concat([R.acts("get", [R.act("Drop one in", "place_item", "A zip somebody gave you. You see what it is before anything of it runs.", "addAddon"), R.act("Make one", "edit_square", "Pick what it should be. You get a folder with one that already works.", "", { to: ["addons", "make"] })])])),
            R.group("own", "Always here", ok.filter(m => m.own).map(m => mod(c, m)))]
    },
    parts: {
        // one that was looked at and isn't yours yet (`atom addon check`)
        "new": c => {
            const a = c.get("here.addon")
            return !a ? null : { name: a.name, icon: a.icon || "extension", line: a.line, shared: true, groups: [
                R.group("about", "", [R.drawn("Says", { key: "about", name: (a.line ? a.line + " " : "") + (a.by ? "By " + a.by + ", version " : "Version ") + a.version + "." })]),
                R.group("may", "What it may do", [R.note("may", a.runs === "code" ? "terminal" : a.runs === "shader" ? "blur_on" : "description", a.says[0], a.says[1] + (a.units.length ? " Works in the background: " + a.units.join(", ") + "." : ""), [], { bad: a.runs === "code" })]),
                R.group("brings", "What it brings", [R.drawn("Facts", { of: a.brings.map(b => ["extension", b[0], b[1]]) })]),
                (a.notes || []).length ? R.group("odd", "Odd about it", a.notes.map((n, i) => R.drawn("Says", { key: "odd " + i, name: n }))) : null,
                R.group("add", "", [R.acts("add", [R.act("Add " + a.name, "add", "From then on it runs. Take it out any time.", "takeAddon", { with: a, strong: true })])])].filter(g => g) }
        },
        make: c => ({ name: "Make one", icon: "edit_square", line: "Pick what it should be. You get a folder with one that already works.", shared: true, groups: [
            R.group("g", "What should it be?", Object.keys(c.kinds).filter(k => !c.kinds[k].own).map(k => R.door("make " + k, c.kinds[k].name, c.kinds[k].icon, "", "A folder with a working one, called what you like.", { key: "make " + k, to: null, run: "makeAddon", with: k })))] })
    },
    part: (c, id) => {
        const m = c.modules.find(x => x.id === id)
        if (!m) return null
        const on = c.moduleOn(id), odd = wrong(c, m), brings = (m.brings || []).filter(b => c.kinds[b[0]])
        return { name: m.name, icon: m.icon || "extension", line: m.line, groups: [
            odd ? R.group("needs", "", [R.note("needs", "error", odd[0], odd[1], m.held ? [R.act("Look at it, and use it again", "restart_alt", "", "againAddon", { with: id })] : [], { bad: true })]) : null,
            R.group("about", "", [R.drawn("Says", { key: "about", name: m.line + (/[.!?]$/.test(m.line || "") ? "" : ".") + (m.by ? " By " + m.by + (m.version ? ", version " + m.version : "") + "." : "") }),
                m.own ? R.opt("modules." + id + ".mode", { t: "Choice", name: "It's", line: m.line, of: [["auto", "Automatic", "On where it has something to show" + (m.auto ? ": here it does." : ": here it hasn't.")], ["on", "On", m.line], ["off", "Off", "Nothing of it runs, and nothing of it shows. Its settings are kept."]] })
                : R.opt("modules." + id + ".mode", { t: "Switch", name: "On", line: "Off: it stays here, with its settings, and nothing of it shows.", is: on, run: "module:" + id, wide: true })]),
            on ? R.group("own", "Its settings", R.options(c.module(id))) : null,
            brings.length ? R.group("brings", "What it brings", [R.drawn("Facts", { key: "brings", of: brings.map(b => [c.kinds[b[0]].icon, c.kinds[b[0]].name, c.nameOf(b[0], b[1]) || String(b[1]).split("/").pop()]) })]) : null,
            m.needs ? R.group("needed", "What it needs", [R.drawn("Says", { key: "needed", name: m.needs + ((m.missing || []).length ? "." : ": here.") })]) : null,
            m.own ? null : R.group("out", "If you take it out", [R.drawn("Says", { key: "out", name: "What wears it goes back to what it wore before, and its widgets leave the taskbar and the desktop." }), R.acts("out", [R.act("Take it out", "delete", "All of it goes, its files too.", "removeAddon", { with: m })], { key: "take" })])].filter(g => g) }
    }
}
// what's not right with one, in words: [what, why]
function wrong(c, m) { return m.held ? ["It's held back", m.held + "."] : m.on && (m.missing || []).length ? ["Not all it needs is here", "It needs " + m.missing.join(", ") + "."] : null }
function mod(c, m) { return R.door(m.id, m.name, m.icon || "extension", wrong(c, m) ? "Look at it" : c.moduleOn(m.id) ? "On" : "Off", m.line) }
const past = {
    id: "past", hidden: true, name: "Changes", icon: "history", line: "Everything you changed, newest first.", words: "undo history regret back reset restore revert", pose: "flat",
    sum: c => c.steps.length + " changes",
    groups: c => [R.group("open", "", [c.model.since.length > 0 && R.acts("open", [R.act("How it was when I opened this page", "restart_alt", "Takes back " + (c.model.since.length === 1 ? "the one change" : "all " + c.model.since.length + " changes") + " since then.", "asOpened")])]), R.group("g", "", c.steps.length ? [R.drawn("Steps", { name: "" })] : [R.note("none", "history", "Nothing changed yet", "What you change here can be taken back, one thing at a time.")])]
}
