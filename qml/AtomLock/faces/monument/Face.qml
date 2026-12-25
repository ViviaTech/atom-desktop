import QtQuick
import "../../parts"

// Monument: the time as wide as the screen, thinning out downward, with the wallpaper's foreground in front of it.
// Where the digits go, and which plane of the picture they stand on: atom/lock.py.
LockFace {
    id: face
    id_: "monument"
    readonly property var cells: place ? place.digits : []
    readonly property rect block: {                 // the digits' room, with some below for them to come up from
        if (cells.length < 4) return Qt.rect(0, 0, 0, 0)
        const x0 = Math.min(...cells.map(c => c[0])), y0 = Math.min(...cells.map(c => c[1]))
        const x1 = Math.max(...cells.map(c => c[0] + c[2])), y1 = Math.max(...cells.map(c => c[1] + c[3]))
        const m = place.size * 0.04
        return Qt.rect(x0 - m, y0 - m, x1 - x0 + 2 * m, y1 - y0 + 2 * m + rise)
    }
    readonly property real rise: place ? place.size * 0.18 : 0
    readonly property bool light: !place || place.ink !== "dark"
    readonly property rect dateRoom: {
        const a = place ? place.date : null, high = Math.max(a ? a.h : 0, info.most)
        return a ? Qt.rect(a.x, a.bottom ? a.y + a.h - high : a.y, a.w, high) : Qt.rect(0, 0, 0, 0)
    }
    bounds: place ? roomy(both(block, dateRoom), 24 * u) : Qt.rect(0, 0, width, height)
    perch: cells.length < 4 ? Qt.rect(0, 0, 0, 0) : Qt.rect(cells[3][0], cells[3][1], cells[3][2], cells[3][3])

    Shade {
        anchors.fill: parent
        depth: !face.light || !face.place || face.desk ? 0 : Math.min(0.5, 0.26 + Math.max(0, 3 - face.place.contrast) * 0.14)
        opacity: Math.min(1, face.come * 2)
    }
    Item {
        id: shown
        anchors.fill: parent
        opacity: face.away ? 1 : 0
        Behavior on opacity { enabled: !face.still; NumberAnimation { duration: face.away ? 900 : 400; easing.type: Easing.InOutSine } }
        Item {
            id: digits
            x: face.block.x; y: face.block.y; width: face.block.width; height: face.block.height
            visible: false
            layer.enabled: true
            layer.mipmap: face.small
            layer.smooth: true
            Repeater {
                model: face.cells.length
                Digit {
                    required property int index
                    readonly property var cell: face.cells[index]
                    readonly property real up: face.eased(index < 2 ? 0 : 0.08, index < 2 ? 0.92 : 1)
                    x: cell[0] - face.block.x
                    y: cell[1] - face.block.y + (1 - up) * face.rise
                    width: cell[2]; height: cell[3]
                    opacity: Math.min(1, up * 1.4)
                    size: face.place.size
                    weight: index < 2 ? Font.ExtraBold : Font.ExtraLight
                    value: (face.hh + face.mm).charAt(index)
                    still: face.still
                }
            }
        }
        Near { id: mask; source: face.near; small: face.small }
        ShaderEffect {
            anchors.fill: digits
            visible: digits.width > 0
            property var source: digits
            property var near: mask
            property real cut: mask.ready ? 1 : 0
            property color ink: face.ink
            // (the less it stands out there, the less it thins out)
            property real thin: face.place ? Math.max(0.3, Math.min(0.62, 0.62 - (face.place.contrast - (face.light ? 1.6 : 4)) * (face.light ? 0.2 : 0.08))) : 0.3
            readonly property real m: face.place ? face.place.size * 0.04 : 0
            property point fall: Qt.point(m / Math.max(1, height), (height - m - face.rise) / Math.max(1, height))
            property vector4d part: Qt.vector4d(x / face.width, y / face.height, width / face.width, height / face.height)
            fragmentShader: Qt.resolvedUrl("../../parts/cut.frag.qsb")
        }
        Info {
            id: info
            shaded: face_.desk
            readonly property var at: face.place ? face.place.date : null
            readonly property real up: face.eased(0.35, 1)
            face: face_
            visible: at !== null
            x: at ? at.x : 0
            width: at ? at.w : 0
            y: (at ? at.bottom ? at.y + at.h - height : at.y : 0) + (1 - up) * 14 * face_.u
            opacity: up
            toRight: at ? at.align === "right" : false
            ink: face_.inkFor(at ? at.ink : "light")
        }
    }
    readonly property var face_: face
}
