import QtQuick
import "Color.js" as C

// A meter on the bar: a small ring that fills with `value` (0-100) around a glyph, no numbers (they live in its tooltip
// and its panel). The same size and weight for every meter, so they read as one row.
//
//   RingGlyph { value: 42; icon: "memory"; from: pal.primary; to: pal.secondary; ink: pal.fg; ui: pal.uiScale }
Item {
    id: rg
    property real value: 0
    property string icon: ""
    property color from: "#d0bcff"
    property color to: "#efb8c8"
    property color ink: "#ffffff"           // the screen's text colour (the ring's track is a breath of it)
    property bool asleep: false             // what it measures rests: the glyph dims
    property real ui: 1
    implicitWidth: 22 * ui
    implicitHeight: implicitWidth

    Ring {
        anchors.fill: parent
        thickness: 2.5 * rg.ui
        instant: true       // a 1.1 s sweep per update kept the panel redrawing
        value: rg.value
        from: rg.from
        to: rg.to
        track: C.alpha(rg.ink, 0.14)
        showText: false
    }
    Text {
        anchors.centerIn: parent
        text: rg.icon
        color: rg.asleep ? C.alpha(rg.from, 0.45) : rg.from
        font.family: Tokens.font.icons
        font.pixelSize: Math.round(12 * rg.ui)
    }
}
