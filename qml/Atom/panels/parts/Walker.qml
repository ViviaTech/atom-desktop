import QtQuick
import QtQuick.Window
import Atom
import Rice
import "walk.js" as Walk

// The keys' (and a game pad's) way through a small panel: the control center's walk (panels/Control.qml) for one page. The
// focus goes over every shown item with `focusStop` under `page`, each with activate() (Enter, Space, the pad's A), maybe
// menu() (the Menu key, the pad's X) and remove() (Delete); Up/Down/Left/Right go to the nearest stop that way, Tab and
// Shift+Tab (RB, LB) to the next group (`stopCol` on an item around its stops makes them one). The first key only shows
// where the focus is; the pointer moving hides it. A stop can say what the ring goes round (`ringItem`) and which name it's
// found by when its row is made anew (`stopLabel`). A line being typed in (Field.qml) has the keys to itself.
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
    property string log: ""                     // tests: what its lines in the log start with
    property alias selector: sel
    function u(n) { return Math.round(n * ui) }

    property Item focusItem: null
    property bool keyed: false
    property string focusName: ""

    function stops() {
        const out = []
        const walk = it => {
            for (const c of it.children) {
                if (!c.visible || c.opacity < 0.5) continue
                if (c.focusStop === true) out.push(c)
                else walk(c)
            }
        }
        walk(page)
        return out
    }
    function boxOf(it) { return it.mapToItem(w, 0, 0, it.width, it.height) }
    function groupOf(it) {
        for (let c = it; c && c !== page; c = c.parent) if (c.stopCol !== undefined) return c
        return page
    }
    function nameOf(it) { return String(it.stopLabel || "") }
    function neighbour(from, dx, dy) {
        const ss = stops().filter(s => s !== from)
        const i = Walk.nearest(boxOf(from), 0, ss.map(s => ({ box: boxOf(s), col: 0 })), dx, dy, u(2))
        return i >= 0 ? ss[i] : null
    }
    function nextGroup(dir) {
        const order = []
        for (const s of stops()) {
            const g = groupOf(s)
            let e = order.find(x => x.g === g)
            if (!e) { e = { g: g, col: 0, y: boxOf(s).y, first: s }; order.push(e) }
        }
        const by = Walk.readingOrder(order).map(i => order[i])
        const i = Walk.stepGroup(focusItem ? by.findIndex(e => e.g === groupOf(focusItem)) : -1, by.length, dir)
        return i < 0 ? null : by[i].first
    }
    function go(it) { if (it) { focusItem = it; relens("key") } }
    // the focus's stop went (its row was put away, a field closed): the one of its name, else what's nearest to where it
    // was, else where the keys start
    property var was: null                      // its box
    function refocus(how) {
        const ss = stops()
        if (!focusItem || ss.indexOf(focusItem) < 0) {
            const off = s => { const b = boxOf(s); return Math.abs(b.y + b.height / 2 - was.y - was.height / 2) + 0.1 * Math.abs(b.x - was.x) }
            focusItem = (focusName ? ss.find(s => nameOf(s) === focusName) : null)
                || (was && ss.length ? ss.reduce((a, b) => off(b) < off(a) ? b : a) : null) || home()
        }
        relens(how || "key")
    }
    function home() { return (first ? first() : null) || stops()[0] || null }
    readonly property Item typingIn: { const a = w.Window.activeFocusItem; return a && a.parent && a.parent.stopKind === "field" ? a.parent : null }
    onTypingInChanged: if (typingIn) { focusItem = typingIn; relens("key") }

    function press(k) {
        if (typingIn) return false
        if ([Qt.Key_Up, Qt.Key_Down, Qt.Key_Left, Qt.Key_Right, Qt.Key_Tab, Qt.Key_Backtab, Qt.Key_Return, Qt.Key_Enter,
             Qt.Key_Space, Qt.Key_Menu, Qt.Key_Delete].indexOf(k) < 0) return false
        const lost = !focusItem || stops().indexOf(focusItem) < 0
        if (!keyed || lost) {
            if (lost) refocus("jump")
            const shown = keyed
            keyed = true
            if (shown) relens("appear")
            if (k !== Qt.Key_Tab && k !== Qt.Key_Backtab) return true
        }
        const f = focusItem
        if (!f) return true
        if (k === Qt.Key_Up) go(neighbour(f, 0, -1))
        else if (k === Qt.Key_Down) go(neighbour(f, 0, 1))
        else if (k === Qt.Key_Left) go(neighbour(f, -1, 0))
        else if (k === Qt.Key_Right) go(neighbour(f, 1, 0))
        else if (k === Qt.Key_Tab) go(nextGroup(1))
        else if (k === Qt.Key_Backtab) go(nextGroup(-1))
        else if (k === Qt.Key_Delete) { if (f.remove) f.remove() }
        else if (k === Qt.Key_Menu) { if (f.menu) f.menu(); else if (f.remove) f.remove() }
        else if (f.activate) f.activate()
        soon.restart()
        return true
    }

    HoverHandler {      // (by the pointer's place on the screen: a still one over a panel that grows doesn't hide the ring)
        property point last: Qt.point(-1, -1)
        onPointChanged: {
            const p = point.scenePosition
            if (Math.abs(p.x - last.x) + Math.abs(p.y - last.y) > 3) { if (last.x >= 0) w.keyed = false; last = p }
        }
    }
    onKeyedChanged: {
        if (Shell.debug && log) console.warn("ATOM", log, "keys", keyed ? "on " + (focusItem ? nameOf(focusItem) : "") : "off")
        if (!keyed) was = null
        else Reader.stop(focusItem)
        relens("appear")
    }
    onFocusItemChanged: {
        if (!focusItem) { relens("jump"); if (keyed) Qt.callLater(w.refocus); return }
        focusName = nameOf(focusItem)
        if (keyed) Reader.stop(focusItem)
        if (Shell.debug && log && keyed) console.warn("ATOM", log, "focus", focusItem.stopKind || "stop", JSON.stringify(focusName))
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
    Connections {       // it stays on its stop while the rows around it move
        target: w.focusItem
        ignoreUnknownSignals: true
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
