pragma ComponentBehavior: Bound
import QtQuick
import Atom
import AtomBar
import Rice

// An answer about shape, drawn: the edge of the screen with the taskbar on it (`kind` "style": `value` a style's preview; "corner",
// "gap": one of a style's shapes; "size": how thick, 1 = normal) or the strip along the top ("strip": "pills", "line" or "off";
// "stripsize"), over the screen's own wallpaper.
Item {
    id: sk
    required property RicePalette pal
    property string kind: "style"
    property var value: null
    property real radius: 16
    readonly property real u: width / 190
    readonly property color body: C.mix(pal.surfaceLowest, pal.fg, 0.06)
    readonly property color accent: pal.primary
    readonly property bool strip: kind.startsWith("strip")

    RoundImage {
        anchors.fill: parent
        radius: sk.radius
        shadow: false
        fill: C.alpha(sk.pal.surfaceLowest, 0.7)
        source: sk.pal.wallpaper ? "file://" + sk.pal.wallpaper : ""
        sourceWidth: 420
        border: 1
        borderColor: C.alpha(sk.pal.fg, 0.12)
    }
    Item {
        anchors.fill: parent
        anchors.margins: 1
        clip: true
        Item {
            visible: sk.kind === "style"
            anchors { fill: parent; leftMargin: 12 * sk.u; rightMargin: 12 * sk.u; bottomMargin: 0 }
            StyleMini { preview: sk.kind === "style" ? sk.value : ({}); pal: ({ surfaceLowest: sk.pal.surfaceLowest, fg: sk.pal.fg, primary: sk.pal.primary }); unit: sk.u * 1.12 }
        }
        // a corner of one island, big enough to see its shape
        Rectangle {
            visible: sk.kind === "corner"
            readonly property bool pill: sk.value === "pill"
            x: 46 * sk.u; y: pill ? 66 * sk.u : 72 * sk.u
            width: 180 * sk.u; height: pill ? 52 * sk.u : 110 * sk.u
            radius: ({ square: 0, soft: 15, round: 30, pill: 26 }[sk.value] ?? 15) * sk.u
            color: sk.body
            Rectangle { x: 20 * sk.u; y: 15 * sk.u; width: 22 * sk.u; height: width; radius: 6 * sk.u; color: sk.accent }
            Rectangle { x: 52 * sk.u; y: 23 * sk.u; width: 46 * sk.u; height: 6 * sk.u; radius: height / 2; color: sk.pal.fg }
        }
        // three islands, near or far
        Row {
            visible: sk.kind === "gap"
            anchors.horizontalCenter: parent.horizontalCenter
            y: 62 * sk.u
            spacing: ({ tight: 4, normal: 12, wide: 25 }[sk.value] ?? 12) * sk.u
            Repeater {
                model: 3
                Rectangle {
                    required property int index
                    width: 40 * sk.u; height: 34 * sk.u; radius: 9 * sk.u
                    color: index === 0 ? sk.accent : sk.body
                    Rectangle { anchors.centerIn: parent; width: 14 * sk.u; height: width; radius: 4 * sk.u; color: parent.index === 0 ? sk.pal.primaryInk : sk.pal.fg; opacity: 0.9 }
                }
            }
        }
        Rectangle {
            visible: sk.kind === "size"
            readonly property real thick: 27 * sk.u * Number(sk.value || 1)
            x: 34 * sk.u; y: parent.height - thick
            width: 200 * sk.u; height: thick + radius; radius: thick * 0.28
            color: sk.body
            Row {
                x: parent.thick * 0.36; y: parent.thick * 0.24
                spacing: parent.thick * 0.34
                Repeater { model: 4; Rectangle { required property int index; width: 27 * sk.u * Number(sk.value || 1) * 0.52; height: width; radius: width * 0.28; color: index === 0 ? sk.accent : C.alpha(sk.pal.fg, 0.85) } }
            }
        }
        // the strip at rest: a pill or a line for each window, the one in use longer
        Row {
            visible: sk.strip && sk.value !== "off"
            anchors.horizontalCenter: parent.horizontalCenter
            readonly property real by: sk.kind === "stripsize" ? Number(sk.value || 1) : 1
            y: 7 * sk.u
            spacing: 6 * sk.u * by
            Repeater {
                model: 4
                Rectangle {
                    required property int index
                    readonly property real by: sk.kind === "stripsize" ? Number(sk.value || 1) : 1
                    width: (index === 1 ? 34 : 20) * sk.u * by
                    height: (sk.value === "line" ? 2.2 : 6.5) * sk.u * by; radius: height / 2
                    color: index === 1 ? sk.accent : "#ffffff"
                    border.width: sk.value === "line" ? 0 : 1; border.color: Qt.rgba(0, 0, 0, 0.25)
                }
            }
        }
    }
}
