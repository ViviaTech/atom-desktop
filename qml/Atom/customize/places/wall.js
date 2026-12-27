.pragma library
.import "rows.js" as R

// The wallpaper and what's made of it: the colours, the whole look, the icons and the keyboards' lights.
const wall = {
    id: "wall", layer: true, name: "Wallpaper", icon: "wallpaper", line: "The picture every colour comes from.", words: "background picture image photo", pose: "flat", copies: true,
    sum: c => c.wallName,
    groups: c => [
        R.group("do", "", [
            R.acts("more", [R.act("Surprise me", "shuffle", "One of yours, by chance.", "anyWall"), R.act("Find online", "travel_explore", "Pictures from wallhaven, shaped for this screen.", "", { to: ["wall", "online"] }), R.act("Add a picture", "add_photo_alternate", "From a file, a video too: it's copied to your pictures.", "addWall")]),
            R.door(["colours"], "Its colours", "palette", c.moodName, "The mood read from it, and its accents.", { whole: true })], { here: true }),
        R.group("turn", "Another one by itself", [R.opt("wallpaper.every")].concat(c.get("wallpaper.every") === "off" ? [] : [R.opt("wallpaper.from"), R.opt("wallpaper.order"), c.many && R.opt("wallpaper.each")])),
        R.group("moving", "Pictures that move", [
            c.waiting ? R.note("waiting", "movie", c.waiting > 1 ? c.waiting + " videos wait for ffmpeg" : "A video waits for ffmpeg", "With it installed, the videos among your pictures move as your wallpaper.") : null,
            R.opt("wallpaper.rest_covered"), R.opt("wallpaper.rest_battery")]),
        R.group("dir", "Where they are", [R.opt("wallpaper.folder", { hint: "Wallpapers, in your Pictures" }), R.acts("folder", [R.act("Open the folder", "folder_open", "In your file manager.", "wallFolder")])]),
        R.group("pic", "Your pictures", [R.drawn("Walls", { name: "Your pictures", line: "The colours follow it. The dot is the accent it would give." })], { here: true })],
    parts: { online: c => ({ name: "Find online", icon: "travel_explore", line: "Pictures from wallhaven: press one and it's yours, and on.", groups: [R.group("g", "", [R.drawn("Online", { name: "Find online", words: "wallhaven internet download search" })])] }) }
}
const colours = {
    id: "colours", name: "Colours", icon: "palette", line: "Taken from the wallpaper, worn by everything.", words: "colors theme accent scheme", pose: "side", owns: ["colours."],
    sum: c => c.moodName + (c.ownAccents ? ", yours" : ""),
    groups: c => [
        R.group("mood", "Mood", [R.drawn("Moods", { path: "colours.mood", name: "" })]),
        R.group("acc", "Accents", [R.drawn("Accents", { name: "", words: "color highlight", of: [["colours.primary", "First", "What's chosen, what's on, what you press."], ["colours.secondary", "Second", "The quiet second one."], ["colours.tertiary", "Third", "For what must stand apart."]] }),
            R.opt("colours.strength", { wide: true }),
            c.ownAccents && R.acts("back", [R.act("Back to the wallpaper's", "undo", "Drops the ones you chose.", "accents")])], { here: true }),
        R.group("surf", "What they lie on", [c.moodNow !== "light" && R.opt("colours.dark"), c.moodNow === "soft" && R.opt("colours.blue"), R.opt("colours.light")]),
        R.group("keep", "The next wallpaper", [R.opt("colours.keep", { name: "Keep my colours with it" }), R.door(["wall"], "The picture they come from", "wallpaper", c.wallName, "", { whole: true })])]
}

// ---- the whole of it: looks you kept, Atom's, KDE's; each has a page of its own ----
const look = {
    id: "look", name: "Whole look", icon: "auto_awesome", line: "All of it at once: looks you kept, one material, one size.", words: "theme themes preset global material glass blur transparent dark light night", pose: "side", copies: true,
    sum: c => (c.looks.length + c.ready.length) + " looks",
    groups: c => {
        const day = c.get("day.on") === true, times = day && c.get("day.when") === "times", warm = c.get("night.light"), of = c.there("day.light")
        return [
            R.group("kept", "Your looks", [c.looks.length > 0 && R.drawn("Looks", { key: "mine", of: "mine", name: "" }), R.acts("keep", [R.act("Keep how it is now", "bookmark_add", "Everything as it is, on every screen, as a look of its own.", "keepLook"), R.act("Open one you were given", "file_open", "A .atomlook file from somebody.", "takeLook")])]),
            R.group("atom", "Atom's looks", [R.drawn("Looks", { key: "ready", of: "ready", name: "" })]),
            c.kdeLooks.length ? R.group("kde", "KDE's global themes", [R.drawn("Looks", { key: "kde", of: "kde", name: "" })]) : null,
            R.group("day", "Day and night", [R.opt("day.on")].concat(!day ? [] : [R.opt("day.light", { t: "Choice", of: of, empty: "Pick one" }), R.opt("day.dark", { t: "Choice", of: of, empty: "Pick one" }), R.opt("day.when"), times && R.opt("day.from"), times && R.opt("day.to")])),
            R.group("warm", "Warmer light at night", [R.opt("night.light"), warm !== "never" && R.opt("night.warmth", { wide: true }), warm === "times" && R.opt("night.from"), warm === "times" && R.opt("night.until")]),
            R.group("one", "Everything at once", [R.opt("ui.size", { wide: true }), R.drawn("Materials", { area: "", name: "One material", line: "The taskbar, the launcher, panels, windows and the keyboard on screen." })])].filter(g => g)
    },
    part: (c, id) => {
        const at = id.indexOf(":"), of = id.slice(0, at), name = id.slice(at + 1)
        if (of === "kde") {
            const t = c.kdeLooks.find(x => x.id === name)
            return !t ? null : { name: t.name, icon: "auto_awesome", line: t.by ? "Made by " + t.by + "." : "KDE's, from this computer.", shared: true, groups: [
                R.group("w", "What it would change", t.parts.map(p => R.opt("here.kde." + p.id, { t: "Switch", option: { kind: "switch", "default": true }, name: p.name, line: p.line, note: p.line }))),
                R.group("never", "Never", [R.drawn("Says", { key: "never", name: "Your panels and widgets: KDE's themes may bring a whole layout, and Atom leaves that part out." })]),
                R.group("go", "", [R.acts("go", [R.act("Wear what's on above", "check", "Undo takes it off again.", "wearKde", { with: name, strong: true })])])] }
        }
        const mine = of === "mine", l = (mine ? c.looks : c.ready).find(x => (mine ? x.name : x.id) === name)
        if (!l) return null
        const wears = mine ? l : c.model.readyLook(l)
        return { name: l.name, icon: "auto_awesome", line: l.desc || "One you kept.", shared: true, groups: [
            R.group("is", "What it wears", [R.drawn("Facts", { of: facts(c, wears, mine) }), R.acts("wear", [R.act("Wear it", "check", "All of it at once. Undo takes it off.", mine ? "wearLook" : "wearReady", { with: mine ? l.name : l, strong: true }), mine && R.act("Keep how it is now in it", "sync", "Under this name, instead of what it holds. Undo brings that back.", "saveLook", { with: l.name })].filter(a => a))]),
            mine ? R.group("give", "Give it to someone", [
                R.opt("here.pictures", { t: "Switch", option: { kind: "switch", "default": true }, name: "The pictures go with it", line: "Else only their names: the other one keeps their own wallpaper. Mind whose pictures they are.", wide: true }),
                R.drawn("Facts", { key: "file", of: [["check", "In the file", "Colours, materials, taskbar, widgets and where they stand, icons, pointer, motion. The names of the add-ons it uses, never their code."], ["block", "Never in it", "Your files and their paths, which screens you have, your place, your accounts, what your widgets say."], ["desktop_windows", "On fewer screens", "It takes the leading screen's part; the others wait till there's a screen for them."]] }),
                R.acts("save", [R.act("Save the file", "ios_share", "One small file, for whoever has Atom.", "giveLook", { with: l.name })])]) : null,
            mine ? R.group("me", "", [R.acts("me", [R.act("Give it another name", "edit", "", "renameLook", { with: l.name }), R.act("Forget it", "delete", "Undo brings it back.", "forgetLook", { with: l.name })])]) : null].filter(g => g) }
    }
}
// what a look wears, in words, as it is on the screen it leads with
function facts(c, l, whole) {
    const e = (l.layout || []).find(x => x.id === l.lead) || (l.layout || []).find(x => x.main) || (l.layout || [])[0] || {}, said = p => e.set && e.set[p] !== undefined ? e.set[p] : (l.set || {})[p]
    const name = (kind, key) => key && c.nameOf(kind, key) || "", file = String(e.image || "").split("/").pop(), wall = c.walls.find(w => w.path === e.image), of = (path, v) => (c.there(path).find(a => a[0] === v) || ["", v || ""])[1]
    const mood = said("colours.mood"), style = name("style", (e.bar || {}).style), mat = name("material", said("taskbar.material")), clock = (said("desk.widgets") || []).indexOf("clock") >= 0
    return [whole && ["wallpaper", "Wallpaper", (wall ? wall.name : file) + (mood && mood !== "auto" ? ", " + mood : "")],
            ["bottom_navigation", "Taskbar", [style, mat && (style ? mat.toLowerCase() : mat)].filter(x => x).join(", ")], ["dashboard", "Panels", name("material", said("panels.material"))], ["blur_on", "Launcher", name("material", said("launcher.material"))],
            whole && ["schedule", "Clock", clock ? name("face", said("desk.clock.face")) : ""], ["category", "Icons", said("icons.set") ? of("icons.set", said("icons.set")) : ""], ["arrow_selector_tool", "Pointer", said("pointer.theme") ? of("pointer.theme", said("pointer.theme")) : ""]].filter(f => f && f[2])
}
const icons = {
    id: "icons", name: "Icons", icon: "category", line: "Every app and file.", words: "icon theme pack", pose: "open", lifts: "launcher",
    sum: c => c.iconName, groups: c => [R.group("g", "", [R.drawn("Icons", { path: "icons.set" }), c.get("icons.set") === c.option("icons.set").default && R.opt("icons.follow")])]
}
const lights = {
    id: "lights", name: "Lighting", icon: "keyboard", line: "The keyboards' lights, in the screen's colours.", words: "rgb led keyboard backlight", pose: "lean", tray: "Lights",
    sum: c => { if (!c.moduleOn("keyboard_lights")) return "Off"; const k = keyboard(c), p = k ? "lights." + k.id + "." : ""; return !k || !c.get(p + "on") ? "Off" : c.get(p + "mode") === "manual" ? c.said(p + "effect") : "The screen's" },
    is: c => c.keyboards.length > 0, needs: "keyboard_lights",
    groups: c => {
        if (!c.moduleOn("keyboard_lights")) return [
            R.group("off", "", [
                R.note("off", "keyboard", "Keyboard lighting is off", "Atom isn't controlling the keyboards' lights while this add-on is switched off.", []),
                R.drawn("Switch", { key: "enable", name: "Keyboard lighting", line: "Light the keyboards in the screen's colours.", is: false, run: "module:keyboard_lights", wide: true })])]
        const k = keyboard(c), p = "lights." + k.id + ".", on = c.get(p + "on"), hand = c.get(p + "mode") === "manual", late = c.keyboards.find(x => !x.ready), one = ["static", "breathe", "pulse", "two", "gradient", "reactive", "starlight", "wave"].indexOf(c.get(p + "effect")) >= 0
        return [
            late ? R.group("ready", "", [R.note("ready", "key", "Set up the keyboards first", "Atom needs leave to talk to " + (late.name || "them") + ". That's done once, and asks for your password.", [R.act("Set it up", "bolt", "", "keyboardSetup", { strong: true })])]) : null,
            R.group("g", "", !k.ready ? [] : [
                c.keyboards.length > 1 && R.drawn("Choice", { key: "keyboard", name: "Keyboard", line: "Each has its own.", of: c.keyboards.map(x => [x.id, x.name]), is: k.id, run: "keyboard" }),
                R.opt(p + "on", { wide: true })].concat(!on ? [] : [
                R.drawn("Effects", { key: "effect", path: p + "effect", name: "Effect", line: "What they do.", keyboard: k.id }),
                !hand && c.option(p + "style").of.length > 1 && R.opt(p + "style"),
                !hand && c.many && R.opt(p + "follow", { t: "Choice", of: [["lead", "The one that leads"]].concat(c.screens.map(s => [s.id, s.label])) }),
                hand && one && R.opt(p + "colour", { none: "The accent" }), hand && ["two", "gradient"].indexOf(c.get(p + "effect")) >= 0 && R.opt(p + "colour2", { none: "The accent" }),
                R.opt(p + "brightness", { wide: true })]).concat([R.opt("lights.dark")]))].filter(g => g)
    }
}
// the keyboard on the sheet: the one picked, else the first that can be lit
function keyboard(c) { return c.keyboards.find(k => k.id === c.get("here.keyboard")) || c.keyboards.find(k => k.ready) || c.keyboards[0] || null }
