import QtQuick
import QtQuick.Effects
import Rice

// The shade behind a widget's words where the wallpaper is too busy to read on: the screen's frosted wallpaper, tinted away from the
// ink, in the words' own outline and feathered: a haze, never a card.
//
// For each row a pill just past it that reaches down to the bottom of the words, so the outline only steps in going up (no empty
// corner by a short row, no lone core under a long one); all of them together blurred as far as the room round them goes (`room`).
// A row's part fades with the row.
Item {
    id: haze
    required property var desk
    required property var rows              // [{ x, y, width, height, opacity }], in here
    property point origin: Qt.point(0, 0)
    property bool dark: false               // dark ink: a light haze
    property real room: 40                  // from the words to where this ends; its last pixels stay clear
    readonly property real feather: Math.max(6, Math.min(64, Math.round(room * 0.62)))
    readonly property real past: Math.max(2, room - feather - 2)

    Item {
        id: pills
        anchors.fill: parent
        visible: false
        Repeater {
            model: haze.rows.length
            Rectangle {
                required property int index
                readonly property var r: haze.rows[index] || ({ x: 0, y: 0, width: 0, height: 0, opacity: 0 })
                readonly property real x0: Math.max(haze.feather + 2, r.x - haze.past)
                readonly property real y0: Math.max(haze.feather + 2, r.y - haze.past)
                readonly property real x1: Math.min(haze.width - haze.feather - 2, r.x + r.width + haze.past)
                readonly property real y1: Math.min(haze.height - haze.feather - 2, haze.past
                                                    + haze.rows.reduce((low, o) => o.y >= r.y && o.width >= 1 ? Math.max(low, o.y + o.height) : low, 0))
                opacity: r.opacity
                x: x0; y: y0
                width: Math.max(0, x1 - x0); height: Math.max(0, y1 - y0)
                radius: Math.min(width, height, haze.rows.length > 1 ? width : 2 * haze.past + 60) / 2
                color: "white"
            }
        }
    }
    MultiEffect {
        id: soft
        anchors.fill: parent
        visible: false
        source: pills
        autoPaddingEnabled: false
        blurEnabled: true
        blur: 1.0
        blurMax: haze.feather
        blurMultiplier: 0.6
    }
    ShaderEffectSource { id: shape; sourceItem: soft; hideSource: true; visible: false }
    Item {
        id: frosted
        anchors.fill: parent
        visible: false
        Wall { id: wall; desk: haze.desk; origin: haze.origin }
        Rectangle {             // tinted away from the ink: the words get their contrast back
            anchors.fill: parent
            color: !haze.desk.pal ? "transparent" : haze.dark ? C.mix("#ffffff", haze.desk.pal.primary, 0.06) : C.mix(Tokens.neutral.dark, haze.desk.pal.primary, 0.08)
            opacity: haze.dark ? 0.34 : 0.38
        }
    }
    MultiEffect {
        anchors.fill: parent
        visible: wall.frost !== ""
        source: frosted
        maskEnabled: true
        maskSource: shape
        maskThresholdMin: 0.5           // (with the full spread: the mask's alpha, smoothly; at 0 everything passes)
        maskSpreadAtMin: 1.0
    }
}
