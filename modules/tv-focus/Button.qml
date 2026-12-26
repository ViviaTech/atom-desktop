import Atom
import Rice

// Only the TV lit, on or off: there while it's on, or while a TV is and it would change something, as its switch.
BarButton {
    id: b
    present: focus.on || focus.ready
    lit: focus.on
    tip: focus.on ? "Only " + focus.name + " is lit. Click for the other screens" : "Only the TV stays lit, the desk's windows wait"
    onClicked: {
        const want = !focus.on
        if (b.dry) console.warn("ATOM tv-focus run", want ? "on" : "off")
        else sh.exec("tvfocus", focus.program.concat(want ? "on" : "off"))
    }
    Focus { id: focus }
    RiceShell { id: sh }
}
