import QtQuick
import Atom
import Rice
import "devices.js" as Bt

// ...in the list of outputs, where someone looks for them: a row each, that brings their sound back (panels/control/SoundPage.qml).
Column {
    id: rows
    required property RicePalette pal
    property real ui: 1
    property var busy: ({})
    property var failed: ({})
    visible: silent.list.length > 0
    spacing: Math.round(8 * ui)
    Silent { id: silent }
    function set(map, a, v) { const m = Object.assign({}, rows[map]); if (v) m[a] = v; else delete m[a]; rows[map] = m }
    Repeater {
        model: silent.list
        delegate: PanelRow {
            required property var modelData
            readonly property string a: modelData.address
            width: rows.width
            pal: rows.pal; ui: rows.ui
            glyph: Bt.glyph(modelData.icon)
            title: modelData.name
            busy: rows.busy[a] === true
            bad: !busy && rows.failed[a] === true
            sub: busy ? "Bringing its sound back…" : bad ? Bt.NOT_BACK : Bt.SILENT
            onClicked: Shell.act("control", "bt sound " + modelData.name, () => {
                const a = modelData.address
                if (rows.busy[a]) return
                rows.set("failed", a, false)
                rows.set("busy", a, true)
                silent.wake(modelData, ok => { rows.set("busy", a, false); rows.set("failed", a, !ok) })
            }, Shell.standInRadios)
        }
    }
}
