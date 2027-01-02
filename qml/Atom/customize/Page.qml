pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Atom.Native
import Rice
import "../panels/parts"
import "places.js" as Places
import "stage.js" as Space

// Customize: the desktop taken apart in layers, and everything there is to set of it on sheets beside it (`atom customize`; Shell kind
// "customize", one screen's). The desktop is the real one, live, lifted off the screen (Stage); what there is to set is written as data
// (places.js); every value goes through one hand (Choices).
Item {
    id: page
    required property Window window             // CustomizeWindow, a screen's size
    required property string screenName
    signal gone()

    readonly property bool wanted: Shell.kind === "customize" && Shell.screen === page.screenName
    readonly property bool there: page.wanted || !stage.home       // (the desktop still on its way back)

    // ---- where you are: [] = every layer apart, ["taskbar", "material"] ... ----
    property var at: []
    // The layer pointed at: by its name (the keys too), by the wheel, or in the picture. Each keeps its own word, as one lets go after another has begun.
    readonly property string hot: page.level ? page.seen : page.named || page.rolled || page.seen
    property string named: ""
    property string rolled: ""
    property string seen: ""
    onHotChanged: if (Shell.debug) console.warn("ATOM customize lights", page.hot || "nothing")
    property string under_: ""                  // (tests: said when it changes)
    readonly property var levels: Places.levels(here, page.at)
    readonly property var level: page.levels[page.levels.length - 1] || null
    readonly property string levelTray: page.level && page.level.tray || ""
    readonly property var place: Places.find(page.at[0] || "")
    function go(to) {
        const list = Places.way(here, Array.prototype.slice.call(to || []).map(String)), was = page.crumbs
        page.rolled = page.seen = ""
        page.at = list.slice(0, Places.levels(here, list).length)
        kept.moved(was, page.crumbs)
        page.wish = null
        walk.turn(null)
        if (Shell.debug) console.warn("ATOM customize at", JSON.stringify(page.at), "pose", page.pose)
    }
    function back() { page.go(page.at.slice(0, -1)) }
    // what it stands in is gone, or somewhere else now (an Undo, a widget moved from a terminal): it goes after it, or a step out
    readonly property bool lost: !page.wish && page.at.length > 0 && page.levels.length < page.at.length
    onLostChanged: if (page.lost) follow.restart()
    Timer { id: follow; interval: 300; onTriggered: if (page.lost) page.go(page.at) }
    readonly property var crumbs: [{ name: "Customize", at: [] }].concat(page.levels.map(l => ({ name: l.name, at: l.at })))
    function goAsked() {
        const a = Shell.args || {}
        if (!a.at || a.at.length === undefined) return
        book.first = Number(a.tab) || 0
        if (a.bar) commands.barPicked = Number(a.bar)
        page.go(a.at)
        if (page.at.length < a.at.length) page.wish = Array.prototype.slice.call(a.at).map(String)
    }
    // where it was asked to open, while the page still reads what there is (a widget on the taskbar)
    property var wish: null
    readonly property bool granted: { const w = page.wish ? Places.way(here, page.wish) : null; return !!w && Places.levels(here, w).length === w.length }
    onGrantedChanged: if (page.granted) Qt.callLater(() => { if (page.wish) page.go(page.wish) })
    // through the layers, in depth
    function through(by) {
        const ids = Places.LAYERS.map(p => p.id), i = ids.indexOf(page.at[0])
        if (page.at.length && i < 0) return
        page.go([ids[Math.max(0, Math.min(ids.length - 1, i < 0 ? (by > 0 ? 0 : ids.length - 1) : i + by))]])
    }

    // ---- what there is, and its look ----
    Commands { id: commands; screenName: page.screenName; onTurned: (words, back) => foot.say(words); onChanged: did => foot.say(did + ".", true); onFailed: why => foot.say(why || "That didn't work.") }
    RicePalette { id: colours; output: page.screenName }
    RicePalette { id: theirs; output: here.shown.name || page.screenName }
    Here { id: here; model: commands; pal: theirs; book: book; pictured: here.shown.name === stage.showing }
    Deeds { id: deeds; c: here; page: page }
    // (what one of its buttons asks for comes into view)
    Connections { target: book; function onAsksChanged() { if (book.asks) asked.restart() } }
    Timer {
        id: asked
        interval: 120
        onTriggered: {
            const s = sheets.front, one = s ? s.rows.find(["menu", "family", "ask", "shut"]) : null
            if (one) s.view.contentY = Math.max(0, Math.min(s.view.contentHeight - s.view.height, book.asks.is === "popup" ? 0 : one.y - page.d(60)))
        }
    }
    // (off to the side, where what's read is laid out and never seen)
    WidgetBook { id: book; x: -20000; c: here; applet: page.place && page.place.applet && page.wanted ? page.place.applet(here, page.at) : null }
    function run(name, w, extra) { deeds.run(name, w, extra) }
    function ask(what) { asker.show(what) }     // (a name for something: Ask.qml)
    function menu(what) { menus.show(what) }    // (what can be done with one thing: Menu.qml)
    function say(words) { foot.say(words) }
    // a sheet over this one, to pick from a long list for the setting at `path` (places.js PICKS)
    function pick(kind, path) { page.go(page.at.concat("pick " + kind + " " + path)) }
    function pickUp(kind, id) { if (page.at[0] === "desktop") yard.pick(id); else bench.pick(kind, id) }
    function pressed() { return ui.keyed ? ui.focused : ui.over }
    // the setting something on a sheet belongs to: what else can be done with it
    function rowMenu(on) {
        let row = on
        while (row && !(row.spec && row.usually !== undefined)) row = row.parent
        if (!row || !row.path || row.path.startsWith("here.") || row.option.default === undefined) return
        const own = here.many && !here.all && (row.option.each || row.option.own), plain = !row.path.startsWith("bar.") && !row.path.startsWith("widget.") && !!here.option(row.path)
        const items = [!row.usual && { name: row.usually ? "As Atom has it: " + row.usually : "As Atom has it", icon: "restart_alt", act: () => row.back() },
                       own && { name: "The same on every screen", icon: "select_all", act: () => { here.alike([row.path]); page.say(row.name + " is the same on every screen now.") } },
                       plain && { name: "Copy as a command", icon: "terminal", act: () => { clip.text = "atom set " + row.path + " " + here.typed(row.value); clip.selectAll(); clip.copy(); page.say("Copied: " + clip.text) } }].filter(i => i)
        if (items.length) page.menu({ from: on, name: row.name || row.option.name, items: items })
    }
    Connections { target: ui; function onAsked(on) { page.rowMenu(on) } }
    TextEdit { id: clip; visible: false }
    // a sheet's whose-tag: this screen's for the others, or one of theirs here
    function copies(from) {
        const others = here.screens.filter(s => s.id !== here.display)
        page.menu({ from: from, name: here.shown.label, items: [{ name: "Put this on every screen", icon: "select_all", act: () => page.run("alike") }, null].concat(others.map(s => ({ name: "Take the " + s.label + "'s", icon: "input", act: () => page.run("theirs", s.name) }))) })
    }
    // the right button on the picture
    function stageMenu(layer, part, at) {
        const p = Places.find(layer || page.at[0] || ""), m = page.marks.find(q => q.layer === layer && q.id === part)
        page.menu({ at: at, name: m ? m.name : p ? p.name : "", items: [
            m && { name: "Customize " + m.name, icon: "tune", act: () => page.go([layer].concat(part.split("/"))) }, m && layer === "desktop" && { name: "Take it off", icon: "delete", act: () => page.run("removeWidget", part) },
            !m && p && page.at.join() !== p.id && { name: "Customize " + p.name.toLowerCase(), icon: p.icon, act: () => page.go([p.id]) }, null,
            { name: "Add a widget…", icon: "add_circle", act: () => page.go([layer === "taskbar" ? "taskbar" : "desktop", "all"]) }, { name: "Change the wallpaper…", icon: "wallpaper", act: () => page.go(["wall"]) }, { name: "Settings…", icon: "settings", act: () => page.leave(() => Shell.settings("")) }].filter(i => i !== false && i !== undefined) })
    }
    Connections { target: here.online; function onGot(path) { page.run("wall", path) } }
    function key(panel, code, say) { deeds.key(panel, code, say) }
    readonly property alias c: here
    SwatchScene { id: swatches; pal: theirs; w: ui.d(140); h: ui.d(86) }
    readonly property alias swatches: swatches
    readonly property alias shownPal: theirs
    readonly property Flickable sheetView: sheets.front ? sheets.front.view : null
    Ui {
        id: ui
        pal: colours
        // (as big as this screen's own size says, as far as it fits)
        k: Math.max(0.5, Math.min(page.width / 1640, page.height / 930, Math.max(colours.uiScale, page.width / 2226)))
        focused: walk.keyed ? walk.focusItem : null
        keyed: walk.keyed
    }
    function d(n) { return ui.d(n) }

    // ---- the desktop ----
    readonly property string pose: !page.wanted || page.peeking ? "home" : !page.level ? "all" : page.sided ? "deep" : (page.levels.slice().reverse().find(l => l.pose) || {}).pose || "flat"
    // ---- the widget you're in, among the pieces of its picture (atom/depth.py apart): { id, entry, lines, at: the first piece in front of it } ----
    readonly property var among: {
        const s = here.pictured && page.at[0] === "desktop" && page.at.length > 1 ? here.stand : null, e = s ? s.widgets.find(w => w.id === page.at[1]) : null
        if (!e || !e.box || !here.option("desk." + e.id + ".depth")) return null
        const cuts = here.pieces.slice(1).map(p => p.t), off = cuts.map(t => Math.abs(t - e.plane))
        const whole = Object.assign({}, e, { mask: "" }, e.face ? { face: Object.assign({}, e.face, { d: Object.assign({}, e.face.d, { near: "" }) }) } : {})        // (nothing's cut out of it: that's there, in front)
        return { id: e.id, entry: whole, lines: s.widgets.filter(w => w.in === e.id), at: e.plane === null || e.plane === undefined ? cuts.length + 1 : off.indexOf(Math.min(...off)) + 1 }
    }
    property var side: ({})                     // { a widget: seen from the side?, as somebody said }: by itself a clock is
    readonly property bool aside: !!page.among && (page.among.id in page.side ? page.side[page.among.id] : !!page.among.entry.face)
    readonly property bool sided: page.aside && here.pieces.length > 1 && page.at.length === 2 && !carry.held
    function look(id, side) { page.side = Object.assign({}, page.side, { [id]: side }) }
    readonly property string lifts: page.place ? page.place.layer ? page.place.id : page.place.lifts || "" : ""        // the layer that stands out
    readonly property bool bare: !!page.place && ["taskbar", "desktop"].indexOf(page.place.id) < 0 && !page.place.tray         // nothing lies under the picture there
    readonly property rect room: Qt.rect(page.d(50), page.d(page.bare ? 214 : 112), page.width - page.d(50 + 670 + 104), page.height - page.d((page.bare ? 214 : 112) + 90))
    // On the taskbar's page there's one taskbar, the picture's own: seen close by, whatever edge it's on, with the sheet beside it and what isn't on it below
    readonly property Item bar: page.at[0] === "taskbar" && page.at[1] !== "strip" && here.pictured ? here.arrangement.bar : null
    readonly property var close: {
        const b = page.bar, w = page.width, t = stage.there
        if (!b || !(w > 0) || !(t.w > 0)) return null
        const top = page.d(b.edgeName === "top" ? 124 : 112)
        return Object.assign({ edge: b.edgeName }, Space.close(b.edgeName, { l: page.d(50), t: top, r: w - page.d(50), b: foot.y - page.d(52) - bench.below }, w - page.d(50 + 620 + 34), w, page.height, t))
    }
    readonly property real barDeep: page.close ? page.bar.thickness * page.close.size : 0         // how thick it is there
    readonly property var marks: {
        const out = [], scr = here.pictured ? here.stand : null
        for (const w of (scr && scr.widgets) || []) if (w.box) out.push({ layer: "desktop", id: w.id, name: w.name, x: w.box.x, y: w.box.y, w: w.box.w, h: w.box.h })
        for (const w of here.pictured ? here.kdeThere : []) out.push(Object.assign({ layer: "desktop", id: w.id, name: w.name, r: 6 }, w.box))
        const arr = here.pictured ? here.arrangement : null
        for (const i of arr ? arr.islands : []) {           // (a widget before the island it's on)
            const isl = arr.islandRect(i.id)
            for (const w of i.items) { const r = arr.rectOf(w.id); if (r) out.push(Object.assign({ layer: "taskbar", id: i.id + "/" + w.id, name: w.name, r: 8 }, r)) }
            if (isl) out.push(Object.assign({ layer: "taskbar", id: i.id, name: i.name }, isl))
        }
        for (const o of arr ? arr.others : []) out.push(Object.assign({ layer: "taskbar", r: 14 }, o, { id: "bar:" + o.id }))
        if (arr && arr.drawerRect) out.push(Object.assign({ layer: "taskbar", id: "strip", name: "App drawer", r: 4 }, arr.drawerRect))
        return out
    }
    Stage {
        id: stage
        anchors.fill: parent
        window: page.window
        screenName: page.screenName
        pal: colours
        shownPal: theirs
        shown: page.wanted && here.shown.name || page.screenName
        wanted: page.wanted
        pose: page.pose
        pieces: page.at[0] === "desktop" && here.pictured ? here.pieces : []
        among: page.among
        picked: page.lifts || page.at[0] || ""
        about: page.at[0] || ""
        greet: page.at[0] === "lock" ? here.get("here.greet") || "lock" : ""
        c: here
        onAsked: (layer, part, at) => page.stageMenu(layer, part, at)
        part: page.at.slice(1).join("/")
        hot: page.hot
        room: page.room
        free: Qt.rect(names.x + names.near, page.d(84), names.width - names.near - names.far - page.d(14), page.height - page.d(84 + 76))
        close: page.close
        bare: page.bare
        movable: page.at[0] === "desktop" && here.pictured ? "desktop" : ""
        onLifted: (part, at) => { const w = here.onDesk(part); if (w) carry.lift({ kind: "widget", id: part, name: w.name, symbol: w.symbol, icon: w.icon, bare: true }, yard, at) }
        onMoved: at => carry.move(at)
        onDropped: at => carry.drop(at)
        onKept: carry.cancel()
        corner: 40 * ui.k
        marks: page.marks
        ring: ({ line: page.d(2.5), color: ui.lens })
        ui: ui
        had: page.over
        onHomeChanged: if (stage.home && !page.wanted) Qt.callLater(() => { if (!page.there) page.gone() })
        onPointed: (layer, part) => { page.rolled = ""; page.seen = layer === "wall" && page.at.length ? "" : layer; if (Shell.debug && page.under_ !== layer + "/" + part) { page.under_ = layer + "/" + part; console.warn("ATOM customize points at", page.under_) } }
        onPressed: (layer, part) => { if (part.startsWith("bar:")) { page.run("pickBar", Number(part.slice(4))); page.go([layer]) } else if (!layer) page.go(page.at.length > 1 ? [page.at[0]] : []); else page.go(part ? [layer].concat(part.split("/")) : [layer]) }
        // (with the layers apart the wheel goes through them, and a press opens the one that's lit; on a sheet it's for reading, and rolled beside it nothing is lost)
        onTurned: by => {
            if (page.at.length) return
            const ids = Places.LAYERS.map(p => p.id), i = ids.indexOf(page.hot)
            page.rolled = ids[Math.max(0, Math.min(ids.length - 1, i < 0 ? (by > 0 ? 0 : ids.length - 1) : i + by))]
        }
    }

    // what was open when this was asked for, which is lifted off with the desktop it's on
    property string over: ""

    // The launcher and a panel are up for their layers, once this stands in the desktop's place (nobody sees them come): the panel you're
    // on, else the Control Center.
    readonly property string shows: !page.wanted || !stage.up || stage.fresh ? "" : page.at[0] === "panels" && (page.at[1] === "keyboard" || page.at[1] in Shell.panels) ? page.at[1] : "control"
    onShowsChanged: if (page.shows) Shell.show(page.shows)
    // On Taskbar > Material the picture shows the free bar; on "When a window touches it" it shows the docked plate.
    readonly property string barPreview: !page.wanted || !stage.up || page.peeking || page.at[0] !== "taskbar" ? ""
        : page.at[1] === "material" ? "free"
        : page.at[1] === "docked" ? "docked" : ""
    onBarPreviewChanged: if (page.wanted || !Shell.looking || Shell.screen === page.screenName) Shell.barPreview = page.barPreview

    // ---- all that's round it ----
    Item {
        id: around
        anchors.fill: parent
        opacity: page.wanted && stage.up && !stage.fresh && !page.peeking ? 1 : 0
        enabled: opacity > 0.5
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: ui.ms(page.wanted ? 320 : 160); easing.type: Easing.OutQuad } }
        SelectorLayer { selector: walk.selector; part: "glow"; anchors.fill: parent; visible: walk.keyed && !!walk.focusItem; glow: C.alpha(ui.pal.primary, 0.4); blur: ui.d(30) }

        Names {
            id: names
            anchors { fill: parent; leftMargin: page.d(32); rightMargin: page.d(36) }
            ui: ui
            layers: page.listed(Places.LAYERS)
            every: page.listed(Places.EVERY)
            hot: page.hot
            opacity: page.level ? 0 : 1
            visible: opacity > 0
            enabled: !page.level
            Behavior on opacity { NumberAnimation { duration: ui.ms(page.level ? 90 : 260); easing.type: Easing.OutQuad } }     // (gone before a sheet lies there)
            onGo: to => page.go(to)
            // (the one before may let go first, or last: it's dark only once none of them is)
            onPoint: (layer, on) => { if (on) page.named = layer; else Qt.callLater(() => { if (page.wanted && page.named === layer && !names.shines(layer)) page.named = "" }) }
        }
        Sheets {
            id: sheets
            property int stopCol: 1
            readonly property string by: page.close ? page.close.edge : ""         // (it's over the picture there, never over the taskbar)
            anchors { right: parent.right; rightMargin: page.d(sheets.by ? 72 : 50); top: parent.top; topMargin: sheets.by === "top" ? page.close.t + page.barDeep + page.d(22) : page.d(sheets.by ? 132 : 104)
                      bottom: parent.bottom; bottomMargin: sheets.by === "bottom" ? page.height - page.close.b + page.barDeep + page.d(26) : page.d(66) }
            width: page.d(620)
            ui: ui; c: here; host: page
            levels: page.levels
        }
        // ---- under the picture: what's on the layer you're in, and what could be ----
        Item {
            id: tray
            property int stopCol: 0
            x: page.room.x
            y: page.room.y + page.height * Math.min(page.room.width / page.width, page.room.height / page.height) + page.d(12)
            width: page.room.width
            height: foot.y - y
            Bench {
                id: bench
                x: -tray.x; y: -tray.y; width: page.width; height: page.height
                ui: ui; c: here; host: page; stage: stage; carry: carry
                at: page.at
                close: page.close || was
                property var was: ({ edge: "bottom", l: 0, t: 0, r: 0, b: 0, size: 1 })
                Connections { target: page; function onCloseChanged() { if (page.close) bench.was = page.close } }
                enabled: !!page.close
                opacity: benchUp.at
                visible: opacity > 0
                transform: Translate { y: (1 - benchUp.at) * page.d(26) }
                Rise { id: benchUp; ui: ui; up: bench.enabled }
            }
            DeskBench {
                id: yard
                width: parent.width
                ui: ui; c: here; host: page; stage: stage; carry: carry
                enabled: page.at[0] === "desktop" && here.pictured && (!page.levelTray || !!carry.held)
                opacity: yardUp.at
                visible: opacity > 0
                transform: Translate { y: (1 - yardUp.at) * page.d(26) }
                Rise { id: yardUp; ui: ui; up: yard.enabled }
            }
            Loader {                            // (what else a place has there: trays/)
                id: own
                readonly property string which: carry.held || !page.place || !page.level ? "" : page.levelTray && here.pictured ? page.levelTray : page.place.tray && (page.at.length === 1 || page.level.picks) ? page.place.tray : ""
                property string held: ""        // (the one on its way out)
                onWhichChanged: if (which) held = which
                width: parent.width
                y: page.pose === "near" || page.pose === "open" ? Math.max(0, Math.min(page.d(972) - tray.y, tray.height - height - page.d(10))) : 0
                enabled: which !== ""
                active: which !== "" || ownUp.at > 0
                opacity: ownUp.at
                visible: opacity > 0
                transform: Translate { y: (1 - ownUp.at) * page.d(26) }
                Rise { id: ownUp; ui: ui; up: own.which !== "" }
                onHeldChanged: if (held) setSource("trays/" + held + "Tray.qml", { ui: ui, c: here, host: page })
            }
        }
        Header {
            id: header
            property int stopCol: -1
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: page.d(50); rightMargin: page.d(50); topMargin: page.d(32) }
            ui: ui
            at: page.at
            crumbs: page.crumbs
            layers: Places.LAYERS
            every: Places.there(here, Places.EVERY)
            screens: here.screens.map(s => ({ name: s.name, label: s.label, picture: commands.pic(s.thumb), w: s.w, h: s.h }))
            target: commands.target
            canUndo: commands.steps.length > 0
            canRedo: commands.redos.length > 0
            undoLine: commands.steps.length ? "Take back: " + commands.steps[commands.steps.length - 1].what + "." : ""
            redoLine: commands.redos.length ? "Do it again: " + commands.redos[commands.redos.length - 1].what + "." : ""
            onGo: to => page.go(to)
            onAim: name => commands.target = name || page.screenName
            onUndo: commands.undo()
            onRedo: commands.redo()
            onFind: finder.show("")
            onPeek: on => page.peeking = on
            onDone: Shell.close("customize")
        }
        Foot {
            id: foot
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: page.d(50); rightMargin: page.d(50); bottomMargin: page.d(24) }
            ui: ui
            now: carry.held ? carry.says : ""
            rest: page.level ? page.level.line || "" : "Pull out a layer, or click anything in it. The wheel goes through them."
            readonly property bool grips: !!walk.focusItem && walk.focusItem.grips === true
            readonly property string outward: page.at.length ? "Back" : "Done"
            onUndone: commands.undo()
            keys: Gamepad.inUse ? hand.buttons || [["✥", "Move"], ["A", "Choose"]].concat(foot.grips ? [["X", "Pick it up"]] : [], [["B", foot.outward], ["Y", "Find"], ["≡", "Undo"], ["⧉", "Look"]])
                                : hand.keys || [["↑ ↓ ← →", "Move"], ["Enter", "Choose"]].concat(foot.grips ? [["Hold Enter", "Pick it up"]] : [], [["Esc", foot.outward], ["Space", "Look"]])
        }
        Carry { id: carry; anchors.fill: parent; ui: ui }
        Finder {
            id: finder
            anchors.fill: parent
            ui: ui; c: here; host: page
            onChosen: hit => page.found(hit)
            onShut: keys.forceActiveFocus()
        }
        Ask {
            id: asker
            anchors.fill: parent
            ui: ui
            onShut: keys.forceActiveFocus()
        }
        Menu {
            id: menus
            readonly property var at: page.at       // (another place, whoever asked for it: what it was for is gone)
            onAtChanged: menus.hide()
            anchors.fill: parent; ui: ui
            onShut: keys.forceActiveFocus()
        }
        Walker {
            id: walk
            anchors.fill: parent
            page: around
            around: page
            pal: ui.pal
            ui: page.ui_
            view: sheets.front ? sheets.front.view : null
            log: "customize"
            ready: page.level ? !!sheets.front && sheets.front.level.key === page.level.key && sheets.front.open : names.opacity >= 0.5
            first: () => kept.start()
        }
        KeyPlace { id: kept; walk: walk; sheets: sheets }
        Connections { target: walk.keyed ? sheets.front : null; function onXChanged() { walk.relens("key") } }       // (the ring comes in with the sheet)
        KeyHand { id: hand; walk: walk; carry: carry }
    }
    readonly property real ui_: ui.k
    function listed(list) { return Places.there(here, list).map(p => ({ id: p.id, name: p.name, icon: p.icon, line: p.line, sum: p.sum(here) })) }

    // ---- the volume and brightness pop-up: a change of it shows at once, where it will stand ----
    AnnouncePlate {
        z: 30
        x: spot.x; y: spot.y
        screenName: page.screenName
        screenSize: Qt.size(page.width, page.height)
        pal: colours
    }

    // ---- the desktop as it is, for as long as it's asked for ----
    HoverHandler { id: hovers; onPointChanged: { const p = hovers.point.scenePosition; stage.lean(p.x, p.y) } }
    property bool peeking: false
    onPeekingChanged: if (Shell.debug) console.warn("ATOM customize looks at the desktop", peeking)

    // ---- the keys ----
    Item {
        id: keys
        focus: true
        function takeKeys(event) { if (finder.open || asker.open || menus.open) return; keys.forceActiveFocus(); walk.takeKeys(event) }
        Keys.onPressed: event => {
            event.accepted = true
            const k = event.key
            if (!Gamepad.sending) Gamepad.inUse = false
            if (page.peeking && k !== Qt.Key_Space) { page.peeking = false; return }
            if (hand.press(event) || k === Qt.Key_Escape && carry.cancel()) return
            if (k === Qt.Key_Space) { if (!event.isAutoRepeat) page.peeking = true; return }
            if (k === Qt.Key_Z && event.modifiers & Qt.ControlModifier) { if (event.modifiers & Qt.ShiftModifier) commands.redo(); else commands.undo(); return }
            if (walk.press(k)) return
            if (event.text === "." && walk.keyed && walk.focusItem && walk.focusItem.menu) { walk.focusItem.menu(); return }
            if (k === Qt.Key_Escape || k === Qt.Key_Back) { if (page.at.length) page.back(); else Shell.close("customize") }
            else if (k === Qt.Key_PageUp) page.through(1)
            else if (k === Qt.Key_PageDown) page.through(-1)
            else if (event.text.trim() && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) finder.show(event.text === "/" ? "" : event.text)
            else event.accepted = false
        }
        Keys.onReleased: event => { if (hand.release(event)) event.accepted = true; else if (event.key === Qt.Key_Space && !event.isAutoRepeat) { page.peeking = false; event.accepted = true } }
    }
    function takeKeys(event) { keys.takeKeys(event) }

    // ---- a game controller: its buttons with no key of their own (the rest come as keys: Atom.Native Gamepad) ----
    readonly property bool typing: finder.open || asker.open || menus.open || !!walk.typingIn
    onTypingChanged: {
        if (Shell.debug) console.warn("ATOM customize a line to type in", typing)
        Pad.forSearch(page.screenName, page.typing && !menus.open && Gamepad.inUse)        // (the on-screen keyboard comes and goes with it)
    }
    Connections {
        target: Gamepad
        enabled: page.wanted && !page.typing && !carry.held
        function onButton(name) {
            if (name === "select") page.peeking = !page.peeking
            else if (page.peeking) page.peeking = false
            else if (name === "north") finder.show("")
            else if (name === "start") commands.undo()
        }
    }

    // a button may open an app (KDE's "Switch Time Zone…"): the page leaves, or its window would open behind it
    property var known: null
    function watch() { page.known = stage.list ? stage.layers.windows.map(w => w.id) : null; opened.restart() }
    Timer { id: opened; interval: 5000; onTriggered: page.known = null }
    Connections { target: stage; function onListChanged() { if (page.wanted && page.known && stage.layers.windows.some(w => page.known.indexOf(w.id) < 0)) { page.known = null; Shell.close("customize") } } }

    // ---- found ----
    property string sought: ""                  // the row to show, once its sheet is there
    function found(hit) {
        if (hit.far) return page.leave(() => Shell.settings(hit.far))
        if (hit.run) { page.go(hit.to); page.run(hit.run, hit.with); return }
        page.go(hit.to)
        page.sought = hit.row || ""
        seek.name = hit.name || ""
        seek.tries = 0
        if (page.sought) seek.restart()
    }
    Timer {
        id: seek
        property int tries: 0
        property string name: ""                // (one of the buttons on a row)
        interval: 60
        onTriggered: {
            const s = sheets.front, one = s && s.level.at.join("/") === page.at.join("/") ? s.rows.at(page.sought) : null
            if (!one || !(one.height > 0)) { if (++seek.tries < 12) seek.restart(); return }
            s.view.contentY = Math.max(0, Math.min(s.view.contentHeight - s.view.height, one.y - (s.view.height - one.height) / 3))
            s.rows.light(page.sought)
            const on = walk.stops().filter(q => { for (let p = q; p; p = p.parent) if (p === one) return true; return false })
            const stop = on.find(q => walk.nameOf(q) === seek.name) || on[0]
            if (stop && walk.keyed) walk.go(stop)
        }
    }

    // ---- coming and going ----
    // (what runs once the desktop is back)
    property var after: null
    function leave(then) { page.after = then; Shell.close("customize") }
    onWantedChanged: {
        if (page.wanted) { page.over = page.under(); page.goAsked(); keys.forceActiveFocus(); here.ask(); Hotkeys.ears() }
        else { here.finish(); if (page.after) { const f = page.after; page.after = null; Qt.callLater(f) } }
    }
    Connections { target: Shell; function onArgsChanged() { if (page.wanted) page.goAsked() } }
    function under() { return Shell.under && Shell.under.kind === "launcher" ? "launcher" : "" }
    Component.onCompleted: { page.over = page.under(); page.goAsked(); keys.forceActiveFocus(); here.ask(); Hotkeys.ears() }
    Component.onDestruction: if (Shell.screen === page.screenName && Shell.barPreview) Shell.barPreview = ""
}
