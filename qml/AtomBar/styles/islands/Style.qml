pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Window
import Rice
import Atom
import Atom.Native
import AtomBar
import "look.js" as Look

// "Islands": Atom's taskbar (docs/taskbar/README.md; LEDGER P1.6). Notches flush with the screen's edge, rounded
// only where they meet the desktop; corner islands tuck into the screen's corners; the island with role "jewel"
// (launcher) is the bar's one jewel. Free and docked share the exact same strip height (insetFar: 0) so visuals
// and what stands on the islands never jump. Every island AND the docked whole-bar backdrop wear the exact same chosen taskbar material
// (Atom Material, or LiquidGlass as a control), with what the place adds (Prefs.adds "taskbar", "taskbar_docked").
BarStyle {
    id: style
    readonly property bool docked: !!style.bar && style.bar.docked
    readonly property real dock: style.bar ? style.bar.dock : 0
    metrics: ({ padAlong: 0, padAcross: 0, itemSpacing: 6, islandGap: 16, zoneGap: 16, insetFar: 0, insetFarRest: 0, insetNear: 0,
                // (atom/panel.py PADS: these would touch their island's edges)
                lonePads: { "org.kde.plasma.digitalclock": 10, "org.kde.plasma.showdesktop": 5 } })

    readonly property RicePalette pal: style.bar ? style.bar.pal : null
    readonly property var vals: style.pal && style.pal.values ? style.pal.values : ({})
    readonly property string material: style.pal ? Prefs.material(style.pal, "taskbar") : "solid"
    readonly property bool liquid: style.material === "liquid"
    readonly property bool live: style.liquid && LiveGlass.available
    readonly property bool dark: !(style.pal && style.pal.light)
    readonly property real radius: Tokens.radius.md
    readonly property var colors: style.vals._bar || ({})
    readonly property color primary: style.pal ? style.pal.primary : "#ffffff"
    readonly property color tertiary: style.pal ? style.pal.tertiary : "#ffffff"
    readonly property color background: style.pal ? style.pal.col("background") : "#000000"
    readonly property color red: style.pal ? style.pal.col("red") : "#f38ba8"
    // the jewel's tones (atom/bar.py colors(): OKLCh jewel tones), else near enough
    readonly property color jewelA: style.colors.jewelA || C.mix(style.primary, "#000000", 0.25)
    readonly property color jewelB: style.colors.jewelB || C.mix(style.tertiary, "#000000", 0.35)
    readonly property color jewelEdge: style.colors.jewelEdge || C.mix(style.primary, "#ffffff", 0.25)
    // what the place adds: the free islands' (only the wallpaper is behind them), the docked bar's
    readonly property var strip: style.bar ? style.bar.stripInfo : null
    readonly property var freeLayer: Prefs.coat("taskbar", style.material, style.pal, Prefs.behindStrip(style.strip, style.pal), true)
    readonly property var freeGlass: Prefs.glass("taskbar", style.pal, true)
    readonly property var dockLayer: Prefs.dockedLayer(style.material, style.pal, style.strip, !!style.bar && style.bar.overflowing, 1)
    readonly property var dockGlass: Prefs.glass("taskbar_docked", style.pal, true)

    // ---- KWin's blur: strictly governed by the chosen material (`Prefs.materialBlurs`: Blur, Sanded glass, live
    // user plugins). Clear, Solid, Satin, Aurora, and Liquid glass never ask for KWin blur, free or docked.
    readonly property bool islandsBlur: Prefs.materialBlurs(style.material)
    blurShapes: {
        const b = style.bar
        if (!b || !style.islandsBlur)
            return []
        if (style.docked)
            return [{ x: 0, y: 0, width: b.width, height: b.height, radius: 0 }]
        const out = []
        for (const id in b.islandInfo) {
            const i = b.islandInfo[id]
            if (!i || i.shownItems < 1 || i.w <= 0 || i.h <= 0)
                continue
            const r = Math.min(style.radius, Math.floor(Math.min(i.w, i.h) / 2)), e = r + 2
            let x = i.x, y = i.y, w = i.w, h = i.h
            if (b.horizontal) {
                if (b.edgeAtEnd) h += e; else { y -= e; h += e }
                if (i.cornerStart) { x -= e; w += e }
                if (i.cornerEnd) w += e
            } else {
                if (b.edgeAtEnd) w += e; else { x -= e; w += e }
                if (i.cornerStart) { y -= e; h += e }
                if (i.cornerEnd) h += e
            }
            out.push({ x: x, y: y, width: w, height: h, radius: r })
        }
        return out
    }

    // ---- Liquid glass without KWin's live glass: the strip of the screen-fitted wallpaper the glass reads (the bar
    // and as far above it as a rim's mirror looks), mipmapped: the glass reads it blurred by mip level
    readonly property real dpr: style.bar && style.bar.win && style.bar.win.devicePixelRatio ? style.bar.win.devicePixelRatio : 1
    readonly property size screen: style.bar ? style.bar.screenSize : Qt.size(1, 1)
    readonly property bool hasWallFit: !!style.vals._wallFit
    readonly property bool bottomBar: !!style.bar && style.bar.horizontal && style.bar.edgeAtEnd
    readonly property real stripTop: style.bottomBar ? Math.max(0, Math.floor(style.bar.origin.y - 104)) : 0
    readonly property rect stripClip: Qt.rect(0, Math.floor(style.stripTop * style.dpr), Math.ceil(style.screen.width * style.dpr),
                                              Math.ceil((style.screen.height - style.stripTop) * style.dpr))
    readonly property rect backdropRect: style.hasWallFit
        ? Qt.rect(0, style.stripClip.y / style.dpr, style.stripClip.width / style.dpr, style.stripClip.height / style.dpr)
        : Qt.rect(0, 0, style.screen.width, style.screen.height)
    Image {
        id: wallStrip
        visible: false
        readonly property bool active: style.liquid && !style.live
        source: !wallStrip.active ? "" : style.hasWallFit ? "file://" + style.vals._wallFit : (style.pal && style.pal.wallpaper ? "file://" + style.pal.wallpaper : "")
        sourceClipRect: style.hasWallFit ? style.stripClip : Qt.rect(0, 0, 0, 0)
        sourceSize: style.hasWallFit ? Qt.size(0, 0) : Qt.size(Math.min(1920, Math.ceil(style.screen.width * style.dpr)), 0)
        mipmap: true
        smooth: true
        cache: false
        asynchronous: true
    }

    // The docked whole bar: wears the EXACT SAME material as the normal islands, plus the composable docked
    // readability layer (`style.dockLayer`) and one crisp accent hairline along the desktop-facing edge.
    backdrop: Component {
        Item {
            id: floor
            readonly property real k: style.dock
            readonly property bool bottomOrRight: !!style.bar && style.bar.edgeAtEnd
            readonly property bool horiz: !style.bar || style.bar.horizontal
            readonly property real ext: Math.round(Math.min(Math.max(1, floor.width), Math.max(1, floor.height)) * 0.5)
            readonly property rect glassBody: {
                const e = floor.ext
                if (floor.horiz)
                    return floor.bottomOrRight ? Qt.rect(-e, 0, floor.width + 2 * e, floor.height + e)
                                               : Qt.rect(-e, -e, floor.width + 2 * e, floor.height + e)
                return floor.bottomOrRight ? Qt.rect(0, -e, floor.width + e, floor.height + 2 * e)
                                           : Qt.rect(-e, -e, floor.width + e, floor.height + 2 * e)
            }
            visible: floor.k > 0.002
            opacity: floor.k
            clip: true

            // Unified Liquid Glass across the whole docked bar (extends past screen edge & ends: only desktop rim bends)
            LiquidGlass {
                visible: style.liquid && floor.visible
                anchors.fill: parent
                body: floor.glassBody
                radii: Qt.vector4d(0, 0, 0, 0)
                restHeight: floor.horiz ? floor.height : floor.width
                material: "glass"
                dark: style.dark
                tintColor: style.dockGlass.color
                tintAmount: style.dockGlass.amount
                frost: style.dockGlass.frost + style.dockLayer.frost
                hueColor: style.dockLayer.color
                hueAlpha: style.dockLayer.alpha
                live: style.live && visible
                backdrop: style.live ? null : wallStrip
                backdropRect: style.backdropRect
                screenPos: style.bar ? style.bar.origin : Qt.point(0, 0)
                viewport: style.screen
            }

            // Every other material (Solid, Satin, Aurora, Sanded glass, Blur, Clear, user plugins): identical shader + docked layer
            Material {
                visible: !style.liquid && floor.visible
                anchors.fill: parent
                material: style.material
                pal: style.pal
                screenPos: style.bar ? style.bar.origin : Qt.point(0, 0)
                screenSize: style.screen
                radius: -1
                veil: 0
                sheen: 0
                tintColor: style.dockLayer.color
                tintAlpha: style.dockLayer.alpha
            }

            // Crisp 1 px primary -> tertiary hairline along the desktop-facing edge
            Rectangle {
                readonly property real at: floor.bottomOrRight ? 0 : (floor.horiz ? floor.height : floor.width) - 1
                x: floor.horiz ? 0 : at
                y: floor.horiz ? at : 0
                width: floor.horiz ? floor.width : 1
                height: floor.horiz ? 1 : floor.height
                gradient: Gradient {
                    orientation: floor.horiz ? Gradient.Horizontal : Gradient.Vertical
                    GradientStop { position: 0; color: C.alpha(style.primary, 0.34) }
                    GradientStop { position: 1; color: C.alpha(style.tertiary, 0.34) }
                }
            }
        }
    }

    surface: Component {
        IslandSurface {
            id: isl
            bar: style.bar

            readonly property bool jewel: isl.props.role === "jewel"
            readonly property string st: Look.state(isl.alone, isl.jewel, isl.hovered, isl.expanded, isl.attention)
            readonly property var g: Look.glass(style.material, isl.st, style.docked)
            readonly property var j: Look.jewel(style.material, isl.st, style.docked)
            readonly property real t: isl.info ? isl.info.t : 0
            readonly property color acc: C.mix(style.primary, style.tertiary, isl.t)
            // docked: square (eased)
            readonly property real r: Math.min(style.radius, Math.floor(Math.min(isl.width, isl.height) / 2)) * (1 - style.dock)
            readonly property real shown: 1 - style.dock         // the per-island material crossfades into the docked backdrop
            // a notch: its body goes on past the screen's edge (and the corner islands' past the bar's ends), so its
            // rounded corners show only where it meets the desktop
            readonly property real ext: style.liquid ? Math.round(Math.min(isl.width, isl.height) * 0.5) : isl.r + 2
            readonly property rect nb: isl.body(isl.ext, true)
            readonly property real barLength: Math.max(1, isl.bar ? isl.bar.length : 1)
            readonly property real alongStart: isl.bar && isl.bar.horizontal ? isl.x + isl.nb.x : isl.y + isl.nb.y
            readonly property real alongEnd: isl.alongStart + (isl.bar && isl.bar.horizontal ? isl.nb.width : isl.nb.height)

            // Coloured halo ONLY on jewel (when free) or opaque expanded/attention islands: never paint a solid
            // RectangularShadow box behind see-through materials (Clear, Blur, Sanded glass, Liquid glass).
            RectangularShadow {
                readonly property var glow: isl.jewel ? [14, 3, isl.j.glow] : isl.g.glow
                visible: !!glow && glow[2] > 0.005 && (isl.jewel || !Prefs.materialSeeThrough(style.material))
                x: isl.nb.x
                y: isl.nb.y
                width: isl.nb.width
                height: isl.nb.height
                radius: isl.r
                blur: glow ? glow[0] : 12
                offset: Qt.vector2d(isl.edgeDir.x * (glow ? glow[1] : 4), isl.edgeDir.y * (glow ? glow[1] : 4))
                color: glow ? C.alpha(isl.jewel ? style.primary : isl.g.red ? style.red : isl.acc, glow[2]) : "transparent"
                Behavior on color { ColorAnimation { duration: Tokens.ms(220); easing.type: Easing.OutCubic } }
            }

            // Unified Liquid glass: identical "glass" shader as launcher, sheets, and KWin app windows
            LiquidGlass {
                visible: style.liquid && isl.shown > 0.002
                opacity: isl.shown
                anchors.fill: parent
                body: isl.nb
                radii: Qt.vector4d(isl.r, isl.r, isl.r, isl.r)
                restHeight: style.bar && style.bar.horizontal ? isl.height : isl.width
                material: "glass"
                dark: style.dark
                tintColor: style.freeGlass.color
                tintAmount: style.freeGlass.amount
                frost: style.freeGlass.frost
                hueColor: isl.jewel ? style.primary : style.freeLayer.color
                hueAlpha: isl.jewel ? 0.36 : style.freeLayer.alpha
                live: style.live && visible
                backdrop: style.live ? null : wallStrip
                backdropRect: style.backdropRect
                screenPos: isl.screenPos
                viewport: style.screen
            }
            // Field, live blur (Blur, Sanded glass), transparent (Clear), and user materials: pure shader + composable layer
            Material {
                visible: !style.liquid && !isl.jewel && isl.shown > 0.002
                opacity: isl.shown
                x: isl.nb.x
                y: isl.nb.y
                width: isl.nb.width
                height: isl.nb.height
                material: style.material
                pal: style.pal
                screenPos: Qt.point(isl.screenPos.x + isl.nb.x, isl.screenPos.y + isl.nb.y)
                screenSize: style.screen
                radius: isl.r
                veil: 0
                sheen: 0
                tintColor: style.freeLayer.color
                tintAlpha: style.freeLayer.alpha
                rimA: C.mix(style.primary, style.tertiary, Math.max(0, Math.min(1, isl.alongStart / isl.barLength)))
                rimB: C.mix(style.primary, style.tertiary, Math.max(0, Math.min(1, isl.alongEnd / isl.barLength)))
                rimAlpha: 0.24
            }

            // Interaction highlight ONLY on hover / expanded / attention (0 fill at rest: pure base material!)
            Rectangle {
                visible: !isl.jewel && isl.g.fill > 0.001
                x: isl.nb.x
                y: isl.nb.y
                width: isl.nb.width
                height: isl.nb.height
                radius: isl.r
                color: C.alpha(C.mix(C.mix(style.background, "#ffffff", 0.04 + isl.g.lift), isl.acc, 0.10), isl.g.fill)
                Behavior on color { ColorAnimation { duration: Tokens.ms(220); easing.type: Easing.OutCubic } }
            }

            // the jewel: a primary -> tertiary jewel-tone fill (subtle over Liquid glass), lit from its start
            Rectangle {
                visible: isl.jewel
                x: isl.nb.x
                y: isl.nb.y
                width: isl.nb.width
                height: isl.nb.height
                radius: isl.r
                gradient: Gradient {
                    orientation: style.bar && !style.bar.horizontal ? Gradient.Vertical : Gradient.Horizontal
                    GradientStop {
                        position: 0
                        color: C.alpha(C.mix(style.jewelA, "#ffffff", 0.10 + isl.j.sheen * 0.2), isl.j.fill)
                        Behavior on color { ColorAnimation { duration: Tokens.ms(260); easing.type: Easing.OutCubic } }
                    }
                    GradientStop {
                        position: 1
                        color: C.alpha(C.mix(style.jewelB, "#000000", 0.08), isl.j.fill * 0.92)
                        Behavior on color { ColorAnimation { duration: Tokens.ms(260); easing.type: Easing.OutCubic } }
                    }
                }
            }

            // Interaction outline (hover / expanded / attention) and jewel edge (at rest, Material/LiquidGlass own the rim)
            Rectangle {
                visible: isl.jewel || isl.g.edge > 0.001
                x: isl.nb.x
                y: isl.nb.y
                width: isl.nb.width
                height: isl.nb.height
                radius: isl.r
                color: "transparent"
                border.width: 1
                border.color: isl.jewel ? C.alpha(style.jewelEdge, isl.j.edge)
                            : C.alpha(isl.g.red ? style.red : isl.acc, isl.g.edge)
                Behavior on border.color { ColorAnimation { duration: Tokens.ms(220); easing.type: Easing.OutCubic } }
            }
        }
    }
}
