"""The Atom Bar (docs/taskbar/README.md): its structure (qml/AtomBar/model.js) and its geometry
(qml/AtomBar/geometry.js), offscreen with qmltestrunner (tests/qml/tst_atombar_*.qml), and the container
package's shape (plasmoids/com.viviatech.bar)."""
import json
import os
import re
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

    def test_bridge(self):
        self.check("tst_atombar_bridge.qml")

    def test_editor_moves(self):
        self.check("tst_atombar_edit.qml")


class Styles(unittest.TestCase):
    """The built-in bar styles (qml/AtomBar/styles/README.md)."""
    ROOT = ROOT / "qml/AtomBar/styles"
    HONOURS = {"position", "alignment", "length", "size", "visibility", "opacity", "floating"}

    def test_the_bar_knows_every_one(self):
        named = re.search(r"builtinStyles: (\[[^\]]*\])", (ROOT / "qml/AtomBar/Bar.qml").read_text()).group(1)
        self.assertEqual(sorted(json.loads(named)), sorted(f.parent.name for f in self.ROOT.glob("*/Style.qml")))

    def test_their_manifests(self):
        from atom import bar
        for f in sorted(self.ROOT.glob("*/style.json")):
            with self.subTest(f.parent.name):
                d = json.loads(f.read_text())
                self.assertEqual(d["id"], f.parent.name)
                self.assertTrue(d["name"] and d["description"])
                self.assertLessEqual(set(d["honours"]), self.HONOURS)
                # (what it brings can be taken back)
                self.assertLessEqual(set(d["panel"]), set(bar.WINDOW_PLAIN))
                for o in d["options"] + d["island"]:
                    self.assertIn(o["type"], ("enum", "bool", "number"))
                    if o["type"] == "enum":
                        self.assertIn(o["default"], o["values"])
                self.assertIn(d.get("layout", "atom"), [a["id"] for a in bar.arrangements() if not a["style"]])
                # every value of an option it picks by name is one it knows, and the other way round
                qml = (f.parent / "Style.qml").read_text()
                for key, names in re.findall(r'pick\("(\w+)", \{([^}]*)\}', qml):
                    o = next(o for o in d["options"] if o["key"] == key)
                    self.assertEqual(set(re.findall(r"(\w+):", names)), set(o["values"]))

    def test_plasmas_own_values_are_the_same_in_the_editor(self):
        from atom import bar
        js = (ROOT / "qml/AtomBar/editor/edit.js").read_text()
        plain = re.search(r"var PLASMA = (\{.*?\})", js).group(1)
        self.assertEqual(json.loads(re.sub(r"(\w+):", r'"\1":', plain)), bar.WINDOW_PLAIN)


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


class Colours(unittest.TestCase):
    """atom/bar.py colors(): each screen palette's `_bar` (the islands style's launcher jewel)."""

    def test_jewel_tones(self):
        import sys
        sys.path.insert(0, str(ROOT))
        from atom import bar, palette
        for pri, ter in (("#ff9ad5", "#7fb2ff"), ("#f0f0f0", "#202020"), ("#3a6b2f", "#d8c25a")):
            c = bar.colors({"primary": pri, "tertiary": ter})
            self.assertEqual(set(c), {"jewelA", "jewelB", "jewelEdge"})
            for v in c.values():
                self.assertRegex(v, r"^#[0-9a-f]{6}$")
            self.assertLessEqual(palette.to_oklch(c["jewelA"])[0], 0.565)    # never lighter than its top
            self.assertLessEqual(palette.to_oklch(c["jewelB"])[0], 0.485)
        grey = bar.colors({"primary": "#f0f0f0"})
        self.assertLess(palette.to_oklch(grey["jewelA"])[1], 0.03)            # greys stay grey
