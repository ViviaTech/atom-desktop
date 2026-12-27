import QtQuick
import Atom
import Rice
import AtomBar
import "places.js" as Places

// What the page's buttons do (a row names it: run(name, with)). Everything is one of Atom's own commands, in the page's one queue
// (Commands), which keeps the way back and is a dry run in the nested tests.
QtObject {
    id: deeds
    required property Here c
    required property var page
    readonly property var m: deeds.c.model
    readonly property var on: ["--screen", deeds.c.target]
    function rice(key, args) { deeds.m.run(key, deeds.m.riceCmd(args)) }

    function run(name, w, extra) {
        const c = deeds.c, m = deeds.m, module = String(name).split(":")
        switch (module[0]) {
        // ---- materials ----
        case "everywhere": {
            const from = typeof w === "object" && w ? w.area : "", mat = typeof w === "object" && w ? w.material : w
            const adds = from ? c.addsOf(from).filter(k => k !== "material") : []
            for (const p of c.surfaces) {
                c.set(p + ".material", mat)
                for (const k of adds) if (c.addsOf(p).indexOf(k) >= 0) c.set(p + "." + k, c.get(from + "." + k))
            }
            return
        }
        case "removeMix": m.removeMix(w); return
        case "keepMix": deeds.page.ask({ name: "Keep it as a mix", line: "It stands with the materials then, to wear anywhere.", hint: "Its name", start: m.suggestMix(c.get((w === "taskbar.docked" ? "taskbar" : w) + ".material")), done: n => m.saveMix(n, w) }); return
        case "plain": for (const k of c.addsOf(w)) if (k !== "material") c.reset(w + "." + k); return
        // ---- the desktop ----
        case "addWidget": deeds.rice("desk", ["desk", "add", w].concat(extra ? ["at"].concat(extra.at ? [extra.at] : [], [String(extra.x), String(extra.y)]) : [], deeds.on)); return
        case "removeWidget": deeds.rice("desk", ["desk", "remove"].concat(/^kde-/.test(w) ? [w.slice(4), "--screen", c.shown.name] : [w].concat(deeds.on))); if (deeds.page.at.length > 1) deeds.page.go(["desktop"]); return
        case "placeWidget": { const k = c.kdeThere.find(x => x.id === w), m = k && k.rim; if (m) deeds.rice("desk", ["desk", "move", w.slice(4), String(extra.x + m.x), String(extra.y + m.y), String(extra.w - m.w), String(extra.h - m.h), "--screen", c.shown.name]); return }
        case "sizeWidget": { const k = c.kdeThere.find(x => x.id === w[0]), b = k ? k.box : null; if (b) deeds.run("placeWidget", w[0], { x: b.x, y: b.y, w: Math.round(b.w * w[1]), h: Math.round(b.h * w[1]) }); return }
        // ---- the taskbar ----
        case "pickBar": m.barPicked = w === (c.arrangement.bars[0] || { applet: {} }).applet.id ? 0 : w; if (deeds.page.at.length > 1) deeds.page.go(["taskbar"]); return
        case "newBar": deeds.rice("bar", ["bar", "new", "--screen", c.shown.name]); return
        case "removeBar": { const id = c.arrangement.bar ? c.arrangement.bar.applet.id : (c.barNow && c.barNow.bar); if (!id) return; m.barPicked = 0; deeds.rice("bar", ["bar", "delete", String(id)]); return }
        case "copyBar": { const id = c.arrangement.bar ? c.arrangement.bar.applet.id : (c.barNow && c.barNow.bar); if (id) deeds.rice("bar", ["bar", "copy", "--bar", String(id)]); return }
        case "takeBar": deeds.rice("bar", ["bar", "convert", "--bar", String(w), "--yes"]); return
        case "arrangeBar": c.arrangement.arrange(w); return
        case "addToBar": c.arrangement.add(w, null); return
        case "putBack": c.arrangement.putBack(w); return
        case "putAway": deeds.page.go(deeds.page.at.slice(0, 2)); c.arrangement.putAway([w]); if (!c.arrangement.island(deeds.page.at[1])) deeds.page.go(["taskbar"]); return
        case "putIslandAway": { const isl = c.arrangement.island(w); if (!isl) return; deeds.page.go(["taskbar"]); c.arrangement.putAway(isl.items.map(x => x.id)); return }
        case "removeFromBar": c.arrangement.remove(w); return
        case "swapWidget": {
            const arr = c.arrangement, isl = arr.islandOf(w), to = arr.away.map(x => ({ name: x.name, icon: x.symbol, act: () => { arr.swap(w, x.id); deeds.page.go(isl.items.length > 1 ? ["taskbar", isl.id, String(x.id)] : ["taskbar", isl.id]) } }))
            const more = arr.more.map(x => ({ name: x.name, icon: x.symbol, act: () => { arr.swap(w, x.id); deeds.page.go(["taskbar"]) } }))
            deeds.page.menu({ from: deeds.page.pressed(), name: "In its place", items: to.concat(to.length && more.length ? [null] : [], more) })
            return
        }
        case "pickUp": deeds.page.pickUp(w[0], w[1]); return
        case "splitWidget": c.arrangement.split(w); deeds.page.go(c.arrangement.path(w)); return
        case "moveWidget": c.arrangement.step(w[0], w[1]); deeds.page.go(c.arrangement.path(w[0])); return
        case "moveIsland": c.arrangement.stepIsland(w[0], w[1]); return
        // ---- a KDE widget's own settings (WidgetBook) ----
        case "widgetPage": c.book.open(w); return
        case "widgetPress": deeds.page.watch(); c.book.press(w); return
        case "widgetWindow": { const b = Bars.list.find(x => x.doors), doors = b ? b.doors : null, a = c.book.applet; if (!doors) return; deeds.page.leave(() => doors.ownWindow(a)); return }
        case "widgetFlip": c.book.put(w, !c.book.value(w)); return
        case "widgetMove": c.book.move(w[0], w[1]); return
        case "widgetAnswer": c.book.answer(w === undefined ? null : w); return
        case "widgetFont": c.book.answer(Object.assign({}, c.book.asks.value, { [module[1]]: w })); return
        // ---- the picture ----
        case "wall": m.run("wall", m.riceCmd([w, "--screen", c.target])); return
        case "wallAll": m.run("wall", m.riceCmd([w, "--screen", "all"])); return
        case "aim": m.target = w; return
        case "anyWall": { const all = ((m.page && m.page.walls) || []).filter(x => x.path !== c.shown.image); if (all.length) deeds.run("wall", all[Math.floor(Math.random() * all.length)].path); return }
        case "addWall": deeds.file({ title: "Pick a picture", kinds: ["Pictures and videos (*.jpg *.jpeg *.png *.webp *.mp4 *.webm *.mkv *.mov)"] }, path => deeds.rice("wall", [path, "--keep", "--screen", c.target])); return
        case "markFile": deeds.file({ title: "Pick a picture", kinds: ["Pictures (*.svg *.png *.webp *.jpg *.jpeg)"] }, path => c.set("taskbar.launcher.own", path)); return
        case "pins": deeds.pins(w[0], w[1]); return
        case "accents": for (const r of ["primary", "secondary", "tertiary"]) c.set("colours." + r, ""); return
        case "feel": if (w in Places.SPEEDS) c.set("motion.speed", Places.SPEEDS[w]); return
        case "keyboard": c.set("here.keyboard", w); return
        case "star": { const all = c.get("wallpaper.starred") || []; c.set("wallpaper.starred", all.indexOf(w) >= 0 ? all.filter(x => x !== w) : all.concat([w])); return }
        case "wallFolder": deeds.page.leave(() => { if (Shell.dry) console.warn("ATOM customize run folder", m.page.dir); else Qt.openUrlExternally("file://" + m.page.dir) }); return
        case "depthGet": deeds.rice("module", ["modules", "enable", "depth"]); return
        case "depthApart": if (Shell.dry) console.warn("ATOM customize run depth apart", c.shown.name); else sh.exec("apart", ["python3", c.home + "/.config/plasma-rice/bin/depth.py", "apart", c.shown.name]); return
        case "depthAgain": if (Shell.dry) console.warn("ATOM customize run depth job"); else sh.connectSource('setsid -f "$HOME/.config/plasma-rice/bin/depth.py" job >/dev/null 2>&1 #depth'); return
        // ---- one screen's for the others ----
        case "alike": deeds.alike(deeds.page.at[0]); return
        case "theirs": deeds.theirs(deeds.page.at[0], w); return
        // ---- fonts, sounds ----
        case "addFont": deeds.file({ title: "Pick a font", kinds: ["Fonts (*.ttf *.otf *.ttc *.otc)"] }, path => deeds.rice("font", ["font", path])); return
        case "dropFont": for (const f of w) deeds.rice("font " + f, ["font", f]); return
        case "hear": if (Shell.dry) console.warn("ATOM customize run sound", w); else sh.exec("sound", m.riceCmd(["sound", String(w).replace(/^sounds\./, "")].concat(extra && typeof extra === "string" ? [extra] : []))); return
        case "hearOne": if (extra) deeds.run("hear", w); return
        case "hearSet": c.set("sounds.set", w); deeds.run("hear", "notice", w); return
        // ---- what greets you ----
        case "greets": deeds.page.leave(() => { if (Shell.dry) console.warn("ATOM customize run boot follow", module[1], w); else sh.exec("greets", ["python3", c.home + "/.config/plasma-rice/bin/boot.py", "follow", module[1], w ? "on" : "off"]) }); return
        // ---- looks ----
        case "renameLook": deeds.page.ask({ name: "Another name", hint: "Its name", start: w, most: m.page ? m.page.nameMost : 0, act: "Call it that", done: n => { if (n !== w) { m.run("rename", m.riceCmd(["look", "rename", w, n])); deeds.page.go(["look"]) } } }); return
        case "forgetLook": m.run("delete:" + w, m.riceCmd(["look", "delete", w])); deeds.page.go(["look"]); return
        case "giveLook": deeds.file({ title: "Save the look", kinds: ["Looks (*.atomlook)"], saves: true, name: w + ".atomlook" }, path => m.run("give", m.riceCmd(["look", "give", w, path].concat(c.get("here.pictures") === false ? [] : ["--pictures"])))); return
        case "takeLook": deeds.file({ title: "Pick a look", kinds: ["Looks (*.atomlook)"] }, path => m.run("take", m.riceCmd(["look", "take", path]))); return
        case "wearKde": { const t = c.kdeLooks.find(x => x.id === w); if (!t) return; m.run("look", m.riceCmd(["look", "kde", w, t.parts.map(p => p.id).filter(p => c.get("here.kde." + p) !== false).join(",")])); return }
        case "keepLook": deeds.page.ask({ name: "Keep this look", line: "Everything as it is now, on every screen. What's set of the add-ons stays out of it.", hint: "Its name", start: deeds.name(), most: m.page ? m.page.nameMost : 0, done: n => m.run("save", m.riceCmd(["look", "save", n])) }); return
        case "saveLook": m.run("save", m.riceCmd(["look", "save", w])); return
        case "wearLook": m.run("look", m.riceCmd(["look", "load", w])); return
        case "wearReady": m.wearReady(w); return
        // ---- the rest ----
        case "addAddon": deeds.file({ title: "Pick an add-on", kinds: ["Add-ons (*.zip *.tar.gz *.glsl)"] }, path => deeds.look(path)); return
        case "dropAddon": deeds.look(w); return
        case "takeAddon": m.run("addon", m.riceCmd(["addon", "add", w.source, "--yes", "--hash", w.hash])); deeds.page.go(["addons"]); return
        case "againAddon": m.run("addon", m.riceCmd(["addon", "on", w, "--yes"])); return
        case "removeAddon": deeds.page.menu({ name: "Take " + w.name + " out?", at: null, items: [{ name: "Take it out", icon: "delete", act: () => { m.run("addon", m.riceCmd(["addon", "remove", w.id])); deeds.page.go(["addons"]) } }, { name: "Leave it", icon: "close", act: () => {} }] }); return
        case "makeAddon": deeds.page.ask({ name: "What's it called?", line: "A folder with that name comes into your home folder, with one that already works.", hint: "Such as tides", act: "Make it", done: n => deeds.make(w, n) }); return
        case "module": deeds.rice("module", ["modules", w ? "enable" : "disable", module[1]]); return
        case "keyboardSetup": deeds.page.leave(() => { if (!Shell.dry) sh.connectSource('setsid -f python3 "$HOME/.config/plasma-rice/bin/rgb.py" setup >/dev/null 2>&1 #kbsetup') }); return
        case "lockNow": deeds.page.leave(() => { if (!Shell.dry) sh.exec("lock", ["loginctl", "lock-session"]) }); return
        case "lead": deeds.rice("lead", ["look", "lead", w]); return
        case "fixScreens": deeds.rice("fix", ["displays", "--fix"]); return
        case "openPanel": deeds.page.leave(() => Shell.open(w, deeds.page.screenName)); return
        case "announce": Announce.show(Shell.screen); return
        case "undo": m.undo(w); return
        case "asOpened": m.asOpened(); return
        case "undoOnly": deeds.rice("undo" + ++m.turns, ["undo", "--only", String(w)]); return
        }
        console.warn("Atom customize: nothing does", name)
    }
    function name() {
        const used = deeds.c.looks.map(l => l.name.toLowerCase()), base = deeds.c.moodName || "Mine"
        let n = 1
        while (used.indexOf((base + (n > 1 ? " " + n : "")).toLowerCase()) >= 0) n++
        return base + (n > 1 ? " " + n : "")
    }
    // a panel's key (Qt's number of it, or { code, take: true }; 0: none). `say` hears null (ok), { code, holders } or { why }
    property var saying: null
    property int keyCode: 0
    function key(panel, code, say) {
        const take = typeof code === "object" && !!code && code.take === true
        const n = typeof code === "object" && code ? Number(code.code) || 0 : Number(code) || 0
        deeds.saying = say
        deeds.keyCode = n
        if (Shell.dry) { console.warn("ATOM customize run keys set", panel.key, n, take ? "--take" : ""); return }
        sh.exec("key", deeds.m.riceCmd(n ? ["keys", "set", panel.key, String(n), "--json"].concat(take ? ["--take"] : []) : ["keys", "clear", panel.key, "--json"]))
    }
    function keyAnswered(bad, out, err) {
        if (!deeds.saying) return
        let got = null
        try { got = JSON.parse(out) } catch (e) { }
        if (got && got.ok) deeds.saying(null)
        else if (got && got.holders && got.holders.length) deeds.saying({ code: deeds.keyCode, holders: got.holders })
        else if (got && got.why) deeds.saying({ why: got.why })
        else if (bad) deeds.saying({ why: (err || out).trim().split("\n")[0] })
    }
    // an add-on in a file, looked at: what it is and what it may do is on a sheet of its own (places/system.js "new"), and nothing of it runs yet
    function look(path) {
        if (Shell.dry) { console.warn("ATOM customize run addon check", path); return }
        deeds.page.say("Looking at what it is…")
        sh.exec("looked", deeds.m.riceCmd(["addon", "check", path]))
    }
    function looked(out, err) {
        let a = null
        try { a = JSON.parse(out) } catch (e) { }
        if (!a || !a.id) { deeds.page.say(String(err || "").trim().split("\n").pop() || "This isn't an add-on. Nothing was kept."); return }
        deeds.c.set("here.addon", a)
        deeds.page.go(["addons", "new"])
    }
    function make(kind, name) {
        const id = name.toLowerCase().normalize("NFD").replace(/[^a-z0-9]+/g, "-").replace(/^[-0-9]+|-+$/g, ""), at = deeds.c.home + "/" + id
        if (!id) return
        if (Shell.dry) { console.warn("ATOM customize run addon new", kind, id); return }
        deeds.folder = at
        sh.exec("made", deeds.m.riceCmd(["addon", "new", kind, "me." + id, at]))
    }
    property string folder: ""
    property RiceShell shell: RiceShell {
        id: sh
        onNewData: (source, data) => {
            const bad = data["exit code"], out = String(data["stdout"] || ""), err = String(data["stderr"] || "")
            if (source.indexOf("#key") >= 0) deeds.keyAnswered(bad, out, err)
            else if (source.indexOf("#looked") >= 0) deeds.looked(out, err)
            else if (source.indexOf("#made") >= 0) { if (bad) deeds.page.say(err.trim().split("\n").pop()); else deeds.page.leave(() => Qt.openUrlExternally("file://" + deeds.folder)) }
            else if (source.indexOf("#sound") >= 0 && bad) deeds.page.say(err.trim().split("\n").pop())
        }
    }
    // the pinned apps, in the order of `all`: the widget's own setting (every bar's: com.viviatech.glimpse), with a step of its own for Undo
    function pins(id, all) {
        const a = (c.arrangement.things[id] || {}).applet
        if (!a) return
        const was = Array.from(a.configuration.launchers)
        if (JSON.stringify(was) === JSON.stringify(all)) return
        a.configuration.launchers = all
        a.configuration.writeConfig()
        m.run("pins", m.riceCmd(["undo", "--widget", String(id), JSON.stringify({ launchers: was }), JSON.stringify({ launchers: all }), "the app icons"]))
    }
    // a file, by the system's own window: { title, kinds, saves, name: what to call the new one }
    property var filed: null
    function file(what, then) {
        deeds.filed = then
        if (Shell.dry) { console.warn("ATOM customize asks for a file:", what.title); return }
        files.active = true
        files.item.title = what.title
        files.item.kinds = what.kinds
        files.item.saves = what.saves === true
        if (what.name) files.item.selectedFile = "file://" + deeds.c.home + "/" + encodeURIComponent(what.name)
        files.item.open()
    }
    property Loader chooser: Loader {
        id: files
        active: false
        source: "Chooser.qml"
        onLoaded: files.item.chosen.connect(path => { if (deeds.filed) deeds.filed(path) })
    }
    // one screen's things of a place on every screen, or another screen's here (places.js `owns`: whose settings those are)
    function alike(place) {
        const c = deeds.c, m = deeds.m
        if (place === "wall") return m.run("wall", m.riceCmd([c.shown.image, "--screen", "all"]))
        if (place === "look") return m.run("look", m.riceCmd(["look", "copy", "--screen", c.shown.name]))
        if (place === "taskbar") { const id = c.arrangement.bar ? c.arrangement.bar.applet.id : (c.barNow && c.barNow.bar); if (id) m.run("bar", m.riceCmd(["bar", "copy", "--bar", String(id)])); return }
        c.alike(c.ownOf(Places.owns(place)))
    }
    function theirs(place, name) {
        const c = deeds.c, m = deeds.m, s = c.screens.find(x => x.name === name)
        if (!s) return
        if (place === "wall") return m.run("wall", m.riceCmd([s.image, "--screen", c.target]))
        if (place === "look") return m.run("look", m.riceCmd(["look", "copy", "--screen", s.name, "--to", c.shown.name || c.target]))
        if (place === "taskbar") return m.run("bar", m.riceCmd(["bar", "copy", "--screen", s.name, "--to", c.shown.name || c.target]))
        c.take(c.ownOf(Places.owns(place)), s)
    }
}
