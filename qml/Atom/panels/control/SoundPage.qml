import QtQuick
import QtQuick.Layouts
import org.kde.plasma.private.volume as Vol
import Atom
import Rice
import "../parts"

// The sound devices: where it plays, then where it listens, and how much the microphone takes in.
ColumnLayout {
    id: page
    required property RicePalette pal
    required property Item of                   // (Sound.qml: their names, and how levels are set)
    property real ui: 1
    property Item focusItem: null
    function u(n) { return Math.round(n * ui) }
    spacing: u(8)

    component Caption: Text {
        Layout.topMargin: page.u(6)
        Layout.leftMargin: page.u(4)
        color: page.pal.fgDim
        font.family: Tokens.font.ui
        font.weight: Font.DemiBold
        font.pixelSize: page.u(11)
        font.capitalization: Font.AllUppercase
        font.letterSpacing: 0.6
    }
    component Device: PanelRow {
        required property var model
        property bool real: !!po && po.name !== "auto_null"
        property string kind: ""
        property string now: ""                 // what's said under the one in use
        readonly property var po: model.PulseObject
        visible: real
        Layout.preferredHeight: real ? implicitHeight : 0
        pal: page.pal; ui: page.ui
        title: page.of.devName(po)
        sub: po && po.default ? now : page.of.portName(po)
        on: !!po && po.default
        onClicked: if (po) Shell.act("control", kind + " " + po.name, () => po.default = true)
    }
    Caption { text: "Output" }
    Repeater {
        model: Vol.SinkModel {}
        delegate: Device { kind: "output"; now: "Playing here"; glyph: page.of.formIcon(po) }
    }
    // (headphones that are connected but lost their sound aren't an output: a way to bring them back. Nothing where there's no Bluetooth)
    Loader {
        id: silent
        Layout.fillWidth: true
        visible: !!item && item.visible
        Component.onCompleted: setSource(Qt.resolvedUrl("../../switches/bt/SilentRows.qml"), { pal: Qt.binding(() => page.pal), ui: Qt.binding(() => page.ui) })
    }
    Caption { text: "Input" }
    Repeater {
        model: Vol.SourceModel {}
        delegate: Device {
            // (a monitor is an output's copy, not a microphone)
            real: !!po && po.name !== "auto_null" && !/\.monitor$/.test(po.name) && String((po.properties || {})["device.class"] || "") !== "monitor"
            kind: "input"; now: "Listening here"; glyph: "mic"
        }
    }
    Level {     // (the main page has one only while something listens)
        id: mic
        readonly property var source: page.of.source
        visible: !!source
        Layout.fillWidth: true
        pal: page.pal; ui: page.ui
        focused: page.focusItem === mic
        icon: !source || source.muted ? "mic_off" : "mic"
        label: "Microphone level"
        sub: source && source.muted ? "muted" : ""
        value: source ? source.volume / page.of.normal : 0
        max: page.of.maxVol; step: page.of.step
        dim: !!source && source.muted
        writable: !!source && source.volumeWritable !== false
        onMoved: v => page.of.setVol(source, v)
        onIconClicked: if (source) page.of.setMute(source, !source.muted)
    }
}
