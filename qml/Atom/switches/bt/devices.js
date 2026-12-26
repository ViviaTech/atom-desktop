.pragma library
// The Bluetooth devices of the control center, one list for its tile and its page (tests/qml/tst_devices.qml).
// A device here: { name, address, icon, paired, connected } (BluezQt's own objects have these).

// a name someone could know it by: not its address, not a chip's code
function named(d) {
    const n = String(d.name || "").trim()
    return n !== "" && !/^([0-9a-f]{2}[-:_]){5}[0-9a-f]{2}$/i.test(n)
}
// a thing people use (headphones, a controller), not a gadget answering with a code (BluezQt gives those Bluetooth's own icon)
function useful(d) { return d.paired === true || (named(d) && !/^(|preferences-system-bluetooth.*)$/.test(String(d.icon || ""))) }

// connected first, then paired; within each, what people use first, by name
function list(devices) {
    return devices.filter(d => d.connected || d.paired).sort((a, b) => (b.connected ? 1 : 0) - (a.connected ? 1 : 0)
        || (useful(b) ? 1 : 0) - (useful(a) ? 1 : 0) || String(a.name).localeCompare(String(b.name)))
}
// what the tile says while Bluetooth is on
function summary(devices) {
    const on = devices.filter(d => d.connected), known = on.filter(useful)
    if (on.length === 0) return "On"
    if (known.length === 1) return String(known[0].name)
    return on.length === 1 ? String(on[0].name) : on.length + " connected"
}
// what a search found and could pair: named, not paired yet
function found(devices) {
    return devices.filter(d => !d.paired && !d.connected && named(d)).sort((a, b) => (useful(b) ? 1 : 0) - (useful(a) ? 1 : 0) || String(a.name).localeCompare(String(b.name)))
}
// it plays sound over the classic connection (A2DP, or a headset's calls), and has none of LE Audio's way to do without it
function sounds(d) {
    const has = id => Array.prototype.some.call(d.uuids || [], u => String(u).toLowerCase().indexOf("0000" + id) === 0)
    return (has("110b") || has("111e")) && !has("184e")
}
const SILENT = "Connected, but without its sound: press to bring it back", NOT_BACK = "Its sound didn't come back: turn it off and on again"
// Material Symbols for BlueZ's icon names
function glyph(icon) {
    const i = String(icon || "")
    return /headset|headphone/.test(i) ? "headphones" : /^audio/.test(i) ? "speaker" : /gaming/.test(i) ? "sports_esports" : /keyboard/.test(i) ? "keyboard"
         : /mouse/.test(i) ? "mouse" : /tablet/.test(i) ? "stylus" : /phone/.test(i) ? "smartphone" : /computer/.test(i) ? "computer" : /video|tv|display/.test(i) ? "tv"
         : /watch/.test(i) ? "watch" : /printer/.test(i) ? "print" : /camera/.test(i) ? "photo_camera" : "bluetooth"
}
