import QtQuick

// One of its rings: four corners of a square, each two lines.
Item {
    id: mk
    property var mark: null                     // where it is: x, y, w, h, radius, opacity
    property Item look: null                    // what draws it: part, ink, line, glow ...
    readonly property real line: look ? look.line * 1.5 : 0
    readonly property real arm: Math.min(22, width / 4, height / 4)
    x: mark ? mark.x : 0
    y: mark ? mark.y : 0
    width: mark ? mark.w : 0
    height: mark ? mark.h : 0
    opacity: mark ? mark.opacity : 0
    visible: opacity > 0.003 && !!look && look.part !== "glow"          // (it has no glow)

    Repeater {
        model: 4
        Item {
            required property int index
            readonly property bool atRight: index % 2 === 1
            readonly property bool below: index > 1
            width: mk.arm; height: mk.arm
            x: atRight ? mk.width - width : 0
            y: below ? mk.height - height : 0
            Rectangle { width: parent.width; height: mk.line; radius: height / 2; y: parent.below ? parent.height - height : 0; color: mk.look ? mk.look.ink : "transparent" }
            Rectangle { height: parent.height; width: mk.line; radius: width / 2; x: parent.atRight ? parent.width - width : 0; color: mk.look ? mk.look.ink : "transparent" }
        }
    }
}
