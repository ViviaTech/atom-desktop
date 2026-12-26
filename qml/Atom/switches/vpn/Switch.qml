import QtQuick
import QtQuick.Layouts
import org.kde.plasma.networkmanagement as PlasmaNM
import Atom

// The VPNs set up here, WireGuard ones too: with one, it's that; with several, a press on "none is on" asks which.
ControlSwitch {
    id: s
    property var all: []                        // [{ name, path, dev, spec, on, busy }]
    readonly property var used: all.filter(v => v.on || v.busy)
    icon: "vpn_key"
    label: used.length === 1 ? used[0].name : used.length ? used.length + " VPNs" : all.length === 1 ? all[0].name : "VPN"
    on: used.length > 0
    busy: used.some(v => v.busy)
    here: all.length > 0
    why: "shows once one is set up"
    settings: "kcm_networkmanagement"
    function press() {
        if (used.length) used.forEach(flip)
        else if (all.length === 1) flip(all[0])
        else show()
    }
    function flip(v) {
        if (v.on || v.busy) act("vpn off " + v.name, () => handler.deactivateConnection(v.path, v.dev), Shell.standInRadios)
        else act("vpn on " + v.name, () => handler.activateConnection(v.path, v.dev, v.spec), Shell.standInRadios)
    }

    PlasmaNM.Handler { id: handler }
    Instantiator {
        id: rows
        model: PlasmaNM.NetworkModel {}
        delegate: QtObject {
            required property var model
            readonly property bool vpn: model.Type === PlasmaNM.Enums.Vpn || model.Type === 19      // (NetworkManagerQt's WireGuard: the enum here stops before)
            readonly property string key: vpn ? [model.ConnectionPath, model.Name, model.ConnectionState, model.DevicePath].join("|") : ""
            onKeyChanged: Qt.callLater(s.read)
        }
        onObjectAdded: Qt.callLater(s.read)
        onObjectRemoved: Qt.callLater(s.read)
    }
    function read() {
        const out = []
        for (let i = 0; i < rows.count; i++) {
            const o = rows.objectAt(i), m = o ? o.model : null
            if (!o || !o.vpn || !m.ConnectionPath) continue
            const st = m.ConnectionState
            out.push({ name: String(m.ItemUniqueName || m.Name), path: m.ConnectionPath, dev: String(m.DevicePath || ""), spec: String(m.SpecificPath || ""),
                       on: st === PlasmaNM.Enums.Activated, busy: st === PlasmaNM.Enums.Activating })
        }
        out.sort((p, q) => p.name.localeCompare(q.name))
        if (JSON.stringify(out) !== JSON.stringify(all)) all = out
    }

    page: all.length > 1 ? list : null
    Component {
        id: list
        ColumnLayout {
            spacing: Math.round(8 * s.ui)
            Repeater {
                model: s.all.map(v => v.path)
                delegate: PanelRow {
                    required property string modelData
                    readonly property var v: s.all.find(x => x.path === modelData) || ({ name: "", on: false, busy: false })
                    pal: s.pal; ui: s.ui
                    glyph: "vpn_key"
                    title: v.name
                    sub: v.on ? "Connected" : v.busy ? "Connecting…" : "Not connected"
                    on: v.on
                    onClicked: s.flip(v)
                }
            }
        }
    }
}
