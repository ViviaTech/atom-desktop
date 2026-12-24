"""The desk clock's depth effect (atom/depth.py, bin/depth.py): Plasma's wallpaper fit, the depth planes, the
placement behind a foreground (and the refusals), the mask's edges, the results in the palettes, and the
native module. No model runs here: the depth maps are drawn."""
import fcntl
import importlib.util
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import urllib.error
from pathlib import Path
from unittest import mock

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from atom import depth, modules, util  # noqa: E402


def allowed_all(cw, ch, W, H):
    def allowed(ys, xs):
        return np.ones((len(ys), len(xs)), bool)
    return allowed


class Fit(unittest.TestCase):
    """depth.fit mirrors plasma-workspace's TransientImage (Scaled and Cropped)."""

    def test_same_shape_scales_down(self):
        self.assertEqual(depth.fit(3840, 2160, 2560, 1440), (2560, 1440, (0, 0, 2560, 1440)))

    def test_wider_picture_crops_the_sides_centred(self):
        tw, th, (x, y, w, h) = depth.fit(5120, 1440, 2560, 1440)
        self.assertEqual((tw, th, y, w, h), (5120, 1440, 0, 2560, 1440))
        self.assertEqual(x, (5120 - 2560) // 2)

    def test_taller_picture_crops_top_and_bottom(self):
        tw, th, (x, y, w, h) = depth.fit(3000, 3000, 2560, 1440)
        self.assertEqual((tw, th), (2560, 2560))
        self.assertEqual((x, w, h), (0, 2560, 1440))
        self.assertEqual(y, (2560 - 1440) // 2)

    def test_smaller_picture_is_never_upscaled_when_decoded(self):
        # a 1080p picture on a 4K screen: decoded as it is; the GPU stretches the crop
        tw, th, crop = depth.fit(1920, 1080, 3840, 2160)
        self.assertEqual((tw, th, crop), (1920, 1080, (0, 0, 1920, 1080)))
        tw, th, (x, y, w, h) = depth.fit(1920, 1200, 3840, 2160)
        self.assertEqual((tw, th, w), (1920, 1200, 1920))
        self.assertEqual(h, 1080)
        self.assertEqual(y, 60)

    def test_device_size_and_regions(self):
        self.assertEqual(depth.device_size(2226, 1252, 1.15), (2560, 1440))
        self.assertEqual(depth.device_size(2400, 1350, 1.6), (3840, 2160))
        self.assertEqual(depth.region({"x": 1048, "y": 600, "w": 552, "h": 248}, 1.15), (1205, 690, 1840, 976))

    def test_picture_matches_the_crop(self):
        tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, tmp)
        im = Image.new("RGB", (400, 100), (0, 0, 0))
        ImageDraw.Draw(im).rectangle((150, 0, 249, 99), fill=(255, 255, 255))   # the middle quarter, white
        f = tmp / "w.png"
        im.save(f)
        pic = np.asarray(depth.picture(f, 200, 100).convert("L"), float)
        # covered: 400x100 on a 200x100 screen keeps the middle 200 columns, so the white band is 50..149
        self.assertLess(pic[:, :45].mean(), 10)
        self.assertGreater(pic[:, 55:145].mean(), 245)
        self.assertLess(pic[:, 155:].mean(), 10)

    def test_input_size_is_made_of_patches(self):
        w, h = depth.input_size(2560, 1440)
        self.assertEqual((w % 14, h % 14, h), (0, 0, depth.INPUT))
        w, h = depth.input_size(1440, 2560)
        self.assertEqual((w, h % 14), (depth.INPUT, 0))


def scene(W=240, H=135, horizon=None, figure=None, ramp=False):
    """A drawn depth map: a far sky, optionally a smooth ground ramp, and a near figure (a column with a
    round top) at figure=(x, top, width), in cell units of a W x H grid at 4 samples per cell."""
    k = 4
    d = np.full((H * k, W * k), 0.1, np.float32)
    if ramp:
        rows = np.linspace(0, 1, H * k, dtype=np.float32)[:, None]      # the ground from the horizon down
        d = np.maximum(d, np.where(rows > 0.4, 0.1 + (rows - 0.4) / 0.6 * 0.8, 0.1))
    if figure:
        fx, ftop, fw = figure
        x0, x1 = fx * k, (fx + fw) * k
        yy, xx = np.mgrid[0:H * k, 0:W * k]
        r = fw * k / 2
        cx, cy = (x0 + x1) / 2, ftop * k + r
        body = (xx >= x0) & (xx < x1) & (yy >= cy)
        head = (xx - cx) ** 2 + (yy - cy) ** 2 <= r * r
        d[body | head] = 0.85
    return d


class Placement(unittest.TestCase):
    def setUp(self):
        self.W, self.H = 240, 135
        self.cost = np.full((self.H, self.W), 0.05)

    def box(self):
        return 60, 27

    def test_planes_split_near_from_far(self):
        ps = depth.planes(scene(figure=(150, 60, 20)))
        self.assertTrue(ps)
        self.assertTrue(all(0.1 < p["t"] < 0.85 for p in ps))
        self.assertGreater(max(p["sep"] for p in ps), 0.5)

    def test_flat_picture_has_no_plane(self):
        self.assertEqual(depth.planes(np.full((100, 100), 0.4, np.float32)), [])

    def test_clock_goes_behind_the_figure_top(self):
        cw, ch = self.box()
        d = scene(figure=(160, 70, 22))
        pick = depth.choose(d, self.cost, (cw, ch), allowed_all(cw, ch, self.W, self.H))
        self.assertIsNotNone(pick)
        f = depth.footprint(cw, ch, pick["align"])
        d0, d1, x0, x1 = f["digits"]
        # the figure (columns 160..181, top row 70) reaches into the digits from below
        self.assertTrue(pick["x"] + x0 < 181 and 160 < pick["x"] + x1)
        self.assertTrue(pick["y"] + d0 < 70 < pick["y"] + d1)
        self.assertGreaterEqual(pick["cover"], depth.COVER[0])
        self.assertLessEqual(pick["cover"], depth.COVER[1])

    def test_a_smooth_slope_is_not_an_object(self):
        cw, ch = self.box()
        pick = depth.choose(scene(ramp=True), self.cost, (cw, ch), allowed_all(cw, ch, self.W, self.H))
        self.assertIsNone(pick)

    def test_only_allowed_spots(self):
        cw, ch = self.box()
        d = scene(figure=(160, 70, 22))

        def nowhere(ys, xs):
            return np.zeros((len(ys), len(xs)), bool)
        self.assertIsNone(depth.choose(d, self.cost, (cw, ch), nowhere))

    def test_a_figure_filling_the_screen_is_refused(self):
        cw, ch = self.box()
        d = scene()                             # near all over but a band at the top: no spot leaves the
        d[10 * 4:] = 0.85                       # time readable (the info above it and the digits' top clear)
        self.assertIsNone(depth.choose(d, self.cost, (cw, ch), allowed_all(cw, ch, self.W, self.H)))

    def test_footprint_stays_in_the_box(self):
        for cw, ch in ((60, 27), (30, 14), (90, 40)):
            for align in ("left", "right"):
                f = depth.footprint(cw, ch, align)
                d0, d1, x0, x1 = f["digits"]
                i0, i1, ix0, ix1 = f["info"]
                self.assertTrue(0 <= x0 < x1 <= cw and 0 <= d0 < d1 <= ch)
                self.assertTrue(0 <= ix0 < ix1 <= cw and 0 <= i0 < i1 <= d0)

    def test_the_plain_score_is_comparable(self):
        self.assertAlmostEqual(depth.plain_score(self.cost, 10, 10, 60, 27, "left", pull=0), 0.05)


class Mask(unittest.TestCase):
    def test_edges_follow_the_picture(self):
        """A 2560x1440 picture with a sharp disk (radius 160) and a coarse depth disk 4 px too big (as the
        model's quarter-size depth is): the mask's edge moves toward the picture's and stays soft."""
        tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, tmp)
        pw, ph, k = 2560, 1440, 4
        im = Image.new("RGB", (pw, ph), (30, 60, 140))
        ImageDraw.Draw(im).ellipse((1120, 560, 1440, 880), fill=(240, 200, 120))
        f = tmp / "w.png"
        im.save(f)
        yd, xd = np.mgrid[0:ph // k, 0:pw // k]
        d = np.where(np.hypot((xd + 0.5) * k - 1280, (yd + 0.5) * k - 720) < 164, 0.9, 0.1).astype(np.float32)
        rect = (1040, 480, 1520, 960)
        m = depth.mask(f, d, pw, ph, rect, 0.5, 0.8).astype(float) / 255
        self.assertEqual(m.shape, (480, 480))
        yy, xx = np.mgrid[rect[1]:rect[3], rect[0]:rect[2]]
        r = np.hypot(xx + 0.5 - 1280, yy + 0.5 - 720)
        self.assertGreater(m[r < 150].mean(), 0.97)         # inside the subject
        self.assertLess(m[r > 172].mean(), 0.03)            # outside it
        edge = next(a for a in range(140, 190) if m[(r >= a) & (r < a + 1)].mean() < 0.5)
        self.assertTrue(158 <= edge < 164, edge)            # pulled toward the picture's edge (160)
        soft = m[(r >= 150) & (r < 172)]
        self.assertTrue(((soft > 0.05) & (soft < 0.95)).any())


class Results(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp)
        self.saved = (depth.DIR, depth.QUEUE, depth.STATUS, util.STATE, util.SETTINGS)
        depth.DIR = self.tmp / "cache"
        depth.QUEUE = depth.DIR / "queue.json"
        depth.STATUS = depth.DIR / "status.json"
        util.STATE = self.tmp / "state"
        util.SETTINGS = self.tmp / "settings.json"
        self.img = self.tmp / "wall.png"
        Image.new("RGB", (64, 36), (10, 20, 30)).save(self.img)
        self.s = {"name": "DP-1", "w": 2560, "h": 1440, "image": str(self.img), "display": {"scale": 1.0}}

    def tearDown(self):
        depth.DIR, depth.QUEUE, depth.STATUS, util.STATE, util.SETTINGS = self.saved
        for f in util._locks.values():
            f.close()
        util._locks.clear()

    def settings(self, on):
        util.SETTINGS.write_text(json.dumps({"modules": {"depth": {"mode": "on" if on else "off"}}}))

    def test_nothing_while_off(self):
        self.settings(False)
        self.assertIsNone(depth.lookup(str(self.img), self.s))
        self.assertFalse(depth.request([self.s]))
        self.assertFalse(depth.QUEUE.exists())

    def test_a_result_reaches_only_its_wallpapers_palette(self):
        self.settings(True)
        mask = depth.DIR / "m.png"
        mask.parent.mkdir(parents=True)
        Image.new("LA", (4, 4)).save(mask)
        lay = {"clock": {"x": 8, "y": 16, "w": 64, "h": 32}, "media": {}, "ink": "light", "align": "left"}
        r = {"version": depth.VERSION, "image": str(self.img), "layout": dict(lay, arrangement="depth"),
             "depth": {"mask": str(mask), "box": lay["clock"], "region": [8, 16, 72, 48], "scale": 1.0}}
        depth._save(str(self.img), self.s, r)
        self.assertEqual(depth.lookup(str(self.img), self.s)["depth"]["mask"], str(mask))
        util.STATE.mkdir(parents=True)
        pal = util.STATE / "palette-DP-1.json"
        pal.write_text(json.dumps({"_wallpaper": str(self.img), "_layout": lay, "primary": "#123456"}))
        other = dict(self.s, name="DP-2")
        (util.STATE / "palette-DP-2.json").write_text(json.dumps({"_wallpaper": "/elsewhere.png", "_layout": lay}))
        self.assertEqual(depth.apply([(self.s, r), (other, r)]), 1)
        p = json.loads(pal.read_text())
        self.assertEqual(p["_depth"]["mask"], str(mask))
        self.assertEqual(p["_layout"]["arrangement"], "depth")
        self.assertEqual(p["primary"], "#123456")
        self.assertNotIn("_depth", json.loads((util.STATE / "palette-DP-2.json").read_text()))
        # the plain clock's result takes the effect out again
        plain = dict(r, layout=lay, depth=None)
        depth.apply([(self.s, plain)])
        p = json.loads(pal.read_text())
        self.assertNotIn("_depth", p)
        self.assertNotIn("arrangement", p["_layout"])

    def test_a_lost_mask_means_no_result(self):
        self.settings(True)
        r = {"image": str(self.img), "layout": {}, "depth": {"mask": str(self.tmp / "gone.png")}}
        depth._save(str(self.img), self.s, r)
        self.assertIsNone(depth.lookup(str(self.img), self.s))

    def test_request_queues_what_has_no_result(self):
        self.settings(True)
        started = []
        orig = depth.start
        depth.start = lambda: started.append(1)
        try:
            self.assertTrue(depth.request([self.s, dict(self.s, name="X", image="")]))
        finally:
            depth.start = orig
        q = json.loads(depth.QUEUE.read_text())
        self.assertEqual([s["name"] for s in q["screens"]], ["DP-1"])
        self.assertEqual(started, [1])

    def test_keys_change_with_the_screen(self):
        a = depth.result_key(str(self.img), self.s)
        self.assertNotEqual(a, depth.result_key(str(self.img), dict(self.s, w=1920)))
        self.assertNotEqual(a, depth.result_key(str(self.img), dict(self.s, display={"scale": 1.25})))


class FakeModel:
    """Stands in for the depth model's session: near where the picture is red (the hill), far elsewhere."""
    class Input:
        name = "pixel_values"

    def get_inputs(self):
        return [self.Input()]

    def run(self, _, feeds):
        x = feeds["pixel_values"]
        return [x[:, 0] - x[:, 2]]


class Compute(Results):
    """depth.compute end to end on a drawn wallpaper (layout.place's own analysis, no model): a red mountain
    whose slope rises into the bottom right of a calm sky."""

    def test_the_clock_goes_behind_the_mountain(self):
        self.settings(True)
        img = self.tmp / "mountain.png"
        im = Image.new("RGB", (2560, 1440), (40, 70, 130))
        ImageDraw.Draw(im).polygon([(1500, 1440), (2150, 700), (2560, 980), (2560, 1440)], fill=(230, 80, 50))
        im.save(img)
        s = dict(self.s, image=str(img))
        r = depth.compute(str(img), s, FakeModel())
        self.assertIsNotNone(r["depth"])
        lay = r["layout"]
        self.assertEqual(lay["arrangement"], "depth")
        self.assertFalse([k for k in lay if k.startswith("_")])         # (no maps: it's saved as JSON)
        self.assertIsInstance(lay["backing"], bool)
        self.assertIn(lay["ink"], ("light", "dark"))
        x0, y0, x1, y1 = r["depth"]["region"]
        m = Image.open(r["depth"]["mask"])
        self.assertEqual((m.mode, m.size), ("LA", (x1 - x0, y1 - y0)))
        a = np.asarray(m.getchannel("A"), float) / 255
        self.assertTrue(0.01 < a.mean() < 0.4)                          # some of the box, never most
        self.assertTrue(depth.COVER[0] <= r["depth"]["cover"] <= depth.COVER[1])
        self.assertLess(a[: a.shape[0] // 2].mean(), 0.02)              # the date and status line stay clear
        self.assertEqual(depth.lookup(str(img), s)["depth"]["mask"], r["depth"]["mask"])
        self.assertEqual(json.loads(json.dumps(r)), depth.lookup(str(img), s))

    def test_a_calm_sky_keeps_the_plain_clock(self):
        self.settings(True)
        img = self.tmp / "sky.png"
        Image.new("RGB", (2560, 1440), (40, 70, 130)).save(img)
        r = depth.compute(str(img), dict(self.s, image=str(img)), FakeModel())
        self.assertIsNone(r["depth"])
        self.assertNotIn("arrangement", r["layout"])
        self.assertIsNotNone(depth.lookup(str(img), dict(self.s, image=str(img))))      # (a result: plain)


class Module(unittest.TestCase):
    def test_native_opt_in_desk_module(self):
        m = modules.get("depth")
        self.assertEqual(m["tier"], "native")
        self.assertFalse(modules.is_enabled("depth", {}))
        self.assertTrue(modules.is_enabled("depth", {"modules": {"depth": {"mode": "on"}}}))
        self.assertTrue(m["desk"])
        script = ROOT / m["setup"]
        self.assertTrue(script.is_file() and os.access(script, os.X_OK))
        self.assertIn("depth", modules.desk_flags({}))

    def test_importing_needs_no_model_runtime(self):
        code = "import sys; sys.path.insert(0, %r); import atom.depth, atom.screens; " \
               "print('onnxruntime' in sys.modules, 'numpy' in sys.modules)" % str(ROOT)
        out = subprocess.run([sys.executable, "-c", code], capture_output=True, text=True, check=True).stdout
        self.assertEqual(out.split(), ["False", "False"])

    def test_the_model_is_pinned_and_credited(self):
        self.assertRegex(depth.MODEL["sha256"], r"^[0-9a-f]{64}$")
        self.assertNotIn("/resolve/main/", depth.MODEL["url"])
        self.assertEqual(depth.MODEL["license"], "Apache-2.0")
        credits = (ROOT / "atom/data/credits.json").read_text()
        self.assertIn("Depth Anything V2 Small", credits)
        reqs = [ln for ln in depth.REQUIREMENTS.read_text().splitlines() if ln and not ln.startswith("#")]
        self.assertTrue(reqs and all("==" in ln for ln in reqs))

    def test_status_runs_on_the_system_python(self):
        env = dict(os.environ, ATOM_DEPTH_CACHE=tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, env["ATOM_DEPTH_CACHE"])
        out = subprocess.run([str(ROOT / "bin/depth.py"), "status"], capture_output=True, text=True, env=env,
                             check=True).stdout
        s = json.loads(out)
        self.assertIn("installed", s)
        self.assertIn("enabled", s)


class Job(unittest.TestCase):
    """bin/depth.py's job when it can't have what it needs. The setup and nm-online are stand-ins."""

    def setUp(self):
        spec = importlib.util.spec_from_file_location("depth_job", ROOT / "bin/depth.py")
        self.job = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.job)
        self.t = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.slept, self.tries, self.want = [], [], True
        for obj, name, v in ((depth, "DIR", self.t), (depth, "STATUS", self.t / "status.json"), (depth, "QUEUE", self.t / "queue.json"),
                             (self.job, "LOCK", self.t / "job.lock"), (self.job, "WAITING", self.t / "waiting.lock"), (self.job, "AGAIN", self.t / "again"),
                             (self.job, "wanted", lambda: self.want), (os, "nice", lambda n: None), (util, "warn", self.warn)):
            self.enterContext(mock.patch.object(obj, name, v))
        self.enterContext(mock.patch.object(self.job.time, "sleep", self.slept.append))
        self.enterContext(mock.patch.dict(os.environ, PATH=str(self.t)))
        self.log = []
        self.nm(0)

    def warn(self, msg, *args):
        self.log.append(msg % args)

    def nm(self, code):
        (self.t / "nm-online").write_text(f"#!/bin/sh\nexit {code}\n")
        (self.t / "nm-online").chmod(0o755)

    def run_with(self, *errors):
        """The job, its setup failing with each of `errors` in turn, then working."""
        left = list(errors)

        def setup():
            self.tries.append(depth.status().get("why"))
            if left:
                raise left.pop(0)
        with mock.patch.object(self.job, "setup", setup):
            return self.job.job()

    PIP = subprocess.CalledProcessError(1, ["/home/x/python", "-m", "pip"], stderr=b"WARNING: Retrying after connection broken by "
                                        b"'NewConnectionError: Failed to establish a new connection: [Errno -3] Temporary failure in name resolution'\n"
                                        b"ERROR: No matching distribution found for numpy==2.3.5")

    def test_it_goes_on_by_itself_once_theres_a_connection(self):
        gone = urllib.error.URLError(OSError(-3, "Temporary failure in name resolution"))
        self.assertEqual(self.run_with(self.PIP, gone, TimeoutError("The read operation timed out")), 0)
        self.assertEqual(self.tries, [None, "offline", "offline", "offline"])
        self.assertEqual(self.slept, [60, 120, 240])                    # (there seems to be one, and nothing comes: less and less often)
        self.assertEqual((depth.status()["state"], depth.status()["why"]), ("ready", ""))

    def test_words_for_the_page_and_the_rest_for_the_log(self):
        self.want = False                                               # (turned off meanwhile: it doesn't go on)
        for e, why in ((self.PIP, "offline"), (OSError(28, "No space left on device"), "disk"),
                       (subprocess.CalledProcessError(1, "pip", stderr=b"ERROR: No matching distribution found for numpy==2.3.5"), "setup"),
                       (urllib.error.HTTPError("https://x", 404, "Not Found", {}, None), "setup"), (RuntimeError("checksum mismatch"), "setup")):
            with self.subTest(str(e)):
                self.tries.clear()
                self.log.clear()
                self.assertEqual(self.run_with(e), 1)
                s = depth.status()
                self.assertEqual((s["state"], s["why"], s["message"]), ("error", why, self.job.SAYS[why]))
                self.assertEqual(len(self.tries), 1)
                self.assertIn(str(e), self.log[0])

    def test_try_again_doesnt_wait_for_the_one_that_waits(self):
        with open(self.job.WAITING, "w") as f:
            fcntl.flock(f, fcntl.LOCK_EX)
            self.assertEqual(self.run_with(self.PIP), 1)                # (one waits already: this one says so and is gone)
            self.assertEqual(self.run_with(), 0)
        self.assertEqual(self.slept, [])

    def test_a_download_that_breaks_off(self):
        class Half(io.BytesIO):
            headers = {"Content-Length": "100"}
        with mock.patch.object(self.job.urllib.request, "urlopen", lambda *a, **k: Half(b"x" * 40)), self.assertRaises(ConnectionError) as c:
            self.job.download("https://x/model", self.t / "m/model", "0", 100)
        self.assertEqual(self.job.failed("setup", c.exception), "offline")
        self.assertFalse((self.t / "m/model").exists())


if __name__ == "__main__":
    unittest.main()
