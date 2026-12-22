"""Bar buttons (atom/buttons.py, plasmoids/com.viviatech.button): what Atom and the modules declare, what's said about a
wrong one, and a button keeping which one it is through templates and Plasma's scripts (tests/test_bar.py's stand-in)."""
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "tests"))
from atom import bar, buttons, modules, widgets  # noqa: E402
import test_bar  # noqa: E402

KEYS = {"key", "module", "label", "icon", "desc", "panel", "run", "toggle", "qml", "default"}


def module(folder, *declared):
    return modules._normalize_entry({"id": "mine", "name": "Mine", "ui": {"bar_buttons": list(declared)}}, tier="user",
                                    builtin=False, mdir=Path(folder))


class Declared(unittest.TestCase):
    def test_all_are_whole_and_named_once(self):
        every = buttons.every()
        for b in every:
            self.assertEqual(set(b), KEYS)
            self.assertTrue(b["label"] and b["icon"] and b["desc"], b)
            if b["run"] and b["run"][0].startswith("/"):
                self.assertTrue(Path(b["run"][0]).exists(), b["run"][0])
        self.assertEqual(len({b["key"] for b in every}), len(every))
        for m in modules.discover(tiers=("native", "optional")):
            self.assertEqual(buttons.of(m)[1], [], m["id"])

    def test_the_rooms_lights(self):
        b = next(b for b in buttons.every() if b["key"] == "room/lights")
        self.assertEqual((b["module"], b["panel"], b["qml"].rsplit("/", 2)[1:]), ("room", "room", ["buttons", "Room.qml"]))

    def test_panels_are_the_shells(self):
        shell = (ROOT / "qml/Atom/Shell.qml").read_text()
        for b in buttons.every():
            if b["panel"] and b["module"] not in [m["id"] for m in modules.discover(tiers=("optional", "user"))]:
                self.assertIn(f"        {b['panel']}: Qt.resolvedUrl(", shell, b["key"])

    def test_live_files_are_bar_buttons(self):
        for b in buttons.every():
            if b["qml"]:
                text = Path(b["qml"].removeprefix("file://")).read_text()
                self.assertRegex(text, r"(?m)^BarButton \{", b["key"])

    def test_a_modules_own(self):
        with tempfile.TemporaryDirectory() as d:
            (Path(d) / "Light.qml").write_text("BarButton {}")
            got, bad = buttons.of(module(d, {"id": "go", "run": ["bin/go", "now"]}, {"id": "on", "toggle": True},
                                         {"id": "look", "label": "Look", "icon": "eye", "qml": "Light.qml", "panel": "mine"}))
        self.assertEqual(bad, [])
        self.assertEqual([b["key"] for b in got], ["mine/go", "mine/on", "mine/look"])
        self.assertEqual(got[0]["run"], [f"{d}/bin/go", "now"])
        self.assertTrue(got[1]["toggle"])
        self.assertEqual((got[2]["label"], got[2]["qml"]), ("Look", f"file://{d}/Light.qml"))

    def test_wrong_ones_are_left_out_and_said(self):
        with tempfile.TemporaryDirectory() as d:
            got, bad = buttons.of(module(d, "x", {"id": "Big Name", "toggle": True}, {"id": "two", "panel": "a", "run": ["b"]},
                                         {"id": "none"}, {"id": "words", "run": "rm -rf"}, {"id": "file", "qml": "No.qml"},
                                         {"id": "ok", "panel": "room"}, {"id": "ok", "panel": "room"}))
            self.assertEqual([b["key"] for b in got], ["mine/ok"])
            self.assertEqual(len(bad), 7, bad)
            self.assertEqual(buttons.of(module(d) | {"ui": {"bar_buttons": {}}})[1], [])
            self.assertEqual(len(buttons.of(module(d) | {"ui": {"bar_buttons": {"id": "x"}}})[1]), 1)

    def test_the_doctor_says_so(self):
        with tempfile.TemporaryDirectory() as d:
            (Path(d) / "mine").mkdir()
            (Path(d) / "mine/module.json").write_text(json.dumps({"id": "mine", "ui": {"bar_buttons": [{"id": "x"}]}}))
            with mock.patch.object(modules, "USER_DIR", Path(d)):
                said = modules.problems({})
        self.assertEqual(len(said), 1)
        self.assertIn("does nothing", said[0][0])


class Shelf(unittest.TestCase):
    def shelf(self, cfg):
        with mock.patch.object(widgets.util, "settings", return_value=cfg), \
             mock.patch.object(modules, "detected", lambda m: m["id"] != "room"):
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
