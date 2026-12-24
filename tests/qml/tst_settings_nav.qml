import QtQuick
import QtQuick.Templates as T
import QtTest
import "../../qml/AtomSettings/Nav.js" as Nav
import "../../qml/AtomSettings/skin/AtomParts/Words.js" as Words

// Atom Settings on KDE's pages (tests/test_settings_nav.py runs it, offscreen): what a button takes away, where the
// highlight starts, and how a text of KDE's reads.
Item {
    id: page
    width: 600; height: 400

    component Btn: T.Button { width: 30; height: 30; activeFocusOnTab: true }

    Column {
        Btn { id: disconnect; text: "Disconnect"; icon.name: "network-disconnect-symbolic" }
        T.ItemDelegate {
            id: row
            text: "mine.sh"; width: 500; height: 30
            Btn { id: props; x: 400; text: "See properties"; icon.name: "document-properties" }
            Btn { id: cross; x: 440; text: "Remove entry"; icon.name: "edit-delete-remove" }
        }
        Row {
            T.CheckBox { id: bare; width: 20; height: 20; indicator: Text { text: "check" } }
            Column { Text { text: "Blur" } Text { text: "Blurs what's behind" } }
        }
        T.ComboBox { id: list; model: ["one", "two"]; width: 200; height: 30 }
        T.ComboBox { id: typedList; editable: true; width: 200; height: 30 }
        T.SpinBox { id: number; editable: true; width: 200; height: 30 }
        T.RadioButton { id: speakers; text: "<html>Speakers &amp; <b>TV</b></html>"; width: 200; height: 30 }
    }

    GridView {
        id: gallery
        y: 250; width: 300; height: 100; cellWidth: 100; cellHeight: 100; model: 3; currentIndex: 1
        delegate: T.ItemDelegate {
            width: 100; height: 100; text: "card " + index
            Btn { x: 60; y: 60; text: "Preview" }
        }
    }

    function cand(item, hero) { return { item: item, target: item, isKcm: true, heroAct: hero === true } }

    TestCase {
        name: "SettingsNav"
        when: windowShown

        function test_takes_data() {
            return [
                { tag: "icon", text: "", icon: "edit-delete", is: "removes" },
                { tag: "symbolic", text: "Quitar", icon: "edit-delete-remove-symbolic", is: "removes" },
                { tag: "bin", text: "", icon: "user-trash", is: "removes" },
                { tag: "minus", text: "", icon: "list-remove", is: "removes" },
                { tag: "words", text: "&Remove", icon: "", is: "removes" },
                { tag: "reset", text: "Reset", icon: "edit-reset-symbolic", is: "resets" },
                { tag: "reset drawn as undo", text: "Reset to Default Settings", icon: "edit-undo", is: "resets" },
                { tag: "undo", text: "Undo deletion", icon: "edit-undo", is: "undoes" },
                { tag: "disconnect", text: "Disconnect", icon: "network-disconnect-symbolic", is: "undoes" },
                { tag: "a star", text: "Remove from favorites", icon: "starred-symbolic", is: "" },
                { tag: "add", text: "Add New", icon: "list-add-symbolic", is: "" },
                { tag: "removable", text: "", icon: "drive-removable-media", is: "" }
            ]
        }
        function test_takes(d) {
            compare(Nav.takesAway({ text: d.text, icon: d.icon, index: 0 }), d.is)
            cross.text = d.text; cross.icon.name = d.icon
            compare(Nav.takesAway(cross), d.is)
            cross.text = "Remove entry"; cross.icon.name = "edit-delete-remove"
        }
        function test_other_controls_take_nothing() {
            compare(Nav.takesAway(speakers), "")
            compare(Nav.takesAway(row), "")
            compare(Nav.takesAway(null), "")
        }
        function test_start() {
            const all = [cand(disconnect), cand(props), cand(cross), cand(speakers)]
            compare(Nav.entry(all, page).item, props)                       // the topmost that takes nothing away
            compare(Nav.entry([cand(cross), cand(props, true)], page).item, props)      // else an action at the top
            compare(Nav.entry([cand(cross), cand(disconnect)], page), null)             // else nothing
        }
        function test_start_on_the_option_in_use() {
            const option = (item, chosen, group) => Object.assign(cand(item), { chosen: chosen, groupTag: group })
            const others = option(speakers, true, "other")
            compare(Nav.entry([option(props, false, "mode"), option(cross, true, "mode"), others], page).item, cross)
            compare(Nav.entry([option(props, false, "mode"), option(cross, false, "mode"), others], page).item, props)
        }
        function test_a_gallerys_cards() {
            const all = Nav.collectKcmFocusables(gallery, page), card = i => all.find(c => c.item === gallery.itemAtIndex(i))
            compare(all.length, 6)                                          // (each card, and the button in it)
            compare(Nav.entry(all, page).item, gallery.currentItem)
            const right = Nav.best(card(0), all, "right", page)
            compare([right.item.text, Nav.best(right, all, "right", page).item], ["Preview", gallery.itemAtIndex(1)])
            compare(Nav.best(card(2), all, "left", page).item, gallery.itemAtIndex(1))
            compare(Nav.best(right, all, "left", page).item, gallery.itemAtIndex(0))
        }
        function test_only_fields_and_numbers_are_typed_in() {
            compare([number, typedList, list, speakers, props].map(Nav.takesTyping), [true, true, false, false, false])
        }
        function test_the_row_is_named() {
            compare(Nav.rowNameOf(cross), "mine.sh")
            compare(Nav.harvestCaption(cross).tip, "Remove entry: mine.sh")
            compare(Nav.harvestCaption(props).tip, "See properties")
            compare(Nav.harvestCaption(bare).tip, "Blur")
        }
        function test_caption_has_no_marks() { compare(Nav.harvestCaption(speakers).tip, "Speakers & TV") }
        function test_the_button_under_the_pointer() {
            const at = item => { const p = item.mapToItem(page, 15, 15); return Nav.askerAt(page, p.x, p.y) }
            compare(at(cross), cross)
            compare(at(props), null)
            compare(at(disconnect), null)
        }
        function test_words_data() {
            return [
                { tag: "a key", raw: "&Click raises", is: "Click raises" },
                { tag: "a key and an and", raw: "Mo&vement & Placement", is: "Movement & Placement" },
                { tag: "a written and", raw: "Save && close", is: "Save & close" },
                { tag: "a key after the word", raw: "ファイル(&F)", is: "ファイル" },
                { tag: "a device", raw: "<html>Speakers</html>", is: "Speakers" },
                { tag: "rich text", raw: "<b>One</b><br/>two &lt;3", is: "One two <3" },
                { tag: "less than", raw: "a < b", is: "a < b" },
                { tag: "nothing", raw: "", is: "" }
            ]
        }
        function test_words(d) {
            compare(Words.plain(d.raw), d.is)
            compare(Words.label(d.raw + ": "), d.is)
        }
    }
}
