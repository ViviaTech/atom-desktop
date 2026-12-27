import QtQuick
import QtQuick.Window
import org.kde.layershell as LayerShell
import Atom
import Atom.Native
import Rice

// The opened band of one screen: the resting band grows down into it (its lower lip turning to
// glass), the apps fade and rise into place, media floats on the right. Hovering an icon slides a
// lens under it and drips a tab with the app's name from the lip; resting there brings the app's
// window thumbnails down under the tab. Leaving the band (and the tab and thumbnails) closes it at once.
// All of it is laid out as if the drawer were at the top edge (EdgeFrame): x is along the edge, y into the screen.
Window {
    id: shelfWin
    required property var modelData         // { screen, edge }
    readonly property string edge: modelData.edge
    readonly property bool sideways: edge === "left" || edge === "right"
    property var g                          // the Glimpse root

    screen: modelData.screen
    x: g.xOf(modelData, width)              // keep Qt's idea of the position on this screen,
    y: g.yOf(modelData, height)             // or it re-homes the window to another one
    // KWin also says a surface entered the neighbouring screen when a fractional scale rounds its edge
    // over the seam (HDMI-A-1 next to DP-3); Qt then moves the window there and the next map
    // (after a fullscreen window) would open the band on that screen
    onScreenChanged: if (modelData.screen.name && screen?.name !== modelData.screen.name) screen = modelData.screen
    transientParent: null
    visible: false
    color: "transparent"
    // below the lip it is see-through (fillets, tab, around the thumbnails): click-through the moment it closes
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | (g.shelfOpen ? 0 : Qt.WindowTransparentForInput)
    readonly property int deep: g.barH + (sideways ? g.tabMost : g.tabH) + dropGap + (sideways ? thumbs.fullWidth : thumbs.fullHeight) + g.px(24)
    width: sideways ? deep : modelData.screen.width
    height: sideways ? g.along : deep
    LayerShell.Window.scope: "dock"
    // the overlay over a fullscreen window, and while the launcher (top layer) has this screen
    LayerShell.Window.layer: g.fsMode || g.underLauncher ? LayerShell.Window.LayerOverlay : LayerShell.Window.LayerTop
    LayerShell.Window.anchors: g.anchorsOf(edge)
    LayerShell.Window.margins: ({ left: 0, top: g.ends.top, right: 0, bottom: g.ends.bottom })
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
    LayerShell.Window.activateOnShow: false
    LayerShell.Window.wantsToBeOnActiveScreen: false

    property real morph: 0                  // 0 = the resting band, 1 = open
    readonly property real lip: Math.max(0, Math.min(1, morph))
    readonly property real bandH: g.stripHeight + (g.barH - g.stripHeight) * morph
    readonly property int dropGap: g.px(6)
    // rebuilt mid-animation (screen change): don't leave the resting band hidden
    Component.onDestruction: {
        g.shelfShown = false; g.shelfMapped = false; g.shelfOpen = false; g.menuOpen = false
        g.hoverTile = null; g.bandHovered = false; g.dropHovered = false
    }

    // Mapped ahead of an opening, so that never waits for the window to come up (~70 ms), and above the strip
    // (which maps first): on the screens where the pointer can get to it (Shell.near: it says so as the pointer
    // crosses over) and under the strip's pointer. Elsewhere it unmaps after a moment and gives its graphics back,
    // as a surface this wide costs a render thread and its buffers. While closed it draws nothing: the band's
    // material has no height and everything else has faded out. Over a fullscreen window it only maps while open,
    // so nothing sits on top of a game.
    readonly property bool drawn: morph > 0 || g.shelfOpen
    readonly property bool wanted: g.shelfOpen || g.stripHovered || (!g.fsMode && Shell.near(modelData.screen.name))
    onWantedChanged: {
        if (wanted) Qt.callLater(mapIfWanted)       // (later: a fullscreen window just gone starts `remap` first)
        else unmap.restart()
    }
    onVisibleChanged: if (Shell.debug) console.warn("ATOM glimpse shelf", modelData.screen.name, "mapped", visible, Date.now() % 100000)
    function ensureMapped() {
        unmap.stop()
        if (!visible) {
            visible = true
            g.shelfMapped = true
        }
    }
    function mapIfWanted() { if (wanted && !remap.running) ensureMapped() }
    Timer {
        id: unmap
        interval: shelfWin.g.fsMode ? 1000 : 4000
        onTriggered: {
            if (shelfWin.wanted || shelfWin.morph > 0) return
            shelfWin.visible = false
            shelfWin.g.shelfMapped = false
        }
    }
    WindowRest { window: shelfWin; resting: !shelfWin.visible }
    // after a fullscreen window: map again once the strip is back, so this one lands above it
    Timer { id: remap; interval: 150; onTriggered: shelfWin.mapIfWanted() }
    Component.onCompleted: remap.start()

    Connections {
        target: shelfWin.g
        function onFsModeChanged() {
            if (!shelfWin.g.fsMode) remap.restart()
            else if (!shelfWin.g.shelfOpen) unmap.restart()
        }
        function onShelfOpenChanged() {
            const g = shelfWin.g
            if (g.shelfOpen) {
                closeMorph.stop()
                // back before it had folded away: carry on from where it is, no second light
                if (shelfWin.morph < 0.3) glintRun.restart()
                shelfWin.ensureMapped()
                openMorph.restart()
                g.shelfRevealed()
            } else {
                openMorph.stop()
                g.shelfShown = false        // the resting band is back underneath while this one folds away
                g.shelfClosing()
                closeMorph.restart()
            }
        }
    }
    // opens with a quick, soft grow (from wherever a closing left it); closes at once, the icons
    // fading back into the lip
    SequentialAnimation {
        id: openMorph
        NumberAnimation { target: shelfWin; property: "morph"; to: 1; duration: Tokens.ms(170); easing.type: Easing.OutQuart }
        // drawn for a good few frames by now: the resting band can step aside without a flicker
        ScriptAction { script: if (shelfWin.g.shelfOpen) shelfWin.g.shelfShown = true }
    }
    // the light that runs out along the rim from where the pointer met the edge
    property real glint: 1
    NumberAnimation { id: glintRun; target: shelfWin; property: "glint"; from: 0; to: 1; duration: Tokens.ms(650); easing.type: Easing.OutCubic }
    SequentialAnimation {
        id: closeMorph
        NumberAnimation { target: shelfWin; property: "morph"; to: 0; duration: Tokens.fast; easing.type: Easing.OutCubic }
        ScriptAction { script: if (!shelfWin.wanted) unmap.restart() }
    }

    // ------------------------------------------------------------------ the label tab
    // it drips from the lip under the lens; the lens and the tab follow the hovered icon
    property string tabText: ""
    readonly property IconTile lensTile: g.lensTile
    onLensTileChanged: if (lensTile) tabText = lensTile.appName      // keeps its text while it retracts
    readonly property bool tabWanted: lensTile !== null && morph > 0.85
    readonly property real wordsWide: tabLabel.implicitWidth + 2 * g.px(14)
    // how far it reaches in: a line of words, or on a side as far as the words are long
    readonly property real tabDeep: sideways ? Math.min(g.tabMost, Math.ceil(wordsWide) + 1) : g.tabH
    property real tabDrop: tabWanted ? tabDeep : 0
    Behavior on tabDrop { NumberAnimation { duration: shelfWin.tabWanted ? Tokens.base : Tokens.fast; easing.type: shelfWin.tabWanted ? Tokens.enter : Tokens.exit } }
    property real tabWidth: sideways ? g.tabH + g.px(4) : Math.min(frame.width - 2 * g.fillet - 40, wordsWide)
    Behavior on tabWidth { enabled: shelfWin.tabDrop > 1; NumberAnimation { duration: Tokens.base; easing.type: Tokens.move } }
    readonly property real tabGrown: Math.max(0, Math.min(1, tabDrop / tabDeep))

    EdgeFrame { id: frame; edge: shelfWin.edge
    Notch {
        id: notch
        width: parent.width
        height: shelfWin.drawn ? g.barH + (shelfWin.sideways ? g.tabMost : g.tabH) + 20 : 0
        edge: shelfWin.edge
        from: g.ends.top
        bandH: shelfWin.bandH
        bezelH: g.stripHeight * (1 - shelfWin.lip)     // the resting strip melts into the glass as it opens
        fillet: g.fillet
        glass: shelfWin.lip
        glint: shelfWin.glint
        glintX: g.edgeX
        tabX: lens.x + lens.width / 2
        tabW: shelfWin.tabWidth * (0.6 + 0.4 * shelfWin.tabGrown)     // a droplet that widens as it drops
        tabH: Math.max(0, shelfWin.tabDrop) * shelfWin.lip
        tabRadius: Tokens.radius.sm
        backdrop: g.glassUrl
        backdropSize: g.glassSize
        bezel: g.cBezel
        light: g.pal.light
        frost: g.pal.surfaceLowest
        tintA: g.washA
        tintB: g.washB
        tintC: g.washC
        rimA: g.cPrimary
        rimB: g.cTertiary
        rimStops: g.rimStops
        shimmer: g.shelfOpen
        glow: g.cPrimary
        glowLevel: g.pal.glow
    }
    Upright {
        edge: shelfWin.edge
        x: notch.tL
        y: shelfWin.bandH
        wide: shelfWin.sideways ? notch.tabH : notch.tabW
        high: shelfWin.sideways ? notch.tabW : notch.tabH
    Text {
        id: tabLabel
        x: g.px(14)
        width: Math.max(0, parent.width - 2 * g.px(14))
        height: parent.height
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter
        text: shelfWin.tabText
        elide: Text.ElideRight
        opacity: Math.max(0, Math.min(1, (notch.tabH - shelfWin.tabDeep * 0.5) / (shelfWin.tabDeep * 0.4)))
        color: g.cFg
        font.family: Tokens.font.ui
        font.pixelSize: g.px(Tokens.size.label)
        font.weight: Font.DemiBold
    }
    }

    // ------------------------------------------------------------------ the band itself
    Item {
        id: band
        width: parent.width
        height: shelfWin.bandH
        HoverHandler { onHoveredChanged: shelfWin.g.bandHovered = hovered }

        // the lens under the hovered icon: its leading edge moves first, so it stretches toward
        // the target and settles, without overshoot
        Rectangle {
            id: lens
            property real edgeL: 0
            property real edgeR: 0
            property bool toRight: true
            readonly property IconTile target: shelfWin.lensTile
            property color tint: target ? target.tint : g.cPrimary       // glows in the hovered app's colour
            Behavior on tint { ColorAnimation { duration: Tokens.base } }
            // while invisible it jumps straight to the first target instead of sliding in from the last one
            Behavior on edgeL { enabled: lens.opacity > 0.05; NumberAnimation { duration: lens.toRight ? Tokens.base : Tokens.fast; easing.type: Tokens.enter } }
            Behavior on edgeR { enabled: lens.opacity > 0.05; NumberAnimation { duration: lens.toRight ? Tokens.fast : Tokens.base; easing.type: Tokens.enter } }
            x: edgeL
            width: Math.max(0, edgeR - edgeL)
            y: 2
            height: g.barH - 5
            radius: Math.round(Tokens.radius.sm * g.topScale)
            opacity: target && shelfWin.morph > 0.6 ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Tokens.fast } }
            gradient: Gradient {
                GradientStop { position: 0; color: C.alpha("#ffffff", g.pal.light ? 0.6 : 0.10) }
                GradientStop { position: 1; color: C.alpha(lens.tint, 0.26) }
            }
            border.width: 1
            border.color: C.alpha(g.pal.edge, Tokens.alpha.outlineStrong * 0.8)
            function aim(t) {
                const p = t.mapToItem(band, 0, 0)
                const l = p.x + 2, r = p.x + g.fitSlot - 2      // the icon's slot, not its name
                toRight = l >= edgeL
                edgeL = l
                edgeR = r
            }
            onTargetChanged: if (target) aim(target)
            Connections {
                target: lens.target
                function onXChanged() { lens.aim(lens.target) }
            }
        }

        Row {
            id: icons
            x: g.leftPad
            height: g.barH
            spacing: 0
            Repeater {
                model: shelfWin.g.groups
                delegate: Row {
                    id: group
                    required property var modelData
                    required property int index
                    visible: list.count > 0
                    spacing: 0
                    Item {          // hairline between screens
                        visible: group.index > shelfWin.g.firstGroup
                        width: 11
                        height: shelfWin.g.barH
                        Rectangle {
                            anchors.centerIn: parent
                            width: 1
                            height: parent.height * 0.42 * shelfWin.lip
                            color: C.alpha(shelfWin.g.cFg, 0.22)
                        }
                    }
                    ListView {
                        id: list
                        height: shelfWin.g.barH
                        width: contentWidth
                        orientation: ListView.Horizontal
                        interactive: false
                        spacing: 0
                        model: group.modelData.apps
                        delegate: IconTile { g: shelfWin.g }
                        add: Transition {
                            ParallelAnimation {
                                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Tokens.base; easing.type: Tokens.enter }
                                NumberAnimation { property: "scale"; from: 0.85; to: 1; duration: Tokens.base; easing.type: Tokens.enter }
                            }
                        }
                        remove: Transition {
                            ParallelAnimation {
                                NumberAnimation { property: "opacity"; to: 0; duration: Tokens.fast; easing.type: Tokens.exit }
                                NumberAnimation { property: "scale"; to: 0.85; duration: Tokens.fast; easing.type: Tokens.exit }
                            }
                        }
                        displaced: Transition { NumberAnimation { property: "x"; duration: Tokens.base; easing.type: Tokens.move } }
                    }
                }
            }
            Upright {       // nothing open yet: in words, or on a side (no room for them) as a sign
                edge: shelfWin.edge
                visible: shelfWin.g.firstGroup < 0
                wide: shelfWin.sideways ? shelfWin.g.barH : none.implicitWidth
                high: shelfWin.sideways ? shelfWin.g.slot : shelfWin.g.barH
                Text {
                    id: none
                    anchors.fill: parent
                    leftPadding: shelfWin.sideways ? 0 : 4
                    horizontalAlignment: shelfWin.sideways ? Text.AlignHCenter : Text.AlignLeft
                    verticalAlignment: Text.AlignVCenter
                    opacity: shelfWin.lip
                    text: shelfWin.sideways ? "layers_clear" : i18n("No open windows")
                    color: shelfWin.g.cFgDim
                    font.family: shelfWin.sideways ? Tokens.font.icons : Tokens.font.ui
                    font.pixelSize: shelfWin.g.px(shelfWin.sideways ? 20 : Tokens.size.label)
                    font.weight: Font.Medium
                    Accessible.name: i18n("No open windows")
                }
            }
        }

        // the album art lights the glass under what's playing, like the apps do under their icons
        Item {
            x: playing.x - g.px(24)
            width: playing.width + 2 * g.px(24)
            height: g.barH
            clip: true
            visible: playing.visible
            opacity: media.opacity
            AppGlow {
                anchors.horizontalCenter: parent.horizontalCenter
                y: g.barH - 6 - height / 2
                width: parent.width
                flat: Math.min(0.62, 70 / Math.max(1, width))
                tint: media.tint
                strength: media.playing ? 0.32 : 0.16
                Behavior on strength { NumberAnimation { duration: Tokens.base } }
            }
        }
        Upright {
            id: playing
            edge: shelfWin.edge
            visible: g.cfg.showMedia && media.opacity > 0
            wide: media.implicitWidth
            high: media.implicitHeight
            x: band.width - g.fillet - g.px(10) - width
            y: Math.round((g.barH - height) / 2) - 1
            MediaModule {
                id: media
                g: shelfWin.g
                tall: shelfWin.sideways
                open: g.shelfOpen
                pop: Math.max(0, Math.min(1, (shelfWin.morph - 0.5) * 2))
                width: implicitWidth
                height: implicitHeight
            }
        }
    }
    // icons get the band up to the media module; their slots shrink when there are too many
    Binding {
        target: shelfWin.g
        property: "iconRoom"
        value: (media.present && shelfWin.g.cfg.showMedia ? playing.x - shelfWin.g.px(16) : frame.width - shelfWin.g.fillet - 8) - shelfWin.g.leftPad
    }

    Connections {       // centred under the app's icon (kept while it fades out)
        target: shelfWin.g
        function onThumbTileChanged() {
            const t = shelfWin.g.thumbTile
            if (t) cards.centre = t.mapToItem(drop, shelfWin.g.fitSlot / 2, 0).x
        }
    }

    // ------------------------------------------------------------------ under the band: tab and thumbnails
    // One hover area for both, so moving from an icon down onto its thumbnails keeps the band open.
    // It is their parent, not an overlay: an overlay's HoverHandler would take the hover from the cards.
    Item {
        id: drop
        y: shelfWin.bandH
        width: parent.width
        height: Math.max(0, parent.height - y)
        HoverHandler { id: dropHover }
        readonly property point p: dropHover.point.position
        readonly property bool inside: dropHover.hovered && (
            (p.x >= notch.tL && p.x <= notch.tR && p.y <= notch.tabH)
            || (thumbs.visible && p.x >= cards.x && p.x <= cards.x + cards.width
                && p.y >= (shelfWin.sideways && p.x >= notch.tL && p.x <= notch.tR ? 0 : cards.y - shelfWin.dropGap) && p.y <= cards.y + cards.height))
        onInsideChanged: shelfWin.g.dropHovered = inside

        Upright {
            id: cards
            edge: shelfWin.edge
            property real centre: 0         // under the icon; it stays within the screen's rounded corners
            readonly property real from: shelfWin.g.fillet + shelfWin.g.px(8)
            wide: thumbs.width
            high: thumbs.height
            x: Math.round(Math.max(from, Math.min(drop.width - from - width, centre - width / 2)))
            y: (shelfWin.sideways ? Math.round(shelfWin.tabDrop) : shelfWin.g.tabH) + shelfWin.dropGap
            Behavior on x { enabled: thumbs.reveal > 0.9; NumberAnimation { duration: Tokens.base; easing.type: Tokens.move } }
            transform: Translate { y: (1 - thumbs.reveal) * -shelfWin.g.px(6) }
            ThumbStrip {
                id: thumbs
                g: shelfWin.g
                tile: shelfWin.g.thumbTile
                tall: shelfWin.sideways
                room: drop.width - 2 * cards.from
            }
        }
    }
    }
}
