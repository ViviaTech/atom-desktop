import Atom
import Rice

// The battery saver (bin/battery-saver.py): only on battery, and for as long as it's on.
ControlSwitch {
    id: s
    on: !!(state.value && state.value.on)
    here: on || (Battery.unplugged && live)
    must: on
    why: "shows on battery"
    function press() { act("battery-saver", () => run(["python3", home + "/.config/plasma-rice/bin/battery-saver.py", on ? "off" : "on"])) }
    WatchedJson { id: state; path: s.home + "/.local/state/rice/battery-saver.json" }
}
