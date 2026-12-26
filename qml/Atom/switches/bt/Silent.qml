import QtQuick
import org.kde.bluezqt as BluezQt
import org.kde.plasma.workspace.dbus as DBus
import Atom
import "devices.js" as Bt

// Headphones that are connected and make no sound. Newer ones hold two connections: a low-energy one, for the battery and the like, and
// the classic one, which carries the sound. When only the first comes back after a break, BlueZ calls them connected and there's no output
// to pick. BlueZ says which of the two is up (org.bluez.Bearer.*, 5.84 on; one that doesn't say so is taken at its word), and wake()
// connects the one that's missing.
Item {
    id: q
    visible: false
    readonly property var devices: Array.prototype.slice.call(BluezQt.Manager.devices || [])
    readonly property var worn: q.devices.filter(d => d.connected && Bt.sounds(d))
    property var off: ({})                  // address -> true: without its sound
    readonly property var list: q.worn.filter(d => q.off[d.address] === true)
    function silent(d) { return !!d && d.connected && q.off[d.address] === true }
    // done(ok) once BlueZ has answered
    function wake(d, done) {
        const r = DBus.SystemBus.asyncCall({ service: "org.bluez", path: d.ubi, iface: "org.bluez.Bearer.BREDR1", member: "Connect", arguments: [] })
        r.finished.connect(() => {
            if (Shell.debug) console.warn("ATOM control bt sound of", d.name, r.isError ? "failed" : "is back")
            done(!r.isError)
            r.destroy()
        })
    }
    Instantiator {
        model: q.worn
        delegate: DBus.Properties {
            id: classic
            required property var modelData
            readonly property string address: modelData.address
            busType: DBus.BusType.System
            service: "org.bluez"
            path: modelData.ubi
            iface: "org.bluez.Bearer.BREDR1"
            function read() {
                const no = classic.properties.Connected === false && classic.properties.Paired !== false
                if ((q.off[classic.address] === true) === no) return
                const m = Object.assign({}, q.off)
                if (no) m[classic.address] = true; else delete m[classic.address]
                q.off = m
                if (Shell.debug) console.warn("ATOM control bt", classic.modelData.name, no ? "has no sound" : "has its sound")
            }
            onRefreshed: classic.read()
            onPropertiesChanged: Qt.callLater(classic.read)
        }
    }
}
