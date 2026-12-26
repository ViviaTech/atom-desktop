"""The Customize page (qml/Atom/customize): its numbers, its sheets and what Find finds (tests/qml/tst_customize.qml), and that what the sheets
name is there: a row's file, what a button does, the command behind it."""
import json
import re
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path[:0] = [str(ROOT)]

from atom import pages, spots, widgets  # noqa: E402
from atom.options import kinds  # noqa: E402
from tests.qmljs import RUNNER, passes, value  # noqa: E402

PAGE = ROOT / "qml/Atom/customize"


def every(*globs):
    return {f.relative_to(PAGE).as_posix(): f.read_text() for g in globs for f in sorted(PAGE.glob(g))}


@unittest.skipUnless(RUNNER, "needs qmltestrunner (qt6-declarative)")
class Logic(unittest.TestCase):
    def test_numbers_sheets_and_find(self):
        passes(self, "tst_customize.qml")


class Named(unittest.TestCase):
    """What's only named in the page's data, and would be missed when somebody comes to it."""
    PLACES = "\n".join(every("places/*.js", "places.js").values())
    ALL = "\n".join(every("places/*.js", "rows/*.qml", "trays/*.qml", "*.qml").values())
    DEEDS = set(re.findall(r'case "(\w+)":', (PAGE / "Deeds.qml").read_text()))

    def test_every_row_has_its_file(self):
        kinds = set(re.findall(r'drawn\("(\w+)"', self.PLACES)) | set(re.findall(r'\bt: "([A-Z]\w+)"', self.PLACES)) | {"Door", "Acts", "Note", "Title"}
        kinds |= {k for two in re.findall(r'\? "([A-Z]\w+)" : "([A-Z]\w+)"', self.PLACES) for k in two if k in ("Count", "Number", "Pick", "Choice")}
        kinds |= {k for k in re.findall(r'\w+: "(\w+)"', re.search(r"kinds: \(\{(.+?)\}\)", (PAGE / "RowList.qml").read_text()).group(1))}
        have = {f.stem.removesuffix("Row") for f in (PAGE / "rows").glob("*Row.qml")}
        self.assertEqual(kinds - have, set())
        self.assertEqual(have - kinds, {"Setting", "Cards"}, "a row nobody uses")        # (those two are what others are made of)

    def test_every_button_does_something(self):
        named = set(re.findall(r'\bact\("[^"]*", "[^"]*", (?:"[^"]*"|[^"]+?(?:"[^"]*"[^"]*?)*?), "(\w+)"', self.PLACES)) | set(re.findall(r'\brun: "(\w+)', self.ALL)) | set(re.findall(r'\.run\("(\w+)"', self.ALL))
        named |= set(re.findall(r'\bmoves\("(\w+)"', self.PLACES))
        named -= set(re.findall(r'\b(?:m|model)\.run\("(\w+)', self.ALL)) - self.DEEDS         # (the queue's own words)
        self.assertGreater(len(named), 30)
        self.assertEqual(named - self.DEEDS, set())
        anywhere = set(re.findall(r'"(\w+)(?::\w+)?"', self.ALL.replace((PAGE / "Deeds.qml").read_text(), "")))          # (a name made of pieces: the act's own is after them)
        self.assertEqual(self.DEEDS - named - anywhere - {"module"}, set(), "something no button does")

    def test_every_tray_has_its_file(self):
        self.assertEqual(set(re.findall(r'\btray: (?:has\("\w+"\) \? )?"(\w+)"', self.PLACES)), {f.stem.removesuffix("Tray") for f in (PAGE / "trays").glob("*Tray.qml")})

    def test_everything_set_there_can_be_taken_back(self):
        from atom import options
        named = [o.path for o in options.every() if re.search(rf'["\']{re.escape(o.path)}["\']', self.ALL)]
        self.assertGreater(len(named), 60)
        self.assertEqual([p for p in named if not options.find(p).part], [], "Undo wouldn't bring these back: part=DESK in atom/options/table.py")

    def test_every_command_is_one_of_atoms(self):
        """The commands Deeds, Arrangement and Choices ask for are in `atom help`'s list."""
        import rice
        text = "\n".join((PAGE / f).read_text() for f in ("Deeds.qml", "Arrangement.qml", "Choices.qml"))
        first = set(re.findall(r'(?:riceCmd\(|rice\("\w+", )\["(\w+)"', text))
        self.assertTrue(first >= {"bar", "look", "undo", "desk"}, first)
        source = Path(rice.__file__).read_text()
        for c in sorted(first):
            self.assertRegex(source, rf'arg == "{c}"|arg in \([^)]*"{c}"', c)


@unittest.skipUnless(RUNNER, "needs qmltestrunner (qt6-declarative)")
class Spots(unittest.TestCase):
    def test_a_widget_stays_where_it_was_put(self):
        """What spots.js keeps of a place, atom/spots.py puts back there (on that screen, within a design pixel)."""
        boxes = [(40, 30, 300, 120), (1200, 700, 240, 90), (650, 380, 300, 140), (20, 400, 200, 200), (1390, 10, 200, 60), (700, 790, 200, 100)]
        kept_as = value("qml/Atom/customize/spots.js", f"{json.dumps(boxes)}.map(b => Lib.spot({{ x: b[0], y: b[1], w: b[2], h: b[3] }}, 1600, 900))")
        for (x, y, w, h), kept in zip(boxes, kept_as, strict=True):
            self.assertEqual(kinds.Spot().near(kept), kept)
            bx, by, _ = spots.by_hand(kept, 1600, 900, w, h)
            self.assertAlmostEqual(bx, x, delta=1)
            self.assertAlmostEqual(by, y, delta=1)


class Pages(unittest.TestCase):
    def test_the_systems_settings_for_find(self):
        """Every page there is, in your language, by its own words; not those Atom has itself."""
        with tempfile.TemporaryDirectory() as d:
            at = Path(d) / "plasma/kcms/systemsettings"
            at.mkdir(parents=True)
            for n in ("kcm_mouse", "kcm_wallpaper", "kcm_nameless"):
                (at / f"{n}.so").touch()
            said = {"kcm_mouse": {"KPlugin": {"Name": "Mouse", "Name[pt]": "Rato", "Description": "How it moves"}, "X-KDE-Keywords": "speed,scroll"},
                    "kcm_wallpaper": {"KPlugin": {"Name": "Wallpaper"}}, "kcm_nameless": {}}
            with mock.patch.object(widgets, "plugin_dirs", lambda: [Path(d)]), mock.patch.object(widgets, "plugin_metadata", lambda so: said[so.stem]), \
                    mock.patch.object(widgets, "languages", lambda: ["pt"]):
                got = {p["id"]: p for p in pages.pages()}
        self.assertEqual(got["kcm_mouse"], {"id": "kcm_mouse", "name": "Rato", "line": "How it moves", "words": "speed scroll"})
        self.assertIn("atom_keys", got)
        self.assertFalse({"kcm_wallpaper", "kcm_nameless"} & set(got))


if __name__ == "__main__":
    unittest.main()
