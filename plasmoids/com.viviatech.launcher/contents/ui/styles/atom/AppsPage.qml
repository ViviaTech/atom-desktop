import QtQuick
import org.kde.kirigami as Kirigami
import Atom
import Rice
import "Layout.js" as L

// Atom's Apps: every app. The outer ring is the categories (All, then the menu's: a glyph and a name each), the middle
// one that category's apps (16 at a time: the rest come round through the gap), the inner one what the app in focus can
// do (Open, its own actions from its .desktop file, Pin or Unpin). Turning the categories changes the apps once it
// rests (the new ones come out from the core); in All, LT/RT (PageUp/PageDown) jump a letter.
Item {
    id: page
    required property var stage
    anchors.fill: parent
    readonly property var lc: page.stage ? page.stage.launcher : null

    // the categories (the launcher's; Recent is Home's)
    readonly property var cats: {
        if (!page.lc) return []
        const out = []
        for (const c of page.lc.categories) if (c.id !== "recent") out.push({ id: c.id, name: c.label, glyph: c.icon, label: c.label, model: c.model })
        return out
    }
    property int cat: 0
    function catIndex(it) { return it ? page.cats.findIndex(c => c.id === it.id) : -1 }   // (by id: the rings hold copies)
    readonly property string catLabel: page.cats[page.cat] ? page.cats[page.cat].label : ""
    readonly property string catId: page.cats[page.cat] ? page.cats[page.cat].id : ""
    // a category's apps, already harvested and sorted by HomeModel (zero hidden QML delegates);
    // strip HomeModel's `art` object so Node renders every app by its icon
    readonly property var apps: {
        page.stage.home.rev
        const byCat = page.stage.home.byCat
        const list = (byCat && byCat[page.catId]) || []
        return list.map(a => ({ key: a.key, name: a.name, desc: a.desc, icon: a.icon, model: a.model, row: a.row, roles: a.roles }))
    }
    // the app the actions are for: the one at the apps ring's focus (kept while the focus is on the actions)
    readonly property var app: { const r = atom.ringAt(1); return r ? r.focusItem : null }
    property var actions: []
    function actionsOf(a) {
        if (!a) return []
        const out = [{ name: "Open", glyph: "open_in_new", label: "Open", open: true }]
        for (const x of ((a.roles && a.roles.actionList) || [])) {
            if (x.actionId !== "_kicker_jumpListAction") continue     // the app's own (its .desktop actions); Plasma's are in the menu (X)
            out.push({ name: x.text, glyph: "bolt", label: x.text.length > 16 ? x.text.slice(0, 15) + "…" : x.text, act: x })
            if (out.length >= 6) break
        }
        const fav = a.roles && a.roles.favoriteId, pinned = fav && page.lc.isFavorite(fav)
        if (fav) out.push({ name: pinned ? "Unpin from Home" : "Pin to Home", glyph: "push_pin", label: pinned ? "Unpin" : "Pin", fav: fav })
        return out
    }
    Timer {                 // the inner ring follows the app, quietly, from its first action
        id: actSettle
        interval: 220
        onTriggered: {
            if (!page.visible) return
            page.actions = page.actionsOf(page.app)
            const r = atom.ringAt(0)
            if (r && atom.at !== 0) r.resetTurn()
        }
    }
    onAppChanged: if (page.visible) actSettle.restart()

    AtomView {
        id: atom
        stage: page.stage
        shells: [L.shell(0, "Actions", page.actions), L.shell(1, page.catLabel || "Apps", page.apps, { unnamed: true }),
                 L.shell(2, "Categories", page.cats, { marked: page.cat })]
        tint: page.tint
        Component.onCompleted: at = 1
        onLaunched: it => page.activate(it)
        onOptions: (it, dl) => { if (it && it.model && dl) page.stage.launcher.menu.openFor(dl, it.model, it.row) }
    }
    function activate(it) {
        if (Shell.debug) console.warn("ATOM atom apps activate", it ? it.name : "-", "ring", atom.at)
        if (!it) return
        if (atom.at === 2) {        // a category: its apps, the focus on them
            const i = page.catIndex(it)
            if (i >= 0) page.cat = i
            atom.stepTo(1)
            return
        }
        if (atom.at === 1) { page.stage.launch(it); return }
        const a = page.apps.find(x => x.key === (page.app && page.app.key)) || page.app       // an action on the app in focus
        if (!a) return
        if (it.open) page.stage.launch(a)
        else if (it.fav) { page.lc.toggleFavorite(it.fav); page.actions = page.actionsOf(a) }
        else if (it.act) { a.model.trigger(a.row, it.act.actionId, it.act.actionArgument); page.lc.close(true) }
    }
    // the categories ring: the apps change once it rests on one
    Connections { target: atom; enabled: page.visible; function onFocusItemChanged() { if (atom.at === 2) catSettle.restart() } }
    Timer {     // (the nested tests: where each category's node is, to point at it)
        running: Shell.debug && page.visible; interval: 1500
        onTriggered: {
            const r = atom.ringAt(2), st = page.stage
            if (!r) return
            for (let i = 0; i < r.items.length; i++) {
                const n = r.delegateOf(i)
                if (!n || !n.visible) continue
                const g = n.mapToItem(null, n.width / 2, n.height / 2)
                console.warn("ATOM atom cat", i, r.items[i].label, "at", Math.round(st.screenObj.virtualX + st.gap.left + g.x), Math.round(st.screenObj.virtualY + st.topGap + g.y))
            }
        }
    }
    Timer { id: catSettle; interval: 220; onTriggered: { if (!page.visible || atom.at !== 2) return; const i = page.catIndex(atom.focusItem); if (i >= 0) page.cat = i } }
    onCatChanged: {
        const r1 = atom.ringAt(1)
        if (r1) { r1.resetTurn(); r1.arrive() }            // a new category: its first app at the slot
        if (Shell.debug) console.warn("ATOM atom apps", page.apps.length, "for", page.catLabel || "-", "0 ms")
    }

    ImagePalette { id: colours; source: page.visible && atom.focusItem && atom.at === 1 ? atom.focusItem.icon : "" }
    readonly property color tint: C.appTint(colours, page.stage ? page.stage.look.primary : "#888888")

    readonly property var caption: {
        const it = atom.focusItem, r = atom.ring
        if (!it || !r) return { where: ["Apps"], name: "Apps" }
        if (atom.at === 2) return { where: ["Categories", (r.focusIndex + 1) + " of " + r.items.length], name: it.name,
            desc: it.model && it.model.count === 1 ? "1 app" : (it.model ? it.model.count : 0) + " apps", acts: [["A", "Show"]] }
        if (atom.at === 0) return { where: [page.app ? page.app.name : "", (r.focusIndex + 1) + " of " + r.items.length], name: it.name, acts: [["A", it.open ? "Open" : it.fav ? (it.label) : "Run"]] }
        const letter = page.cat === 0 ? [it.name.charAt(0).toUpperCase()] : []
        return { where: [r.name, (r.focusIndex + 1) + " of " + r.items.length].concat(letter), name: it.name, desc: it.desc,
                 list: { items: r.items, at: r.focusIndex, view: atom, menu: !!it.model } }
    }
    function publish() { if (!page.visible || !page.stage) return; page.stage.caption = page.caption; page.stage.focusItem = null; page.stage.focusTint = page.tint }
    onCaptionChanged: publish()
    onTintChanged: publish()
    function install() {
        if (!page.stage) return
        page.stage.pageApi = { act: i => i === 0 ? atom.launch() : atom.openOptions(), wheel: (dy, at) => atom.wheelAt(dy > 0 ? -1 : 1, at),
                               save: () => atom.save(), restore: f => atom.restore(f) }
        page.stage.hints = { pad: [["↕", "Turn"], ["↔", "Ring"], ["LT RT", "Letter"], ["A", "Open"], ["X", "Options"], ["LB RB", "Pages"], ["B", "Close"]],
                             keys: [["↑ ↓", "Turn"], ["← →", "Ring"], ["PgUp PgDn", "Letter"], ["Enter", "Open"], ["Menu", "Options"], ["Tab", "Pages"], ["Esc", "Close"]] }
        page.actions = page.actionsOf(page.app)
    }
    onVisibleChanged: if (visible) { install(); publish() }
    Component.onCompleted: { if (visible) { install(); publish() } }
    function letter(dd) {          // the next (or previous) first letter on the apps ring
        const r = atom.ring
        if (atom.at !== 1 || !r || !r.items.length) return
        const n = r.items.length, Lt = i => r.items[i].name.charAt(0).toUpperCase()
        let j = r.focusIndex; const here = Lt(j)
        do j = (j + dd + n) % n; while (Lt(j) === here && j !== r.focusIndex)
        if (dd < 0) while (Lt((j - 1 + n) % n) === Lt(j) && (j - 1 + n) % n !== r.focusIndex) j = (j - 1 + n) % n
        atom.mode = "slot"; r.goTo(j)
    }
    Connections {
        target: page.stage
        enabled: page.visible
        function onPageKey(event) {
            const k = event.key
            if (k === Qt.Key_Up) atom.turn(-1)
            else if (k === Qt.Key_Down) atom.turn(1)
            else if (k === Qt.Key_Left) atom.hop(1)
            else if (k === Qt.Key_Right) atom.hop(-1)
            else if (k === Qt.Key_PageDown) page.letter(1)
            else if (k === Qt.Key_PageUp) page.letter(-1)
            else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) atom.launch()
            else if (k === Qt.Key_Menu) atom.openOptions()
            else return
            event.accepted = true
        }
    }
}
