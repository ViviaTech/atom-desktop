"""The app drawer (com.viviatech.glimpse): the edge it stands on (qml/Atom/drawer.js, tests/qml/tst_drawer.qml), what's drawn as at the top
edge shown at another one (EdgeFrame, Upright: tests/qml/tst_edgeframe.qml), and the light along its rim."""
import tempfile
import unittest
from pathlib import Path

from PIL import Image, ImageDraw

from atom import palette, screens
from tests.qmljs import RUNNER, passes


@unittest.skipUnless(RUNNER, "needs qmltestrunner (qt6-declarative)")
class Edge(unittest.TestCase):
    def test_which_edge_and_what_it_takes(self):
        passes(self, "tst_drawer.qml")

    def test_the_frame(self):
        passes(self, "tst_edgeframe.qml")


class Rim(unittest.TestCase):
    def test_its_colours_are_the_wallpapers_along_that_edge(self):
        """A picture whose sides are red above and blue below, with a green foot: the left's rim runs from red to blue, the bottom's is green."""
        with tempfile.TemporaryDirectory() as t:
            f = Path(t) / "full.png"
            im = Image.new("RGB", (400, 300), "#c02020")
            d = ImageDraw.Draw(im)
            d.rectangle((0, 150, 400, 300), fill="#2040c8")
            d.rectangle((60, 270, 340, 300), fill="#20a040")
            im.save(f)
            p = {"primary": "#888888", "_mood": "soft"}
            hue = lambda c: palette.to_oklch(c)[2]
            looks = lambda c: min(("#c02020", "#2040c8", "#20a040"), key=lambda k: abs((hue(c) - hue(k) + 180) % 360 - 180))      # (pulled a little to the primary)
            for edge in ("left", "right"):
                r = screens.rim(str(f), p, edge)
                self.assertEqual(len(r), screens.RIM_STOPS)
                self.assertEqual([looks(r[1]), looks(r[-2])], ["#c02020", "#2040c8"], edge)
            self.assertEqual(looks(screens.rim(str(f), p, "bottom")[5]), "#20a040")
            self.assertEqual(screens.rim("", p, "left"), [])


if __name__ == "__main__":
    unittest.main()
