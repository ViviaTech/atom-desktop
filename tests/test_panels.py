"""The panels and the Control Center's switches Atom comes with: what their addon.json says holds with what's there. What opens them, their
keys, the search and `atom open` all go by that alone. (Those of the examples: test_addons.py; pressed for real: tools/nested/test-control.sh.)"""
import re
import sys
import unittest
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from atom import addons, keys, util  # noqa: E402

OWN = [a for a in addons.every() if a.own]


def of(kind):
    return [(a, t) for a in OWN for t in a.of(kind)]


def root(f):
    """What a QML file's root is."""
    text = re.sub(r"/\*.*?\*/|//[^\n]*", "", f.read_text(), flags=re.S)
    return re.search(r"^([\w.]+)\s*\{", text, re.M)[1]


class Declared(unittest.TestCase):
    def test_a_panel_has_what_the_search_and_the_keys_show_of_it(self):
        for a, t in of("panel"):
            with self.subTest(t.key):
                self.assertTrue(t.name and t.line.endswith("."), t.line)
                self.assertTrue(t.icon)
                self.assertTrue(t.file or a.of("bar") or t.key == "stats", "nothing draws it")

    def test_every_file_starts_from_what_it_should(self):
        for _, t in of("panel"):
            if t.file:
                self.assertIn(root(t.file), ("SheetPanel", "SheetContent"), t.file)
        for _, t in of("switch"):
            if t.file:
                self.assertEqual(root(t.file), "ControlSwitch", t.file)

    def test_no_two_ask_for_the_same_key(self):
        asked = Counter(t["keys"] for _, t in of("panel") if t["keys"])
        self.assertEqual([k for k, n in asked.items() if n > 1], [])
        self.assertEqual({t.key: t["keys"] for a, t in of("panel") if a.always and t["keys"]},
                         {"control": "Meta+S", "notifications": "Meta+N", "calendar": "Meta+C", "clipboard": "Meta+V"})      # (README.md says these)

    def test_kdes_shortcuts_call_each_by_one_name(self):
        """An action's name is what KDE keeps its key under: another one, and the person's key is lost."""
        names = {t.key: keys._action(t) for _, t in of("panel") if not t["inner"]}
        self.assertEqual(names["control"], ("atom_desktop", "control-center"))
        self.assertEqual(len(set(names.values())), len(names))

    def test_a_buttons_panel_is_there(self):
        there = {t.key for _, t in of("panel")} | {"launcher", "power", "customize"}
        self.assertEqual([t.key for _, t in of("button") if t["panel"] and t["panel"] not in there], [])

    def test_every_folder_of_them_is_an_add_on(self):
        for top, kind in (("panels", "panel"), ("switches", "switch")):
            folders = {d.name for d in (util.ROOT / "qml/Atom" / top).iterdir() if d.is_dir() and d.name != "parts"}
            self.assertEqual(folders, {a.folder.name for a, _ in of(kind) if a.folder.parent.name == top})


if __name__ == "__main__":
    unittest.main()
