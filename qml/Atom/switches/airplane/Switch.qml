import org.kde.plasma.networkmanagement as PlasmaNM
import Atom

ControlSwitch {
    on: PlasmaNM.Configuration.airplaneModeEnabled === true
    icon: on ? "flight" : "airplanemode_inactive"
    here: on || (Battery.here && cards.wirelessDeviceAvailable)
    why: "shows on laptops"
    function press() {
        const want = !on
        act("airplane " + (want ? "on" : "off"), () => { radios.enableAirplaneMode(want); PlasmaNM.Configuration.airplaneModeEnabled = want })
    }
    PlasmaNM.AvailableDevices { id: cards }
    PlasmaNM.Handler { id: radios }
}
