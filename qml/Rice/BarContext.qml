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
//              islands stands); 0 = unknown
//   restReach  the same in the bar's resting look (not docked): what to size content off, so docking only re-centres
//              it; 0 = unknown (KDE's panel: the widget knows its own padding)
//   grow       how much bigger (or smaller) the bar was made than its screen's size asks (1: as it asks): a widget draws what's
//              on the bar at its uiScale x this, its panel at its uiScale
//   upright    the bar stands on the screen's left or right edge: a widget is one icon wide there, its parts one under the other
//   padStart, padEnd  the room a small widget leaves before and after what it draws (px at scale 1): more at its island's ends,
//              where the round corners are, than between neighbours
//   docked     the bar wears its docked look (a window touches it or is maximized on its screen)
//   hides      the bar slides away at times (auto hide, dodge): nothing of the widget's may stay standing on it in a
//              window of its own
//   radius     its island's corner radius right now (eased as the bar docks); -1 = unknown (KDE's panel)
//   notch      its island is a notch: flush with the screen's edge, and with the corner where it's the bar's first or last
//              there (`cornerStart`, `cornerEnd`), so only the corners toward the desktop are round
//   inset      its island's look is drawn this far inside its rect (a tile on a plate)
//   jewel      its island is filled with the accent: what stands on it is white, whatever the bar's own colours (in liquid glass it's
//              only tinted, and light where the picture is)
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
    readonly property real grow: ctx.atom && ctx.bar ? ctx.bar.grow : 1
    readonly property bool upright: ctx.atom ? !!ctx.bar && !ctx.bar.horizontal : !!ctx.panelLayout && ctx.panelLayout.flow === GridLayout.TopToBottom
    readonly property real padStart: ctx.islandInfo && ctx.islandInfo.first === ctx.slot.appletId ? Tokens.space.md : Tokens.space.xs
    readonly property real padEnd: ctx.islandInfo && ctx.islandInfo.last === ctx.slot.appletId ? Tokens.space.md : Tokens.space.xs
    readonly property bool docked: ctx.atom ? !!ctx.bar && ctx.bar.docked : !!(ctx.panelElement && ctx.panelElement.touchingWindow)
    readonly property bool hides: ctx.atom && ctx.bar ? ctx.bar.hides : false
    readonly property Item barStyle: ctx.atom && ctx.bar ? ctx.bar.style : null
    readonly property var islandInfo: ctx.atom && ctx.bar ? (ctx.bar.islandInfo[ctx.slot.islandId] || null) : null
    readonly property real radius: ctx.barStyle ? ctx.barStyle.islandRadius : -1
    readonly property bool notch: !ctx.barStyle || ctx.barStyle.islandFlush
    readonly property real inset: ctx.barStyle ? ctx.barStyle.islandInset : 0
    readonly property bool cornerStart: !!ctx.islandInfo && ctx.islandInfo.cornerStart
    readonly property bool cornerEnd: !!ctx.islandInfo && ctx.islandInfo.cornerEnd
    readonly property bool jewel: !ctx.atom || !!ctx.islandInfo && (ctx.islandInfo.props || {}).role === "jewel" && !(ctx.barStyle && ctx.barStyle.liquid === true)
    readonly property string island: ctx.atom ? ctx.slot.islandId : ""
    readonly property int fitStep: ctx.atom ? (ctx.bar ? ctx.bar.fitStep : 0) : -1
}
