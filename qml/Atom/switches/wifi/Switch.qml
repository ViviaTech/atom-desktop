import QtQuick
import org.kde.plasma.networkmanagement as PlasmaNM
import Atom

// Wi-Fi: its switch, the network it's on, and on its page the ones around (Networks.qml).
ControlSwitch {
    id: s
    readonly property bool card: cards.wirelessDeviceAvailable
    icon: on ? "wifi" : "wifi_off"
    sub: !card ? "No Wi-Fi card" : !radios.wirelessEnabled ? "Off" : String(status.wifiSSID || "") || "Not connected"      // (a cable has no name here)
    on: radios.wirelessEnabled && card
    settings: "kcm_networkmanagement"
    function press() { if (card) turn(!radios.wirelessEnabled); else show() }
    function turn(on) { act("wifi", () => handler.enableWireless(on), Shell.standInRadios) }

    PlasmaNM.EnabledConnections { id: radios }
    PlasmaNM.WirelessStatus { id: status }
    PlasmaNM.AvailableDevices { id: cards }
    PlasmaNM.Handler { id: handler }

    page: Component {
        Networks {
            pal: s.pal; ui: s.ui
            radio: radios.wirelessEnabled
            device: s.card
            onMore: Shell.settings(s.settings)
            onTurnOn: s.turn(true)
        }
    }
}
