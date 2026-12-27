"""KDE's own widgets on the desktop (atom/desk/kde.py): `atom desk` knows them beside Atom's, puts one where there's room, and Undo brings one
back with its place and its settings. The desktop is a stand-in; on Plasma's own: tools/nested/test-customize.sh, part `kde`."""
import copy
import json
import sys
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path[:0] = [str(ROOT), str(ROOT / "tests")]
import test_undo  # noqa: E402
from atom import bar, undo, widgets  # noqa: E402
from atom.desk import kde  # noqa: E402

NOTES, CALC = "org.kde.plasma.notes", "org.kde.plasma.calculator"
SCREEN = ("--screen", "DP-1")


class Desk(test_undo.Desk):
    def setUp(self):
        super().setUp()
        self.on, self.next = {}, 40             # {id: {id, desk, plugin, box, set}}
        entry = lambda i, n: {"id": i, "name": n, "description": "", "icon": "", "symbol": "", "group": "kde", "tray": False, "bars": False}
        for obj, name, value in ((kde, "_shell", self.shell), (bar, "post", self.post), (widgets, "widgets", lambda: [entry(NOTES, "Sticky Note"), entry(CALC, "Calculator")])):
            self.enterContext(mock.patch.object(obj, name, value))

    def shell(self, op, **a):
        """What atom/js/desk-kde.js does in Plasma."""
        if op == "list":
            return copy.deepcopy([w for w in self.on.values() if w["desk"] in a["desks"]])
        if op == "remove":
            return self.on.pop(a["id"], None) is not None
        self.next += 1
        self.on[self.next] = {"id": self.next, "desk": a["desk"], "plugin": a["plugin"], "box": {k: a["box"][k] or 200 for k in "xywh"}, "set": a["set"]}
        return {"id": self.next}

    def post(self, said, topic):
        """What the desk's applet does (com.viviatech.desk KdeWidgets.qml)."""
        self.assertEqual((topic, said["op"], said["screen"]), ("desk", "place", "DP-1"))
        self.on[said["id"]]["box"].update(said["box"])


class KdeOnTheDesk(Desk):
    def one(self):
        self.assertEqual(len(self.on), 1)
        return next(iter(self.on.values()))

    def test_one_comes_moves_goes_and_comes_back_as_it_was(self):
        self.assertEqual(self.rice("desk", "add", "Sticky Note", "at", "700 300", *SCREEN), ("41", None))
        self.on[41]["set"] = {"General": {"color": "red"}}
        self.later()
        self.assertIsNone(self.rice("desk", "move", "41", "900", "100", "400", "350", *SCREEN)[1])
        there = {"x": 900, "y": 100, "w": 400, "h": 350}
        self.assertEqual(self.one()["box"], there)
        self.later()
        self.assertEqual(self.rice("desk", "remove", "sticky-note", *SCREEN), ("sticky-note is off", None))
        self.assertEqual(self.on, {})
        self.assertEqual([s["did"] for s in undo.load()["steps"]], ["Sticky Note is on the desktop", "Sticky Note moved", "Sticky Note is off the desktop"])
        self.assertEqual(self.rice("undo"), ("Undone: Sticky Note off the desktop", None))
        back = self.one()                       # (with a new number, which every older step knows it by from now on)
        self.assertEqual((back["id"], back["box"], back["set"]), (42, there, {"General": {"color": "red"}}))
        self.assertEqual(self.rice("undo"), ("Undone: Sticky Note's place", None))
        self.assertEqual({k: self.one()["box"][k] for k in "xy"}, {"x": 700, "y": 300})
        self.assertEqual(self.rice("undo"), ("Undone: Sticky Note on the desktop", None))
        self.assertEqual(self.on, {})
        for _ in range(2):
            self.assertIsNone(self.rice("redo")[1])
        self.assertEqual(self.one()["box"], there)
        self.assertIsNone(self.rice("redo")[1])
        self.assertEqual(self.on, {})

    def test_one_change_alone_is_taken_back(self):
        self.rice("desk", "add", CALC, *SCREEN)
        self.later()
        self.rice("desk", "add", NOTES, *SCREEN)
        first = undo.load()["steps"][0]["id"]
        self.assertEqual(self.rice("undo", "--only", str(first)), ("Taken back: Calculator on the desktop", None))
        self.assertEqual(self.one()["plugin"], NOTES)
        self.assertIsNone(self.rice("undo")[1])
        self.assertEqual(sorted(w["plugin"] for w in self.on.values()), [CALC, NOTES])

    def test_each_finds_a_place_of_its_own_and_none_among_the_shortcuts(self):
        for _ in range(4):
            self.rice("desk", "add", NOTES, *SCREEN)
            box = self.on[self.next]["box"]
            box.update({"w": kde.SIZE[0], "h": kde.SIZE[1]})
            self.assertFalse(box["x"] + box["w"] / 2 < 800 and box["y"] + box["h"] / 2 < 450, box)
        self.assertEqual(len({(w["box"]["x"], w["box"]["y"]) for w in self.on.values()}), 4 if len(self.on) == 4 else 0)

    def test_what_a_terminal_is_told(self):
        for _ in range(2):
            self.rice("desk", "add", NOTES, *SCREEN)
        said = json.loads(self.rice("desk", "--json", *SCREEN)[0])
        self.assertEqual([(w["id"], w["name"]) for w in said["kde"]], [(41, "Sticky Note"), (42, "Sticky Note")])
        some = json.loads(self.rice("desk", "catalog", "--json")[0])["widgets"]
        self.assertEqual([w["name"] for w in some if w["kde"]], ["Sticky Note", "Calculator"])
        self.assertIn("weather", [w["id"] for w in some if not w["kde"]])
        self.assertIn("say which by its number (41, 42)", self.rice("desk", "remove", "Sticky Note", *SCREEN)[1])
        self.assertIn("X Y", self.rice("desk", "move", "41", "bottom left", *SCREEN)[1])
        self.assertIn("no widget 'nonsense'", self.rice("desk", "add", "nonsense", *SCREEN)[1])
        self.assertEqual(self.rice("desk", "add", "Weather", *SCREEN), ("weather", None))         # (Atom's own comes first)


if __name__ == "__main__":
    unittest.main()
