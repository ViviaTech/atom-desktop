.pragma library
.import "places/wall.js" as Wall
.import "places/desktop.js" as Desktop
.import "places/taskbar.js" as Taskbar
.import "places/surfaces.js" as Surfaces
.import "places/system.js" as System
.import "places/rows.js" as R

// Every place of the page, and what's on its sheets. A place is
//   { id, name, icon, line, words, layer: it's one of the desktop's (stage.js LAYERS, by its id), hidden: only its own button goes there,
//     is(c): it's there at all, needs: the part of Atom it's no use without (an add-on's id: who only lists the places goes by that), pose: where the desktop stands beside it (stage.js), or pose(c), sum(c): what it is now, in a few words,
//     groups(c): its rows (places/rows.js), tools(c): what can be done with all of it, parts: { id: c => a sheet }, part(c, id): any other of its sheets, deeper(c, ids),
//     way(c, at): where `at` really is (a widget by its number alone),
//     lifts: the layer that stands out while it's open, where the place isn't one itself, tray: what's under the picture (trays/<it>Tray.qml),
//     owns: what the names of its settings start with, copies: ... or it's one screen's in another way: what "Put this on every screen" is about,
//     adds(c): rows of what could be added to it, for Find alone (finder.js), which says `adding` of them,
//     (a sheet can have a tray of its own, and says with `under` which settings are there: rows for Find)
//     applet(c, at): the KDE widget whose own settings are on the sheet at `at` (WidgetBook reads them) }
// `c` is what they read: every setting by its path, and what there is on this desktop (Choices.qml). Nothing here is drawn.
const LAYERS = [Wall.wall, Desktop.place, Taskbar.place, Surfaces.windows, Surfaces.launcher, Surfaces.panels, Surfaces.pointer]                      // far to near
const EVERY = [Wall.look, Wall.colours, Wall.icons, System.fonts, System.sounds, System.motion, Wall.lights, System.lock, System.apps, System.screens, System.addons]
const HIDDEN = [System.past]

function all() { return LAYERS.concat(EVERY, HIDDEN) }
// those anybody can be sent to, for a list of them somewhere else (the launcher's search, Settings); has(id): that part of Atom is on
function open(has) { return all().filter(p => !p.hidden && (!p.needs || has(p.needs))) }
function find(id) { return all().find(p => p.id === id) || null }
const SPEEDS = System.SPEEDS
function owns(id) { return (find(id) || {}).owns || [] }
function copies(id) { const p = find(id); return !!p && (!!p.owns || p.copies === true) }
function there(c, list) { return list.filter(p => !p.is || p.is(c)) }
function poseOf(p, c) { return typeof p.pose === "function" ? p.pose(c) : p.pose || "flat" }

// where `at` really is
function way(c, at) { const p = find(at[0] || ""); return p && p.way ? p.way(c, at) : at }

// What opens over a sheet to choose from a long list for the setting at a path: "pick font fonts.ui" as the last step of `at`
const PICKS = {
    font: (c, path) => ({ name: "Pick a font", icon: "match_case", line: "Every font there is, written in itself.", groups: [R.group("g", "", [R.drawn("Fonts", { path: path, name: "", mono: path === "fonts.mono" })])] }),
    colour: (c, path) => ({ name: "Your own colour", icon: "colorize", line: "It stays this one with every wallpaper.", groups: [R.group("g", "", [R.drawn("Mix", { path: path, name: "" })]), R.group("from", "From the picture", [R.drawn("Taken", { path: path, name: "" })])] })
}
function picks(c, id) { const m = /^pick (\w+) (.+)$/.exec(id); return m && PICKS[m[1]] ? Object.assign({ picks: true, shared: true }, PICKS[m[1]](c, m[2])) : null }

// the sheet at `at` ([place, part, part of it]), null where there's none
function sheet(c, at) {
    const p = find(at[0])
    if (!p || p.is && !p.is(c)) return null
    const ids = at.slice(1)
    if (ids.length && ids[ids.length - 1].indexOf("pick ") === 0) return picks(c, ids[ids.length - 1])
    if (!ids.length) return { name: p.name, icon: p.icon, line: p.line, groups: p.groups(c), tools: p.tools ? p.tools(c) : [], pose: poseOf(p, c) }
    if (ids.length === 1) return p.parts && p.parts[ids[0]] ? p.parts[ids[0]](c) : p.part ? p.part(c, ids[0]) : null
    return p.deeper ? p.deeper(c, ids) : null
}
// those of the whole way there; it ends where there's nothing more
function levels(c, at) {
    const out = []
    for (let n = 1; n <= at.length; n++) {
        const s = sheet(c, at.slice(0, n))
        if (!s) break
        out.push(Object.assign({ key: at.slice(0, n).join("/"), at: at.slice(0, n) }, s))
    }
    return out
}
