import QtQuick
import org.kde.bluezqt as BluezQt
import Atom
import "devices.js" as Bt

// Bluetooth: its switch, what's connected, and on its page every device (Devices.qml).
ControlSwitch {
    id: s
    readonly property var bt: BluezQt.Manager
    readonly property var devices: Array.prototype.slice.call(bt.devices || [])      // (a QML list: as an array)
    on: bt.bluetoothOperational
    icon: !on ? "bluetooth_disabled" : devices.some(d => d.connected) ? "bluetooth_connected" : "bluetooth"
    sub: on ? silent.list.length ? silent.list[0].name + ", no sound" : Bt.summary(devices) : "Off"
    Silent { id: silent }
    settings: "kcm_bluetooth"
    function press() { turn(!on) }
    function turn(on) {
        act("bluetooth " + (on ? "on" : "off"), () => {
            bt.bluetoothBlocked = !on
            for (const a of Array.prototype.slice.call(bt.adapters || [])) a.powered = on      // (one switched off on its own)
        })
    }
    page: Component { Devices { pal: s.pal; ui: s.ui; onTurnOn: s.turn(true) } }
}
