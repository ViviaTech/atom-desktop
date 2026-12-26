"""Dates, times and temperatures the region's way: the helper itself (tests/qml/tst_region.qml), and nobody writing them by
hand again where people read them."""
import re
import subprocess
import unittest
from pathlib import Path

from tests.qmljs import RUNNER, passes

ROOT = Path(__file__).resolve().parent.parent


@unittest.skipUnless(RUNNER, "needs qmltestrunner (qt6-declarative)")
class Helper(unittest.TestCase):
    def test_regions(self):
        passes(self, "tst_region.qml")


class Everywhere(unittest.TestCase):
    def test_nobody_formats_a_date_by_hand(self):
        """A shown date or time goes through Region. Left: names for machines (yyyy-MM-dd), and what draws another device's
        own clock (the pixel screen's)."""
        files = subprocess.run(["git", "ls-files", "*.qml"], cwd=ROOT, capture_output=True, text=True).stdout.split()
        found = []
        for f in files:
            if f.startswith(("tests/", "tools/")):
                continue
            for n, line in enumerate((ROOT / f).read_text().splitlines(), 1):
                for m in re.finditer(r"Qt\.format(?:Date|Time|DateTime)\([^\"]*\"([^\"]*)\"|toLocale(?:Date|Time)?String\(|[\"]en_GB[\"]", line):
                    if not (m.group(1) or "").startswith("yyyy") and "pixel screen" not in line:
                        found.append(f"{f}:{n}: {line.strip()[:120]}")
        self.assertEqual(found, [])


if __name__ == "__main__":
    unittest.main()
