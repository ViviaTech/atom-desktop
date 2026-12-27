"""How a taskbar looks (atom/bar.py look()): kept with a saved look, worn again, copied to another bar, and what the
Customize page's Taskbar is told. plasmashell is a stand-in: the bars are data, what would be written is recorded. The real
thing on two screens: tools/nested/test-bar-copies.sh."""
import copy
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from atom import bar, materials, options, presets, screens, util  # noqa: E402

PLAIN = {"location": "bottom", "alignment": "center", "lengthMode": "fill", "hiding": "none", "opacity": "adaptive",
         "floating": False, "floatingApplets": False, "offset": 0, "minimumLength": 2560, "maximumLength": 2560,
         "focusShortcut": ""}
LAYOUT = {"version": 1, "zones": {"start": [{"id": "a", "items": [2], "props": {}}], "center": [], "end": []}, "stash": [3]}


def atom(i, screen, style="islands", options="", window=None, width=2560):
    return {"id": i, "kind": "atom", "type": bar.CONTAINER, "screen": screen, "geometry": [0, 0, width, 1440],
            "location": "bottom", "height": 52, "order": "2;3", "layout": json.dumps(LAYOUT), "style": style,
            "styleOptions": options, "window": dict(PLAIN, **(window or {})),
            "widgets": [{"id": 2, "type": "com.viviatech.launcher"}, {"id": 3, "type": "com.viviatech.clock"}]}


SS = [{"id": "Q", "name": "DP-2", "screen": 0, "main": True, "x": 0, "image": "/w/q.jpg"},
      {"id": "L", "name": "eDP-1", "screen": 1, "main": False, "x": 2560, "image": "/w/l.jpg"}]


class Bars(unittest.TestCase):
    def setUp(self):
        self.t = Path(self.enterContext(tempfile.TemporaryDirectory()))
        (self.t / "config").mkdir()
        (self.t / "state").mkdir()
        self.bars = [atom(1, 0, "bubbles", '{"corner": "soft"}'), atom(2, 1, width=1536),
                     {"id": 9, "kind": "kde", "type": "org.kde.panel", "screen": 1, "geometry": [0, 0, 1536, 960],
                      "location": "top", "height": 40, "order": "", "widgets": []}]
        self.config, self.windows, self.layouts, self.applied = [], [], [], []
        for p in (mock.patch.object(util, "SETTINGS", self.t / "config/settings.json"),
                  mock.patch.object(util, "STATE", self.t / "state"),
                  mock.patch.object(util, "_locks", {}),
                  mock.patch.object(materials, "apply", lambda **kw: self.applied.append("materials")),
                  mock.patch.object(bar, "bars", lambda: copy.deepcopy(self.bars)),
                  mock.patch.object(bar, "set_config", lambda ids, v: self.config.append((ids, v)) or ids),
                  mock.patch.object(bar, "window", lambda i, v: self.windows.append((i, v))),
                  mock.patch.object(bar, "apply", lambda i, t: self.layouts.append((i, t)) or {"id": i}),
                  mock.patch.object(bar, "backup", lambda: Path("/backup")),
                  mock.patch.object(screens, "screens", lambda *a: copy.deepcopy(SS))):
            p.start()
            self.addCleanup(p.stop)
        self.addCleanup(lambda: [util._locks.popitem()[1].close() for _ in range(len(util._locks))])

    def command(self, *args):
        out = []
        code = bar.command(list(args), out.append)
        return code, out


class Looks(Bars):
    def test_a_look_is_the_style_its_options_and_plasmas_settings(self):
        looks = bar.looks(SS)
        self.assertEqual((looks["Q"]["style"], looks["Q"]["options"]), ("bubbles", {"corner": "soft"}))
        self.assertEqual(looks["Q"]["window"], {k: PLAIN[k] for k in bar.LOOK_WINDOW})
        self.assertNotIn("share", looks["Q"])                       # (as long as the screen: no length of its own)
        self.assertEqual(looks["L"]["style"], "islands")            # (Atom's bar, not KDE's panel on that screen)

    def test_looks_without_screen_index_never_raises_keyerror(self):
        """`atom/desk/show.py` hands screen dicts without Plasma's `screen` index: match by geometry and never log KeyError."""
        self.bars[1]["geometry"] = [2560, 0, 1536, 960]
        bare = [{"id": s["id"], "name": s["name"], "x": s["x"], "y": 0} for s in SS]
        logged = []
        with mock.patch.object(util, "log", lambda *a: logged.append(a)):
            got = presets.bar_looks(bare)
        self.assertEqual(logged, [])
        self.assertEqual({k: v["style"] for k, v in got.items()}, {"Q": "bubbles", "L": "islands"})

    def test_an_option_at_its_default_changes_nothing(self):
        a = bar.look(atom(1, 0, "bubbles", '{"corner": "pill", "gap": "normal"}'))
        self.assertTrue(bar.same_look(a, bar.look(atom(2, 1, "bubbles"))))
        self.assertFalse(bar.same_look(a, bar.look(atom(2, 1, "bubbles", '{"gap": "wide"}'))))
        self.assertFalse(bar.same_look(a, bar.look(atom(2, 1, "bubbles", "", {"location": "top"}))))
        # (a key another style left behind isn't this one's)
        self.assertTrue(bar.same_look(a, bar.look(atom(2, 1, "bubbles", '{"left": "over"}'))))

    def test_wearing_a_look_writes_only_what_differs(self):
        want = bar.look(atom(1, 0, "drawer", "", {"lengthMode": "fit", "hiding": "dodgewindows"}))
        self.assertFalse(bar.wear(self.bars[0], bar.look(self.bars[0])))
        self.assertEqual((self.config, self.windows), ([], []))
        self.assertTrue(bar.wear(self.bars[1], want))
        self.assertEqual(self.config, [([2], {"Style": "drawer", "StyleOptions": "{}"})])
        self.assertEqual(self.windows, [(2, {"lengthMode": "fit", "hiding": "dodgewindows"})])
        self.assertFalse(bar.wear(self.bars[1], dict(want, style="gone")))          # (a style removed since)

    def test_a_length_of_its_own_is_a_part_of_the_screen(self):
        want = bar.look(atom(1, 0, window={"lengthMode": "custom", "minimumLength": 1280, "maximumLength": 1920}))
        self.assertEqual(want["share"], [0.5, 0.75])
        bar.wear(self.bars[1], want)
        self.assertEqual(self.windows[-1][1], {"lengthMode": "custom", "minimumLength": 768, "maximumLength": 1152, "length": 1152})

    def test_wearing_a_custom_length_without_geometry_never_collapses_it(self):
        want = bar.look(atom(1, 0, "bubbles", window={"lengthMode": "custom", "minimumLength": 1280, "maximumLength": 1920}))
        for geom in (None, [], [0, 0, 0, 0]):
            self.windows.clear()
            target = dict(self.bars[1], geometry=geom)
            self.assertTrue(bar.wear(target, want))
            sent = self.windows[-1][1]
            self.assertEqual(sent, {"lengthMode": "custom"})
            for k in ("minimumLength", "maximumLength", "length"):
                self.assertNotIn(k, sent)
        self.windows.clear()
        self.assertTrue(bar.wear(self.bars[1], dict(want, share=[0.0, 0.0])))
        for k in ("minimumLength", "maximumLength", "length"):
            self.assertNotIn(k, self.windows[-1][1])
        # moving onto a vertical edge measures along that edge's height, not the old width
        self.windows.clear()
        side = bar.look(atom(1, 0, "bubbles", window={"location": "left", "lengthMode": "custom", "minimumLength": 360, "maximumLength": 720}))
        side["share"] = [0.25, 0.5]
        bar.wear(self.bars[1], side)
        self.assertEqual(self.windows[-1][1], {"location": "left", "lengthMode": "custom", "minimumLength": 360, "maximumLength": 720, "length": 720})

    def test_windowsgobelow_and_focus_shortcut_stay_in_looks_and_wear(self):
        src = atom(1, 0, "islands", window={"hiding": "windowsgobelow", "focusShortcut": "Meta+Alt+B"})
        dst = atom(2, 1, "islands", window={"hiding": "none", "focusShortcut": ""})
        want = bar.look(src)
        self.assertEqual((want["window"]["hiding"], want["window"]["focusShortcut"]), ("windowsgobelow", "Meta+Alt+B"))
        self.assertTrue(bar.wear(dst, want))
        self.assertEqual(self.windows[-1], (2, {"hiding": "windowsgobelow", "focusShortcut": "Meta+Alt+B"}))
        self.windows.clear()
        self.assertTrue(bar.wear(src, bar.look(dst)))
        self.assertEqual(self.windows[-1], (1, {"hiding": "none", "focusShortcut": ""}))
        # an older look saved before focusShortcut existed matches an empty shortcut and never wipes a set one
        old = bar.look(dst)
        old["window"].pop("focusShortcut", None)
        self.assertTrue(bar.same_look(old, bar.look(dst)))
        self.windows.clear()
        old["style"] = "bubbles"
        bar.wear(src, old)
        self.assertNotIn("focusShortcut", self.windows[-1][1])

    def test_a_copy(self):
        options.put({"taskbar.material": "liquid", "taskbar.tint": "primary", "taskbar.frost": 6,
                     "taskbar.docked.tint": "surface", "taskbar.clock.secs": True, "taskbar.tray.apps": "all"}, ["Q"])
        options.put({"taskbar.material": "solid", "ui.size": 1.3}, ["L"])
        code, out = self.command("copy", "--screen", "DP-2")
        self.assertEqual((code, json.loads(out[0])["copied"]), (0, [2]))
        i, t = self.layouts[0]
        self.assertEqual((i, t["zones"]["start"][0]["widgets"], t["stash"]), (2, ["com.viviatech.launcher"], []))
        self.assertEqual(self.config, [([2], {"Style": "bubbles", "StyleOptions": '{"corner": "soft"}'})])
        self.assertEqual(options.get("taskbar.material", "L"), "liquid")
        self.assertEqual(options.get("taskbar.tint", "L"), "primary")
        self.assertEqual(options.get("taskbar.frost", "L"), 6)
        self.assertEqual(options.get("taskbar.docked.tint", "L"), "surface")
        self.assertTrue(options.get("taskbar.clock.secs", "L"))
        self.assertEqual(options.get("taskbar.tray.apps", "L"), "all")
        self.assertEqual(options.get("ui.size", "L"), 1.3)                # (each screen keeps its own size)
        self.assertIn("materials", self.applied)
        with self.assertRaisesRegex(ValueError, "no other Atom bar"):
            self.command("copy", "--screen", "DP-2", "--to", "DP-2")
        with self.assertRaisesRegex(ValueError, "no screen DP-7"):
            self.command("copy", "--screen", "DP-7")
        # copying to one specific screen (--to) leaves a third screen untouched
        third = {"id": "T", "name": "HDMI-A-1", "screen": 2, "main": False, "x": 4096, "image": "/w/t.jpg"}
        self.bars.append(atom(3, 2, "full"))
        options.put({"taskbar.material": "matte"}, ["Q"])
        options.put({"taskbar.material": "satin"}, ["T"])
        with mock.patch.object(screens, "screens", lambda *a: copy.deepcopy(SS + [third])):
            self.assertEqual(self.command("copy", "--screen", "DP-2", "--to", "eDP-1")[0], 0)
        self.assertEqual((options.get("taskbar.material", "L"), options.get("taskbar.material", "T")), ("matte", "satin"))

    def test_options_on_the_command_line(self):
        self.command("option", "--screen", "DP-2", "gap=wide")
        self.assertEqual(self.config, [([1], {"StyleOptions": '{"corner": "soft", "gap": "wide"}'})])
        for wrong in ("gap=huge", "colour=red", "gap"):
            with self.assertRaises(ValueError):
                self.command("option", "--screen", "DP-2", wrong)
        self.assertEqual(len(self.config), 1)

    def test_a_style_for_one_screen(self):
        with mock.patch.object(bar, "set_style", lambda ids, s: ids) as _:
            self.assertEqual(self.command("style", "--screen", "eDP-1", "full"), (0, ["2"]))

    def test_the_page(self):
        p = bar.page()
        self.assertEqual({n: (s["bar"], s["style"], s["widgets"]) for n, s in p["screens"].items()},
                         {"DP-2": (1, "bubbles", ["com.viviatech.launcher"]), "eDP-1": (2, "islands", ["com.viviatech.launcher"])})
        with mock.patch.object(bar, "bars", side_effect=OSError("no plasmashell")):
            self.assertEqual(bar.page()["screens"], {})


class SavedLooks(Bars):
    def saved(self):
        return {"name": "x", "layout": [dict(e, bar=v) for e, v in zip(copy.deepcopy(SS), bar.looks(SS).values())]}

    def test_saving_and_loading(self):
        with tempfile.TemporaryDirectory() as t, mock.patch.object(presets, "PRESETS", Path(t) / "p.json"), \
                mock.patch.object(presets, "LIGHTS", Path(t) / "rgb.json"), mock.patch.object(presets, "current_wallpaper", lambda: "/w/q.jpg"), \
                mock.patch.object(presets, "overrides", lambda: {}):
            presets.preset_save("mine", copy.deepcopy(SS))
            p = json.loads((Path(t) / "p.json").read_text())[0]
        self.assertEqual({e["id"]: e["bar"]["style"] for e in p["layout"]}, {"Q": "bubbles", "L": "islands"})
        want = presets.plan(p, SS)
        self.assertEqual(presets.wear_bars(want, SS), [])                   # (as it was saved)
        self.bars[0]["style"] = "full"
        self.assertEqual(presets.wear_bars(want, SS), [1])
        self.assertEqual(self.config[0][1]["Style"], "bubbles")

    def test_it_matches_only_with_its_bars(self):
        p = self.saved()
        want = presets.plan(p, SS)
        self.assertTrue(presets.look_matches(p, want, SS, ({}, {})))
        self.bars[1]["style"] = "full"
        self.assertFalse(presets.look_matches(p, want, SS, ({}, {})))
        with mock.patch.object(bar, "bars", side_effect=OSError("no plasmashell")):
            self.assertTrue(presets.look_matches(p, want, SS, ({}, {})))          # (nobody to ask: the rest decides)

    def test_an_older_look_leaves_the_bars_alone(self):
        self.assertEqual(presets.wear_bars(presets.plan({"layout": copy.deepcopy(SS)}, SS), SS), [])

    def test_a_new_monitor_mirrors_the_main_ones_bar(self):
        third = {"id": "N", "name": "HDMI-A-1", "screen": 2, "main": False, "x": 9000, "image": ""}
        want = presets.plan(self.saved(), SS + [third])
        self.assertEqual((want["N"]["how"], want["N"]["bar"]["style"]), ("mirror", "bubbles"))


if __name__ == "__main__":
    unittest.main()
