import QtQuick
import QtTest
import "../../qml/Atom/panels/parts/hdr.js" as Hdr

// The Control Center's HDR tile & page helpers (qml/Atom/panels/parts/hdr.js), offscreen via qmltestrunner.
TestCase {
    name: "Hdr"

    readonly property var tv: ({ connector: "HDMI-A-1", id: "XMD-0030-1", name: "Xiaomi Mi TV", label: "4K TV", internal: false, tv: true, hdr: false, wcg: true })
    readonly property var desk4k: ({ connector: "DP-9", id: "AUS-2755-1", name: "ASUS VG27UQ1A", label: "4K", internal: false, tv: false, hdr: false, wcg: true })
    readonly property var third: ({ connector: "DP-1", id: "GSM-5b55-1", name: "LG 27GP950", label: "LG 4K", internal: false, tv: false, hdr: false, wcg: true })

    function test_empty_screens() {
        compare(Hdr.screens([], {}, "DP-9"), [])
        compare(Hdr.subtitle([], 1), "Off")
        compare(Hdr.togglePlan([]), null)
    }

    function test_single_hdr_screen_ordering_and_subtitle() {
        // Sole screen overall (e.g. TV focus): plain On/Off
        const alone = Hdr.screens([tv], {}, "HDMI-A-1")
        compare(alone.length, 1)
        compare(alone[0].here, true)
        compare(Hdr.subtitle(alone, 1), "Off")
        compare(Hdr.togglePlan(alone), { connectors: ["HDMI-A-1"], on: true })

        // Optimistic want overlays state cleanly
        const lit = Hdr.screens([tv], { "HDMI-A-1": true }, "HDMI-A-1")
        compare(lit[0].hdr, true)
        compare(Hdr.subtitle(lit, 1), "On")
        compare(Hdr.togglePlan(lit), { connectors: ["HDMI-A-1"], on: false })

        // Multi-screen desk where the sole HDR screen is another monitor: subtitle names it
        const other = Hdr.screens([desk4k], {}, "DP-2")
        compare(other[0].here, false)
        compare(Hdr.subtitle(other, 3), "Off · 4K")
        const otherOn = Hdr.screens([desk4k], { "DP-9": true }, "DP-2")
        compare(Hdr.subtitle(otherOn, 3), "On · 4K")
        // On that HDR monitor itself: plain On/Off
        const onIt = Hdr.screens([desk4k], { "DP-9": true }, "DP-9")
        compare(Hdr.subtitle(onIt, 3), "On")
    }

    function test_multi_hdr_screens_sort_this_screen_first_and_toggle_plan() {
        const list = Hdr.screens([desk4k, tv], {}, "HDMI-A-1")
        compare(list.map(s => s.connector), ["HDMI-A-1", "DP-9"])
        compare(list[0].here, true)
        compare(list[1].here, false)
        compare(Hdr.subtitle(list, 2), "Off")

        // All off while on an HDR screen -> turns only this screen on
        compare(Hdr.togglePlan(list), { connectors: ["HDMI-A-1"], on: true })

        // All off while on a non-HDR screen -> turns all HDR-capable screens on
        const fromSdr = Hdr.screens([desk4k, tv], {}, "DP-2")
        compare(Hdr.togglePlan(fromSdr), { connectors: ["DP-9", "HDMI-A-1"], on: true })

        // One lit -> subtitle names it, tile click turns only the lit one off
        const oneLit = Hdr.screens([desk4k, tv], { "DP-9": true }, "HDMI-A-1")
        compare(Hdr.subtitle(oneLit, 2), "4K")
        compare(Hdr.togglePlan(oneLit), { connectors: ["DP-9"], on: false })

        // Two lit -> subtitle joins labels, tile click turns both off
        const twoLit = Hdr.screens([desk4k, tv], { "DP-9": true, "HDMI-A-1": true }, "HDMI-A-1")
        compare(Hdr.subtitle(twoLit, 2), "4K TV, 4K")
        compare(Hdr.togglePlan(twoLit), { connectors: ["HDMI-A-1", "DP-9"], on: false })

        // 3+ all lit -> concise "All screens"
        const threeLit = Hdr.screens([desk4k, tv, third], { "DP-9": true, "HDMI-A-1": true, "DP-1": true }, "DP-2")
        compare(Hdr.subtitle(threeLit, 3), "All screens")
    }

    function test_row_subtitles() {
        const list = Hdr.screens([desk4k, tv], { "HDMI-A-1": true }, "HDMI-A-1")
        compare(Hdr.rowSub(list[0]), "On  ·  This screen")
        compare(Hdr.rowSub(list[1]), "Off  ·  4K")
        compare(Hdr.rowSub({ name: "4K", label: "4K", hdr: true, here: false }), "On")
    }
}
