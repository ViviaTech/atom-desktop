import Rice
import AtomBar

// "Islands": Atom's taskbar (docs/taskbar/README.md). Notches flush with the screen's edge, rounded only where they meet
// the desktop; corner islands tuck into the screen's corners; the launcher's island is the bar's one jewel. Free and
// docked share the exact same strip (insetFar 0), so what stands on the islands never jumps.
GlassStyle {
    id: style
    corner: style.pick("corner", { square: Tokens.radius.xs, soft: Tokens.radius.md, round: Tokens.radius.xl }, "soft")
    readonly property real gap: style.pick("gap", { tight: 8, normal: 16, wide: 30 }, "normal")
    metrics: Object.assign({}, style.baseMetrics, { islandGap: style.gap, zoneGap: style.gap })
}
