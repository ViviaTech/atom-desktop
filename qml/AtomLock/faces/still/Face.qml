import QtQuick
import QtQuick.Effects
import "../../parts"

// Still: the desk's own clock grown, on the calmest spot of the picture (atom/lock.py says where). It comes up from the
// size it has on the desk.
LockFace {
    id: face
    id_: "still"
    readonly property var box: place ? place.box : { x: 0, y: 0, w: 0, h: 0 }
    readonly property real f: place ? place.size : 100
    readonly property bool toRight: place ? place.align === "right" : false
    readonly property bool stacked: place ? !!place.stacked : false
    readonly property bool light: !place || place.ink !== "dark"
    // the colon in the accent, where that reads on the picture
    readonly property color lit: light ? Qt.tint(ink, Qt.alpha(accent, 0.86)) : Qt.darker(accent, 1.35)
    function lum(c) { const f = v => v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b) }
    readonly property real behind: place && place.light !== undefined ? place.light : 0
    readonly property color colon: (Math.max(lum(lit), behind) + 0.05) / (Math.min(lum(lit), behind) + 0.05) >= 2.2 ? lit : ink

    bounds: place ? roomy(Qt.rect(box.x, box.y, box.w, Math.max(box.h, info.rest + info.most)), 40 * u) : Qt.rect(0, 0, width, height)
    perch: place ? Qt.rect(box.x + (stacked ? toRight ? box.w - low.implicitWidth : 0 : row.x + mins.x), box.y + (stacked ? f * 0.86 : 0),
                           stacked ? low.implicitWidth : mins.implicitWidth, f * 0.727) : Qt.rect(0, 0, 0, 0)

    component Num: Text {
        color: face.ink
        font { family: "Inter Display"; pixelSize: face.f; letterSpacing: -0.035 * face.f; features: ({ "tnum": 1 }) }
        renderType: Text.CurveRendering
    }
    Shade {
        anchors.fill: parent
        depth: !face.light || !face.place || face.desk ? 0 : Math.min(0.4, 0.12 + Math.max(0, 5 - face.place.contrast) * 0.1)
        opacity: Math.min(1, face.come * 2)
    }
    Item {
        id: clock
        x: face.box.x; y: face.box.y; width: face.box.w; height: face.box.h
        visible: face.place !== null
        opacity: face.away ? 1 : 0
        Behavior on opacity { enabled: !face.still; NumberAnimation { duration: face.away ? 900 : 400; easing.type: Easing.InOutSine } }
        layer.enabled: true
        layer.mipmap: face.small
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: face.light ? "#02080c" : "#ffffff"
            shadowOpacity: face.light ? 0.5 : 0.55
            shadowBlur: 1
            blurMax: Math.round(28 * face.u)
            shadowVerticalOffset: 2 * face.u
        }
        Item {
            id: time
            readonly property real up: face.eased(0, 0.8)
            width: parent.width
            height: face.f * (face.stacked ? 0.86 + 0.727 : 0.727)
            scale: 0.36 + 0.64 * up
            opacity: Math.min(1, face.come * 5)
            transformOrigin: face.toRight ? Item.TopRight : Item.TopLeft
            transform: Translate { y: (1 - time.up) * 36 * face.u }
            Row {
                id: row
                anchors.right: face.toRight ? parent.right : undefined
                y: face.f * 0.727 - hours.baselineOffset
                Num { id: hours; text: face.hh; font.weight: Font.Bold }
                Num { text: ":"; color: face.colon; font.weight: Font.Light; visible: !face.stacked }
                Num { id: mins; text: face.mm; font.weight: Font.ExtraLight; visible: !face.stacked }
            }
            Num {
                id: low
                visible: face.stacked
                anchors.right: face.toRight ? parent.right : undefined
                y: face.f * (0.86 + 0.727) - baselineOffset
                text: face.mm
                font.weight: Font.ExtraLight
            }
        }
        Info {
            id: info
            readonly property real up: face_.eased(0.25, 0.9)
            readonly property real rest: face_.f * (face_.stacked ? 1.86 : 1.03)
            face: face_
            y: rest + (1 - up) * 14 * face_.u
            width: parent.width
            size: face_.f * (face_.stacked ? 0.07 : 0.092)
            toRight: face_.toRight
            opacity: up
        }
    }
    readonly property var face_: face
}
