import QtQuick
import QtTest
import Atom
import AtomBar
import Rice

// Whole-bar styles (Full, Drawer) vs island styles (Islands):
// - Full & Drawer (`whole: true`) wear `taskbar.*` (`freeLayer`/`freeGlass`, zero docked frost) when no window
//   touches them, even if `taskbar.docked.*` has an explicit override.
// - When a window touches Full (`bar.touched === true`), it switches to `dockLayer`/`dockGlass`.
// - Drawer (`docks: false`) stays on `freeLayer`/`freeGlass`.
// - Islands (`whole: false`) uses `dockLayer`/`dockGlass` when docked, which follows `taskbar.*` when
//   `taskbar.docked.*` is "auto" ("As the bar") and honors explicit overrides under `taskbar.docked.*`.
Item {
    id: root
    width: 1200; height: 60

    Item {
        id: fakeContainer
        anchors.fill: parent
        property bool appletRequestsInhibitDnD: false
        function itemFor(a) { return null }
    }
    QtObject {
        id: fakeApplet
        property int id: 99
        property int formFactor: 2
        property int location: 4
        property bool immutable: false
        property bool userConfiguring: false
        property var containment: null
        property int containmentDisplayHints: 0
        property var configuration: ({
            Style: "islands",
            StyleOptions: "{}",
            Layout: '{"version":1,"zones":{"start":[],"center":[],"end":[]},"stash":[]}',
            AppletOrder: "",
            writeConfig: () => {}
        })
        property var applets: []
        property var corona: null
        property int screen: 0
        property int status: 0
        function setStyle(name) {
            configuration = Object.assign({}, configuration, { Style: name })
        }
    }
    Bar {
        id: bar
        anchors.fill: parent
        container: fakeContainer
        applet: fakeApplet
    }

    TestCase {
        name: "AtomBarStyle"
        when: windowShown

        function cleanup() {
            Prefs.trying = null
            Windows.deskRects = []
            bar.pal.given = false
            bar.pal.values = ({})
            bar.docked = false
            bar.touched = false
            fakeApplet.setStyle("islands")
        }

        function test_whole_styles_use_bars_own_settings_when_untouched() {
            tryVerify(() => !!bar.style && bar.styleId === "islands", 3000)
            // Distinct settings on taskbar vs taskbar.docked so freeLayer != dockLayer
            Prefs.trying = {
                on: "all",
                set: {
                    "taskbar.material": "matte",
                    "taskbar.tint": "primary",
                    "taskbar.amount": 1.0,
                    "taskbar.readable": false,
                    "taskbar.docked.tint": "surface",
                    "taskbar.docked.amount": 1.0,
                    "taskbar.docked.readable": false
                }
            }
            const pri = String(Qt.color(bar.pal.primary))
            const surf = String(Qt.color(bar.pal.surfaceLowest))
            verify(pri !== surf, "palette primary and surfaceLowest must differ")

            // 1. Full style (whole: true, docks: true): untouched -> uses taskbar.* (freeLayer, primary)
            fakeApplet.setStyle("full")
            tryVerify(() => !!bar.style && bar.styleId === "full", 3000)
            compare(bar.style.whole, true)
            compare(bar.touched, false)
            compare(bar.style.plateDocked, false)
            compare(String(Qt.color(bar.style.plateLayer.color)), pri)
            fuzzyCompare(bar.style.plateLayer.alpha, 1.0, 0.01)
            compare(bar.style.plateFrost, 0)

            // When a window touches Full, plateDocked flips to true -> dockLayer (surface)
            bar.touched = true
            compare(bar.style.plateDocked, true)
            compare(String(Qt.color(bar.style.plateLayer.color)), surf)

            // When untouched again, Full returns to freeLayer (primary)
            bar.touched = false
            compare(bar.style.plateDocked, false)
            compare(String(Qt.color(bar.style.plateLayer.color)), pri)

            // Liquid glass on untouched Full: uses taskbar's own glass (no extra docked busy frost)
            Prefs.trying = {
                on: "all",
                set: {
                    "taskbar.material": "liquid",
                    "taskbar.tint": "primary",
                    "taskbar.amount": 0.9,
                    "taskbar.frost": 5,
                    "taskbar.readable": true,
                    "taskbar.docked.tint": "surface",
                    "taskbar.docked.amount": 0.4,
                    "taskbar.docked.frost": "auto",
                    "taskbar.docked.readable": true
                }
            }
            compare(String(Qt.color(bar.style.plateGlass.color)), pri)
            fuzzyCompare(bar.style.plateGlass.amount, 0.9, 0.01)
            compare(bar.style.plateGlass.frost, 5)
            compare(bar.style.plateFrost, 0)
            bar.touched = true
            compare(String(Qt.color(bar.style.plateGlass.color)), surf)
            fuzzyCompare(bar.style.plateGlass.amount, 0.4, 0.01)
            compare(bar.style.plateGlass.frost, 5)      // docked frost "auto" follows taskbar.frost (5)
            compare(bar.style.plateFrost, 0)            // explicit frost suppresses auto busy frost
            bar.touched = false

            // 2. Drawer style (whole: true, docks: false): uses taskbar.* (freeLayer, primary)
            Prefs.trying = {
                on: "all",
                set: {
                    "taskbar.material": "matte",
                    "taskbar.tint": "primary",
                    "taskbar.amount": 1.0,
                    "taskbar.readable": false,
                    "taskbar.docked.tint": "surface",
                    "taskbar.docked.amount": 1.0,
                    "taskbar.docked.readable": false
                }
            }
            fakeApplet.setStyle("drawer")
            tryVerify(() => !!bar.style && bar.styleId === "drawer", 3000)
            compare(bar.style.whole, true)
            compare(bar.style.docks, false)
            compare(bar.touched, false)
            compare(bar.style.plateDocked, false)
            compare(String(Qt.color(bar.style.plateLayer.color)), pri)

            // 3. Islands style (whole: false): docked plate wears docked override, or taskbar.* when "auto"
            fakeApplet.setStyle("islands")
            tryVerify(() => !!bar.style && bar.styleId === "islands", 3000)
            compare(bar.style.whole, false)
            bar.docked = true
            compare(bar.style.plateDocked, true)
            compare(String(Qt.color(bar.style.plateLayer.color)), surf)

            // "As the bar" ("auto") on taskbar.docked.* -> docked plate follows taskbar.* (primary)
            Prefs.trying = {
                on: "all",
                set: {
                    "taskbar.material": "matte",
                    "taskbar.tint": "primary",
                    "taskbar.amount": 1.0,
                    "taskbar.readable": false,
                    "taskbar.docked.tint": "auto",
                    "taskbar.docked.amount": "auto",
                    "taskbar.docked.readable": "auto"
                }
            }
            compare(String(Qt.color(bar.style.plateLayer.color)), pri)
            fuzzyCompare(bar.style.plateLayer.alpha, 1.0, 0.01)
        }

        function test_overflowing_free_bar_and_drawer_keep_readable_backing() {
            // Dark wallpaper where the free bar normally needs 0 readable shade
            bar.pal.given = true
            bar.pal.values = ({
                primary: "#ffe082",
                tertiary: "#7dcfff",
                surface_lowest: "#0b0c12",
                surface_high: "#20222c",
                on_surface: "#f0f2f8",
                on_surface_variant: "#b0b4c4",
                _barStrip: { bottom: { hi: 0.04, lo: 0.01, lum: 0.02, busy: 0.15 } }
            })
            Prefs.trying = {
                on: "all",
                set: {
                    "taskbar.material": "matte",
                    "taskbar.tint": "",
                    "taskbar.amount": "auto",
                    "taskbar.readable": true
                }
            }
            fakeApplet.setStyle("drawer")
            tryVerify(() => !!bar.style && bar.styleId === "drawer", 3000)
            compare(bar.style.docks, false)
            compare(bar.style.plateDocked, false)
            compare(bar.overflowing, false)
            // Over the dark wallpaper alone: no shade needed
            compare(bar.style.freeLayer.alpha, 0)
            compare(bar.style.plateLayer.alpha, 0)

            // A window slides under the Drawer (overflowing): worst-case backing -> readable shade > 0
            verify(!!bar.globalRect, "bar.globalRect must be measured")
            Windows.deskRects = [{
                x: bar.globalRect.x,
                y: bar.globalRect.y - 400,
                width: bar.globalRect.width,
                height: bar.globalRect.height + 400
            }]
            compare(bar.overflowing, true)
            verify(bar.style.freeLayer.alpha > 0.2, "Drawer over a window with readable on must get backing shade: " + bar.style.freeLayer.alpha)
            compare(bar.style.plateLayer.alpha, bar.style.freeLayer.alpha)

            // Turning readable off removes the backing shade even while overflowing
            Prefs.trying = {
                on: "all",
                set: {
                    "taskbar.material": "matte",
                    "taskbar.tint": "",
                    "taskbar.amount": "auto",
                    "taskbar.readable": false
                }
            }
            compare(bar.style.freeLayer.alpha, 0)
            compare(bar.style.plateLayer.alpha, 0)

            // Free Islands (e.g. Translucent bar that never docks) with a window under it also gets backing shade
            Prefs.trying = {
                on: "all",
                set: {
                    "taskbar.material": "matte",
                    "taskbar.tint": "",
                    "taskbar.amount": "auto",
                    "taskbar.readable": true
                }
            }
            fakeApplet.setStyle("islands")
            tryVerify(() => !!bar.style && bar.styleId === "islands", 3000)
            compare(bar.overflowing, true)
            verify(bar.style.freeLayer.alpha > 0.2, "Free islands over a window with readable on must get backing shade: " + bar.style.freeLayer.alpha)
        }
    }
}
