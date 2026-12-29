import QtQuick
import QtQuick.Window
import org.kde.layershell as LayerShell
import Atom
import Atom.Native
import Rice

// One widget of the desktop (Atom WidgetView) in a window of its own: on the layer-shell's bottom layer of its screen, over the
// wallpaper and under every window, never focused, no larger than what it draws. It fades in and out as there's something to show
// or not; another place, picture or look fades out, moves the window, and fades in; what's only a setting of it changes as it is.
// While the launcher is open on its screen it steps aside (the launcher has the bare desktop).
Window {
    id: ww
    required property string wid                // its id on the screen's list: "clock", "clock-2"
    required property var d                     // main.qml
    readonly property var qs: d.qscreen         // (its screen is known before the surface exists: one is made for each)
    readonly property var wanted: d.entries[wid] || null
    property var given: null                    // the entry it shows
    property var placed: null                   // where the window is: { x, y, w, h } on its screen
    readonly property bool shown: wanted !== null && view.shown
    property real presence: 0                   // 1: shown, 0: gone, between: on its way out
    signal gone()                               // it's not on the list any more, and has faded

    visible: d.ready && placed !== null && presence > 0
    onShownChanged: {
        leave.stop()
        if (shown) presence = 1
        else if (visible) leave.start()
        else presence = 0
    }
    onPresenceChanged: if (presence === 0 && !wanted) gone()
    NumberAnimation { id: leave; target: ww; property: "presence"; to: 0; duration: Tokens.slow; easing.type: Tokens.exit }

    // ---- what it shows and where
    // (what a picture of it goes by: all but the options, which it wears as they change)
    function look(e) { return JSON.stringify([e.url, e.box, e.plate, e.back, e.align, e.ink, e.mask, e.face && [e.face.url, e.face.d.place, e.face.d.near, e.face.d.w, e.face.d.h]]) }
    readonly property bool byHand: Shell.dropped === wid && (d.posed || Shell.pictured === d.screenName)      // (dragged there on the Customize page, which has shown it all the way)
    function same(a, b) { return !!a && !!b && a.x === b.x && a.y === b.y && a.w === b.w && a.h === b.h }
    function take() {
        if (!wanted) { if (!visible) gone(); return }           // (it fades as it is)
        if (!given || !visible || byHand || look(given) === look(wanted)) given = wanted
        else swap.restart()
    }
    function settle() {
        if (swap.running || !view.needs) return
        if (!placed || !visible || byHand) placed = view.needs
        else if (!same(placed, view.needs)) swap.restart()
    }
    onWantedChanged: take()
    Component.onCompleted: take()
    SequentialAnimation {
        id: swap
        NumberAnimation { target: body; property: "opacity"; to: 0; duration: Tokens.slow; easing.type: Tokens.exit }
        ScriptAction { script: if (ww.wanted) ww.given = ww.wanted }
        PauseAnimation { duration: 30 }
        ScriptAction { script: if (view.needs) ww.placed = view.needs }
        PauseAnimation { duration: 120 }        // (the window moves meanwhile)
        NumberAnimation { target: body; property: "opacity"; to: 1; duration: Tokens.ms(700); easing.type: Tokens.enter }
        onStopped: ww.settle()
    }
    onVisibleChanged: if (visible && !swap.running) { body.opacity = 0; appear.restart() }
    NumberAnimation { id: appear; target: body; property: "opacity"; to: 1; duration: Tokens.slow; easing.type: Tokens.enter }

    // ---- the window
    screen: qs
    x: qs ? qs.virtualX : 0                     // (none for a moment as its screen goes) keep Qt's idea of the position on this screen,
    y: qs ? qs.virtualY : 0                     // or it re-homes the window to another one
    // KWin can report a stray enter for the neighbouring screen (fractional scales round the edge over the seam) and Qt follows it;
    // without this, the next show would put the surface on that screen
    onScreenChanged: if (qs && qs.name && screen?.name !== qs.name) screen = qs
    transientParent: null                       // not the desktop's: it would decide the output
    width: placed ? placed.w : 1
    height: placed ? placed.h : 1
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
    LayerShell.Window.scope: "rice-desk"
    LayerShell.Window.layer: LayerShell.Window.LayerBottom
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorLeft
    LayerShell.Window.margins: placed ? ({ left: placed.x, top: placed.y, right: 0, bottom: 0 }) : ({ left: 0, top: 0, right: 0, bottom: 0 })
    LayerShell.Window.exclusionZone: -1         // place against the whole screen, not around the top strip
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
    LayerShell.Window.activateOnShow: false
    LayerShell.Window.wantsToBeOnActiveScreen: false
    WindowRest { window: ww; resting: !ww.visible }
    InputMask {
        window: ww
        enabled: true
        shapes: view.areas.map(r => ({ x: r.x, y: r.y, width: r.width, height: r.height, radius: 0 }))
    }

    readonly property bool stepAside: Shell.kind === "launcher" && Shell.screen === d.screenName
    Item {
        anchors.fill: parent
        opacity: ww.stepAside ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: ww.stepAside ? Tokens.base : Tokens.slow; easing.type: ww.stepAside ? Tokens.exit : Tokens.enter } }
        Item {
            anchors.fill: parent
            opacity: ww.presence
            Item {
                id: body
                anchors.fill: parent
                WidgetView {
                    id: view
                    anchors.fill: parent
                    desk: ww.d.desk
                    entry: ww.given
                    lines: ww.d.linesOf(ww.wid)
                    origin: ww.placed ? Qt.point(ww.placed.x, ww.placed.y) : Qt.point(0, 0)
                    awake: ww.visible && !ww.stepAside && !Windows.isFullscreen(ww.d.screenName)
                    onNeedsChanged: Qt.callLater(ww.settle)
                }
            }
        }
    }
}
