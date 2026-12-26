import org.kde.plasma.private.batterymonitor as Batt
import Atom

// The power profile: each press is the next one.
ControlSwitch {
    readonly property var all: [{ id: "power-saver", name: "Power saver", icon: "eco" }, { id: "balanced", name: "Balanced", icon: "balance" }, { id: "performance", name: "Performance", icon: "speed" }]
    readonly property var there: { const has = (profiles.profiles || []).map(p => p.Profile || p.profile || p); return all.filter(p => has.indexOf(p.id) >= 0) }
    readonly property string now: profiles.activeProfile || "balanced"
    readonly property var shown: all.find(p => p.id === now) || { id: now, name: now, icon: "balance" }
    icon: shown.icon
    label: shown.name
    on: now !== "balanced"
    here: there.length > 0
    why: "not on this computer"
    function press() {
        const next = there[(there.findIndex(p => p.id === now) + 1) % there.length]
        if (next) act("profile " + next.id, () => profiles.setProfile(next.id))
    }
    Batt.PowerProfilesControl { id: profiles; isSilent: true }
}
