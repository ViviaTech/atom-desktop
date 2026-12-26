import Rice
import AtomBar

// GlassStyle draws the islands in the taskbar's material and does the rest: a style on it only says its shapes. What else
// one can say, and starting from nothing: qml/AtomBar/styles/README.md.
GlassStyle {
    id: style
    flush: false                                                        // lifted off the screen's edge
    corner: style.pick("corner", { square: 2, soft: Tokens.radius.sm }, "square")
    readonly property real gap: style.pick("gap", { tight: 4, normal: 10, wide: 20 }, "tight")
    metrics: Object.assign({}, style.baseMetrics, { islandGap: style.gap, zoneGap: style.gap, insetFar: 2, insetFarRest: 2, insetNear: 5 })
}
