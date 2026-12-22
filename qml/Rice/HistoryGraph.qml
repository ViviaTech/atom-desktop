import QtQuick
import "Color.js" as C

// What something did over the last while: a line per series, soft light falling under it, a dot at its end (now).
// Every series holds up to `samples` values, the newest last: a shorter one starts further right.
//
//   HistoryGraph { samples: 90; ceiling: 100; ink: pal.fg; lines: [{ points: [...], a: pal.primary, b: pal.secondary }] }
Canvas {
    id: graph
    property var lines: []
    property int samples: 90
    property real ceiling: 100              // the value at the graph's upper edge
    property color ink: "#ffffff"           // the faint quarter lines
    implicitHeight: 84
    onLinesChanged: requestPaint()
    onCeilingChanged: requestPaint()
    onInkChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    onPaint: {
        const ctx = getContext("2d")
        ctx.reset()
        // faint quarter lines, so the height reads as a share of the top
        ctx.strokeStyle = C.alpha(graph.ink, 0.06)
        ctx.lineWidth = 1
        for (const q of [0.25, 0.5, 0.75]) {
            const at = Math.round(height * q) + 0.5
            ctx.beginPath(); ctx.moveTo(0, at); ctx.lineTo(width, at); ctx.stroke()
        }
        for (const l of graph.lines) {
            const d = l.points || [], n = graph.samples
            if (d.length < 2) continue
            const x = i => width * (i + n - d.length) / (n - 1)
            const y = v => 2 + (height - 4) * (1 - Math.max(0, Math.min(1, v / Math.max(1e-9, graph.ceiling))))
            const along = ctx.createLinearGradient(0, 0, width, 0)
            along.addColorStop(0, C.alpha(l.a, 0.9))
            along.addColorStop(1, l.b)
            const fall = ctx.createLinearGradient(0, 0, 0, height)
            fall.addColorStop(0, C.alpha(C.mix(l.a, l.b, 0.5), 0.34))
            fall.addColorStop(1, C.alpha(C.mix(l.a, l.b, 0.5), 0))
            ctx.beginPath()
            ctx.moveTo(x(0), height)
            for (let i = 0; i < d.length; i++) ctx.lineTo(x(i), y(d[i]))
            ctx.lineTo(x(d.length - 1), height)
            ctx.closePath()
            ctx.fillStyle = fall
            ctx.fill()
            ctx.beginPath()
            for (let i = 0; i < d.length; i++) i ? ctx.lineTo(x(i), y(d[i])) : ctx.moveTo(x(i), y(d[i]))
            ctx.lineWidth = 2
            ctx.lineJoin = "round"
            ctx.strokeStyle = along
            ctx.stroke()
            // now: a dot at the end of the line
            ctx.beginPath()
            ctx.arc(x(d.length - 1), y(d[d.length - 1]), 3, 0, 2 * Math.PI)
            ctx.fillStyle = l.b
            ctx.fill()
        }
    }
}
