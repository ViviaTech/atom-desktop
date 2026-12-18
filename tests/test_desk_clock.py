"""The desk's clock (plasmoids/com.viviatech.desk ClockWindow.qml) drawn offscreen over a wallpaper
(tests/qml/desk_clock.qml): side by side on landscape screens, stacked on portrait ones, trimmed on tiny ones
(the hourly strip first, then the status line, then the date), and its backing: a soft frost behind the text
that shows where the layout asks for it (settings desk.backing auto), always, or never. The depth effect
(palette `_depth`, atom/depth.py): the date above the time, and the time cut out where the foreground stands.

render() is also how a sheet of real clocks is made (the placement's before/after sheets)."""
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DESK = ROOT / "plasmoids/com.viviatech.desk/contents/ui"
PREFS = """pragma Singleton
import QtQuick
QtObject { property string deskBacking: "auto"; property string deskDate: "auto" }
"""
DESK_WINDOW = """import QtQuick
import QtQuick.Window
// (the test's stand-in for the desk's layer-shell window: a transparent window at its box; the test lays
// what it draws over the wallpaper, the way the compositor does)
Window {
    required property var d
    required property var modelData
    property var box: null
    property rect inputArea
    readonly property var placed: box
    default property alias content: body.data
    x: box ? box.x : 0; y: box ? box.y : 0
    width: box ? box.w : 1; height: box ? box.h : 1
    color: "transparent"
    flags: Qt.FramelessWindowHint
    transientParent: null      // (shown on its own: the screen window stays hidden)
    visible: true
    Item { id: body; anchors.fill: parent }
}
"""


def render(lay, wall, frost, w, h, backing, out, depth=None, date="auto", notice=""):
    """The clock at `lay` (layout.place()'s dict) on a w x h screen showing `wall` (an image already fitted to
    w x h) with the frost `frost`, desk.backing `backing`, desk.date `date`, the palette's `_depth` `depth` and a
    notice reading `notice` (none if empty), laid over the wallpaper and saved to `out`. Returns (what it printed,
    stderr)."""
    from PIL import Image
    with tempfile.TemporaryDirectory() as d:
        d = Path(d)
        for f in ("ClockWindow.qml", "Weather.js"):
            shutil.copy(DESK / f, d / f)
        (d / "DeskWindow.qml").write_text(DESK_WINDOW)
        shutil.copy(ROOT / "tests/qml/desk_clock.qml", d / "desk_clock.qml")
        (d / "Atom").mkdir()
        (d / "Atom/qmldir").write_text("module Atom\nsingleton Prefs 1.0 Prefs.qml\n")
        (d / "Atom/Prefs.qml").write_text(PREFS)
        (d / "Rice").symlink_to(ROOT / "qml/Rice")
        (d / "lay.json").write_text(json.dumps({k: v for k, v in lay.items() if not k.startswith("_")}))
        (d / "depth.json").write_text(json.dumps(depth))
        # (the scene reads its inputs over file:// XHR: plasmashell has it allowed, a bare qml6 like CI's doesn't)
        env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="rhi", QSG_RHI_BACKEND="opengl",
                   QT_FORCE_STDERR_LOGGING="1", QML_XHR_ALLOW_FILE_READ="1")
        run = subprocess.run(["qml6", "-I", str(d), str(d / "desk_clock.qml"), "--", str(d / "lay.json"), str(wall),
                              str(frost), str(w), str(h), backing, str(d / "clock.png"),
                              str(d / "depth.json") if depth else "", date, notice], env=env, capture_output=True, text=True,
                             timeout=60)
        got = next((json.loads(ln.split("clock ", 1)[1]) for ln in run.stderr.splitlines() if "qml: clock " in ln), None)
        if got is not None:
            im = Image.open(wall).convert("RGBA")
            im.alpha_composite(Image.open(d / "clock.png").convert("RGBA"), (round(got["box"]["x"]), round(got["box"]["y"])))
            im.convert("RGB").save(out)
    return got, run.stderr


def frosted(img, w, h, out):
    """The screen's frost as atom/screens.py glass_full() makes it (a quarter of the screen, blurred)."""
    from PIL import Image, ImageFilter
    im = Image.open(img).convert("RGB")
    sw, sh = round(w / 4), round(h / 4)
    s = max(sw / im.width, sh / im.height)
    im = im.resize((max(sw, round(im.width * s)), max(sh, round(im.height * s))), Image.LANCZOS)
    x, y = (im.width - sw) // 2, (im.height - sh) // 2
    im.crop((x, y, x + sw, y + sh)).filter(ImageFilter.GaussianBlur(9)).save(out, quality=92)


@unittest.skipUnless(shutil.which("qml6"), "needs qml6 (qt6-declarative)")
class DeskClock(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        import numpy as np
        from PIL import Image
        cls.tmp = Path(tempfile.mkdtemp())
        rng = np.random.default_rng(3)
        # a busy wallpaper: bright noise (the backing must calm it and darken it under the text)
        cls.busy = cls.tmp / "busy.png"
        Image.fromarray(rng.integers(90, 255, (1080, 1920, 3), dtype=np.uint8)).save(cls.busy)
        cls.frost = cls.tmp / "frost.jpg"
        Image.new("RGB", (480, 270), (120, 130, 160)).save(cls.frost)

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmp, ignore_errors=True)

    def lay(self, w, h, x, y, bw, bh, **kw):
        return dict({"clock": {"x": x, "y": y, "w": bw, "h": bh}, "media": {"x": 0, "y": 0, "w": 10, "h": 4},
                     "ink": "light", "align": "right", "stacked": h > w, "busy": 0.5, "contrast": 3.0, "backing": True}, **kw)

    def shot(self, lay, w, h, backing, name, wall=None, depth=None, date="auto", notice=""):
        from PIL import Image
        wall = wall or self.busy
        with Image.open(wall) as im:
            size = im.size
        if size != (w, h):
            fitted = self.tmp / f"wall-{w}x{h}.png"
            Image.open(wall).convert("RGB").resize((w, h)).save(fitted)
            wall = fitted
        out = self.tmp / f"{name}.png"
        got, err = render(lay, wall, self.frost, w, h, backing, out, depth, date, notice)
        self.assertIsNotNone(got, err)
        bad = [ln for ln in err.splitlines() if "rror" in ln or "Warning" in ln or "not defined" in ln]
        self.assertEqual(bad, [], err)
        return got, Image.open(out).convert("RGB")

    def test_landscape_full(self):
        got, _ = self.shot(self.lay(1920, 1080, 1300, 600, 480, 216, backing=False), 1920, 1080, "auto", "full")
        self.assertFalse(got["stacked"])
        self.assertFalse(got["backed"])
        self.assertEqual(got["kept"], ["date", "status", "hourly"])     # (no notice: nothing to keep room for)
        a = got["area"]
        self.assertGreater(a["w"], a["h"] * 1.6)                             # one line of time, wide

    def test_portrait_stacks(self):
        got, _ = self.shot(self.lay(1080, 1920, 600, 300, 320, 432, backing=False), 1080, 1920, "auto", "stacked")
        self.assertTrue(got["stacked"])
        self.assertEqual(got["kept"][:2], ["date", "status"])
        a = got["area"]
        self.assertGreater(a["h"], a["w"] * 0.9)                            # the hours over the minutes

    def test_tiny_trims_in_order(self):
        kept = []
        for bh in (160, 100, 80, 60):
            got, _ = self.shot(self.lay(800, 480, 400, 200, round(bh * 2.2), bh, backing=False), 800, 480, "auto", f"tiny{bh}")
            kept.append(got["kept"])
        self.assertEqual(kept[0], ["date", "status", "hourly"])
        for a, b in zip(kept, kept[1:]):
            self.assertEqual(b, a[:len(b)])                                     # each drops from the end
        self.assertIn("hourly", kept[0])
        self.assertNotIn("status", kept[-1])                                    # the hourly strip, then the status go

    def test_date_follows_the_setting(self):
        """desk.date: auto = full on a wide clock, short on a stacked one; short and long everywhere (long where it
        fits); off = no date row, and the rows below it move up."""
        wide = self.lay(1920, 1080, 1300, 600, 480, 216, backing=False)
        tall = self.lay(1080, 1920, 600, 300, 320, 432, backing=False)
        full, short = "THURSDAY  ·  17 DECEMBER", "THU  ·  17 DEC"
        got = {(n, m): self.shot(lay, w, h, "off", f"date-{n}-{m}", date=m)[0]
               for n, lay, w, h in (("wide", wide, 1920, 1080), ("tall", tall, 1080, 1920))
               for m in ("auto", "short", "long", "off")}
        self.assertEqual([got["wide", m]["dateText"] for m in ("auto", "short", "long", "off")], [full, short, full, ""])
        self.assertEqual([got["tall", m]["dateText"] for m in ("auto", "short", "off")], [short, short, ""])
        self.assertIn(got["tall", "long"]["dateText"], (full, short))        # (full only where it fits)
        self.assertEqual(got["wide", "off"]["kept"], ["status", "hourly"])

    def test_hourly_strip_takes_the_notice_room(self):
        """The notice hides on hover, when the hourly strip shows: where only one of them fits after the date and
        the status line, both are kept (before, the strip went whenever the notice was there)."""
        kept = {}
        for bh in (160, 130, 110, 100, 90):
            lay = self.lay(800, 480, 400, 200, round(bh * 2.2), bh, backing=False)
            kept[bh] = (self.shot(lay, 800, 480, "off", f"n{bh}", notice="Update ready")[0]["kept"],
                        self.shot(lay, 800, 480, "off", f"nn{bh}")[0]["kept"])
        both = [bh for bh, (k, _) in kept.items() if "notice" in k and "hourly" in k]
        self.assertTrue(both, kept)
        for bh, (k, bare) in kept.items():
            if "notice" in k:
                self.assertEqual("hourly" in k, "hourly" in bare, (bh, kept))     # the strip fits as without a notice

    def test_backing_follows_the_setting(self):
        from PIL import Image
        lay = self.lay(1920, 1080, 1300, 600, 480, 216)
        shots = {m: self.shot(lay, 1920, 1080, m, "bk-" + m) for m in ("off", "auto", "always")}
        self.assertEqual([shots[m][0]["backed"] for m in ("off", "auto", "always")], [False, True, True])
        calm = dict(lay, backing=False)
        self.assertFalse(self.shot(calm, 1920, 1080, "auto", "bk-calm")[0]["backed"])
        self.assertTrue(self.shot(calm, 1920, 1080, "always", "bk-calm-always")[0]["backed"])
        # under the text where every row lies (the right part of a right-aligned clock: the backing follows
        # the rows' outline), off the glyphs and their shadow (where the bare clock leaves the wallpaper as
        # it was): the frost calms the noise
        import numpy as np
        got = shots["auto"][0]
        a, b = got["area"], got["box"]
        self.assertGreater(b["w"], 480)                                         # (the margin round the box)
        x0, y0 = b["x"] + a["x"] + a["w"] * 5 // 10, b["y"] + a["y"] + a["h"] // 10
        x1, y1 = b["x"] + a["x"] + a["w"] * 9 // 10, b["y"] + a["y"] + a["h"] * 9 // 10
        wall = np.asarray(Image.open(self.busy).convert("L"), float)[y0:y1, x0:x1]
        on, off = (np.asarray(shots[m][1].convert("L"), float)[y0:y1, x0:x1] for m in ("auto", "off"))
        bare = np.abs(off - wall) < 2
        self.assertGreater(bare.sum(), 300)                                     # (enough of it to tell)
        self.assertLess(on[bare].std(), off[bare].std() * 0.6)                 # (a haze: calmer, not flat)
        # far from the text nothing changes, and the window's edges stay clear (no hard line)
        import numpy as np
        on, off = (np.asarray(shots[m][1], float) for m in ("auto", "off"))
        self.assertLess(np.abs(on[:500] - off[:500]).max(), 1)
        x0, y0, x1, y1 = b["x"], b["y"], b["x"] + b["w"] - 1, b["y"] + b["h"] - 1
        edge = max(np.abs(on[y0:y1, x] - off[y0:y1, x]).max() for x in (x0, x1))
        edge = max(edge, *(np.abs(on[y, x0:x1] - off[y, x0:x1]).max() for y in (y0, y1)))
        self.assertLess(edge, 6)

    def test_depth_puts_the_time_behind_the_foreground(self):
        """A hill rises into the lower part of the digits (its mask, as atom/depth.py leaves it): the date goes
        above the time, and where the hill stands the time is cut out to the wallpaper; above it, it's drawn."""
        import numpy as np
        from PIL import Image, ImageDraw
        w, h, box = 1920, 1080, {"x": 1300, "y": 560, "w": 480, "h": 216}
        hill = 560 + round(216 * 0.80)                                   # the hill's top, through the digits
        wall = Image.new("RGB", (w, h), (40, 70, 130))
        ImageDraw.Draw(wall).rectangle((0, hill, w, h), fill=(70, 120, 60))
        wall_f = self.tmp / "hill.png"
        wall.save(wall_f)
        m = Image.new("L", (box["w"], box["h"]), 0)
        ImageDraw.Draw(m).rectangle((0, hill - box["y"], box["w"], box["h"]), fill=255)
        mask = self.tmp / "hill-mask.png"
        Image.merge("LA", (Image.new("L", m.size, 255), m)).save(mask)
        dep = {"mask": str(mask), "box": box, "region": [box["x"], box["y"], box["x"] + box["w"], box["y"] + box["h"]],
               "scale": 1.0}
        lay = self.lay(w, h, box["x"], box["y"], box["w"], box["h"], backing=False, arrangement="depth")
        got, im = self.shot(lay, w, h, "auto", "depth", wall=wall_f, depth=dep)
        self.assertTrue(got["depth"])
        b, t, dt = got["box"], got["time"], got["date"]
        self.assertLess(dt["y"] + dt["h"], t["y"])                      # the date above the time
        self.assertAlmostEqual(b["y"] + t["y"], box["y"] + 216 * 0.55 + got["timeSize"] * 0.16, delta=3)
        a = np.asarray(im, float)
        ref = np.asarray(wall, float)
        x0, x1 = b["x"] + t["x"], b["x"] + t["x"] + t["w"]
        under = np.abs(a[hill + 3:b["y"] + t["y"] + t["h"], x0:x1] - ref[hill + 3:b["y"] + t["y"] + t["h"], x0:x1])
        above = np.abs(a[b["y"] + t["y"]:hill - 3, x0:x1] - ref[b["y"] + t["y"]:hill - 3, x0:x1])
        self.assertGreater(above.max(), 100)                            # the digits, over the sky
        self.assertLess(under.max(), 3)                                 # cut out: the hill shows
        # without the layout's depth arrangement (another spot), the mask is ignored: the plain clock
        got, im = self.shot(dict(lay, arrangement=None), w, h, "auto", "depth-plain", wall=wall_f, depth=dep)
        self.assertFalse(got["depth"])
        self.assertGreater(got["date"]["y"], got["time"]["y"])


if __name__ == "__main__":
    unittest.main()
