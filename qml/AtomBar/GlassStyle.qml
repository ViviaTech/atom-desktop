pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Window
import Rice
import Atom
import Atom.Native
import AtomBar
import "glass.js" as G

// What Atom's own bar styles share (styles/README.md): islands made of the screen's taskbar material, the island with
// role "jewel" (the launcher's) as the bar's one jewel, and the whole-bar plate they turn into when the bar docks. A
// style says its shapes and measures; the drawing, the states and KWin's blur are here. Islands and plate wear the
// exact same material (Atom Material, or LiquidGlass as a control), with what the place adds (Prefs.adds "taskbar",
// "taskbar.docked").
BarStyle {
    id: style

    // ---- the shapes, for a style to set ----
    property real corner: Tokens.radius.md      // an island's corners (as round as it is thick at most: a big number = a pill)
    property bool flush: true                   // islands are notches: flush with the screen's edge, rounded only where
                                                // they meet the desktop; false = lifted off it, round all around
    whole: false                                // one plate under everything all the time, the islands drawn on it
    property real plateCorner: 0                // the plate's corners toward the desktop
    property real plateInset: 0                 // on the plate, an island's own look (jewel, hover) sits this far inside its place

    // a choice of this style's options, or the one being tried on: `map`'s value for it, else `map[fallback]`
    readonly property var tried: Prefs.tried("bar", style.bar ? style.bar.screenName : "") || ({})
    function pick(key, map, fallback) {
        const v = String(style.tried[key] ?? (style.options || {})[key] ?? "")
        return v in map ? map[v] : map[fallback]
    }

    readonly property bool docked: style.whole || (!!style.bar && style.bar.docked)
    readonly property real dock: style.whole ? 1 : style.bar ? style.bar.dock : 0      // how much the plate shows
    islandInset: style.plateInset * style.dock
    islandFlush: style.flush && style.islandInset <= 0
    islandRadius: style.radiusOf(style.bar ? style.bar.crossLength : 0)
    readonly property real tileRadius: style.plateInset > 0 ? Math.max(2, style.plateCorner - style.plateInset) : 0
    // an island `across` px thick: its corners now, from its own (free) to those it has on the plate
    function radiusOf(across) {
        const free = Math.min(style.corner, Math.floor(across / 2))
        return free + (Math.min(style.tileRadius, Math.floor(across / 2)) - free) * style.dock
    }

    // the measures every style starts from (Object.assign yours over them)
    readonly property var baseMetrics: ({ padAlong: 0, padAcross: 0, itemSpacing: 6, islandGap: 16, zoneGap: 16,
                                          insetFar: 0, insetFarRest: 0, insetNear: 0,
                                          // (these would touch their island's edges)
                                          lonePads: { "org.kde.plasma.digitalclock": 10, "org.kde.plasma.showdesktop": 5 } })
    metrics: style.baseMetrics

    readonly property RicePalette pal: style.bar ? style.bar.pal : null
    readonly property var vals: style.pal && style.pal.values ? style.pal.values : ({})
    readonly property string material: style.pal ? Prefs.material(style.pal, "taskbar") : "solid"
    readonly property bool liquid: style.material === "liquid"
    readonly property bool live: style.liquid && Shell.liveGlass(style.bar ? style.bar.screenName : "")
    readonly property bool dark: !(style.pal && style.pal.light)
    readonly property var colors: style.vals._bar || ({})
    readonly property color primary: style.pal ? style.pal.primary : "#ffffff"
    readonly property color tertiary: style.pal ? style.pal.tertiary : "#ffffff"
    readonly property color background: style.pal ? style.pal.col("background") : "#000000"
    readonly property color red: style.pal ? style.pal.col("red") : "#f38ba8"
    // the jewel's tones (atom/bar.py colors(): OKLCh jewel tones), else near enough
    readonly property color jewelA: style.colors.jewelA || C.mix(style.primary, "#000000", 0.25)
    readonly property color jewelB: style.colors.jewelB || C.mix(style.tertiary, "#000000", 0.35)
    readonly property color jewelEdge: style.colors.jewelEdge || C.mix(style.primary, "#ffffff", 0.25)
    // what the place adds: the free islands' (the wallpaper behind them, or worst case when a window is under the bar),
    // the docked bar's. A `whole` style (Full, Drawer) wears the bar's own settings until a window actually touches it.
    readonly property var strip: style.bar ? style.bar.stripInfo : null
    readonly property var freeLayer: Prefs.coat("taskbar", style.material, style.pal, !!style.bar && style.bar.overflowing ? undefined : Prefs.behindStrip(style.strip, style.pal), true)
    readonly property var freeGlass: Prefs.glass("taskbar", style.pal, true)
    readonly property var dockLayer: Prefs.dockedLayer(style.material, style.pal, style.strip, !!style.bar && style.bar.overflowing, 1)
    readonly property var dockGlass: Prefs.glass("taskbar.docked", style.pal, true)
    readonly property bool plateDocked: style.whole ? (!!style.bar && style.bar.touched) : true
    readonly property var plateLayer: style.plateDocked ? style.dockLayer : style.freeLayer
    readonly property var plateGlass: style.plateDocked ? style.dockGlass : style.freeGlass
    readonly property real plateFrost: style.plateDocked ? style.dockLayer.frost : 0

    // ---- KWin's blur: strictly governed by the chosen material (`Prefs.materialBlurs`: Blur, Sanded glass, live
    // user plugins). Clear, Solid, Satin, Aurora, and Liquid glass never ask for KWin blur, free or docked.
    readonly property bool islandsBlur: Prefs.materialBlurs(style.material)
    blurShapes: {
        const b = style.bar
        if (!b || !style.islandsBlur)
            return []
        if (style.docked) {
            const p = style.plateBody(b.width, b.height, style.plateCorner + 2)
            return [{ x: p.x, y: p.y, width: p.width, height: p.height, radius: style.plateCorner }]
        }
        const out = []
        for (const id in b.islandInfo) {
            const i = b.islandInfo[id]
            if (!i || i.shownItems < 1 || i.w <= 0 || i.h <= 0)
                continue
            const r = Math.min(style.corner, Math.floor(Math.min(i.w, i.h) / 2)), e = style.flush ? r + 2 : 0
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

    // the plate on a bar `w` x `h`: on past the screen's edge by `ext`, and past the bar's ends in the screen's corners (a
    // square plate: past both ends, so only its desktop side has a rim)
    function plateBody(w, h, ext) {
        const b = style.bar
        if (!b)
            return Qt.rect(0, 0, w, h)
        const span = b.horizontal ? b.screenSize.width : b.screenSize.height
        const at = b.horizontal ? b.origin.x : b.origin.y
        const lo = style.plateCorner <= 0 || at <= 0.5 ? ext : 0
        const hi = style.plateCorner <= 0 || at + b.length >= span - 0.5 ? ext : 0
        if (b.horizontal)
            return Qt.rect(-lo, b.edgeAtEnd ? 0 : -ext, w + lo + hi, h + ext)
        return Qt.rect(b.edgeAtEnd ? 0 : -ext, -lo, w + ext, h + lo + hi)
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

    // The plate (the docked bar, or a `whole` style's): the EXACT SAME material as the islands, plus the composable
    // docked readability layer (`style.dockLayer`) and one crisp accent hairline along its desktop-facing edge.
    backdrop: Component {
        Item {
            id: floor
            readonly property real k: style.dock
            readonly property bool bottomOrRight: !!style.bar && style.bar.edgeAtEnd
            readonly property bool horiz: !style.bar || style.bar.horizontal
            readonly property real ext: Math.round(Math.min(Math.max(1, floor.width), Math.max(1, floor.height)) * 0.5)
            readonly property real r: Math.min(style.plateCorner, floor.ext)
            readonly property rect glassBody: style.plateBody(floor.width, floor.height, floor.ext)
            // (a material's own rounded rect: it needs the screen's edge out of sight only as far as its corners reach)
            readonly property rect body: floor.r > 0 ? style.plateBody(floor.width, floor.height, Math.ceil(floor.r) + 2)
                                                     : Qt.rect(0, 0, floor.width, floor.height)
            visible: floor.k > 0.002
            opacity: floor.k
            clip: true

            // Unified Liquid Glass across the whole docked bar (extends past screen edge & ends: only desktop rim bends)
            LiquidGlass {
                visible: style.liquid && floor.visible
                anchors.fill: parent
                body: floor.glassBody
                radii: Qt.vector4d(floor.r, floor.r, floor.r, floor.r)
                restHeight: floor.horiz ? floor.height : floor.width
                material: "glass"
                dark: style.dark
                tintColor: style.plateGlass.color
                tintAmount: style.plateGlass.amount
                frost: style.plateGlass.frost + style.plateFrost
                hueColor: style.plateLayer.color
                hueAlpha: style.plateLayer.alpha
                live: style.live && visible
                backdrop: style.live ? null : wallStrip
                backdropRect: style.backdropRect
                screenPos: style.bar ? style.bar.origin : Qt.point(0, 0)
                viewport: style.screen
            }

            // Every other material (Solid, Satin, Aurora, Sanded glass, Blur, Clear, user plugins): identical shader + plate layer
            Material {
                visible: !style.liquid && floor.visible
                x: floor.body.x
                y: floor.body.y
                width: floor.body.width
                height: floor.body.height
                material: style.material
                pal: style.pal
                screenPos: style.bar ? Qt.point(style.bar.origin.x + floor.body.x, style.bar.origin.y + floor.body.y) : Qt.point(0, 0)
                screenSize: style.screen
                radius: floor.r > 0 ? floor.r : -1
                veil: 0
                sheen: 0
                tintColor: style.plateLayer.color
                tintAlpha: style.plateLayer.alpha
            }

            // the rim: all around a plate with corners...
            Rectangle {
                visible: floor.r > 0
                x: floor.body.x
                y: floor.body.y
                width: floor.body.width
                height: floor.body.height
                radius: floor.r
                color: "transparent"
                border.width: 1
                border.color: C.alpha(C.mix(style.primary, style.tertiary, 0.5), 0.34)
            }
            // ...a crisp 1 px primary -> tertiary hairline along a square one's desktop-facing edge
            Rectangle {
                visible: floor.r <= 0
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
            readonly property string st: G.state(isl.alone, isl.jewel, isl.hovered, isl.expanded, isl.attention)
            readonly property var g: G.glass(style.material, isl.st, style.docked)
            readonly property var j: G.jewel(style.material, isl.st, style.docked)
            readonly property real t: isl.info ? isl.info.t : 0
            readonly property color acc: C.mix(style.primary, style.tertiary, isl.t)
            // (eased as the bar docks)
            readonly property real r: style.radiusOf(Math.min(isl.width, isl.height))
            readonly property real shown: 1 - style.dock         // the per-island material crossfades into the docked backdrop
            // a notch: its body goes on past the screen's edge (and the corner islands' past the bar's ends), so its
            // rounded corners show only where it meets the desktop
            readonly property real ext: style.liquid ? Math.round(Math.min(isl.width, isl.height) * 0.5) : isl.r + 2
            readonly property rect nb: {
                const inset = style.islandInset
                if (inset > 0)
                    return Qt.rect(inset, inset, isl.width - 2 * inset, isl.height - 2 * inset)
                return style.flush ? isl.body(isl.ext, true) : Qt.rect(0, 0, isl.width, isl.height)
            }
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
