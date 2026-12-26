import Atom

// What a switch with no file of its own is: its add-on, on or off.
ControlSwitch {
    id: s
    property var want: null                     // what was asked for, until it is so
    on: want !== null ? want : live
    busy: want !== null
    icon: on ? thing.icon : thing.off_icon || thing.icon
    function press() {
        const next = !on
        act("module " + thing.addon, () => { want = next; atom(["modules", next ? "enable" : "disable", thing.addon], () => { s.want = null }) })
    }
}
