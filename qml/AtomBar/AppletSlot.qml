import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.kirigami as Kirigami
import Atom
import Rice
import "model.js" as M

// One widget's place on an Atom Bar: it holds the widget's item, reports its size hints along the bar to the
// layout (a change re-runs it) and takes the rect the layout gives. (KDE's AppletContainer, without margins: a
// style decides those.)
Item {
    id: slot
    required property int appletId
    required property Item appletItem          // the widget's PlasmoidItem
    required property Bar host                 // the bar it sits on
    // what widgets look for up their parents (Rice/BarContext.qml): they sit on an Atom Bar, in this slot
    readonly property bool atomBarSlot: true
    readonly property string islandId: {
        const l = slot.host.model, at = M.locate(l, slot.appletId)
        return at && !at.stash ? l.zones[at.zone][at.island].id : ""
    }
    // somebody can see its widget: the islands are here, or a panel (its own, maybe) or the Customize page's picture is up on this screen
    // (Rice RicePalette: only then does it follow a fade of the colours)
    readonly property bool seen: Shell.barShown(slot.host.screenName) || Shell.pictured === slot.host.screenName || Shell.posed === slot.host.screenName
                                 || (Shell.kind !== "" && Shell.screen === slot.host.screenName)

    // KDE's widgets draw in KDE's colours, which are the leading screen's: on this bar they're its own screen's, or dark text
    // would stand on a dark bar where another screen is a light one
    Kirigami.Theme.inherit: false
    Kirigami.Theme.textColor: slot.host.pal.fg
    Kirigami.Theme.disabledTextColor: C.alpha(slot.host.pal.fg, 0.55)
    Kirigami.Theme.backgroundColor: slot.host.pal.surface
    Kirigami.Theme.highlightColor: slot.host.pal.primary

    readonly property QtObject applet: slot.appletItem ? slot.appletItem.plasmoid : null
    // a widget that asks to be hidden takes no room, except while the bar is being edited; nor does one of an add-on that's off
    readonly property bool shown: !!slot.applet && (slot.applet.status !== PlasmaCore.Types.HiddenStatus && !Things.away(slot.applet.pluginName) || slot.host.editing)
    readonly property bool fillsArea: !!slot.applet && (slot.applet.constraintHints & Plasmoid.CanFillArea) === Plasmoid.CanFillArea

    // size hints along the bar (KDE's container reads the same: a widget's Layout is its representation's)
    readonly property bool horizontal: slot.host.horizontal
    readonly property real hintMin: slot.appletItem ? (slot.horizontal ? slot.appletItem.Layout.minimumWidth : slot.appletItem.Layout.minimumHeight) : 0
    readonly property real hintPref: slot.appletItem ? (slot.horizontal ? slot.appletItem.Layout.preferredWidth : slot.appletItem.Layout.preferredHeight) : 0
    readonly property real hintMax: slot.appletItem ? (slot.horizontal ? slot.appletItem.Layout.maximumWidth : slot.appletItem.Layout.maximumHeight) : 0
    readonly property bool hintFill: !!slot.appletItem && (slot.horizontal ? slot.appletItem.Layout.fillWidth : slot.appletItem.Layout.fillHeight)
    onHintMinChanged: slot.host.relayout()
    onHintPrefChanged: slot.host.relayout()
    onHintMaxChanged: slot.host.relayout()
    onHintFillChanged: slot.host.relayout()
    onShownChanged: slot.host.relayout()
    // what the widget would take at each fit step (Rice/BarFit.qml's `riceFit`), or nothing
    readonly property var fitWidths: slot.appletItem && slot.appletItem.riceFit !== undefined ? slot.appletItem.riceFit : null
    onFitWidthsChanged: slot.host.relayout()

    // the size the geometry reads: no minimum = a square of the bar's thickness, like KDE's panel does
    function hints() {
        const thick = slot.host.crossLength
        const min = slot.hintMin > 0 ? slot.hintMin : (slot.hintMax === 0 ? 0 : thick)
        return {
            id: slot.appletId,
            min: min,
            pref: slot.hintPref > 0 ? slot.hintPref : min,
            max: isFinite(slot.hintMax) && slot.hintMax >= 0 ? slot.hintMax : 0,
            fill: slot.hintFill,
            visible: slot.shown
        }
    }

    // its states, for the style (an island lights up for them)
    readonly property bool hovered: hover.hovered
    // its popup is open: Plasma's (a widget showing its full representation in the bar counts as expanded in Plasma:
    // only a popup counts here), or a panel the shell draws for it (an Atom Island's sheet: the clock's calendar)
    readonly property bool expanded: (!!slot.appletItem && !!slot.appletItem.compactRepresentationItem && !!slot.appletItem.expanded)
                                     || slot.sheets.length > 0
    // the widget's Atom Islands (qml/Atom/Island.qml) whose sheet is open; they say so themselves
    property var sheets: []
    function sheetOpen(item, open) {
        const l = slot.sheets.filter(x => x !== item)
        if (open)
            l.push(item)
        if (l.length !== slot.sheets.length)
            slot.sheets = l
    }
    // no tooltip over an open sheet, nor where a notification card sits: Plasma's own (the tooltip area it wraps a widget's
    // bar item in) knows only about its popups, so one the pointer's rest had started would come up behind the panel
    readonly property Item tipArea: {
        const _ = slot.sheets.length
        return slot.appletItem ? Array.from(slot.appletItem.children).find(c => c.objectName === "org.kde.desktop-CompactApplet") ?? null : null
    }
    Binding { target: slot.tipArea; property: "active"; value: false; when: !!slot.tipArea && (slot.sheets.length > 0 || Shell.underCards(slot, slot.host.screenName)) }
    readonly property bool attention: !!slot.applet && slot.applet.status === PlasmaCore.Types.NeedsAttentionStatus
    HoverHandler { id: hover }

    // its place: along the bar from the layout; across it the islands' band (BarStyle insetFar / insetNear), less
    // the style's padAcross on each side for widgets that can't fill the area
    readonly property var placed: slot.host.live.items[slot.appletId] || null       // (gliding there: Bar.live)
    readonly property real inset: slot.fillsArea ? 0 : slot.host.metrics.padAcross
    readonly property real along: slot.placed ? slot.placed.pos : 0
    readonly property real length: slot.placed && slot.shown ? slot.placed.len : 0
    readonly property real across: slot.host.crossStart + slot.inset
    readonly property real breadth: Math.max(0, slot.host.crossLength - 2 * slot.inset)
    x: slot.horizontal ? slot.along : slot.across
    y: slot.horizontal ? slot.across : slot.along
    width: slot.horizontal ? slot.length : slot.breadth
    height: slot.horizontal ? slot.breadth : slot.length
    visible: slot.shown && slot.length > 0

    Component.onCompleted: {
        slot.appletItem.parent = slot
        slot.appletItem.anchors.fill = slot
        slot.appletItem.visible = Qt.binding(() => slot.shown)
        slot.host.slotReady(slot)
    }
    // A widget moved here from another panel (Bar.qml adopt()) loses its window when that panel's window goes, though
    // it sits in this slot (seen nested 2026-12-19: it laid out and drew nothing): put it back in this one.
    Connections {
        target: slot.appletItem
        function onWindowChanged(w) {
            if (!w)
                Qt.callLater(slot.rehome)
        }
    }
    function rehome() {
        const it = slot.appletItem
        if (!it || it.parent !== slot || !slot.Window.window || it.Window.window === slot.Window.window)
            return
        it.parent = null
        it.parent = slot
        it.anchors.fill = slot
        Qt.callLater(slot.host.logReport)
        return true
    }
    Component.onDestruction: slot.host.slotGone(slot)
}
