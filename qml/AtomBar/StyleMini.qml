import QtQuick
import Rice

// A bar style in small, for its card (the taskbar editor's Style tab, the Theme page's Taskbar): islands along the
// bottom, the launcher's jewel at the start, on a plate where the style has one. It draws what its addon.json's `preview`
// says: island (corner), lift, plate, packed (only as long as its islands), corner (the plate's). Its parent is the
// picture it stands in; `unit` is its scale.
Item {
    id: mini
    property var preview: ({})
    property var pal: ({})                      // a screen's colours: surfaceLowest, fg, primary
    property real unit: 1
    readonly property var p: mini.preview || {}
    readonly property bool plate: mini.p.plate === true
    readonly property bool short: mini.p.packed === true
    readonly property real gap: 4 * mini.unit
    readonly property color body: C.mix(mini.pal.surfaceLowest || "#101014", mini.pal.fg || "#ffffff", 0.34)    // (it has to show on any wallpaper)
    readonly property var sizes: mini.short ? [12, 24, 26, 18] : [12, 30, 0, 34, 24, 16]
    readonly property real used: mini.sizes.reduce((s, n) => s + n * mini.unit, 0) + (mini.sizes.length - 1) * mini.gap
    readonly property real side: (mini.p.lift ?? 0) * mini.unit         // (off the edge: off the corners too)
    width: !parent ? 0 : mini.short ? mini.used + 6 * mini.unit : parent.width - 2 * mini.side
    height: 13 * mini.unit
    x: parent ? (parent.width - width) / 2 : 0
    y: parent ? parent.height - height - (mini.p.lift ?? 0) * mini.unit : 0
    Rectangle {
        visible: mini.plate
        width: parent.width
        height: parent.height + radius
        radius: (mini.p.corner ?? 0) * mini.unit
        color: mini.body
    }
    Row {
        x: mini.short ? 3 * mini.unit : 0
        spacing: mini.gap
        Repeater {
            model: mini.sizes
            delegate: Rectangle {
                required property int modelData
                required property int index
                width: modelData > 0 ? modelData * mini.unit : Math.max(0, mini.width - mini.used)
                height: (mini.plate ? 9 : 11) * mini.unit
                y: mini.height - height - (mini.plate ? 2 * mini.unit : 0)
                radius: Math.min(height / 2, (mini.p.island ?? 4) * mini.unit)
                color: modelData === 0 ? "transparent" : index === 0 ? (mini.pal.primary || "#888888")
                     : mini.plate ? C.alpha(mini.pal.fg || "#ffffff", 0.28) : mini.body
            }
        }
    }
}
