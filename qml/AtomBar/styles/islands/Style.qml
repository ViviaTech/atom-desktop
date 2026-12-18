pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Window
import Rice
import Atom
import Atom.Native
import AtomBar
import "look.js" as Look

// "Islands": Atom's taskbar as it has been (docs/taskbar/README.md; LEDGER P1.6). Obsidian glass notches flush with
// the screen's edge, rounded only where they meet the desktop; the islands that touch the bar's ends tuck into the
// screen's corners; the island whose role is "jewel" (the launcher's) is the bar's one jewel. Each island wears the
// screen's taskbar material (atom/materials.py) as LiquidBar drew it: Liquid glass lenses (the jewel in tinted
// glass, live over windows when KWin's atom_glass is there), or the screen's field cut to the island. Over it, what
// Panel Colorizer drew: a faint body, the outline that lights up for hover (lone widgets only), an open popup and
// attention, the drop shadow and the glows (look.js holds the numbers). Docked (Bar.docked: a window touches the bar or
// is maximized on its screen) the islands flatten into a floor across the whole bar with one hairline along its top:
// the material fades, corners square off, outlines, sheen and shadows go; the jewel keeps its fill; the top inset
// goes, so the widgets get the bar's whole thickness. Everything eases on Bar.dock (260 ms).
BarStyle {
    id: style
    readonly property bool docked: !!style.bar && style.bar.docked
    readonly property real dock: style.bar ? style.bar.dock : 0
    metrics: ({ padAlong: 0, padAcross: 0, itemSpacing: 6, islandGap: 16, zoneGap: 16, insetFar: style.docked ? 0 : 6, insetFarRest: 6, insetNear: 0,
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

    // ---- KWin's blur: docked, the whole floor; free, the islands of a material that lets it through (Blur, user
    // materials of the "live" kind). Each island's body runs on past the window (its rounded corners on the screen's
    // edge, and past the bar's ends for the corner islands, are cut away with it).
    readonly property bool islandsBlur: Prefs.materialBlurs(style.material)
    blurShapes: {
        const b = style.bar
        if (!b)
            return []
        if (style.docked)
            return [{ x: 0, y: 0, width: b.width, height: b.height, radius: 0 }]
        if (!style.islandsBlur)
            return []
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
    // and as far above it as a rim's mirror looks), mipmapped: the glass reads it blurred by mip level (LiquidBar's)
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

    // the docked floor: the bar's whole strip in the palette's `_floor` (atom/panel.py floor(): the same glass the
    // shell's FloorWindow keeps on a docked screen the islands left), a hairline in the accents' middle along the
    // side away from the screen's edge and a white sheen just inside it
    backdrop: Component {
        Item {
            id: floor
            readonly property var f: style.vals._floor || ({})
            readonly property real k: style.dock
            readonly property bool bottomOrRight: !!style.bar && style.bar.edgeAtEnd
            readonly property bool horiz: !style.bar || style.bar.horizontal
            visible: floor.k > 0.002
            Rectangle {
                anchors.fill: parent
                color: C.alpha(floor.f.color || C.mix(style.background, "#ffffff", 0.03), (floor.f.alpha ?? 0.86) * floor.k)
            }
            Repeater {
                model: [[0, floor.f.edge || C.mix(style.primary, style.tertiary, 0.5), floor.f.edgeAlpha ?? 0.34],
                        [1, "#ffffff", floor.f.sheen ?? 0.06]]
                delegate: Rectangle {
                    required property var modelData
                    readonly property real at: floor.bottomOrRight ? modelData[0] : (floor.horiz ? floor.height : floor.width) - 1 - modelData[0]
                    x: floor.horiz ? 0 : at
                    y: floor.horiz ? at : 0
                    width: floor.horiz ? floor.width : 1
                    height: floor.horiz ? 1 : floor.height
                    color: C.alpha(modelData[1], modelData[2] * floor.k)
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
            readonly property real keep: Look.keep(style.material)
            readonly property real t: isl.info ? isl.info.t : 0
            readonly property color acc: C.mix(style.primary, style.tertiary, isl.t)
            // docked: square (eased)
            readonly property real r: Math.min(style.radius, Math.floor(Math.min(isl.width, isl.height) / 2)) * (1 - style.dock)
            readonly property real shown: 1 - style.dock         // the material's share of the look
            // a notch: its body goes on past the screen's edge (and the corner islands' past the bar's ends), so its
            // rounded corners show only where it meets the desktop
            readonly property real ext: style.liquid ? Math.round(Math.min(isl.width, isl.height) * 0.5) : isl.r + 2
            readonly property rect nb: isl.body(isl.ext, true)
            readonly property real barLength: Math.max(1, isl.bar ? isl.bar.length : 1)
            readonly property real alongStart: isl.bar && isl.bar.horizontal ? isl.x + isl.nb.x : isl.y + isl.nb.y
            readonly property real alongEnd: isl.alongStart + (isl.bar && isl.bar.horizontal ? isl.nb.width : isl.nb.height)

            // the drop shadow (glass over a drawn field) or the state's glow; Liquid glass casts its own shadow
            RectangularShadow {
                readonly property var glow: isl.jewel ? [14, 3, isl.j.glow] : isl.g.glow
                readonly property real shade: isl.g.shade ? isl.g.shade[style.dark ? 0 : 1] : 0
                x: isl.nb.x
                y: isl.nb.y
                width: isl.nb.width
                height: isl.nb.height
                radius: isl.r
                blur: glow ? glow[0] : 12
                offset: Qt.vector2d(isl.edgeDir.x * (glow ? glow[1] : 4), isl.edgeDir.y * (glow ? glow[1] : 4))
                color: glow ? C.alpha(isl.jewel ? style.primary : isl.g.red ? style.red : isl.acc, glow[2])
                            : C.alpha("#000000", style.liquid ? 0 : shade)
                Behavior on color { ColorAnimation { duration: Tokens.ms(220); easing.type: Easing.OutCubic } }
            }

            // the material: Liquid glass lenses (the jewel tinted)...
            LiquidGlass {
                visible: style.liquid && isl.shown > 0.002
                opacity: isl.shown
                anchors.fill: parent
                body: isl.nb
                radii: Qt.vector4d(isl.r, isl.r, isl.r, isl.r)
                restHeight: style.bar && style.bar.horizontal ? isl.height : isl.width
                material: isl.jewel ? "tinted" : "lens"
                dark: style.dark
                tintColor: isl.jewel ? style.primary : (style.dark ? "#000000" : "#ffffff")
                pageColor: style.pal ? style.pal.surfaceLowest : "#000000"
                live: style.live && visible
                backdrop: style.live ? null : wallStrip
                backdropRect: style.backdropRect
                screenPos: isl.screenPos
                viewport: style.screen
            }
            // ...or the screen's field cut to the island, with a light along it and a rim running primary -> tertiary
            // across the bar (Blur, "clear": the veil over KWin's blur, blurShapes)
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
                veil: Prefs.surfaceVeil(style.material)
                sheen: (style.pal && style.pal.light ? 0.16 : 0.07) + (style.material === "clear" ? isl.g.sheen - 0.07 : 0)
                rimA: C.mix(style.primary, style.tertiary, Math.max(0, Math.min(1, isl.alongStart / isl.barLength)))
                rimB: C.mix(style.primary, style.tertiary, Math.max(0, Math.min(1, isl.alongEnd / isl.barLength)))
                rimAlpha: style.material === "clear" ? isl.g.edge : 0.26
            }

            // the body Colorizer laid over the material: faint at rest, brighter for the states
            Rectangle {
                visible: !isl.jewel && (style.material !== "clear" || style.docked)
                x: isl.nb.x
                y: isl.nb.y
                width: isl.nb.width
                height: isl.nb.height
                radius: isl.r
                color: C.alpha(C.mix(C.mix(style.background, "#ffffff", 0.02 + isl.g.lift), isl.acc, 0.03),
                               Math.min(1, isl.g.fill * (style.docked ? 1 : isl.keep)))
                Behavior on color { ColorAnimation { duration: Tokens.ms(220); easing.type: Easing.OutCubic } }
            }

            // the jewel: a primary -> tertiary jewel-tone fill (faint over the tinted glass), lit from its start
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

            // the outline: the island's accent (attention: red), the jewel's own edge
            Rectangle {
                x: isl.nb.x
                y: isl.nb.y
                width: isl.nb.width
                height: isl.nb.height
                radius: isl.r
                color: "transparent"
                border.width: 1
                border.color: isl.jewel ? C.alpha(style.jewelEdge, isl.j.edge)
                            : C.alpha(isl.g.red ? style.red : isl.acc, style.material === "clear" ? 0 : isl.g.edge)
                Behavior on border.color { ColorAnimation { duration: Tokens.ms(220); easing.type: Easing.OutCubic } }
            }
        }
    }
}
