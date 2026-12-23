"""The light behind a widget's popup (Rice Aurora, through PopupIn) is the sheet's: it ends with the sheet's own shape and
never shows the box its content is laid out in. The real Sheet, PopupIn and Aurora are drawn offscreen over a flat glass
(tests/qml/sheet_light.qml), so any step between two pixels inside the sheet is an edge of something."""
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GLASS = (0x18, 0x18, 0x18)
STEP = 4            # the light itself climbs by 1 or 2 of 255 from a pixel to the next; its cut edge was a step of 30

STANDINS = {
    "qmldir": "singleton Shell 1.0 Shell.qml\n",
    "Shell.qml": "pragma Singleton\nimport QtQuick\nQtObject {\n    property var args: ({})\n    property bool debug: false\n"
                 "    function close() {}\n}\n",
    "Glass.qml": "import QtQuick\nRectangle {\n    color: \"#%02x%02x%02x\"\n" % GLASS
                 + "".join(f"    property {t}\n" for t in (
                     "color fill", "real fillAlpha", "color rimA", "color rimB", "real lift", "string material", "string area",
                     "bool live", "var pal", "size screenSize", "point screenPos", "bool liveActive: false", "bool blurs: false"))
                 + "}\n",
    "Popup.qml": "import QtQuick\nimport Rice\nItem {\n    id: full\n    property RicePalette ricePalette: null\n"
                 "    property string kind\n    property var args\n    implicitWidth: 320\n    implicitHeight: 200\n"
                 "    PopupIn { anchors.fill: parent; active: true; ricePalette: full.ricePalette }\n}\n",
}


@unittest.skipUnless(shutil.which("qml6"), "needs qml6 (qt6-declarative)")
class SheetLight(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        from PIL import Image
        with tempfile.TemporaryDirectory() as d:
            d = Path(d)
            for name, text in STANDINS.items():
                (d / name).write_text(text)
            shutil.copy(ROOT / "qml/Atom/Sheet.qml", d)
            shutil.copy(ROOT / "tests/qml/sheet_light.qml", d)
            env = dict(os.environ, HOME=str(d), QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="rhi",
                       QSG_RHI_BACKEND="opengl", QT_FORCE_STDERR_LOGGING="1")
            run = subprocess.run(["qml6", "-I", str(ROOT / "qml"), str(d / "sheet_light.qml"), "--", str(d)],
                                 env=env, capture_output=True, text=True, timeout=60)
            cls.log = run.stderr
            cls.shapes = {}
            for line in cls.log.splitlines():
                if line.startswith("qml: sheet "):
                    what, rest = line[len("qml: sheet "):].split(" ", 1)
                    shape, _, phase = rest.rpartition(" ")
                    cls.shapes[what] = dict(json.loads(shape), phase=phase)
            cls.shots = {f.stem: Image.open(f).convert("RGB") for f in d.glob("*.png")}

    def shot(self, form):
        self.assertIn(form, self.shots, self.log)
        im, s = self.shots[form], self.shapes[form]
        self.assertEqual(s["phase"], "open")
        k = im.width / 520
        return im, [round(s[v] * k) for v in ("x", "y", "width", "height", "radius")]

    def test_no_edge_inside_the_sheet(self):
        """Neither on a palette of the kind Plasma's theme has nor on one of the other kind."""
        for form in ("light", "dark"):
            im, (x, y, w, h, r) = self.shot(form)
            px = im.load()
            worst = (0, None)
            for j in range(y + 3, y + h - 3):
                # (in the rows of its round corners, only what's between them)
                side = 3 if y + r <= j < y + h - r else r + 1
                for i in range(x + side, x + w - side):
                    for a, b in (((i, j), (i + 1, j)), ((i, j), (i, j + 1))):
                        if b[0] >= x + w - side or b[1] >= y + h - 3:
                            continue
                        d = max(abs(p - q) for p, q in zip(px[a], px[b]))
                        if d > worst[0]:
                            worst = (d, (a[0] - x, a[1] - y))
            self.assertLessEqual(worst[0], STEP, f"{form}: an edge inside the sheet at {worst[1]} of {w}x{h}")

    def test_the_light_reaches_the_sheets_edge_and_stops_there(self):
        im, (x, y, w, h, r) = self.shot("dark")
        lit = im.getpixel((x + round(w * 0.2), y + 3))
        self.assertGreater(lit[0], GLASS[0] + 15, "no light at the top")
        self.assertEqual(im.getpixel((x + w // 2, y + h - 10)), GLASS)              # (and none at the bottom)
        for i, j in ((x + 1, y + 1), (x + w - 2, y + 1), (x + w // 4, y - 2), (x - 2, y + r)):
            self.assertEqual(im.getpixel((i, j)), im.getpixel((2, 2)), "light outside the sheet's round shape")


if __name__ == "__main__":
    unittest.main()
