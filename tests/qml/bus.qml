import QtQuick
import Atom.Native

// tests/test_bus.py: Atom.Native's Bus keeps what QML sets as plain values: Peek (D-Bus) writes them as JSON, an
// equal value is no change, and QML reads them back as objects. Prints one line, BUS {json}.
Item {
    Component.onCompleted: {
        const out = {}
        let changes = 0
        Bus.stateChanged.connect(() => changes++)
        Bus.set("t", { a: [1, "x"], b: { c: true } })
        out.object = Bus.Peek("t")
        Bus.set("t", { a: [1, "x"], b: { c: true } })
        out.changes = changes
        out.back = Bus.get("t").a[1] + Bus.get("t").b.c
        Bus.set("s", "word")
        Bus.set("n", 2.5)
        Bus.set("l", ["p", 3])
        out.string = Bus.Peek("s")
        out.number = Bus.Peek("n")
        out.list = Bus.Peek("l")
        out.none = Bus.Peek("nothing")
        Bus.Post("p", '{"k": [2]}')
        out.posted = Bus.Peek("p")
        Bus.set("t", null)
        out.cleared = Bus.Peek("t")
        console.log("BUS " + JSON.stringify(out))
        Qt.quit()
    }
}
