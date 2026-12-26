import QtQuick
import QtQuick.Layouts
import org.kde.bluezqt as BluezQt
import Atom
import Rice
import "devices.js" as Bt

// The control center's Bluetooth page: what's connected first, then what's paired (devices.js: the same list its tile counts); a
// press connects or disconnects, or brings back the sound of headphones that lost it (Silent.qml). "Add a device" searches right here: a press pairs and connects what it finds. What a device asks
// for while pairing (a code to confirm or type) is KDE's own pairing agent's window.
ColumnLayout {
    id: bp
    required property RicePalette pal
    property real ui: 1
    readonly property var bt: BluezQt.Manager
    readonly property bool on: bt.bluetoothOperational
    readonly property bool adapter: (bt.adapters || []).length > 0
    readonly property var devices: Array.prototype.slice.call(bt.devices || [])      // a QML list: as an array
    readonly property var known: Bt.list(devices)
    Silent { id: silent }
    signal turnOn()
    function u(n) { return Math.round(n * ui) }
    spacing: u(8)

    property bool searching: false
    property bool searched: false
    property var busy: ({})                 // address -> what it's doing
    property var failed: ({})               // address -> what went wrong
    readonly property var found: searched ? Bt.found(devices) : []
    onOnChanged: if (!on) { searching = false; searched = false }
    Component.onDestruction: stop()
    function act(what, fn) { Shell.act("control", what, fn, Shell.standInRadios) }
    function search() {
        const a = bt.usableAdapter
        searched = true
        act("bt search", () => { if (a) { a.startDiscovery(); bp.searching = true; enough.restart() } })
    }
    function stop() {
        enough.stop()
        if (!searching) return
        searching = false
        const a = bt.usableAdapter
        if (a && a.discovering) act("bt search over", () => a.stopDiscovery())
    }
    Timer { id: enough; interval: 60000; onTriggered: bp.stop() }        // (searching slows Bluetooth's sound down)
    function set(map, address, v) { const m = Object.assign({}, bp[map]); if (v) m[address] = v; else delete m[address]; bp[map] = m }

    function flip(d) {
        const a = d.address
        if (busy[a]) return
        set("failed", a, "")
        if (silent.silent(d)) {
            act("bt sound " + d.name, () => {
                bp.set("busy", a, "Bringing its sound back…")
                silent.wake(d, ok => { bp.set("busy", a, ""); if (!ok) bp.set("failed", a, Bt.NOT_BACK) })
            })
            return
        }
        act("bt " + (d.connected ? "leave " : "use ") + d.name, () => {
            const off = d.connected
            bp.set("busy", a, off ? "Disconnecting…" : "Connecting…")
            const c = off ? d.disconnectFromDevice() : d.connectToDevice()
            c.finished.connect(call => { bp.set("busy", a, ""); if (call.error && !off) bp.set("failed", a, "Couldn't connect: is it on, and near?") })
        })
    }
    function pair(d) {
        const a = d.address
        if (busy[a]) return
        set("failed", a, "")
        act("bt pair " + d.name, () => {
            bp.set("busy", a, "Pairing…")
            const p = d.pair()
            p.finished.connect(call => {
                if (call.error) { bp.set("busy", a, ""); bp.set("failed", a, "Couldn't pair: is it in pairing mode?"); if (Shell.debug) console.warn("ATOM control bt failed", d.name, call.errorText); return }
                d.trusted = true            // (it connects by itself from now on)
                bp.set("busy", a, "Connecting…")
                const c = d.connectToDevice()
                c.finished.connect(() => { bp.set("busy", a, ""); if (Shell.debug) console.warn("ATOM control bt paired", d.name) })
            })
        })
    }

    component Note: Text {
        Layout.fillWidth: true
        Layout.margins: bp.u(6)
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        color: bp.pal.fgSmall
        font.family: Tokens.font.ui
        font.pixelSize: bp.u(13)
    }
    ColumnLayout {
        visible: !bp.on
        Layout.fillWidth: true
        Layout.topMargin: bp.u(10); Layout.bottomMargin: bp.u(6)
        spacing: bp.u(8)
        Note { text: bp.adapter ? "Bluetooth is off" : "This computer has no Bluetooth" }
        PanelButton { Layout.alignment: Qt.AlignHCenter; visible: bp.adapter; pal: bp.pal; ui: bp.ui; text: "Turn on"; strong: true; onClicked: bp.turnOn() }
    }
    Note { visible: bp.on && bp.known.length === 0 && !bp.searched; text: "Nothing paired yet" }
    Repeater {
        model: bp.on ? bp.known : []
        delegate: PanelRow {
            required property var modelData
            readonly property string a: modelData.address
            readonly property bool quiet_: silent.silent(modelData)
            pal: bp.pal; ui: bp.ui
            glyph: Bt.glyph(modelData.icon)
            title: modelData.name
            busy: !!bp.busy[a]
            bad: !busy && !!bp.failed[a] && (!modelData.connected || quiet_)
            sub: bp.busy[a] || (bad ? bp.failed[a] : quiet_ ? Bt.SILENT : modelData.connected ? "Connected" + (modelData.battery ? "  ·  " + modelData.battery.percentage + "%" : "") : "Not connected")
            on: modelData.connected && !quiet_
            onClicked: bp.flip(modelData)
        }
    }
    // the way to a new one, then what it finds
    PanelRow {
        visible: bp.on
        pal: bp.pal; ui: bp.ui
        quiet: true
        busy: bp.searching
        glyph: bp.searched ? "refresh" : "add"
        title: bp.searching ? "Looking for devices…" : bp.searched ? "Search again" : "Add a device"
        sub: bp.searching ? "Put yours in pairing mode" : bp.searched && bp.found.length === 0 ? "Nothing new nearby" : ""
        onClicked: bp.searching ? bp.stop() : bp.search()
    }
    Repeater {
        model: bp.on ? bp.found : []
        delegate: PanelRow {
            required property var modelData
            readonly property string a: modelData.address
            pal: bp.pal; ui: bp.ui
            glyph: Bt.glyph(modelData.icon)
            busy: !!bp.busy[a]
            title: modelData.name
            bad: !busy && !!bp.failed[a]
            sub: bp.busy[a] || bp.failed[a] || "New: press to pair"
            onClicked: bp.pair(modelData)
        }
    }
}
