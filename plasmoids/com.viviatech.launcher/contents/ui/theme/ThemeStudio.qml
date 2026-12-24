import QtQuick
import QtCore
import org.kde.plasma.extras as PlasmaExtras
import Atom
import Atom.Native
import Rice
import ".."             // ThemeModel (what it shows, the commands that apply it), AccentEditor, NamingCard

// The Theme page, the same in every launcher style (the user, 2026-11-21: one design for both; designed in the Atom
// lab, ~/Projects/personal/atom-lab studies/theme-page.html). Everything on one screen, nothing folded away.
//   left   two panels of one kind (StudioSide): the screen being edited (the desk map is also the picker: a screen,
//          or all of them) with what belongs to it (Wallpapers, Colours), then Everywhere (Saved looks, Launcher,
//          Desktop, Lighting); each section shows its value now
//   right  the section, whole (Studio*.qml): wallpapers as a grid sorted by the accent each gives (rice.py
//          walls-index), filtered by mood; every choice as a picture of what it does; sizes as tick sliders
// The wallpaper (or saved look) in focus previews: on the desk map and on the whole page (the host wears its
// picture and palette: preview()). One lens walks it all: LensPage has the keys', the pad's and the pointer's walk.
// A applies (ThemeModel: rice.py, rgb.py; dry runs under Shell.debug), B goes back to the sections and then out
// (key() returns false), LB/RB (Tab) the section, PgUp/PgDn the screen, Y shuffles (north()), X (Menu) a look's menu
// or an accent's editor.
// The host gives: the launcher, the ThemeModel, the screen's palette (rice), the palette to draw with (look: the host
// previews through it), its unit and where its content starts; it forwards its keys, the wheel and the pad's Y, and
// takes the keys back when an editor closes (giveKeys) or the focus goes up past the top (leave).
// What was changed is said with its Undo (Ctrl+Z, and Ctrl+Shift+Z for Redo, at any time; on a controller the menu button ≡
// while it's there: start()).
LensPage {
    id: ts
    required property var launcher
    required property var model
    required property RicePalette rice
    required property string screenName
    logName: "theme"
    inputMode: Gamepad.inUse ? "pad" : "keys"
    readonly property string actKey: inputMode === "pad" ? "A" : inputMode === "keys" ? "Enter" : ""
    readonly property string moreKey: inputMode === "pad" ? "X" : inputMode === "keys" ? "Menu" : ""
    property real veil: 0.5                 // the uniform shade over the backdrop (the text's contrast)
    property string wideFamily: wideFont.status === FontLoader.Ready ? wideFont.name : Tokens.font.display
    signal preview(var values, string image, string thumb)
    signal leave()
    signal giveKeys()
    FontLoader { id: wideFont; source: Qt.resolvedUrl("../../fonts/HubotSans.ttf") }
    // the page's size holds still while the Launcher size slider is dragged: a commit mid-drag can't pull the track away
    property bool sliderDragging: false
    function setSliderDragging(on) { sliderDragging = !!on }
    property real heldUnit: unit
    onSliderDraggingChanged: if (!sliderDragging && heldUnit !== unit) heldUnit = unit
    onUnitChanged: if (!sliderDragging) heldUnit = unit
    dScale: heldUnit / 0.836
    function cap1(s) { return s ? s[0].toUpperCase() + s.slice(1) : "" }
    function fileName(p) { return p ? String(p).split("/").pop() : "" }
    readonly property string home: String(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/^file:\/\//, "")
    readonly property real mainX: sideCol.x + sideCol.width * sideCol.scale + sideGap
    readonly property real mainWidth: Math.max(320, width - mainX - sideMargin)

    // ---------------------------------------------------------------- the screen being edited
    readonly property var targetScreen: {
        const t = model.target, list = model.screens || []
        return list.find(s => s.name === (t === "all" ? screenName : t)) || list.find(s => s.name === screenName) || list.find(s => s.main) || list[0] || null
    }
    readonly property string targetName: model.target === "all" ? "Every screen" : targetScreen ? targetScreen.label : model.target
    readonly property string targetLabel: model.target === "all" ? "every screen" : "the " + targetName
    readonly property string targetThumb: targetScreen ? targetScreen.thumb || "" : ""
    RicePalette { id: tpal; output: ts.model.target === "all" ? ts.screenName : (ts.targetScreen ? ts.targetScreen.name : ts.model.target) }
    readonly property RicePalette targetPal: tpal
    function setTarget(t) {
        if (!t || t === model.target) return
        model.target = t
        if (Shell.debug) console.warn("ATOM theme target", t)
        say("Editing " + targetLabel)
        if (!(focused && focused.region)) wallFile = fileName(targetScreen ? targetScreen.image : "")
    }
    function cycleTarget(dir) {
        const ids = (model.screens || []).slice().sort((a, b) => a.x - b.x).map(s => s.name).concat(["all"])
        setTarget(ids[(Math.max(0, ids.indexOf(model.target)) + dir + ids.length) % ids.length])
    }
    function screensOn(file) { return (model.screens || []).filter(s => fileName(s.image) === file).map(s => s.label) }

    // ---------------------------------------------------------------- before the first answer (rice.py page, once a login):
    // nothing is known yet, so nothing is said ("0", "none"): the sections stand greyed, and when it takes longer than
    // a blink the header says what it's doing
    readonly property bool reading: !model.page
    property bool slow: false
    Timer { running: ts.reading; interval: 400; onTriggered: ts.slow = true }
    onReadingChanged: if (!reading && (!focused || focused.fkey === "sec:" + section)) enterSoon()

    // ---------------------------------------------------------------- the wallpapers (rice.py page + walls-index)
    WatchedJson { id: index; path: ts.home + "/.cache/rice/walls-index.json" }
    readonly property var hueNames: [[18, "Rose"], [45, "Red"], [72, "Orange"], [98, "Amber"], [125, "Yellow"], [165, "Green"], [205, "Teal"],
                                     [235, "Cyan"], [268, "Blue"], [292, "Indigo"], [318, "Violet"], [345, "Magenta"], [361, "Rose"]]
    function hueName(m) { return m.C < 0.03 ? (m.L > 0.7 ? "Snow" : m.L < 0.3 ? "Ink" : "Grey") : (hueNames.find(x => m.hue < x[0]) || [0, "Rose"])[1] }
    // every wallpaper, sorted by the accent it gives (the greys last, light to dark), named by that accent and its
    // mood (numbered when a name repeats)
    readonly property var allWalls: {
        const page = model.page, ix = (index.value && index.value.walls) || {}
        if (!page || !page.walls) return []
        const order = m => !m ? 2000 : m.C < 0.03 ? 1000 + (1 - m.L) : (m.hue + 345) % 360
        const list = page.walls.map(w => { const m = ix[w.name] || null
            return { file: w.name, path: page.dir + "/" + w.name, thumb: w.thumb, mood: m ? m.mood : "", pal: m ? m.pal : null,
                     accent: m && m.pal ? m.pal.primary : "", o: order(m), base: m ? hueName(m) + " " + m.mood : w.name.replace(/\.[^.]+$/, "") } })
        list.sort((a, b) => a.o - b.o || (a.file < b.file ? -1 : 1))
        const count = {}, seen = {}
        for (const w of list) count[w.base] = (count[w.base] || 0) + 1
        for (const w of list) { if (count[w.base] > 1) { seen[w.base] = (seen[w.base] || 0) + 1; w.name = cap1(w.base) + " " + seen[w.base] } else w.name = cap1(w.base) }
        return list
    }
    function wallByFile(f) { return allWalls.find(w => w.file === f) || null }
    function colourOf(e) { const w = wallByFile(fileName(e.image)); return (w && w.pal) || {} }     // what a screen's wallpaper gives by itself
    function wallName(f) { const w = wallByFile(f); return w ? w.name : f }
    property string filter: "all"
    signal wallsFiltered()
    readonly property var shownWalls: filter === "all" ? allWalls : allWalls.filter(w => w.mood === filter)
    readonly property var moodChips: [{ id: "all", name: "All", count: allWalls.length }].concat(["neon", "soft", "void", "light", "graphite"]
        .map(m => ({ id: m, name: cap1(m), count: allWalls.filter(w => w.mood === m).length })).filter(c => c.count > 0))
    property string wallFile: ""            // the wallpaper the grid's focus is on
    readonly property int wallIndex: Math.max(0, shownWalls.findIndex(w => w.file === wallFile))
    onAllWallsChanged: if (!wallFile && targetScreen) wallFile = fileName(targetScreen.image)
    onTargetScreenChanged: if (!wallFile && targetScreen) wallFile = fileName(targetScreen.image)
    function setWallIndex(i) { const w = shownWalls[i]; if (w && w.file !== wallFile) wallFile = w.file }
    function setFilter(m) {
        if (m === filter) return
        filter = m
        if (!shownWalls.some(w => w.file === wallFile) && shownWalls.length) wallFile = shownWalls[0].file
        if (Shell.debug) console.warn("ATOM theme filter", m)
        wallsFiltered()
    }
    function applyWall(w) {
        if (!w) return
        if (model.busy) { say("Still applying the last one"); return }
        model.apply({ kind: "wall", key: "wall:" + w.file, path: w.path })
        say(w.name + " on " + targetLabel)
    }
    function shuffle() { model.tool("walls:random"); say("A random wallpaper on " + targetLabel) }

    // ---------------------------------------------------------------- Find more online (wallhaven, StudioOnline)
    property bool online: false
    property string onlineQuery: ""
    property var onlineResults: []          // [{ id, url, thumb (a local copy), res, fav }]
    property int onlineIndex: 0
    function setOnlineIndex(i) { if (i >= 0 && i < onlineResults.length && i !== onlineIndex) onlineIndex = i }
    property string onlineState: ""         // "" | "busy" | "empty" | "error"
    property var adding: ({})               // id -> "busy" | the path it was saved to
    signal onlineFresh()
    readonly property var onlineIdeas: {
        const recent = (launcher.cfg && launcher.cfg.tagHistory ? Array.from(launcher.cfg.tagHistory) : []).slice(0, 4)
        const ideas = ["night city", "rain", "cozy", "sunset", "mountains", "stars", "minimal", "cyberpunk", "autumn", "lake"]
        return recent.map(q => ({ q: q, recent: true })).concat(ideas.filter(q => recent.indexOf(q) < 0).slice(0, 10 - recent.length).map(q => ({ q: q, recent: false })))
    }
    function added(it) { const s = adding[it.id]; return !!s && s !== "busy" }
    function openOnline() {
        online = true
        if (Shell.debug) console.warn("ATOM theme online")
        enterSoon()
    }
    function closeOnline() {
        online = false
        focusLater("walls:grid")
    }
    function browse(q, more) {
        q = String(q || "").trim()
        stopTyping()
        if (onlineState === "busy") return
        if (!more) {
            onlineQuery = q
            onlineResults = []
            onlineIndex = 0
            if (q && launcher.cfg) launcher.cfg.tagHistory = [q].concat(Array.from(launcher.cfg.tagHistory || []).filter(h => h.toLowerCase() !== q.toLowerCase())).slice(0, 6)
        }
        onlineState = "busy"
        const scr = model.target === "all" ? screenName : model.target
        const argv = ["python3", home + "/.config/plasma-rice/bin/wallhaven.py", "--browse", "--screen", scr]
        if (more && onlineResults.length) argv.push("--skip", onlineResults.map(r => r.id).join(","))
        argv.push("24", q)
        if (Shell.debug) console.warn("ATOM theme browse", JSON.stringify(q), more ? "(more)" : "")
        sh.exec("wbrowse", argv)
    }
    // A on a result: into your wallpapers (once in: on the screen)
    function onlinePick(it) {
        if (!it) return
        const st = adding[it.id]
        if (st === "busy") return
        if (st) { applyWall({ file: fileName(st), path: st, name: "The new one" }); return }
        setAdding(it.id, "busy")
        if (Shell.debug) { console.warn("ATOM theme run wallhaven.py --get", it.url); setAdding(it.id, "/dry-run/wallhaven-" + it.id + ".jpg"); return }
        sh.exec("wget", ["python3", home + "/.config/plasma-rice/bin/wallhaven.py", "--get", it.url])
    }
    function setAdding(id, v) { const a = Object.assign({}, adding); if (v) a[id] = v; else delete a[id]; adding = a }
    // typing in the search field: it takes the keyboard, and gives it back when the focus moves on
    property Item typingField: null
    function startTyping(field) { typingField = field; field.forceActiveFocus(); field.cursorPosition = field.text.length }
    function stopTyping() { if (!typingField) return; const f = typingField; typingField = null; f.focus = false; giveKeys() }
    function north() { if (section !== "walls") return false; shuffle(); return true }
    function start() { return takeOffer() }

    // ---------------------------------------------------------------- the way back
    Connections {
        target: ts.model
        function onChanged(did) { ts.sayWith(did, "Undo", { keys: "Ctrl Z", pad: "≡" }, () => ts.model.undo()) }
        function onTurned(words, back) {
            if (back) ts.sayWith(words, "Redo", { keys: "Ctrl Shift Z", pad: "≡" }, () => ts.model.redo())
            else ts.sayWith(words, "Undo", { keys: "Ctrl Z", pad: "≡" }, () => ts.model.undo())
        }
    }
    function goBack(step) { offer = null; if (step ? step.id : model.steps.length) model.undo(step ? step.id : 0); else say("Nothing to undo") }
    // the desk a step goes back to, as a saved look's item: its card and the preview
    function stepLook(s) {
        const thumbs = {}, list = (s.desk.look && s.desk.look.layout) || []
        let here = list.find(e => e.main) || list[0]
        for (const e of list) {
            const scr = (model.screens || []).find(x => x.id === e.id)
            if (scr) thumbs[scr.name] = e.thumb
            if (scr && scr.name === screenName) here = e
        }
        return { step: s, image: here ? here.image : "", colours: here ? here.colours : null, preset: { thumbs: thumbs } }
    }
    function goForth() { offer = null; if (model.redos.length) model.redo(); else say("Nothing to redo") }

    // ---------------------------------------------------------------- the sections
    readonly property var sections: [
        { id: "walls", icon: "wallpaper", name: "Wallpapers", scope: "here" },
        { id: "colours", icon: "palette", name: "Colours", scope: "here" },
        { id: "materials", icon: "texture", name: "Materials", scope: "here" },
        { id: "taskbar", icon: "dock_to_bottom", name: "Taskbar", scope: "here" },
        { id: "looks", icon: "bookmarks", name: "Saved looks", scope: "every" },
        { id: "launcher", icon: "apps", name: "Launcher", scope: "every" },
        { id: "desk", icon: "desktop_windows", name: "Desktop", scope: "every" },
        { id: "lock", icon: "lock", name: "Lock screen", scope: "every" },
        { id: "lights", icon: "keyboard", name: "Lighting", scope: "every" },
        { id: "modules", icon: "extension", name: "Modules", scope: "every" },
    ]
    section: "walls"
    function row(id) { return (model.rows || []).find(r => r.id === id) || null }
    function curName(id) { const r = row(id); const it = r ? r.items.find(x => x.current) : null; return it ? it.name : "" }
    function summary(id) {
        if (reading) return ""
        if (id === "walls") return targetScreen ? wallName(fileName(targetScreen.image)) + (model.target === "all" ? " · every screen" : "") : ""
        if (id === "colours") return model.moodLabel() + " · intensity " + Math.round(model.intensity * 100) + "%"
        if (id === "looks") { const l = (model.page && model.page.presets) || []; return l.length ? l.length + " saved · " + l.map(p => p.name).join(", ") : "None yet" }
        if (id === "materials") { model.draft
            const worn = model.materialsOn(model.places.map(p => p.id))
            return worn.length === 1 ? worn[0] + " everywhere" : worn.join(" · ") }
        if (id === "launcher") return [curName("lstyle"), model.sizeText(model.lsizeValue), curName("selector")].filter(Boolean).join(" · ")
        if (id === "taskbar") return !model.barNow ? "Atom's isn't on this screen"
                                     : [model.barStyle ? model.barStyle.name : model.barNow.style, model.sizeText(model.tsizeValue)].join(" · ")
        if (id === "desk") return ["Top bar " + model.sizeText(model.topSizeValue), "date " + model.dateName(model.dateValue).toLowerCase(),
                                   "clock backing " + model.backingName(model.backingValue).toLowerCase()].join(" · ")
        if (id === "lock") return [model.lockName(model.lockFace), model.lockDepth ? "behind the scenery" : ""].filter(Boolean).join(" · ")
        if (id === "lights") { const k = (model.lights && model.lights.devices) || []; model.draft
            return k.some(x => x.connected && !x.ready) ? "A keyboard to set up" : k.length ? k.filter(x => x.ready && Object.assign({}, x.settings || {}, model.kbDraft(x.id)).on !== false).length + " of " + k.length + " keyboards on" : "No keyboards" }
        if (id === "modules") { const m = model.lookModules; model.draft
            if (!m.length) return "None installed"
            const on = m.filter(x => { const d = model.modDraft(x.id); return d.enabled !== undefined ? !!d.enabled : !!x.enabled })
            return on.length + " of " + m.length + " on" + (on.length ? " · " + on.map(x => x.name).join(", ") : "") }
        return ""
    }
    function setSection(id, enter) {
        if (id !== "walls") online = false
        if (id !== section) {
            section = id
            if (Shell.debug) console.warn("ATOM theme section", id)
        }
        if (enter) enterSoon()
        relensSoon()
    }
    onRailed: (id, enter) => setSection(id, enter)
    function stepSection(dir) {
        const i = sections.findIndex(s => s.id === section), n = sections[(i + dir + sections.length) % sections.length]
        const inSide = !!(focused && focused.inSide)
        setSection(n.id, !inSide)
        if (inSide) focusKey("sec:" + n.id, "key")
    }
    function openSection(rowId) {
        setSection({ walls: "walls", colours: "colours", materials: "materials", taskbar: "taskbar", looks: "looks", launcher: "launcher",
                     desktop: "desk", desk: "desk", lock: "lock", lights: "lights", modules: "modules" }[rowId] || "walls", true)
    }
    // the focus lands in the wallpapers on the grid (in Find more online: its results, else the search field), in the
    // taskbar and the lock screen on what's in use
    firstKey: function () { return section === "desk" ? "icons:Papirus-Rice" : section === "taskbar" && model.barNow ? "bar:" + model.barNow.style : section === "lock" ? "lk:" + model.lockFace : section !== "walls" ? "" : !online ? "walls:grid" : onlineResults.length ? "on:grid" : "on:field" }
    readonly property var head: {
        if (reading) return { title: sections.find(s => s.id === section).name, count: "", chip: false, tools: [],
                              sub: model.unread ? "Couldn't read your wallpapers. Close this page and open it again to try once more." : slow ? "Reading your wallpapers…" : "" }
        const n = targetScreen ? "<b>" + wallName(fileName(targetScreen.image)) + "</b>" : ""
        if (section === "walls" && online) return { title: "Find more online", count: onlineResults.length ? String(onlineResults.length) : "", chip: true,
                                                    sub: "from wallhaven · scenery shaped for this screen, none you have",
                                                    tools: [["arrow_back", "Your wallpapers", "", "online:back"]].concat(onlineResults.length ? [["refresh", "More", "", "online:more"]] : []) }
        if (section === "walls") return { title: "Wallpapers", count: String(allWalls.length), chip: true, sub: n + " is on it now" + (index.value ? " · sorted by the accent each one gives" : ""),
                                          tools: [["shuffle", "Shuffle", "Y", "walls:random"], ["folder_open", "Folder", "", "walls:folder"],
                                                  ["travel_explore", "Find more online", "", "walls:discover"]] }
        if (section === "colours") return { title: "Colours", count: "", chip: true, sub: "read from " + n, tools: [] }
        if (section === "materials") return { title: "Materials", count: "", chip: true, tools: [],
                                              sub: model.target === "all" ? "what you choose goes to every screen" : "what this screen's surfaces are made of" }
        if (section === "taskbar") return { title: "Taskbar", count: "", chip: true,
                                            sub: model.target === "all" ? "what you choose goes to every screen's" : "how it looks here · what's on it, you arrange on the bar itself",
                                            tools: model.barNow ? [["edit", "Edit taskbar", "", "bar:edit"]] : [] }
        if (section === "looks") return { title: "Saved looks", count: String(((model.page && model.page.presets) || []).length), chip: false,
                                          sub: "Everything on this page but Modules, in one step · the one in focus previews on your desk", tools: [] }
        if (section === "launcher") return { title: "Launcher", count: "", chip: false, sub: "Every screen · what it is made of lives in Materials", tools: [] }
        if (section === "desk") return { title: "Desktop", count: "", chip: false, sub: "Every screen · the icons, the bar on top and the desk's clocks", tools: [] }
        if (section === "lock") return { title: "Lock screen", count: "", chip: false, sub: "Every screen · the picture and the time on it, before Plasma asks for the password",
                                         tools: [["lock", "Lock now", "", "lock:now"]] }
        if (section === "modules") return { title: "Modules", count: String(model.lookModules.length), chip: false,
                                            sub: "What you see of the optional modules · their other options, and the modules you don't see, are in Settings",
                                            tools: [["tune", "All modules", "", "modules:settings"]] }
        return { title: "Lighting", count: "", chip: false, sub: "Each keyboard on its own: the screen it follows, its effect, its brightness", tools: [] }
    }
    function toolDo(id) {
        if (Shell.debug) console.warn("ATOM theme tool", id)
        if (id === "walls:random") shuffle()
        else if (id === "walls:discover") openOnline()
        else if (id === "online:back") closeOnline()
        else if (id === "online:more") browse(onlineQuery, true)
        else model.tool(id)
    }
    function slide(it, v) {
        if (!it) return
        if (Shell.debug) console.warn("ATOM theme slide", it.key, Number(v).toFixed(2))
        model.slide(it, v)
    }

    // ---------------------------------------------------------------- what follows the focus (LensPage)
    body: otherBody
    sideScale: sideCol.scale
    onFocusMoved: {
        if (typingField && focused.fkey !== "on:field") stopTyping()
        schedulePreview()
    }
    onPast: (dx, dy) => { if (dy < 0) leave() }             // (up past the top: the host's top bar)
    function wheel(dy) {
        if (section !== "walls") otherBody.wheel(dy)
        else if (wallsLoader.item) wallsLoader.item.wheel(dy)
    }

    // ---------------------------------------------------------------- the preview: what the focus would give
    property var deskPv: null               // {connector: thumb} for the desk map
    Timer { id: pvTimer; interval: 160; onTriggered: ts.updatePreview() }
    function schedulePreview() { pvTimer.restart() }
    function updatePreview() {
        const f = focused
        let pv = null, values = null, image = "", thumb = ""
        if (f && f.region && f.current) {
            const w = f.current()
            if (w) {
                pv = {}
                for (const s of model.targets) pv[s.name] = w.thumb
                image = w.path || ""; thumb = w.thumb
                values = w.pal ? Object.assign({}, rice.values, w.pal) : null
            }
        } else if (f && f.look && f.look.preset) {
            const p = f.look.preset
            pv = Object.assign({}, p.thumbs || {})
            image = f.look.image || ""; thumb = (p.thumbs || {})[screenName] || ""
            const w = wallByFile(fileName(image))
            values = w && w.pal ? Object.assign({}, rice.values, w.pal, f.look.colours || {}) : null
        }
        deskPv = pv
        preview(values, image, model.waiting.has(thumb) ? "" : thumb)
    }

    // ---------------------------------------------------------------- the keys (the host forwards them)
    function key(event) {
        if (accentEd.open || naming.open) return false
        const k = event.key, ctrl = event.modifiers & Qt.ControlModifier
        if (ctrl && (k === Qt.Key_Y || k === Qt.Key_Z && (event.modifiers & Qt.ShiftModifier))) goForth()
        else if (ctrl && k === Qt.Key_Z) goBack()
        else if (k === Qt.Key_Left) move(-1, 0)
        else if (k === Qt.Key_Right) move(1, 0)
        else if (k === Qt.Key_Up) move(0, -1)
        else if (k === Qt.Key_Down) move(0, 1)
        else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) activate()
        else if (k === Qt.Key_Escape) {
            if (online && focused && !focused.inSide) closeOnline()
            else if (focused && !focused.inSide) focusKey("sec:" + section, "key")
            else return false
        }
        else if (k === Qt.Key_Tab) stepSection(1)
        else if (k === Qt.Key_Backtab) stepSection(-1)
        else if (k === Qt.Key_PageUp || k === Qt.Key_PageDown) cycleTarget(k === Qt.Key_PageDown ? 1 : -1)
        else if (k === Qt.Key_Menu) { if (focused) focused.menu() }
        else if (focused && focused.fkey === "on:field" && event.text && event.text >= " " && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
            const f = wallsLoader.item && wallsLoader.item.field
            if (!f) return false
            startTyping(f); f.insert(f.cursorPosition, event.text)
        }
        else return false
        return true
    }

    // ---------------------------------------------------------------- the editors and menus it opens
    function editAccent(it, at) { if (it && at) accentEd.openFor(it, at) }
    function saveLook(at) {
        naming.openAt(at, model.suggestName(), { title: "Save this look", note: "Everything on this page but Modules, under a name.", most: model.nameLen, save: n => model.savePreset(n) })
    }
    function lookMenu(it, at) { lookMenuObj.it = it; lookMenuObj.visualParent = at; lookMenuObj.open(0, at.height + d(10)) }
    function saveMix(at, mat, area) {
        naming.openAt(at, model.suggestMix(mat), { title: "Keep this mix", note: "The material and its options here, to wear on any place.", most: 20,
                                                   save: n => model.saveMix(n, area) })
    }
    function mixMenu(it, area, at) { mixMenuObj.it = it; mixMenuObj.area = area; mixMenuObj.visualParent = at; mixMenuObj.open(0, at.height + d(10)) }

    Connections { target: ts.model; function onStatusChanged() { if (ts.model.status) ts.say(ts.model.status) } }

    // ================================================================ the page
    // uniform: no edge anywhere (stronger for a light palette: a light wallpaper previewed over the room's dark scrims)
    Rectangle { anchors.fill: parent; color: C.alpha(ts.look.surfaceLowest, ts.look.light ? Math.max(ts.veil, 0.62) : ts.veil) }
    LensLayer { page: ts; part: "glow" }

    StudioSide {
        id: sideCol
        studio: ts
        x: ts.sideMargin
        y: ts.effTopInset + ts.cd(10)
        transformOrigin: Item.TopLeft
        readonly property real availH: Math.max(200, ts.height - (ts.maxTopInset + 10 * ts.maxChromeScale) - ts.maxFooterReserve - 12 * ts.maxChromeScale)
        scale: Math.min(1, availH / Math.max(1, implicitHeight), (ts.width * 0.285) / Math.max(1, width))
    }

    Item {
        id: mainCol
        x: ts.mainX
        y: ts.effTopInset
        width: ts.mainWidth
        height: ts.height - y - ts.footerReserve
        // the header: the section's name (and count), what it's about (the screen's chip), its tools
        Item {
            id: header
            width: parent.width
            height: Math.min(ts.d(96), ts.height * 0.115)
            readonly property real hs: height / 96
            Column {
                anchors.bottom: parent.bottom
                spacing: header.hs * 12
                Row {
                    spacing: header.hs * 12
                    Text {
                        id: title
                        text: ts.head.title
                        color: ts.look.fg
                        font.family: ts.wideFamily; font.variableAxes: ts.wideAxes(118, 650); font.pixelSize: header.hs * 50
                    }
                    Text { anchors.baseline: title.baseline; visible: ts.head.count !== ""; text: ts.head.count; color: ts.look.fgDim; font.family: Tokens.font.ui; font.weight: Font.Medium; font.pixelSize: header.hs * 20 }
                }
                Row {
                    spacing: header.hs * 10
                    ScreenTag { id: headTag; studio: ts; visible: ts.head.chip; anchors.verticalCenter: parent.verticalCenter }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        // (never under the header's buttons)
                        width: Math.min(implicitWidth, header.width - headTools.width - (headTag.visible ? headTag.width + header.hs * 10 : 0) - header.hs * 32)
                        elide: Text.ElideRight
                        text: ts.head.sub
                        textFormat: Text.StyledText
                        color: ts.look.fgDim
                        font.family: Tokens.font.ui; font.pixelSize: header.hs * 17
                    }
                }
            }
            Row {
                id: headTools
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.bottomMargin: header.hs * 2
                spacing: header.hs * 10
                Repeater {
                    model: ts.head.tools
                    StudioChip {
                        required property var modelData
                        studio: ts
                        fkey: "tool:" + modelData[3]
                        icon: modelData[0]
                        text: modelData[1]
                        pad: modelData[2]
                        desc: "<b>" + modelData[1] + "</b> " + ({ "walls:random": "A random wallpaper for " + ts.targetLabel + ".", "walls:folder": "Open the wallpapers' folder.",
                                                                  "walls:discover": "Look on wallhaven for more, shaped for this screen.", "online:back": "Back to the wallpapers you have.",
                                                                  "online:more": "The next ones it found.",
                                                                  "lock:now": "Locks the screen, to see it for real.",
                                                                  "bar:edit": "Opens the taskbar editor on that screen: add, move and remove what's on the bar.",
                                                                  "modules:settings": "Opens Settings on Features: every module, Atom's own and yours, on or off." })[modelData[3]]
                        act: modelData[1]
                        onActivated: ts.toolDo(modelData[3])
                    }
                }
            }
        }
        // the section (only the one in view exists; non-wall sections scroll vertically instead of shrinking with zoom)
        Item {
            id: body
            y: header.height + ts.cd(24)
            width: parent.width
            height: parent.height - y
            Loader {
                id: wallsLoader
                anchors.fill: parent
                active: ts.section === "walls" && !ts.reading
                sourceComponent: ts.online ? onlineC : wallsC
                onLoaded: ts.relensSoon()
            }
            Flow {          // where the cards will be
                width: parent.width
                spacing: ts.d(18)
                opacity: ts.reading && ts.slow && !ts.model.unread ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { NumberAnimation { duration: Tokens.ms(420) } }
                Repeater {
                    model: 8
                    Rectangle { width: (body.width - 3 * ts.d(18)) / 4 - 0.5; height: width * 9 / 16; radius: ts.d(14); color: C.alpha(ts.look.fg, 0.05) }
                }
            }
            LensBody {
                id: otherBody
                page: ts
                visible: ts.section !== "walls"
                x: -pad
                height: parent.height
                contentRoom: parent.width
                loaded: ts.section !== "walls" && !ts.reading
                sourceComponent: ts.section === "colours" ? coloursC : ts.section === "materials" ? materialsC : ts.section === "looks" ? looksC : ts.section === "launcher" ? launcherC
                               : ts.section === "desk" ? deskC : ts.section === "lock" ? lockC : ts.section === "taskbar" ? taskbarC : ts.section === "modules" ? modulesC : lightsC
            }
            NumberAnimation on opacity { id: bodyIn; from: 0; to: 1; duration: Tokens.ms(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn }
        }
    }
    onSectionChanged: bodyIn.restart()
    onOnlineChanged: bodyIn.restart()
    Component { id: wallsC; StudioWalls { studio: ts } }
    Component { id: onlineC; StudioOnline { studio: ts } }
    Component { id: coloursC; StudioColours { studio: ts } }
    Component { id: materialsC; StudioMaterials { studio: ts } }
    Component { id: looksC; StudioLooks { studio: ts } }
    Component { id: launcherC; StudioLauncher { studio: ts } }
    Component { id: deskC; StudioDesktop { studio: ts } }
    Component { id: lockC; StudioLock { studio: ts } }
    Component { id: taskbarC; StudioTaskbar { studio: ts } }
    Component { id: lightsC; StudioLights { studio: ts } }
    Component { id: modulesC; StudioModules { studio: ts } }

    // the lens's ring, over everything, with the wallpaper's name on it
    LensLayer {
        page: ts
        Rectangle {
            visible: !!(ts.focused && ts.focused.tag)
            x: ts.d(12) + (ts.focused ? ts.focused.lensGap : 0); y: parent.height - height - ts.d(12) - (ts.focused ? ts.focused.lensGap : 0)
            width: tagT.width + ts.d(22); height: ts.d(28); radius: ts.d(9)
            color: C.alpha(ts.look.surfaceLowest, 0.82)
            Text { id: tagT; anchors.centerIn: parent; text: ts.focused ? ts.focused.tag : ""; color: ts.look.fg; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: ts.d(14) }
        }
    }

    LensFooter {
        page: ts
        hints: ts.hints
        x: ts.sideMargin
        width: ts.width - 2 * ts.sideMargin
    }
    readonly property var hints: {
        const f = focused, a = f ? f.act : Words.use(false), pad = padHints, walls = section === "walls"
        const out = []
        if (f && f.slider) out.push([pad ? ["◀", "▶"] : ["←", "→"], "Adjust"])
        out.push([pad ? ["A"] : ["Enter"], a])
        if (pad && walls) out.push([["Y"], "Shuffle"])
        if (f && (f.look && !f.look.step || /^acc:(primary|secondary|tertiary)$/.test(f.fkey))) out.push([pad ? ["X"] : ["Menu"], "More"])
        if (!pad && (walls || ["colours", "materials", "taskbar"].indexOf(section) >= 0)) out.push([["PgUp", "PgDn"], "Screen"])
        out.push([pad ? ["LB", "RB"] : ["Tab"], "Section"])
        out.push([pad ? ["B"] : ["Esc"], launcher.door === "theme" && (!f || f.inSide) ? "Close" : "Back"])
        return out
    }

    LensNews { page: ts }

    // ---------------------------------------------------------------- the editors (an accent's colour; naming a look)
    AccentEditor {
        id: accentEd
        anchors.fill: parent
        z: 60
        rice: ts.look
        model: ts.model
        unit: ts.unit
        onClosed: { focus = false; ts.giveKeys() }      // (a FocusScope remembers its focused child)
    }
    NamingCard {
        id: naming
        anchors.fill: parent
        z: 60
        rice: ts.look
        unit: ts.unit
        onClosed: { focus = false; ts.giveKeys() }
    }
    PlasmaExtras.Menu {
        id: lookMenuObj
        property var it: null
        PlasmaExtras.MenuItem { text: Words.use(false); icon: "view-refresh"; onClicked: if (lookMenuObj.it) ts.model.apply(lookMenuObj.it) }
        PlasmaExtras.MenuItem { text: "Save the current look over it"; icon: "document-save"; onClicked: if (lookMenuObj.it) ts.model.savePreset(lookMenuObj.it.name) }
        PlasmaExtras.MenuItem { separator: true }
        PlasmaExtras.MenuItem { text: "Delete"; icon: "edit-delete"; onClicked: if (lookMenuObj.it) ts.model.deletePreset(lookMenuObj.it.name) }
    }
    PlasmaExtras.Menu {
        id: mixMenuObj
        property var it: null
        property string area: ""
        PlasmaExtras.MenuItem { text: "Wear it"; icon: "view-refresh"; onClicked: if (mixMenuObj.it) ts.model.wearMix(mixMenuObj.it, mixMenuObj.area) }
        PlasmaExtras.MenuItem { text: "Save what's here over it"; icon: "document-save"; onClicked: if (mixMenuObj.it) ts.model.saveMix(mixMenuObj.it.name, mixMenuObj.area) }
        PlasmaExtras.MenuItem { separator: true }
        PlasmaExtras.MenuItem { text: "Delete"; icon: "edit-delete"; onClicked: if (mixMenuObj.it) ts.model.removeMix(mixMenuObj.it.id) }
    }

    RiceShell {
        id: sh
        onNewData: (source, data) => {
            const kind = (source.match(/#(\w+)(?: \d+)?$/) || [])[1], out = data["stdout"] ?? ""
            if (kind === "wbrowse") {
                try {
                    const r = JSON.parse(out), have = new Set(ts.onlineResults.map(x => x.id))
                    const more = (r.picks || []).filter(x => !have.has(x.id))
                    const first = !ts.onlineResults.length
                    ts.onlineResults = ts.onlineResults.concat(more)
                    ts.onlineState = ts.onlineResults.length ? "" : "empty"
                    if (first && more.length) { ts.onlineFresh(); ts.focusLater("on:grid") }
                    else if (!more.length && !first) ts.say("Nothing more for that")
                } catch (e) { ts.onlineState = "error" }
            } else if (kind === "wget") {
                let saved = []
                try { saved = JSON.parse(out).saved || [] } catch (e) { }
                for (const it of ts.onlineResults) if (ts.adding[it.id] === "busy") ts.setAdding(it.id, saved.find(p => p.indexOf("wallhaven-" + it.id + ".") >= 0) || "")
                if (saved.length) {
                    ts.say("Added to your wallpapers")
                    ts.model.reload()
                    sh.connectSource('python3 "$HOME/.config/plasma-rice/rice.py" walls-index #windex')
                } else ts.say("Couldn't download it")
            }
            disconnectSource(source)
        }
    }
    Component.onCompleted: {
        quiet(250)
        model.reload()
        sh.connectSource('python3 "$HOME/.config/plasma-rice/rice.py" walls-index #windex')     // (only new or changed files)
        if (targetScreen) wallFile = fileName(targetScreen.image)
        Qt.callLater(() => { if (ts && ts.focusKey) ts.focusKey("walls:grid", "jump") })      // (the page can be gone by then)
    }
    Component.onDestruction: preview(null, "", "")
}
