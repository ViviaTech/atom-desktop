"""Bar buttons (atom/buttons.py, plasmoids/com.viviatech.button): what Atom and the modules declare, what's said about a
wrong one, and a button keeping which one it is through templates and Plasma's scripts (tests/test_bar.py's stand-in)."""
import json
import sys
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "tests"))
import added  # noqa: E402
import test_bar  # noqa: E402
from atom import addons, bar, buttons, modules, widgets  # noqa: E402
from atom.addons.format import Bad, parse  # noqa: E402


class Declared(unittest.TestCase):
    def setUp(self):
        self.every = addons.things("button")

    def test_all_are_whole_and_named_once(self):
        for t in self.every:
            self.assertTrue(t.name and t.icon and t.line, t)
            if t["run"] and t["run"][0].startswith("/"):
                self.assertTrue(Path(t["run"][0]).exists(), t["run"][0])
        self.assertEqual(len({t.key for t in self.every}), len(self.every))

    def test_the_rooms_lights(self):
        t = addons.thing("button", "room/lights")
        self.assertEqual((t.addon.id, t["panel"], t.file.parts[-2:]), ("room", "room", ("buttons", "Room.qml")))

    def test_panels_are_the_shells(self):
        shell = (ROOT / "qml/Atom/Shell.qml").read_text()
        for t in self.every:
            if t["panel"] and t.addon.tier == "native":
                self.assertIn(f"        {t['panel']}: Qt.resolvedUrl(", shell, t.key)

    def test_live_files_are_bar_buttons(self):
        for t in self.every:
            if t.file:
                self.assertRegex(t.file.read_text(), r"(?m)^BarButton \{", t.key)

    def test_what_one_does(self):
        home = added.home(self)
        d = added.make(home / "it", "marta.mine", [{"kind": "button", "id": "go", "run": ["bin/go", "now"]}, {"kind": "button", "id": "on", "toggle": True},
                                                  {"kind": "button", "id": "look", "name": "Look", "file": "Light.qml", "panel": "mine"}],
                       {"Light.qml": "BarButton {}", "bin/go": ""})
        go, on, look = added.add(d).of("button")
        self.assertEqual([t.key for t in (go, on, look)], ["marta.mine/go", "marta.mine/on", "marta.mine/look"])
        self.assertEqual(go["run"], [str(go.addon.folder / "bin/go"), "now"])
        self.assertEqual((on["toggle"], look.name, look.file.name), (True, "Look", "Light.qml"))

    def test_wrong_ones_are_said(self):
        home = added.home(self)
        for i, (one, says) in enumerate(((("x"), "should be an object"), ({"id": "Big Name", "toggle": True}, "id: should be"), ({"panel": "a", "run": ["b"]}, "one thing"),
                                         ({}, "needs a"), ({"run": "rm -rf"}, "a list of words"), ({"file": "No.qml"}, "there's no file No.qml"), ({"run": ["../out"]}, "own folder"))):
            d = added.make(home / str(i), "marta.mine", [])
            raw = json.loads((d / "addon.json").read_text())
            raw["brings"] = [{"kind": "button"} | one if isinstance(one, dict) else one]
            with self.assertRaises(Bad) as e:
                parse(raw, d)
            self.assertIn(says, str(e.exception))


class Shelf(unittest.TestCase):
    def shelf(self, cfg):
        with mock.patch.object(widgets.util, "settings", return_value=cfg), \
             mock.patch.object(modules, "detected", lambda a: a.id != "room"):
            return {w["id"]: w for w in widgets._buttons()}

    def test_a_row_each(self):
        off = self.shelf({"modules": {"tv_focus": {"mode": "off"}}, "features": {"tv_focus": "off"}})
        self.assertEqual(off["com.viviatech.button#atom/clipboard"]["group"], "button")
        self.assertFalse(off["com.viviatech.button#tv_focus/focus"]["enabled"])
        self.assertNotIn("com.viviatech.button#room/lights", off)       # (no lights here: nothing to turn on)

    def test_names(self):
        self.assertEqual(buttons.key("com.viviatech.button#room/lights"), "room/lights")
        self.assertEqual(buttons.key("com.viviatech.clock"), "")
        self.assertEqual(buttons.named("com.viviatech.button", "a/b"), "com.viviatech.button#a/b")
        self.assertEqual(buttons.named("com.viviatech.clock", "a/b"), "com.viviatech.clock")


@unittest.skipUnless(test_bar.QML6, "needs qml6 (qt6-declarative)")
class Scripts(unittest.TestCase):
    ROOM, CLIP = "com.viviatech.button#room/lights", "com.viviatech.button#atom/clipboard"

    def template(self, *names):
        return {"version": 1, "zones": {"start": [{"id": "a", "widgets": list(names), "props": {}}], "center": [], "end": []},
                "stash": []}

    def test_a_button_stays_which_one_it_is(self):
        state = {"screens": test_bar.screens(2), "panels": [test_bar.kde_panel()]}
        t = self.template(self.ROOM, "com.viviatech.clock", self.CLIP)
        _, after = test_bar.run(bar.layout_script(t, create={"screen": 1, "location": "bottom", "height": 52}), state)
        printed, _ = test_bar.run(bar.util.script("atombar-list", container=bar.CONTAINER, button=buttons.WIDGET), after)
        listed = next(b for b in json.loads(printed[-1]) if b["kind"] == "atom")
        self.assertEqual([w.get("button") for w in listed["widgets"]], ["room/lights", None, "atom/clipboard"])
        self.assertEqual(bar.template_of(listed), t)
        # laid out again the other way round: the same two widgets, each still itself
        again = self.template(self.CLIP, "com.viviatech.clock", self.ROOM)
        printed, after = test_bar.run(bar.layout_script(again, bar_id=listed["id"]), after)
        r = json.loads(printed[-1])
        self.assertEqual(r["widgets"], [w["id"] for w in reversed(listed["widgets"])])
        self.assertEqual(r["stashed"], [])


if __name__ == "__main__":
    unittest.main()
