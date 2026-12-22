import Rice
import AtomBar

// "Bubbles": every island floats a little off the screen's edge, round all around. Docked under a window they settle into
// one plate like every style of Atom's, without moving.
GlassStyle {
    id: style
    flush: false
    corner: style.pick("corner", { soft: Tokens.radius.md, pill: 99 }, "pill")
    readonly property real gap: style.pick("gap", { tight: 6, normal: 10, wide: 20 }, "normal")
    metrics: Object.assign({}, style.baseMetrics, {
        islandGap: style.gap, zoneGap: style.gap, insetFar: 2, insetFarRest: 2, insetNear: 5, padAlong: style.corner > 20 ? 8 : 2,
        lonePads: { "com.viviatech.launcher": 0, "org.kde.plasma.digitalclock": 14, "org.kde.plasma.showdesktop": 8 }
    })
}
