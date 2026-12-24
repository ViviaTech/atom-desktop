import QtQuick
import org.kde.kirigami as Kirigami
import Rice
import "Layout.js" as L

// Atom's search: what the launcher found (SearchList: apps, Atom's places, settings, files, maths, units, the web last) on
// one ring round the core, the best in the slot (up/down turn it, Enter or a click opens). The stage owns the query (typing
// anywhere adds to it).
Item {
    id: page
    required property var stage
    anchors.fill: parent
    readonly property string query: page.stage ? page.stage.launcher.query : ""
    property var results: []
    readonly property var found: page.visible && page.stage ? page.stage.launcher.found : null
    onFoundChanged: if (found) results = found

    AtomView {
        id: atom
        stage: page.stage
        reach: L.LONE.reach
        shells: page.results.length ? [L.lone("Results", page.results)] : []
        tint: page.tint
        onLaunched: it => page.open(it)
        onOptions: (it, dl) => { if (it && it.roles && dl) page.stage.launcher.menu.openFor(dl, it.model, it.row) }
    }
    function open(it) { if (it) page.stage.launcher.openFound(it) }
    ImagePalette { id: colours; source: page.visible && atom.focusItem ? atom.focusItem.icon : "" }
    readonly property color tint: C.appTint(colours, page.stage ? page.stage.look.primary : "#888888")

    readonly property var caption: {
        const it = atom.focusItem, r = atom.ring
        if (!page.query.trim()) return { where: ["Search"], name: "Type to search", desc: "Apps, settings, files, maths and units" }
        if (!it || !r) return { where: ["Search", "“" + page.query + "”"], name: "Nothing yet", desc: "Still looking" }
        return { where: ["Search", "“" + page.query + "”", (r.focusIndex + 1) + " of " + r.items.length], name: it.name, desc: it.desc || it.kind,
                 list: { items: r.items, at: r.focusIndex, view: atom, menu: !!it.roles } }
    }
    function publish() {
        if (!page.visible || !page.stage) return
        page.stage.caption = page.caption
        page.stage.focusItem = null
        page.stage.focusTint = page.tint
    }
    onCaptionChanged: publish()
    onTintChanged: publish()
    onResultsChanged: if (atom.ring) { atom.ring.resetTurn(); atom.mode = "slot" }   // the best match in the slot
    function install() {
        if (!page.stage) return
        page.stage.pageApi = { act: i => i === 0 ? atom.launch() : atom.openOptions(), wheel: (dy, at) => atom.wheelAt(dy > 0 ? -1 : 1, at) }
        page.stage.hints = { pad: [["↕", "Turn"], ["A", "Open"], ["X", "Options"], ["Y", "Keyboard"], ["B", "Back"]],
                             keys: [["↑ ↓", "Turn"], ["Enter", "Open"], ["Menu", "Options"], ["Esc", "Back"]] }
    }
    onVisibleChanged: if (visible) { install(); publish() }
    Component.onCompleted: { if (visible) { install(); publish() } }
    Connections {
        target: page.stage
        enabled: page.visible
        function onPageKey(event) {
            const k = event.key
            if (k === Qt.Key_Up) atom.turn(-1)
            else if (k === Qt.Key_Down) atom.turn(1)
            else if (k === Qt.Key_Return || k === Qt.Key_Enter) atom.launch()
            else if (k === Qt.Key_Menu) atom.openOptions()
            else return
            event.accepted = true
        }
    }
}
