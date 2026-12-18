"""The Atom Bar (docs/taskbar/README.md): its structure (qml/AtomBar/model.js) and its geometry
(qml/AtomBar/geometry.js), offscreen with qmltestrunner (tests/qml/tst_atombar_*.qml), and the container
package's shape (plasmoids/com.viviatech.bar)."""
import json
import os
import shutil
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RUNNER = next((c for c in ("/usr/lib/qt6/bin/qmltestrunner", "/usr/lib64/qt6/bin/qmltestrunner", shutil.which("qmltestrunner6"),
                           shutil.which("qmltestrunner-qt6")) if c and Path(c).exists()), None)
CONTAINER = ROOT / "plasmoids/com.viviatech.bar"


def run(qml):
    env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_FORCE_STDERR_LOGGING="1")
    return subprocess.run([RUNNER, "-input", str(ROOT / "tests" / "qml" / qml), "-import", str(ROOT / "qml")],
                          cwd=ROOT, env=env, capture_output=True, text=True, timeout=180)


@unittest.skipUnless(RUNNER, "needs qmltestrunner (qt6-declarative)")
class Logic(unittest.TestCase):
    def check(self, qml):
        out = run(qml)
        text = out.stdout + out.stderr
        self.assertIn("Totals:", text, text[-3000:])
        self.assertEqual(out.returncode, 0, "\n".join(l for l in text.splitlines() if l.startswith(("FAIL", "   ", "Totals")))[-3000:])

    def test_model(self):
        self.check("tst_atombar_model.qml")

    def test_geometry(self):
        self.check("tst_atombar_geometry.qml")


class Container(unittest.TestCase):
    def test_is_a_qml_only_panel_container(self):
        meta = json.loads((CONTAINER / "metadata.json").read_text())
        self.assertEqual(meta["X-Plasma-ContainmentType"], "Panel")       # libplasma makes it a Containment
        self.assertTrue(meta["KPlugin"].get("NoDisplay") or meta.get("NoDisplay"))
        self.assertEqual(meta["KPlugin"]["Id"], "com.viviatech.bar")
        self.assertFalse(list(CONTAINER.rglob("*.so")))                   # nothing compiled: no rebuild per Plasma

    def test_config_keys(self):
        xml = (CONTAINER / "contents/config/main.xml").read_text()
        for key in ("AppletOrder", "Layout", "Style", "StyleOptions"):
            self.assertIn(f'name="{key}"', xml)

    def test_keeps_plasmas_scripting_hook(self):
        main = (CONTAINER / "contents/ui/main.qml").read_text()
        self.assertIn("function reorderApplets(order)", main)             # Plasma scripting calls it by name


if __name__ == "__main__":
    unittest.main()
