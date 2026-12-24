"""Atom Settings on KDE's pages, offscreen with qmltestrunner (tests/qml/tst_settings_nav.qml): which buttons take
something away (they ask first, and the highlight never starts on one), and how a text of KDE's reads."""
import os
import shutil
import subprocess
import unittest
from pathlib import Path

RUNNER = next((c for c in ("/usr/lib/qt6/bin/qmltestrunner", "/usr/lib64/qt6/bin/qmltestrunner", shutil.which("qmltestrunner6"),
                           shutil.which("qmltestrunner-qt6")) if c and Path(c).exists()), None)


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
