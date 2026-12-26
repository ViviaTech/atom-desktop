import QtQuick
import QtQuick.Layouts
import Atom
import YouFocus

// Its switch in the Control Center: a press starts and stops it, and its page has other lengths.
ControlSwitch {
    id: s
    on: Focus.running
    label: on ? Math.ceil(Focus.remains / 60) + " min left" : "Focus"
    function press() { act(on ? "focus stop" : "focus start", () => on ? Focus.stop() : Focus.start()) }

    page: Component {
        ColumnLayout {
            spacing: Math.round(8 * s.ui)
            Repeater {
                model: [15, 25, 50]
                PanelRow {
                    required property int modelData
                    pal: s.pal; ui: s.ui
                    glyph: "timer"
                    title: modelData + " minutes"
                    onClicked: { s.act("focus " + modelData, () => Focus.start(modelData)); s.back() }
                }
            }
        }
    }
}
