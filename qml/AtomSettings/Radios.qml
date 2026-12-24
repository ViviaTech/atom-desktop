// Wi-Fi and Bluetooth for the start page's cards: how they are, in words, and their switches (NetworkManager and BlueZ,
// through KDE's own modules, as in the Control Center). StartView loads it by itself: without those modules the cards
// only open their page.
import QtQuick
import org.kde.plasma.networkmanagement as PlasmaNM
import org.kde.bluezqt as BluezQt

QtObject {
    id: radios

    readonly property bool wifiHere: cards.wirelessDeviceAvailable === true
    readonly property bool wifiOn: enabled.wirelessEnabled === true && enabled.wirelessHwEnabled !== false
    readonly property string ssid: String(status.wifiSSID || "")
    readonly property string wifiText: wifiHere ? (!wifiOn ? "Off" : ssid || (wired ? "On · using the cable" : "Not connected")) : wired ? "Connected by cable" : "Not connected"
    readonly property bool wired: /ethernet|wired/i.test(String(icon.connectionIcon || "")) && !/disconnected|unavailable|limited-off/i.test(String(icon.connectionIcon || ""))
    function setWifi(on) { handler.enableWireless(on) }

    readonly property var bt: BluezQt.Manager
    readonly property bool btHere: !!bt && Array.prototype.slice.call(bt.adapters || []).length > 0
    readonly property bool btOn: btHere && !bt.bluetoothBlocked && bt.bluetoothOperational === true
    readonly property var linked: btOn ? Array.prototype.slice.call(bt.connectedDevices || []) : []
    readonly property string btText: !btHere ? "None on this PC" : !btOn ? "Off" : linked.length === 1 ? linked[0].name : linked.length ? linked.length + " devices connected" : "Nothing connected"
    function setBt(on) {
        bt.bluetoothBlocked = !on
        for (const a of Array.prototype.slice.call(bt.adapters || [])) a.powered = on      // (one switched off on its own)
    }

    property PlasmaNM.EnabledConnections enabled: PlasmaNM.EnabledConnections {}
    property PlasmaNM.WirelessStatus status: PlasmaNM.WirelessStatus {}
    property PlasmaNM.AvailableDevices cards: PlasmaNM.AvailableDevices {}
    property PlasmaNM.ConnectionIcon icon: PlasmaNM.ConnectionIcon {}
    property PlasmaNM.Handler handler: PlasmaNM.Handler {}
}
