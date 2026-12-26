import QtQuick
import Atom

// KWin's blur behind the bar where its style asks (BarStyle.blurShapes: rounded rects in the bar's coordinates), on
// Plasma's panel window. `keep`: the panel window switches its own blur off whenever it re-masks itself (it has no
// Plasma background to blur), so the blur is put back at every frame it draws. Bar.qml loads this file through a
// Loader: without Atom.Native the bar loses its blur, not itself.
Item {
    id: blur
    property Bar bar: null
    WindowBlur {
        screenName: blur.bar ? blur.bar.screenName : ""
        part: "taskbar"
        at: blur.bar ? Qt.point(blur.bar.origin.x - blur.bar.scenePos.x, blur.bar.origin.y - blur.bar.scenePos.y) : Qt.point(0, 0)
        window: blur.bar ? blur.bar.win : null
        keep: true
        enabled: !!blur.bar && !!blur.bar.style && blur.bar.style.blurShapes.length > 0
        shapes: {
            const b = blur.bar
            if (!b || !b.style)
                return []
            const o = b.scenePos
            return b.style.blurShapes.map(s => ({ x: s.x + o.x, y: s.y + o.y, width: s.width, height: s.height, radius: s.radius || 0 }))
        }
    }
}
