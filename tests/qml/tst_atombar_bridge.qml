import QtQuick
import QtTest
import "../../qml/AtomBar/bridge.js" as B

// Plasma's window settings as values, and the script that writes them (qml/AtomBar/bridge.js). Run by
// tests/test_atombar.py.
TestCase {
    name: "AtomBarBridge"

    function test_clean_keeps_what_plasma_takes() {
        const c = B.clean({ location: "top", thickness: 44.4, offset: "12", floating: false, opacity: "opaque",
                            hiding: "dodgewindows", screen: { x: 2226, y: 0, width: 2226, height: 1252 } })
        compare(c.bad, [])
        compare(c.ok.location, "top")
        compare(c.ok.thickness, 44)
        compare(c.ok.offset, 12)
        compare(c.ok.floating, false)
        compare(c.ok.screen, { x: 2226, y: 0, width: 2226, height: 1252 })
    }

    function test_clean_refuses_the_rest() {
        const c = B.clean({ location: "middle", thickness: 0, length: -3, floating: "yes", opacity: 1, colour: "red",
                            offset: "", screen: { x: 1 } })
        compare(c.bad.sort(), ["colour", "floating", "length", "location", "offset", "opacity", "screen", "thickness"])
        compare(Object.keys(c.ok).length, 0)
    }

    function test_script_writes_in_order() {
        const js = B.script(12, { thickness: 44, location: "top", opacity: "translucent" })
        verify(js.indexOf("panelById(12)") >= 0)
        verify(js.indexOf("p.height = 44;") > js.indexOf("p.location = \"top\";"))
        verify(js.indexOf("p.opacity = \"translucent\";") > js.indexOf("p.height = 44;"))
        verify(js.indexOf("p.screen") < 0)
        verify(js.indexOf("print('ok')") >= 0)
    }

    function test_script_finds_the_screen_by_geometry() {
        const js = B.script(3, { screen: { x: 2226, y: 0, width: 2226, height: 1252 }, location: "left" })
        verify(js.indexOf("g.x == 2226 && g.y == 0 && g.width == 2226 && g.height == 1252") >= 0)
        verify(js.indexOf("p.screen = s;") < js.indexOf("p.location"))
        verify(js.indexOf("print('no screen')") >= 0)
    }

    function test_script_runs() {
        // the script as Plasma's engine would run it, against a stand-in scripting API
        const panel = {}
        const out = []
        const run = new Function("panelById", "screenCount", "screenGeometry", "print",
                                 B.script(7, { screen: { x: 10, y: 0, width: 100, height: 50 }, thickness: 40, floating: true }))
        run(id => id === 7 ? panel : null, 2, i => [{ x: 0, y: 0, width: 10, height: 50 }, { x: 10, y: 0, width: 100, height: 50 }][i],
            s => out.push(s))
        compare(out, ["ok"])
        compare(panel.screen, 1)
        compare(panel.height, 40)
        compare(panel.floating, true)
        out.length = 0
        new Function("panelById", "print", B.script(8, { thickness: 40 }))(() => null, s => out.push(s))
        compare(out, ["gone"])
    }

    function test_names_of_plasmas_numbers() {
        compare(B.locationName(3), "top")
        compare(B.locationName(6), "right")
        compare(B.alignmentName(1), "left")
        compare(B.alignmentName(0x84), "center")
        compare(B.alignmentName(2), "right")
        compare(B.lengthModeName(2), "custom")
        compare(B.hidingName(3), "windowsgobelow")
        compare(B.opacityName(1), "opaque")
    }

    function test_widgets_off_for_good() {
        const s = B.removeScript(3, [12, "14", 0, -2, "x"])
        verify(s.indexOf("panelById(3)") >= 0)
        verify(s.indexOf("[12,14]") >= 0)
    }
}
