"""The selector (the focus's highlight): Rice Selector's own rings run offscreen (tests/qml/selector.qml), with one somebody
added beside them, and choosing one (settings motion.ring).

Fade lands in place (the new ring fades in on its item, the old one fades out round its own, opening outward); Glide
travels; both stay glued to an item that moves (same item, same part) and fade out on hide(). A missing style falls
back to fade; an add-on's ring can be one of Atom's with its own timing (SelectorFade { outMs: 260 })."""
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

import added
from atom import addons, options

ROOT = Path(__file__).resolve().parent.parent
QML = ROOT / "tests" / "qml" / "selector.qml"


@unittest.skipUnless(shutil.which("qml6"), "needs qml6 (qt6-declarative)")
class Styles(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with tempfile.TemporaryDirectory() as home:
            mine, state = Path(home) / "Motion.qml", Path(home) / ".local/state/rice"
            mine.write_text("import Rice\nSelectorFade { outMs: 260 }\n")
            state.mkdir(parents=True)
            (state / "addons.json").write_text(json.dumps({"addons": [], "things": {"ring": [{"key": "you.mine", "file": str(mine)}]}}))
            env = dict(os.environ, HOME=home, QT_QPA_PLATFORM="offscreen", QT_FORCE_STDERR_LOGGING="1", QML_XHR_ALLOW_FILE_READ="1")
            out = subprocess.run(["qml6", "-I", str(ROOT / "qml"), str(QML)], env=env, capture_output=True, text=True,
                                 timeout=30)
        cls.log = out.stderr
        cls.got = {}
        for line in out.stderr.splitlines():
            if line.startswith("qml: sel "):
                what, data = line[len("qml: sel "):].split(" ", 1)
                cls.got[what] = json.loads(data)

    def at(self, what):
        self.assertIn(what, self.got, self.log)
        return self.got[what]

    def test_no_qml_errors(self):
        bad = [line for line in self.log.splitlines() if ("Error" in line or "error" in line) and "nope" not in line]
        self.assertEqual(bad, [])

    def test_styles_load(self):
        st = self.at("styles")
        self.assertEqual(st["nope"], "fade")                    # (missing: falls back)
        self.assertEqual((st["mine"], st["mineOut"], st["fadeOut"]), ("you.mine", 260, 170))

    def test_fade_lands_in_place(self):
        moving = self.at("fade-moving")
        self.assertTrue(moving["moving"])
        self.assertEqual((moving["cur"]["x"], moving["cur"]["o"]), (296, 0))     # at the new item, 4 px out, still clear
        self.assertEqual(moving["marks"][0]["o"], 1)                              # the old one still there
        moved = self.at("fade-moved")
        self.assertFalse(moved["moving"])
        self.assertEqual(moved["cur"], {"x": 300, "y": 20, "w": 120, "o": 1})
        self.assertEqual((moved["marks"][0]["x"], moved["marks"][0]["o"]), (2, 0))   # it opened 8 px round its item, gone

    def test_glide_travels(self):
        self.assertEqual(self.at("glide-moving")["cur"]["x"], 10)                 # (it sets off from where it was)
        self.assertEqual(self.at("glide-moved")["cur"], {"x": 300, "y": 20, "w": 120, "o": 1})

    def test_glued_to_a_moving_item(self):
        for s in ("fade", "glide"):
            self.assertEqual(self.at(s + "-follow")["cur"]["y"], 70, s)        # at once, no animation

    def test_hide(self):
        self.assertIsNone(self.at("fade-hidden")["cur"])
        self.assertTrue(all(m["o"] == 0 for m in self.at("fade-hidden")["marks"]))
        self.assertEqual(self.at("glide-hidden")["cur"]["o"], 0)


class Choosing(unittest.TestCase):
    def test_atoms_then_the_added_ones(self):
        home = added.home(self)
        added.add(added.make(home / "it", "marta.brackets", [{"kind": "ring"}], line="Corners only."))
        self.assertEqual([(t.key, t.name, t.addon.own) for t in addons.things("ring")],
                         [("fade", "Fade", True), ("glide", "Glide", True), ("marta.brackets", "Brackets", False)])
        self.assertEqual(options.get("motion.ring"), "fade")
        with self.assertRaises(ValueError):
            options.put({"motion.ring": "nope"})
        options.put({"motion.ring": "marta.brackets"})
        self.assertEqual(options.get("motion.ring"), "marta.brackets")
        options.put({"modules.marta.brackets.mode": "off"})
        self.assertEqual(options.get("motion.ring"), "fade")        # (as the QML does)


if __name__ == "__main__":
    unittest.main()
