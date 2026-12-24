import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import QtCore
import Atom.Native
import Rice

// The on-screen keyboard, for a game controller (bin/pad.py; Atom Pad holds its state), or a pointer when the
// real keyboard is away: the active layout's keys (the daemon reads them from XKB:
// ~/.cache/rice/pad-keyboard.json), shifted and AltGr labels as the layout has them, a set of accented letters,
// and the rest of a laptop keyboard (Esc and F1-F12 in a short row on top; PrtSc, Del; Home, End, PgUp, PgDn
// down the right; the arrows). Shift, Ctrl, Alt and Super are sticky, as on Windows' On-Screen Keyboard: tapped
// once, on for the next key; again, locked (a dot) until tapped off. It lives on its screen's KeyboardWindow (that
// surface never takes the keyboard, so the text field or lock screen password box keeps the focus, and is allowed
// above KWin's lock screen via LockScreenOverlay):
// Glass in the screen's palette and its own material (the Theme page's Materials: the plate, and the keys on it).
// The D-pad moves the focus (a ring that glides from key to key), A types the focused one, the pointer clicks any;
// held, a key stays lit and repeats. Typing goes through the daemon as key presses. It moves out of the way: dragged
// by any bare part of it (its edge and grip, the gaps, the hints; never from a key), or flipped between the bottom
// and the top of the screen (the controller's View); and it's any size: by its corners, or the tools above the keys.
// Each screen remembers both (settings osk.<display id>). The window puts `shapes` in its input mask and blur.
Item {
    id: kb
    required property RicePalette pal
    required property string screenName
    property real ui: 1
    function u(n) { return Math.round(n * ui) }

    readonly property var behind: Shell.behind && Shell.behind.kind === "keyboard" && Shell.behind.screen === screenName ? Shell.behind : null    // (to be looked at)
    readonly property bool wanted: (Pad.oskShown && Pad.oskScreen === screenName) || !!behind
    property real p: wanted ? 1 : 0
    Behavior on p { NumberAnimation { duration: kb.wanted ? Tokens.ms(340) : Tokens.ms(200); easing.type: Easing.BezierSpline
                                      easing.bezierCurve: kb.wanted ? Tokens.calmIn : Tokens.calmOut } }
    readonly property bool shown: p > 0.001
    readonly property real rise: (1 - p) * u(36)
    readonly property var shapes: shown ? [{ x: plate.x, y: plate.y + rise, width: plate.width, height: plate.height, radius: plate.radius }] : []
    property string material: ""                // its glass's material (Glass): the screen's keyboard one
    readonly property var blurShapes: plateGlass.blurs ? shapes : []     // KWin's blur only under obsidian and Blur

    // ---- the layout
    readonly property string home: String(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/^file:\/\//, "")
    WatchedJson { id: layoutFile; path: kb.home + "/.cache/rice/pad-keyboard.json" }
    readonly property var lay: layoutFile.value || ({ rows: [[], [], [], []] })
    readonly property bool hasAltGr: (lay.rows || []).some(r => r.some(k => !!(k.l[2] || k.l[3])))
    readonly property var accents: [["à", "á", "â", "ã", "ä", "è", "é", "ê", "ë", "ì", "í", "î", "ï"],
                                    ["ò", "ó", "ô", "õ", "ö", "ù", "ú", "û", "ü", "ç", "ñ"],
                                    ["ý", "ÿ", "æ", "œ", "ß", "€", "£", "«", "»", "¿", "¡"]]
    // rows of keys, 16 units wide (a 15-unit main block and a column for Home, End, PgUp, PgDn, as a laptop's):
    // { t: "char" | "text" | "fn" | a name (specs), w (units), k (a layout key) | s (text) | n (F1-F12) }
    readonly property int cols: 16
    readonly property var rows: {
        const r = lay.rows || [[], [], [], []]
        const chars = i => (r[i] || []).map(k => ({ t: "char", w: 1, k: k }))
        const texts = i => accents[i - 1].map(s => ({ t: "text", w: 1, s: s }))
        const acc = Pad.layer === "accents"
        const row0 = chars(0), row1 = acc ? texts(1) : chars(1), row2 = acc ? texts(2) : chars(2), row3 = acc ? texts(3) : chars(3)
        const fill = (n, used) => Math.max(1, 15 - n - used)
        const fkeys = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12].map(n => ({ t: "fn", w: 1, n: n }))
        const lshift = row3.length >= 11 ? 1.25 : 2.25                 // (an ISO keyboard's: < > left of Z)
        const space = 13 - 3 * 1.25 - (hasAltGr ? 1.25 : 0)
        return [
            [{ t: "esc", w: 1 }].concat(fkeys).concat([{ t: "prtsc", w: 1 }, { t: "del", w: 1 }, { t: "hide", w: 1 }]),
            row0.concat([{ t: "bksp", w: fill(row0.length, 0) }, { t: "home", w: 1 }]),
            [{ t: "tab", w: fill(row1.length, 0) }].concat(row1).concat([{ t: "end", w: 1 }]),
            [{ t: "layer", w: 1.75 }].concat(row2).concat([{ t: "enter", w: fill(row2.length, 1.75) }, { t: "pgup", w: 1 }]),
            // (Up stands over Down: both at 14-15)
            [{ t: "shift", w: lshift }].concat(row3).concat([{ t: "shift", w: Math.max(1, 14 - lshift - row3.length) },
                                                            { t: "up", w: 1 }, { t: "pgdn", w: 1 }]),
            [{ t: "ctrl", w: 1.25 }, { t: "meta", w: 1.25 }, { t: "alt", w: 1.25 }, { t: "space", w: space }]
                .concat(hasAltGr ? [{ t: "altgr", w: 1.25 }] : [])
                .concat([{ t: "left", w: 1 }, { t: "down", w: 1 }, { t: "right", w: 1 }]),
        ]
    }
    // the keys that aren't characters: what they press (evdev codes) and show (a Material Symbols glyph, or a word)
    readonly property var specs: ({
        esc: { code: 1, word: "Esc" }, prtsc: { code: 99, word: "PrtSc" }, del: { code: 111, word: "Del" },
        home: { code: 102, word: "Home" }, end: { code: 107, word: "End" }, pgup: { code: 104, word: "PgUp" }, pgdn: { code: 109, word: "PgDn" },
        bksp: { code: 14, glyph: "backspace" }, tab: { code: 15, glyph: "keyboard_tab" }, enter: { code: 28, glyph: "keyboard_return" },
        space: { code: 57, word: "" },
        left: { code: 105, glyph: "keyboard_arrow_left" }, right: { code: 106, glyph: "keyboard_arrow_right" },
        up: { code: 103, glyph: "keyboard_arrow_up" }, down: { code: 108, glyph: "keyboard_arrow_down" },
        ctrl: { word: "Ctrl" }, alt: { word: "Alt" }, meta: { word: "Super" }, altgr: { word: "AltGr" },
        shift: { glyph: "shift" }, layer: { word: "áé" }, hide: { glyph: "keyboard_hide" }
    })
    function fnCode(n) { return n <= 10 ? 58 + n : 76 + n }         // F1-F10 59-68, F11 87, F12 88
    function modOf(t) { return t === "shift" ? Pad.shift : t === "ctrl" ? Pad.ctrl : t === "alt" ? Pad.alt : t === "meta" ? Pad.meta : 0 }
    // what a key shows and types now (shift, caps on letters, AltGr). Caps leaves a shortcut alone: Ctrl+C
    // stays Ctrl+C (a browser's Ctrl+Shift+C is its inspector)
    function letter(k) { return !!k.l[0] && k.l[0] !== k.l[0].toUpperCase() && k.l[1] === k.l[0].toUpperCase() }
    function level(k) {
        const up = Pad.shift === 1 || (Pad.shift === 2 && letter(k) && !Pad.mods())
        return (Pad.altgr ? 2 : 0) + (up ? 1 : 0)
    }
    // its face: { glyph } (an icon) or { word } (a character or a name)
    function face(key) {
        if (key.t === "char") { const k = key.k, l = level(k); return { word: k.l[l] || k.l[l & 2] || k.l[0] } }
        if (key.t === "text") return { word: Pad.shift ? key.s.toUpperCase() : key.s }
        if (key.t === "fn") return { word: "F" + key.n }
        if (key.t === "shift") return { glyph: Pad.shift === 2 ? "keyboard_capslock" : "shift" }
        if (key.t === "layer") return { word: Pad.layer === "accents" ? "abc" : "áé" }
        return specs[key.t] || { word: "" }
    }
    // a key goes out with what's on (Shift as its level for characters; Caps never shifts the others), then the
    // ones on for one key are spent
    function act(key) {
        const t = key.t, sp = specs[t] || {}
        if (t === "char") {
            const k = key.k, l = level(k)
            Pad.key(k.code, (l & 1 ? 1 : 0) | (l & 2 ? 2 : 0) | Pad.mods())
            Pad.spend()
        } else if (t === "text") {
            Pad.text(Pad.shift ? key.s.toUpperCase() : key.s)
            Pad.spend()
        } else if (t === "fn" || sp.code) {
            Pad.key(t === "fn" ? fnCode(key.n) : sp.code, (Pad.shift === 1 ? 1 : 0) | Pad.mods())
            Pad.spend()
        } else if (t === "shift" || t === "ctrl" || t === "alt" || t === "meta") Pad.cycle(t)
        else if (t === "altgr") Pad.altgr = !Pad.altgr
        else if (t === "layer") Pad.layer = Pad.layer === "letters" ? "accents" : "letters"
        else if (t === "hide") Pad.hide()
    }

    // ---- the D-pad's focus: a row and a key in it (row -1: the tools above the keys); up and down land on the one
    // nearest across
    property int fr: 3
    property int fc: 6
    function countIn(ri) { return ri < 0 ? tools.length : (rows[ri] || []).length }
    function across(it) { return it ? it.mapToItem(plate, it.width / 2, 0).x : 0 }
    Connections {
        target: Pad
        enabled: kb.wanted
        function onMove(dx, dy) {
            if (dx) { const n = kb.countIn(kb.fr); kb.fc = (kb.fc + dx + n) % n; return }
            const nr = Math.max(-1, Math.min(kb.rows.length - 1, kb.fr + dy))
            if (nr === kb.fr) return
            const x = kb.across(kb.keyAt(kb.fr, kb.fc))
            let best = 0, bd = Infinity
            for (let i = 0; i < kb.countIn(nr); i++) { const d = Math.abs(kb.across(kb.keyAt(nr, i)) - x); if (d < bd) { bd = d; best = i } }
            kb.fr = nr
            kb.fc = best
        }
        // A goes down on it (and stays down: `held`, else it's a tap), and comes up
        function onPress(held) {
            const it = kb.keyAt(kb.fr, kb.fc)
            if (!it) return
            if (kb.padKey) kb.padKey.up()
            kb.padKey = held ? it : null
            it.down()
            it.use()
            if (!held) it.up()
        }
        function onRelease() { if (kb.padKey) kb.padKey.up(); kb.padKey = null }
        // the controller typed (X, Y, LB, RB, Menu) or clicked with the modifiers: the one-key ones are spent,
        // unless the click was on one of these keys (its own act() decides: a click on Ctrl turns it on)
        function onUsed() { if (Date.now() - kb.touched > 400) Pad.spend() }
    }
    property Item padKey: null              // the key the controller holds down
    property real touched: 0                // (a key last pressed or let go by a pointer)
    Connections {
        target: Pad
        enabled: kb.wanted
        function onFlip() { kb.flip() }
    }
    onRowsChanged: { fr = Math.min(fr, rows.length - 1); fc = Math.min(fc, Math.max(1, countIn(fr)) - 1) }
    onWantedChanged: if (wanted) {
        fr = 3
        fc = Math.floor(((rows[3] || []).length) / 2)
        report.restart()
        if (Shell.debug) console.warn("ATOM pad keyboard rows", rows.map(r => r.reduce((a, k) => a + k.w, 0)).join(","))   // (each cols wide)
    }
    onShownChanged: if (!shown && padKey) { padKey.up(); padKey = null }
    function keyAt(ri, ci) { if (ri < 0) return toolRep.itemAt(ci); const r = rowRep.itemAt(ri); return r ? r.keyAt(ci) : null }
    property int hot: -1                    // the row of the last key pressed (its ring goes over the rows around it)
    property int built: 0                   // (keys made: itemAt() doesn't notify, the ring reads this)

    // ---- where it sits and how big it is, on this screen: its default place (low over the bar, or up at the top: Game
    // Keeper's setting) at its own size, or where it was last dragged and sized to (settings osk.<display id> = { size, x, y }:
    // x and y are shares of the room around it, so they fit any size of it)
    readonly property string display: pal.values && pal.values._display && pal.values._display.id ? pal.values._display.id : screenName
    readonly property var saved: (Prefs.value.osk || {})[display] || ({})
    readonly property string savedText: JSON.stringify(saved)
    property real size: 1
    property var put: null                  // { x, y }, or null: its default place
    readonly property var sizes: [0.6, 1.5]
    function take() {
        const s = JSON.parse(savedText), n = v => typeof v === "number" && isFinite(v)
        size = n(s.size) ? Math.max(sizes[0], Math.min(sizes[1], s.size)) : 1
        put = n(s.x) && n(s.y) ? { x: Math.max(0, Math.min(1, s.x)), y: Math.max(0, Math.min(1, s.y)) } : null
    }
    onSavedTextChanged: if (!drag.active && !corner && !keepSoon.running) take()
    Component.onCompleted: take()
    Connections {
        target: Pad
        function onLockedChanged() {
            kb.lockSized = false
            if (!Pad.locked) kb.take()     // (drop any temporary lock-screen move/resize on unlock)
        }
    }
    readonly property bool moved: put !== null || Math.abs(size - 1) > 0.001
    function keep() { if (!Pad.locked) keepSoon.restart() }
    Timer {
        id: keepSoon
        interval: 700
        onTriggered: {
            if (Pad.locked) return       // (never write settings from the lock screen)
            const r = v => Math.round(v * 1000) / 1000
            const now = kb.moved ? Object.assign({ size: r(kb.size) }, kb.put ? { x: r(kb.put.x), y: r(kb.put.y) } : { x: null, y: null }) : null
            const patch = JSON.stringify({ osk: { [kb.display]: now } })
            if (Shell.debug) { console.warn("ATOM pad keyboard kept", patch); return }       // (the nested tests: never for real)
            sh.exec("osk", ["python3", kb.home + "/.config/plasma-rice/rice.py", "settings", "patch", patch])
        }
    }
    RiceShell { id: sh }

    readonly property real edge: u(12)
    readonly property real roomX: Math.max(0, width - plate.width - 2 * edge)
    readonly property real roomY: Math.max(0, height - plate.height - 2 * edge)
    readonly property bool startsHigh: (Prefs.value.pad || {}).osk_position === "top"
    readonly property real lowY: height - plate.height - u(Pad.locked ? 18 : 78)        // (above the bar's islands, or near the bottom on the lock screen)
    readonly property real topY: u(48)
    readonly property real homeY: startsHigh ? topY : lowY
    readonly property bool high: plate.y < (height - plate.height) / 2
    function shares(x, y) { return { x: roomX > 0 ? Math.max(0, Math.min(1, (x - edge) / roomX)) : 0.5, y: roomY > 0 ? Math.max(0, Math.min(1, (y - edge) / roomY)) : 1 } }
    // the controller's View: to the other end of the screen
    function flip() {
        const up = !high
        put = up === startsHigh ? null : shares((width - plate.width) / 2, up ? topY : lowY)
        keep()
        if (Shell.debug) console.warn("ATOM pad keyboard", up ? "up" : "down")
    }
    // bigger, smaller (the tools): about its middle, along the edge of the screen it's nearest to
    function resize(by) {
        const cx = plate.x + plate.width / 2, foot = plate.y + plate.height, up = high, was = put, y = plate.y
        const base = shownSize
        if (Pad.locked) lockSized = true
        size = Math.max(sizes[0], Math.min(sizes[1], Math.round((base + by) * 20) / 20))
        if (was) put = shares(cx - plate.width / 2, up ? y : foot - plate.height)
        keep()
    }
    // the tools above the keys: { t, glyph, tip, can }
    readonly property var tools: [
        { t: "smaller", glyph: "remove", can: shownSize > sizes[0] + 0.001 },
        { t: "bigger", glyph: "add", can: shownSize < Math.min(sizes[1], fits) - 0.001 },
        { t: "home", glyph: "restart_alt", can: moved || lockSized },
    ]
    function tool(t) {
        if (t === "smaller") resize(-0.1)
        else if (t === "bigger") resize(0.1)
        else if (t === "home") { lockSized = false; size = 1; put = null; keep() }
    }
    property string corner: ""              // the corner it's being sized by
    property bool lockSized: false          // user explicitly sized the keyboard while on the lock screen
    // where it is once it has settled, for whoever asks (Bus Peek "padKeyboard": the tests), in its screen's
    // logical coordinates
    Timer {
        id: report
        interval: 150
        onTriggered: if (kb.wanted) Bus.set("padKeyboard", { screen: kb.screenName, x: Math.round(plate.x), y: Math.round(plate.y),
                                                             width: Math.round(plate.width), height: Math.round(plate.height) })
    }

    // ---- the plate: the sheet's glass; as big as asked, and as the screen allows (whole pixels a key)
    readonly property real gap: Math.max(3, Math.round(u(7) * Math.min(1, size)))
    readonly property real most: Math.min((width - 2 * u(24) - 2 * plate.pad + gap) / cols,      // (across; and at most 72% of its height)
                                          (0.72 * height - plate.head - plate.pad - u(14) - hints.height - 5 * gap) / (0.86 * 5.64))
    readonly property real fits: Math.max(sizes[0], most / u(68))                                 // the biggest size there's room for
    // On the lock screen, fit below Plasma's centered password box (~63% down) until the user resizes it.
    readonly property real lockMost: Math.max(u(38), (0.35 * height - plate.head - plate.pad - u(14) - hints.height - 5 * gap) / (0.86 * 5.64))
    readonly property real shownSize: Math.min(size, fits, Pad.locked && !lockSized ? Math.max(sizes[0], lockMost / u(68)) : fits)
    readonly property real unit: Math.max(16, Math.floor(Math.min(most, u(68) * shownSize)))
    readonly property real keyH: Math.round(unit * 0.86)
    readonly property real fnH: Math.round(keyH * 0.64)           // (the top row's keys: short, as a laptop's)
    readonly property var keyLook: Prefs.keys(pal)                // what the keys are made of (the Theme page's Materials)
    readonly property var keyRects: {
        const out = []
        let y = 0
        rows.forEach((r, i) => {
            const h = i === 0 ? fnH : keyH
            let x = 0
            for (const k of r) { const w = Math.round(unit * k.w - gap); out.push({ x: x, y: y, width: w, height: h, radius: u(i === 0 ? 8 : 10) }); x += w + gap }
            y += h + gap
        })
        return out
    }
    Item {
        id: plate
        readonly property real pad: kb.u(16)
        readonly property real head: kb.u(42)              // (room for the grip and the tools; not "top": FINAL on Item)
        readonly property real radius: Math.round(Tokens.radius.xl * kb.ui)
        width: 2 * pad + kb.cols * kb.unit - kb.gap
        height: head + kb.fnH + 5 * (kb.keyH + kb.gap) + kb.u(14) + hints.height + pad
        x: Math.round(kb.put && !kb.behind ? kb.edge + kb.put.x * kb.roomX : (kb.width - width) / 2)
        y: Math.round(kb.behind ? Math.max(kb.edge, kb.behind.floor - height - kb.u(24)) : kb.put ? kb.edge + kb.put.y * kb.roomY : Math.max(kb.edge, kb.homeY))
        readonly property bool glides: kb.shown && kb.p > 0.5 && !drag.active && !kb.corner
        Behavior on x { enabled: plate.glides; NumberAnimation { duration: Tokens.ms(360); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmMove } }
        Behavior on y { enabled: plate.glides; NumberAnimation { duration: Tokens.ms(360); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmMove } }
        onXChanged: report.restart()
        onYChanged: report.restart()
        visible: kb.shown
        opacity: kb.p
        transform: Translate { y: kb.rise }

        Glass {
            id: plateGlass
            anchors.fill: parent
            radius: plate.radius
            fill: kb.pal.light ? Tokens.neutral.light : Tokens.neutral.dark
            fillAlpha: kb.pal.light ? 0.86 : 0.8
            rimA: kb.pal.primary
            rimB: kb.pal.tertiary
            material: kb.material
            area: "keyboard"
            pal: kb.pal
            screenSize: Qt.size(kb.width, kb.height)       // (its window covers the screen)
            screenPos: Qt.point(plate.x, plate.y + kb.rise)
            live: LiveGlass.available && (!Pad.locked || LiveGlass.lockScreen)
        }
        // its bare parts move it (declared under the keys: a press on a key always types). Measured in the
        // window's coordinates, which don't move with it (in its own, the moving plate fed back into the drag)
        Item {
            anchors.fill: parent
            HoverHandler { id: bare; cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor }
            DragHandler {
                id: drag
                target: null
                // never takes a drag over from a key (by default a DragHandler may steal it from the MouseArea
                // under the pointer: pressing a key and moving a little moved the whole keyboard)
                grabPermissions: PointerHandler.TakeOverForbidden
                property point from
                onActiveChanged: {
                    if (active) from = Qt.point(plate.x, plate.y)
                    else kb.keep()
                    if (Shell.debug && !active) console.warn("ATOM pad keyboard dragged to", Math.round(plate.x), Math.round(plate.y))
                }
                onCentroidChanged: if (active) kb.put = kb.shares(from.x + centroid.scenePosition.x - centroid.scenePressPosition.x,
                                                                  from.y + centroid.scenePosition.y - centroid.scenePressPosition.y)
            }
        }
        // its corners size it, the opposite one staying where it is
        Repeater {
            model: [["left", "top"], ["right", "top"], ["left", "bottom"], ["right", "bottom"]]
            Item {
                id: cn
                required property var modelData
                readonly property bool atLeft: modelData[0] === "left"
                readonly property bool atTop: modelData[1] === "top"
                readonly property bool busy: kb.corner === modelData.join(" ")
                width: kb.u(30); height: width
                x: atLeft ? -kb.u(4) : plate.width - width + kb.u(4)
                y: atTop ? -kb.u(4) : plate.height - height + kb.u(4)
                HoverHandler { id: cnHover; cursorShape: cn.atLeft === cn.atTop ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor }
                DragHandler {
                    target: null
                    grabPermissions: PointerHandler.TakeOverForbidden
                    property point pin                  // the corner that stays, and how far the pointer is from this one
                    property real slack: 0
                    onActiveChanged: {
                        if (active) {
                            pin = Qt.point(cn.atLeft ? plate.x + plate.width : plate.x, cn.atTop ? plate.y + plate.height : plate.y)
                            slack = plate.width - Math.abs(centroid.scenePressPosition.x - pin.x)
                            kb.corner = cn.modelData.join(" ")
                        } else { kb.corner = ""; kb.keep(); if (Shell.debug) console.warn("ATOM pad keyboard sized to", Math.round(plate.width), Math.round(plate.height)) }
                    }
                    onCentroidChanged: if (active) {
                        if (Pad.locked) kb.lockSized = true
                        const want = Math.abs(centroid.scenePosition.x - pin.x) + slack
                        kb.size = Math.max(kb.sizes[0], Math.min(kb.sizes[1], kb.fits, (want - 2 * plate.pad + kb.gap) / kb.cols / kb.u(68)))
                        kb.put = kb.shares(cn.atLeft ? pin.x - plate.width : pin.x, cn.atTop ? pin.y - plate.height : pin.y)
                    }
                }
                Shape {             // a stroke along the corner, while the pointer is by it
                    anchors.fill: parent
                    opacity: cn.busy ? 0.9 : cnHover.hovered ? 0.6 : 0
                    Behavior on opacity { NumberAnimation { duration: Tokens.fast } }
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        readonly property real r: plate.radius - kb.u(6)
                        strokeWidth: kb.u(3); strokeColor: kb.pal.fg; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                        PathAngleArc {
                            centerX: cn.atLeft ? kb.u(4) + plate.radius : cn.width - kb.u(4) - plate.radius
                            centerY: cn.atTop ? kb.u(4) + plate.radius : cn.height - kb.u(4) - plate.radius
                            radiusX: plate.radius - kb.u(6); radiusY: radiusX
                            startAngle: (cn.atTop ? (cn.atLeft ? 180 : 270) : (cn.atLeft ? 90 : 0)) + 18
                            sweepAngle: 54
                        }
                    }
                }
            }
        }
        Rectangle {     // the grip
            anchors.horizontalCenter: parent.horizontalCenter
            y: kb.u(14)
            width: kb.u(46)
            height: kb.u(5)
            radius: height / 2
            color: C.alpha(kb.pal.fg, drag.active ? 0.55 : bare.hovered ? 0.4 : 0.22)
            Behavior on color { ColorAnimation { duration: Tokens.fast } }
        }

        Row {           // the tools, at the right end
            anchors.right: parent.right; anchors.rightMargin: plate.pad
            y: (plate.head - height) / 2
            spacing: kb.u(6)
            Repeater {
                id: toolRep
                model: kb.tools.length
                delegate: Item {
                    id: tl
                    required property int index
                    readonly property var tool: kb.tools[index]
                    readonly property real radius: height / 2
                    property real lit: 0
                    width: kb.u(38); height: kb.u(28)
                    function down() { fade.stop(); lit = 1 }
                    function up() { fade.restart() }
                    function use() { kb.tool(tool.t) }
                    NumberAnimation { id: fade; target: tl; property: "lit"; to: 0; duration: Tokens.ms(320); easing.type: Easing.OutCubic }
                    Rectangle {
                        anchors.fill: parent; radius: height / 2
                        color: C.mix(C.alpha(kb.keyLook.color, tlMa.containsMouse ? 0.7 : kb.keyLook.alpha), kb.pal.primary, tl.lit)
                    }
                    Text {
                        anchors.centerIn: parent
                        text: tl.tool.glyph
                        opacity: tl.tool.can ? 1 : 0.35
                        color: C.mix(kb.pal.fg, kb.pal.primaryInk, tl.lit)
                        font.family: Tokens.font.icons; font.pixelSize: kb.u(18)
                    }
                    MouseArea {
                        id: tlMa
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onPressed: { kb.touched = Date.now(); tl.down() }
                        onReleased: tl.up()
                        onCanceled: tl.up()
                        onClicked: { kb.fr = -1; kb.fc = tl.index; tl.use() }
                    }
                }
            }
        }

        RectangularShadow {     // the glow of the D-pad's focus (`ring`), in the accent: under the keys, so it never dims a label
            visible: ring.visible
            x: ring.x; y: ring.y; width: ring.width; height: ring.height
            radius: ring.radius
            blur: kb.u(18)
            spread: -kb.u(4)
            color: C.alpha(kb.pal.primary, 0.45 * Math.max(0.4, kb.pal.glow))
        }
        Loader {        // the keys' own material, one field under them all
            x: plate.pad; y: plate.head
            width: grid.width; height: grid.height
            active: kb.shown && kb.keyLook.material !== ""
            sourceComponent: KeyField {
                rects: kb.keyRects
                material: kb.keyLook.material
                pal: kb.pal
                screenPos: Qt.point(plate.x + plate.pad, plate.y + kb.rise + plate.head)
                screenSize: Qt.size(kb.width, kb.height)
            }
        }
        Column {
            id: grid
            x: plate.pad
            y: plate.head
            spacing: kb.gap
            Repeater {
                id: rowRep
                model: kb.rows.length
                delegate: Row {
                    id: rowItem
                    required property int index
                    readonly property var row: kb.rows[index] || []
                    z: index === kb.hot ? 1 : 0
                    spacing: kb.gap
                    function keyAt(i) { return keyRep.itemAt(i) }
                    Repeater {
                        id: keyRep
                        model: rowItem.row.length
                        onItemAdded: kb.built++
                        delegate: Key {
                            required property int index
                            board: kb
                            key: rowItem.row[index] || ({ t: "", w: 1 })
                            ri: rowItem.index
                            ci: index
                        }
                    }
                }
            }
        }

        // the D-pad's focus: a white ring outside the key with a gap (the launcher's), gliding between keys
        Rectangle {
            id: ring
            readonly property Item found: (kb.rows, kb.built, kb.fr, kb.fc, rowRep.count, toolRep.count, kb.keyAt(kb.fr, kb.fc))
            readonly property Item target: found && found.parent ? found : null
            readonly property Item line: target ? target.parent : null            // its row (the grid's, or the tools')
            readonly property real g: Math.max(2, kb.u(3))
            readonly property real w: Math.max(2, kb.u(2.5))
            visible: !!target && kb.shown
            x: target ? (kb.fr < 0 ? line.x : grid.x) + target.x - g - w : 0
            y: target ? (kb.fr < 0 ? line.y : grid.y + line.y) + target.y - g - w : 0
            width: target ? target.width + 2 * (g + w) : 0
            height: target ? target.height + 2 * (g + w) : 0
            radius: (target ? target.radius : kb.u(10)) + g + w
            color: "transparent"
            border.width: w
            border.color: kb.pal.light ? kb.pal.fg : "#ffffff"
            Behavior on x { NumberAnimation { duration: Tokens.ms(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmMove } }
            Behavior on y { NumberAnimation { duration: Tokens.ms(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmMove } }
            Behavior on width { NumberAnimation { duration: Tokens.ms(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmMove } }
            Behavior on height { NumberAnimation { duration: Tokens.ms(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmMove } }
        }

        // the controller's buttons, quietly (the launcher's hints)
        Row {
            id: hints
            anchors.horizontalCenter: parent.horizontalCenter
            y: grid.y + grid.height + kb.u(14)
            spacing: kb.u(18)
            scale: Math.min(1, (plate.width - 2 * plate.pad) / Math.max(1, implicitWidth))       // (a small keyboard: they shrink to fit)
            Repeater {
                model: [["A", "Type"], ["X", "Delete"], ["Y", "Space"], ["LT", "Shift"], ["RT", "áé"], ["LB  RB", "Cursor"], ["☰", "Enter"],
                        ["View", "Move"], ["B", "Close"]]
                Row {
                    required property var modelData
                    spacing: kb.u(6)
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(kb.u(22), ht.implicitWidth + kb.u(12))
                        height: kb.u(22)
                        radius: modelData[0].length === 1 ? height / 2 : kb.u(6)
                        color: "transparent"
                        border.width: 1
                        border.color: C.alpha(kb.pal.fg, 0.24)
                        Text { id: ht; anchors.centerIn: parent; text: modelData[0]; color: kb.pal.fgDim; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: kb.u(11.5) }
                    }
                    Text { anchors.verticalCenter: parent.verticalCenter; text: modelData[1]; color: kb.pal.fgDim; font.family: Tokens.font.ui; font.weight: Font.Medium; font.pixelSize: kb.u(12.5) }
                }
            }
        }
    }

    // ---- one key: a light fill over the keyboard (Prefs.keys: its colour, how solid, its outline), its label (the shifted and
    // AltGr ones small in its corners on a symbol key). A modifier that's on is lit in the accent; locked, it also has a dot.
    // A press fills it with the accent and lets a ring go from its edge; held, it stays lit, and types again and again
    component Key: Item {
        id: k
        property var board: null           // (an inline component sees no ids of its file: the keyboard, passed in)
        property var key: ({ t: "", w: 1 })
        property int ri: 0
        property int ci: 0
        readonly property bool special: key.t !== "char" && key.t !== "text"
        readonly property bool jewel: key.t === "enter"
        readonly property int mod: k.board.modOf(key.t)
        readonly property bool on: mod > 0 || (key.t === "altgr" && Pad.altgr) || (key.t === "layer" && Pad.layer === "accents")
        readonly property bool dead: key.t === "char" && !!key.k.dead && !!key.k.dead[k.board.level(key.k)]
        readonly property var face: k.board.face(key)
        readonly property var look: k.board.keyLook
        readonly property real radius: k.board.u(k.ri === 0 ? 8 : 10)
        readonly property bool again: k.key.t === "char" || k.key.t === "text"      // (held, it repeats)
                                      || ["bksp", "del", "space", "enter", "left", "right", "up", "down", "pgup", "pgdn"].indexOf(k.key.t) >= 0
        width: Math.round(k.board.unit * key.w - k.board.gap)
        height: ri === 0 ? k.board.fnH : k.board.keyH
        z: pop < 0.999 ? 1 : 0
        property bool pressed: false
        property bool repeated: false
        property real lit: 0
        property real pop: 1               // the ring on its way out (0..1)
        readonly property color accent: k.jewel ? k.board.pal.fg : k.board.pal.primary
        readonly property color accentInk: k.jewel ? k.board.pal.surfaceLowest : k.board.pal.primaryInk
        function use() { k.board.act(k.key) }
        function down() {
            settle.stop()
            repeated = false
            pressed = true
            lit = 1
            k.board.hot = ri
            burst.restart()
            if (again) rep.wait(420)
        }
        function up() { rep.stop(); if (!pressed) return; pressed = false; settle.restart() }
        Timer {
            id: rep
            repeat: true
            function wait(ms) { interval = ms; restart() }
            onTriggered: { interval = 55; k.repeated = true; k.use() }
        }
        SequentialAnimation {
            id: settle
            PauseAnimation { duration: Tokens.ms(110) }        // (a quick tap is seen too)
            NumberAnimation { target: k; property: "lit"; to: 0; duration: Tokens.ms(360); easing.type: Easing.OutCubic }
        }
        NumberAnimation { id: burst; target: k; property: "pop"; from: 0; to: 1; duration: Tokens.ms(420); easing.type: Easing.OutCubic }
        Rectangle {         // the ring
            readonly property real out: k.board.u(12) * k.pop
            visible: k.pop < 0.999
            anchors.fill: parent; anchors.margins: -out
            radius: k.radius + out
            color: "transparent"
            border.width: k.board.u(3) * (1 - 0.5 * k.pop); border.color: C.alpha(k.accent, 0.85 * (1 - k.pop))
        }
        transform: Scale { origin.x: k.width / 2; origin.y: k.height / 2; xScale: 1 - 0.05 * k.lit; yScale: xScale }
        Rectangle {
            readonly property color rest: k.jewel ? k.board.pal.primary
                 : k.on ? C.alpha(k.board.pal.primary, k.mod === 2 ? 0.5 : 0.34)
                 : C.alpha(k.look.color, Math.min(1, k.look.alpha * (k.special ? 0.75 : 1) + (ma.containsMouse ? 0.18 : 0)))
            anchors.fill: parent
            radius: k.radius
            color: C.mix(rest, k.accent, k.lit)
            border.width: 1
            border.color: k.on ? C.alpha(k.board.pal.primary, 0.8) : C.alpha(k.board.pal.edge, k.jewel ? 0 : k.look.outline)
            Rectangle {     // a breath of light at the top (the glass's sheen)
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 1 }
                height: parent.height * 0.45
                radius: parent.radius - 1
                visible: !k.jewel
                gradient: Gradient {
                    GradientStop { position: 0; color: C.alpha("#ffffff", 0.06) }
                    GradientStop { position: 1; color: "transparent" }
                }
            }
        }
        Text {          // the label: a character, a glyph, or the key's name
            anchors.centerIn: parent
            readonly property bool named: k.special && !k.face.glyph          // (Esc, F5, Ctrl, PgUp...)
            text: k.face.glyph || k.face.word || ""
            color: C.mix(k.jewel ? k.board.pal.primaryInk : k.dead ? k.board.pal.primary : k.on ? k.board.pal.fg
                         : C.alpha(k.look.ink, k.special ? 0.88 : 1), k.accentInk, k.lit)
            font.family: k.face.glyph ? Tokens.font.icons : Tokens.font.ui
            font.weight: k.special ? Font.Medium : Font.DemiBold
            font.pixelSize: Math.round(k.board.keyH * (k.face.glyph ? 0.36 : named ? 0.23 : 0.34))
        }
        Rectangle {     // locked
            visible: k.mod === 2
            anchors { right: parent.right; top: parent.top; rightMargin: k.board.u(7); topMargin: k.board.u(7) }
            width: k.board.u(5); height: width; radius: width / 2
            color: k.board.pal.fg
        }
        Text {          // a symbol key's shifted character, small at the top left (not on letters: they're their capital)
            visible: k.key.t === "char" && !k.board.letter(k.key.k) && k.board.level(k.key.k) === 0 && !!k.key.k.l[1]
            x: k.board.u(7); y: k.board.u(4)
            text: visible ? k.key.k.l[1] : ""
            color: C.mix(k.look.inkDim, k.accentInk, k.lit)
            font.family: Tokens.font.ui; font.pixelSize: Math.round(k.board.keyH * 0.2)
        }
        Text {          // its AltGr character, small at the bottom right
            visible: k.key.t === "char" && !Pad.altgr && !!k.key.k.l[2]
            anchors { right: parent.right; bottom: parent.bottom; rightMargin: k.board.u(7); bottomMargin: k.board.u(4) }
            text: visible ? k.key.k.l[2] : ""
            color: C.mix(k.board.pal.primary, k.accentInk, k.lit)
            font.family: Tokens.font.ui; font.pixelSize: Math.round(k.board.keyH * 0.2)
        }
        Text {          // the space bar says the layout
            visible: k.key.t === "space"
            anchors.centerIn: parent
            text: String(k.board.lay.layout || "").toUpperCase() + (k.board.lay.variant ? " · " + k.board.lay.variant : "")
            color: k.look.inkDim
            font.family: Tokens.font.ui; font.weight: Font.Medium; font.pixelSize: Math.round(k.board.keyH * 0.2); font.letterSpacing: k.board.u(1.5)
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true           // (a press that starts on a key types: it never moves the keyboard)
            cursorShape: Qt.PointingHandCursor
            onPressed: { k.board.touched = Date.now(); k.down() }
            onReleased: { k.board.touched = Date.now(); k.up() }
            onCanceled: k.up()
            onExited: if (pressed) rep.stop()
            onClicked: { k.board.fr = k.ri; k.board.fc = k.ci; if (!k.repeated) k.use() }
        }
    }
}
