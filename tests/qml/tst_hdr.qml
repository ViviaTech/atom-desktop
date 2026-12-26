import QtQuick
import QtTest
import "../../qml/Atom/switches/hdr/hdr.js" as Hdr

// The Control Center's HDR tile & page helpers (qml/Atom/switches/hdr/hdr.js), offscreen via qmltestrunner.
TestCase {
    name: "Hdr"

    readonly property var tv: ({ connector: "HDMI-A-1", id: "XMD-0030-1", name: "Xiaomi Mi TV", label: "4K TV", internal: false, tv: true, hdr: false, wcg: true })
    readonly property var desk4k: ({ connector: "DP-9", id: "AUS-2755-1", name: "ASUS VG27UQ1A", label: "4K", internal: false, tv: false, hdr: false, wcg: true })

    function test_empty_screens() {
        compare(Hdr.screens([], {}, "DP-9"), [])
        compare(Hdr.togglePlan([]), null)
    }

    function test_one_screen() {
        // Sole screen overall (e.g. TV focus)
        const alone = Hdr.screens([tv], {}, "HDMI-A-1")
        compare(alone.length, 1)
        compare(alone[0].here, true)
        compare(Hdr.togglePlan(alone), { connectors: ["HDMI-A-1"], on: true })

        // Optimistic want overlays state cleanly
        const lit = Hdr.screens([tv], { "HDMI-A-1": true }, "HDMI-A-1")
        compare(lit[0].hdr, true)
        compare(Hdr.togglePlan(lit), { connectors: ["HDMI-A-1"], on: false })

        // A desk where the only HDR screen is another monitor
        const other = Hdr.screens([desk4k], {}, "DP-2")
        compare(other[0].here, false)
    }

    function test_multi_hdr_screens_sort_this_screen_first_and_toggle_plan() {
        const list = Hdr.screens([desk4k, tv], {}, "HDMI-A-1")
        compare(list.map(s => s.connector), ["HDMI-A-1", "DP-9"])
        compare(list[0].here, true)
        compare(list[1].here, false)

        // All off while on an HDR screen -> turns only this screen on
        compare(Hdr.togglePlan(list), { connectors: ["HDMI-A-1"], on: true })

        // All off while on a non-HDR screen -> turns all HDR-capable screens on
        const fromSdr = Hdr.screens([desk4k, tv], {}, "DP-2")
        compare(Hdr.togglePlan(fromSdr), { connectors: ["DP-9", "HDMI-A-1"], on: true })

        // One lit -> a click turns only that one off
        const oneLit = Hdr.screens([desk4k, tv], { "DP-9": true }, "HDMI-A-1")
        compare(Hdr.togglePlan(oneLit), { connectors: ["DP-9"], on: false })

        // Two lit -> a click turns both off
        const twoLit = Hdr.screens([desk4k, tv], { "DP-9": true, "HDMI-A-1": true }, "HDMI-A-1")
        compare(Hdr.togglePlan(twoLit), { connectors: ["HDMI-A-1", "DP-9"], on: false })
    }

    function test_row_subtitles() {
        const list = Hdr.screens([desk4k, tv], { "HDMI-A-1": true }, "HDMI-A-1")
        compare(Hdr.rowSub(list[0]), "On  ·  This screen")
        compare(Hdr.rowSub(list[1]), "Off  ·  4K")
        compare(Hdr.rowSub({ name: "4K", label: "4K", hdr: true, here: false }), "On")
    }
}
