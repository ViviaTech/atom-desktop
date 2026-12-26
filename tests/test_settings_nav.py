"""Atom Settings on KDE's pages, offscreen with qmltestrunner (tests/qml/tst_settings_nav.qml): which buttons take
something away (they ask first, and the highlight never starts on one), and how a text of KDE's reads."""
import re
import unittest
from pathlib import Path

from tests.qmljs import RUNNER, passes


class Rows(unittest.TestCase):
    """AtomOptionRow draws an option from a table: a field it doesn't know leaves its words blank and its control a switch."""
    PAGES = Path(__file__).resolve().parent.parent / "qml" / "AtomSettings"

    def test_rows_written_by_hand_say_it_in_the_rows_words(self):
        row = (self.PAGES / "controls" / "AtomOptionRow.qml").read_text(encoding="utf-8")
        known = set(re.findall(r"\boption\.(\w+)", row))
        tables = [(page.name, table) for page in sorted(self.PAGES.glob("*.qml"))
                  for table in re.findall(r"\boption: \(\{(.*?)\}\)", page.read_text(encoding="utf-8"), re.S) if table.strip()]
        self.assertTrue(tables)
        for page, table in tables:
            bare = re.sub(r'"(?:[^"\\]|\\.)*"', '""', table)
            with self.subTest(page=page, row=" ".join(table.split())[:60]):
                self.assertLessEqual({"kind", "name"}, set(re.findall(r"(\w+):", bare)))
                self.assertEqual(set(re.findall(r"(\w+):", bare)) - known, set())


@unittest.skipUnless(RUNNER, "needs qmltestrunner (qt6-declarative)")
class SettingsNav(unittest.TestCase):
    def test_nav(self):
        self.assertNotIn("TypeError", passes(self, "tst_settings_nav.qml"))


if __name__ == "__main__":
    unittest.main()
