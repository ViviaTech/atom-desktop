pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice

// The deck's Fine tune: everything finer about the surface shown, a few at a time. Along the top its halves (the taskbar at rest and
// docked, the keyboard and its keys, a taskbar's own settings and every taskbar's) and what can be done with what's there (keep it as
// a mix, back to how it comes, on all of the screen); under them the choices, each a tile: a slider, a switch, or one of a few.
// As the answers do, a change is worn at once (LookDeck.tryOn) and its command follows a rest.
// Keys and a controller walk the tiles; Enter turns a switch, presses a button, or takes hold of the rest: then left and right
// change it, until Enter or Esc lets go.
Item {
    id: ft
    required property var deck              // LookDeck
    readonly property var model: deck.model
    readonly property var pal: deck.pal
    function d(n) { return deck.d(n) }

    // ---- what it's about ----
    readonly property string tab: deck.tab
    readonly property var pages: tab === "taskbar" ? [["taskbar", "At rest"], ["taskbar_docked", "Docked"]].concat(model.barNow ? [["bar", "This taskbar"]] : [], [["bars", "Every taskbar"]])
                               : tab === "keyboard" ? [["keyboard", "Keyboard"], ["keys", "Keys"]] : []
    property string chosen: ""
    readonly property string page: pages.some(p => p[0] === chosen) ? chosen : pages.length ? pages[0][0] : tab === "strip" ? "strip" : deck.part
    readonly property bool everywhere: page === "bars"          // what only exists for every screen
    readonly property bool materials: ["bar", "bars", "strip"].indexOf(page) < 0
    readonly property string area: materials ? page : ""
    readonly property bool keys: area === "keys"
    readonly property bool bar: tab === "taskbar"
    readonly property string mat: Prefs.material(pal, deck.part || "taskbar")
    readonly property string matName: model.materialNames[mat] || ""
    readonly property bool liquid: mat === "liquid"
    readonly property var adds: Prefs.adds(area || "taskbar", pal)
    readonly property var own: Prefs.glass("", pal, bar)
    readonly property bool seesThrough: !keys && Prefs.materialSeeThrough(mat) && !(area === "windows" && Prefs.materialBlurs(mat))
    readonly property var mix: materials && !keys ? Prefs.mixes.find(m => Prefs.wearsMix(m, area, pal, mat)) || null : null
    readonly property string whichScreens: deck.all ? "every screen" : "this screen"

    // ---- its tiles: { id, kind: "slider" | "switch" | "pick" | "press", name, line, value, ... set(v) } ----
    function percent(v) { return Math.round(v * 100) + "%" }
    function materialTiles() {
        const out = [], a = ft.adds
        if (ft.keys) out.push({ id: "material", kind: "pick", name: "Material", value: a.material, line: "What the keys are made of, over the keyboard's own material.",
            of: [["", "The keyboard's"]].concat(ft.model.materialCatalog.filter(m => m.kind === "opaque" || m.kind === "wallpaper").map(m => [m.id, m.name])), set: v => ft.set(ft.area, "material", v || "auto") })
        const about = { "": ft.keys ? "The keys' own grey." : ft.matName + " with no colour added.", surface: "The screen's darkest surface.", accent: "The darkest surface with a breath of the accent.",
                        primary: "The screen's main accent.", tertiary: "The screen's third accent." }
        out.push({ id: "tint", kind: "colour", name: "Colour", value: a.tint, line: (about[a.tint] || "A colour of your own, whatever the wallpaper.") + (a.tint && a.tint[0] !== "#" ? " It follows the wallpaper." : ""),
            of: [["", Words.normal], ["surface", "Surface"], ["accent", "Accent"], ["primary", "Primary"], ["tertiary", "Tertiary"], ["pick", a.tint[0] === "#" ? a.tint : "Pick one"]],
            set: v => v === "pick" ? ft.pickColour() : ft.set(ft.area, "tint", v || "auto") })
        if (ft.keys || ft.liquid || a.tint) {
            const own = ft.keys ? (a.material ? 0 : Prefs.ownKeys.amount) : ft.liquid ? ft.own.amount : Prefs.tintAmount
            out.push({ id: "amount", kind: "slider", name: ft.keys ? "Solid" : "Amount", value: a.amount !== null ? a.amount : own, own: own, min: 0, max: 1, step: 0.02, say: ft.percent,
                line: ft.keys ? "How much of the keyboard behind them the keys cover." : "How much of the colour lies over what's behind.",
                set: v => ft.set(ft.area, "amount", Math.abs(v - own) < 0.005 ? "auto" : v) })
        }
        if (ft.liquid && !ft.keys)
            out.push({ id: "frost", kind: "slider", name: "Frost", value: a.frost !== null ? a.frost : ft.own.frost, own: ft.own.frost, min: 0, max: 24, step: 1, say: v => Math.round(v) + " px",
                line: "How blurred what's behind the glass is.", set: v => ft.set(ft.area, "frost", Math.abs(v - ft.own.frost) < 0.05 ? "auto" : v) })
        if (ft.keys)
            out.push({ id: "outline", kind: "slider", name: "Outline", value: a.outline !== null ? a.outline : Prefs.ownKeys.outline, own: Prefs.ownKeys.outline, min: 0, max: 1, step: 0.05, say: ft.percent,
                line: "How strong the line round each key is.", set: v => ft.set("keys", "outline", Math.abs(v - Prefs.ownKeys.outline) < 0.005 ? "auto" : v) })
        if (ft.seesThrough)
            out.push({ id: "readable", kind: "switch", name: "Keep text readable", value: a.readable,
                line: a.readable ? "Just enough shade for text to read over anything behind it." : ft.matName + " as it is: hard to read over a bright window.", set: v => ft.set(ft.area, "readable", v) })
        const info = ft.keys ? null : Prefs.materialInfo(ft.mat), now = Prefs.materialParams(ft.mat)
        for (const [i, p] of (info && info.params || []).slice(0, 4).entries())
            out.push({ id: "own:" + p.id, kind: "slider", name: p.name, value: now[["x", "y", "z", "w"][i]], own: p.default, min: p.min, max: p.max, step: p.step,
                say: v => Number(v).toFixed(p.step < 0.1 ? 2 : p.step < 1 ? 1 : 0), line: ft.matName + "'s own: it changes everywhere " + ft.matName + " is worn.", set: v => ft.setParam(p.id, v) })
        return out
    }
    function barTiles() {
        const m = ft.model, out = [], alone = !ft.deck.all && ft.deck.several
        out.push({ id: "size", kind: "slider", name: "Size", value: ft.deck.sizeNow, own: 1, min: 0.6, max: 2.5, step: 0.05, say: m.sizeText,
            line: "The taskbar, its panels and the desk's clocks" + (ft.deck.all ? ", on every screen without a size of its own." : "."), set: v => ft.deck.pend("size", () => ft.deck.setSize(v)) })
        if (alone) out.push({ id: "own", kind: "switch", name: "Its own size", value: ft.deck.ownSize, line: ft.deck.ownSize ? "Only this screen uses this size." : "This screen follows the size every screen has.",
            set: v => ft.deck.pend("own", () => m.setOwnSize(v)) })
        for (const o of (m.barStyle && m.barStyle.options) || []) {
            if (o.type === "enum" && (o.key === "corner" || o.key === "gap")) continue          // (questions of their own)
            const t = { id: "opt:" + o.key, name: o.label || o.key, value: m.barOption(o), line: "The style " + m.barStyle.name + "'s own.",
                        set: v => { ft.deck.tryOn({ bar: { [o.key]: v } }); ft.deck.pend("opt:" + o.key, () => m.setBarOption(o.key, v)) } }
            out.push(Object.assign(t, o.type === "bool" ? { kind: "switch" } : o.type === "enum" ? { kind: "pick", of: o.values.map(v => [v, Words.shape(v)]) }
                : { kind: "slider", own: Number(o.default) || 0, min: o.min ?? 0, max: o.max ?? 100, step: o.step ?? 1, say: v => v + (o.unit ? " " + o.unit : "") }))
        }
        return out
    }
    function barsTiles() {
        const m = ft.model, out = []
        out.push({ id: "auto", kind: "switch", name: "Fit each screen", value: m.autoSize, line: m.autoSize ? "A size counts from what suits each screen and how far away it is." : "A size is the same on every screen, whatever suits it.",
            set: v => ft.deck.pend("auto", () => m.setAutoSize(v)) })
        if (ft.deck.several) out.push({ id: "follow", kind: "switch", name: "Follow the pointer", value: m.barFollow, line: m.barFollow ? "One set of islands, on the screen you're using." : "Every screen shows its islands.",
            set: v => ft.deck.pend("follow", () => m.setBarFollow(v)) })
        out.push({ id: "new", kind: "switch", name: "A bar on new screens", value: m.barNewScreens, line: m.barNewScreens ? "A screen you plug in gets a taskbar like the main one's." : "A screen you plug in gets no taskbar.",
            set: v => ft.deck.pend("new", () => m.setBarNewScreens(v)) })
        if (m.gpuCount > 1) out.push({ id: "gpus", kind: "pick", name: "GPU rings", value: m.gpuRingsValue, of: m.gpuRings.map(g => [g.mode, g.name]), line: (m.gpuRings.find(g => g.mode === m.gpuRingsValue) || {}).desc || "",
            set: v => ft.deck.pend("gpus", () => m.setGpuRings(v)) })
        return out
    }
    function stripTiles() {
        const m = ft.model, s = m.strip, off = !s.showStrip ? " Once the strip shows." : ""
        const set = (key, word) => v => ft.deck.pend("strip " + word, () => m.setStrip({ [key]: v }, [word + "=" + (v === true ? "on" : v === false ? "off" : v)]))
        const orders = [["alpha", "Name"], ["screen", "Screen"], ["recent", "Last used"]]
        return [
            { id: "height", kind: "slider", name: "Thickness", value: Number(s.stripHeight), own: 8, min: 3, max: 16, step: 1, say: v => Math.round(v) + " px", line: "How thick the strip is at rest." + off, set: set("stripHeight", "height") },
            { id: "names", kind: "switch", name: "App names", value: s.showNames, line: s.showNames ? "Each app's name beside its icon, in the open strip." : "The open strip shows icons alone.", set: set("showNames", "names") },
            { id: "pictures", kind: "switch", name: "Window pictures", value: s.thumbnails, line: s.thumbnails ? "Live pictures of an app's windows, under the one you point at." : "No pictures of the windows.", set: set("thumbnails", "pictures") },
            { id: "music", kind: "switch", name: "Music", value: s.showMedia, line: s.showMedia ? "What's playing and its buttons, at the right of the open strip." : "The strip shows only apps.", set: set("showMedia", "music") },
            { id: "order", kind: "pick", name: "Order", value: s.order, of: orders, line: ({ alpha: "By name, so the apps stay where they are.", screen: "By screen, from left to right.", recent: "The one you used last comes first." })[s.order] || "",
              set: v => ft.deck.pend("strip order", () => m.setStrip({ order: v }, ["order=" + ({ alpha: "name" }[v] || v)])) },
            { id: "hold", kind: "slider", name: "Wait over a full screen", value: Number(s.dwellDelay), own: 700, min: 100, max: 3000, step: 100, say: v => (v / 1000).toFixed(1) + " s",
              line: "How long the pointer rests at the top edge before the strip opens over a game or a film.", set: set("dwellDelay", "hold") },
        ]
    }
    readonly property var tilesNow: page === "bar" ? barTiles() : page === "bars" ? barsTiles() : page === "strip" ? stripTiles() : materialTiles()
    // what can be done with it: buttons along the top
    readonly property var pressesNow: {
        const out = []
        if (ft.materials) {
            const changed = Prefs.isModified(ft.area, ft.pal)
            if (ft.mix) out.push({ id: "unmix", icon: "delete", name: ft.sure === "unmix" ? "Press again" : "Delete this mix", line: "“" + ft.mix.name + "” goes from your mixes. What wears it stays as it is.", run: () => { if (ft.certain("unmix")) ft.model.removeMix(ft.mix.id) } })
            else if (changed && !ft.keys) out.push({ id: "mix", icon: "bookmark_add", name: "Keep as a mix", line: ft.matName + " with these choices, under a name: one of the answers under Material.", run: () => ft.keepMix() })
            if (changed) out.push({ id: "reset", icon: "restart_alt", name: "Reset", line: (ft.keys ? "The keys as they come" : ft.matName + " as it comes") + ", on " + ft.whichScreens + ".", run: () => ft.reset() })
            if (!ft.keys && ft.elsewhere) out.push({ id: "spread", icon: "select_all", name: ft.matName + (ft.deck.all ? " everywhere" : " on all of this screen"),
                line: "The taskbar, the launcher, the panels, windows and the keyboard" + (ft.deck.all ? ", on every screen." : "."), run: () => ft.spread() })
        } else if (ft.page === "bar") out.push({ id: "arrange", icon: "dashboard_customize", name: "Arrange it", line: "What's on it, and where it is: the taskbar editor.", run: () => ft.deck.arrange() })
        return out
    }
    readonly property bool elsewhere: ["taskbar", "launcher", "sheets", "windows", "keyboard"].some(p => Prefs.material(pal, p) !== mat)

    // ---- what they do ----
    // a choice of `area`, worn at once: what's chosen there now with it
    function set(area, key, v) {
        const now = Prefs.adds(area, ft.pal), next = {}
        for (const k in now) if (k !== key && now[k] !== null && now[k] !== "" && now[k] !== true) next[k] = now[k]
        if (v !== "auto" && !(key === "readable" && v)) next[key] = v
        ft.deck.tryOn({ adds: { [area]: next } })
        ft.deck.pend("place " + area + " " + key, () => ft.model.setPlace(area, key, v))
    }
    function setParam(id, v) {
        const m = ft.mat, was = (Prefs.trying && Prefs.trying.params || {})[m] || {}
        ft.deck.tryOn({ params: { [m]: Object.assign({}, was, { [id]: v }) } })
        ft.deck.pend("param " + m + " " + id, () => ft.model.setMaterialParam(m, id, v))
    }
    function reset() { ft.deck.tryOn({ adds: { [ft.area]: {} } }); ft.deck.pend("place " + ft.area + " reset", () => ft.model.resetPlace(ft.area)); ft.deck.flush() }
    function spread() {
        const on = {}, m = ft.mat
        for (const p of ["taskbar", "launcher", "sheets", "windows", "keyboard"]) on[p] = m
        ft.deck.tryOn({ materials: on })
        ft.deck.pend("material all", () => ft.model.wear(m, Object.keys(on)))
        ft.deck.flush()
    }
    function keepMix() {
        const m = ft.mat, area = ft.area
        ft.deck.flush()
        ft.deck.namer.openAt(ft.seat("mix") || ft, ft.model.suggestMix(m), { title: "Keep as a mix", note: ft.matName + " with these choices.", save: name => ft.model.saveMix(name, area) })
    }
    function pickColour() {
        const mine = ft.adds.tint[0] === "#"
        ft.deck.flush()
        ft.deck.painter.openFor({ role: ft.area, name: "", current: mine, was: ft.adds.tint, editTitle: "A colour of your own", hex: C.hex(mine ? ft.adds.tint : ft.adds.tint ? Prefs.tintColor(ft.adds.tint, ft.pal) : ft.pal.primary) }, ft.seat("tint") || ft)
    }
    // (two presses for what can't be seen before)
    property string sure: ""
    function certain(id) { if (ft.sure === id) { ft.sure = ""; return true } ft.sure = id; unsure.restart(); return false }
    Timer { id: unsure; interval: 4000; onTriggered: ft.sure = "" }

    // ---- the way through them ----
    readonly property int across: 5
    // (the same ones keep their tiles while their values change)
    property var ids: []
    readonly property var idsNow: tilesNow.map(t => t.id)
    onIdsNowChanged: takeIds()
    Component.onCompleted: { takeIds(); if (!stop) stop = ids[0] || "" }
    function takeIds() { if (JSON.stringify(ids) !== JSON.stringify(idsNow)) ids = idsNow }
    readonly property var rows: {
        const out = [pages.map(p => "page:" + p[0]).concat(pressesNow.map(p => p.id))].filter(r => r.length)
        for (let i = 0; i < idsNow.length; i += across) out.push(idsNow.slice(i, i + across))
        return out
    }
    property string stop: ""
    property string held: ""
    property bool aimed: false              // the held colour is at "Pick one": Enter opens the picker
    onHeldChanged: aimed = false
    property string over: ""                // the one under the pointer
    readonly property string at: deck.input === "pointer" ? over : stop
    onRowsChanged: if (!rows.some(r => r.indexOf(stop) >= 0)) { held = ""; stop = page !== "" && pages.length && stop.startsWith("page:") ? "page:" + page : idsNow[0] || (rows[0] || [])[0] || "" }
    property var seats: ({})                // id -> its item
    function seat(id) { return ft.seats[id] || null }
    function tile(id) { return ft.tilesNow.find(t => t.id === id) || null }
    readonly property string line: {
        const t = tile(at) || pressesNow.find(p => p.id === at)
        if (t) return t.line
        return ({ taskbar: "The taskbar with nothing over it.", taskbar_docked: "The taskbar with a window up against it.", keyboard: "The keyboard's own plate.", keys: "The keys, over the keyboard.",
                  bar: "The taskbar of " + whichScreens + ".", bars: "What goes for every screen's taskbar.", strip: "The strip at the top of every screen." })[at.startsWith("page:") ? at.slice(5) : page] || ""
    }
    function walk(dir) {
        const all = ft.rows.reduce((a, r) => a.concat(r), []), i = all.indexOf(ft.stop) + dir
        if (i >= 0 && i < all.length) ft.stop = all[i]
    }
    // to the row above or below, the nearest one there; false when there's none
    function rowStep(dir) {
        const r = ft.rows.findIndex(x => x.indexOf(ft.stop) >= 0), to = ft.rows[r + dir], me = ft.seat(ft.stop)
        if (!to) return false
        const from = s => s ? s.mapToItem(ft, 0, 0).x : 0, x = from(me)
        ft.held = ""
        ft.stop = to.reduce((best, id) => !best || Math.abs(from(ft.seat(id)) - x) < Math.abs(from(ft.seat(best)) - x) ? id : best, "")
        return true
    }
    // what a tile is at, in words
    function valueOf(t) {
        if (t.kind === "switch") return t.value ? "On" : "Off"
        if (t.kind === "slider") return t.say(t.value)
        const o = t.of.find(x => x[0] === t.value) || (t.kind === "colour" ? t.of[t.of.length - 1] : null)
        return o ? String(o[1]) : ""
    }
    // for a screen reader: the tile the keys are on, what it does, what it's at
    readonly property var heard: {
        const t = ft.tile(ft.stop), p = t ? null : ft.pressesNow.find(x => x.id === ft.stop)
        if (t) return [t.name + (t.kind === "switch" ? ", switch" : t.kind === "slider" ? ", slider" : ""), ft.line, ft.aimed ? "Pick a colour of your own" : ft.valueOf(t), ft.held === ft.stop ? "Held: left and right change it" : ""]
        if (p) return [p.name + ", button", p.line, "", ""]
        const g = ft.pages.find(x => "page:" + x[0] === ft.stop)
        return [g ? g[1] + ", page" : "", ft.line, g && ft.page === g[0] ? "Shown" : "", ""]
    }
    function nudge(t, dir) {
        if (t.kind === "slider") t.set(Math.max(t.min, Math.min(t.max, Math.round((t.value + dir * t.step) / t.step) * t.step)))
        else {
            const last = t.of.length - 1, i = ft.aimed ? last : t.of.findIndex(o => o[0] === t.value || (o[0] === "pick" && t.value[0] === "#")), to = Math.min(last, i + dir)
            ft.aimed = t.of[last][0] === "pick" && to === last
            if (to >= 0 && to !== i && !ft.aimed) t.set(t.of[to][0])
        }
    }
    function press(id) {
        const t = ft.tile(id)
        if (id.startsWith("page:")) { ft.chosen = id.slice(5); return }
        if (!t) { const p = ft.pressesNow.find(x => x.id === id); if (p) p.run(); return }
        if (t.kind === "switch") t.set(!t.value)
        else if (ft.held === id) {
            ft.held = ""
        } else ft.held = id
    }
    function key(k) {
        const t = ft.tile(ft.stop)
        if (ft.held) {
            if (k === Qt.Key_Tab || k === Qt.Key_Backtab) { ft.held = ""; return false }
            if (k === Qt.Key_Left || k === Qt.Key_Right) { if (t) ft.nudge(t, k === Qt.Key_Right ? 1 : -1) }
            else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space || k === Qt.Key_Escape) {
                const pick = ft.aimed && k !== Qt.Key_Escape
                ft.held = ""
                if (pick) t.set("pick")
            }
            return true
        }
        if (k === Qt.Key_Left || k === Qt.Key_Right) ft.walk(k === Qt.Key_Right ? 1 : -1)
        else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) ft.press(ft.stop)
        return true
    }
    // [what to press, what it does]: for the deck's foot
    function hints(pad) {
        const t = ft.tile(ft.stop), go = pad ? "↔" : "← →", yes = pad ? "A" : "Enter"
        if (ft.held) return [[go, "change"], ft.aimed ? [yes, "pick a colour"] : [yes, "let go"]]
        return [[go, "choose"], [yes, !t ? (ft.stop.startsWith("page:") ? "show" : "press") : t.kind === "switch" ? (t.value ? "turn off" : "turn on") : "change"]]
    }

    // ---- drawn ----
    component Seat: Rectangle {
        id: seat
        Accessible.onPressAction: { ft.stop = seat.me; ft.press(seat.me) }
        property string me: ""
        readonly property bool lit: ft.deck.input !== "pointer" && ft.stop === me
        readonly property alias hovered: seatHover.hovered
        color: lit || hovered ? ft.deck.glass2 : ft.deck.glass1
        border.width: lit ? Math.max(2, ft.d(ft.held === me ? 3 : 2)) : 0
        border.color: ft.deck.lens
        Behavior on color { ColorAnimation { duration: Tokens.ms(160) } }
        onMeChanged: ft.seats[me] = seat
        Component.onCompleted: ft.seats[me] = seat
        Component.onDestruction: if (ft.seats[me] === seat) delete ft.seats[me]
        HoverHandler { id: seatHover; onHoveredChanged: if (hovered) ft.over = seat.me; else if (ft.over === seat.me) ft.over = "" }
    }
    component Top: Seat {
        id: button
        property string icon: ""
        property string text: ""
        property bool on: false
        Accessible.role: me.startsWith("page:") ? Accessible.PageTab : Accessible.Button
        Accessible.name: text
        Accessible.selected: on
        height: ft.d(38)
        width: topRow.width + ft.d(30)
        radius: height / 2
        color: on ? C.alpha(ft.deck.ink, 0.2) : lit || hovered ? ft.deck.glass2 : ft.deck.glass1
        Row {
            id: topRow
            anchors.centerIn: parent
            spacing: ft.d(8)
            Text { visible: !!button.icon; anchors.verticalCenter: parent.verticalCenter; text: button.icon; font.family: Tokens.font.icons; font.pixelSize: ft.d(18); color: ft.deck.ink }
            Text { anchors.verticalCenter: parent.verticalCenter; text: button.text; font.family: ft.deck.sans; font.pixelSize: ft.d(15); font.weight: Font.DemiBold; color: ft.deck.ink }
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: { ft.stop = button.me; ft.press(button.me) } }
    }
    Row {
        spacing: ft.d(8)
        Repeater {
            model: ft.pages
            Top { required property var modelData; me: "page:" + modelData[0]; text: modelData[1]; on: ft.page === modelData[0] }
        }
    }
    Row {
        anchors.right: parent.right
        spacing: ft.d(8)
        Repeater {
            model: ft.pressesNow.length
            Top { required property int index; readonly property var p: ft.pressesNow[index] || ({}); me: p.id || ""; icon: p.icon || ""; text: p.name || "" }
        }
    }
    Grid {
        id: grid
        readonly property bool headed: ft.rows.length > 0 && (ft.pages.length > 0 || ft.pressesNow.length > 0)
        readonly property real cell: (ft.width - (ft.across - 1) * columnSpacing) / ft.across
        y: ft.d(headed || ft.materials ? 52 : 8)
        columns: ft.across
        columnSpacing: ft.d(12); rowSpacing: ft.d(12)
        Repeater {
            model: ft.ids
            Seat {
                id: cell
                required property string modelData
                readonly property var t: ft.tile(modelData) || ({ kind: "", name: "", value: 0, of: [], min: 0, max: 1, step: 1, own: 0 })
                me: modelData
                Accessible.role: t.kind === "switch" ? Accessible.CheckBox : t.kind === "slider" ? Accessible.Slider : Accessible.ComboBox
                Accessible.name: t.name
                Accessible.description: (t.kind === "switch" ? "" : ft.valueOf(t) + ". ") + (t.line || "")
                Accessible.checkable: t.kind === "switch"
                Accessible.checked: t.kind === "switch" && !!t.value
                Accessible.onIncreaseAction: ft.nudge(t, 1)
                Accessible.onDecreaseAction: ft.nudge(t, -1)
                width: grid.cell; height: ft.d(78)
                radius: ft.d(15)
                Text {
                    x: ft.d(15); y: cell.t.kind === "switch" ? (parent.height - height) / 2 : ft.d(13)
                    width: parent.width - x - (cell.t.kind === "switch" ? ft.d(72) : value.implicitWidth + ft.d(24))
                    text: cell.t.name
                    wrapMode: cell.t.kind === "switch" ? Text.WordWrap : Text.NoWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    font.family: ft.deck.sans; font.pixelSize: ft.d(15); font.weight: Font.DemiBold
                    color: ft.deck.ink
                }
                Text {
                    id: value
                    anchors { right: parent.right; rightMargin: ft.d(15) }
                    y: ft.d(13)
                    visible: cell.t.kind !== "switch"
                    text: cell.t.kind === "slider" || cell.t.kind === "colour" ? ft.valueOf(cell.t) : ""
                    font.family: ft.deck.sans; font.pixelSize: ft.d(14.5); font.features: ({ "tnum": 1 })
                    color: ft.deck.ink2
                }
                Rectangle {         // a switch
                    visible: cell.t.kind === "switch"
                    anchors { right: parent.right; rightMargin: ft.d(15); verticalCenter: parent.verticalCenter }
                    width: ft.d(44); height: ft.d(25); radius: height / 2
                    color: cell.t.value ? ft.deck.lens : C.alpha(ft.deck.ink, 0.2)
                    Behavior on color { ColorAnimation { duration: Tokens.ms(180) } }
                    Rectangle {
                        width: ft.d(19); height: width; radius: width / 2; y: ft.d(3)
                        x: cell.t.value ? parent.width - width - ft.d(3) : ft.d(3)
                        color: cell.t.value ? ft.pal.surfaceLowest : ft.deck.ink
                        Behavior on x { NumberAnimation { duration: Tokens.ms(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn } }
                    }
                }
                TapHandler { enabled: cell.t.kind === "switch"; onTapped: { ft.stop = cell.me; ft.press(cell.me) } }
                Item {              // a slider: where it is, and a mark where it rests by itself
                    id: track
                    visible: cell.t.kind === "slider"
                    x: ft.d(15); y: ft.d(42)
                    width: parent.width - 2 * x; height: ft.d(26)
                    readonly property real at: (cell.t.value - cell.t.min) / Math.max(0.0001, cell.t.max - cell.t.min)
                    readonly property real rest: (cell.t.own - cell.t.min) / Math.max(0.0001, cell.t.max - cell.t.min)
                    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: ft.d(5); radius: height / 2; color: C.alpha(ft.deck.ink, 0.18) }
                    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: Math.max(height, parent.width * track.at); height: ft.d(5); radius: height / 2; color: ft.deck.lens }
                    Rectangle { visible: Math.abs(track.at - track.rest) > 0.03; anchors.verticalCenter: parent.verticalCenter; x: (parent.width - width) * track.rest; width: ft.d(3); height: ft.d(11); radius: width / 2; color: C.alpha(ft.deck.ink, 0.5) }
                    Rectangle { anchors.verticalCenter: parent.verticalCenter; x: (parent.width - width) * track.at; width: ft.d(17); height: width; radius: width / 2; color: ft.deck.lens }
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -ft.d(6)
                        cursorShape: Qt.PointingHandCursor
                        preventStealing: true
                        function take(x) {
                            const t = cell.t, v = t.min + Math.max(0, Math.min(1, (x - ft.d(6)) / track.width)) * (t.max - t.min), to = Math.round(v / t.step) * t.step
                            if (Math.abs(to - t.value) > t.step / 4) t.set(Math.round(to * 1000) / 1000)
                        }
                        onPressed: m => { ft.stop = cell.me; take(m.x) }
                        onPositionChanged: m => { if (pressed) take(m.x) }
                        onReleased: ft.deck.flush()
                    }
                }
                Row {               // a colour: the dots
                    visible: cell.t.kind === "colour"
                    x: ft.d(15); y: ft.d(43)
                    spacing: ft.d(11)
                    Repeater {
                        model: cell.t.kind === "colour" ? cell.t.of.length : 0
                        Rectangle {
                            id: dot
                            required property int index
                            readonly property var o: cell.t.of[index] || ["", ""]
                            readonly property bool own: o[0] === "pick" && String(cell.t.value)[0] === "#"
                            readonly property bool on: ft.aimed && ft.held === cell.me ? o[0] === "pick" : cell.t.value === o[0] || own
                            width: ft.d(24); height: width; radius: width / 2
                            color: o[0] === "" ? "transparent" : o[0] === "pick" ? (own ? cell.t.value : "transparent") : Prefs.tintColor(o[0], ft.pal)
                            border.width: on ? Math.max(2, ft.d(2.5)) : 1
                            border.color: on ? ft.deck.lens : C.alpha(ft.deck.ink, 0.4)
                            Text { anchors.centerIn: parent; visible: dot.o[0] === "" || (dot.o[0] === "pick" && !dot.own); text: dot.o[0] === "" ? "block" : "colorize"; font.family: Tokens.font.icons; font.pixelSize: ft.d(15); color: ft.deck.ink }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: { ft.stop = cell.me; cell.t.set(dot.o[0]) } }
                        }
                    }
                }
                Row {               // one of a few: all of them when they fit, else the one in use between two arrows
                    id: few
                    visible: cell.t.kind === "pick"
                    readonly property var of: cell.t.kind === "pick" ? cell.t.of : []
                    readonly property int now: of.findIndex(o => o[0] === cell.t.value)
                    readonly property bool short: of.length <= 3 && of.reduce((n, o) => n + String(o[1]).length, 0) <= 22
                    x: ft.d(15); y: ft.d(44)
                    spacing: ft.d(14)
                    Repeater {
                        model: few.short ? few.of.length : 0
                        Text {
                            required property int index
                            readonly property bool on: few.now === index
                            text: (few.of[index] || ["", ""])[1]
                            font.family: ft.deck.sans; font.pixelSize: ft.d(14.5); font.weight: on ? Font.Bold : Font.Medium
                            color: on ? ft.deck.lens : ft.deck.ink2
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: { ft.stop = cell.me; cell.t.set(few.of[index][0]) } }
                        }
                    }
                    Repeater {
                        model: few.short || !few.visible ? [] : ["chevron_left", "", "chevron_right"]
                        Text {
                            required property string modelData
                            required property int index
                            readonly property int to: few.now + index - 1
                            readonly property bool can: index === 1 || (to >= 0 && to < few.of.length)
                            text: modelData || (few.of[few.now] || ["", ""])[1]
                            opacity: can ? 1 : 0.3
                            font.family: modelData ? Tokens.font.icons : ft.deck.sans; font.pixelSize: ft.d(modelData ? 19 : 14.5); font.weight: modelData ? Font.Normal : Font.DemiBold
                            color: modelData ? ft.deck.ink : ft.deck.lens
                            HoverHandler { enabled: !!parent.modelData && parent.can; cursorShape: Qt.PointingHandCursor }
                            TapHandler { enabled: !!parent.modelData && parent.can; onTapped: { ft.stop = cell.me; cell.t.set(few.of[parent.to][0]) } }
                        }
                    }
                }
            }
        }
    }
}
