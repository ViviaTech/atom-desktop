import Atom

ControlSwitch {
    on: focus.on
    here: focus.on || (focus.ready && live)
    must: focus.on
    why: "shows with a TV plugged in"
    function enter() { if (!Shell.debug) run(focus.program.concat("probe")) }       // (it writes the real file)
    function press() {
        const want = !on
        Shell.close()                           // (the screens rearrange under the panel: it's out of the way first)
        act("tv-focus " + (want ? "on" : "off"), () => run(focus.program.concat(want ? "on" : "off")))
    }
    Focus { id: focus }
}
