import QtQuick
import Atom
import Rice

// A page where ONE focus walks everything: the Theme page (ThemeStudio), Atom Manager (ManagerPage) and Atom's Games page
// are LensPages, so the keys, a pad's D-pad and the pointer feel the same on all three.
//   parts      every Focusable in it registers (reg) and the focus steps to the nearest one that way (move); a region
//              (StudioGrid) walks its own parts first, a slider takes left and right
//   the lens   Rice Selector, drawn by two LensLayers (its glow under the content, its ring over it), clipped to the
//              grid or the body it's in
//   sections   a page with a side column: `section` is the one shown, its rail items are `rail` + `inSide` Focusables
//              with the key "sec:<id>"; lastKey remembers where the focus was in each
//   the body   a LensBody (body): the keys scroll it to keep the focus in sight
// The page says what's its own: railed (show a section), firstKey (where the focus lands in one), focusMoved (what
// follows the focus) and past (nothing further that way: up is usually the host's top bar).
Item {
    id: lp
    required property real unit
    required property RicePalette look
    property string logName: "page"         // (the nested tests read "ATOM <logName> focus ...", under Shell.debug)
    property bool active: true              // the keys are here (not on the host's top bar)
    property string inputMode: "keys"       // pointer | keys | pad (hints show only the input in use)
    property bool padHints: inputMode === "pad"                 // frozen while pointer fades hints out (no glyph flash)
    onInputModeChanged: if (inputMode !== "pointer") padHints = inputMode === "pad"

    // ---------------------------------------------------------------- sizes: the lab's pixels, drawn on the 1440p with the launcher
    // at unit 0.836; cd() is d() with a ceiling, for what must fit beside the content (margins, the footer)
    property real dScale: unit / 0.836
    readonly property real maxChromeScale: Math.max(0.55, Math.min(height * 0.105 / 94, width * 0.90 / 1180))
    property real chromeScale: Math.min(dScale, maxChromeScale)
    function d(px) { return px * dScale }
    function cd(px) { return px * chromeScale }
    function wideAxes(w, wt) { return { "wdth": w, "wght": wt } }
    // a page with a side column: where its columns start and end (under the host's top bar, over the footer)
    property real topInset: d(140)
    readonly property real effTopInset: Math.min(topInset, Math.max(cd(112), height * 0.125))
    readonly property real maxTopInset: Math.min(132 * maxChromeScale, height * 0.125)
    readonly property real footerReserve: Math.min(cd(90), height * 0.09)
    readonly property real maxFooterReserve: Math.min(90 * maxChromeScale, height * 0.09)
    readonly property real sideMargin: Math.min(cd(72), width * 0.042)
    readonly property real sideGap: Math.min(cd(52), width * 0.03)

    // ---------------------------------------------------------------- the focus
    property var regs: []
    property Item focused: null
    property string section: ""
    property var lastKey: ({})              // per section: where the focus was in it
    property var firstKey: function () { return "" }            // a section's own first place ("": its first part, by position)
    property real sideScale: 1              // the side column's scale (the lens follows it)
    property Item body: null                // (its LensBody)
    signal railed(string id, bool enter)
    signal focusMoved(Item was)
    signal past(int dx, int dy)
    function reg(f) { regs.push(f) }
    function unreg(f) { const i = regs.indexOf(f); if (i >= 0) regs.splice(i, 1); if (focused === f) { focused = null; refocusTimer.restart() } }
    function findKey(k) { return regs.find(f => f.fkey === k && f.visible) || null }
    function focusKey(k, from) { const f = findKey(k); if (f) focusItem(f, from) }
    // (timers, not Qt.callLater: they die with the page, a late call on a gone page threw)
    Timer { id: refocusTimer; interval: 0; onTriggered: lp.refocus() }
    Timer { id: relensTimer; interval: 0; onTriggered: lp.relens() }
    Timer { id: enterTimer; interval: 0; onTriggered: lp.focusKey(lp.entryKey(), "key") }
    Timer { id: focusTimer; interval: 0; onTriggered: { const k = lp.pendingKey; lp.pendingKey = ""; lp.focusKey(k, "key") } }
    property string pendingKey: ""
    function relensSoon() { relensTimer.restart() }
    function refocusSoon() { refocusTimer.restart() }
    function enterSoon() { enterTimer.restart() }               // into the section, once it's there
    function focusLater(k) { pendingKey = k; focusTimer.restart() }
    function refocus() { if (!focused) focusKey(entryKey(), "jump") }
    // a part that goes out of sight with the focus on it (a switch that no longer applies) hands it to the nearest one;
    // one that is laid out anew (a list remade under it stands at 0,0 for a moment) keeps the lens on it
    Connections {
        target: lp.focused
        function onXChanged() { lp.relensSoon() }
        function onYChanged() { lp.relensSoon() }
        function onVisibleChanged() { if (!lp.focused.visible) hiddenTimer.restart() }
    }
    Timer {
        id: hiddenTimer
        interval: 0
        onTriggered: {
            const f = lp.focused, c = lp.selector.current
            if (!f || f.visible || !lp.visible || !c) return
            let best = null, bs = 1e9
            for (const el of lp.regs) {
                if (!el.visible || el.opacity <= 0 || el.region || el.inSide !== f.inSide) continue
                const r = lp.rectOf(el), s = Math.hypot(r.x - c.x, (r.y - c.y) * 2)
                if (s < bs) { bs = s; best = el }
            }
            if (best) lp.focusItem(best, "jump")
        }
    }
    // where the focus lands in a section: where it was, else the page's choice, else its first part
    function entryKey() {
        const l = lastKey[section]
        if (l && findKey(l)) return l
        const own = firstKey()
        if (own && findKey(own)) return own
        let best = null
        for (const f of regs) if (!f.inSide && f.visible) { const p = f.mapToItem(lp, 0, 0); if (!best || p.y < best.y - 1 || (Math.abs(p.y - best.y) <= 1 && p.x < best.x)) best = { f: f, x: p.x, y: p.y } }
        return best ? best.f.fkey : "sec:" + section
    }
    function focusItem(f, from) {
        if (!f) return
        const was = focused
        focused = f
        if (was && was !== f) lensFromOutside = true
        if (!f.inSide && f.fkey) { const l = Object.assign({}, lastKey); l[section] = f.fkey; lastKey = l }
        if (from === "key" && f.rail && f.fkey.slice(4) !== section) railed(f.fkey.slice(4), false)     // walking the sections shows them
        if (from === "key") { quiet(450); if (body) body.show(f) }
        relens(!was || from === "jump")
        focusMoved(was)
        if (f !== was) heard.restart()
        if (Shell.debug && f !== was) { console.warn("ATOM", logName, "focus", f.fkey, "(" + from + ")"); partsLog.restart() }
    }
    // (a screen reader: where the focus came to; in a grid, its tile)
    Timer { id: heard; interval: 120; onTriggered: { const f = lp.focused; if (!f) return; if (f.region) Reader.say(f, [Reader.plain(f.told[1]) === f.tag ? "" : f.tag, f.told[1], f.told[2]].filter(w => w).map(Reader.plain).join(", ")); else Reader.stop(f) } }
    Connections { target: lp.focused; ignoreUnknownSignals: true; function onAtChanged() { if (lp.focused && lp.focused.region) heard.restart() } }
    function inBody(f) { return !!body && body.holds(f) }
    // where a part is, as the walk sees it: where the body's scroll will leave it
    function rectOf(f) {
        if (f.region) return f.lensRect()
        const t = f.lensItem || f
        const r = t.mapToItem(lp, 0, 0, t.width, t.height)
        if (inBody(f)) r.y -= body.toGo
        return r
    }
    // the keys and the D-pad: the nearest part that way (a slider takes left and right; a region walks itself first)
    function move(dx, dy) {
        quiet(450)
        const cur = focused
        if (!cur) { refocus(); return }
        if (cur.slider && dx) { cur.nudged(dx); return }
        if (cur.region && cur.step(dx, dy)) return
        if (dx > 0 && cur.rail) { focusKey(entryKey(), "key"); return }
        const c = rectOf(cur)
        if (!c) { refocus(); return }
        const ccx = c.x + c.width / 2, ccy = c.y + c.height / 2
        let best = null, bs = 1e9
        for (const el of regs) {
            if (el === cur || !el.visible || el.opacity <= 0) continue
            if (dy && el.inSide !== cur.inSide) continue        // (up and down stay in their column: past its top is the top bar)
            const r = el.region ? el.mapToItem(lp, 0, 0, el.width, el.height) : rectOf(el)
            const rcx = r.x + r.width / 2, rcy = r.y + r.height / 2
            if (!(dx ? (dx > 0 ? rcx > ccx + 2 : rcx < ccx - 2) : (dy > 0 ? rcy > ccy + 2 : rcy < ccy - 2))) continue
            const p = dx ? (dx > 0 ? r.x - (c.x + c.width) : c.x - (r.x + r.width)) : (dy > 0 ? r.y - (c.y + c.height) : c.y - (r.y + r.height))
            const ov = dx ? Math.min(c.y + c.height, r.y + r.height) - Math.max(c.y, r.y) : Math.min(c.x + c.width, r.x + r.width) - Math.max(c.x, r.x)
            const s = Math.max(p, 0) + (ov > 0 ? 0 : -ov * 3) + (dx ? Math.abs(rcy - ccy) : Math.abs(rcx - ccx)) * 0.05
            if (s < bs) { bs = s; best = el }
        }
        if (!best) { past(dx, dy); return }
        if (dx < 0 && best.inSide && !cur.inSide) best = findKey("sec:" + section) || best      // back to the section it came from
        if (best.region) best.enterFrom(c, dx, dy)
        focusItem(best, "key")
    }
    function activate() {
        const f = focused
        if (!f) return
        if (Shell.debug) console.warn("ATOM", logName, "activate", f.fkey)
        if (f.rail) railed(f.fkey.slice(4), true)
        else f.activated()
    }

    // ---------------------------------------------------------------- the pointer: it takes the focus where it rests, only when it
    // really moved (a grid scrolling under a still pointer, a section changing under it, or the page itself coming up
    // under it isn't the pointer)
    property double movedAt: 0
    property double quietUntil: 0
    property point lastPointerAt: Qt.point(-999, -999)
    function quiet(ms) { quietUntil = Math.max(quietUntil, Date.now() + (ms || 200)) }
    HoverHandler { id: pointer }
    readonly property point pointerAt: pointer.point.scenePosition     // (in the window: the page sliding under a still pointer isn't a move)
    onPointerAtChanged: notePointer(pointerAt)
    function notePointer(pt) {
        if (Math.hypot(pt.x - lastPointerAt.x, pt.y - lastPointerAt.y) < 3) return
        lastPointerAt = pt
        movedAt = Date.now()
    }
    function pointerFresh() { const t = Date.now(); return t - movedAt < 150 && t > quietUntil }
    function pointed(f) { if (f !== focused && pointerFresh()) focusItem(f, "mouse") }
    // a grid's tile under the pointer: the grid picks it (its owner keeps the index), then the focus is there
    function pointedTile(region, i, click) {
        if (!click && !pointerFresh()) return
        region.pick(i, !!click)
        if (focused !== region) focusItem(region, "mouse"); else { relens(); focusMoved(region) }
    }
    function clicked(f, focusOnly) {
        focusItem(f, "mouse")
        if (focusOnly) return
        if (f.rail) railed(f.fkey.slice(4), false)
        else f.activated()
    }

    // ---------------------------------------------------------------- the lens: Rice Selector (its style says how it moves:
    // settings motion.ring), clipped to the grid or the body it's in; a part's own parts (a grid's tiles) are other
    // places for it (Focusable.at)
    readonly property Selector selector: sel
    Selector { id: sel; style: Prefs.get("motion.ring"); unit: lp.d(1) }
    property bool lensValid: false
    property bool lensFromOutside: false        // (just came into a clipped place from outside: not clipped till it settles)
    property real lensClipY: 0
    property real lensClipH: 0
    readonly property bool lensClipActive: !!(focused && (focused.region || inBody(focused)) && !lensFromOutside && lensClipH > 0)
    Connections { target: sel; function onMovingChanged() { if (!sel.moving) lp.lensFromOutside = false } }
    function updateLensClip(f) {
        const cr = f && f.region && f.lensClipRect ? f.lensClipRect() : f && inBody(f) ? body.mapToItem(lp, 0, 0, body.width, body.height) : null
        if (cr && cr.height > 0) { lensClipY = cr.y; lensClipH = cr.height }
        else lensClipH = 0
    }
    function lensOffscreen() {
        const c = sel.current
        return lensClipActive && !!c && (c.y + c.h <= lensClipY + 4 || c.y >= lensClipY + lensClipH - 4)
    }
    // where the lens goes: the part as it is NOW (rectOf, for the keys' walk, looks where a scrolling body will be)
    function lensRectOf(f) {
        if (f.region) return f.lensRect()
        const t = f.lensItem || f
        return t.mapToItem(lp, 0, 0, t.width, t.height)
    }
    // jump: just be there; fadeIn: show up there (it was out of sight); else the style moves it there, or, the same
    // part moved (a scroll, a layout), it stays on it (carrying the rest along unless it's still coming in from outside)
    function relens(jump, fadeIn) {
        const f = focused
        if (!f) { lensValid = false; lensClipH = 0; sel.hide(); return }
        updateLensClip(f)
        const r = lensRectOf(f)
        if (!r || r.width <= 0 || r.height <= 0) { lensValid = false; return }
        const sc = f.inSide ? sideScale : 1
        const gap = f.lensGap * sc, rad = f.lensRadius * sc
        const how = fadeIn ? "appear" : (jump || !lensValid) ? "jump" : "key"
        if (how !== "key") lensFromOutside = false
        sel.place({ x: r.x - gap, y: r.y - gap, w: r.width + 2 * gap, h: r.height + 2 * gap, radius: rad + gap }, how, f, f.at, !lensFromOutside)
        lensValid = true
    }
    // a grid's focus went to another of its tiles (its owner keeps the index): the lens goes there
    function tileMoved(region) { if (focused !== region) return; const off = lensOffscreen(); relens(off, off); focusMoved(region) }
    // a focused grid scrolling: the lens stays on its tile, in the same frame (no lag behind the tiles)
    function followScroll(region) { if (focused === region) relens() }
    onWidthChanged: relensSoon()
    onHeightChanged: relensSoon()
    onDScaleChanged: relensSoon()           // (the launcher's own size changed: everything moved)
    onSideScaleChanged: relensSoon()

    // ---------------------------------------------------------------- news: a line that comes up for a moment (LensNews shows it)
    property string news: ""
    function say(t) { news = t; newsTimer.restart() }
    Timer { id: newsTimer; interval: 2400; onTriggered: lp.news = "" }
    // news with something to do about it: { text, act: its button, keys: what else does it, run }. It stays for ten seconds, and
    // comes back after a line said meanwhile
    property var offer: null
    function sayWith(text, act, keys, run) { news = ""; offer = { text: text, act: act, keys: keys, run: run }; offerTimer.restart() }
    function takeOffer() { const o = offer; if (!o) return false; offer = null; o.run(); return true }
    Timer { id: offerTimer; interval: 10000; onTriggered: lp.offer = null }

    // ---------------------------------------------------------------- the tests: where the parts sit
    property point origin: Qt.point(0, 0)   // the window's place on the desktop
    Timer {
        id: partsLog
        interval: Tokens.ms(520)
        onTriggered: {
            for (const f of lp.regs) {
                if (!f.visible || !f.fkey) continue
                const r = lp.rectOf(f)
                if (r) console.warn("ATOM", lp.logName, "part", f.fkey, "at", Math.round(lp.origin.x + r.x + r.width / 2), Math.round(lp.origin.y + r.y + r.height / 2))
            }
        }
    }
}
