"""The desk's clock (plasmoids/com.viviatech.desk ClockWindow.qml) drawn offscreen over a wallpaper
(tests/qml/desk_clock.qml): side by side on landscape screens, stacked on portrait ones, trimmed on tiny ones
(the hourly strip first, then the status line, then the date), and its backing: a soft frost behind the text
that shows where the layout asks for it (settings desk.backing auto), always, or never. The depth effect
(palette `_depth`, atom/depth.py): the date above the time, and the time cut out where the foreground stands.
And the same desk's clock as a face of the lock screen's (FaceWindow.qml, tests/qml/desk_face.qml).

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
QtObject {
    property var set: ({ "desk.backing": "auto", "desk.date": "auto" })
    function get(path) { return set[path] }
}
"""
DESK_WINDOW = """import QtQuick
import QtQuick.Window
// (the test's stand-in for the desk's layer-shell window: a transparent window at its box; the test lays
// what it draws over the wallpaper, the way the compositor does)
Window {
    required property var d
    required property var modelData
    property var box: null
    property var inputAreas: null
    property bool shown: true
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
FIGURE = """import QtQuick
// (an add-on's figure: something on the clock, and a message)
Item {
    property var clockWindow: null
    property var desk: null
    property Item anchorItem: null
    property Item col: null
    property Item timeRow: null
    readonly property var touch: [figure]
    onClockWindowChanged: if (clockWindow) clockWindow.setNotice("test", { active: true, priority: 1, text: "A message", color: "#ff7d92", onClick: () => 1 })
    Rectangle {
        id: figure
        width: 40; height: 40; color: "#d97757"
        x: col && timeRow && anchorItem ? col.x + timeRow.x + anchorItem.x + anchorItem.width / 2 - 20 : 0
        y: col && timeRow && clockWindow ? col.y + timeRow.y + Math.round(clockWindow.timeSize * 0.2) - 40 : 0
    }
}
"""


def stage(d):
    """The desk's files and their stand-ins in folder `d`, for qml6 to run."""
    for f in ("ClockWindow.qml", "FaceWindow.qml", "Figures.qml", "Notices.qml", "Weather.js"):
        shutil.copy(DESK / f, d / f)
    (d / "DeskWindow.qml").write_text(DESK_WINDOW)
    (d / "Figure.qml").write_text(FIGURE)
    for f in ("desk_clock.qml", "desk_face.qml"):
        shutil.copy(ROOT / "tests/qml" / f, d / f)
    (d / "Atom").mkdir()
    (d / "Atom/qmldir").write_text("module Atom\nsingleton Prefs 1.0 Prefs.qml\n")
    (d / "Atom/Prefs.qml").write_text(PREFS)
    (d / "Rice").symlink_to(ROOT / "qml/Rice")


# (the scenes read their inputs over file:// XHR: plasmashell has it allowed, a bare qml6 like CI's doesn't)
ENV = dict(QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="rhi", QSG_RHI_BACKEND="opengl", QT_FORCE_STDERR_LOGGING="1",
           QML_XHR_ALLOW_FILE_READ="1")


def render_face(clock, wall, out, shots=({},), quiet=None):
    """The desk's clock as the face in `clock` (a palette's `_clock`) over `wall` (an image fitted to its screen): one picture
    per dict of `shots` (what's set before it: tests/qml/desk_face.qml), saved to `out` with its number. Returns ([what it
    said each time], stderr)."""
    from PIL import Image
    with tempfile.TemporaryDirectory() as d:
        d = Path(d)
        stage(d)
        (d / "job.json").write_text(json.dumps({"clock": clock, "shots": list(shots), "out": str(d / "face"), "quiet": quiet}))
        (d / ".local/state/rice").mkdir(parents=True)
        (d / ".local/state/rice/addons.json").write_text(json.dumps({"addons": [], "things": {"figure": [{"key": "test", "file": str(d / "Figure.qml")}]}}))
        run = subprocess.run(["qml6", "-I", str(d), str(d / "desk_face.qml"), "--", str(d / "job.json")], env=dict(os.environ, HOME=str(d), **ENV),
                             capture_output=True, text=True, timeout=60)
        said = [json.loads(ln.split("face ", 1)[1]) for ln in run.stderr.splitlines() if "qml: face " in ln]
        for i, got in enumerate(said):
            if got["box"] and (d / f"face{i}.png").is_file():
                im = Image.open(wall).convert("RGBA")
                im.alpha_composite(Image.open(d / f"face{i}.png").convert("RGBA"), (got["box"]["x"], got["box"]["y"]))
                im.convert("RGB").save(str(out).replace(".png", f"{i}.png"))
    return said, run.stderr


def render(lay, wall, frost, w, h, backing, out, depth=None, date="auto", notice=""):
    """The clock at `lay` (layout.place()'s dict) on a w x h screen showing `wall` (an image already fitted to
    w x h) with the frost `frost`, desk.backing `backing`, desk.date `date`, the palette's `_depth` `depth` and a
    notice reading `notice` (none if empty), laid over the wallpaper and saved to `out`. Returns (what it printed,
    stderr)."""
    from PIL import Image
    with tempfile.TemporaryDirectory() as d:
        d = Path(d)
        stage(d)
        (d / "lay.json").write_text(json.dumps({k: v for k, v in lay.items() if not k.startswith("_")}))
        (d / "depth.json").write_text(json.dumps(depth))
        run = subprocess.run(["qml6", "-I", str(d), str(d / "desk_clock.qml"), "--", str(d / "lay.json"), str(wall),
                              str(frost), str(w), str(h), backing, str(d / "clock.png"),
                              str(d / "depth.json") if depth else "", date, notice], env=dict(os.environ, **ENV), capture_output=True, text=True,
                             timeout=60)
        got = next((json.loads(ln.split("clock ", 1)[1]) for ln in run.stderr.splitlines() if "qml: clock " in ln), None)
        if got is not None:
            im = Image.open(wall).convert("RGBA")
            im.alpha_composite(Image.open(d / "clock.png").convert("RGBA"), (round(got["box"]["x"]), round(got["box"]["y"])))
            im.convert("RGB").save(out)
    return got, run.stderr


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



@unittest.skipUnless(shutil.which("qml6"), "needs qml6 (qt6-declarative)")
class DeskFace(unittest.TestCase):
    """The desk's clock as a face of the lock screen's: FaceWindow with what atom/deskclock.py would give it."""
    W, H = 1600, 900

    @classmethod
    def setUpClass(cls):
        import numpy as np
        from PIL import Image
        from atom import lock
        cls.tmp = Path(tempfile.mkdtemp())
        cls.wall = cls.tmp / "wall.png"
        Image.new("RGB", (cls.W, cls.H), (30, 60, 110)).save(cls.wall)
        cls.places = lock.place(cls.wall, cls.W, cls.H, desk="desk")
        # what's near: the picture's lower half, in front of all of it
        a = np.zeros((cls.H, cls.W), np.uint8)
        a[cls.H // 2:] = 255
        cls.mask = cls.tmp / "near.png"
        Image.merge("LA", (Image.new("L", (cls.W, cls.H), 255), Image.fromarray(a))).save(cls.mask)
        cls.faces = {f.key: f.file.as_uri() for f in lock.faces()}

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmp, ignore_errors=True)

    def clock(self, face, url="", near=False, **place):
        places = {k: dict(p, **(place if k == face else {})) for k, p in self.places.items()}
        return {"face": face, "url": url or self.faces[face],
                "d": {"w": self.W, "h": self.H, "primary": "#7aa2f7", "places": places,
                      "masks": {face: self.mask.as_uri()} if near else {}}}

    def draw(self, name, clock, *shots):
        from PIL import Image
        out = self.tmp / f"{name}.png"
        said, err = render_face(clock, self.wall, out, shots or ({},))
        self.assertEqual(len(said), len(shots) or 1, err)
        return said, [Image.open(f).convert("RGB") if (f := self.tmp / f"{name}{i}.png").is_file() else None for i in range(len(said))], err

    def clean(self, err):
        self.assertEqual([ln for ln in err.splitlines() if "rror" in ln or "Warning" in ln or "not defined" in ln or "Unable" in ln], [], err)

    def lit(self, im, box):
        """The share of a box that isn't the plain wallpaper's any more."""
        import numpy as np
        a = np.asarray(im, int)[max(0, round(box[1])):round(box[1] + box[3]), max(0, round(box[0])):round(box[0] + box[2])]
        return float((np.abs(a - (30, 60, 110)).sum(axis=2) > 60).mean())

    def test_monument(self):
        (one, two), (im, near), err = self.draw("monument", self.clock("monument"), {}, {"clock": self.clock("monument", near=True), "wait": 3600})
        self.clean(err)
        p = self.places["monument"]
        for r in p["digits"]:
            self.assertGreater(self.lit(im, r), 0.05)
        self.assertEqual((one["time"], one["line"], one["areas"]), ("1936", "14° Overcast", []))           # (every click goes through it)
        for r in [*p["digits"], (p["date"]["x"], p["date"]["y"], p["date"]["w"], p["date"]["h"])]:           # all of it is in the window
            self.assertTrue(one["box"]["x"] <= r[0] and one["box"]["y"] <= r[1] and one["box"]["x"] + one["box"]["w"] >= r[0] + r[2]
                            and one["box"]["y"] + one["box"]["h"] >= r[1] + r[3], (one["box"], r))
        self.assertEqual(self.lit(im, (0, 0, self.W, 12)), 0)                                           # nothing round it is dimmed
        self.assertEqual(im.getpixel((3, self.H - 3)), (30, 60, 110))
        r = p["digits"][1]                                                                              # behind what's near
        self.assertLess(self.lit(near, (r[0], self.H // 2 + 4, r[2], r[1] + r[3] - self.H // 2 - 4)), 0.005)
        self.assertGreater(self.lit(near, (r[0], r[1], r[2], self.H // 2 - r[1] - 4)), 0.05)

    def test_still_and_orbit_take_only_their_corner(self):
        for face in ("still", "orbit"):
            (got,), (im,), err = self.draw(face, self.clock(face), {})
            self.clean(err)
            self.assertLess(got["box"]["w"] * got["box"]["h"], 0.62 * self.W * self.H, face)
            b = got["box"]
            self.assertGreater(self.lit(im, (b["x"], b["y"], b["w"], b["h"])), 0.02, face)

    def test_the_date_and_whats_playing(self):
        said, _, err = self.draw("date", self.clock("still"), {"music": "Sparkle"}, {"date": "short"}, {"date": "off"})
        self.clean(err)
        self.assertEqual([s["date"] for s in said], ["Thursday · 17 December", "Thu · 17 Dec", ""])
        self.assertEqual(said[0]["line"], "14° Overcast   ·   ♫  Sparkle")

    def test_the_minute_goes_on_past_the_hour(self):
        """Orbit's ring goes the short way round, and the window stays where it is."""
        said, _, err = self.draw("minute", self.clock("orbit"), {"time": [19, 59]}, {"time": [20, 0], "wait": 550}, {"wait": 900})
        self.clean(err)
        self.assertEqual(said[0]["turn"], 354)
        self.assertTrue(354 < said[1]["turn"] < 360, said[1])
        self.assertEqual((said[2]["turn"] % 360, said[2]["time"]), (0, "2000"))
        self.assertEqual(said[0]["box"], said[2]["box"])

    def test_a_modules_figure_and_message(self):
        for face in ("monument", "still", "orbit"):
            (got,), (im,), err = self.draw("figure-" + face, self.clock(face), {"figure": True})
            self.clean(err)
            self.assertEqual(got["message"], "A message")
            message, figure = got["areas"]                                # what takes the pointer, in the window
            p, b = got["perch"], got["box"]
            self.assertAlmostEqual(b["x"] + figure["x"] + 20, p["x"] + p["w"] / 2, delta=2)        # on the digit's top, whole
            self.assertAlmostEqual(b["y"] + figure["y"] + 40, p["y"], delta=2)
            self.assertGreaterEqual(figure["y"], 0)
            self.assertEqual(im.getpixel((round(p["x"] + p["w"] / 2), p["y"] - 20)), (0xd9, 0x77, 0x57))
            self.assertLessEqual(message["y"] + message["h"], b["h"])
            self.assertGreater(self.lit(im, (b["x"] + message["x"], b["y"] + message["y"], message["w"], message["h"])), 0.01, face)

    def test_a_face_that_doesnt_load(self):
        bad = self.tmp / "Bad.qml"
        bad.write_text("import QtQuick\nNoSuchThing { }\n")
        (got,), _, _ = self.draw("bad", self.clock("monument", bad.as_uri()), {})
        self.assertEqual(got["broken"], bad.as_uri())                     # (main.qml gives the quiet clock its place back)

    def test_back_to_the_quiet_one(self):
        said, _, err = self.draw("gone", self.clock("still"), {}, {"gone": True, "wait": 500})
        self.clean(err)
        self.assertEqual([s["shown"] for s in said], [True, False])


if __name__ == "__main__":
    unittest.main()
