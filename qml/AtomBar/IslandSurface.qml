import QtQuick

// A convenient root for a style's per-island surface (BarStyle.surface): it sits on its island's rect and knows the
// island's states and which way the screen's edge is.
//   surface: Component { IslandSurface { bar: style.bar; Rectangle { anchors.fill: parent } } }
Item {
    id: surface
    required property string islandId
    property Bar bar: null

    // the bar's islandInfo entry: {id, zone, order, count, t, x, y, w, h, atStart, atEnd, cornerStart, cornerEnd,
    // items, shownItems, props} (atStart / atEnd: it touches the bar's low end (x or y = 0) / its high end;
    // cornerStart / cornerEnd: and that end is in the screen's corner)
    readonly property var info: surface.bar ? (surface.bar.islandInfo[surface.islandId] || null) : null
    readonly property var props: surface.info ? surface.info.props : ({})
    readonly property bool alone: !!surface.info && surface.info.shownItems === 1
    readonly property bool hovered: !!surface.bar && surface.bar.islandHovered(surface.islandId)
    readonly property bool expanded: !!surface.bar && surface.bar.islandExpanded(surface.islandId)
    readonly property bool attention: !!surface.bar && surface.bar.islandAttention(surface.islandId)

    x: surface.info ? surface.info.x : 0
    y: surface.info ? surface.info.y : 0
    width: surface.info ? surface.info.w : 0
    height: surface.info ? surface.info.h : 0

    // where it is on its screen (materials cut their piece of the screen's field from this)
    readonly property point screenPos: surface.bar ? Qt.point(surface.bar.origin.x + surface.x, surface.bar.origin.y + surface.y)
                                                   : Qt.point(surface.x, surface.y)
    // one step toward the screen's edge
    readonly property point edgeDir: !surface.bar ? Qt.point(0, 1)
        : surface.bar.horizontal ? Qt.point(0, surface.bar.edgeAtEnd ? 1 : -1)
        : Qt.point(surface.bar.edgeAtEnd ? 1 : -1, 0)

    // The island's rect (its own coordinates) reaching `ext` px on past the screen's edge, and with `corners`, past
    // the bar's ends where it touches them in the screen's corners: a notch's body, whose corners there are off screen.
    function body(ext, corners) {
        let x = 0, y = 0, w = surface.width, h = surface.height
        const b = surface.bar, i = surface.info
        if (!b || !i)
            return Qt.rect(x, y, w, h)
        if (b.horizontal) {
            if (b.edgeAtEnd) h += ext; else { y -= ext; h += ext }
            if (corners && i.cornerStart) { x -= ext; w += ext }
            if (corners && i.cornerEnd) w += ext
        } else {
            if (b.edgeAtEnd) w += ext; else { x -= ext; w += ext }
            if (corners && i.cornerStart) { y -= ext; h += ext }
            if (corners && i.cornerEnd) h += ext
        }
        return Qt.rect(x, y, w, h)
    }
}
