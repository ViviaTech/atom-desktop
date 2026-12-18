import QtQuick
import QtQuick.Layouts

// Where a widget sits on its bar, whichever container holds it: an Atom Bar (qml/AtomBar, docs/taskbar: its
// AppletSlot says `atomBarSlot`) or KDE's panel (org.kde.panel's GridLayout inside Plasma's Panel.qml). Widgets ask
// this instead of reaching into either.
//
//   BarContext { id: bar; widget: root }       (root: the widget's PlasmoidItem)
//
//   atom       on an Atom Bar
//   container  the item that holds the widget in the bar (its slot; in KDE's panel its cell in the layout)
//   reach      how far the islands reach from the screen's edge, right now (where something standing on the bar's
//              islands stands: Clawd's roof); 0 = unknown
//   restReach  the same in the bar's resting look (not docked): what to size content off, so docking only re-centres
//              it; 0 = unknown (KDE's panel: the widget knows its own padding)
//   docked     the bar wears its docked look (a window touches it or is maximized on its screen)
//   island     the id of the widget's island ("" on KDE's panel)
//   fitStep    the bar's fit step (Rice/BarFit.qml), -1 where the bar doesn't work it out (KDE's panel: BarFit does)
//   bar        the Atom Bar itself (null on KDE's panel), for what isn't here yet
QtObject {
    id: ctx
    required property Item widget

    readonly property Item slot: {
        let p = ctx.widget ? ctx.widget.parent : null
        while (p) {
            if (p.atomBarSlot === true)
                return p
            p = p.parent
        }
        return null
    }
    readonly property Item bar: ctx.slot ? ctx.slot.host : null       // (null for a moment while a slot goes)
    readonly property bool atom: !!ctx.slot

    // KDE's panel: the row of widgets, and Panel.qml's item (what knows whether a window touches the panel)
    readonly property GridLayout panelLayout: {
        if (ctx.atom)
            return null
        let p = ctx.widget ? ctx.widget.parent : null
        while (p) {
            if (p instanceof GridLayout)
                return p
            p = p.parent
        }
        return null
    }
    readonly property Item panelElement: {
        if (ctx.atom)
            return null
        let p = ctx.widget ? ctx.widget.parent : null
        while (p) {
            if (p.hasOwnProperty("touchingWindow"))
                return p
            p = p.parent
        }
        return null
    }

    readonly property Item container: {
        if (ctx.atom)
            return ctx.slot
        const lay = ctx.panelLayout
        let it = ctx.widget
        while (it && it.parent && it.parent !== lay)
            it = it.parent
        return it && lay && it.parent === lay ? it : null
    }
    readonly property real reach: ctx.atom ? (ctx.bar ? ctx.bar.reach : 0) : (ctx.panelLayout ? ctx.panelLayout.height : 0)
    readonly property real restReach: ctx.atom && ctx.bar ? ctx.bar.restReach : 0
    readonly property bool docked: ctx.atom ? !!ctx.bar && ctx.bar.docked : !!(ctx.panelElement && ctx.panelElement.touchingWindow)
    readonly property string island: ctx.atom ? ctx.slot.islandId : ""
    readonly property int fitStep: ctx.atom ? (ctx.bar ? ctx.bar.fitStep : 0) : -1
}
