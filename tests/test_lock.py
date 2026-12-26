"""Atom's lock screen (atom/lock.py, qml/AtomLock, wallpapers/com.viviatech.lock): where each face's time goes on a
picture, what's written for Plasma's greeter and when it's switched on, and the faces drawn offscreen. The greeter
itself, on two screens and with everything broken: tools/nested/test-lock.sh."""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import numpy as np
from PIL import Image, ImageDraw

import added
from atom import changes, depth, kde, lock, options, util

LOCK = util.ROOT / "qml/AtomLock"


def scene(path, w=1600, h=900, figure=(740, 330, 860, 900), sky=(30, 60, 110)):
    """A plain sky with somebody standing in it, and its depth map: them near, the ground rising to them."""
    im = Image.new("RGB", (w, h), sky)
    ImageDraw.Draw(im).rectangle(figure, fill=(200, 90, 60))
    im.save(path)
    d = np.zeros((h // 4, w // 4), np.float32)
    x0, y0, x1, y1 = (v // 4 for v in figure)
    d[y0:y1, x0:x1] = 0.8
    return d


class Places(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.img = Path(self.tmp.name) / "wall.png"

    def test_everything_stays_on_the_screen(self):
        d = scene(self.img)
        for w, h in ((2226, 1252), (1536, 864), (3440, 1440), (1252, 2226), (1280, 1024), (1920, 1080)):
            for dm in (None, d):
                p = lock.place(self.img, w, h, dm)
                f = p["monument"]["size"]
                for x, y, dw, dh in p["monument"]["digits"]:
                    self.assertTrue(-1 <= x and x + dw <= w + 1 and 0 <= y and y + dh <= h, (w, h, x, y, dw, dh))
                    self.assertAlmostEqual(dh, f * lock.CAP, delta=1)
                for b in (p["still"]["box"], p["monument"]["date"]):
                    self.assertTrue(b["x"] >= 0 and b["y"] >= 0 and b["x"] + b["w"] <= w and b["y"] + b["h"] <= h, (w, h, b))
                o = p["orbit"]
                self.assertTrue(o["r"] <= o["x"] <= w - o["r"] and o["r"] <= o["y"] <= h - o["r"], (w, h, o))

    def test_the_time_stands_behind_whats_near(self):
        d = scene(self.img)
        p = lock.place(self.img, 1600, 900, d)["monument"]
        self.assertIsNotNone(p["plane"])
        self.assertLess(p["plane"], 0.8)
        grid = lock._Grid(lock_scene(self.img), d)
        fg = grid.near(p["plane"])[0]
        cover = [float(fg[grid.cells(r)].mean()) for r in p["digits"]]
        self.assertTrue(lock.COVER[0] <= sum(cover) / 4 <= lock.COVER[1], cover)
        self.assertLessEqual(max(cover), lock.SLOT + 0.02)
        self.assertIsNone(lock.place(self.img, 1600, 900)["monument"]["plane"])        # (no depth: in front of it all)

    def test_somebody_who_fills_a_side_gets_the_other(self):
        d = scene(self.img, figure=(60, 40, 760, 900))
        p = lock.place(self.img, 1600, 900, d)["monument"]
        self.assertGreater(min(r[0] for r in p["digits"]), 640)          # beside them, two over two
        self.assertGreater(p["digits"][2][1], p["digits"][0][1])

    def test_ink(self):
        for sky, want in (((20, 30, 50), "light"), ((240, 240, 235), "dark")):
            scene(self.img, sky=sky)
            p = lock.place(self.img, 1600, 900)
            self.assertEqual({p["monument"]["ink"], p["still"]["ink"], p["orbit"]["ink"], p["monument"]["date"]["ink"]}, {want})

    def test_the_date_is_off_the_time(self):
        scene(self.img)
        p = lock.place(self.img, 2226, 1252)["monument"]
        b = p["date"]
        for x, y, w, h in p["digits"]:
            self.assertFalse(b["x"] < x + w and x < b["x"] + b["w"] and b["y"] < y + h and y < b["y"] + b["h"], b)


def unqml(path):
    """The values in a file lock._qml() wrote."""
    return json.loads(re.search(r"readonly property var values: \((.*)\)\n", Path(path).read_text()).group(1))


def lock_scene(img):
    from atom import layout
    return layout.analyse(img, 1600, 900)


class Written(unittest.TestCase):
    """What the greeter loads, in folders of the test's."""
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        t = Path(self.tmp.name)
        self.img = t / "a wall #1 “x”.png"
        for obj, kv in ((lock, {"CACHE": t / "cache", "OUT": t / "lock", "DATA": t / "lock/Data.qml", "LAST": t / "lock/data.json", "WEATHER": t / "lock/Weather.qml",
                                "WORKS": t / "lock/works.json", "HOME": t, "STATE": t}),
                        (kde, {"HOME": t}), (util, {"HOME": t, "STATE": t, "SETTINGS": t / "settings.json"}),
                        (depth, {"DIR": t / "depth", "QUEUE": t / "depth/queue.json", "start": lambda: self.started.append(1)})):
            for k, v in kv.items():
                p = mock.patch.object(obj, k, v)
                p.start()
                self.addCleanup(p.stop)
        self.started = []
        self.t = t
        self.d = scene(self.img)
        self.s = {"name": "DP-1", "image": str(self.img), "w": 1600, "h": 900, "main": True, "display": {"scale": 1.0}}
        self.pal = {"DP-1": {"primary": "#aabbcc"}}

    def cfg(self, **kw):
        return {"lock": dict({"face": "monument", "depth": "off"}, **kw)}

    def test_the_data_comes_back_as_it_was(self):
        for d in ({"a": 'quotes " and \\ and )', "b": "line sep", "c": [1.5, None, True]}, {}):
            f = self.t / "d.qml"
            f.write_text(lock._qml(d))
            self.assertEqual(unqml(f), d)
            self.assertTrue(lock._qml(d).isascii())

    def test_published(self):
        self.assertTrue(lock.publish([self.s], self.pal, self.cfg()))
        d = unqml(lock.DATA)
        self.assertEqual(util.load_json(lock.LAST), d)               # (what the Theme page's cards draw)
        self.assertEqual((d["face"], d["main"]), ("monument", "DP-1"))
        s = d["screens"]["DP-1"]
        self.assertEqual(s["fallback"], self.img.as_uri())           # (a name with # and quotes is still that file)
        self.assertEqual(set(s["places"]), {"monument", "still", "orbit"})
        self.assertEqual(s["masks"], {})
        self.assertFalse(lock.publish([self.s], self.pal, self.cfg(face="plasma")))
        self.assertTrue(lock.WEATHER.is_file())

    def test_the_depth_jobs_places_and_masks(self):
        lock.publish([self.s], self.pal, self.cfg(depth="on"))
        self.assertTrue(lock.ask_depth(self.cfg(depth="on")))
        q = util.load_json(depth.QUEUE)["screens"]
        self.assertEqual([(s["name"], s["lock"], s["desk"]) for s in q], [("DP-1", True, False)])
        r = lock.compute(str(self.img), self.s, self.d)
        self.assertIn("monument", r["masks"])
        with Image.open(r["masks"]["monument"]) as im:
            a = np.asarray(im.getchannel("A"))
        self.assertEqual(a.shape, (900, 1600))
        self.assertGreater(a[700, 800], 250)                          # them
        self.assertLess(a[200, 200], 5)                               # the sky
        self.assertTrue(lock.refresh(self.cfg(depth="on")))
        s = unqml(lock.DATA)["screens"]["DP-1"]
        self.assertTrue(s["masks"]["monument"].startswith("file://"))
        self.assertIsNotNone(s["places"]["monument"]["plane"])
        self.assertFalse(lock.ask_depth(self.cfg(depth="on")))        # (nothing left to do)
        lock.refresh(self.cfg())                                      # turned off: in front again
        self.assertEqual(unqml(lock.DATA)["screens"]["DP-1"]["masks"], {})

    def test_two_requests_dont_lose_each_other(self):
        """The desk clock's request and the lock screen's go to one job."""
        other = dict(self.s, name="DP-2")
        depth.request([other], self.cfg(depth="on"))
        depth.request([self.s], self.cfg(depth="on"))
        self.assertEqual({s["name"] for s in util.load_json(depth.QUEUE)["screens"]}, {"DP-1", "DP-2"})

    def test_weather(self):
        lock.write_weather({"now": {"temp": 16, "code": 2}, "updated": 5})
        self.assertEqual(unqml(lock.WEATHER), {"temp": 16, "sky": "Partly cloudy", "at": 5})
        for none in ({}, [], None, {"now": {}}):
            lock.write_weather(none)
            self.assertEqual(unqml(lock.WEATHER), {})

    def rc(self):
        return kde.kde_read(self.t / ".config/kscreenlockerrc")

    @unittest.skipUnless(shutil.which("kwriteconfig6"), "needs kwriteconfig6")
    def test_switched_on_only_once_it_opened(self):
        f = self.t / ".config/kscreenlockerrc"
        f.parent.mkdir()
        f.write_text("[Greeter]\nWallpaperPlugin=org.kde.potd\n")
        lock.publish([self.s], self.pal, self.cfg())
        with mock.patch.object(lock, "greeter", lambda: sys.executable), mock.patch.object(lock, "try_out", return_value=False) as t:
            self.assertFalse(lock.ensure(self.cfg()))
            self.assertEqual(self.rc()[("Greeter",)]["WallpaperPlugin"], "org.kde.potd")
            self.assertFalse(lock.ensure(self.cfg()))
            self.assertEqual(t.call_count, 1)                         # (its answer holds for this greeter)
            lock.WORKS.unlink()
            t.return_value = True
            self.assertTrue(lock.ensure(self.cfg()))
            rc = self.rc()
            self.assertEqual(rc[("Greeter",)]["WallpaperPlugin"], lock.PLUGIN)
            self.assertEqual(rc[("Greeter", "Wallpaper", lock.PLUGIN, "General")]["Folder"], lock.OUT.as_uri() + "/")
            self.assertEqual(rc[("Greeter", "LnF", "General")]["hideClockWhenIdle"], "true")

            # another greeter: Plasma's own goes back before it's tried again
            seen = []
            t.side_effect = lambda exe: seen.append(self.rc()[("Greeter",)]["WallpaperPlugin"]) or False
            with mock.patch.object(lock, "_stamp", lambda exe: "another"):
                self.assertFalse(lock.ensure(self.cfg()))
            self.assertEqual(seen, ["org.kde.potd"])
            lock.WORKS.unlink()
            t.side_effect, t.return_value = None, True
            lock.ensure(self.cfg())
            lock.ensure(self.cfg(face="plasma"))                      # Plasma's own: as it was before Atom
            self.assertEqual(self.rc(), {("Greeter",): {"WallpaperPlugin": "org.kde.potd"}})

    @unittest.skipUnless(shutil.which("kwriteconfig6"), "needs kwriteconfig6")
    def test_no_greeter_no_plugin(self):
        lock.publish([self.s], self.pal, self.cfg())
        with mock.patch.object(lock, "greeter", lambda: None):
            self.assertFalse(lock.ensure(self.cfg()))
        self.assertNotIn(("Greeter",), self.rc())

    def test_choosing(self):
        self.assertEqual(lock.current({}), "monument")
        with self.assertRaises(ValueError):
            options.put({"lock.face": "nope"})
        options.put({"lock.face": "orbit"})
        self.assertEqual(lock.current(), "orbit")
        options.put({"lock.face": "plasma"})
        self.assertFalse(lock.on())
        self.assertEqual(lock.current({"lock": {"face": "gone"}}), "monument")
        self.assertEqual(lock.current({"lock": "x"}), "monument")

    def test_depth_follows_the_desk_clocks_until_its_chosen(self):
        with mock.patch.object(depth, "enabled", lambda cfg=None: True):
            self.assertTrue(lock.depth_on(self.cfg(depth="auto")))
            self.assertFalse(lock.depth_on(self.cfg()))
            self.assertFalse(lock.depth_on(self.cfg(face="plasma", depth="on")))
        with mock.patch.object(depth, "enabled", lambda cfg=None: False):
            self.assertFalse(lock.depth_on(self.cfg(depth="auto")))
            self.assertTrue(lock.depth_on(self.cfg(depth="on")))

    def test_faces(self):
        added.kept(self, self.t / "config", self.t / "state")
        a = added.add(added.make(self.t / "mine", "marta.mine", [{"kind": "face"}]))
        added.add(added.make(self.t / "desk", "marta.desk", [{"kind": "face", "where": ["desktop"]}]))
        self.assertEqual([(f.key, f.name, f.addon.own) for f in lock.faces()],
                         [("monument", "Monument", True), ("still", "Still", True), ("orbit", "Orbit", True), ("marta.mine", "Mine", False)])
        self.assertEqual((a.things[0].file.parent / "AtomParts").readlink(), self.t / ".config/plasma-rice/qml/AtomLock/parts")      # (what its face imports)

    def theirs(self, name="mine", qml=None, **more):
        """A face somebody made, on, and the settings that have it on the lock screen."""
        if lock.addons.store.HERE != self.t / "config/addons":
            added.kept(self, self.t / "config", self.t / "state")
        (self.t / ".config").mkdir(exist_ok=True)
        if not (self.t / ".config/plasma-rice").is_symlink():
            (self.t / ".config/plasma-rice").symlink_to(util.ROOT)
        added.add(added.make(self.t / name, f"marta.{name}", [{"kind": "face"}], {"Face.qml": qml} if qml else {}, **more))
        return self.cfg(face=f"marta.{name}")

    def test_somebody_elses_face_is_tried_before_its_worn(self):
        """Once per version of it and of the greeter; one that doesn't open leaves Atom's first there, and that's said."""
        cfg = self.theirs()
        worn = lambda c: lock.publish([self.s], self.pal, c) and unqml(lock.DATA)["face"]
        with mock.patch.object(lock, "greeter", lambda: sys.executable), mock.patch.object(lock, "try_face", return_value=True) as t:
            self.assertEqual(worn(self.cfg(face="orbit")), "orbit")
            self.assertEqual(t.call_count, 0, "Atom's own aren't")
            self.assertEqual(worn(cfg), "marta.mine")
            lock.write_data(lock._last()["screens"], "", cfg)
            self.assertEqual((t.call_count, lock.refused(cfg)), (1, ""))

            t.side_effect = lambda exe, d: d["face"] == "monument"
            self.theirs(version="1.1")
            self.assertEqual(worn(cfg), "monument")
            self.assertIn("Mine didn't open there on a try", lock.refused(cfg))
            self.assertEqual(lock.refused(self.cfg()), "", "it's of the one that should be there")
            self.assertIn("Mine didn't open", lock.info(cfg)["refused"])
            tries = t.call_count
            lock.write_data(lock._last()["screens"], "", cfg)
            self.assertEqual(t.call_count, tries, "its answer holds")

    def test_no_answer_is_not_a_no(self):
        """No graphics here, or not even Atom's own draws: it isn't the face's fault, and it's asked again."""
        cfg = self.theirs()
        for says in (lambda exe, d: "", lambda exe, d: False):
            with mock.patch.object(lock, "greeter", lambda: sys.executable), mock.patch.object(lock, "try_face", side_effect=says):
                lock.publish([self.s], self.pal, cfg)
            self.assertEqual((unqml(lock.DATA)["face"], lock.refused(cfg)), ("marta.mine", ""))
            self.assertNotIn("face", util.load_json(lock.WORKS, {}) or {})

    @unittest.skipUnless(lock.greeter(), "needs Plasma's greeter")
    def test_the_greeter_tells_a_face_from_what_isnt_one(self):
        screen = {"w": 800, "h": 800, "scale": 1, "picture": "", "fallback": "", "original": "", "primary": "#88aaff", "places": {}, "masks": {}, "options": {}, "trial": True}
        good = 'import QtQuick\nimport "AtomParts"\nLockFace { id_: "still"; Text { text: "hi" } }\n'
        for name, qml in (("good", good), ("item", "import QtQuick\nItem {}\n")):
            self.theirs(name, qml)
        by = {f.key: f for f in lock.faces()}
        given = lambda f: {"face": f.key, "url": f.file.as_uri(), "main": "", "screens": {"": screen}}
        with mock.patch.object(util, "warn"):
            said = lock.try_face(lock.greeter(), given(by["marta.good"]))
            if said == "":
                return              # (no graphics off screen here: nothing can be told, and nothing is refused)
            self.assertTrue(said)
            self.assertFalse(lock.try_face(lock.greeter(), given(by["marta.item"])))


class Plugin(unittest.TestCase):
    MAIN = lock.PACKAGE / "contents/ui/main.qml"

    def test_main_stays_small(self):
        """The greeter crashes when this file doesn't load: nothing of Atom's in it, and little of anything."""
        text = self.MAIN.read_text()
        self.assertEqual(re.findall(r"^import (.*)$", text, re.M), ["QtQuick", "org.kde.plasma.plasmoid"])
        self.assertLess(len(text.splitlines()), 90)
        self.assertIn(lock.READY, text)

    def test_the_faces_import_nothing_of_the_shells(self):
        for f in LOCK.rglob("*.qml"):
            for i in re.findall(r"^import (\S+)", f.read_text(), re.M):
                self.assertIn(i, ("QtQuick", "QtQuick.Effects", '"../../parts"', '"Region.js"'), f)
        self.assertNotIn(".import", (util.ROOT / "qml/Rice/Region.js").read_text())     # (plain, on its own)

    def test_shaders(self):
        for frag in LOCK.rglob("*.frag"):
            qsb = Path(str(frag) + ".qsb")
            self.assertGreater(qsb.stat().st_size, 1000)
            self.assertGreaterEqual(qsb.stat().st_mtime, frag.stat().st_mtime - 1.0, f"{qsb.name} is older than {frag.name}")

    def test_the_weathers_words_are_the_desks(self):
        table = (util.ROOT / "plasmoids/com.viviatech.desk/contents/ui/Weather.js").read_text()
        want = {int(c): word for codes, word in re.findall(r'\[\[([\d, ]+)\], "\w+", "\w+", "([^"]+)"\]', table) for c in codes.split(",")}
        self.assertEqual(lock.SKY, want)

    @unittest.skipUnless(lock.greeter(), "needs Plasma's greeter")
    def test_the_greeter_opens_it_and_a_broken_one_is_noticed(self):
        self.assertTrue(lock.try_out(lock.greeter()))
        with tempfile.TemporaryDirectory() as t:
            bad = Path(t) / lock.PLUGIN
            shutil.copytree(lock.PACKAGE, bad)
            (bad / "contents/ui/main.qml").write_text("import QtQuick\nNothing {}\n")
            with mock.patch.object(lock, "PACKAGE", bad), mock.patch.object(util, "warn"):
                self.assertFalse(lock.try_out(lock.greeter(), 4))


@unittest.skipUnless(shutil.which("qml6"), "needs qml6 (qt6-declarative)")
class Drawn(unittest.TestCase):
    def test_the_faces_draw(self):
        """Every built-in face on a dark and a light picture, offscreen: no complaint, and the time where it was placed."""
        with tempfile.TemporaryDirectory() as t:
            t = Path(t)
            walls = []
            for name, sky in (("dark", (16, 26, 46)), ("light", (238, 238, 232))):
                scene(t / f"{name}.png", sky=sky)
                walls.append(str(t / f"{name}.png"))
            out = t / "sheet.png"
            r = subprocess.run([sys.executable, str(util.ROOT / "tools/lock/sheet.py"), str(out), "--no-depth", "--size", "1600x900",
                                "--px", "800", *walls], capture_output=True, text=True, timeout=120,
                               env={k: v for k, v in os.environ.items() if k != "WAYLAND_DISPLAY"})
            if "Failed to create" in r.stderr or "failed to create" in r.stderr:
                self.skipTest("no OpenGL here")
            self.assertEqual((r.returncode, r.stderr), (0, ""))
            sheet = np.asarray(Image.open(out).convert("L"), np.float32)
            for row, wall in enumerate(walls):
                p = lock.place(wall, 1600, 900)
                x, y, w, h = p["monument"]["digits"][0]
                cell = sheet[row * 456 + 3 + int(y / 2):row * 456 + 3 + int((y + h * 0.6) / 2), 3 + int(x / 2):3 + int((x + w) / 2)]
                self.assertGreater(float(np.abs(cell - float(np.median(sheet[row * 456 + 20:row * 456 + 40, 400:700]))).max()), 100, wall)
                b = p["still"]["box"]
                cell = sheet[row * 456 + 3 + b["y"] // 2:row * 456 + 3 + (b["y"] + b["h"]) // 2, 809 + b["x"] // 2:809 + (b["x"] + b["w"]) // 2]
                self.assertGreater(float(cell.max() - cell.min()), 120, wall)


if __name__ == "__main__":
    unittest.main()
