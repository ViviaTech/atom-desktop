pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Atom.Native
import Rice

// A small menu over the page: what can be done with one thing (the right button, the Menu key, "."), or what a setting can be. The arrows and a
// controller go through it, Esc or a press beside it leaves it. host.menu({ items: [{ name, icon, on: it's this one, act: () => ..., line }, null: a
// gap], name: over them, from: the item it's for (it opens under it) or at: a point (neither: in the middle), wide: at least so wide }).
Item {
    id: menu
    required property Ui ui
    property var it: null
    property var last: ({ items: [] })          // (what it says while it goes)
    property int on: -1
    readonly property bool open: menu.it !== null
    signal shut()
    readonly property var items: menu.last.items || []

    function show(what) {
        const box = what.from ? what.from.mapToItem(menu, 0, 0, what.from.width, what.from.height) : what.at ? Qt.rect(what.at.x, what.at.y, 0, 0) : Qt.rect((menu.width - menu.ui.d(300)) / 2, menu.height * 0.4, 0, 0)
        menu.last = what
        plate.wide = Math.max(menu.ui.d(what.line ? 330 : 260), what.wide || 0)
        plate.x = Math.max(menu.ui.d(16), Math.min(menu.width - plate.width - menu.ui.d(16), box.x))
        const under = box.y + box.height + menu.ui.d(6), fits = under + plate.height < menu.height - menu.ui.d(16)
        plate.up = !fits
        plate.stands = fits ? under : Math.max(menu.ui.d(16), Math.min(box.y - plate.height - menu.ui.d(6), menu.height - plate.height - menu.ui.d(16)))
        menu.it = what
        const now = menu.items.findIndex(i => i && i.on)
        menu.on = menu.ui.keyed ? (now >= 0 ? now : menu.items.findIndex(i => i)) : now
        keys.forceActiveFocus()
        if (now > 0) list.positionViewAtIndex(now, ListView.Center); else list.positionViewAtBeginning()
        if (Shell.debug) console.warn("ATOM customize menu", JSON.stringify([what.name || ""].concat(menu.items.map(i => i ? i.name : "-"))))
    }
    function hide() { if (!menu.open) return; menu.it = null; menu.shut() }
    function choose(i) { const f = menu.items[i]; if (!f) return; menu.hide(); f.act() }
    function step(by) {
        let i = menu.on
        do { i += by } while (i >= 0 && i < menu.items.length && !menu.items[i])
        if (i >= 0 && i < menu.items.length) { menu.on = i; list.positionViewAtIndex(i, ListView.Contain) }
    }
    // tests: Bus "menu" {name} chooses one
    Connections { enabled: Shell.debug; target: Bus; function onMessage(topic, data) { if (topic === "menu" && menu.open) menu.choose(menu.items.findIndex(i => i && i.name === data.name)) } }

    visible: plate.opacity > 0
    MouseArea { anchors.fill: parent; enabled: menu.open; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onPressed: menu.hide(); onWheel: event => event.accepted = true }
    Item {
        id: keys
        Keys.onPressed: event => {
            const k = event.key
            event.accepted = true
            if (k === Qt.Key_Down || k === Qt.Key_Tab) menu.step(1)
            else if (k === Qt.Key_Up || k === Qt.Key_Backtab) menu.step(-1)
            else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) menu.choose(menu.on)
            else if (k === Qt.Key_Escape || k === Qt.Key_Back || k === Qt.Key_Menu || k === Qt.Key_Left) menu.hide()
        }
    }
    Rectangle {
        id: plate
        property real wide: 0
        property real stands: 0
        property bool up: false
        readonly property real most: menu.items.reduce((w, i) => Math.max(w, i ? ruler.advanceWidth(i.name) : 0), 0) + menu.ui.d(76)
        FontMetrics { id: ruler; font { family: Tokens.font.ui; pixelSize: menu.ui.d(15); weight: Font.DemiBold } }
        width: Math.min(menu.width * 0.5, Math.max(plate.wide, plate.most))
        height: Math.min(menu.height * 0.6, head.height + (sub.visible ? sub.implicitHeight + menu.ui.d(8) : 0) + list.contentHeight + 2 * menu.ui.d(8))
        y: plate.stands + menu.ui.d(menu.open ? 0 : plate.up ? 6 : -6)
        radius: menu.ui.d(20)
        color: C.mix(menu.ui.pal.surfaceLowest, menu.ui.pal.surfaceHigh, 0.35)
        border { width: 1; color: menu.ui.rim }
        opacity: menu.open ? 1 : 0
        enabled: menu.open
        Behavior on opacity { NumberAnimation { duration: menu.ui.ms(140) } }
        Behavior on y { enabled: plate.opacity > 0; NumberAnimation { duration: menu.ui.ms(220); easing.type: Easing.OutCubic } }
        MouseArea { anchors.fill: parent }
        Label { id: head; visible: text !== ""; x: menu.ui.d(21); y: menu.ui.d(8); height: visible ? menu.ui.d(34) : 0; width: parent.width - 2 * x; ui: menu.ui; dim: true; size: 15; weight: Font.DemiBold; text: menu.last.name || "" }
        Label { id: sub; visible: text !== ""; x: menu.ui.d(21); y: head.y + head.height; width: parent.width - 2 * x; ui: menu.ui; dim: true; size: 13.5; wrapMode: Text.Wrap; lineHeight: 1.2; text: menu.last.line || "" }
        ListView {
            id: list
            anchors { left: parent.left; right: parent.right; top: sub.visible ? sub.bottom : head.bottom; bottom: parent.bottom; margins: menu.ui.d(8); topMargin: sub.visible ? menu.ui.d(6) : head.visible ? 0 : menu.ui.d(8) }
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: menu.items.length
            delegate: Press {
                id: one
                required property int index
                readonly property var i: menu.items[one.index] || null
                ui: menu.ui
                enabled: !!one.i
                focusStop: false
                width: ListView.view.width; height: menu.ui.d(one.i ? 44 : 9)
                radius: menu.ui.d(13)
                label: one.i ? one.i.name : ""
                line: (one.i && one.i.line) || ""
                Accessible.role: Accessible.MenuItem
                onHoveredChanged: if (hovered) menu.on = one.index
                onPressed: menu.choose(one.index)
                Rectangle { visible: !!one.i; anchors.fill: parent; radius: one.radius; color: menu.on === one.index ? menu.ui.g2 : "transparent"; Behavior on color { ColorAnimation { duration: Tokens.fast } } }
                Sym { id: sign; anchors { left: parent.left; leftMargin: menu.ui.d(13); verticalCenter: parent.verticalCenter } width: menu.ui.d(20); ui: menu.ui; size: 20; text: !one.i ? "" : one.i.on ? "check" : one.i.icon || ""; color: menu.ui.dim }
                Label { anchors { left: sign.right; leftMargin: menu.ui.d(13); right: parent.right; rightMargin: menu.ui.d(12); verticalCenter: parent.verticalCenter } ui: menu.ui; size: 15; weight: Font.DemiBold; text: one.i ? one.i.name : "" }
            }
        }
    }
}
