import QtQuick
import Atom

// A bar widget whose popup is its own content drawn on the shell's sheet (Atom panels/Portal.qml, made there
// in the widget's context), grown out of its island: the island's place, opening / toggling / hovering /
// closing the panel, and the portal's registration. One for every such widget (sysstats, the modules' meters).
//
//   PortalHost { id: portal; widget: root; kind: "stats"; screenName: root.myScreenName; popup: root.popup }
//   then portal.open, portal.toggle(), portal.rect(); onPlaced: once the bar's layout has settled
//   ownIsland: true   the widget has Atom Islands of its own for it: only the portal's registration is wanted
// Only a widget that's shown has it: one waiting in the bar's stash (removed in the editor, say) answered for the one
// on the bar, and its panels grew out of the screen's left edge.
QtObject {
    id: ph
    required property Item widget           // its PlasmoidItem (the island is its compact representation)
    required property string kind           // the Atom Shell panel kind
    property string screenName: ""
    property Component popup: null
    property bool ownIsland: false

    readonly property bool open: Shell.kind === kind && Shell.screen === screenName
    function rect() {                       // the island, global logical px
        const it = widget.compactRepresentationItem
        return it ? Shell.rectOf(it, 0, 0, it.width, it.height) : null
    }
    function toggle() { Shell.toggle(kind, screenName, rect()) }
    function show() { Shell.open(kind, screenName, rect()) }
    function close() { Shell.close(kind) }
    function hover() { Shell.hover(kind, screenName, rect()) }
    function unhover() { Shell.unhover(kind, screenName) }

    // on an Atom Bar, its slot (qml/AtomBar/AppletSlot.qml) lights the widget's island while the panel is open, as it
    // does for an Atom Island's
    property Item openIn: null
    onOpenChanged: {
        if (ownIsland) return
        if (open) {
            let p = widget ? widget.parent : null
            while (p && p.atomBarSlot !== true) p = p.parent
            openIn = p
            if (p) p.sheetOpen(widget, true)
        } else if (openIn) {
            openIn.sheetOpen(widget, false)
            openIn = null
        }
    }

    readonly property string shownOn: widget && widget.visible ? screenName : ""
    property string registered: ""          // the screen it's registered on
    function register() {
        if (registered === shownOn) return
        if (registered) Shell.unportal(registered, kind, popup)
        registered = shownOn
        if (registered) { Shell.portal(registered, kind, popup); if (!ownIsland) Shell.setName(kind, String(widget.toolTipMainText || "").split("  ·  ")[0]) }
    }
    onShownOnChanged: register()
    Component.onCompleted: register()
    Component.onDestruction: if (registered) Shell.unportal(registered, kind, popup)
    // where its island is (for things that grow out of it unasked), once the bar's layout has settled
    signal placed()
    function tell() { const r = ph.rect(); if (r && r.width > 0) Shell.place(ph.kind, ph.screenName, r) }
    property Timer settle: Timer {
        interval: 1500
        running: ph.shownOn !== "" && !ph.ownIsland
        onTriggered: { ph.tell(); ph.placed() }
    }
    property Connections follow: Connections {
        target: Shell
        enabled: ph.shownOn !== "" && !ph.ownIsland && !ph.settle.running
        function onLaidChanged() { ph.tell() }
    }
}
