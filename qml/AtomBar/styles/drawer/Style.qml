import Rice
import AtomBar

// "Drawer": one plate in the middle of the edge, as long as its widgets need. It slides away when a window needs the
// room and comes back when the pointer touches the edge (Plasma's visibility: Dodge, or Auto hide to keep it away
// always). The style for more room (docs/taskbar/README.md decision 10).
GlassStyle {
    id: style
    whole: true
    docks: false
    packed: true
    plateCorner: style.pick("corner", { square: Tokens.radius.xs, soft: Tokens.radius.md, round: Tokens.radius.xl }, "soft")
    plateInset: 4
    readonly property real gap: style.pick("gap", { tight: 4, normal: 10, wide: 22 }, "normal")
    metrics: Object.assign({}, style.baseMetrics, { islandGap: style.gap, zoneGap: style.gap, padAlong: 2,
                                                    lonePads: { "com.viviatech.launcher": 0, "org.kde.plasma.digitalclock": 12, "org.kde.plasma.showdesktop": 6 } })
}
