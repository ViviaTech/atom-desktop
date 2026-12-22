import AtomBar

// "Full": the taskbar as one plate from end to end, all the time; the groups of widgets sit on it.
GlassStyle {
    id: style
    whole: true
    readonly property real gap: style.pick("gap", { tight: 6, normal: 14, wide: 28 }, "normal")
    metrics: Object.assign({}, style.baseMetrics, { islandGap: style.gap, zoneGap: style.gap })
}
