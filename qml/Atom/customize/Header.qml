pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import "stage.js" as Space

// The top of the page: where you are (each step of it goes back there), every place there is as a symbol, and the page's own tools. A
// layer's symbol is drawn on a sheet of it, standing in a row as the layers do.
Item {
    id: head
    required property Ui ui
    property var at: []
    property var crumbs: []                     // [{ name, at }], the first is the page itself
    property var layers: []                     // [{ id, name, icon, line }], far to near
    property var every: []                      // the places that aren't a layer
    property var screens: []                    // [{ name, label, picture, w, h }]
    property string target: ""                  // the screen that's changed, "all"
    property bool canUndo: false
    property bool canRedo: false
    property string undoLine: ""
    property string redoLine: ""
    signal go(var to)
    signal aim(string screen)
    signal find()
    signal peek(bool on)
    signal undo()
    signal redo()
    signal done()

    readonly property string place: head.at[0] || ""
    height: ui.d(46)

    // Where they don't all fit side by side (large words, several screens, a long way in), the places' symbols stand closer first; then the steps
    // before the last are symbols too; and with no room even so, the places are left to the page's first view.
    property alias trail: trail
    property alias nav: nav
    property alias tools: tools
    FontMetrics { id: letters; font: gauge.font }
    Label { id: gauge; ui: head.ui; wide: true; size: 24; weight: 600; visible: false }
    readonly property real signs: head.ui.d(29 * (head.layers.length - 1) + 42 + 24 + 40 * head.every.length)       // how wide the symbols are at ease
    function leaves(brief) {      // what the first `brief` steps, as symbols, leave for them
        return tools.x - head.ui.d(40 + 30) - head.crumbs.reduce((w, c, i) => w + (i ? head.ui.d(36) : 0) + (i < brief ? head.ui.d(26) : letters.advanceWidth(c.name)), 0)
    }
    readonly property int brief: {
        if (!head.place) return 0
        let n = 0
        while (n < head.crumbs.length - 1 && head.leaves(n) < head.signs * 0.8) n++
        return n
    }
    readonly property real snug: Math.min(1, head.leaves(head.brief) / head.signs)
    function signOf(at) { const p = at.length ? head.layers.concat(head.every).find(e => e.id === at[0]) : null; return at.length > 1 ? "more_horiz" : p ? p.icon : "layers" }

    Row {
        id: trail
        anchors.verticalCenter: parent.verticalCenter
        spacing: head.ui.d(8)
        Repeater {
            model: head.crumbs
            Row {
                id: step
                required property var modelData
                required property int index
                readonly property bool last: step.index === head.crumbs.length - 1
                readonly property bool small: step.index < head.brief
                spacing: head.ui.d(8)
                Sym { visible: step.index > 0; anchors.verticalCenter: parent.verticalCenter; ui: head.ui; size: 20; text: "chevron_right"; opacity: 0.5 }
                Press {
                    ui: head.ui
                    label: step.modelData.name
                    line: step.last ? "" : "Back to " + step.modelData.name + "."
                    focusStop: visible && !step.last
                    enabled: !step.last || head.crumbs.length === 1
                    cursor: step.last ? Qt.ArrowCursor : Qt.PointingHandCursor
                    width: step.small ? head.ui.d(26) : title.implicitWidth
                    height: head.ui.d(40)
                    onPressed: if (!step.last) head.go(step.modelData.at)
                    Sym { visible: step.small; anchors.centerIn: parent; ui: head.ui; size: 24; text: step.small ? head.signOf(step.modelData.at) : ""; color: parent.lit ? head.ui.ink : head.ui.dim }
                    Label { id: title; visible: !step.small; anchors.verticalCenter: parent.verticalCenter; ui: head.ui; wide: true; size: 24; weight: 600; text: step.modelData.name; color: step.last || parent.lit ? head.ui.ink : head.ui.dim }
                }
            }
        }
    }

    // ---- every place, as a symbol ----
    Row {
        id: nav
        anchors.verticalCenter: parent.verticalCenter
        x: Math.max(trail.width + head.ui.d(40), Math.min((head.width - width) / 2, tools.x - width - head.ui.d(30)))
        spacing: head.ui.d(24) * head.snug
        opacity: head.place && head.snug >= 0.6 ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Tokens.base } }
        Row {
            anchors.verticalCenter: parent.verticalCenter
            Repeater {
                model: head.layers
                Press {
                    id: tile
                    required property var modelData
                    ui: head.ui
                    on: head.place === modelData.id
                    label: modelData.name
                    line: modelData.line
                    width: head.ui.d(on ? 42 : 29) * head.snug
                    height: head.ui.d(46)
                    radius: head.ui.d(12)
                    Behavior on width { NumberAnimation { duration: Tokens.base; easing.type: Easing.OutCubic } }
                    onPressed: head.go([modelData.id])
                    Rectangle {
                        id: sheet
                        anchors.centerIn: parent
                        width: head.ui.d(32); height: head.ui.d(37); radius: head.ui.d(7)
                        antialiasing: true
                        color: tile.on ? head.ui.pal.primary : C.mix(head.ui.pal.surfaceHigh, head.ui.ink, tile.lit ? 0.3 : 0.1)
                        border { width: Math.max(1, head.ui.d(1.5)); color: C.alpha(head.ui.ink, tile.on ? 0 : tile.lit ? 0.6 : 0.34) }
                        property real turned: tile.on ? 0 : tile.lit ? -20 : -44
                        Behavior on turned { NumberAnimation { duration: Tokens.base; easing.type: Easing.OutCubic } }
                        Behavior on color { ColorAnimation { duration: Tokens.base } }
                        transform: Matrix4x4 { matrix: Qt.matrix4x4(...Space.tilt(sheet.turned, sheet.width, sheet.height)) }
                        Sym { anchors.centerIn: parent; ui: head.ui; size: 20; text: tile.modelData.icon; color: tile.on ? head.ui.pal.primaryInk : head.ui.ink }
                    }
                }
            }
        }
        Row {
            anchors.verticalCenter: parent.verticalCenter
            Repeater {
                model: head.every
                Press {
                    id: sign
                    required property var modelData
                    ui: head.ui
                    on: head.place === modelData.id
                    label: modelData.name
                    line: modelData.line
                    width: head.ui.d(40) * head.snug; height: head.ui.d(40)
                    radius: head.ui.d(13)
                    ringGap: 1
                    onPressed: head.go([modelData.id])
                    Rectangle { anchors { fill: parent; margins: head.ui.d(1) } radius: head.ui.d(13); color: sign.on ? head.ui.pal.primary : sign.lit ? head.ui.g2 : "transparent"; Behavior on color { ColorAnimation { duration: Tokens.fast } } }
                    Sym { anchors.centerIn: parent; ui: head.ui; size: 21; text: sign.modelData.icon; color: sign.on ? head.ui.pal.primaryInk : sign.lit ? head.ui.ink : head.ui.dim }
                }
            }
        }
    }
    // (what the one pointed at is called, under it)
    Label {
        readonly property Item of: { const it = head.ui.keyed ? head.ui.focused : head.ui.over; return it && it.label && nav.visible && !it.on && nav.contains(nav.mapFromItem(it, it.width / 2, it.height / 2)) && head.isIn(it, nav) ? it : null }
        property real middle: 0
        onOfChanged: if (of) { middle = of.mapToItem(head, of.width / 2, 0).x; text = of.label }
        ui: head.ui
        size: 14
        weight: Font.DemiBold
        x: middle - width / 2
        y: head.ui.d(48)
        opacity: of ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Tokens.fast } }
    }
    function isIn(it, around) { for (let p = it; p; p = p.parent) if (p === around) return true; return false }

    // ---- its tools ----
    Row {
        id: tools
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        spacing: head.ui.d(4)
        PushChip { ui: head.ui; quiet: true; icon: "search"; label: "Find"; line: "Find a setting, a widget, a thing to add. Or just type."; onPressed: head.find() }
        PushChip {
            ui: head.ui; quiet: true; icon: "visibility"; label: "Look"; line: "Hold it to see your desktop as it is. Space does the same."
            onHeldChanged: head.peek(held)
        }
        PushChip { ui: head.ui; quiet: true; icon: "undo"; label: "Undo"; line: head.undoLine; enabled: head.canUndo; onPressed: head.undo() }
        PushChip { ui: head.ui; quiet: true; icon: "redo"; label: "Redo"; line: head.redoLine; enabled: head.canRedo; onPressed: head.redo() }
        PushChip { ui: head.ui; quiet: true; icon: "history"; label: "Changes"; line: "Everything you changed, newest first."; on: head.place === "past"; onPressed: head.go(head.place === "past" ? [] : ["past"]) }
        Item { width: head.ui.d(8); height: 1 }
        Repeater {
            model: head.screens.length > 1 ? head.screens : []
            Press {
                id: scr
                required property var modelData
                ui: head.ui
                on: head.target === modelData.name || head.target === "all"
                label: modelData.label
                line: "Change " + modelData.label + "."
                anchors.bottom: parent ? parent.bottom : undefined       // (none as it goes)
                anchors.bottomMargin: head.ui.d(3)
                height: head.ui.d(Math.max(20, Math.min(36, 36 * modelData.h / head.tallest)))
                width: Math.round(height * modelData.w / modelData.h)
                radius: head.ui.d(7)
                opacity: on ? 1 : lit ? 0.85 : 0.5
                Behavior on opacity { NumberAnimation { duration: Tokens.fast } }
                onPressed: head.aim(modelData.name)
                RoundImage { anchors.fill: parent; radius: scr.radius; source: scr.modelData.picture; shadow: false; sourceWidth: 200 }
                Rectangle { anchors { fill: parent; margins: scr.on ? -head.ui.d(2.5) : 0 } radius: scr.radius + (scr.on ? head.ui.d(2.5) : 0); color: "transparent"; border { width: scr.on ? head.ui.d(2.5) : 1; color: scr.on ? head.ui.lens : head.ui.rim } }
            }
        }
        PushChip { visible: head.screens.length > 1; ui: head.ui; quiet: true; text: "All"; line: "Change every screen at once."; on: head.target === "all"; onPressed: head.aim(head.target === "all" ? "" : "all") }
        Item { width: head.ui.d(6); height: 1 }
        PushChip { ui: head.ui; strong: true; text: "Done"; line: "Close this. All you changed is kept."; onPressed: head.done() }
    }
    readonly property real tallest: head.screens.reduce((t, s) => Math.max(t, s.h), 1)
}
