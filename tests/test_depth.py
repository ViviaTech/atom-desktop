"""The depth effect (atom/depth.py, bin/depth.py): Plasma's wallpaper fit, the depth planes, the quiet clock's
place behind a foreground (and the refusals), the mask's edges, what's kept of a picture, the job, and the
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
from atom.desk import show  # noqa: E402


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

    def test_device_size(self):
        self.assertEqual(depth.device_size(2226, 1252, 1.15), (2560, 1440))
        self.assertEqual(depth.device_size(2400, 1350, 1.6), (3840, 2160))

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
    """What's kept of a picture: its depth, and a picture of what's nearer than something's place in it."""

    def setUp(self):
        self.t = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.started = []
        for obj, name, v in ((depth, "DIR", self.t / "depth"), (depth, "QUEUE", self.t / "depth/queue.json"), (depth, "STATUS", self.t / "depth/status.json"),
                             (depth, "start", lambda: self.started.append(1)), (util, "STATE", self.t / "state"), (util, "CACHE", self.t / "cache"),
                             (util, "SETTINGS", self.t / "settings.json"), (util, "HOME", self.t)):
            self.enterContext(mock.patch.object(obj, name, v))
        self.addCleanup(lambda: ([f.close() for f in util._locks.values()], util._locks.clear()))
        self.img = self.t / "wall.png"
        Image.new("RGB", (64, 36), (10, 20, 30)).save(self.img)
        self.s = {"name": "DP-1", "id": "Q", "x": 0, "y": 0, "w": 2560, "h": 1440, "main": True, "image": str(self.img), "display": {"scale": 1.0}}

    def test_whats_near_is_made_once(self):
        d = np.zeros((36, 64), np.float32)
        d[18:] = 0.9
        self.assertTrue(depth.lacks(self.img, self.s, []))
        depth.save_depth(d, depth.map_of(self.img, self.s))
        self.assertEqual((depth.lacks(self.img, self.s, []), depth.lacks(self.img, self.s, [0.5])), (False, True))
        f = depth.make_near(self.img, self.s, 0.5, d)
        self.assertEqual((f, depth.lacks(self.img, self.s, [0.5])), (depth.near(self.img, self.s, 0.5), False))
        with Image.open(f) as im:
            a = np.asarray(im.getchannel("A"))
            self.assertEqual((im.mode, im.size), ("LA", (2560, 1440)))
        self.assertTrue(a[:600].max() < 10 and a[900:].min() > 245)
        with mock.patch.object(depth, "mask", side_effect=AssertionError("made again")):
            depth.make_near(self.img, self.s, 0.5, d)

    def test_kept_by_the_picture_the_screen_and_the_place(self):
        a = depth.near(self.img, self.s, 0.5)
        for s in (dict(self.s, w=1920), dict(self.s, display={"scale": 1.25})):
            self.assertNotEqual(a, depth.near(self.img, s, 0.5))
        self.assertNotEqual(a, depth.near(self.img, self.s, 0.51))
        self.assertEqual(a, depth.near(self.img, dict(self.s, name="DP-9", x=100), 0.5), "two screens alike share it")
        os.utime(self.img, (1, 1))
        self.assertNotEqual(a, depth.near(self.img, self.s, 0.5))

    def test_told_where_to_stand(self):
        d = np.zeros((90, 160), np.float32)
        d[:], d[40:], d[60:], d[75:] = 0.05, 0.3, 0.6, 1
        ts = [p["t"] for p in depth.planes(d)]
        self.assertEqual(len(ts), 3)
        self.assertEqual([[p["t"] for p in depth.cut(d, w)] for w in ("far", "nearest", "behind")], [ts[:1], ts[-1:], ts[1:2]])
        self.assertEqual(depth.cut(np.zeros((90, 160), np.float32), "nearest"), [])

    def test_the_picture_in_its_pieces(self):
        """A green ground before a blue sky, somebody red on it: the back has neither, the ground has nobody on it, and one over the other they're
        the picture."""
        im = Image.new("RGB", (2560, 1440), (30, 60, 200))
        ImageDraw.Draw(im).rectangle((0, 800, 2560, 1440), fill=(30, 160, 40))
        ImageDraw.Draw(im).rectangle((1100, 500, 1400, 1440), fill=(220, 30, 30))
        im.save(self.img)
        d = np.full((144, 256), 0.05, np.float32)
        d[80:] = 0.5
        d[50:, 110:141] = 0.95
        self.assertEqual(depth.apart(self.img, self.s), [])
        depth.save_depth(d, depth.map_of(self.img, self.s))
        some = depth.make_apart(self.img, self.s, d)
        self.assertEqual([p["t"] for p in some], [0.0] + [round(p["t"], 3) for p in depth.planes(d)])
        self.assertEqual((some, len(some)), (depth.apart(self.img, self.s), 3))
        ims = [Image.open(p["file"]).convert("RGBA") for p in some]
        self.assertEqual({i.size for i in ims}, {(1600, 900)})
        back, ground, them = (np.asarray(i).astype(int) for i in ims)
        self.assertEqual(back[..., 3].min(), 255)
        self.assertTrue((back[..., 2] > back[..., 0] + 60).all() and (back[..., 2] > back[..., 1] + 60).all(), "something of what's near is left on the back")
        self.assertTrue(ground[340, 780, 3] > 250 and ground[700, 100, 3] > 250 and ground[200, 100, 3] < 5)
        self.assertGreater(ground[700, 780, 1], ground[700, 780, 0] + 60, "they're still on the ground")
        self.assertTrue(them[700, 780, 3] > 250 and them[700, 780, 0] > 200 and them[700, 100, 3] < 5)
        whole = ims[0]
        for i in ims[1:]:
            whole = Image.alpha_composite(whole, i)
        off = np.abs(np.asarray(whole.convert("RGB")).astype(int) - np.asarray(im.resize((1600, 900))).astype(int)).max(axis=2)
        self.assertLess((off > 40).mean(), 0.01)
        with mock.patch.object(depth, "mask", side_effect=AssertionError("made again")):
            depth.make_apart(self.img, self.s, d)

    def test_the_queue(self):
        self.assertFalse(depth.request([]))
        self.assertFalse(depth.QUEUE.exists() or self.started)
        self.assertTrue(depth.request([self.s, dict(self.s, name="DP-2")]))
        self.assertTrue(depth.request([dict(self.s, image="/other.png")]))
        q = json.loads(depth.QUEUE.read_text())["screens"]
        self.assertEqual({s["name"]: s["image"] for s in q}, {"DP-1": "/other.png", "DP-2": str(self.img)})
        self.assertEqual(self.started, [1, 1])
        depth.request([self.s], apart=True)
        depth.request([self.s, dict(self.s, name="DP-2")])              # (somebody else asks for its depth meanwhile)
        self.assertEqual({s["name"]: s.get("apart") for s in json.loads(depth.QUEUE.read_text())["screens"]}, {"DP-1": True, "DP-2": None})

    def test_what_nobody_looks_at_goes(self):
        depth.DIR.mkdir()
        old, new = depth.DIR / "a-depth.png", depth.DIR / "b-3-500.png"
        for f in (old, new):
            f.write_bytes(b"x")
        os.utime(old, (1, 1))
        depth.tidy()
        self.assertEqual((old.exists(), new.exists()), (False, True))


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
    """bin/depth.py's `compute`, end to end on a drawn wallpaper: a red mountain whose slope rises into the bottom right of a calm
    sky. Its masks are there when it's done, and the desktop says so."""

    def setUp(self):
        super().setUp()
        spec = importlib.util.spec_from_file_location("depth_compute", ROOT / "bin/depth.py")
        self.job = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.job)
        self.enterContext(mock.patch.object(depth, "session", lambda path: self.opened.append(path) or FakeModel()))
        self.enterContext(mock.patch("atom.presets.current_theme", lambda ss=None: ""))
        self.opened = []

    def run_on(self, im, **desk):
        """The clock as the desktop's file has it after the job looked at the picture `im`."""
        util.save_json(util.SETTINGS, {"version": 5, "modules": {"depth": {"mode": "on"}}, "desk": {"widgets": ["clock"]} | desk})
        im.save(self.img)
        show.publish([self.s])
        self.assertEqual([s["name"] for s in json.loads(depth.QUEUE.read_text())["screens"]], ["DP-1"])
        self.assertEqual(self.job.compute(), 0)
        self.assertFalse(depth.QUEUE.exists())
        return json.loads(show.file("DP-1").read_text())["widgets"][0]

    def test_the_clock_goes_behind_the_mountain(self):
        im = Image.new("RGB", (2560, 1440), (40, 70, 130))
        ImageDraw.Draw(im).polygon([(1500, 1440), (2150, 700), (2560, 980), (2560, 1440)], fill=(230, 80, 50))
        e = self.run_on(im)
        p, b = e["face"]["d"]["place"], e["box"]
        self.assertEqual((p["arrangement"], e["ink"] in ("light", "dark")), ("depth", True))
        with Image.open(e["mask"].removeprefix("file://")) as m:
            self.assertEqual((m.mode, m.size), ("LA", (2560, 1440)))
            a = np.asarray(m.getchannel("A"), float)[b["y"]:b["y"] + b["h"], b["x"]:b["x"] + b["w"]] / 255
        self.assertTrue(0.01 < a.mean() < 0.4)                          # some of the box, never most
        self.assertLess(a[: a.shape[0] // 2].mean(), 0.02)              # the date and status line stay clear
        self.assertEqual(len(self.opened), 1)
        show.again()                                                    # (all of it is on file now)
        self.assertFalse(depth.QUEUE.exists())

    def test_the_page_asks_for_the_pieces(self):
        im = Image.new("RGB", (2560, 1440), (40, 70, 130))
        ImageDraw.Draw(im).polygon([(1500, 1440), (2150, 700), (2560, 980), (2560, 1440)], fill=(230, 80, 50))
        self.run_on(im)
        there = lambda: json.loads(show.file("DP-1").read_text())["apart"]
        self.assertEqual(there(), [])
        self.assertFalse(show.apart("DP-7"))
        self.assertTrue(show.apart("DP-1"))
        self.assertEqual(self.job.compute(), 0)
        self.assertGreater(len(there()), 1)
        self.assertTrue(all(Path(p["url"].removeprefix("file://")).is_file() for p in there()))
        self.assertEqual(len(self.opened), 1, "the depth was on file")

    def test_a_calm_sky_keeps_the_plain_clock(self):
        e = self.run_on(Image.new("RGB", (2560, 1440), (40, 70, 130)))
        self.assertEqual((e["mask"], e["face"]["d"]["place"].get("arrangement", "")), ("", ""))


class Module(unittest.TestCase):
    def test_native_opt_in_desk_module(self):
        m = modules.get("depth")
        self.assertEqual(m.tier, "native")
        self.assertFalse(modules.is_enabled("depth", {}))
        self.assertTrue(modules.is_enabled("depth", {"modules": {"depth": {"mode": "on"}}}))
        self.assertTrue(m.desk and m.seen)
        script = m.setup
        self.assertTrue(script.is_file() and os.access(script, os.X_OK))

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


class HeroNear(unittest.TestCase):
    """depth.hero_near: 774 px wide greyscale PNG, hero's own proportions, p2..p98 -> 0..255, MaxFilter(19), GaussianBlur(6.5)."""

    def test_scaling_percentiles_maxfilter_and_gaussian_blur(self):
        from PIL import ImageFilter

        tmp = Path(self.enterContext(tempfile.TemporaryDirectory()))
        hero = tmp / "hero.jpg"
        Image.new("RGB", (1920, 620), (40, 40, 40)).save(hero, format="JPEG")

        class OutlierRampModel:
            class Input:
                name = "pixel_values"

            def get_inputs(self):
                return [self.Input()]

            def run(self, _, feeds):
                _, _, h, w = feeds["pixel_values"].shape
                d = np.full((h, w), 10.0, np.float32)
                # Foreground block in the middle at 20.0 (25% of area -> p98 == 20.0, p2 == 10.0)
                d[h // 4:3 * h // 4, w // 4:3 * w // 4] = 20.0
                # 0.5% extreme low outliers and 0.5% extreme high outliers must be clipped by p2/p98
                d[0, :w // 2] = -5000.0
                d[-1, :w // 2] = 5000.0
                return [d[None]]

        out = depth.hero_near(hero, OutlierRampModel())
        self.assertEqual(out.mode, "L")
        self.assertEqual(out.size, (774, 250))

        # Reference computed directly from the same model output
        mh, mw = depth.input_size(1920, 620)[1], depth.input_size(1920, 620)[0]
        raw = OutlierRampModel().run(None, {"pixel_values": np.zeros((1, 3, mh, mw), np.float32)})[0][0]
        lo, hi = np.percentile(raw, (2, 98))
        self.assertAlmostEqual(float(lo), 10.0, places=3)
        self.assertAlmostEqual(float(hi), 20.0, places=3)
        norm = np.clip((raw - lo) / (hi - lo), 0.0, 1.0).astype(np.float32)
        u8 = (np.asarray(Image.fromarray(norm, "F").resize((774, 250), Image.BILINEAR), np.float32) * 255 + 0.5).astype(np.uint8)
        expected = Image.fromarray(u8, "L").filter(ImageFilter.MaxFilter(19)).filter(ImageFilter.GaussianBlur(6.5))
        self.assertTrue(np.array_equal(np.asarray(out), np.asarray(expected)))

        arr = np.asarray(out)
        # Center of foreground is 255; far background away from the dilated edge is 0
        self.assertEqual(int(arr[125, 387]), 255)
        self.assertEqual(int(arr[10, 760]), 0)
        # MaxFilter(19) expanded the block edge outward by 9 px (193.5 -> 184.5), then GaussianBlur(6.5) softened it:
        # at x = 186 (7.5 px outside original edge, 1.5 px inside dilated edge) it stays well above midpoint (~160 vs ~32 undilated)
        self.assertGreater(int(arr[125, 186]), 140)
        # And the blurred border contains intermediate greyscale values
        band = arr[125, 165:195]
        self.assertTrue(((band > 15) & (band < 240)).any())

    def test_flat_depth_and_extreme_aspect_ratio_and_atomic_save(self):
        tmp = Path(self.enterContext(tempfile.TemporaryDirectory()))
        flat_hero = tmp / "strip.png"
        Image.new("RGB", (4000, 100), (120, 120, 120)).save(flat_hero)

        seen_shapes = []

        class FlatModel:
            class Input:
                name = "pixel_values"

            def get_inputs(self):
                return [self.Input()]

            def run(self, _, feeds):
                x = feeds["pixel_values"]
                seen_shapes.append(x.shape)
                return [np.full((1, x.shape[2], x.shape[3]), 3.5, np.float32)]

        dest = tmp / "out/strip-near.png"
        depth.make_hero_near(flat_hero, dest, FlatModel())
        self.assertTrue(dest.is_file())
        self.assertEqual(len(seen_shapes), 1)
        self.assertLessEqual(max(seen_shapes[0][2], seen_shapes[0][3]), 2044)
        with Image.open(dest) as im:
            self.assertEqual(im.mode, "L")
            self.assertEqual(im.size, (774, round(100 * 774 / 4000)))
            self.assertEqual(im.getextrema(), (0, 0))
        # Second call does not re-run the model when file exists
        depth.make_hero_near(flat_hero, dest, lambda: (_ for _ in ()).throw(AssertionError("re-ran")))


if __name__ == "__main__":
    unittest.main()
