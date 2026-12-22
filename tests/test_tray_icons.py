"""The status island's tray icons (Atom.Native's Tray) for an app whose icons are in a folder of its own: each change
shows, and the folder joins Qt's list of icon folders once, not at every change (the list is the whole process's:
plasmashell's grew for as long as it ran). Runs as test_tray_menu.py does, and needs the same."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_tray_menu import ROOT, WATCHER, native, private_bus, why_not  # noqa: E402

HOST = ROOT / "tests/qml/trayicon_host.py"
HICOLOR = Path("/usr/share/icons/hicolor/index.theme")


@unittest.skipIf(why_not(), why_not())
@unittest.skipUnless(HICOLOR.exists(), "needs hicolor-icon-theme")
class TrayIcons(unittest.TestCase):
    def test_an_icon_folder_is_added_once(self):
        tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, tmp, True)
        icons = tmp / "icons"
        icons.mkdir()
        run = private_bus(tmp, [sys.executable, str(HOST), str(native()[0]), str(icons)], QT_QPA_PLATFORMTHEME="")
        said = [line for line in run.stdout.splitlines() if line.startswith("{")]
        self.assertTrue(said, run.stdout + run.stderr)
        self.assertEqual(json.loads(said[0]), {"seen": ["#ff0000", "#00ff00", "#0000ff", "#ffff00", "#ff00ff"], "times": 1},
                         run.stderr)


if __name__ == "__main__":
    unittest.main()
