import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasmoid
import Atom.KdeWidgets

// A KDE widget's settings, read off its own pages. It runs in the engine Plasma makes for them (Atom.KdeWidgets' WidgetSettings), opens a
// page off to the side, where it's laid out and never seen, and says what's on it as rows; WidgetBook.qml draws those the way every
// other setting is drawn. A choice goes back through the very control it was read from, as a hand would, so whatever the page does with it
// still happens. Lists don't cross from one engine to another: everything here is said in JSON.
Item {
    id: reader

    // ---- the pages: [{ name }] ----
    readonly property var pages: {
        const m = configDialog.configModel, out = []          // qmllint disable unqualified
        for (let i = 0; m && i < m.count; i++) {
            const p = m.get(i)
            if (p.visible) out.push({ name: p.name, source: p.source, module: p.configUiModule || "", component: p.configUiComponent || "" })
        }
        return out
    }
    readonly property string pagesSaid: JSON.stringify(reader.pages.map(p => p.name))
    property int page: -1
    property Item live: null                    // the page itself
    property string trouble: ""

    // ---- what's on this one: [{ id, kind, name, section, ... }] (rowOf) ----
    property string rowsSaid: "[]"
    // what a press on a button brought up: { is: "menu", of: [names] }, or { is: "font" | "icon" | "colour", value }; null: nothing
    property string asksSaid: "null"
    signal changed(string was, string now)      // what the widget has kept since, by its names for it

    function open(i) {
        if (reader.live) reader.live.destroy()
        reader.live = null
        reader.trouble = ""
        reader.asked = null
        reader.asksSaid = "null"
        reader.page = i
        const p = reader.pages[i]
        if (!p) { reader.rowsSaid = "[]"; return }
        const kept = Plasmoid.configuration, given = { title: p.name }
        for (const k of kept.keys()) given["cfg_" + k] = kept[k]
        const made = p.module && p.component ? Qt.createComponent(p.module, p.component) : Qt.createComponent(p.source)
        const it = made.status === Component.Ready ? made.createObject(unseen, given) : null
        if (!it) { reader.trouble = made.errorString() || "it can't be opened"; reader.rowsSaid = "[]"; return }
        it.width = Qt.binding(() => unseen.width)
        it.height = Qt.binding(() => unseen.height)
        reader.live = it
        reader.was = reader.kept()
        reader.shown = reader.says(it)
        for (const k of kept.keys()) { const said = it["cfg_" + k + "Changed"]; if (said) said.connect(later.restart) }
        if (it.configurationChanged) it.configurationChanged.connect(later.restart)
        reader.look()
    }
    Item { id: unseen; x: -20000; width: 860; height: 900 }
    // (some pages ask their window for these)
    function applicationWindow() { return shim }
    QtObject { id: shim; property var pageStack: null; property var footer: null; function pushDialogLayer(p) {} }

    // ---- reading ----
    property var ids: new Map()                 // a control -> its id, for as long as it lives
    property var of: ({})                       // id -> { kind, o, all }
    property int last: 0
    function idOf(o) { if (!reader.ids.has(o)) reader.ids.set(o, ++reader.last); return reader.ids.get(o) }
    function plain(t) { return String(t === undefined || t === null ? "" : t).replace(/<br\s*\/?>/g, " ").replace(/<[^>]*>/g, "").replace(/&(?=\w)/g, "").replace(/\s+/g, " ").replace(/\s*:\s*$/, "").trim() }
    function wordsOn(o) { return reader.plain(o.text || (o.action ? o.action.text : "") || o.Accessible.name || (o.QQC2.ToolTip ? o.QQC2.ToolTip.text : "")) }
    function comboNames(o) { const out = []; for (let i = 0; i < o.count; i++) out.push(reader.plain(o.textAt(i))); return out }
    function lookAgain() { look0.restart(); look1.restart() }
    Timer { id: look0; interval: 60; onTriggered: reader.look() }
    Timer { id: look1; interval: 500; onTriggered: reader.look() }
    // (some fill themselves in their own time: a list of cities, what's connected)
    Timer { interval: 1200; repeat: true; running: !!reader.live; onTriggered: reader.look() }

    // one control as a row
    function rowOf(kind, o) {
        const r = { id: reader.idOf(o), kind: kind }
        reader.of[r.id] = { kind: kind, o: o }
        if (o.enabled === false) r.off = true
        if (kind === "check") { r.name = reader.wordsOn(o); r.on = o.checked === true }
        else if (kind === "combo") { r.of = reader.comboNames(o); r.at = o.currentIndex; if (o.editable) { r.kind = "text"; r.value = o.editText } }
        else if (kind === "spin") { r.value = o.value; r.lo = o.from; r.hi = o.to; r.step = o.stepSize || 1; r.shown = reader.plain(o.displayText) }
        else if (kind === "slider") { r.value = o.value; r.lo = o.from; r.hi = o.to; r.step = o.stepSize || (o.to - o.from) / 100 }
        else if (kind === "text" || kind === "area") { r.value = o.text; r.hint = reader.plain(o.placeholderText); if (o.readOnly) r.off = true }
        else if (kind === "colour") r.value = String(o.color)
        else if (kind === "keys") r.value = String(o.keySequence)
        else if (kind === "button") { r.name = reader.wordsOn(o); r.icon = o.icon ? String(o.icon.name || "") : ""; if (o.checkable) r.on = o.checked === true }
        else if (kind === "label" || kind === "message") r.name = reader.plain(o.text)
        return r
    }
    function named(k) { return ["combo", "spin", "slider", "text", "area", "colour", "keys", "radio"].indexOf(k) >= 0 }

    // everything in `root`, top to bottom. A label of KDE's form belongs to what stands on its line, and to what follows without one.
    function read(root) {
        const out = []
        let section = "", label = ""
        const add = r => {
            r.section = section
            if (reader.named(r.kind) || r.kind === "check" && !r.name) r.name = r.name || label
            else if (label) r.under = label
            out.push(r)
            return r
        }
        const walk = (o, depth) => {
            if (!o || depth > 40) return
            const form = o.Kirigami.FormData, k = reader.kindOf(o)
            if (!o.visible) return
            if (form && form.isSection) { section = reader.plain(form.label || o.text); label = "" }
            else if (form && form.label) label = reader.plain(form.label)
            switch (k) {
            case "radio": {
                const head = label || section, same = out.find(r => r.kind === "radio" && r.head === head && r.section === section && r.box === o.parent) || out.find(r => r.kind === "radio" && r.head === head && r.section === section)
                if (same) { same.of.push(reader.wordsOn(o)); reader.of[same.id].all.push(o); if (o.checked) same.at = same.of.length - 1; return }
                const r = add({ id: reader.idOf(o), kind: "radio", of: [reader.wordsOn(o)], at: o.checked ? 0 : -1, head: head, box: o.parent })
                if (o.enabled === false) r.off = true
                reader.of[r.id] = { kind: "radio", o: o, all: [o] }
                return
            }
            case "check": case "combo": case "spin": case "slider": case "text": case "area": case "colour": case "keys": case "button": case "message":
                add(reader.rowOf(k, o))
                return
            case "label": {
                const words = reader.plain(o.text), before = out[out.length - 1]
                if (!words) return
                if (o.level !== undefined) {        // (a heading; a form's own labels are some too, each for its `item`)
                    if (o.item === undefined) { section = words; label = "" }
                    return
                }
                const by = before && reader.of[before.id] && reader.beside(reader.of[before.id].o, o)
                // (beside a number: its unit, or the number in words; beside a colour: its name again)
                if (by && ["spin", "slider"].indexOf(before.kind) >= 0 && words.length < 24) { if (words.indexOf(String(before.value)) === 0) before.shown = words; else before.unit = words; return }
                if (by && before.kind === "colour" && words.toLowerCase() === String(before.value).toLowerCase()) return
                if (by && before.kind === "label") { before.name += "  –  " + words; return }
                add({ id: reader.idOf(o), kind: "label", name: words })
                reader.of[reader.idOf(o)] = { kind: "label", o: o }
                return
            }
            case "list": case "grid":
                walk(o.headerItem, depth + 1)
                add({ id: reader.idOf(o), kind: k, items: reader.itemsOf(o), count: o.count })
                walk(o.footerItem, depth + 1)
                return
            case "toolbar":
                for (const a of Array.prototype.slice.call(o.actions)) if (a.visible !== false && !a.separator) add(reader.actionRow(a))
                return
            case "chooser": {           // (KDE's sensors: the chosen ones, and a pop-up with all of them)
                add({ id: reader.idOf(o), kind: "list", items: reader.itemsIn(Array.prototype.slice.call(Controls.kids(o.contentItem)), null) })
                const all = reader.popups(o).find(q => q.is === "popup")
                if (all) { const id = reader.idOf(all.object); reader.of[id] = { kind: "popup", o: all.object }; add({ id: id, kind: "button", name: "Add one", icon: "list-add" }) }
                return
            }
            case "store": case "skip": case "handle":
                return
            }
            if (o.depth !== undefined && o.columnView !== undefined && o.currentItem) {        // (pages over each other: the one on top)
                if (o.depth > 1) { const id = reader.idOf(o); reader.of[id] = { kind: "pages", o: o }; add({ id: id, kind: "button", name: "Back", icon: "go-previous" }) }
                if (o.depth > 1 && o.currentItem.title) { section = reader.plain(o.currentItem.title); label = "" }
                for (const a of Array.prototype.slice.call(o.currentItem.actions || [])) if (a.visible !== false && a.text) add(reader.actionRow(a))
                walk(o.currentItem, depth + 1)
                return
            }
            const kids = Array.prototype.slice.call(Controls.kids(o))
            for (let i = 0; i < kids.length; i++) {
                // (a word before a control on the same line is its name)
                const next = kids[i + 1]
                if (next && kids[i].visible && reader.kindOf(kids[i]) === "label" && reader.named(reader.kindOf(next)) && reader.beside(kids[i], next)) label = reader.plain(kids[i].text)
                else walk(kids[i], depth + 1)
            }
        }
        // (what a page wants on its title bar)
        if (root.actions && root.actions.length) for (const a of Array.prototype.slice.call(root.actions)) if (a.visible !== false && a.text) add(reader.actionRow(a))
        walk(root, 0)
        for (const r of out) { delete r.box; delete r.head }
        // (words that are said as a name already)
        const said = {}
        for (const r of out) if (r.kind !== "label") { said[r.name] = true; said[r.under] = true; said[r.section] = true }
        return out.filter(r => r.kind !== "label" || !said[r.name])
    }
    function actionRow(a) {
        const r = { id: reader.idOf(a), kind: "button", name: reader.plain(a.text), icon: a.icon ? String(a.icon.name || "") : "" }
        if (a.enabled === false) r.off = true
        if (a.checkable) r.on = a.checked === true
        reader.of[r.id] = { kind: "action", o: a }
        return r
    }
    function kindOf(o) { return Controls.kind(o) || (o.actions !== undefined && o.overflowIconName !== undefined ? "toolbar" : "") }
    function beside(a, b) { if (!a.mapToItem || !b.mapToItem) return false; const p = a.mapToItem(null, 0, a.height / 2), q = b.mapToItem(null, 0, b.height / 2); return q.x > p.x && Math.abs(p.y - q.y) < 12 }

    // the rows of a list or a grid, each with its words and the controls on it: { id, words: [], parts: [row], moves: it can be dragged, on }
    function itemsOf(list) {
        if (list.cacheBuffer !== undefined && list.cacheBuffer < 3000) list.cacheBuffer = 3000     // (those further down too)
        if (list.forceLayout) list.forceLayout()
        return reader.itemsIn(list.contentItem ? Array.prototype.slice.call(Controls.kids(list.contentItem)) : [], list)
    }
    function clock(s) { const two = n => String(n).padStart(2, "0"); return two(Math.floor(s / 3600)) + ":" + two(Math.floor(s / 60) % 60) + ":" + two(s % 60) }
    function itemsIn(box, list) {
        const out = [], grid = !!list && reader.kindOf(list) === "grid"
        box.sort((a, b) => a.y - b.y || a.x - b.x)
        for (const c of box) {
            if (!c.visible || !c.width || !c.height || list && (c === list.highlightItem || c === list.headerItem || c === list.footerItem)) continue
            const e = { id: reader.idOf(c), words: [], parts: [] }, own = reader.kindOf(c)
            reader.of[e.id] = { kind: "item", o: c }
            const say = t => { const w = reader.plain(t); if (w && e.words.indexOf(w) < 0) e.words.push(w) }
            const dig = (o, depth) => {
                if (!o || depth > 20 || !o.visible) return
                const k = reader.kindOf(o)
                if (k === "label") { say(o.text); return }
                if (k === "handle") { e.moves = true; reader.of[e.id].handle = o; return }
                if (!k && typeof o.value === "number" && o.editable !== undefined) {     // (a length of time, in digits of its own)
                    if (o.editable) { const r = { id: reader.idOf(o), kind: "spin", name: "Seconds", value: o.value, lo: 0, hi: 359999, step: 10, shown: reader.clock(o.value) }; reader.of[r.id] = { kind: "spin", o: o }; e.parts.push(r) }
                    say(reader.clock(o.value))
                    return
                }
                if (o !== c && ["check", "radio", "combo", "spin", "slider", "text", "colour", "keys", "button"].indexOf(k) >= 0) { e.parts.push(reader.rowOf(k === "radio" ? "check" : k, o)); return }
                for (const kid of Controls.kids(o)) dig(kid, depth + 1)
            }
            if (["row", "check", "radio", "button"].indexOf(own) >= 0) say(c.text)
            if (own === "check" || own === "radio") { e.on = c.checked === true; reader.of[e.id].kind = "check" }
            else if (own === "button" && c.checkable) { e.on = c.checked === true; reader.of[e.id].kind = "check" }
            else if (grid && list.currentItem === c) e.on = true
            dig(c, 0)
            if (!e.parts.length && !e.moves && e.on === undefined && c.clicked === undefined && !grid) e.title = true     // (it names those after it)
            if (e.words.length || e.parts.length || grid) out.push(e)
        }
        return out
    }
    function look() {
        if (!reader.live) return
        reader.of = {}
        const box = reader.asked && reader.asked.is === "popup" ? reader.asked.object : null
        const rows = reader.read(box ? box.contentItem : reader.live)
        if (box && box.footer) for (const r of reader.read(box.footer)) rows.push(r)
        if (box && !box.visible) { reader.asked = null; reader.asksSaid = "null"; reader.lookAgain() }
        const said = JSON.stringify(rows)
        if (said !== reader.rowsSaid) reader.rowsSaid = said
    }
    // (a tile's picture is the thing itself)
    function item(id) { const e = reader.of[id]; return e ? e.o : null }

    // ---- choosing ----
    function act(id, said) {
        const e = reader.of[id], v = JSON.parse(said)
        if (!e || !e.o) return
        const o = e.o
        switch (e.kind) {
        case "check": Controls.set(o, "checked", v); if (o.toggled) o.toggled(); if (o.clicked) o.clicked(); break
        case "radio": { const it = e.all[v]; Controls.set(it, "checked", true); it.toggled(); it.clicked(); break }
        case "combo": if (o.editable) { Controls.set(o, "editText", v); o.accepted() } else { Controls.set(o, "currentIndex", v); o.activated(v) } break
        case "spin": Controls.set(o, "value", v); if (o.valueModified) o.valueModified(); break
        case "slider": Controls.set(o, "value", v); o.moved(); break
        case "text": case "area": Controls.set(o, "text", v); if (o.textEdited) o.textEdited(); o.editingFinished(); break
        case "colour": Controls.set(o, "color", v); o.accepted(v); break
        case "keys": Controls.set(o, "keySequence", v); if (o.keySequenceModified) o.keySequenceModified(); o.captureFinished(); break
        case "item": if (o.clicked) reader.press(o, () => Controls.press(o)); else if (o.GridView.view) o.GridView.view.currentIndex = o.index; break
        case "button": reader.press(o, () => Controls.press(o)); break
        case "action": {
            const kids = Array.prototype.slice.call(o.children || []).filter(a => a.text && a.visible !== false && a.enabled !== false)
            if (!kids.length) { reader.press(o, () => o.trigger()); break }
            reader.asked = { is: "menu", items: kids }
            reader.asksSaid = JSON.stringify({ is: "menu", from: id, of: kids.map(a => reader.plain(a.text)) })
            break
        }
        case "pages": o.pop(); break
        case "popup": reader.press(o, () => o.open()); break
        }
        reader.settle()
        reader.lookAgain()
    }
    function move(id, by) {
        const e = reader.of[id]
        if (!e || !e.handle) return
        const h = e.handle, from = e.o.index !== undefined ? e.o.index : e.o.ListView.view ? e.o.ListView.view.indexAt(e.o.x + 1, e.o.y + 1) : -1, to = from + by
        if (from < 0 || to < 0 || h.listView && to >= h.listView.count) return
        h.moveRequested(from, to)
        if (h.dropped) h.dropped(from, to)
        reader.settle()
        reader.lookAgain()
    }

    // ---- a button, and what it brings up: no window of KDE's opens, ours asks instead (the system's own file window is the exception) ----
    property var asked: null                    // { object, is, items }
    function popups(o) { return Array.prototype.slice.call(Controls.popups(o)).map(q => ({ object: q.object, is: q.is })) }
    function press(o, does) {
        const all = reader.popups(reader.live)
        const up = q => q.object.visible === true || q.object.opened === true
        const before = all.filter(up).map(q => q.object)
        for (const q of all) if (q.is === "popup") { q.object.modal = false; q.object.dim = false; q.object.parent = unseen }
        Controls.note()
        does()
        const q = reader.popups(reader.live).find(x => up(x) && before.indexOf(x.object) < 0)
        if (q && q.is === "file") return
        Controls.hush()
        if (!q || q.is === "window") return
        reader.asked = q
        if (q.is === "popup") reader.asksSaid = JSON.stringify({ is: "popup", name: reader.plain(q.object.title) })
        else if (q.is === "menu") {
            q.items = []
            for (let i = 0; i < q.object.count; i++) { const it = q.object.itemAt(i); if (it && it.visible !== false && it.enabled !== false && reader.plain(it.text)) q.items.push(it) }
            q.object.visible = false
            reader.asksSaid = JSON.stringify({ is: "menu", from: reader.idOf(o), of: q.items.map(it => reader.plain(it.text)) })
        } else if (q.is === "font") {
            const f = q.object[reader.holds(q)]
            q.object.visible = false
            reader.asksSaid = JSON.stringify({ is: "font", from: reader.idOf(o), value: { family: f.family, size: f.pointSize, weight: f.weight, italic: f.italic } })
        } else if (q.is === "icon") reader.asksSaid = JSON.stringify({ is: "icon", from: reader.idOf(o), value: String(q.object.iconName || "") })
        else if (q.is === "colour") { q.object.visible = false; reader.asksSaid = JSON.stringify({ is: "colour", from: reader.idOf(o), value: String(q.object[reader.holds(q)]) }) }
    }
    // (Qt has two sets of these windows)
    function holds(q) { return q.is === "font" ? (q.object.selectedFont !== undefined ? "selectedFont" : "font") : q.object.selectedColor !== undefined ? "selectedColor" : "color" }
    // the answer (null: none)
    function answer(said) {
        const q = reader.asked, v = JSON.parse(said)
        if (!q) return
        const keep = q.is === "font" || q.is === "colour"      // (still being looked for)
        if (v === null || !keep) { reader.asked = null; reader.asksSaid = "null" }
        if (v === null) { if (q.is === "popup") q.object.close(); reader.lookAgain(); return }
        if (q.is === "menu") { const it = q.items[v]; Controls.note(); if (it.action) it.action.trigger(); else if (it.trigger) it.trigger(); else { it.triggered(); it.clicked() } reader.afterMenu(it) }
        else if (q.is === "font") { const f = Qt.font({ family: v.family, pointSize: v.size, weight: v.weight, italic: v.italic === true }); q.object[reader.holds(q)] = f; q.object.accepted() }
        else if (q.is === "colour") { q.object[reader.holds(q)] = v; q.object.accepted() }
        else if (q.is === "icon") Controls.giveIcon(v)
        reader.settle()
        reader.lookAgain()
    }
    // (a menu's item may open something itself: KDE's icon window)
    function afterMenu(it) {
        const q = reader.popups(reader.live).find(x => (x.is === "icon" || x.is === "font") && x.object.visible === true)
        if (!Controls.hush() && !q) return
        const icon = q || reader.popups(reader.live).find(x => x.is === "icon")
        if (!icon) return
        reader.asked = icon
        reader.asksSaid = JSON.stringify({ is: "icon", value: String(icon.object.iconName || "") })
    }

    // ---- keeping it: at once, and what it was is said, for the way back ----
    property var was: ({})
    property var shown: ({})                    // what the page itself had for each, in text: only what it changes is written (some keep a list as words)
    function says(it) { const out = {}; for (const k of Plasmoid.configuration.keys()) if (("cfg_" + k) in it && it["cfg_" + k] !== undefined) out[k] = JSON.stringify(it["cfg_" + k]); return out }
    function kept() { const c = Plasmoid.configuration, out = {}; for (const k of c.keys()) { const v = c[k]; out[k] = v === undefined ? null : JSON.parse(JSON.stringify(v)) } return out }
    Timer { id: later; interval: 40; onTriggered: { reader.settle(); reader.lookAgain() } }
    function settle() {
        const it = reader.live, c = Plasmoid.configuration
        if (!it) return
        if (it.saveConfig) it.saveConfig()       // (a page with a way of its own to save)
        const said = reader.says(it)
        for (const k in said) if (said[k] !== reader.shown[k]) c[k] = it["cfg_" + k]
        reader.shown = said
        c.writeConfig()
        const now = reader.kept(), before = {}, after = {}
        for (const k in now) if (JSON.stringify(now[k]) !== JSON.stringify(reader.was[k])) { before[k] = reader.was[k]; after[k] = now[k] }
        reader.was = now
        if (Object.keys(after).length) reader.changed(JSON.stringify(before), JSON.stringify(after))
    }
}
