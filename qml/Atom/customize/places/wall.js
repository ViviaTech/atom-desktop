.pragma library
.import "rows.js" as R

// The wallpaper and what's made of it: the colours, the whole look, the icons and the keyboards' lights.
const wall = {
    id: "wall", layer: true, name: "Wallpaper", icon: "wallpaper", line: "The picture every colour comes from.", words: "background picture image photo", pose: "flat",
    sum: c => c.wallName,
    groups: c => [
        R.group("pic", "", [R.drawn("Walls", { name: "Your pictures", line: "The colours follow it." }), R.acts("more", [R.act("Any of them", "shuffle", "One of yours, by chance.", "anyWall"), R.act("Find online", "travel_explore", "Pictures from wallhaven, shaped for this screen.", "", { to: ["wall", "online"] }), R.act("Add a picture", "add_photo_alternate", "From a file: it's copied to your pictures.", "addWall")]),
            R.opt("colours.keep"), R.door(["colours"], "Its colours", "palette", c.moodName, "The mood read from it, and its accents.", { whole: true })]),
        R.group("dir", "", [R.opt("wallpaper.folder"), R.acts("folder", [R.act("Open the folder", "folder_open", "In your file manager.", "wallFolder")])])],
    parts: { online: c => ({ name: "Find online", icon: "travel_explore", line: "Pictures from wallhaven: press one and it's yours, and on.", groups: [R.group("g", "", [R.drawn("Online", { name: "Find online", words: "wallhaven internet download search" })])] }) }
}
const colours = {
    id: "colours", name: "Colours", icon: "palette", line: "Taken from the wallpaper, worn by everything.", words: "colors theme accent scheme", pose: "side",
    sum: c => c.moodName + (c.ownAccents ? ", yours" : ""),
    groups: c => [
        R.group("mood", "", [R.drawn("Moods", { path: "colours.mood" })]),
        R.group("acc", "Accents", ["primary", "secondary", "tertiary"].map(r => R.opt("colours." + r, { none: "The wallpaper's", usualColour: c.accent(r), shown: c.accent(r) })).concat([R.opt("colours.strength")])),
        R.group("surf", "What they lie on", [c.moodNow !== "light" && R.opt("colours.dark"), c.moodNow === "soft" && R.opt("colours.blue"), R.opt("colours.light")]),
        R.group("keep", "The next wallpaper", [R.opt("colours.keep")])]
}
const look = {
    id: "look", name: "Whole look", icon: "auto_awesome", line: "All of it at once: looks you kept, one material, one size.", words: "theme themes preset global material glass blur transparent", pose: "side",
    sum: c => c.looks.length ? c.looks.length + (c.looks.length === 1 ? " of yours" : " of yours") : "Atom's",
    groups: c => [
        R.group("kept", "Your looks", [R.drawn("Looks", { key: "mine", of: "mine" }), R.acts("keep", [R.act("Keep how it is now", "bookmark_add", "Everything as it is, on every screen, as a look of its own.", "keepLook")])]),
        R.group("atom", "Atom's", [R.drawn("Looks", { key: "ready", of: "ready" })]),
        R.group("one", "Everything at once", [R.drawn("Materials", { area: "", name: "One material", line: "The taskbar, the launcher, panels, windows and the keyboard on screen." }), R.opt("ui.size")])]
}
const icons = {
    id: "icons", name: "Icons", icon: "category", line: "Every app and file.", words: "icon theme pack", pose: "open",
    sum: c => c.iconName, groups: c => [R.group("g", "", [R.drawn("Icons", { path: "icons.set" })])]
}
const lights = {
    id: "lights", name: "Lighting", icon: "keyboard", line: "The keyboards' lights, in the screen's colours.", words: "rgb led keyboard backlight", pose: "lean",
    sum: c => c.keyboards.filter(k => c.get("lights." + k.id + ".on")).length ? "On" : "Off",
    is: c => c.keyboards.length > 0, needs: "keyboard_lights",
    groups: c => c.keyboards.map(k => {
        const p = "lights." + k.id + ".", on = c.get(p + "on"), hand = c.get(p + "mode") === "manual"
        if (!k.ready) return R.group(k.id, k.name, [R.note("ready " + k.id, "key", "Atom can't light it yet", "Your system keeps its lights to itself until a small rule allows it. That's done once, and asks for your password.", [R.act("Set it up", "bolt", "", "keyboardSetup", { strong: true })])])
        return R.group(k.id, k.name, [R.opt(p + "on"), on && R.opt(p + "mode"), on && !hand && R.opt(p + "style"), on && !hand && c.many && R.opt(p + "follow", { t: "Choice", of: [["lead", "The one that leads"]].concat(c.screens.map(s => [s.id, s.label])) }),
            on && hand && R.opt(p + "effect"), on && hand && R.opt(p + "colour", { none: "The accent" }), on && hand && c.get(p + "effect") === "two" && R.opt(p + "colour2", { none: "The accent" }), on && R.opt(p + "brightness")])
    })
}
