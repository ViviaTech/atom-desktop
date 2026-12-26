import QtQuick
import QtTest
import "../../qml/Atom/switches/bt/devices.js" as Bt
import "../../qml/Atom/switches/dnd/quiet.js" as Quiet
import "../../qml/Atom/panels/control/order.js" as Order

// The Control Center's small decisions (tests/test_control_levels.py runs it with qmltestrunner): which Bluetooth devices it
// names (devices.js), until when Do Not Disturb lasts (quiet.js), and the switches' order (order.js).
TestCase {
    name: "ControlLogic"

    readonly property var headset: ({ name: "WH-1000XM5", address: "02:00:00:00:03:01", icon: "audio-headset", paired: true, connected: true })
    readonly property var pad: ({ name: "Xbox Wireless Controller", address: "02:00:00:00:03:02", icon: "input-gaming", paired: true, connected: false })
    readonly property var led: ({ name: "LED_BLE_E095", address: "02:00:00:00:03:03", icon: "preferences-system-bluetooth", paired: false, connected: true })
    readonly property var nameless: ({ name: "02-00-00-00-03-06", address: "02:00:00:00:03:06", icon: "", paired: false, connected: false })
    readonly property var buds: ({ name: "Pixel Buds", address: "02:00:00:00:03:04", icon: "audio-headset", paired: false, connected: false })

    function test_bluetooth_one_list() {
        // what's connected is on the list, paired or not, and comes first
        compare(Bt.list([pad, led, headset, buds]).map(d => d.name), ["WH-1000XM5", "LED_BLE_E095", "Xbox Wireless Controller"])
        // the tile: the thing people use, not the gadget's code beside it
        compare(Bt.summary([headset, led, pad]), "WH-1000XM5")
        compare(Bt.summary([led]), "LED_BLE_E095")
        compare(Bt.summary([pad]), "On")
        compare(Bt.summary([headset, led, Object.assign({}, pad, { connected: true })]), "3 connected")
    }
    function test_bluetooth_found() {
        compare(Bt.found([headset, nameless, led, buds]).map(d => d.name), ["Pixel Buds"])
        verify(Bt.sounds({ uuids: ["0000110b-0000-1000-8000-00805f9b34fb"] }))
        verify(!Bt.sounds({ uuids: ["0000110b-0000-1000-8000-00805f9b34fb", "0000184e-0000-1000-8000-00805f9b34fb"] }))     // (LE Audio)
        verify(!Bt.sounds({ uuids: ["00001124-0000-1000-8000-00805f9b34fb"] }) && !Bt.sounds({}))
        compare(Bt.glyph("audio-headset"), "headphones")
        compare(Bt.glyph("input-gaming"), "sports_esports")
        compare(Bt.glyph(""), "bluetooth")
    }

    function ids(now) { return Quiet.options(now).map(o => o.id) }
    function label(until, now) { return Quiet.label(until, now, d => Qt.formatTime(d, "HH:mm"), d => ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][d.getDay()]) }
    function test_quiet_choices() {
        const noon = new Date(2026, 11, 24, 12, 10), night = new Date(2026, 11, 24, 23, 30), late = new Date(2026, 11, 25, 1, 15)
        compare(ids(noon), ["hour", "evening", "morning", "forever"])
        compare(ids(night), ["hour", "morning", "forever"])           // (this evening is over)
        compare(ids(late), ["hour", "morning", "forever"])
        const until = (now, id) => Quiet.options(now).find(o => o.id === id).until
        compare(label(until(noon, "hour"), noon), "Until 13:10")
        compare(label(until(noon, "evening"), noon), "Until 18:00")
        compare(until(night, "morning").getDate(), 25)
        compare(until(late, "morning").getDate(), 25)                  // (after midnight it's this morning's)
        compare(label(until(night, "morning"), night), "Until 08:00")
        compare(label(new Date(2026, 11, 28, 8, 0), noon), "Until Mon 08:00")
        compare(label(until(noon, "forever"), noon), "Silenced")
    }
    function test_quiet_ends() {
        const now = new Date(2026, 11, 24, 12, 0)
        verify(!Quiet.on(undefined, now))
        verify(!Quiet.on(new Date(2026, 11, 24, 11, 59), now))
        verify(Quiet.on(new Date(2026, 11, 24, 12, 1), now))
        compare(label(undefined, now), "Do Not Disturb")
        // (what KDE's own applet or an older Atom wrote: years away)
        verify(Quiet.forever(new Date(2036, 11, 24), now))
    }

    readonly property var all: ["dnd", "night", "vpn", "power", "voice"]
    function test_order() {
        const at = (o, h) => Order.arrange(all, o, h).map(e => (e.shown ? "" : "-") + e.id).join(" ")
        compare(at(undefined, undefined), "dnd night vpn power voice")
        compare(at(["power", "dnd"], ["night"]), "power voice dnd -night vpn")       // (the others after what they follow by default)
        compare(at(["gone", "vpn", "vpn", "dnd", "night", "power", "voice"], ["gone"]), "vpn dnd night power voice")
        compare(at("nonsense", 3), "dnd night vpn power voice")
    }
    function test_order_changes() {
        compare(Order.move(all, "vpn", -1), ["dnd", "vpn", "night", "power", "voice"])
        compare(Order.move(all, "dnd", -1), all)
        compare(Order.move(all, "dnd", 9), ["night", "vpn", "power", "voice", "dnd"])
        compare(Order.toggle(["vpn"], "vpn", true), [])
        compare(Order.toggle(undefined, "vpn", false), ["vpn"])
        compare(Order.toggle(["vpn"], "vpn", false), ["vpn"])
    }
}
