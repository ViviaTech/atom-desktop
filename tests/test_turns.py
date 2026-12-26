"""What changes by itself (atom/turns.py), KDE's global themes as looks (atom/kdelooks.py), and a look in a file (atom/lookfile.py)."""
import json
import random
import unittest
import zipfile
from datetime import date, datetime
from pathlib import Path
from unittest import mock

import test_undo
from atom import kdelooks, lookfile, options, place, presets, theme, turns, util, walls


class Hours(test_undo.Desk):
    def setUp(self):
        super().setUp()
        self.picked = []
        self.enterContext(mock.patch.object(theme, "pick", lambda *a, **k: self.picked.append(k.get("preset") or (Path(a[0]).name, a[1]))))
        self.enterContext(mock.patch.object(place, "here", lambda: {"lat": 38.72, "lon": -9.14}))
        self.enterContext(mock.patch.object(presets, "wear_ready", lambda r, ids, ss: self.picked.append(r["id"]) or []))
        self.enterContext(mock.patch.object(turns, "moods", lambda: {"blue.png": "neon", "red.png": "neon", "green.png": "soft"}))

    def test_the_sun(self):
        for day, lat, lon, up, down in ((date(2026, 6, 21), 38.72, -9.14, 5 * 60 + 12, 20 * 60 + 5), (date(2026, 12, 21), 38.72, -9.14, 7 * 60 + 51, 17 * 60 + 18),
                                        (date(2026, 3, 20), 0, 0, 6 * 60 + 4, 18 * 60 + 11)):
            a, b = turns.sun(day, lat, lon)
            self.assertAlmostEqual(a, up, delta=4)
            self.assertAlmostEqual(b, down, delta=4)
        self.assertIsNone(turns.sun(date(2026, 6, 21), 78, 15))

    def test_nothing_is_due_where_nothing_was_asked(self):
        self.assertFalse(turns.wants())
        self.assertEqual(turns.tick(login=True), 0)
        self.assertEqual(self.picked, [])

    def test_two_looks_swap_once_and_what_was_changed_stays(self):
        options.put({"day.on": True, "day.when": "times", "day.from": "08:00", "day.to": "20:00", "day.light": "atom:solid-ground", "day.dark": "mine"})
        self.rice("look", "save", "mine")
        at = lambda h, m=0: datetime(2026, 5, 4, h, m)
        self.assertEqual(turns.tick(now=at(7, 59)), 61)
        self.assertEqual(self.picked, ["mine"])
        turns.tick(now=at(7, 59))
        self.assertEqual(self.picked, ["mine"])
        self.assertEqual(turns.tick(now=at(8)), turns.LONGEST + 1)
        turns.tick(now=at(12))
        self.assertEqual(self.picked, ["mine", "solid-ground"])
        turns.tick(now=at(20))
        self.assertEqual(self.picked, ["mine", "solid-ground", "mine"])

    def test_a_day_past_midnight_and_by_hand(self):
        options.put({"day.on": True, "day.when": "times", "day.from": "20:00", "day.to": "04:00"})
        self.assertEqual([turns.side(datetime(2026, 5, 4, h)) for h in (3, 5, 19, 21)], ["light", "dark", "dark", "light"])
        options.put({"day.when": "hand", "day.light": "atom:solid-ground"})
        turns.tick(now=datetime(2026, 5, 4, 12))
        self.assertEqual(self.picked, [])
        turns.main(["day", "light"])
        self.assertEqual((self.picked, turns.state()["worn"]), (["solid-ground"], "light"))

    def test_the_next_wallpaper(self):
        options.put({"wallpaper.every": "hour", "wallpaper.order": "row", "wallpaper.from": "all"})
        at = lambda h, m=0, d=4: datetime(2026, 5, d, h, m)
        turns.tick(now=at(10, 30))
        self.assertEqual(self.picked, [])                   # (just switched on)
        with mock.patch.object(turns, "datetime", mock.Mock(now=lambda: at(11), fromisoformat=datetime.fromisoformat)):
            self.assertEqual(turns.tick(now=at(11)), turns.LONGEST + 1)
        self.assertEqual(self.picked, [("green.png", "all")])
        turns.tick(now=at(11, 40))
        self.assertEqual(len(self.picked), 1)
        options.put({"wallpaper.every": "day"})
        turns.tick(now=at(23, 59))
        self.assertEqual(len(self.picked), 1)
        turns.tick(now=at(0, 0, 5))
        self.assertEqual(len(self.picked), 2)
        options.put({"wallpaper.every": "login"})
        turns.tick(now=at(0, 5, 5))
        turns.tick(login=True, now=at(0, 5, 5))
        self.assertEqual(len(self.picked), 3)

    def test_which_ones_take_turns(self):
        blue = self.walls / "blue.png"
        names = lambda source: [w.name for w in turns.candidates(blue, source)]
        self.assertEqual(names("mood"), ["blue.png", "red.png"])
        self.assertEqual(names("some"), ["blue.png", "green.png", "red.png"])           # (none is starred)
        options.put({"wallpaper.starred": ["green.png"]})
        self.assertEqual(names("some"), ["green.png"])

    def test_each_screen_its_own(self):
        options.put({"wallpaper.every": "hour", "wallpaper.each": True, "wallpaper.from": "all"})
        random.seed(4)
        turns.turn()
        self.assertEqual([s for _, s in self.picked], ["eDP-1", "DP-1"])                # (the one that leads last)
        self.assertEqual(len({n for n, _ in self.picked}), 2)


class Kde(test_undo.Desk):
    def setUp(self):
        super().setUp()
        d = self.t / "share/plasma/look-and-feel/org.x.sea"
        (d / "contents/previews").mkdir(parents=True)
        (d / "contents/previews/preview.png").touch()
        (d / "metadata.json").write_text(json.dumps({"KPlugin": {"Name": "Sea", "Authors": [{"Name": "Marta"}]}}))
        (d / "contents/defaults").write_text("[kdeglobals][General]\nColorScheme=Sea\n\n[kdeglobals][KDE]\nwidgetStyle=fusion\n\n[plasmarc][Theme]\nname=default\n\n"
                                             "[kdeglobals][Icons]\nTheme=nobody-has-it\n\n[Wallpaper]\nImage=Wave\n")
        (self.t / "share/color-schemes").mkdir()
        (self.t / "share/color-schemes/Sea.colors").write_text("[Colors:Window]\nBackgroundNormal=240,244,250\n\n[Colors:Selection]\nBackgroundNormal=0,120,200\n")
        w = self.t / "share/wallpapers/Wave/contents/images"
        w.mkdir(parents=True)
        for n in ("1024x768.png", "3840x2160.png", "1080x1920.png"):
            (w / n).touch()
        self.enterContext(mock.patch.object(kdelooks, "_data", lambda: [self.t / "share"]))

    def test_what_one_would_change(self):
        t, = kdelooks.there()
        self.assertEqual((t["name"], t["by"], [p["id"] for p in t["parts"]]), ("Sea", "Marta", ["wallpaper", "colours", "style"]))
        said, image = kdelooks.values("org.x.sea")
        self.assertEqual(said, {"colours.mood": "light", "colours.primary": "#0078c8", "apps.style": "Fusion"})
        self.assertEqual(image.name, "3840x2160.png")
        self.assertEqual(kdelooks.values("org.x.sea", ["style"]), ({"apps.style": "Fusion"}, None))
        with self.assertRaises(util.Refused):
            kdelooks.values("org.x.none")

    def test_worn_and_undone(self):
        before = options.snapshot()
        self.assertIsNone(self.rice("look", "kde", "org.x.sea", "colours,style")[1])
        self.assertEqual((options.get("apps.style"), options.get("colours.primary", "L")), ("Fusion", "#0078c8"))
        self.assertEqual(self.rice("undo"), ("Undone: “Sea”", None))
        self.assertEqual(options.snapshot(), before)


class Files(test_undo.Desk):
    def test_given_and_taken(self):
        options.put({"desk.media": "L", "launcher.style": "atom"})
        self.rice("look", "save", "mine")
        out, _ = self.rice("look", "give", "mine", str(self.t / "gift"), "--pictures")
        text = zipfile.ZipFile(out).read("look.json").decode()
        for private in (str(self.t), "DP-1", "eDP-1", '"Q"'):
            self.assertNotIn(private, text)
        self.assertEqual(sorted(zipfile.ZipFile(out).namelist()), ["look.json", "pictures/blue.png"])
        (self.walls / "blue.png").write_bytes((self.walls / "red.png").read_bytes())           # (another picture of the same name)
        self.assertEqual(self.rice("look", "take", out), ("mine 2", None))
        p = presets.find_preset(presets.presets(), "mine 2")
        self.assertEqual({Path(e["image"]).name for e in p["layout"]}, {"blue-2.png"})
        self.assertEqual(p["set"]["launcher.style"], "atom")
        self.assertIsNone(self.rice("undo")[1])
        self.assertIsNone(presets.find_preset(presets.presets(), "mine 2"))

    def test_without_its_pictures_ones_own_stay(self):
        self.rice("look", "save", "mine")
        out, _ = self.rice("look", "give", "mine", str(self.t / "gift.atomlook"))
        walls.set_current(self.walls / "green.png")
        self.rice("look", "take", out)
        self.assertEqual({Path(e["image"]).name for e in presets.find_preset(presets.presets(), "mine 2")["layout"]}, {"green.png"})

    def test_what_isnt_one(self):
        f = self.t / "x.atomlook"
        for data in (b"nothing", None):
            if data is None:
                with zipfile.ZipFile(f, "w") as z:
                    z.writestr("look.json", json.dumps({"name": "x", "look": {"format": 4, "layout": [{"image": 3}]}}))
            else:
                f.write_bytes(data)
            with self.assertRaisesRegex(util.Refused, "isn't a look"):
                lookfile.read(f)

    def test_nothing_leaves_the_folder_of_the_pictures(self):
        self.rice("look", "save", "mine")
        out, _ = self.rice("look", "give", "mine", str(self.t / "gift"))
        with zipfile.ZipFile(out, "a") as z:
            z.write(self.walls / "red.png", "pictures/../../evil.png")
            z.writestr("pictures/broken.png", b"not a picture")
        self.assertEqual(lookfile.read(out)["pictures"], ["broken.png"])
        self.rice("look", "take", out)
        self.assertFalse((self.walls / "broken.png").exists())
        self.assertFalse(list(self.t.rglob("evil.png")))

    def test_another_name(self):
        self.rice("look", "save", "mine")
        options.put({"day.light": "mine"})
        self.assertEqual(self.rice("look", "rename", "mine", "Summer nights")[0], "Summer nights")
        self.assertEqual(options.get("day.light"), "Summer nights")
        self.assertEqual([p["name"] for p in presets.presets()], ["Summer nights"])
        self.rice("undo")
        self.assertEqual([p["name"] for p in presets.presets()], ["mine"])


if __name__ == "__main__":
    unittest.main()
