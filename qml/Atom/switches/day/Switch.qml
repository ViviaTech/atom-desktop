import QtQuick
import Atom
import Rice

// The look for the day and the one for the night (Customize > Whole look; atom/turns.py), changed by hand: only where they're chosen
// and don't change by themselves.
ControlSwitch {
    id: s
    WatchedJson { id: file; path: s.home + "/.local/state/rice/turns.json" }
    readonly property string worn: file.value && file.value.worn || ""
    property string want: ""                    // the look asked for, until it's on
    on: (want || worn) === "dark"
    busy: want !== ""
    icon: on ? "dark_mode" : "light_mode"
    label: on ? "Night" : "Day"
    here: Prefs.get("day.on") && Prefs.get("day.when") === "hand"
    why: "shows when day and night change by hand"
    function press() {
        if (busy) return
        act("day toggle", () => {
            want = on ? "light" : "dark"
            atom(["day", want], () => { s.want = "" })
        })
    }
}
