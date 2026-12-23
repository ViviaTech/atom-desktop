import QtQuick
import QtQuick.Shapes

// A faint glow of the screen's colours across the top of a sheet: a pool of the primary on the
// left, the tertiary on the right, so every popup carries a breath of its wallpaper. `drift` (0 -> 1)
// slides the pools in from the sides as the popup opens; nothing moves after that.
// Size it like the surface it lights, corners (`radius`) included: the pools reach past its sides, so its
// edge is where they end. Never the size of something laid out inside that surface: they'd show its box.
Shape {
    id: au
    property RicePalette ricePalette
    property real radius: 0
    // fainter where the mood barely glows (void), fuller on neon
    property real strength: 0.13 * (ricePalette ? Math.max(0.25, ricePalette.glow) : 1)
    property real drift: 1
    preferredRendererType: Shape.CurveRenderer

    // a pool of light on the top edge, `cx` of the way across: a circle squashed to an ellipse
    component Pool: ShapePath {
        id: pool
        property color tint
        property real cx: 0.5
        strokeWidth: -1
        strokeColor: "transparent"
        fillTransform: PlanarTransform.fromAffineMatrix(1, 0, 0, 0.38, au.width * pool.cx, 0)
        fillGradient: RadialGradient {
            centerX: 0; centerY: 0; centerRadius: Math.max(1, au.width * 0.45)
            focalX: 0; focalY: 0
            GradientStop { position: 0; color: Qt.rgba(pool.tint.r, pool.tint.g, pool.tint.b, au.strength) }
            GradientStop { position: 0.5; color: Qt.rgba(pool.tint.r, pool.tint.g, pool.tint.b, au.strength * 0.35) }
            GradientStop { position: 1; color: "transparent" }
        }
        PathRectangle { width: au.width; height: au.height; radius: au.radius }
    }
    Pool { tint: au.ricePalette ? au.ricePalette.primary : "white"; cx: 0.18 - 0.08 * (1 - au.drift) }
    Pool { tint: au.ricePalette ? au.ricePalette.tertiary : "white"; cx: 0.86 + 0.08 * (1 - au.drift) }
}
