"""The desktop (atom/desk): the list of widgets each screen has, where they stand in its wallpaper, what the shell is told, `atom
desk`, and the whole of it drawn offscreen by its real QML (tests/qml/desktop.qml: every widget of Atom's, the clock's faces, the
shade, the glass, what's near in the picture, figures, messages). With the windows round them: tools/nested/test-desktop.sh."""
import contextlib
import io
import json
import re
import shutil
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import numpy as np
from PIL import Image, ImageDraw

import added
import api
import desktop_sheet
from atom import addons, depth, desk, deskclock, faces, layout, options, screens, spots, told, util
from atom.desk import commands, place, show
from test_lock import scene

SIZES = ((2226, 1252), (1920, 1080), (3440, 1440), (1280, 1024), (1252, 2226))
FIGURE = """import QtQuick
import Atom
DeskFigure {
    id: f
    touch: [box]
    Rectangle { id: box; visible: f.spot.width > 0; width: 40; height: 40; color: "#d97757"; x: f.spot.x + f.spot.width / 2 - 20; y: f.spot.y - 40 }
    onWidgetChanged: if (widget) widget.say("test", { priority: 1, text: "A message", color: "#ff7d92", onClick: () => 1 })
}
"""
off = lambda a, b: not spots.hit(a, b)
rect = lambda b: (b["x"], b["y"], b["w"], b["h"])


def thing(key, kind="widget"):
    return addons.thing(kind, key)


def screen(name="DP-1", image="", w=1600, h=900, main=True, x=0, sid=None):
    return {"name": name, "id": sid or f"id-{name}", "label": name, "image": str(image), "w": w, "h": h, "x": x, "y": 0, "main": main, "display": {"scale": 1.0}}


class Own(unittest.TestCase):
    """A home of the test's, with a picture somebody stands in and the depth of it."""

    def setUp(self):
        self.t = added.home(self)
        self.started = []
        for obj, name, v in ((util, "CACHE", self.t / "cache"), (depth, "DIR", self.t / "depth"), (depth, "QUEUE", self.t / "depth/queue.json"),
                             (depth, "start", lambda: self.started.append(1)), (options.effects, "run", lambda *a, **k: [])):
            self.enterContext(mock.patch.object(obj, name, v))
        self.enterContext(mock.patch.dict("os.environ", {"XDG_CONFIG_HOME": str(self.t / ".config")}))
        self.img = self.t / "a wall #1.png"
        self.d = scene(self.img)

    def set(self, **cfg):
        util.save_json(util.SETTINGS, {"version": 4} | cfg)
        return util.settings()


# ---------------------------------------------------------------- the lists
class Lists(Own):
    def test_a_screen_has_everybodys_until_it_has_its_own(self):
        self.assertEqual(desk.listed("Q"), ["clock", "music"])
        self.set(desk={"widgets": ["clock", "weather", "weather", 3, "gone.one"]}, screens={"L": {"desk": {"widgets": [], "clock": {"date": "short"}}}})
        self.assertEqual((desk.listed("Q"), desk.listed("L")), (["clock", "weather", "gone.one"], []))
        self.assertEqual([w.id for w in desk.on("Q")], ["clock", "weather"], "one whose add-on is gone isn't there, and stays on the list")
        self.assertEqual([desk.set_to("clock", s)["date"] for s in ("Q", "L")], ["auto", "short"])

    def test_a_second_one_has_settings_of_its_own(self):
        self.set(desk={"widgets": ["clock", "clock-2"], "clock": {"face": "orbit"}, "clock-2": {"size": 0.7}})
        one, two = desk.on()
        self.assertEqual([(w.id, w.thing.key, w["face"], w["size"]) for w in (one, two)], [("clock", "clock", "orbit", 1.0), ("clock-2", "clock", "quiet", 0.7)])
        self.assertEqual(options.find("desk.clock-2.face").default, "quiet")
        self.assertIn("desk.clock-2.size", {o.path for o in options.every()})
        self.assertEqual([desk.another("clock", there) for there in ([], ["clock"], ["clock", "clock-2"], ["clock-2"])], ["clock", "clock-2", "clock-3", "clock"])

    def test_what_a_size_goes_by(self):
        self.set(desk={"weather": {"span": "week"}})
        self.assertEqual((desk.set_to("weather").size, desk.set_to("music").size, desk.set_to("clock").size), ((430, 158), (416, 106), ()))

    def test_the_screen_with_the_company(self):
        s = lambda name, x, y, w, h, main=False: {"name": name, "x": x, "y": y, "w": w, "h": h, "main": main}
        three = [s("eDP-1", 0, 191, 1536, 864), s("DP-3", 1536, 0, 2259, 1271), s("HDMI-A-1", 3795, 18, 2226, 1252, True)]
        self.assertEqual(desk.company(three, {}), "DP-3")                               # the biggest beside the main bar
        self.assertEqual(desk.company(three, {"desk": {"media": "eDP-1"}}), "eDP-1")
        self.assertEqual(desk.company(three, {"desk": {"media": "gone"}}), "DP-3")
        self.assertEqual(desk.company(three[:1], {}), "eDP-1")                          # the only screen
        self.assertEqual(desk.company([three[0], three[2]], {}), "eDP-1")               # with two, the other one
        self.assertEqual(desk.company([], {}), "")

    def test_an_addon_that_goes_leaves_nothing(self):
        cfg = {"desk": {"clock": {"size": 2}, "marta": {"tides": {"size": 1.5}, "tides-2": {"size": 1.1}, "more": {"size": 1}}}, "screens": {"Q": {"desk": {"marta": {"tides": {"back": "none"}}}}, "bad": 3}}
        desk.forget(cfg, "marta.tides")
        self.assertEqual(cfg, {"desk": {"clock": {"size": 2}, "marta": {"more": {"size": 1}}}, "screens": {"Q": {}, "bad": 3}})


class Commands(Own):
    """`atom desk`."""

    def setUp(self):
        super().setUp()
        self.ss = [screen(sid="Q"), screen("eDP-1", main=False, x=1600, sid="L")]
        self.enterContext(mock.patch.object(screens, "screens", lambda *a: self.ss))
        self.enterContext(mock.patch("atom.undo.before_change", lambda *a, **k: None))
        self.enterContext(mock.patch("atom.theme.focused_output", lambda: "eDP-1"))

    def desk(self, *args, screen=None):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = commands.main(list(args), screen)
        return code or out.getvalue().strip()

    def test_one_more_and_one_less(self):
        self.assertEqual(self.desk("add", "System", "rings"), "rings")
        self.assertEqual((desk.listed("L"), desk.listed("Q")), (["clock", "music", "rings"], ["clock", "music"]), "the screen you're on")
        self.assertEqual(self.desk("add", "clock"), "clock-2")
        self.assertEqual(self.desk("size", "clock 2", "0.7"), "0.7")
        self.assertEqual(self.desk("remove", "clock-2"), "clock-2 is off")
        self.assertEqual((desk.listed("L"), options.own("desk.clock-2.size", "L")), (["clock", "music", "rings"], None))
        self.desk("add", "weather", screen="all")
        self.assertEqual((desk.listed("L"), desk.listed("Q")), (["clock", "music", "rings", "weather"], ["clock", "music", "weather"]), "its own list goes on")

    def test_where_it_stands(self):
        self.desk("move", "clock", "bottom", "left")
        self.assertEqual(options.get("desk.clock.place", "L")["at"], "bottom left")
        self.assertEqual(options.get("desk.clock.place", "Q"), "auto")
        self.desk("move", "clock", "default")
        self.assertEqual(options.get("desk.clock.place", "L"), "auto")

    def test_one_more_where_you_say(self):
        self.assertEqual(self.desk("add", "weather", "at", "bottom", "right", "48", "90"), "weather")
        self.assertEqual(options.get("desk.weather.place", "L"), {"at": "bottom right", "x": 48, "y": 90})
        self.assertEqual(self.desk("add", "clock", "at", "top"), "clock-2")
        self.assertEqual((options.get("desk.clock-2.place", "L")["at"], options.get("desk.clock.place", "L")), ("top", "auto"), "that one alone")
        self.assertIn("top left", self.desk("add", "rings", "at", "the", "moon"))
        self.assertNotIn("rings", desk.listed("L"), "nowhere, so not at all")

    def test_the_music(self):
        self.assertEqual(self.desk("music"), "on")
        self.assertEqual(self.desk("music", "off"), "off")
        self.assertEqual((desk.listed("Q"), desk.listed("L"), self.desk("music")), (["clock"], ["clock"], "off"))
        self.desk("music", "on")
        self.assertEqual(desk.listed("Q"), ["clock", "music"])

    def test_whats_there(self):
        d = json.loads(self.desk())
        self.assertEqual((d["screen"], [w["id"] for w in d["widgets"]]), ("L", ["clock", "music"]))
        self.assertTrue({"clock", "music", "weather", "agenda", "rings"} <= {t["id"] for t in d["others"]})
        with mock.patch.object(told, "in_words", lambda: True):
            words = self.desk()
        self.assertTrue(words.startswith("On the desktop:\n  clock") and "More: atom desk add NAME" in words and "  rings" in words, words)

    def test_the_words_of_before(self):
        self.desk("backing", "always", screen="all")
        self.assertEqual(options.get("desk.clock.back"), "shade")
        self.desk("backing", "off", screen="all")
        self.assertEqual(options.get("desk.clock.back"), "none")

    def test_what_it_cant_do_it_says(self):
        self.assertIn("there's no widget 'sundial'", self.desk("add", "sundial"))
        self.assertIn("there's no widget 'weather' here: clock, music", self.desk("remove", "weather"))
        self.assertIn("atom desk", self.desk("dance"))
        self.assertIn("a number from 0.5", self.desk("size", "clock", "huge"))


# ---------------------------------------------------------------- where they stand
class Places(Own):
    def grid(self, w=1600, h=900, deep=False):
        return spots.Grid(layout.analyse(self.img, w, h), self.d if deep else None)

    def asked(self, *some):
        """What widgets as they come ask for: "clock", ("clock", {"face": "orbit"}) ..."""
        out = []
        for s in some:
            wid, set_ = s if isinstance(s, tuple) else (s, {})
            w = desk.set_to(wid, cfg={})
            out.append(place.asked(desk.Widget(w.id, w.thing, w.options | set_), cfg={}))
        return out

    def test_the_icons_corner_stays_free(self):
        for w, h in SIZES:
            for deep in (False, True):
                g, corner = self.grid(w, h, deep), (0, 0, w / 2 - 8, h / 2 - 8)
                for icons in (False, True):
                    how = faces.How(True, icons)
                    for f in ("quiet", "still", "orbit") if w > h else ("quiet", "orbit"):
                        self.assertTrue(off(rect(faces.stand(thing(f, "face"), g, w, h, how)["box"]), corner), (w, h, f))
                    p = faces.stand(thing("monument", "face"), g, w, h, how)
                    if w > h:
                        self.assertTrue(off(rect(p["date"]), corner), (w, h, p["date"]))
                    if icons and w > h:
                        for r in p["digits"]:
                            self.assertTrue(off(r, corner), (w, h, r))
                    self.assertEqual(len(p["digits"]), 4)                  # (a tall screen has no room beside them: it's there all the same, as Still is)
            # without icons Monument takes the whole width, as on the lock screen
            g = self.grid(w, h)
            self.assertEqual(*(faces.stand(thing("monument", "face"), g, w, h, how)["digits"] for how in (faces.How(True, False), faces.LOCK)))

    def test_they_stand_beside_each_other(self):
        """Every widget there is, on every kind of screen: on it, off each other and off the upper left."""
        for w, h in SIZES:
            for face in ("quiet", "monument", "still", "orbit"):
                some = self.asked(("clock", {"face": face}), "music", "weather", "agenda", "rings")
                at = place.places(self.grid(w, h), w, h, some)
                self.assertEqual(list(at), ["clock", "music", "weather", "agenda", "rings"])
                rects = [(k, r) for k, p in at.items() for r in (faces.taken(p) if k == "clock" else [rect(p["box"])])]
                for k, r in rects:
                    self.assertTrue(r[0] >= -1 and r[1] >= 0 and r[0] + r[2] <= w + 1 and r[1] + r[3] <= h, (w, h, face, k, r))
                    if k != "clock":
                        self.assertTrue(r[0] + r[2] / 2 > w * 0.45 or r[1] + r[3] / 2 > h * 0.45, (w, h, face, k, r))
                for i, (k, r) in enumerate(rects):
                    for o, q in rects[i + 1:]:
                        self.assertTrue(k == o or off(r, q), (w, h, face, k, r, o, q))

    def test_one_goes_under_the_other_in_line(self):
        Image.new("RGB", (1600, 900), (20, 30, 50)).save(self.img)          # (as calm everywhere)
        w, h = 2226, 1252
        at = place.places(self.grid(w, h), w, h, self.asked("clock", "weather", "agenda"))
        c, a, b = (at[k] for k in ("clock", "weather", "agenda"))
        edge = lambda p, by=0: p["box"]["x"] + p["box"]["w"] - by if p["align"] == "right" else p["box"]["x"] + by
        self.assertEqual({p["align"] for p in at.values()}, {c["align"]})
        self.assertAlmostEqual(edge(a), edge(c, c["inset"]), delta=1)       # by their words: the clock has room round its own
        self.assertAlmostEqual(edge(b), edge(a), delta=1)
        self.assertLess(c["box"]["y"], a["box"]["y"])
        self.assertLess(a["box"]["y"], b["box"]["y"])
        # on glass too: the words stay in line, the glass goes past them
        glass = {"back": "glass"}
        at = place.places(self.grid(w, h), w, h, self.asked(("clock", glass), ("weather", glass), "agenda"))
        c, a, b = (at[k] for k in ("clock", "weather", "agenda"))
        self.assertAlmostEqual(edge(a, place.PLATE * a["u"]), edge(c, c["inset"]), delta=1)
        self.assertAlmostEqual(edge(b), edge(a, place.PLATE * a["u"]), delta=1)
        self.assertEqual(a["box"]["w"], round((330 + 2 * place.PLATE) * a["u"]))

    def test_put_somewhere_it_stays_there(self):
        spot = lambda at, **k: {"place": options.kinds.Spot.rest(at) | k}
        for w, h in SIZES:
            u = spots.unit(w, h)
            at = place.places(self.grid(w, h), w, h, self.asked("clock", ("weather", spot("top left")), ("rings", spot("middle", x=100, y=-50)), ("music", spot("right", x=9999))))
            b, r, m = (at[k]["box"] for k in ("weather", "rings", "music"))
            self.assertEqual((b["x"], b["y"], at["weather"]["align"]), (round(80 * u), round(70 * u), "left"), "the upper left too, where somebody says so")
            self.assertAlmostEqual(r["x"] + r["w"] / 2, w / 2 + 100 * u, delta=1)
            self.assertAlmostEqual(r["y"] + r["h"] / 2, h / 2 - 50 * u, delta=1)
            self.assertEqual((at["rings"]["align"], m["x"]), ("center", 0), "never off the screen")
        for f in ("quiet", "monument", "still", "orbit"):
            p = place.places(self.grid(), 1600, 900, self.asked(("clock", {"face": f, "size": 0.6} | spot("bottom right", x=100, y=100))))["clock"]["box"]
            self.assertLess(abs(p["x"] + p["w"] + 100 * spots.unit(1600, 900) - 1600), 10, f)
            self.assertLess(abs(p["y"] + p["h"] + 100 * spots.unit(1600, 900) - 900), 10, f)

    def test_a_size_is_a_share_of_the_screen(self):
        for face in ("quiet", "still", "monument", "orbit"):
            for w, h in ((2226, 1252), (1600, 900)):
                small, big = (place.places(self.grid(w, h), w, h, self.asked(("clock", {"face": face, "size": k})))["clock"]["box"]["w"] for k in (0.6, 1.0))
                self.assertAlmostEqual(small / big, 0.6, delta=0.13, msg=(face, w, h))

    def test_behind_whats_near(self):
        g = self.grid(deep=True)
        stand = lambda how, f="monument": faces.stand(thing(f, "face"), g, 1600, 900, faces.How(True, depth=how))["plane"]
        self.assertIsNone(stand("front"))
        self.assertIsNotNone(stand("auto"))
        # a widget only where it's told to, and only where something is near
        at = {"place": {"at": "top left", "x": 700, "y": 700}, "depth": "behind"}
        self.assertIsNotNone(place.places(g, 1600, 900, self.asked(("weather", at)))["weather"]["plane"])
        self.assertIsNone(place.places(g, 1600, 900, self.asked(("weather", at | {"depth": "front"})))["weather"]["plane"])
        self.assertIsNone(place.places(g, 1600, 900, self.asked(("weather", at | {"place": {"at": "top left", "x": 80, "y": 70}})))["weather"]["plane"])

    def test_read_once(self):
        s = screen(image=self.img)
        with mock.patch.object(layout, "analyse", wraps=layout.analyse) as read, mock.patch.object(place, "places", wraps=place.places) as stood:
            for some in (("clock",), ("clock",), ("clock", "weather")):
                got = place.stand(s, self.asked(*some))
            self.assertEqual((read.call_count, stood.call_count), (1, 2))
        self.assertEqual(json.loads(json.dumps(got)), got)
        self.img.write_bytes(b"not a picture")
        with mock.patch.object(util, "warn") as warned:
            self.assertEqual(place.stand(s, self.asked("clock"))["clock"]["ink"], "light")          # (an even dark, then)
        self.assertEqual(warned.call_count, 1)


# ---------------------------------------------------------------- what the shell is told
class Published(Own):
    def setUp(self):
        super().setUp()
        self.ss = [screen("DP-1", self.img, sid="Q"), screen("DP-2", self.img, 1280, 720, False, 1600, sid="L")]

    def shown(self, name="DP-1"):
        d = util.load_json(show.file(name))
        return d, {e["id"]: e for e in d["widgets"]}

    def test_every_screen_its_own(self):
        self.set(desk={"widgets": ["clock", "music", "weather"], "clock": {"back": "none"}}, screens={"L": {"desk": {"clock": {"face": "orbit", "back": "glass"}}}})
        self.assertTrue(show.publish(self.ss))
        self.assertFalse(show.publish(self.ss), "the same again is no change")
        d, one = self.shown()
        self.assertEqual((d["format"], d["company"], d["screen"]["w"]), (1, False, 1600))
        self.assertEqual((one["clock"]["face"]["key"], one["clock"]["face"]["url"], one["clock"]["back"]), ("quiet", "", "none"))
        self.assertEqual(one["music"] | {"url": "", "options": {}}, {"id": "music", "kind": "music", "name": "Music", "url": "", "options": {}, "line": True, "in": "clock"})
        self.assertEqual((one["weather"]["options"]["span"], one["weather"]["figures"]), ("day", []))
        d, two = self.shown("DP-2")
        self.assertTrue(d["company"])
        self.assertIn("box", two["music"])                                          # the card, where the company is
        f = two["clock"]["face"]
        self.assertEqual((f["key"], f["d"]["w"], f["d"]["place"]["box"]), ("orbit", 1280, two["clock"]["box"]))
        self.assertTrue(Path(f["url"].removeprefix("file://")).is_file())
        self.assertEqual((two["clock"]["back"], "plate" in two["clock"]), ("glass", False))

    def test_a_line_without_a_clock_stands_by_itself(self):
        self.set(desk={"widgets": ["music"]})
        show.publish(self.ss)
        m = self.shown()[1]["music"]
        self.assertTrue(m["line"] and "box" in m and "in" not in m)

    def test_glass_says_how_far_it_goes_round(self):
        self.set(desk={"widgets": ["weather"], "weather": {"back": "glass"}})
        show.publish(self.ss)
        e = self.shown()[1]["weather"]
        self.assertEqual((e["back"], e["plate"]), ("glass", round(place.PLATE * e["u"])))

    def test_figures_find_their_widget(self):
        added.add(added.make(self.t / "cat", "marta.cat", [{"kind": "figure"}]))
        added.add(added.make(self.t / "word", "marta.word", [{"kind": "figure", "stands": False}]))
        mine = lambda n: {e["id"]: [f["key"] for f in e.get("figures", []) if f["key"].startswith("marta")] for e in self.shown(n)[0]["widgets"]}
        self.set(desk={"widgets": ["clock", "weather"]})
        show.publish(self.ss)
        self.assertEqual((mine("DP-1"), mine("DP-2")), ({"clock": [], "weather": []}, {"clock": ["marta.cat", "marta.word"], "weather": []}))
        self.set(desk={"widgets": ["clock", "weather"]}, figures={"marta": {"cat": {"at": "weather"}}})
        show.publish(self.ss)
        self.assertEqual(mine("DP-2"), {"clock": ["marta.word"], "weather": ["marta.cat"]})
        self.set(desk={"widgets": ["weather"]})                         # no clock: one that stands takes what there is, a word has nowhere to be said
        show.publish(self.ss)
        self.assertEqual(mine("DP-2"), {"weather": ["marta.cat"]})
        self.set(desk={"widgets": ["clock"]}, screens={"L": {"desk": {"widgets": []}}})      # (the company's screen is bare: the other's)
        show.publish(self.ss)
        self.assertEqual(mine("DP-1"), {"clock": ["marta.cat", "marta.word"]})

    def test_the_depth_job(self):
        """The effect on: the job is asked for what the screens stand behind, once; what it leaves goes into what they show."""
        cfg = self.set(modules={"depth": {"mode": "on"}}, desk={"clock": {"face": "monument"}})
        ss = self.ss[:1]
        show.publish(ss, cfg)
        self.assertEqual((len(self.started), [s["name"] for s in util.load_json(depth.QUEUE)["screens"]]), (1, ["DP-1"]))
        e = self.shown()[1]["clock"]
        self.assertEqual((e["mask"], e["face"]["d"]["near"], e["face"]["d"]["place"]["plane"]), ("", "", None))
        self.assertTrue(show.wants_depth(cfg))
        depth.save_depth(self.d, depth.map_of(str(self.img), ss[0]))
        s = self.shown()[0]["screen"]
        at = show.planes(s, True, cfg)
        self.assertEqual(len(at), 1)
        depth.make_near(str(self.img), s, at[0], self.d)
        show.again(cfg)
        self.assertEqual(len(self.started), 1, "nothing is lacking")
        e = self.shown()[1]["clock"]
        self.assertEqual((e["mask"], e["face"]["d"]["near"][:7]), ("", "file://"), "(a face that knows about it covers itself)")
        with Image.open(depth.near(str(self.img), s, at[0])) as im:
            a = np.asarray(im.getchannel("A"))
        self.assertEqual(a.shape, (900, 1600))
        self.assertGreater(a[700, 800], 250)                            # them
        self.assertLess(a[200, 200], 5)                                 # the sky
        cfg = self.set(desk={"clock": {"face": "monument"}})                                    # turned off: in front again
        show.again(cfg)
        self.assertEqual(self.shown()[1]["clock"]["face"]["d"]["near"], "")
        self.assertFalse(show.wants_depth(cfg))
        self.assertTrue(show.wants_depth(self.set(desk={"clock": {"depth": "behind"}})), "one that was told to needs the job too")

    def test_screens_that_are_gone(self):
        show.publish(self.ss)
        show.tidy({"DP-1"})
        self.assertEqual(list(show.files()), ["DP-1"])
        self.assertTrue(show.again())
        show.tidy(set())
        self.assertFalse(show.again())

    def test_icons(self):
        self.assertFalse(show.icons())                                  # (no such folder)
        folder = self.t / "Área de Trabalho"
        folder.mkdir()
        (self.t / ".config/user-dirs.dirs").write_text('# mine\nXDG_DESKTOP_DIR="$HOME/Área de Trabalho"\n')
        (folder / ".directory").write_text("")
        self.assertFalse(show.icons())
        (folder / "notes.txt").write_text("")
        self.assertTrue(show.icons())
        (self.t / ".config/user-dirs.dirs").write_text('XDG_DESKTOP_DIR="$HOME/"\n')      # (no desktop folder: the home itself)
        self.assertFalse(show.icons())

    def test_the_theme_pages_cards(self):
        pal = {"DP-1": {"primary": "#aabbcc"}}
        self.assertTrue(deskclock.publish([self.ss[0], dict(self.ss[1], image="")], pal, {}))
        d = util.load_json(deskclock.last())
        self.assertEqual((d["main"], list(d["screens"])), ("DP-1", ["DP-1"]))
        s = d["screens"]["DP-1"]
        self.assertEqual(set(s["places"]), {"quiet", "monument", "still", "orbit"})
        self.assertEqual((s["quiet"]["clock"], s["picture"]), (s["places"]["quiet"]["box"], self.img.as_uri()))
        self.assertEqual(deskclock.info({"desk": {"clock": {"face": "still"}}}), {"current": "still", "last": str(deskclock.last())})
        self.img.unlink()                                               # (a picture that's gone: what was found stays)
        deskclock.refresh({})
        self.assertEqual(util.load_json(deskclock.last()), d)


# ---------------------------------------------------------------- drawn
CALM = (30, 60, 110)


@unittest.skipUnless(shutil.which("qml6"), "needs qml6 (qt6-declarative)")
class Drawn(unittest.TestCase):
    W, H = 1600, 900

    @classmethod
    def setUpClass(cls):
        cls.tmp = Path(tempfile.mkdtemp())
        cls.addClassCleanup(shutil.rmtree, cls.tmp, True)
        cls.calm, cls.busy, frost = (cls.tmp / f"{n}.png" for n in ("calm", "busy", "frost"))
        Image.new("RGB", (cls.W, cls.H), CALM).save(cls.calm)
        Image.fromarray(np.random.default_rng(3).integers(90, 255, (cls.H, cls.W, 3), dtype=np.uint8)).save(cls.busy)
        Image.new("RGB", (400, 225), (120, 130, 160)).save(frost)
        fix = Path(__file__).parent / "fixtures/neon.jpg"
        cls.palette = api.build_v2(api.analyse(fix), {"light": False, "blue": 0.6, "dark": 0.0}) | {"_glassFull": str(frost)}
        cls.places = {t.key: faces.stand(t, spots.Grid(layout.analyse(cls.calm, cls.W, cls.H)), cls.W, cls.H, faces.How(True)) for t in addons.things("face")}
        # what's near: the picture's lower half, in front of all of it
        a = np.zeros((cls.H, cls.W), np.uint8)
        a[cls.H // 2:] = 255
        cls.near = cls.tmp / "near.png"
        Image.merge("LA", (Image.new("L", (cls.W, cls.H), 255), Image.fromarray(a))).save(cls.near)
        (cls.tmp / "Figure.qml").write_text(FIGURE)
        cls.figure = {"key": "claude/test", "addon": "claude", "url": (cls.tmp / "Figure.qml").as_uri(), "when": "", "stands": True, "options": {}}
        cls.home = cls.tmp / "home"
        (cls.home / ".config/atom-plasma").mkdir(parents=True)
        (cls.home / ".config/atom-plasma/settings.json").write_text('{"version": 4, "modules": {"claude": {"mode": "on"}}}')
        (cls.home / ".local/state/rice").mkdir(parents=True)

    # ---- making one
    def widget(self, wid, box, **more):
        """An entry of show.py's for `wid` in `box` (x, y, w, h)."""
        w = desk.set_to(wid, cfg={})
        e = {"id": wid, "kind": w.thing.key, "name": w.thing.name, "url": w.thing.file.as_uri(), "align": "right", "ink": "light", "back": "none", "u": 1, "mask": "",
             "hand": False, "figures": [], "box": dict(zip("xywh", box))} | more
        return e | {"options": w.options | more.get("options", {})}

    def quiet(self, *box, w=0, **more):
        x, y, bw, bh = box or (1000, 500, 480, 216)
        where = {"box": dict(zip("xywh", (x, y, bw, bh))), "align": more.get("align", "right"), "stacked": False, "arrangement": ""} | more.pop("place", {})
        return self.widget("clock", (x, y, bw, bh), face={"key": "quiet", "url": "", "d": {"place": where}}, **more)

    def faced(self, key, url="", near=False, size=1.0, **more):
        p = self.places[key]
        d = {"w": self.W, "h": self.H, "size": size, "place": p, "near": self.near.as_uri() if near else "", "options": {}}
        return self.widget("clock", rect(p["box"]), face={"key": key, "url": url or thing(key, "face").file.as_uri(), "d": d}, u=spots.unit(self.W, self.H), align=p.get("align", "center"), **more)

    def desktop(self, *widgets, w=None, h=None):
        return {"format": 1, "screen": {"name": "T-1", "w": w or self.W, "h": h or self.H, "display": {"scale": 1.0}}, "company": True, "theme": "", "widgets": list(widgets)}

    def draw(self, *shots, wall=None, still=True, complain=False):
        """The desktops `shots` ({"desktop", ...}, or a list of widgets), one after the other: [(what each widget says, the picture)]."""
        shots = [s if isinstance(s, dict) else {"desktop": self.desktop(*s)} for s in shots]
        out = Path(tempfile.mkdtemp(dir=self.tmp))
        said, err = desktop_sheet.draw({"desktop": shots[0]["desktop"], "palette": self.palette, "picture": str(wall or self.calm), "still": still,
                                        "shots": [{"wait": 160} | s for s in shots]}, self.home, out / "s")
        if not said and re.search(r"ailed to create (?!wl_)|Could not initialize", err):
            self.skipTest("no OpenGL here")
        self.assertEqual(len(said), len(shots), err)
        bad = [ln for ln in err.splitlines() if re.search(r"rror|Warning|not defined|Unable|Cannot|loop|isn't there|doesn't load", ln) and "installEventFilter" not in ln]
        self.assertTrue(bad if complain else not bad, err)
        return [(s, np.asarray(Image.open(out / f"s{i}.png").convert("RGB"), int)) for i, s in enumerate(said)]

    def lit(self, im, box, of=CALM):
        """The share of a box that isn't the plain wallpaper's any more."""
        a = im[max(0, round(box[1])):round(box[1] + box[3]), max(0, round(box[0])):round(box[0] + box[2])]
        return float((np.abs(a - of).sum(axis=2) > 60).mean())

    def rows(self, said):
        """Which of the quiet clock's rows there are, by what's read there."""
        t = said["clock"]["texts"]
        return ["date" if re.match(r"[A-Z]{3}", x) else "message" if x == "A message" else "line" if "°  " in x else "" for x in t if not re.fullmatch(r"\d\d|:|[a-z_]+", x)]

    # ---- the quiet clock
    def test_the_quiet_clock(self):
        tall = {"desktop": self.desktop(self.quiet(100, 200, 320, 432, place={"stacked": True}), w=800, h=1000)}
        small = [[self.quiet(400, 200, round(h * 2.2), h, figures=f)] for f in ([], [self.figure]) for h in (160, 110, 80, 60)]
        (wide, im), (high, _), *rest = self.draw([self.quiet()], tall, *small)
        self.assertEqual(wide["clock"]["texts"], ["19", ":", "36", "THURSDAY  ·  17 DECEMBER", "cloud", "14°  Overcast"])
        self.assertEqual(high["clock"]["texts"][:3], ["19", "36", "THU  ·  17 DEC"], "the hours over the minutes, the short date")
        self.assertGreater(self.lit(im, (1000, 500, 480, 216)), 0.03)
        self.assertEqual(self.lit(im, (0, 0, 1600, 440)) + self.lit(im, (0, 0, 900, 900)), 0, "nothing of it is anywhere else")
        got = [self.rows(s) for s, _ in rest]
        bare, says = got[:4], got[4:]
        self.assertEqual((bare[0], says[0]), (["date", "line"], ["date", "message", "line"]) if says[0][1] == "message" else (["date", "line"], ["date", "line", "message"]))
        for a, b in zip(bare, bare[1:]):
            self.assertEqual(b, a[:len(b)], "each goes from the end")
        self.assertNotIn("line", bare[-1])
        self.assertTrue(all("message" in r for r in says[:2]) and "line" not in says[-1], got)

    def test_its_date(self):
        opt = lambda d: {"options": {"date": d}}
        shots = [[self.quiet(**opt(d))] for d in ("auto", "short", "long", "off")]
        full, short = "THURSDAY  ·  17 DECEMBER", "THU  ·  17 DEC"
        self.assertEqual([next((t for t in s["clock"]["texts"] if "17" in t), "") for s, _ in self.draw(*shots)], [full, short, full, ""])

    def test_the_hours_of_weather_come_with_the_pointer(self):
        d = self.desktop(self.quiet(figures=[self.figure]))
        (rest, _), (over, _) = self.draw({"desktop": d}, {"desktop": d, "over": "clock", "wait": 900}, still=False)
        self.assertTrue("A message" in rest["clock"]["texts"] and "20" not in rest["clock"]["texts"], rest)
        self.assertTrue({"20", "13°", "01", "10°"} <= set(over["clock"]["texts"]) and "A message" not in over["clock"]["texts"], "in the message's place")

    def test_the_time_behind_a_hill(self):
        """A hill rises into the lower part of the digits: the date is over the time then, and where the hill stands the time is cut
        out to the wallpaper; above it, it's drawn."""
        top = 560 + round(216 * 0.80)
        m = Image.new("L", (self.W, self.H), 0)
        ImageDraw.Draw(m).rectangle((0, top, self.W, self.H), fill=255)
        mask = self.tmp / "hill.png"
        Image.merge("LA", (Image.new("L", m.size, 255), m)).save(mask)
        behind = {"mask": mask.as_uri(), "place": {"arrangement": "depth"}}
        ((s, im),) = self.draw({"desktop": self.desktop(self.quiet(1000, 560, 480, 216, **behind)), "wait": 900})
        mm, hh = s["clock"]["perches"]
        time = (1000 + hh["x"], 560 + hh["y"], mm["x"] + mm["w"] - hh["x"], hh["h"])
        self.assertTrue(time[1] < top < time[1] + time[3], time)
        self.assertGreater(self.lit(im, (time[0], time[1], time[2], top - 3 - time[1])), 0.1)
        self.assertEqual(self.lit(im, (time[0], top + 3, time[2], 60)), 0)
        self.assertGreater(self.lit(im, (1000, 560, 480, time[1] - 562)), 0.01, "the date is over it, and nothing covers that")

    # ---- what's behind them
    def test_a_shade(self):
        """Where every row of the words lies, the haze calms the picture and darkens it; it ends inside its window."""
        ((s, on), (_, bare)) = self.draw([self.quiet(back="shade")], [self.quiet()], wall=self.busy)
        wall = np.asarray(Image.open(self.busy), int)
        n = s["clock"]["needs"]
        light, part = lambda a: a @ (0.3, 0.59, 0.11), np.s_[540:690, 1280:1440]
        free = np.abs(bare[part] - wall[part]).sum(axis=2) < 4                          # (between the letters)
        self.assertGreater(free.sum(), 300)
        a, b = light(on[part])[free], light(wall[part])[free]
        self.assertLess(a.std(), b.std() * 0.6)
        self.assertLess(a.mean(), b.mean() - 40)
        self.assertEqual(np.abs(on[:n["y"]] - wall[:n["y"]]).max(), 0)
        x0, y0, x1, y1 = n["x"], n["y"], n["x"] + n["w"] - 1, n["y"] + n["h"] - 1
        edge = max(*(np.abs(on[y0:y1, x] - bare[y0:y1, x]).max() for x in (x0, x1)), *(np.abs(on[y, x0:x1] - bare[y, x0:x1]).max() for y in (y0, y1)))
        self.assertLess(edge, 6, "no line where the window ends")

    def test_glass_goes_round_whats_there(self):
        g = place.PLATE
        weather = self.widget("weather", (1000, 80, 330 + 2 * g, 150 + 2 * g), back="glass", plate=g)
        rings = self.widget("rings", (1000, 600, 330 + 2 * g, 128 + 2 * g), back="glass", plate=g)
        ((s, im),) = self.draw([weather, rings, self.quiet(500, 500, 480, 216, back="glass", align="left")])
        frost = lambda x, y: np.abs(im[y, x] - CALM).sum() > 25           # (its shadow is less)
        self.assertTrue(frost(1004, 200) and frost(1358, 200) and not frost(995, 200) and not frost(1366, 200))
        clock = s["clock"]["plate"]
        self.assertLess(clock["w"], 420, "its words, not the room they have")
        self.assertTrue(frost(500 + clock["x"] - 12, 600) and not frost(500 + clock["x"] + clock["w"] + g + 4, 600), clock)

    # ---- the faces
    def test_monument(self):
        ((one, im), (_, cut)) = self.draw([self.faced("monument")], {"desktop": self.desktop(self.faced("monument", near=True)), "wait": 900})
        p = self.places["monument"]
        for r in p["digits"]:
            self.assertGreater(self.lit(im, r), 0.05)
        e = one["clock"]
        self.assertEqual((e["areas"], "Overcast" in " ".join(e["texts"])), ([], True), "every click goes through it")
        for r in [*p["digits"], rect(p["date"])]:                                   # all of it is in its window
            n = e["needs"]
            self.assertTrue(n["x"] <= r[0] and n["y"] <= r[1] and n["x"] + n["w"] >= r[0] + r[2] and n["y"] + n["h"] >= r[1] + r[3], (n, r))
        self.assertEqual(self.lit(im, (0, 0, self.W, 12)), 0, "nothing round it is dimmed")
        r, half = p["digits"][1], self.H // 2                                       # behind what's near
        self.assertLess(self.lit(cut, (r[0], half + 4, r[2], r[1] + r[3] - half - 4)), 0.005)
        self.assertGreater(self.lit(cut, (r[0], r[1], r[2], half - r[1] - 4)), 0.05)

    def test_still_and_orbit_take_only_their_corner(self):
        for face, (s, im) in zip(("still", "orbit"), self.draw([self.faced("still")], [self.faced("orbit")])):
            n = s["clock"]["needs"]
            self.assertLess(n["w"] * n["h"], 0.62 * self.W * self.H, face)
            self.assertGreater(self.lit(im, rect(n)), 0.02, face)

    def test_the_minute_goes_on_past_the_hour(self):
        """Orbit's ring goes the short way round, and the window stays where it is."""
        d = self.desktop(self.faced("orbit"))
        got = [s["clock"] for s, _ in self.draw({"desktop": d, "now": [19, 59], "wait": 2600}, {"desktop": d, "now": [20, 0], "wait": 500}, {"desktop": d, "wait": 1200}, still=False)]
        self.assertEqual(got[0]["turn"], 354)
        self.assertTrue(354 < got[1]["turn"] < 360, got[1])
        self.assertEqual((got[2]["turn"] % 360, got[0]["needs"]), (0, got[2]["needs"]))

    def test_a_face_that_doesnt_load(self):
        bad = self.tmp / "Bad.qml"
        bad.write_text("import QtQuick\nNoSuchThing { }\n")
        ((s, im),) = self.draw([self.faced("still", bad.as_uri())], complain=True)
        self.assertEqual(s["clock"]["broken"], bad.as_uri())
        self.assertEqual(s["clock"]["texts"][:3], ["19", ":", "36"], "the quiet one is there instead")

    # ---- figures
    def test_a_figure_and_its_message(self):
        on = {"figures": [self.figure]}
        for name, (s, im) in zip(("quiet", "monument", "still", "orbit"), self.draw([self.quiet(**on)], *([self.faced(f, **on)] for f in ("monument", "still", "orbit")))):
            e = s["clock"]
            self.assertEqual((e["notice"], e["standing"], "A message" in e["texts"]), ("A message", ["claude/test"], True), name)
            message, figure = (e["areas"][0], e["areas"][-1])
            n, p = e["needs"], e["perches"][0]
            x, y = n["x"] + figure["x"], n["y"] + figure["y"]
            self.assertEqual(tuple(im[y + 20, x + 20]), (0xd9, 0x77, 0x57), name)                       # whole, on the digit's top
            self.assertAlmostEqual(x + 20, (1000 if name == "quiet" else self.places[name]["box"]["x"]) + p["x"] + p["w"] / 2, delta=2, msg=name)
            self.assertTrue(figure["y"] >= 0 and message["y"] + message["h"] <= n["h"], (name, e))

    def test_a_figure_on_another_widget(self):
        w = lambda **k: self.widget("weather", (1000, 300, 330, 150), figures=[self.figure], **k)
        ((s, im),) = self.draw([w()])
        self.assertEqual((s["weather"]["standing"], tuple(im[280, 1165])), (["claude/test"], (0xd9, 0x77, 0x57)))

    # ---- the others
    def test_each_says_what_its_about(self):
        at = lambda i: (100 + 500 * (i % 3), 100 + 300 * (i // 3))
        d = self.desktop(self.widget("weather", (*at(0), 330, 150)), self.widget("weather-2", (*at(1), 430, 158), options={"span": "week"}, align="left"),
                         self.widget("rings", (*at(2), 330, 128)), self.widget("rings-2", (*at(3), 330, 128), options={"names": False}),
                         self.widget("agenda", (*at(4), 330, 178)), self.widget("music", (*at(5), 416, 106)))
        ((idle, _), (s, im), (gone, _)) = self.draw({"desktop": d}, {"desktop": d, "player": {"track": "Sparkle", "artist": "RADWIMPS"}}, {"desktop": d, "weather": None})
        t = {k: e["texts"] for k, e in s.items()}
        self.assertTrue({"14°", "Overcast", "17° / 9°   ·   feels 12°", "20", "13°"} <= set(t["weather"]), t["weather"])
        self.assertTrue({"Fri", "Wed", "15°", "10°"} <= set(t["weather-2"]) and "20" not in t["weather-2"], t["weather-2"])
        self.assertEqual((t["rings"], t["rings-2"]), (["34%", "CPU", "52%", "RAM", "18%", "GPU"], ["34%", "52%", "18%"]))
        self.assertEqual((idle["music"]["shown"], s["music"]["shown"], s["music"]["line"]), (False, True, "♫  Sparkle — RADWIMPS"))
        self.assertIn("Sparkle", t["music"])
        self.assertEqual((s["music"]["areas"][0]["w"], s["weather"]["areas"]), (416, []))
        self.assertFalse(gone["weather"]["shown"])
        for k, (w, h) in (("weather", (330, 150)), ("rings", (330, 128)), ("music", (416, 106))):
            self.assertGreater(self.lit(im, (*at({"weather": 0, "rings": 2, "music": 5}[k]), w, h)), 0.02, k)

    def test_a_line_of_the_clocks(self):
        line = lambda **k: {**{k_: v for k_, v in self.widget("music", (0, 0, 1, 1)).items() if k_ in ("id", "kind", "name", "url", "options")}, "line": True} | k
        song = {"track": "Sparkle", "artist": ""}
        ((s, _), (alone, _), (silent, _)) = self.draw({"desktop": self.desktop(self.quiet(), line(**{"in": "clock"})), "player": song},
                                                       {"desktop": self.desktop(self.widget("music", (1000, 700, 560, 34), line=True))},
                                                       {"desktop": self.desktop(self.widget("music", (1000, 700, 560, 34), line=True)), "player": None})
        self.assertEqual((s["clock"]["aside"], "14°  Overcast   ·   ♫  Sparkle" in s["clock"]["texts"]), ("♫  Sparkle", True))
        self.assertEqual((alone["music"]["texts"], silent["music"]["shown"]), (["♫  Sparkle"], False))

    def test_the_example_of_one(self):
        d = util.ROOT / "docs/examples/widget"
        e = lambda **o: {"id": "you.countdown", "kind": "you.countdown", "name": "Countdown", "url": (d / "Widget.qml").as_uri(), "align": "center", "ink": "dark", "back": "none", "u": 1,
                         "mask": "", "figures": [], "box": {"x": 100, "y": 100, "w": 260, "h": 130}, "options": {"what": "New Year", "day": "01-01"} | o}
        got = [s["you.countdown"] for s, _ in self.draw([e()], [e(day="12-17")], [e(day="12-18")], [e(day="someday")])]
        self.assertEqual([g["texts"] for g in got], [["15", "days to New Year"], ["Today", "New Year"], ["1", "day to New Year"], []])
        self.assertEqual([g["line"] for g in got], ["15 days to New Year", "New Year is today", "1 day to New Year", ""])


if __name__ == "__main__":
    unittest.main()
