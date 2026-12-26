import QtQuick
import Rice

// A colour made by hand: round the wheel, from grey to full, and (`lightness`) from dark to bright, each on a slider that shows where it goes.
Column {
    id: mix
    required property Ui ui
    property color shown                        // the colour as it is
    property bool lightness: true
    property bool busy: hold.running            // a hand is on it
    property var tone: ({ h: 0, s: 0, l: 0.5 })
    signal made(string hex)
    spacing: ui.d(18)
    onShownChanged: if (!hold.running) mix.tone = mix.hsl()
    Component.onCompleted: mix.tone = mix.hsl()
    function hsl() { const col = Qt.color(mix.shown); return { h: Math.max(0, col.hslHue), s: col.hslSaturation, l: col.hslLightness } }
    Timer { id: hold; interval: 700; onTriggered: mix.tone = mix.hsl() }         // (a grey has no hue: the slider keeps its place while it's moved)
    function make(k, v) { mix.tone = Object.assign({}, mix.tone, { [k]: v }); hold.restart(); mix.made(C.hex(Qt.hsla(mix.tone.h, mix.tone.s, mix.tone.l, 1))) }

    component Channel: Column {
        id: chan
        required property string which
        property string name
        property string line
        width: mix.width
        spacing: mix.ui.d(8)
        Item {
            width: parent.width; height: mix.ui.d(20)
            Label { ui: mix.ui; weight: Font.DemiBold; text: chan.name; anchors.verticalCenter: parent.verticalCenter }
            Label { ui: mix.ui; dim: true; text: ch.now; anchors { right: parent.right; verticalCenter: parent.verticalCenter } }
        }
        Slide {
            id: ch
            width: parent.width
            ui: mix.ui
            lo: 0; hi: 1; step: 0.005
            label: chan.name; line: chan.line
            value: mix.tone[chan.which]
            now: Math.round(value * (chan.which === "h" ? 360 : 100)) + (chan.which === "h" ? "°" : "%")
            onMoved: v => mix.make(chan.which, v)
            function at(t) { return chan.which === "h" ? Qt.hsla(t, Math.max(mix.tone.s, 0.55), Math.min(0.62, Math.max(mix.tone.l, 0.42)), 1) : chan.which === "s" ? Qt.hsla(mix.tone.h, t, mix.tone.l, 1) : Qt.hsla(mix.tone.h, mix.tone.s, t, 1) }
            track: Rectangle {
                radius: ch.radius
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: ch.at(0) }
                    GradientStop { position: 1 / 6; color: ch.at(1 / 6) }
                    GradientStop { position: 2 / 6; color: ch.at(2 / 6) }
                    GradientStop { position: 3 / 6; color: ch.at(3 / 6) }
                    GradientStop { position: 4 / 6; color: ch.at(4 / 6) }
                    GradientStop { position: 5 / 6; color: ch.at(5 / 6) }
                    GradientStop { position: 1; color: ch.at(1) }
                }
            }
        }
    }
    Channel { which: "h"; name: "Hue"; line: "Round the wheel." }
    Channel { which: "s"; name: "Strength"; line: "From grey to full." }
    Channel { visible: mix.lightness; which: "l"; name: "Light"; line: "From dark to bright." }
}
