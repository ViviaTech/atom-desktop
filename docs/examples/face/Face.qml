import QtQuick
import "AtomParts"      // (Atom puts it beside this file: LockFace, and more to build with)

// What a face is given, and what it can say of itself: qml/AtomLock/README.md.
LockFace {
    id: clock
    id_: "still"                                    // it stands where Still would: on the picture's calmest spot
    readonly property real size: (options.size ?? 120) * u
    readonly property var box: place ? place.box : { x: 0, y: 0, w: 0, h: 0 }
    readonly property bool toRight: !!place && place.align === "right"

    // for the desktop: where it draws at most, and the top of a digit for a figure to stand on
    bounds: roomy(Qt.rect(box.x, box.y, Math.max(box.w, size * 3), size * 1.3 + 140 * u), 20 * u)
    perch: Qt.rect(all.x + time.x, all.y + size * 0.2, time.width / 2, size * 0.7)

    Column {
        id: all
        x: clock.toRight ? clock.box.x + clock.box.w - width : clock.box.x
        y: clock.box.y + (1 - clock.eased(0, 0.8)) * 24 * clock.u          // it comes up a little as it appears
        opacity: clock.away ? clock.eased(0, 0.5) : 0                     // gone while the password is asked for
        Behavior on opacity { enabled: !clock.still && clock.come === 1; NumberAnimation { duration: 400 } }
        Text {
            id: time
            anchors.right: clock.toRight ? parent.right : undefined
            text: clock.hh + (clock.options.colon === false ? ":" : "<font color=\"" + clock.accent + "\">:</font>") + clock.mm
            textFormat: Text.StyledText
            color: clock.ink
            font { family: "Inter Display"; pixelSize: clock.size; weight: Font.Light; features: ({ "tnum": 1 }) }
        }
        Info { face: clock; toRight: clock.toRight; width: clock.size * 3 }        // the date, the weather, and what a figure has to say
    }
}
