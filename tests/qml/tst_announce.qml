import QtQuick
import QtTest
import "../../qml/Atom/announce.js" as Say

// What the volume and brightness pop-up makes of each call of KDE's service (announce.js).
TestCase {
    name: "Announce"

    function test_the_volume() {
        compare(Say.of("volumeChanged", [0, 100]).icon, "volume_off")
        compare(Say.of("volumeChanged", [20, 100]).icon, "volume_down")
        compare(Say.of("volumeChanged", [80]).icon, "volume_up")
        compare(Say.of("volumeChanged", [80]).most, 100)
    }
    function test_louder_than_all_of_it() {
        const n = Say.of("volumeChanged", [120, 150])
        compare(Say.along(n), 0.8)
        fuzzyCompare(Say.mark(n), 2 / 3, 0.001)
        compare(Say.along(Say.of("volumeChanged", [170, 150])), 1)
        compare(Say.mark(Say.of("volumeChanged", [50, 100])), 0)
    }
    function test_a_screen_is_named_only_among_others() {
        const at = Qt.rect(0, 0, 100, 100)
        compare(Say.of("screenBrightnessChanged", [70, "x", "Left one", 0, at], false).name, "")
        const n = Say.of("screenBrightnessChanged", [70, "x", "Left one", 0, at], true)
        compare(n.name, "Left one")
        compare(n.at, at)
        compare(Say.of("brightnessChanged", [70], true).at, null)
    }
    function test_words() {
        const n = Say.of("showText", ["input-gamepad", "No game in front"])
        compare(n.text, "No game in front"); compare(n.app, "input-gamepad"); compare(n.value, -1)
        verify(Say.stay(n) > Say.stay(Say.of("volumeChanged", [10])))
        compare(Say.of("powerProfileChanged", ["balanced"]).text, "Balanced")
        compare(Say.of("powerProfileChanged", ["something-new"]).text, "something-new")
    }
    function test_what_it_does_not_know_is_kdes() { compare(Say.of("aNewOne", [1]), null) }
    function test_where_it_stands() {
        const u = n => n, at = p => Say.stand(p, 1600, 900, 300, 60, u)
        compare(at("top").x, 650); compare(at("bottom").x, 650)
        verify(at("top").y > 0 && at("top").y < 200)
        verify(at("bottom").y + 60 < 900 - 48, "clear of the taskbar")
        compare(at("side").y, 420)
        verify(at("side").x + 300 < 1600)
    }
}
