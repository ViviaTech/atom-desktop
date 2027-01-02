"""The Atom Bar (docs/taskbar/README.md): its structure (qml/AtomBar/model.js) and its geometry
(qml/AtomBar/geometry.js), offscreen with qmltestrunner (tests/qml/tst_atombar_*.qml), and the container
package's shape (plasmoids/com.viviatech.bar)."""
import json
import re
import unittest
from pathlib import Path

from tests.qmljs import RUNNER, passes

ROOT = Path(__file__).resolve().parent.parent
CONTAINER = ROOT / "plasmoids/com.viviatech.bar"


@unittest.skipUnless(RUNNER, "needs qmltestrunner (qt6-declarative)")
class Logic(unittest.TestCase):
    def test_model(self):
        passes(self, "tst_atombar_model.qml")

    def test_geometry(self):
        passes(self, "tst_atombar_geometry.qml")

    def test_bridge(self):
        passes(self, "tst_atombar_bridge.qml")

    def test_moves(self):
        passes(self, "tst_atombar_edit.qml")

    def test_styles_and_preview(self):
        passes(self, "tst_atombar_style.qml")


class Styles(unittest.TestCase):
    """The built-in bar styles (qml/AtomBar/styles/README.md)."""
    ROOT = ROOT / "qml/AtomBar/styles"

    def test_each_is_an_add_on(self):
        from atom import addons
        self.assertEqual({t.file for t in addons.things("style")}, set(self.ROOT.glob("*/Style.qml")))

    def test_what_they_say_of_themselves(self):
        from atom import addons, bar
        for t in addons.things("style"):
            with self.subTest(t.key):
                self.assertEqual((t.key, t.addon.notes), (t.file.parent.name, ()))
                self.assertTrue(t.name and t.line and t["honours"])
                # (what it brings can be taken back)
                self.assertLessEqual(set(t["window"]), set(bar.WINDOW_PLAIN))
                self.assertIn(t["layout"] or "atom", [a["id"] for a in bar.arrangements() if not a["style"]])
                # every value of an option it picks by name is one it knows, and the other way round
                of = {o.path: o.kind.of for o in t.options if hasattr(o.kind, "of")}
                for key, names in re.findall(r'pick\("(\w+)", \{([^}]*)\}', t.file.read_text()):
                    self.assertEqual(set(re.findall(r"(\w+):", names)), set(of[key]))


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
