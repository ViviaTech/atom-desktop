import QtQuick

// The root of a bar style's Style.qml (docs/taskbar/README.md 4.3; the full contract goes in styles/README.md).
// A style gives the bar its measures and draws it; the bar does everything else (structure, widgets, layout).
//
//   import AtomBar
//   BarStyle {
//       id: style
//       metrics: ({ islandGap: 16, insetFar: 6 })
//       surface: Component { IslandSurface { bar: style.bar; ... } }      // one per island, under its widgets
//   }
//
// Inputs, set by the bar: `bar` (the Bar: its edge, thickness, length, palette `pal`, `origin` on the screen,
// `islandInfo`, islandHovered / islandExpanded / islandAttention(id), `editing`, `docked` (a window touches the bar or
// is maximized on its screen, as Plasma's Opacity setting asks; it holds while the launcher has the screen) and
// `dock` (0 free .. 1 docked, eased over 260 ms: blend looks on it)...) and `options` (this bar's
// StyleOptions, a JSON object; the keys are the style's own).
// Outputs:
//   metrics    measures over the bar's defaults (Bar.defaultMetrics), in logical px:
//                padAlong     inside an island, before its first widget and after its last (an island's own
//                             `pad` prop wins)
//                lonePads     {plugin id: padAlong} for a widget alone in its island (KDE's clock: 10)
//                padAcross    across the bar, on each side of widgets that can't fill the area (no CanFillArea)
//                itemSpacing  between the widgets of one island
//                islandGap    between islands
//                zoneGap      between the start, centre and end zones
//                insetFar     between the islands and the bar's side away from the screen's edge
//                insetFarRest insetFar in the bar's resting look (not docked): what widgets size their content
//                             off, so docking only re-centres them (Rice BarContext.restReach; default insetFar)
//                insetNear    between the islands and the screen's edge (0 = flush: a notch)
//   backdrop   one per bar, under everything (a full taskbar's strip, a docked floor); fills the bar
//   surface    one per island that shows, under its widgets; its root has `required property string islandId`
//   overlay    one per bar, over the widgets; fills the bar
//   blurShapes where KWin blurs what lies behind the bar: [{x, y, width, height, radius}] in the bar's coordinates
//              (the panel window's blur, kept on through Plasma's own resets; parts outside the window are cut)
// Any of the three may be null. Motion stays calm: critically damped springs (Rice Spring), never sudden.
Item {
    id: style
    visible: false
    property Bar bar: null
    property var options: ({})
    property var metrics: ({})
    property Component backdrop: null
    property Component surface: null
    property Component overlay: null
    property var blurShapes: []
}
