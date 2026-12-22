import QtQuick
import QtQuick.Effects
import "../../parts"

// Orbit: a ring of light with the minute's electron going round it, the time in the middle. When somebody comes it
// closes round Plasma's prompt.
LockFace {
    id: face
    id_: "orbit"
    readonly property bool light: !place || place.ink !== "dark"
    property real going: away ? 0 : 1               // on its way round the prompt
    Behavior on going { enabled: !face.still; NumberAnimation { duration: 1100; easing.type: Easing.InOutCubic } }
    readonly property real grown: eased(0, 1)

    Shade {
        anchors.fill: parent
        depth: !face.light || !face.place ? 0 : Math.min(0.4, 0.2 + Math.max(0, 4 - face.place.contrast) * 0.1)
        opacity: Math.min(1, face.come * 2)
    }
    Near { id: mask; source: face.near; small: face.small }
    ShaderEffect {
        id: ring
        visible: face.place !== null
        readonly property var p: face.place || { x: 0, y: 0, r: 1 }
        readonly property real cx: p.x + (face.width / 2 - p.x) * face.going        // (Plasma's prompt: its picture's middle)
        readonly property real cy: p.y + (face.height * 0.524 - p.y) * face.going
        readonly property real minute: face.now.getMinutes() + face.now.getSeconds() / 60
        x: cx - width / 2; y: cy - height / 2
        width: 2 * (p.r + 130 * face.u); height: width
        property real radius: p.r * (0.9 + 0.1 * face.grown) * (1 - face.going) + face.height * 0.152 * face.going
        property real at: 2 * Math.PI * (minute / 60 * face.grown - 0.11 * (1 - face.grown))
        property real u: face.u
        property real gain: (1 + 0.8 * face.going) * (face.light ? 1 : 1.9)
        property size size: Qt.size(width, height)
        property color accent: face.accent
        property color ink: face.light ? "#ffffff" : face.ink
        property real cut: mask.ready ? 1 - face.going : 0
        property var near: mask
        property vector4d part: Qt.vector4d(x / face.width, y / face.height, width / face.width, height / face.height)
        opacity: Math.min(1, face.come * 3)
        fragmentShader: Qt.resolvedUrl("../../parts/ring.frag.qsb")
    }
    Item {
        id: middle
        readonly property real r: face.place ? face.place.r : 1
        readonly property real f: r * 0.47
        readonly property real up: face.eased(0.2, 1)
        visible: face.place !== null
        x: face.place ? face.place.x - width / 2 : 0
        y: (face.place ? face.place.textY : 0) - f * 0.5 + (1 - up) * 14 * face.u
        width: r * 1.7; height: f * 1.6
        opacity: up * (1 - Math.min(1, face.going * 2.5))
        layer.enabled: true
        layer.mipmap: face.small
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: face.light ? "#02080c" : "#ffffff"
            shadowOpacity: 0.5
            shadowBlur: 1
            blurMax: Math.round(28 * face.u)
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            y: middle.f * 0.80 - hours.baselineOffset
            spacing: middle.f * 0.16
            component Num: Text {
                color: face.ink
                font { family: "Inter Display"; pixelSize: middle.f; letterSpacing: -0.05 * middle.f; features: ({ "tnum": 1 }) }
                renderType: Text.CurveRendering
            }
            Num { id: hours; text: face.hh; font.weight: Font.Bold }
            Num { text: face.mm; font.weight: Font.ExtraLight }
        }
        Info { face: face_; y: middle.f * 1.08; width: parent.width; centred: true }
    }
    readonly property var face_: face
}
