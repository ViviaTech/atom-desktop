pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import org.kde.kirigami as Kirigami
import Rice
import Atom
import AtomBar
import "../model.js" as L
import "edit.js" as E

// The deck (the taskbar editor's right shelf), in tabs (LB / RB, Tab): Style (the bar styles, focusing one shows it
// on the bar; the screen's taskbar material), Bar (Plasma's window settings, written through the bar's PanelBridge:
// only those the style honours, the rest "the style decides"; KDE's own dialog; this bar on every screen; back to how it was; delete) and the
// selection (a widget: its settings, its alternatives, an island of its own, remove; an island: its role, its zone,
// its widgets, remove). Rows are data (`rows`); keys walk them, Left / Right walk a row's chips.
Item {
    id: deck
    required property var host                  // the EditorWindow
    readonly property var w: deck.host
    readonly property var bar: deck.w.bar
    readonly property var bridge: deck.bar ? deck.bar.bridge : null

    x: deck.w.box.x + deck.w.box.width - deck.w.sideM - deck.w.shelfW + (1 - deck.shown) * deck.w.d(28)
    y: deck.w.box.y
    width: deck.w.shelfW
    height: deck.w.shelfH
    readonly property real shown: deck.w.enter(220, 560)
    opacity: deck.shown

    readonly property var tabs: deck.w.selected ? ["style", "bar", "selected"] : ["style", "bar"]
    onTabsChanged: if (deck.tabs.indexOf(deck.w.tab) < 0) deck.w.tab = "style"
    readonly property string selName: !deck.w.selected ? "" : deck.w.selected.kind === "island" ? deck.w.islandName(deck.w.selected.id)
                                                                                               : deck.w.nameOf(Number(deck.w.selected.id))

    // ---- the style and what it honours ----
    readonly property var styles: Editor.catalog.styles || []
    readonly property var style: deck.styles.find(s => deck.bar && s.id === deck.bar.styleId) ?? null
    function honours(what) {
        // (no catalog yet, or a style without the list: everything)
        return !deck.style || !deck.style.honours || deck.style.honours.indexOf(what) >= 0
    }
    readonly property string material: deck.w.pal ? Prefs.material(deck.w.pal, "taskbar") : ""

    // ---- the rows ----
    property string armed: ""                   // an action waiting for its second press (delete the bar, copy it)
    Timer { id: disarm; interval: 3000; onTriggered: deck.armed = "" }
    readonly property var rows: {
        void Editor.rev
        const t = deck.w.tab, out = []
        const b = deck.bar
        if (!b)
            return out
        if (t === "style") {
            const own = String(b.applet.configuration.Style || "islands")     // (not the one being tried on)
            for (const s of deck.styles)
                out.push({ type: "style", key: s.id, label: s.name, sub: s.description, current: s.id === own, preview: s.preview || {} })
            if (!deck.styles.length)
                out.push({ type: "info", label: "Looking for styles…", value: "" })
            const opts = (deck.style && deck.style.options) || []
            if (opts.length)
                out.push({ type: "header", label: deck.style.name })
            for (const o of opts) {
                const now = (b.styleOptions || {})[o.key] ?? o.default
                if (o.type === "enum" || o.type === "bool")
                    out.push({ type: "chips", key: "option:" + o.key, label: o.label || o.key, honoured: true, value: now,
                               options: o.type === "bool" ? [{ value: true, label: "On" }, { value: false, label: "Off" }]
                                      : (o.values || []).map(v => ({ value: v, label: String(v).charAt(0).toUpperCase() + String(v).slice(1) })) })
                else if (o.type === "number")
                    out.push({ type: "stepper", key: "option:" + o.key, label: o.label || o.key, honoured: true, value: Number(now) || 0,
                               min: o.min ?? 0, max: o.max ?? 100, step: o.step ?? 1, unit: o.unit ?? "" })
            }
            out.push({ type: "header", label: "Material" })
            out.push({ type: "chips", key: "material", label: "", value: deck.material,
                       options: (Editor.catalog.materials || []).map(m => ({ value: m.id, label: m.name })) })
            out.push({ type: "info", label: "This screen's taskbar wears it", value: "" })
            for (const a of [["taskbar", "Keep text readable"], ["taskbar_docked", "…when it's docked"]])
                out.push({ type: "chips", key: "readable:" + a[0], label: a[1], honoured: true,
                           value: Prefs.adds(a[0], deck.w.pal).readable ? "on" : "off",
                           options: [{ value: "on", label: "On" }, { value: "off", label: "Off" }] })
            if (Prefs.isModified("taskbar", deck.w.pal) || Prefs.isModified("taskbar_docked", deck.w.pal))
                out.push({ type: "action", key: "resetBarLayers", label: "The material as it comes", icon: "edit-undo" })
        } else if (t === "bar") {
            const st = deck.bridge ? deck.bridge.state : {}
            const ways = (Editor.catalog.layouts || []).filter(a => !a.style || a.style === b.styleId)
            if (ways.length) {
                out.push({ type: "chips", key: "arrange", label: "Widgets", honoured: true, value: E.arrangementOf(b.model, ways, Editor.pluginOf),
                           options: ways.map(a => ({ value: a.id, label: a.name })) })
                const suits = deck.style && deck.style.layout ? ways.find(a => a.id === deck.style.layout) : null
                if (suits)
                    out.push({ type: "info", label: deck.style.name + " goes well with " + suits.name, value: "" })
            }
            const chips = (key, label, what, options, value) =>
                out.push({ type: "chips", key: key, label: label, honoured: deck.honours(what), options: options, value: value })
            chips("location", "Position", "position", [{ value: "bottom", label: "Bottom" }, { value: "top", label: "Top" },
                                                       { value: "left", label: "Left" }, { value: "right", label: "Right" }], st.location)
            chips("lengthMode", "Length", "length", [{ value: "fill", label: "Fill" }, { value: "fit", label: "Fit" },
                                                     { value: "custom", label: "Custom" }], st.lengthMode)
            if (st.lengthMode !== "fill")
                chips("alignment", "Alignment", "alignment", [{ value: "left", label: b.horizontal ? "Start" : "Top" },
                                                              { value: "center", label: "Centre" },
                                                              { value: "right", label: b.horizontal ? "End" : "Bottom" }], st.alignment)
            if (st.lengthMode === "custom")
                out.push({ type: "stepper", key: "length", label: "How long", honoured: deck.honours("length"), value: st.length || 0,
                           min: 160, max: Math.round(b.horizontal ? deck.w.width : deck.w.height), step: 40 })
            out.push({ type: "stepper", key: "thickness", label: "Size", honoured: deck.honours("size"), value: st.thickness || 0,
                       min: 24, max: 160, step: 2 })
            chips("hiding", "Visibility", "visibility", [{ value: "none", label: "Always" }, { value: "autohide", label: "Auto hide" },
                                                         { value: "dodgewindows", label: "Dodge" },
                                                         { value: "windowsgobelow", label: "Below windows" }], st.hiding)
            chips("opacity", "Docks", "opacity", [{ value: "adaptive", label: "Under a window" }, { value: "opaque", label: "Always" },
                                                  { value: "translucent", label: "Never" }], st.opacity)
            chips("floating", "Floating", "floating", [{ value: "off", label: "Off" }, { value: "applets", label: "Islands" },
                                                       { value: "panel", label: "Whole bar" }],
                  st.floating ? "panel" : st.floatingApplets ? "applets" : "off")
            out.push({ type: "info", label: "Focus shortcut", value: st.focusShortcut || "none" })
            if (Bars.list.length > 1)
                out.push({ type: "action", key: "copy", label: deck.armed === "copy" ? "Press again: the others become like this one" : "Copy to every screen",
                           icon: "edit-copy" })
            out.push({ type: "action", key: "classic", label: "Classic panel settings", icon: "configure" })
            out.push({ type: "action", key: "revert", label: "Back to how it was", icon: "edit-undo", off: !Editor.canUndo })
            out.push({ type: "action", key: "delete", label: deck.armed === "delete" ? "Press again to delete this bar" : "Delete this bar",
                       icon: "edit-delete", danger: true })
        } else if (t === "selected" && deck.w.selected) {
            const sel = deck.w.selected
            if (sel.kind === "item") {
                const a = Number(sel.id), ap = deck.w.appletOf(a)
                out.push({ type: "title", label: deck.w.nameOf(a), sub: ap ? String(ap.pluginName) : "", icon: ap ? String(ap.icon || "") : "" })
                if (ap && ap.hasConfigurationInterface)
                    out.push({ type: "action", key: "configure", label: "Settings…", icon: "configure" })
                if (deck.w.bar.slots[a] && deck.w.bar.slots[a].alternatives())
                    out.push({ type: "action", key: "alternatives", label: "Alternatives…", icon: "view-list-icons" })
                const isl = deck.w.island(deck.w.islandOf(a))
                if (isl && isl.items.length > 1)
                    out.push({ type: "action", key: "split", label: "An island of its own", icon: "split" })
                if (isl)
                    out.push({ type: "action", key: "island", label: "Its island: " + deck.w.islandName(isl.id), icon: "go-up" })
                out.push({ type: "action", key: "remove", label: "Remove", icon: "edit-delete", danger: true })
            } else {
                const isl = deck.w.island(sel.id), at = isl ? E.islandPlace(b.model, isl.id) : null
                if (isl) {
                    out.push({ type: "title", label: deck.w.islandName(isl.id),
                               sub: isl.items.length + (isl.items.length === 1 ? " widget" : " widgets"), icon: "" })
                    for (const f of (deck.style && deck.style.island) || []) {
                        if (f.type !== "enum")
                            continue
                        out.push({ type: "chips", key: "prop:" + f.key, label: f.label || f.key, honoured: true,
                                   options: f.values.map(v => ({ value: v, label: v === "" ? "Plain" : v.charAt(0).toUpperCase() + v.slice(1) })),
                                   value: String((isl.props || {})[f.key] ?? f.default ?? "") })
                    }
                    out.push({ type: "chips", key: "zone", label: "Zone", honoured: true,
                               options: [{ value: "start", label: "Start" }, { value: "center", label: "Centre" }, { value: "end", label: "End" }],
                               value: at ? at.zone : "" })
                    out.push({ type: "header", label: "Its widgets" })
                    for (const a of isl.items)
                        out.push({ type: "item", key: String(a), label: deck.w.nameOf(a), icon: deck.w.appletOf(a) ? String(deck.w.appletOf(a).icon || "") : "" })
                    out.push({ type: "action", key: "removeIsland", label: "Remove the island", icon: "edit-delete", danger: true })
                }
            }
        }
        return out
    }
    readonly property int rowCount: deck.rows.length
    function focusable(r) {
        return !!r && (r.type === "style" || r.type === "action" || r.type === "item"
                       || ((r.type === "chips" || r.type === "stepper") && r.honoured !== false)) && !r.off
    }
    // the focused row, kept on a focusable one
    function fixRow() {
        const rs = deck.rows
        if (!rs.length) return
        let i = Math.max(0, Math.min(rs.length - 1, deck.w.deckRow))
        if (!deck.focusable(rs[i])) {
            const next = rs.findIndex((r, k) => k > i && deck.focusable(r))
            const prev = rs.slice(0, i).map(deck.focusable).lastIndexOf(true)
            i = next >= 0 ? next : prev >= 0 ? prev : i
        }
        if (i !== deck.w.deckRow) deck.w.deckRow = i
    }
    onRowsChanged: Qt.callLater(deck.fixRow)
    Connections {
        target: deck.w
        function onZoneChanged() { if (deck.w.zone === "deck") { deck.fixRow(); deck.previewFocus() } else deck.w.preview("") }
        function onDeckRowChanged() { deck.previewFocus() }
        function onTabChanged() { Qt.callLater(deck.fixRow) }
    }
    // a focused style shows on the bar (until another is focused, it's picked, or the deck is left)
    function previewFocus() {
        const r = deck.rows[deck.w.deckRow]
        deck.w.preview(deck.w.zone === "deck" && r && r.type === "style" && !r.current ? r.key : "")
    }
    function chipIndex(r) {
        const i = r.options.findIndex(o => o.value === r.value)
        return i < 0 ? 0 : i
    }

    function key(k) {
        const rs = deck.rows, r = rs[deck.w.deckRow]
        if (k === Qt.Key_Up || k === Qt.Key_Down) {
            const dir = k === Qt.Key_Down ? 1 : -1
            let i = deck.w.deckRow + dir
            while (i >= 0 && i < rs.length && !deck.focusable(rs[i]))
                i += dir
            if (i >= 0 && i < rs.length) {
                deck.w.deckRow = i
                deck.w.deckChip = rs[i].type === "chips" ? deck.chipIndex(rs[i]) : 0
            } else if (k === deck.w.keyToward) {
                deck.w.zone = "bench"
            }
        } else if (k === Qt.Key_Left || k === Qt.Key_Right) {
            const dir = k === Qt.Key_Right ? 1 : -1
            if (r && r.type === "chips" && r.honoured !== false) {
                const n = deck.w.deckChip + dir
                if (n >= 0 && n < r.options.length) { deck.w.deckChip = n; return }
            } else if (r && r.type === "stepper" && r.honoured !== false) {
                deck.step(r, dir)
                return
            }
            if (k === Qt.Key_Left) deck.w.zone = deck.w.atRight ? "bench" : "room"
            else if (deck.w.atRight) deck.w.zone = "bench"
        } else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
            if (r && r.type === "chips") deck.pick(r, r.options[deck.w.deckChip] ? r.options[deck.w.deckChip].value : r.value)
            else if (r) deck.act(r)
        }
    }

    // ---- what the rows do ----
    function step(r, dir) {
        const v = Math.max(r.min, Math.min(r.max, Number(r.value) + dir * r.step))
        if (v === r.value)
            return
        if (r.key.indexOf("option:") === 0)
            Editor.setOption(r.key.slice(7), v)
        else
            Editor.setWindow(r.key === "length" ? { minimumLength: v, maximumLength: v, length: v } : { thickness: v })
    }
    function pick(r, value) {
        const b = deck.bar
        if (!b || r.honoured === false)
            return
        if (r.key === "material") {
            Editor.rice("barmaterial", ["material", "--screen", deck.w.screenName, "--part", "taskbar", value])
        } else if (r.key === "arrange") {
            Editor.arrange(value)
        } else if (r.key.indexOf("option:") === 0) {
            Editor.setOption(r.key.slice(7), value)
        } else if (r.key.indexOf("readable:") === 0) {
            Editor.rice("barlayer", ["material", "modifier", "--screen", deck.w.screenName, r.key.slice(9), "readable", value])
        } else if (r.key === "floating") {
            Editor.setWindow(value === "panel" ? { floating: true } : { floating: false, floatingApplets: value === "applets" })
        } else if (r.key === "zone") {
            const sel = deck.w.selected
            const at = E.islandPlace(b.model, sel.id)
            if (at && at.zone !== value)
                Editor.setLayout(E.putIsland(b.model, sel.id, { zone: value, index: b.model.zones[value].length }))
        } else if (r.key.indexOf("prop:") === 0) {
            const p = {}
            p[r.key.slice(5)] = value
            Editor.setLayout(L.setIslandProps(b.model, deck.w.selected.id, p))
        } else if (deck.bridge) {
            const v = {}
            v[r.key] = value
            Editor.setWindow(v)
        }
    }
    function act(r) {
        const b = deck.bar
        if (!b)
            return
        if (r.type === "style") {
            Editor.setStyle(r.key)
            deck.w.preview("")
            return
        }
        if (r.type === "item") {
            deck.w.select("item", Number(r.key))
            return
        }
        const sel = deck.w.selected
        switch (r.key) {
        case "classic":
            Editor.done()
            Qt.callLater(() => { const a = b.applet.internalAction("configure"); if (a) a.trigger() })
            break
        case "copy":                            // (rice.py bar copy: the other bars' own widgets go to their stash)
            if (deck.armed !== "copy") { deck.armed = "copy"; disarm.restart(); break }
            deck.armed = ""
            Editor.rice("barcopy", ["bar", "copy", "--bar", b.applet.id])
            break
        case "revert":
            Editor.revert()
            deck.w.settle()
            break
        case "delete":
            if (deck.armed !== "delete") { deck.armed = "delete"; disarm.restart(); break }
            deck.armed = ""
            Editor.done()
            if (Shell.debug) console.warn("ATOM editor run", JSON.stringify(["remove bar", b.applet.id]))
            else Qt.callLater(() => { const a = b.applet.internalAction("remove"); if (a) a.trigger() })
            break
        case "configure":
        case "alternatives": {
            const ap = deck.w.appletOf(Number(sel.id)), what = r.key
            Editor.done()
            if (Shell.debug) console.warn("ATOM editor run", JSON.stringify([what, Number(sel.id)]))
            else if (ap) Qt.callLater(() => { const a = ap.internalAction(what); if (a) a.trigger() })
            break
        }
        case "split":
            Editor.setLayout(E.splitItem(b.model, Number(sel.id)))
            deck.w.settle()
            break
        case "island":
            deck.w.select("island", deck.w.islandOf(Number(sel.id)))
            break
        case "remove": {
            deck.w.zone = "bench"
            deck.w.level = "item"
            deck.w.focusItem = Number(sel.id)
            deck.w.removeFocused()
            break
        }
        case "removeIsland":
            deck.w.zone = "bench"
            deck.w.level = "island"
            deck.w.focusIsland = sel.id
            deck.w.removeFocused()
            break
        case "resetBarLayers":
            for (const a of ["taskbar", "taskbar_docked"])
                if (Prefs.isModified(a, deck.w.pal))
                    Editor.rice("barlayer-" + a, ["material", "modifier", "--screen", deck.w.screenName, a, "reset"])
            break
        }
    }

    // ---- the look ----
    RectangularShadow {
        anchors.fill: panel
        radius: panel.radius
        blur: deck.w.d(48)
        offset: Qt.vector2d(0, deck.w.d(20))
        color: C.alpha("#000000", 0.22)
    }
    Rectangle {
        id: panel
        anchors.fill: parent
        radius: deck.w.d(26)
        color: deck.w.panelColor
        border.width: 1
        border.color: deck.w.rim
    }
    // the tabs
    Row {
        id: tabRow
        x: deck.w.d(18)
        y: deck.w.d(20)
        spacing: deck.w.d(6)
        Repeater {
            model: deck.tabs
            delegate: Rectangle {
                id: tabChip
                required property string modelData
                readonly property bool on: deck.w.tab === tabChip.modelData
                width: tabText.implicitWidth + deck.w.d(26)
                height: deck.w.d(38)
                radius: height / 2
                color: tabChip.on ? deck.w.glass2 : tabArea.containsMouse ? deck.w.glass1 : "transparent"
                Text {
                    id: tabText
                    anchors.centerIn: parent
                    text: tabChip.modelData === "style" ? "Style" : tabChip.modelData === "bar" ? "Bar"
                        : (deck.selName.length > 16 ? deck.selName.slice(0, 15) + "…" : deck.selName)
                    font.family: tabChip.on ? deck.w.wide : deck.w.sans
                    font.pixelSize: tabChip.on ? deck.w.d(19) : deck.w.d(15)
                    font.weight: tabChip.on ? 650 : Font.Medium
                    font.variableAxes: tabChip.on ? ({ "wdth": 112, "wght": 650 }) : ({})
                    color: tabChip.on ? deck.w.ink : deck.w.ink2
                }
                MouseArea {
                    id: tabArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: { deck.w.tab = tabChip.modelData; deck.w.deckRow = 0; deck.w.zone = "deck" }
                }
            }
        }
    }
    Text {
        anchors.right: parent.right
        anchors.rightMargin: deck.w.d(20)
        anchors.verticalCenter: tabRow.verticalCenter
        visible: deck.w.input !== "pointer"
        text: deck.w.input === "pad" ? "LB  RB" : "Tab"
        font.family: deck.w.sans
        font.pixelSize: deck.w.d(12)
        font.weight: Font.DemiBold
        color: C.alpha(deck.w.ink2, 0.8)
    }

    Flickable {
        id: body
        x: deck.w.d(14)
        y: tabRow.y + tabRow.height + deck.w.d(16)
        width: parent.width - 2 * deck.w.d(14)
        height: parent.height - y - deck.w.d(14)
        clip: true
        contentHeight: col.height
        boundsBehavior: Flickable.StopAtBounds
        // keep the focused row in view
        function reveal() {
            const it = rowRep.itemAt(deck.w.deckRow)
            if (!it) return
            if (it.y < body.contentY) body.contentY = it.y
            else if (it.y + it.height > body.contentY + body.height) body.contentY = it.y + it.height - body.height
        }
        Connections {
            target: deck.w
            function onDeckRowChanged() { Qt.callLater(body.reveal) }
        }
        Column {
            id: col
            width: body.width
            spacing: deck.w.d(4)
            Repeater {
                id: rowRep
                model: deck.rows
                delegate: DeckRow { host: deck }
            }
        }
    }
}
