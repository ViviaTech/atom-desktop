"""Atom Settings on KDE's pages, offscreen with qmltestrunner (tests/qml/tst_settings_nav.qml): which buttons take
something away (they ask first, and the highlight never starts on one), and how a text of KDE's reads."""
import os
import re
import shutil
import subprocess
import unittest
from pathlib import Path

RUNNER = next((c for c in ("/usr/lib/qt6/bin/qmltestrunner", "/usr/lib64/qt6/bin/qmltestrunner", shutil.which("qmltestrunner6"),
                           shutil.which("qmltestrunner-qt6")) if c and Path(c).exists()), None)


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
        env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_FORCE_STDERR_LOGGING="1")
        r = subprocess.run([RUNNER, "-input", str(Path(__file__).parent / "qml" / "tst_settings_nav.qml")],
                           env=env, capture_output=True, text=True, timeout=60)
        self.assertEqual(r.returncode, 0, r.stdout[-3000:] + r.stderr[-1500:])
        self.assertNotIn("TypeError", r.stdout + r.stderr)


if __name__ == "__main__":
    unittest.main()
