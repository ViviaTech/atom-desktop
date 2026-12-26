import QtQuick
import Atom
import Rice

// What the page's buttons do (a row names it: run(name, with)). Everything is one of Atom's own commands, in the page's one queue
// (LookModel), which keeps the way back and is a dry run in the nested tests.
QtObject {
    id: deeds
    required property Here c
    required property var page
    readonly property var m: deeds.c.model
    readonly property var on: deeds.c.all ? [] : ["--screen", deeds.c.target]
    function rice(key, args, opts) { deeds.m.run("live:" + key, deeds.m.riceCmd(args), opts || null) }

    function run(name, w, extra) {
        const c = deeds.c, m = deeds.m, module = String(name).split(":")
        switch (module[0]) {
        // ---- materials ----
        case "everywhere": for (const p of c.surfaces) c.set(p + ".material", w); return
        case "removeMix": m.removeMix(w); return
        case "keepMix": deeds.page.ask({ name: "Keep it as a mix", line: "It stands with the materials then, to wear anywhere.", hint: "Its name", start: m.suggestMix(c.get((w === "taskbar.docked" ? "taskbar" : w) + ".material")), done: n => m.saveMix(n, w) }); return
        case "plain": for (const k of c.addsOf(w)) if (k !== "material") c.reset(w + "." + k); return
        // ---- the desktop ----
        case "addWidget": deeds.rice("desk", ["desk", "add", w].concat(extra ? ["at", extra.at, String(extra.x), String(extra.y)] : [], deeds.on)); return
        case "removeWidget": deeds.rice("desk", ["desk", "remove", w].concat(deeds.on)); if (deeds.page.at.length > 1) deeds.page.back(); return
        // ---- the taskbar ----
        case "pickBar": m.barPicked = w === (c.arrangement.bars[0] || { applet: {} }).applet.id ? 0 : w; if (deeds.page.at.length > 1) deeds.page.go(["taskbar"]); return
        case "newBar": deeds.rice("bar", ["bar", "new", "--screen", c.shown.name]); return
        case "removeBar": { const id = c.arrangement.bar.applet.id; m.barPicked = 0; deeds.rice("bar", ["bar", "delete", String(id)]); return }
        case "copyBar": deeds.rice("bar", ["bar", "copy", "--bar", String(c.arrangement.bar.applet.id)]); return
        case "takeBar": deeds.rice("bar", ["bar", "convert", "--bar", String(w), "--yes"]); return
        case "arrangeBar": c.arrangement.arrange(w); return
        case "addToBar": c.arrangement.add(w, null); return
        case "putBack": c.arrangement.putBack(w); return
        case "putAway": deeds.page.go(deeds.page.at.slice(0, 2)); c.arrangement.putAway([w]); if (!c.arrangement.island(deeds.page.at[1])) deeds.page.go(["taskbar"]); return
        case "putIslandAway": { const isl = c.arrangement.island(w); deeds.page.go(["taskbar"]); c.arrangement.putAway(isl.items.map(x => x.id)); return }
        case "removeFromBar": c.arrangement.remove(w); return
        case "splitWidget": c.arrangement.split(w); deeds.page.go(c.arrangement.path(w)); return
        case "moveWidget": c.arrangement.step(w[0], w[1]); deeds.page.go(c.arrangement.path(w[0])); return
        case "moveIsland": c.arrangement.stepIsland(w[0], w[1]); return
        // ---- a KDE widget's own settings (WidgetBook) ----
        case "widgetPage": c.book.open(w); return
        case "widgetPress": deeds.page.watch(); c.book.press(w); return
        case "widgetWindow": { const doors = c.arrangement.bar.doors, a = c.book.applet; deeds.page.leave(() => doors.ownWindow(a)); return }
        case "widgetFlip": c.book.put(w, !c.book.value(w)); return
        case "widgetMove": c.book.move(w[0], w[1]); return
        case "widgetAnswer": c.book.answer(w === undefined ? null : w); return
        case "widgetFont": c.book.answer(Object.assign({}, c.book.asks.value, { [module[1]]: w })); return
        // ---- the picture ----
        case "wall": m.run("wall", m.riceCmd([w, "--screen", c.target])); return
        case "anyWall": { const all = ((m.page && m.page.walls) || []).filter(x => x.path !== c.shown.image); if (all.length) deeds.run("wall", all[Math.floor(Math.random() * all.length)].path); return }
        case "addWall": files.open(); return
        case "wallFolder": deeds.page.leave(() => { if (Shell.debug) console.warn("ATOM customize run folder", m.page.dir); else Qt.openUrlExternally("file://" + m.page.dir) }); return
        case "depthAgain": if (Shell.debug) console.warn("ATOM customize run depth job"); else sh.connectSource('setsid -f "$HOME/.config/plasma-rice/bin/depth.py" job >/dev/null 2>&1 #depth'); return
        // ---- looks ----
        case "keepLook": deeds.page.ask({ name: "Keep this look", line: "Everything as it is now, on every screen. What's set of the add-ons stays out of it.", hint: "Its name", start: deeds.name(), done: n => m.run("save", m.riceCmd(["look", "save", n])) }); return
        case "saveLook": m.run("save", m.riceCmd(["look", "save", w])); return
        case "wearLook": m.run("look", m.riceCmd(["look", "load", w])); return
        case "removeLook": m.run("delete:" + w, m.riceCmd(["look", "delete", w])); return
        case "wearReady": m.wearReady(w); return
        // ---- the rest ----
        case "module": deeds.rice("module", ["modules", w ? "enable" : "disable", module[1]]); return
        case "keyboardSetup": deeds.page.leave(() => { if (!Shell.debug) sh.connectSource('setsid -f python3 "$HOME/.config/plasma-rice/bin/rgb.py" setup >/dev/null 2>&1 #kbsetup') }); return
        case "lockNow": deeds.page.leave(() => { if (!Shell.debug) sh.exec("lock", ["loginctl", "lock-session"]) }); return
        case "lead": deeds.rice("lead", ["look", "lead", w]); return
        case "fixScreens": deeds.rice("fix", ["displays", "--fix"]); return
        case "openPanel": deeds.page.leave(() => Shell.open(w, null)); return
        case "undo": m.undo(w); return
        case "undoOnly": deeds.rice("undo", ["undo", "--only", String(w)]); return
        }
        console.warn("Atom customize: nothing does", name)
    }
    function name() {
        const used = deeds.c.looks.map(l => l.name.toLowerCase()), base = deeds.c.moodName || "Mine"
        let n = 1
        while (used.indexOf((base + (n > 1 ? " " + n : "")).toLowerCase()) >= 0) n++
        return base + (n > 1 ? " " + n : "")
    }
    // a panel's key (Qt's number of it; 0: none). `say` hears why it can't be
    property var saying: null
    function key(panel, code, say) {
        deeds.saying = say
        if (Shell.debug) { console.warn("ATOM customize run keys set", panel.key, code); return }
        sh.exec("key", deeds.m.riceCmd(code ? ["keys", "set", panel.key, String(code)] : ["keys", "clear", panel.key]))
    }
    property RiceShell shell: RiceShell {
        id: sh
        onNewData: (source, data) => { if (source.indexOf("#key") >= 0 && data["exit code"] && deeds.saying) deeds.saying(String(data["stderr"] || data["stdout"]).trim().split("\n")[0]) }
    }
    property Loader chooser: Loader {
        id: files
        function open() { files.active = true; files.item.open() }
        active: false
        source: "PictureChooser.qml"
        onLoaded: files.item.chosen.connect(path => deeds.rice("wall", [path].concat(["--screen", deeds.c.target])))
    }
}
