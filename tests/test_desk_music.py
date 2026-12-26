"""The music card on the desktop (plasmoids/com.viviatech.desk widgets/music/MediaCard.qml), drawn offscreen: its words have the card's whole
width, and under the pointer the controls come in over their end, on ground the words have left."""
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


@unittest.skipUnless(shutil.which("qml6"), "needs qml6 (qt6-declarative)")
class MusicCard(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        from PIL import Image
        with tempfile.TemporaryDirectory() as d:
            d = Path(d)
            shutil.copy(ROOT / "plasmoids/com.viviatech.desk/contents/ui/widgets/music/MediaCard.qml", d)
            shutil.copy(ROOT / "tests/qml/music_card.qml", d)
            Image.linear_gradient("L").convert("RGB").save(d / "cover.png")
            env = dict(os.environ, HOME=str(d), QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="rhi",
                       QSG_RHI_BACKEND="opengl", QT_FORCE_STDERR_LOGGING="1")
            run = subprocess.run(["qml6", "-I", str(ROOT / "qml"), str(d / "music_card.qml"), "--", str(d), str(d / "cover.png")],
                                 env=env, capture_output=True, text=True, timeout=60)
            cls.log = run.stderr
            cls.said = {s["what"]: s for s in (json.loads(x.split("music ", 1)[1]) for x in cls.log.splitlines() if "qml: music {" in x)}
            cls.shots = {f.stem: Image.open(f).convert("L") for f in d.glob("*.png") if f.stem != "cover"}
            if out := os.environ.get("MUSIC_CARD_SHOTS"):
                for f in d.glob("*.png"):
                    shutil.copy(f, out)

    def test_the_title_has_the_whole_width(self):
        self.assertIn("rest", self.said, self.log)
        x, _, w, _ = self.said["rest"]["title"]
        self.assertFalse(self.said["rest"]["cut"])
        self.assertGreater(x + w, 460 - 10 - 40)
        self.assertEqual(self.said["rest"]["keysShown"], 0)

    def test_the_controls_have_their_ground_to_themselves(self):
        self.assertIn("pointed", self.said, self.log)
        x, y, w, h = self.said["pointed"]["keys"]
        self.assertEqual(self.said["pointed"]["keysShown"], 1)
        self.assertEqual(self.said["pointed"]["title"], self.said["rest"]["title"])     # (nothing moves)
        k = self.shots["pointed"].width / 460
        gap = lambda im: im.crop([round(v * k) for v in (x - 4, y, x + 6, y + h)]).getextrema()      # between the words and the first button
        lo, hi = gap(self.shots["pointed"])
        self.assertLess(hi - lo, 40, "words behind the controls")
        lo, hi = gap(self.shots["rest"])
        self.assertGreater(hi - lo, 80, "(at rest the artist's name runs on there)")


if __name__ == "__main__":
    unittest.main()
