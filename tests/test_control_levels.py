"""The Control Center's sliders and apps, offscreen with qmltestrunner.

Sliders (qml/Atom/panels/parts/Level.qml and LevelState.qml), offscreen with qmltestrunner against a stand-in
model that answers late (tests/qml/tst_level.qml): real pointer drags, the wheel and the keys' steps.

What it guards (each was a bug of the old slider): the knob jumping back mid-drag as late answers came in; a model
backlog walking the knob after release; the wheel or a step up bringing a stream raised above 100 % down to 100 %;
the slider's range changing under the pointer while dragging; a touchpad scroll stepping on every tiny delta;
DDC-slow screens flooded with one write per pointer move (throttled, the last value always sent).

Apps (qml/Atom/panels/control/audio.js, tests/qml/tst_audio.qml): one row per app with its streams, each named by
what it plays (its own title unless generic like Zen's "AudioCallbackDriver", else the app's MPRIS track when it
can only be that stream), sound effects left out, a stream on another output says so.

The key walk (qml/Atom/panels/parts/walk.js, tests/qml/tst_walk.qml): Up/Down stay in their column, Left/Right cross
the columns, Tab goes through the groups in reading order; what's under the walker still gets the pointer (tst_walker.qml). The whole panel's keys run nested in
tools/nested/test-control.sh."""
import os
import shutil
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RUNNER = next((c for c in ("/usr/lib/qt6/bin/qmltestrunner", "/usr/lib64/qt6/bin/qmltestrunner", shutil.which("qmltestrunner6"),
                           shutil.which("qmltestrunner-qt6")) if c and Path(c).exists()), None)


def run(qml):
    env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_FORCE_STDERR_LOGGING="1")
    # Atom.Native: this checkout's build, else the installed one
    where = [ROOT / "qml", ROOT / "pkg/atom-native/build/qml", Path.home() / ".local/lib/qt6/qml"]
    return subprocess.run([RUNNER, "-input", str(ROOT / "tests" / "qml" / qml), *(a for d in where if d.is_dir() for a in ("-import", str(d)))],
                          cwd=ROOT, env=env, capture_output=True, text=True, timeout=180)


@unittest.skipUnless(RUNNER, "needs qmltestrunner (qt6-declarative)")
class Levels(unittest.TestCase):
    def test_level(self):
        out = run("tst_level.qml")
        text = out.stdout + out.stderr
        self.assertIn("Totals:", text, text[-3000:])
        self.assertEqual(out.returncode, 0, "\n".join(l for l in text.splitlines() if l.startswith(("FAIL", "   ", "Totals")))[-3000:])

    def test_audio(self):
        out = run("tst_audio.qml")
        text = out.stdout + out.stderr
        self.assertIn("Totals:", text, text[-3000:])
        self.assertEqual(out.returncode, 0, "\n".join(l for l in text.splitlines() if l.startswith(("FAIL", "   ", "Totals")))[-3000:])

    def test_walk(self):
        out = run("tst_walk.qml")
        text = out.stdout + out.stderr
        self.assertIn("Totals:", text, text[-3000:])
        self.assertEqual(out.returncode, 0, "\n".join(l for l in text.splitlines() if l.startswith(("FAIL", "   ", "Totals")))[-3000:])

    def test_walker(self):
        out = run("tst_walker.qml")
        text = out.stdout + out.stderr
        self.assertIn("Totals:", text, text[-3000:])
        self.assertEqual(out.returncode, 0, "\n".join(l for l in text.splitlines() if l.startswith(("FAIL", "   ", "Totals")))[-3000:])

    def test_shell(self):
        out = run("tst_shell.qml")
        text = out.stdout + out.stderr
        self.assertIn("Totals:", text, text[-3000:])
        self.assertEqual(out.returncode, 0, "\n".join(l for l in text.splitlines() if l.startswith(("FAIL", "   ", "Totals")))[-3000:])

    def test_hdr(self):
        out = run("tst_hdr.qml")
        text = out.stdout + out.stderr
        self.assertIn("Totals:", text, text[-3000:])
        self.assertEqual(out.returncode, 0, "\n".join(l for l in text.splitlines() if l.startswith(("FAIL", "   ", "Totals")))[-3000:])

    def test_logic(self):
        """Which Bluetooth devices it names, until when Do Not Disturb lasts, the switches' order (tst_control_logic.qml)."""
        out = run("tst_control_logic.qml")
        text = out.stdout + out.stderr
        self.assertIn("Totals:", text, text[-3000:])
        self.assertEqual(out.returncode, 0, "\n".join(l for l in text.splitlines() if l.startswith(("FAIL", "   ", "Totals")))[-3000:])


if __name__ == "__main__":
    unittest.main()
