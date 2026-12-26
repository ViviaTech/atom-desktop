pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."
import "../../panels/parts"

// A colour: none of its own, one of the wallpaper's by name (they follow it), or one of your own, made on the three sliders that open
// under it.
SettingRow {
    id: row
    readonly property bool own: String(row.is || "")[0] === "#"
    property bool open: false
    readonly property var roles: ({ surface: "Dark", accent: "Tinted dark", primary: "First accent", secondary: "Second accent", tertiary: "Third accent" })
    readonly property var picks: row.option.always ? [] : [["", row.spec.none || "None"]].concat((row.option.roles || []).map(r => [r, row.roles[r] || r]))
    readonly property color shown: row.own ? row.is : row.is ? Prefs.tintColor(row.is, row.ui.pal) : row.spec.shown || row.ui.pal.primary
    function hsl() { const col = Qt.color(row.shown); return { h: Math.max(0, col.hslHue), s: col.hslSaturation, l: col.hslLightness } }
    property var tone: ({ h: 0, s: 0, l: 0.5 })
    onShownChanged: if (!hold.running) row.tone = row.hsl()
    Component.onCompleted: row.tone = row.hsl()
    Timer { id: hold; interval: 600; onTriggered: row.tone = row.hsl() }         // (a grey has no hue: the slider keeps its place while it's moved)
    function make(k, v) { row.tone = Object.assign({}, row.tone, { [k]: v }); hold.restart(); row.give(C.hex(Qt.hsla(row.tone.h, row.tone.s, row.tone.l, 1))) }

    RowHead { id: head; row: row; now: row.own ? String(row.is).toUpperCase() : (row.picks.find(p => p[0] === row.is) || ["", ""])[1] }
    Column {
        y: head.height
        width: row.width
        spacing: row.ui.d(12)
        Flow {
            width: parent.width
            spacing: row.ui.d(10)
            Repeater {
                model: row.picks
                Press {
                    id: dot
                    required property var modelData
                    ui: row.ui
                    on: !row.own && row.is === modelData[0]
                    label: row.name + ": " + modelData[1]
                    line: modelData[0] ? modelData[1] + ". It follows the wallpaper." : row.spec.none ? row.spec.none + "." : "No colour of its own."
                    width: row.ui.d(40); height: width; radius: width / 2
                    onPressed: row.give(modelData[0])
                    Rectangle { anchors.fill: parent; radius: width / 2; color: "transparent"; border { width: dot.on ? row.ui.d(2.5) : 0; color: row.ui.lens } }
                    Rectangle {
                        anchors.centerIn: parent
                        width: row.ui.d(dot.on ? 28 : dot.lit ? 34 : 31); height: width; radius: width / 2
                        color: dot.modelData[0] ? Prefs.tintColor(dot.modelData[0], row.ui.pal) : row.spec.none && row.spec.usualColour ? row.spec.usualColour : row.ui.g1
                        border { width: 1; color: C.alpha(row.ui.ink, 0.25) }
                        Behavior on width { NumberAnimation { duration: Tokens.fast } }
                    }
                    Sym { visible: !dot.modelData[0] && !row.spec.usualColour; anchors.centerIn: parent; ui: row.ui; size: 17; text: "block"; opacity: 0.6 }
                }
            }
            Press {
                id: mine
                ui: row.ui
                on: row.own
                label: row.name + ": one of your own"
                line: "A colour of your own, whatever the wallpaper."
                width: row.ui.d(40); height: width; radius: width / 2
                onPressed: { if (!row.own) row.give(C.hex(row.shown)); row.open = !row.open || !row.own }
                Rectangle { anchors.fill: parent; radius: width / 2; color: "transparent"; border { width: mine.on ? row.ui.d(2.5) : 0; color: row.ui.lens } }
                Rectangle { anchors.centerIn: parent; width: row.ui.d(mine.on ? 28 : mine.lit ? 34 : 31); height: width; radius: width / 2; color: row.own ? row.shown : row.ui.g1; border { width: 1; color: C.alpha(row.ui.ink, 0.25) } }
                Sym { anchors.centerIn: parent; ui: row.ui; size: 17; text: row.own ? "tune" : "colorize"; color: row.own ? (C.luminance(row.shown) > 0.4 ? "#101014" : "#ffffff") : row.ui.ink }
            }
        }
        Column {
            visible: row.open && row.own
            width: parent.width
            spacing: row.ui.d(8)
            component Channel: Slide {
                id: ch
                required property string which
                width: parent.width
                height: row.ui.d(36)
                ui: row.ui
                lo: 0; hi: 1; step: 0.005
                value: row.tone[ch.which]
                now: Math.round(value * (which === "h" ? 360 : 100)) + (which === "h" ? "°" : "%")
                onMoved: v => row.make(ch.which, v)
                function at(t) { return ch.which === "h" ? Qt.hsla(t, Math.max(row.tone.s, 0.55), Math.min(0.62, Math.max(row.tone.l, 0.42)), 1) : ch.which === "s" ? Qt.hsla(row.tone.h, t, row.tone.l, 1) : Qt.hsla(row.tone.h, row.tone.s, t, 1) }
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
            Channel { which: "h"; label: "Hue"; line: "Round the wheel." }
            Channel { which: "s"; label: "Strength"; line: "From grey to full." }
            Channel { which: "l"; label: "Lightness"; line: "From black to white." }
            Field {
                id: field
                width: row.ui.d(170)
                pal: row.ui.pal; ui: row.ui.k * 1.1
                label: row.name + ", its code"
                placeholder: "#rrggbb"
                readonly property string is: row.own ? String(row.is) : ""
                onIsChanged: if (!typing) text = is
                Component.onCompleted: text = is
                onEntered: { const v = text.trim().toLowerCase().replace(/^#?/, "#"); if (/^#[0-9a-f]{6}$/.test(v)) row.give(v); else text = is }
                onCancelled: text = is
            }
        }
    }
}
