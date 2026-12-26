import QtQuick
import QtQuick.Window
import Atom
import Atom.Native
import Rice
import "walk.js" as Walk

// The keys' (and a game controller's) way through a panel. The focus goes over every shown item under `page` that has `focusStop`,
// each with activate() (Enter, Space, the pad's A), maybe menu() (the Menu key, the pad's X) and remove() (Delete). Up, Down, Left
// and Right go to the nearest stop that way (walk.js); Tab and Shift+Tab (RB, LB) to the next group. An item around some stops makes
// them a group with `stopCol`, the column it is in: Up and Down stay in theirs, and -1 is a row across them all.
//
// A stop with `stopKind`
//   "level"     has stepBy(±1): Left and Right step it (`writable` false: they walk on)
//   "pillar"    has stepBy() too, but stands across the way: Enter picks it up (`grabbed`), then Up and Down change it, until
//               Enter or Esc puts it down (`usable` false: it can't be)
//   "mover"     is a row that can change places: the Menu key picks it up (while it `holds`)
//   "field"     is a line to type in (Field.qml), which has the keys to itself and gives them back
// It can say what the ring goes round (`ringItem`, `ringGap`) and what it's found by when its row is made anew (`stopLabel`, `label`
// or `title`).
//
// The first key only shows where the focus is; the pointer moving hides it. The ring is the person's own (Rice Selector).
//
//   Item { focus: true; Keys.onPressed: event => { event.accepted = walk.press(event.key) }
//       SelectorLayer { selector: walk.selector; part: "glow"; ... }      the glow, under the content
//       ColumnLayout { id: main }
//       Walker { id: walk; anchors.fill: parent; page: main; pal: ...; ui: ... }     the ring, over it
//   }
Item {
    id: w
    required property Item page
    required property RicePalette pal
    property real ui: 1
    property Flickable view: null               // what scrolls: the focused stop is brought into it
    property var first: null                    // () => the stop the keys start on (default: the first)
    property bool ready: true                   // false: what's to be walked is still on its way in, and the keys start once it's there
    property Item around: w.parent              // where the pointer moving is seen: all that the panel stands on (never something that lies over
                                                // what the pointer should reach: Qt gives what's behind a hovered thing no hover)
    property string log: ""                     // tests: what its lines in the log start with
    property alias selector: sel
    function u(n) { return Math.round(n * ui) }

    property Item focusItem: null
    property bool keyed: false
    property Item grabbed: null
    property string focusName: ""

    function stops() {
        const out = []
        const walk = it => {
            const kids = it.children
            for (let i = 0; i < kids.length; i++) {
                const c = kids[i]
                if (!c.visible || c.opacity < 0.5) continue
                if (c.focusStop === true) out.push(c)
                if (c.focusStop !== true || c.stopLead > 0) walk(c)
            }
        }
        walk(page)
        return out
    }
    function boxOf(it) { return it.mapToItem(w, 0, 0, it.width, it.height) }
    // ...and as the arrows see it: one that holds others ends at their top (`stopHead`), so they're below it, or where the first of
    // them begins (`stopLead`), so they're to its right
    function stepBox(it) { return it.mapToItem(w, 0, 0, it.stopLead > 0 ? it.stopLead : it.width, it.stopHead > 0 ? it.stopHead : it.height) }
    // the group a stop is in, and its column
    function placeOf(it) {
        for (let c = it; c && c !== page; c = c.parent) if (c.stopCol !== undefined) return { col: c.stopCol, group: c }
        return { col: 0, group: page }
    }
    function nameOf(it) { return String(it.stopLabel || it.label || it.title || "") }
    function neighbour(from, dx, dy) {
        const ss = stops().filter(s => s !== from)
        const i = Walk.nearest(stepBox(from), placeOf(from).col, ss.map(s => ({ box: stepBox(s), col: placeOf(s).col })), dx, dy, u(2))
        return i >= 0 ? ss[i] : null
    }
    // the next group's first stop, or the one before's
    function nextGroup(dir) {
        const groups = []
        for (const s of stops()) {
            const at = placeOf(s), b = boxOf(s)
            let g = groups.find(x => x.group === at.group)
            if (!g) groups.push(g = { group: at.group, col: at.col, y: b.y, stops: [] })
            g.y = Math.min(g.y, b.y)
            g.stops.push({ stop: s, x: b.x, y: b.y })
        }
        const order = Walk.readingOrder(groups).map(i => groups[i])
        const i = Walk.stepGroup(focusItem ? order.findIndex(g => g.stops.some(s => s.stop === focusItem)) : -1, order.length, dir)
        return i < 0 ? null : order[i].stops.sort((p, q) => p.y - q.y || p.x - q.x)[0].stop
    }
    function go(it) { if (it) { focusItem = it; relens("key") } }
    function put() { grabbed = null }
    // The focus's stop went: the one it was in (a field's row), the one of its name, else what's nearest to where it was, else
    // where the keys start
    property var was: null                      // its box
    function refocus(how) {
        if (!page.visible || !ready) return     // (a page fading in: its stops show once it does)
        const ss = stops()
        if (!focusItem || ss.indexOf(focusItem) < 0) {
            const off = s => { const b = boxOf(s); return Math.abs(b.y + b.height / 2 - was.y - was.height / 2) + 0.1 * Math.abs(b.x - was.x) }
            let up = focusItem ? focusItem.parent : null
            while (up && ss.indexOf(up) < 0) up = up.parent
            focusItem = up || (focusName ? ss.find(s => nameOf(s) === focusName) : null)
                || (was && ss.length ? ss.reduce((a, b) => off(b) < off(a) ? b : a) : null) || home()
        }
        relens(how || "key")
    }
    function home() { return (first ? first() : null) || stops()[0] || null }
    // another page in the same panel: the keys start anew there, or on `on`
    function turn(on) {
        put()
        focusName = ""
        was = null
        focusItem = on || null
        if (on || keyed) Qt.callLater(w.refocus, "appear")     // (else the first key finds where to start, once it's all there)
    }
    // the keys come back from a line being typed in: with one of its own that walks on, or with none
    function takeKeys(event) {
        keyed = true
        if (event) press(event.key)
        else Qt.callLater(w.refocus)
    }
    onReadyChanged: if (ready && keyed) Qt.callLater(w.refocus, "appear")
    readonly property Item typingIn: { const a = w.Window.activeFocusItem; return a && a.parent && a.parent.stopKind === "field" ? a.parent : null }
    onTypingInChanged: if (typingIn) { focusItem = typingIn; relens("key") }

    function press(k) {
        if (typingIn) return false
        if (k === Qt.Key_Escape && grabbed) { put(); return true }
        if ([Qt.Key_Up, Qt.Key_Down, Qt.Key_Left, Qt.Key_Right, Qt.Key_Tab, Qt.Key_Backtab, Qt.Key_Return, Qt.Key_Enter,
             Qt.Key_Space, Qt.Key_Menu, Qt.Key_Delete].indexOf(k) < 0) return false
        const lost = !focusItem || stops().indexOf(focusItem) < 0
        if (!keyed || lost) {
            // the first key shows where the focus is (Tab already goes on)
            if (lost) refocus("jump")
            const shown = keyed
            keyed = true                        // (the ring shows: onKeyedChanged)
            if (shown) relens("appear")
            if (k !== Qt.Key_Tab && k !== Qt.Key_Backtab) return true
        }
        const f = focusItem
        if (!f) return true
        const enter = k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space
        if (grabbed) {
            if (grabbed === f && (k === Qt.Key_Up || k === Qt.Key_Down)) { f.stepBy(k === Qt.Key_Up ? 1 : -1); soon.restart(); return true }
            put()
            if (enter || (k === Qt.Key_Menu && f.stopKind === "mover")) return true
        }
        const steps = f.stopKind === "level" && f.writable !== false
        if (k === Qt.Key_Up) go(neighbour(f, 0, -1))
        else if (k === Qt.Key_Down) go(neighbour(f, 0, 1))
        else if (k === Qt.Key_Left) { if (steps) f.stepBy(-1); else go(neighbour(f, -1, 0)) }
        else if (k === Qt.Key_Right) { if (steps) f.stepBy(1); else go(neighbour(f, 1, 0)) }
        else if (k === Qt.Key_Tab) go(nextGroup(1))
        else if (k === Qt.Key_Backtab) go(nextGroup(-1))
        else if (k === Qt.Key_Delete) { if (f.remove) f.remove() }
        else if (k === Qt.Key_Menu) { if (f.stopKind === "mover") { if (f.holds) grabbed = f } else if (f.menu) f.menu(); else if (f.remove) f.remove() }
        else if (f.stopKind === "pillar") { if (f.usable) grabbed = f }
        else if (f.activate) f.activate()
        soon.restart()
        return true
    }

    HoverHandler {      // (by the pointer's place on the screen: a still one over a panel that grows doesn't hide the ring)
        parent: w.around
        property point last: Qt.point(-1, -1)
        onPointChanged: {
            const p = point.scenePosition
            if (Math.abs(p.x - last.x) + Math.abs(p.y - last.y) > 3) { if (last.x >= 0) { w.keyed = false; w.put() } last = p }
        }
    }
    onGrabbedChanged: if (Shell.debug && log) console.warn("ATOM", log, grabbed ? "picked up " + nameOf(grabbed) : "put down")
    onKeyedChanged: {
        if (Shell.debug && log) console.warn("ATOM", log, "keys", keyed ? "on " + (focusItem ? nameOf(focusItem) : "") : "off")
        if (!keyed) was = null
        else Reader.stop(focusItem)
        relens("appear")
    }
    onFocusItemChanged: {
        if (grabbed && grabbed !== focusItem) put()
        if (!focusItem) { relens("jump"); if (keyed) Qt.callLater(w.refocus); return }
        focusName = nameOf(focusItem)
        if (keyed) Reader.stop(focusItem)
        if (Shell.debug && log) console.warn("ATOM", log, "focus", focusItem.stopKind || "stop", JSON.stringify(focusName))
    }
    // tests: where the stops called that are on the screen, to click them (Bus "where" {name} -> "ATOM <log> where NAME [[x, y, w, h], ...]"; {}: every one)
    Connections {
        target: w.log ? Bus : null
        function onMessage(topic, data) {
            if (topic !== "where" || !Shell.debug || !w.page.visible) return
            const all = w.stops().map(s => { const b = w.boxOf(s); return { name: w.nameOf(s), box: [b.x, b.y, b.width, b.height].map(Math.round) } })
                         .filter(s => s.box[1] >= 0 && s.box[1] + s.box[3] <= w.height)
            console.warn("ATOM", w.log, "where", data.name || "", JSON.stringify(data.name ? all.filter(s => s.name === data.name).map(s => s.box) : all))
        }
    }
    Connections {
        target: w.page
        function onVisibleChanged() { if (w.page.visible && w.keyed) Qt.callLater(w.refocus, "appear") }
    }

    Selector { id: sel; style: Prefs.get("motion.ring"); unit: w.u(1) }
    SelectorLayer {
        selector: sel
        anchors.fill: parent
        visible: w.keyed && !!w.focusItem
        part: "ring"
        ink: w.pal.fg; line: w.u(2)
    }
    function relens(how) {
        const it = focusItem
        if (!keyed || !it || !it.visible) { sel.hide(); return }
        reveal(it)
        const ring = it.ringItem || it, r = boxOf(ring), g = u(it.ringGap !== undefined ? it.ringGap : 4)
        if (!(r.width > 0) || !(r.height > 0)) return
        was = r
        const rad = ring.radius !== undefined ? ring.radius : Math.min(r.height / 2, u(16))
        sel.place({ x: r.x - g, y: r.y - g, w: r.width + 2 * g, h: r.height + 2 * g, radius: rad + g }, how || "key", it, 0, true)
    }
    function reveal(it) {
        const f = view
        if (!f || f.contentHeight <= f.height) return
        let c = it
        while (c && c !== f.contentItem) c = c.parent
        if (!c) return
        const box = it.ringItem && it.ringItem.height < f.height ? it.ringItem : it
        const r = box.mapToItem(f.contentItem, 0, 0, box.width, box.height), g = u(28)
        const y = Math.max(0, Math.min(f.contentHeight - f.height, Math.max(r.y + r.height + g - f.height, Math.min(f.contentY, r.y - g))))
        if (Math.abs(y - f.contentY) > 0.5) f.contentY = y
    }
    Timer { id: soon; interval: Tokens.slow; onTriggered: w.relens("key") }
    Connections {       // it stays on its stop while that or the rows around it move
        target: w.focusItem
        ignoreUnknownSignals: true
        function onXChanged() { w.relens("key") }
        function onWidthChanged() { w.relens("key") }
        function onYChanged() { w.relens("key"); soon.restart() }
        function onHeightChanged() { w.relens("key"); soon.restart() }
        function onVisibleChanged() { Qt.callLater(w.refocus) }
    }
    Connections {
        target: w.view
        function onContentYChanged() { w.relens("key") }
        function onContentHeightChanged() { w.relens("key"); soon.restart() }
    }
    onHeightChanged: relens("key")
}
