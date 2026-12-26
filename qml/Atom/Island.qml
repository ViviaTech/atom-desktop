import QtQuick
import QtQuick.Window

// The clickable part of a bar widget whose panel is drawn by the shell. Fill the compact representation
// with it: a click opens (or closes) panel `kind` on this screen, grown out of this island; while another
// panel is open on the screen, pointing at this one moves the sheet here. It also keeps the switchboard's
// map of islands current, so the shell can grow things out of it unasked (notifications from the status
// island).
//
//   Island { anchors.fill: parent; kind: "calendar" }       island.open: its panel is showing
//
// (kind "" = no panel: a plain place to click, com.viviatech.button's)
MouseArea {
    id: isl
    property string kind: ""
    property var args: ({})
    // how far the island's glass reaches past this item (the bar style's island padding)
    property real reach: 0
    readonly property string screenName: Window.window ? Screen.name : ""
    // (a panel its own panel went on to, `args.from`, is still its: the light control center's "All controls")
    readonly property bool own: kind !== "" && Shell.kind === kind
    readonly property bool open: kind !== "" && Shell.screen === screenName && (own || (Shell.kind !== "" && !!Shell.args && Shell.args.from === kind))

    // for a screen reader: only an island in a widget of several says it (a widget that's one island has Plasma's: its tooltip)
    property string name: ""
    Accessible.ignored: name === ""
    Accessible.role: Accessible.Button
    Accessible.name: name
    Accessible.onPressAction: press()

    hoverEnabled: true
    function globalRect() { return Shell.rectOf(isl, -reach, -reach, width + 2 * reach, height + 2 * reach) }
    property var does: null             // what a click does instead (its panel still grows from here: show())
    onClicked: press()
    function press() { if (isl.does && !isl.open) isl.does(); else isl.show() }
    function show() {
        if (!kind) return
        if (open && !own) Shell.close()
        else Shell.toggle(kind, screenName, globalRect(), args)
    }
    onContainsMouseChanged: {
        if (!kind) return
        if (containsMouse) { place(); if (!open) Shell.hover(kind, screenName, globalRect(), args) }
        else Shell.unhover(kind, screenName)
    }

    // (only while it's shown: one in a widget the bar keeps in its stash has no place)
    property string placed: ""           // the kind it's on the map as
    function place() {
        if (!kind || !screenName || !visible || !(width > 0) || !(height > 0)) return
        if (placed && placed !== kind) Shell.forget(placed, screenName)
        Shell.place(kind, screenName, globalRect())
        placed = kind
    }

    // on an Atom Bar, its slot (qml/AtomBar/AppletSlot.qml) lights the widget's island while the sheet is open
    property Item openIn: null
    function barSlot() {
        let p = isl.parent
        while (p && p.atomBarSlot !== true)
            p = p.parent
        return p
    }
    onOpenChanged: {
        if (isl.open) {
            isl.openIn = isl.barSlot()
            if (isl.openIn)
                isl.openIn.sheetOpen(isl, true)
        } else if (isl.openIn) {
            isl.openIn.sheetOpen(isl, false)
            isl.openIn = null
        }
    }
    onXChanged: Qt.callLater(place)
    onYChanged: Qt.callLater(place)
    Connections { target: Shell; function onLaidChanged() { isl.place() } }
    onWidthChanged: Qt.callLater(place)
    onHeightChanged: Qt.callLater(place)
    onVisibleChanged: if (visible) Qt.callLater(place)
    onKindChanged: Qt.callLater(place)
    onScreenNameChanged: Qt.callLater(place)
    Component.onCompleted: Qt.callLater(place)
    Component.onDestruction: {
        if (isl.openIn)
            isl.openIn.sheetOpen(isl, false)
        if (isl.placed && screenName)
            Shell.forget(isl.placed, screenName)
    }
}
