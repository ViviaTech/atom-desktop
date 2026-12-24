pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import org.kde.layershell as LayerShell
import Rice
import Atom
import Atom.Native
import AtomBar
import "../model.js" as L
import "edit.js" as E

// Atom's taskbar editor on one screen (Editor.qml; docs/taskbar/README.md 4.7; the lab's "Showroom",
// studies/taskbar-editor.html v3). The desk steps back: the screen's windows go (as under the power page) and this
// window covers everything but the bar's own strip with the room's veil, the screen's launcher material. The real
// bar is the workbench: it shows through, live, and the editor draws its handles over it (island tags, rings, the
// zones' names, a dragged widget). Around it: the room (every screen and its bars, Room.qml), the Widgets shelf
// (WidgetShelf.qml) and the deck (Style, Bar, the selection: Deck.qml).
//
// Pointer: drag a widget along the bar (it opens a new island in a gap, joins one it's over, leaves when dragged far
// off), drag an island by its tag, drag a widget in from the shelf; click to select. Drag the bar's own edge for its
// size, its ends for its length (a ghost of the bar shows what it'll be; Plasma gets it on release). Keys and the pad (Atom.Native
// Gamepad: D-pad = arrows, A Enter, B Esc, X Menu, LB/RB Backtab/Tab, Y "north"): arrows walk the bar (Up: from a
// widget to its island, then up to the shelves), A grabs (arrows move it, A drops, B puts it back), X options, Y
// removes, LB/RB the deck's tabs, B done; Ctrl+Z / Ctrl+Shift+Z undo / redo. Hints show only the input in use.
// Under the nested tests (Shell.debug) it logs "ATOM editor {json}" whenever its state changes.
Window {
    id: win
    required property var screenObj
    readonly property string screenName: win.screenObj ? win.screenObj.name : ""

    title: win.wanted ? Shell.nameOf("bareditor") : ""
    screen: win.screenObj
    x: win.screenObj ? win.screenObj.virtualX : 0
    y: win.screenObj ? win.screenObj.virtualY : 0
    width: win.screenObj ? win.screenObj.width : 0
    height: win.screenObj ? win.screenObj.height : 0
    onScreenChanged: if (win.screenObj && screen?.name !== win.screenObj.name) screen = win.screenObj
    transientParent: null
    color: "transparent"
    flags: Qt.FramelessWindowHint
    visible: true

    LayerShell.Window.scope: "utility"          // (a known scope: an unknown one makes KWin call it a normal window)
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom
                             | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: win.wanted ? LayerShell.Window.KeyboardInteractivityExclusive
                                                        : LayerShell.Window.KeyboardInteractivityNone
    LayerShell.Window.activateOnShow: true
    LayerShell.Window.wantsToBeOnActiveScreen: false

    readonly property Item bar: Editor.bar
    readonly property bool wanted: Editor.wanted && Editor.screen === win.screenName

    // ---- the look: the palette's ink on the room's veil (the lab's --ink, --glass, --panel, --lens) ----
    RicePalette { id: palette; output: win.screenName }
    readonly property RicePalette pal: palette
    readonly property bool light: palette.light
    readonly property color ink: palette.fg
    readonly property color ink2: palette.fgDim
    readonly property color primary: palette.primary
    readonly property color lens: win.light ? C.mix(palette.primary, palette.fg, 0.3) : C.mix(palette.fg, palette.primary, 0.14)
    readonly property color panelColor: win.light ? C.alpha("#ffffff", 0.62) : C.alpha(palette.surfaceLowest, 0.58)
    readonly property color plate: C.alpha(palette.surfaceLowest, win.light ? 0.74 : 0.64)     // under words that stand on the wallpaper
    readonly property color rim: C.alpha(win.ink, 0.11)
    readonly property color glass1: C.alpha(win.ink, 0.07)
    readonly property color glass2: C.alpha(win.ink, 0.12)
    readonly property color danger: palette.red
    // the lab drew it on the 1440p (2226 x 1252 logical): everything scales from there with the screen
    readonly property real k: Math.max(0.5, Math.min(win.width / 2226, win.height / 1252))
    function d(n) { return Math.round(n * win.k) }
    FontLoader { id: hubot; source: Qt.resolvedUrl("../../../plasmoids/com.viviatech.launcher/contents/fonts/HubotSans.ttf") }
    readonly property string wide: hubot.status === FontLoader.Ready ? hubot.name : Tokens.font.display
    readonly property string sans: Tokens.font.ui

    // ---- where the bar is (this window covers its screen: window px = the screen's logical px) ----
    readonly property bool horizontal: win.bar ? win.bar.horizontal : true
    readonly property string edge: win.bar ? win.bar.edgeName : "bottom"
    readonly property bool atBottom: win.edge === "bottom"
    readonly property bool atTop: win.edge === "top"
    readonly property bool atLeft: win.edge === "left"
    readonly property bool atRight: win.edge === "right"
    readonly property rect barRect: win.bar ? Qt.rect(win.bar.origin.x, win.bar.origin.y, win.bar.width, win.bar.height)
                                            : Qt.rect(0, win.height - 52, win.width, 52)
    // the bar's strip, left open (the real bar shows through), and the rest, which the room covers
    readonly property rect strip: win.atBottom ? Qt.rect(0, win.barRect.y, win.width, win.height - win.barRect.y)
                                : win.atTop ? Qt.rect(0, 0, win.width, win.barRect.y + win.barRect.height)
                                : win.atLeft ? Qt.rect(0, 0, win.barRect.x + win.barRect.width, win.height)
                                : Qt.rect(win.barRect.x, 0, win.width - win.barRect.x, win.height)
    readonly property rect room: win.atBottom ? Qt.rect(0, 0, win.width, win.strip.y)
                               : win.atTop ? Qt.rect(0, win.strip.height, win.width, win.height - win.strip.height)
                               : win.atLeft ? Qt.rect(win.strip.width, 0, win.width - win.strip.width, win.height)
                               : Qt.rect(0, 0, win.strip.x, win.height)
    // the room's content box: a band by the bar for the caption, the zones' names and the island tags; a margin on
    // the far side for the hints
    readonly property real nearBand: win.horizontal ? win.d(220) : win.d(150)
    readonly property real farBand: win.horizontal ? win.d(110) : win.d(70)
    readonly property rect box: win.atBottom ? Qt.rect(win.room.x, win.room.y + win.farBand, win.room.width, win.room.height - win.farBand - win.nearBand)
        : win.atTop ? Qt.rect(win.room.x, win.room.y + win.nearBand, win.room.width, win.room.height - win.nearBand - win.farBand)
        : win.atLeft ? Qt.rect(win.room.x + win.nearBand, win.room.y + win.farBand, win.room.width - win.nearBand - win.farBand, win.room.height - 2 * win.farBand)
        : Qt.rect(win.room.x + win.farBand, win.room.y + win.farBand, win.room.width - win.nearBand - win.farBand, win.room.height - 2 * win.farBand)
    readonly property real shelfW: Math.min(win.d(400), win.box.width * 0.24)
    readonly property real sideM: win.d(46)
    readonly property real shelfH: Math.min(win.box.height, win.d(700))
    // how far a point is from the bar, into the room
    function away(pt) {
        return win.atBottom ? win.barRect.y - pt.y : win.atTop ? pt.y - win.barRect.y - win.barRect.height
             : win.atLeft ? pt.x - win.barRect.x - win.barRect.width : win.barRect.x - pt.x
    }
    function along(pt) { return win.horizontal ? pt.x - win.barRect.x : pt.y - win.barRect.y }
    readonly property real removeAt: win.d(170)     // a widget dragged this far off the bar leaves it

    // ---- open, close: one clock (calm: the desk steps back, the room comes in, the shelves slide in) ----
    property real progress: 0
    readonly property int openMs: Tokens.ms(640)
    readonly property int closeMs: Tokens.ms(320)
    property bool closing: false
    NumberAnimation { id: openClock; target: win; property: "progress"; to: 1; duration: Math.max(1, win.openMs * (1 - win.progress)) }
    NumberAnimation {
        id: closeClock; target: win; property: "progress"; to: 0; duration: Math.max(1, win.closeMs * win.progress)
        onFinished: if (win.closing) win.gone()
    }
    // a part's entrance: 0..1 from `delay` ms after the start, over `dur` ms (closing runs it back)
    function enter(delay, dur) {
        return M.track(win.progress * win.openMs, Tokens.ms(delay), Tokens.ms(dur), M.enter)
    }
    property bool waitFrame: true
    onFrameSwapped: {
        if (!win.waitFrame)
            return
        win.waitFrame = false
        Windows.clear(win.screenName, "bareditor")        // (once this holds the keyboard: its first frame)
        openClock.restart()
    }
    onWantedChanged: if (!win.wanted) win.leave(); else win.comeBack()
    function leave() {
        if (win.closing)
            return
        if (win.held)
            win.cancel()
        win.sizing = null
        win.closing = true
        openClock.stop()
        Windows.restore(win.screenName, "bareditor")
        closeClock.restart()
    }
    function comeBack() {
        if (!win.closing)
            return
        win.closing = false
        closeClock.stop()
        Windows.clear(win.screenName, "bareditor")
        openClock.restart()
    }
    function gone() {
        for (const a in win.dimmed)
            win.undim(Number(a))
        Editor.showing = false
    }
    Component.onCompleted: {
        Windows.hold(win.screenName, "bareditor")
        win.startFocus()
        keys.forceActiveFocus()
        Reader.watch(win.contentItem)
        win.report()
    }

    // ---- the room's veil: the screen's launcher material, everywhere but the bar's strip ----
    Item {
        id: veilArea
        x: win.room.x
        y: win.room.y
        width: win.room.width
        height: win.room.height
        clip: true
        opacity: win.enter(0, 460)
        Backdrop {
            x: -veilArea.x
            y: -veilArea.y
            width: win.width
            height: win.height
            window: win
            pal: palette
            part: "launcher"
            blurArea: win.progress > 0.25 ? win.room : Qt.rect(0, 0, 1, 1)
            veil: 0
        }
    }

    // ---- the parts ----
    Room { id: roomView; host: win }
    WidgetShelf { id: shelf; host: win }
    Deck { id: deck; host: win }
    Bench { id: bench; host: win }
    Hints { host: win }

    // ---- input ----
    // the pointer: real moves make it the input (the hints go away)
    HoverHandler {
        property point last: Qt.point(-1, -1)
        onPointChanged: {
            const p = point.position
            if (last.x >= 0 && (Math.abs(p.x - last.x) > 2 || Math.abs(p.y - last.y) > 2))
                win.input = "pointer"
            last = p
        }
    }
    property string input: "pointer"           // pointer | keys | pad
    Connections {
        target: Gamepad
        enabled: win.wanted
        function onButton(name) {
            win.input = "pad"
            if (name === "north")
                win.removeFocused()
        }
    }
    Item {
        id: keys
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => win.key(event)
    }

    // ---- focus: which part, and where in it ----
    property string zone: "bench"               // bench | widgets | deck | room
    property string level: "item"               // on the bench: item | island
    property int focusItem: 0
    property string focusIsland: ""
    property int widgetIndex: 0
    property string tab: "bar"                  // the deck's: bar | look | selected
    property int deckRow: 0
    property int deckChip: 0
    property int roomIndex: 0
    property var selected: null                 // {kind: "item" | "island", id}
    property int hoverItem: 0
    property string hoverIsland: ""

    function shownItems() {
        const out = []
        if (!win.bar)
            return out
        for (const z of L.ZONES)
            for (const isl of win.bar.model.zones[z])
                for (const a of isl.items) {
                    const g = win.bar.geo.items[a]
                    if (g && g.len > 0)
                        out.push(a)
                }
        return out
    }
    function shownIslands() {
        const out = []
        if (!win.bar)
            return out
        for (const z of L.ZONES)
            for (const isl of win.bar.model.zones[z]) {
                const g = win.bar.geo.islands[isl.id]
                if (g && g.len > 0)
                    out.push(isl.id)
            }
        return out
    }
    function islandOf(a) {
        const l = win.bar ? win.bar.model : null, at = l ? L.locate(l, a) : null
        return at && !at.stash ? l.zones[at.zone][at.island].id : ""
    }
    function island(id) {
        return win.bar ? (L.islands(win.bar.model).find(x => x.id === id) ?? null) : null
    }
    function appletOf(a) {
        const s = win.bar ? win.bar.slots[a] : null
        return s ? s.applet : null
    }
    function nameOf(a) {
        const ap = win.appletOf(a)
        return ap ? String(ap.title || ap.pluginName) : String(a)
    }
    // what it's for, in the catalog's words
    function aboutOf(a) {
        const ap = win.appletOf(a)
        const e = ap ? (Editor.catalog.widgets || []).find(x => x.id === String(ap.pluginName)) : null
        return e ? e.description : ""
    }
    function names() {
        const out = {}
        if (win.bar)
            for (const a of L.flat(win.bar.model))
                out[a] = win.nameOf(a)
        return out
    }
    function islandName(id) { return E.islandName(win.island(id), win.names()) }
    // rects in this window (the bar's own coordinates moved to its place on the screen)
    function itemRect(a) {
        const s = win.bar ? win.bar.slots[a] : null
        return s ? Qt.rect(win.barRect.x + s.x, win.barRect.y + s.y, s.width, s.height) : null
    }
    function islandRect(id) {
        const i = win.bar ? win.bar.islandInfo[id] : null
        return i ? Qt.rect(win.barRect.x + i.x, win.barRect.y + i.y, i.w, i.h) : null
    }
    // the widget or island under a point on the bar
    function itemAt(pt) {
        for (const a of win.shownItems()) {
            const r = win.itemRect(a)
            if (r && pt.x >= r.x && pt.x < r.x + r.width && pt.y >= r.y - win.d(8) && pt.y < r.y + r.height + win.d(8))
                return a
        }
        return 0
    }

    function startFocus() {
        const items = win.shownItems()
        win.focusItem = items.length ? items[0] : 0
        win.focusIsland = win.focusItem ? win.islandOf(win.focusItem) : ""
        win.zone = "bench"
        win.level = "item"
    }

    // ---- keys ----
    readonly property int keyAlongBack: win.horizontal ? Qt.Key_Left : Qt.Key_Up
    readonly property int keyAlongOn: win.horizontal ? Qt.Key_Right : Qt.Key_Down
    readonly property int keyAway: win.atBottom ? Qt.Key_Up : win.atTop ? Qt.Key_Down : win.atLeft ? Qt.Key_Right : Qt.Key_Left
    readonly property int keyToward: win.atBottom ? Qt.Key_Down : win.atTop ? Qt.Key_Up : win.atLeft ? Qt.Key_Left : Qt.Key_Right
    function key(e) {
        win.input = Gamepad.sending ? "pad" : "keys"
        const k = e.key, ctrl = (e.modifiers & Qt.ControlModifier) !== 0
        e.accepted = true
        if (ctrl && (k === Qt.Key_Z || k === Qt.Key_Y)) {
            win.undoRedo(k === Qt.Key_Y || (e.modifiers & Qt.ShiftModifier) !== 0)
            return
        }
        if (win.held) {
            win.heldKey(k)
            return
        }
        if (win.sizing) {
            if (k === Qt.Key_Escape)
                win.sizing = null
            return
        }
        if (k === Qt.Key_Tab || k === Qt.Key_Backtab) {
            win.nextTab(k === Qt.Key_Tab ? 1 : -1)
            return
        }
        if (k === Qt.Key_Escape) {
            win.back()
            return
        }
        if (k === Qt.Key_Menu || (k === Qt.Key_F10 && (e.modifiers & Qt.ShiftModifier))) {
            win.options()
            return
        }
        if (k === Qt.Key_Delete) {
            win.removeFocused()
            return
        }
        if (win.zone === "bench") win.benchKey(k)
        else if (win.zone === "widgets") shelf.key(k)
        else if (win.zone === "deck") deck.key(k)
        else if (win.zone === "room") win.roomKey(k)
        else e.accepted = false
    }
    function back() {
        if (win.zone !== "bench") {
            win.zone = "bench"
            win.addTarget = null
        } else if (win.level === "island") {
            win.level = "item"
        } else {
            Editor.done()
        }
    }
    function benchKey(k) {
        if (k === win.keyAlongBack || k === win.keyAlongOn) {
            const dir = k === win.keyAlongOn ? 1 : -1
            if (win.level === "island") {
                const list = win.shownIslands(), i = list.indexOf(win.focusIsland)
                if (list.length)
                    win.focusIsland = list[Math.max(0, Math.min(list.length - 1, (i < 0 ? 0 : i + dir)))]
            } else {
                const list = win.shownItems(), i = list.indexOf(win.focusItem)
                if (list.length)
                    win.focusItem = list[Math.max(0, Math.min(list.length - 1, (i < 0 ? 0 : i + dir)))]
                win.focusIsland = win.islandOf(win.focusItem)
            }
        } else if (k === win.keyAway) {
            if (win.level === "item") {
                win.level = "island"
                win.focusIsland = win.islandOf(win.focusItem) || win.focusIsland
            } else {
                // up off the bar: to what's above the island (the shelves at the sides, the room in the middle)
                const r = win.islandRect(win.focusIsland), at = r ? (win.horizontal ? r.x + r.width / 2 : r.y + r.height / 2) : 0
                const span = win.horizontal ? win.width : win.height
                win.zone = at < span / 3 ? "widgets" : at > span * 2 / 3 ? "deck" : "room"
            }
        } else if (k === win.keyToward) {
            if (win.level === "island") {
                win.level = "item"
                const isl = win.island(win.focusIsland)
                if (isl && isl.items.indexOf(win.focusItem) < 0)
                    win.focusItem = isl.items[0]
            }
        } else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
            if (win.level === "island") win.grab("island", win.focusIsland, false)
            else if (win.focusItem) win.grab("item", win.focusItem, false)
        }
    }
    function roomKey(k) {
        const n = roomView.cards
        if (k === win.keyAlongBack || k === Qt.Key_Left) {
            if (win.roomIndex > 0) win.roomIndex--
            else win.zone = "widgets"
        } else if (k === win.keyAlongOn || k === Qt.Key_Right) {
            if (win.roomIndex < n - 1) win.roomIndex++
            else win.zone = "deck"
        } else if (k === win.keyToward) {
            win.zone = "bench"
        } else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
            roomView.activate(win.roomIndex)
        }
    }
    function nextTab(dir) {
        const tabs = deck.tabs
        const i = tabs.indexOf(win.tab)
        if (win.zone === "deck") win.tab = tabs[(i + dir + tabs.length) % tabs.length]      // (from elsewhere: into the one shown)
        win.deckRow = 0
        win.deckChip = 0
        win.zone = "deck"
    }
    // X: what the focus is, in the deck
    function options() {
        if (win.zone === "bench" || win.held) {
            win.selected = win.level === "island" ? { kind: "island", id: win.focusIsland } : { kind: "item", id: win.focusItem }
            win.tab = "selected"
            win.deckRow = 0
            win.deckChip = 0
            win.zone = "deck"
        }
    }
    function select(kind, id) {
        win.selected = { kind: kind, id: id }
        if (kind === "item") { win.focusItem = Number(id); win.focusIsland = win.islandOf(Number(id)); win.level = "item" }
        else { win.focusIsland = String(id); win.level = "island" }
        win.tab = "selected"
        win.deckRow = 0
        win.deckChip = 0
    }
    // Y / Delete: the focused widget or island leaves the bar (undo brings it back)
    function removeFocused() {
        if (win.held) {
            win.held = Object.assign({}, win.held, { away: true })
            win.drop()
            return
        }
        if (win.zone !== "bench")
            return
        if (win.level === "island" && win.focusIsland) {
            const list = win.shownIslands(), i = list.indexOf(win.focusIsland)
            Editor.removeIsland(win.focusIsland)
            win.settleNear(list, i, true)
        } else if (win.focusItem) {
            const list = win.shownItems(), i = list.indexOf(win.focusItem)
            Editor.removeItem(win.focusItem)
            win.settleNear(list, i, false)
        }
    }
    // the focus after things changed: the same thing if it's still there, else its neighbour
    function settleNear(list, i, islands) {
        Qt.callLater(() => {
            const now = islands ? win.shownIslands() : win.shownItems()
            const left = list.filter(x => now.indexOf(x) >= 0)
            const pick = list.slice(i + 1).find(x => now.indexOf(x) >= 0) ?? list.slice(0, i).reverse().find(x => now.indexOf(x) >= 0)
            if (islands) win.focusIsland = pick ?? (now[0] || "")
            else { win.focusItem = pick ?? (now[0] || 0); win.focusIsland = win.islandOf(win.focusItem) }
            if (win.selected && !(islands ? now.indexOf(win.selected.id) >= 0 : now.indexOf(Number(win.selected.id)) >= 0))
                win.selected = null
        })
    }
    // undo / redo; the focus goes to a widget that came back to the bar
    function undoRedo(redo) {
        if (win.held || !win.bar)
            return
        const onBar = () => L.ZONES.reduce((out, z) => out.concat(...win.bar.model.zones[z].map(isl => isl.items)), [])
        const before = onBar()
        if (redo) Editor.redo(); else Editor.undo()
        const back = onBar().find(a => before.indexOf(a) < 0)
        if (back) {
            win.focusItem = back
            win.focusIsland = win.islandOf(back)
            win.level = "item"
        }
        win.settle()
    }
    function settle() {
        Qt.callLater(() => {
            const items = win.shownItems()
            if (items.indexOf(win.focusItem) < 0)
                win.focusItem = items[0] || 0
            win.focusIsland = win.islandOf(win.focusItem) || win.focusIsland
            if (win.selected && win.selected.kind === "item" && items.indexOf(Number(win.selected.id)) < 0)
                win.selected = null
            if (win.selected && win.selected.kind === "island" && win.shownIslands().indexOf(win.selected.id) < 0)
                win.selected = null
        })
    }

    // ---- holding a widget or an island: it moves live on the bar ----
    // {kind: "item" | "island", id, start (the layout it was grabbed from), place, before (the editor's snapshot),
    //  fresh (brought in from the shelf now), pointer (dragged), away (dragged off: it'll leave)}
    property var held: null
    property var dimmed: ({})
    function dim(ids) {
        for (const a of ids) {
            const s = win.bar ? win.bar.slots[a] : null
            if (s) { s.opacity = 0.32; win.dimmed[a] = true }
        }
    }
    function undim(a) {
        const s = win.bar ? win.bar.slots[a] : null
        if (s) s.opacity = 1
        delete win.dimmed[a]
    }
    function undimAll() {
        for (const a in win.dimmed)
            win.undim(Number(a))
    }
    function heldIds(h) {
        if (!h) return []
        if (h.kind === "item") return [Number(h.id)]
        const isl = L.islands(h.start).find(x => x.id === h.id)
        return isl ? isl.items.slice() : []
    }
    function grab(kind, id, pointer) {
        if (!win.bar || win.held)
            return false
        const start = win.bar.model
        const place = kind === "island" ? E.islandPlace(start, id) : E.itemPlace(start, Number(id))
        if (!place)
            return false
        win.held = { kind: kind, id: kind === "item" ? Number(id) : id, start: start, place: place, before: Editor.snap(),
                     fresh: false, pointer: !!pointer, away: false }
        win.dim(win.heldIds(win.held))
        return true
    }
    function moveHeld(p) {
        const h = win.held
        if (!h || !p)
            return
        win.held = Object.assign({}, h, { place: p, away: false })
        win.bar.preview(h.kind === "island" ? E.putIsland(h.start, h.id, p) : E.putItem(h.start, h.id, p))
    }
    function heldKey(k) {
        const h = win.held
        if (k === win.keyAlongBack || k === win.keyAlongOn) {
            const dir = k === win.keyAlongOn ? 1 : -1
            win.moveHeld(h.kind === "island" ? E.stepIsland(h.start, h.id, h.place, dir) : E.stepItem(h.start, h.id, h.place, dir))
        } else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
            win.drop()
        } else if (k === Qt.Key_Escape) {
            win.cancel()
        } else if (k === Qt.Key_Delete) {
            win.removeFocused()
        }
    }
    // a drag: the place under the pointer, or off the bar (it'll leave)
    property point ghostAt: Qt.point(0, 0)
    function dragTo(pt) {
        win.ghostAt = pt
        const h = win.held
        if (!h)
            return
        if (win.away(pt) > win.removeAt) {
            if (!h.away) {
                win.held = Object.assign({}, h, { away: true })
                win.bar.preview(h.kind === "island" ? E.removeIsland(h.start, h.id) : L.insert(h.start, h.id, { stash: true }))
            }
            return
        }
        const along = win.along(pt), shown = win.bar.model
        const p = h.kind === "island" ? E.islandPlaceAt(shown, h.id, win.bar.geo, along, win.bar.length)
                                      : E.itemPlaceAt(shown, h.id, win.bar.geo, along, win.bar.length)
        if (h.away || !E.samePlace(p, h.place))
            win.moveHeld(p)
    }
    function drop() {
        const h = win.held
        if (!h)
            return
        win.held = null
        win.undimAll()
        if (h.away) {
            win.bar.setModel(h.start)
            if (h.kind === "island") {
                const list = win.shownIslands(), i = list.indexOf(h.id)
                Editor.removeIsland(h.id)
                win.settleNear(list, i, true)
            } else {
                const list = win.shownItems(), i = list.indexOf(h.id)
                Editor.removeItem(h.id)
                win.settleNear(list, i, false)
            }
            return
        }
        Editor.setLayout(win.bar.model, h.before)
        if (h.kind === "island") { win.focusIsland = h.id; win.level = "island" }
        else { win.focusItem = h.id; win.focusIsland = win.islandOf(h.id); win.level = "item" }
        win.zone = "bench"
        win.settle()
    }
    function cancel() {
        const h = win.held
        if (!h)
            return
        win.held = null
        win.undimAll()
        win.bar.setModel(h.start)
        if (h.fresh && win.bridge)
            win.bridge.removeWidgets([h.id])        // (it only just came: nothing to keep)
        win.settle()
    }

    // ---- the bar's own size, dragged by its edges: "inner" (toward the room: how thick), "start", "end" (how long) ----
    property string hoverEdge: ""
    property var sizing: null                   // {which, from (the press), rect (the bar it'll be), label, values}
    readonly property var bridge: win.bar ? win.bar.bridge : null
    readonly property real span: win.horizontal ? win.width : win.height
    readonly property bool canSize: deck.honours("size")
    readonly property bool canLength: deck.honours("length")
    // the edge under a point ("" = none); only what the bar's style lets be changed
    function edgeAt(pt) {
        const b = win.barRect, off = win.away(pt), at = win.horizontal ? pt.x : pt.y
        const a = win.horizontal ? b.x : b.y, z = a + (win.horizontal ? b.width : b.height)
        const out = Math.max(6, win.d(8)), inn = 3
        if (win.canLength && off <= 0 && off > -(win.horizontal ? b.height : b.width)) {
            // (an end in the screen's corner has nothing outside it to point at)
            if (at >= a - out && at < a + (a < out ? out : inn)) return "start"
            if (at > z - (win.span - z < out ? out : inn) && at <= z + out) return "end"
        }
        return win.canSize && off <= out && off > -inn && at >= a && at <= z ? "inner" : ""
    }
    function sizeGrab(which, pt) {
        if (!win.bridge || win.held)
            return false
        win.sizing = { which: which, from: pt, rect: win.barRect, label: "", values: null }
        win.sizeTo(pt)
        return true
    }
    function sizeTo(pt) {
        const s = win.sizing, st = win.bridge.state, b = win.barRect
        if (s.which === "inner") {
            const its = (Editor.catalog.sizes || {})[win.screenName] || { now: 0, normal: 0 }
            const t = E.sizeAt(st.thickness + win.away(pt) - win.away(s.from), its.now)
            const more = t.px - st.thickness
            const r = win.atBottom ? Qt.rect(b.x, b.y - more, b.width, b.height + more)
                    : win.atTop ? Qt.rect(b.x, b.y, b.width, b.height + more)
                    : win.atLeft ? Qt.rect(b.x, b.y, b.width + more, b.height) : Qt.rect(b.x - more, b.y, b.width + more, b.height)
            win.sizing = Object.assign({}, s, { rect: r, values: { thickness: t.px },
                                                label: (its.normal > 0 ? Words.times(t.px / its.normal) : t.px + " px") + (t.own ? " · this screen's size" : "") })
            return
        }
        const a = win.horizontal ? b.x : b.y, z = a + (win.horizontal ? b.width : b.height)
        const moved = win.horizontal ? pt.x - s.from.x : pt.y - s.from.y
        const l = E.lengthAt(st, a, z, win.span, s.which, (s.which === "end" ? z : a) + moved)
        win.sizing = Object.assign({}, s, {
            rect: win.horizontal ? Qt.rect(l.start, b.y, l.end - l.start, b.height) : Qt.rect(b.x, l.start, b.width, l.end - l.start),
            values: l.values, label: l.values.lengthMode === "fill" ? "The whole edge" : (l.end - l.start) + " px long"
        })
    }
    function sizeDrop() {
        const s = win.sizing
        win.sizing = null
        if (s && s.values)
            Editor.setWindow(s.values)
    }

    // ---- bringing a widget in from the shelf: Plasma makes it (as the widget explorer's drop does), the bar puts it
    // at the place asked (Bar.placeNext), then it's held like any other ----
    MimeData { id: mime }
    property var bringing: null                 // {plugin, name, icon, symbol, place, start, before, dropNow}
    property var addTarget: null                // a place picked on the bar (the empty centre's slot) for the next widget
    Timer { id: bringTimeout; interval: 6000; onTriggered: { if (win.bar && win.bar.placeNext) win.bar.placeNext = null; win.bringing = null } }
    function bringIn(w, place, pointer) {
        if (!win.bar || win.held || win.bringing)
            return
        const start = win.bar.model
        const at = place || win.addTarget || win.placeAfterFocus()
        win.addTarget = null
        win.bringing = { plugin: w.id, name: w.name, icon: w.icon, symbol: w.symbol || "", place: at, start: start,
                         before: Editor.snap(), pointer: !!pointer, dropNow: false }
        // one of its kind waits out of sight on the bar (put away a moment ago, or by an arrangement): it comes back as it was
        const waiting = win.bar.model.stash.find(a => Editor.pluginOf(a) === w.id)
        if (waiting !== undefined) {
            win.bar.setModel(E.putItem(start, waiting, at))
            win.arrived(waiting, true)
            return
        }
        const id = String(w.id).split("#")           // (a button: "plugin#module/id", atom/buttons.py)
        win.bar.placeNext = {
            plugin: id[0],
            config: id[1] ? { button: id[1] } : null,
            put: (m, id) => E.putItem(m, id, win.bringing ? win.bringing.place : at),
            done: id => win.arrived(id)
        }
        mime.set("text/x-plasmoidservicename", id[0])
        win.bar.container.processMimeData(mime, Math.round(win.bar.width / 2), Math.round(win.bar.height / 2))
        bringTimeout.restart()
        if (Shell.debug)
            console.warn("ATOM editor bring", w.id, JSON.stringify(at))
    }
    function arrived(id, kept) {
        bringTimeout.stop()
        const b = win.bringing
        win.bringing = null
        if (!kept)
            Editor.broughtIn(id)
        if (!b)
            return
        win.held = { kind: "item", id: Number(id), start: b.start, place: b.place, before: b.before, fresh: !kept,
                     pointer: b.pointer, away: false }
        win.dim([Number(id)])
        win.zone = "bench"
        win.level = "item"
        win.focusItem = Number(id)
        if (b.dropNow)
            Qt.callLater(win.drop)
    }
    // where a widget picked with keys goes: a new island after the focused one, else the start zone's end
    function placeAfterFocus() {
        const l = win.bar.model
        const p = win.focusIsland ? E.islandPlace(l, win.focusIsland) : null
        return p ? { zone: p.zone, kind: "new", index: p.index + 1 } : { zone: "start", kind: "new", index: l.zones.start.length }
    }
    // a shelf widget dragged with the pointer: made once it comes near the bar, then dragged as a widget
    function bringDrag(w, pt) {
        win.ghostAt = pt
        if (win.held) {
            win.dragTo(pt)
            return
        }
        if (win.bringing) {
            const p = E.itemPlaceAt(win.bar.model, -1, win.bar.geo, win.along(pt), win.bar.length)
            win.bringing = Object.assign({}, win.bringing, { place: p })
            return
        }
        if (win.away(pt) < win.removeAt)
            win.bringIn(w, E.itemPlaceAt(win.bar.model, -1, win.bar.geo, win.along(pt), win.bar.length), true)
    }
    function bringDrop() {
        if (win.held) win.drop()
        else if (win.bringing) win.bringing = Object.assign({}, win.bringing, { dropNow: true })
    }
    property var dragging: null                 // a shelf widget under the pointer: {name, icon, symbol}

    // ---- a screen reader: the part the keys are in, what they're on, and where a held one is now ----
    readonly property var zoneNames: ({ start: "start", center: "centre", end: "end" })
    function placeOf(kind, id) {
        const l = win.bar ? win.bar.model : null
        if (!l) return ""
        if (kind === "island") {
            const at = L.ZONES.find(z => l.zones[z].some(i => i.id === id))
            return at ? (l.zones[at].findIndex(i => i.id === id) + 1) + " of " + l.zones[at].length + " at the " + win.zoneNames[at] : ""
        }
        const at = L.locate(l, id)
        return at && !at.stash ? "In " + win.islandName(l.zones[at.zone][at.island].id) + ", at the " + win.zoneNames[at.zone] : ""
    }
    readonly property var spoken: {
        if (!win.wanted || !win.bar) return []
        void Editor.rev
        const h = win.held
        if (h && !h.pointer)
            return ["Held: " + (h.kind === "island" ? win.islandName(h.id) : win.nameOf(h.id)), h.away ? "Off the taskbar" : win.placeOf(h.kind, h.id)]
        if (win.zone === "widgets") return ["Widgets", shelf.heard]
        if (win.zone === "deck") return ["Choices"].concat(deck.heard)
        if (win.zone === "room") return ["Screens", roomView.heard]
        if (win.level === "island") return ["The taskbar's islands", win.islandName(win.focusIsland), win.placeOf("island", win.focusIsland)]
        return ["The taskbar", win.focusItem ? win.nameOf(win.focusItem) : "", win.placeOf("item", win.focusItem)]
    }
    property var heard: []
    onSpokenChanged: tellSoon.restart()
    Timer { id: tellSoon; interval: 140; onTriggered: win.heard = Reader.place(keys, win.spoken, win.heard) }
    Component.onDestruction: Reader.unwatch(win.contentItem)

    // ---- the log (nested tests) ----
    function report() {
        if (!Shell.debug || !win.bar)
            return
        const h = win.held
        console.warn("ATOM editor", JSON.stringify({
            screen: win.screenName, bar: win.bar.applet.id, wanted: win.wanted, progress: Math.round(win.progress * 100) / 100,
            zone: win.zone, level: win.level, item: win.focusItem, island: win.focusIsland, tab: win.tab, row: win.deckRow,
            chip: win.deckChip, widget: win.widgetIndex, room: win.roomIndex, input: win.input,
            selected: win.selected, held: h ? { kind: h.kind, id: h.id, place: h.place, away: h.away, fresh: h.fresh } : null,
            edge: win.hoverEdge, sizing: win.sizing ? { which: win.sizing.which, label: win.sizing.label, values: win.sizing.values } : null,
            window: win.bridge ? { thickness: win.bridge.thickness, length: Math.round(win.horizontal ? win.barRect.width : win.barRect.height), lengthMode: win.bridge.lengthMode,
                                   alignment: win.bridge.alignment, offset: win.bridge.offset } : null,
            bringing: win.bringing ? win.bringing.plugin : "", undo: Editor.history.length, redo: Editor.future.length,
            shelf: shelf.count, deck: deck.rowCount, tags: bench.tags, cards: roomView.cards,
            style: win.bar.styleId, strip: [win.strip.x, win.strip.y, win.strip.width, win.strip.height].map(Math.round)
        }))
    }
    readonly property string reportKey: [win.zone, win.level, win.focusItem, win.focusIsland, win.tab, win.deckRow, win.deckChip,
                                         win.widgetIndex, win.roomIndex, JSON.stringify(win.selected), JSON.stringify(win.held ? [win.held.place, win.held.away] : null),
                                         !!win.bringing, win.hoverEdge, win.sizing ? win.sizing.label : "", win.barRect.width, win.barRect.height, Editor.rev, win.progress >= 1, shelf.count, deck.rowCount].join("|")
    onReportKeyChanged: if (Shell.debug) reportTimer.restart()
    Timer { id: reportTimer; interval: 60; onTriggered: win.report() }
}
