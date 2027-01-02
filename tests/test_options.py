"""Atom's settings, each declared once (atom/options): what a value can be, whose it is, how a change is kept and taken back,
that a saved look brings every one of its settings back, what files of before become, and that the shell's own copy of the
declarations (qml/Atom/options.js) is up to date."""
import json
import unittest
from unittest import mock

import api
import test_undo
from atom import options, presets, util
from atom.options import commands, effects, format as names, kinds
from atom.options.table import ALL, DESK, EACH, LOOK, OWN, PLACES

SS = [{"id": "Q", "name": "DP-1", "label": "1440p", "main": True}, {"id": "L", "name": "eDP-1", "label": "Laptop", "main": False}]


def another(o):
    """A value `o` can have, other than its default."""
    k = o.kind
    if isinstance(k, kinds.Switch):
        return not o.default
    if isinstance(k, kinds.Installed):
        return "breeze-dark"
    if isinstance(k, kinds.Choice):
        return next((v for v in k.of if v != o.default), None)
    if isinstance(k, kinds.Number):
        return k.near(k.hi if o.default != k.hi else k.lo)
    if isinstance(k, kinds.Colour):
        return "#123456"
    if isinstance(k, kinds.Spot):
        return {"at": "bottom right", "x": 40, "y": 60}
    if isinstance(k, kinds.Font):
        return "Rubik"
    if isinstance(k, kinds.Hour):
        return "09:30"
    if isinstance(k, kinds.Data):
        return {"a": {"name": "A", "material": "satin", "adds": {}}} if isinstance(k.like, dict) else ["a"]
    return "101" if k.like else "words"


class Declared(unittest.TestCase):
    def test_every_one_is_whole(self):
        there = options.every()
        self.assertEqual(len({o.path for o in there}), len(there))
        for o in there:
            with self.subTest(o.path):
                self.assertEqual(o.kind.near(o.default), o.default)
                if not isinstance(o.kind, kinds.Font) and not (isinstance(o.kind, kinds.Installed) and o.default not in o.kind.of) \
                        and not (hasattr(o.kind, "lacks") and o.kind.lacks(o.default)):         # (what isn't installed here)
                    self.assertEqual(o.kind.parse(o.kind.text(o.default)), o.default)
                self.assertTrue(o.name and o.said and o.kind.takes())
                self.assertIn(o.whose, (ALL, EACH, OWN))
                self.assertIn(o.part, (LOOK, DESK, ""))
                self.assertIn(o.store, options.STORES)
                self.assertIs(options.find(o.path), o) if o in options.TABLE else self.assertEqual(options.find(o.path).path, o.path)
                json.dumps(o.kind.js())
        self.assertGreater(len(there), 150)

    def test_what_a_change_runs_is_there(self):
        """`applies` names a step of effects.run()."""
        src = (util.ROOT / "atom/options/effects.py").read_text()
        for o in options.every():
            if o.applies:
                self.assertRegex(src, rf'"{o.applies}"( in want|[)}}])', o.path)

    def test_no_name_is_inside_another(self):
        """A section's name can't be a setting's too (a file has one or the other there)."""
        paths = {o.path for o in options.every()}
        for p in paths:
            up = p.split(".")
            for n in range(1, len(up)):
                self.assertNotIn(".".join(up[:n]), paths)

    def test_the_shells_copy_is_todays(self):
        self.assertEqual(options.JS.read_text(), options.js(), "a setting changed: python3 -c 'from atom import options; options.write_js()'")
        self.assertEqual(options.WORDS.read_text(), options.words_js(), "the same command writes the Customize page's")


class Values(unittest.TestCase):
    def test_a_number(self):
        n = kinds.Number(3, 16, 1, "px")
        self.assertEqual([n.near(v) for v in (8, 8.4, 99, -1, True, "8", None, float("nan"), float("inf"), [8])], [8, 8, 16, 3, None, None, None, None, None, None])
        self.assertEqual([n.parse(t) for t in ("8", " 9px ", "1e9")], [8, 9, 16])
        a = kinds.Number(0, 1, 0.02, auto=True)
        self.assertEqual((a.near("auto"), a.near(0), a.parse("Auto"), a.text("auto"), a.text(0.5)), ("auto", 0.0, "auto", "auto", "0.5"))
        for bad in ("auto", "lots", ""):
            with self.assertRaisesRegex(kinds.Wrong, "a number from 3 to 16"):
                n.parse(bad)

    def test_a_switch(self):
        s = kinds.Switch()
        self.assertEqual([s.near(v) for v in (True, False, 1, 0, "on", "auto", None)], [True, False, None, None, None, None, None])
        self.assertEqual([s.parse(t) for t in ("on", "YES", "0", "off")], [True, True, False, False])
        sa = kinds.Switch(auto=True)
        self.assertEqual([sa.near(v) for v in ("auto", True, False, "on", None)], ["auto", True, False, None, None])
        self.assertEqual([sa.parse(t) for t in ("auto", "As the bar", "on", "false")], ["auto", "auto", True, False])
        self.assertEqual((sa.text("auto"), sa.text(True), sa.text(False)), ("auto", "on", "off"))

    def test_a_choice_by_its_name_too(self):
        c = kinds.Choice({"pills": "Pills", "none": "Clear glass"})
        self.assertEqual([c.parse(t) for t in ("pills", "PILLS", "clear-glass")], ["pills", "pills", "none"])
        self.assertEqual([c.near(v) for v in ("pills", "Pills", ["pills"], None)], ["pills", None, None, None])
        with self.assertRaisesRegex(kinds.Wrong, "one of pills, none"):
            c.parse("")

    def test_a_colour(self):
        c = kinds.Colour(("primary",))
        self.assertEqual([c.near(v) for v in ("#AABBCC", "primary", "", "auto", "#abc", "red", 3)], ["#aabbcc", "primary", "", None, None, None, None])
        self.assertEqual((c.parse("none"), c.parse("auto")), ("", ""))
        ca = kinds.Colour(("primary",), auto=True)
        self.assertEqual([ca.near(v) for v in ("auto", "", "primary", "#AABBCC", "red")], ["auto", "", "primary", "#aabbcc", None])
        self.assertEqual([ca.parse(t) for t in ("auto", "As the bar", "none", "", "primary")], ["auto", "auto", "", "", "primary"])
        self.assertEqual((ca.text("auto"), ca.text("")), ("auto", "none"))


class Whose(unittest.TestCase):
    """This screen's own, else everybody's, else the default."""

    def setUp(self):
        api.own_settings(self, ss=SS)

    def file(self):
        return {k: v for k, v in json.loads(util.SETTINGS.read_text()).items() if k != "version"}

    def test_reading(self):
        api.write_settings({"taskbar": {"material": "satin", "tint": "mauve"}, "screens": {"L": {"taskbar": {"material": "gone"}}, "Q": {"taskbar": {"material": "aurora"}}}})
        self.assertEqual([options.get("taskbar.material", s) for s in (None, "Q", "L", "new")], ["satin", "aurora", "satin", "satin"])
        self.assertEqual(options.get("taskbar.tint", "Q"), "")          # (one it can't be: the next that can)
        self.assertEqual(options.get("launcher.material"), "matte")
        with self.assertRaisesRegex(options.Unknown, "did you mean strip.order"):
            options.get("strip.ordr")

    def test_everybodys_ends_a_screens_own_but_one_thats_unplugged_keeps_it(self):
        api.write_settings({"screens": {"Q": {"windows": {"tint": "accent"}}, "away": {"windows": {"tint": "primary"}}}})
        options.put({"windows.tint": "tertiary"})
        self.assertEqual(self.file(), {"windows": {"tint": "tertiary"}, "screens": {"away": {"windows": {"tint": "primary"}}}})
        d = options.Draft()
        d.want({"windows.tint": "surface"}, keep=True)                  # (only where one has none)
        d.write()
        self.assertEqual(options.get("windows.tint", "away"), "primary")

    def test_a_screens_own_is_only_what_differs(self):
        options.put({"ui.size": 1.2}, ["L"])
        self.assertEqual(self.file(), {"screens": {"L": {"ui": {"size": 1.2}}}})
        options.put({"ui.size": 1}, ["L"])
        self.assertEqual(self.file(), {})
        options.put({"ui.size": 1.2, "taskbar.tint": "accent"})
        options.put({"taskbar.tint": ""}, ["L"])                        # (none there: that's a choice too)
        self.assertEqual([options.get("taskbar.tint", s) for s in ("Q", "L")], ["accent", ""])
        options.put({"taskbar.tint": None}, ["L"])
        self.assertEqual(options.get("taskbar.tint", "L"), "accent")

    def test_one_kept_is_its_own_even_when_its_everybodys(self):
        options.change({"ui.size": 1.0}, ["L"], keep=True)              # ("Its own size", switched on)
        self.assertEqual((options.own("ui.size", "L"), options.own("ui.size", "Q")), (1.0, None))
        options.change({"ui.size": 1.3}, keep=True)
        self.assertEqual([options.get("ui.size", s) for s in ("Q", "L")], [1.3, 1.0])
        options.change({"ui.size": None}, ["L"], keep=True)
        self.assertEqual((options.own("ui.size", "L"), options.get("ui.size", "L")), (None, 1.3))

    def test_what_cant_be_changes_nothing(self):
        for bad, where in (({"strip.order": "screen", "strip.size": "big"}, None), ({"desk.nope": 1}, None), ({"strip.order": "screen"}, ["Q"])):
            with self.assertRaises(ValueError):
                options.put(bad, where)
        self.assertEqual(self.file(), {})

    def test_a_new_screen_starts_like_the_main_one(self):
        options.put({"taskbar.material": "aurora", "ui.size": 1.3}, ["Q"])
        options.put({"taskbar.tint": "accent"})
        options.like("Q", ["L"])
        self.assertEqual(options.get("taskbar.material", "L"), "aurora")
        self.assertEqual(options.get("ui.size", "L"), 1.0)              # (a size fits its monitor)

    def test_the_colours_picked_are_each_screens_alone(self):
        with mock.patch.object(presets, "OVERRIDES", util.STATE / "overrides.json"):
            options.put({"colours.mood": "void", "colours.strength": 1.2}, ["Q"])
            self.assertEqual(presets.overrides(), {"Q": {"mood": "void", "intensity": 1.2}})
            options.put({"colours.mood": "auto"}, ["Q"])
            self.assertEqual(presets.overrides(), {"Q": {"intensity": 1.2}})
            options.put({"colours.strength": None})
            self.assertEqual(presets.overrides(), {})

    def test_whats_wrong_in_the_file(self):
        self.assertEqual(options.problems({}), [])
        said = " | ".join(w for w, _ in options.problems({"version": 5, "strip": {"ordr": 1, "order": "loud"}, "x": 1, "screens": {"Q": {"strip": {"order": "screen"}, "ui": {"size": "big"}}}}))
        for words in ("'strip.ordr', which is none (did you mean strip.order?)", "strip.order is one of name, screen, recent, not 'loud': Name is used",
                      "'x'", "strip.order is the same on every screen: what Q has", "ui.size on Q is a number from 0.5 to 3.5"):
            self.assertIn(words, said)


class Commands(unittest.TestCase):
    """`atom set`, `atom get` and the settings with a shorter name."""

    def setUp(self):
        api.own_settings(self, ss=SS)
        self.enterContext(mock.patch("atom.theme.focused_output", lambda: "eDP-1"))

    def run_(self, *args, screen=None):
        import contextlib
        import io
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = commands.run(list(args), screen)
        return code or 0, out.getvalue().strip()

    def test_one(self):
        self.assertEqual(self.run_("set", "strip.order", "Screen"), (0, "screen"))
        self.assertEqual(self.run_("get", "strip.order"), (0, "name    Name\n* screen  Screen\n  recent  Last used"))
        self.assertEqual(self.run_("set", "strip.order", "name"), (0, "name"))
        self.assertEqual(self.run_("desk", "date", "default"), (0, "auto"))
        self.assertEqual(self.run_("bar", "follow", "off"), (0, "off"))
        self.assertEqual(json.loads(util.SETTINGS.read_text()), {"version": 6, "taskbar": {"follow": False}})
        self.assertEqual(self.run_("set", "strip.order", "loud")[0], "strip.order is one of name, screen, recent, not 'loud'")
        self.assertIn("did you mean strip.order", self.run_("set", "strip.orders", "screen")[0])

    def test_on_a_screen(self):
        self.run_("set", "windows.tint", "accent", screen="focused")
        self.assertEqual([options.get("windows.tint", s) for s in ("Q", "L")], ["", "accent"])
        self.assertEqual(self.run_("get", "windows.tint", screen="L"), (0, "accent"))
        self.run_("set", "windows.tint", "none", screen="all")
        self.assertEqual(options.get("windows.tint", "L"), "")
        self.assertIn("no screen 'HDMI-9'", self.run_("set", "windows.tint", "accent", screen="HDMI-9")[0])
        self.assertIn("the same on every screen", self.run_("set", "strip.order", "screen", screen="DP-1")[0])

    def test_all_of_a_section(self):
        self.assertEqual(json.loads(self.run_("get", "strip", "--json")[1])["strip.height"], 8)
        self.assertEqual(set(json.loads(self.run_("get", "--json")[1])), {o.path for o in options.every()})
        self.assertIn("no setting 'nope'", self.run_("get", "nope")[0])

    def test_every_short_name_is_a_settings(self):
        for path in commands.SHORT.values():
            self.assertIsNotNone(options.find(path), path)


class BackAndForth(test_undo.Desk):
    """Every setting there is: changed, undone and redone, and, where it's part of the look, saved and worn again."""

    def setUp(self):
        super().setUp()
        self.enterContext(mock.patch("atom.modules.follow", lambda mid: None))
        self.enterContext(mock.patch("atom.icons.apply"))

    def test_each_comes_back(self):
        for o in options.every():
            if not o.part or (v := another(o)) is None:
                continue
            for where in ([None] if o.whose != OWN else []) + ([["L"]] if o.whose != ALL else []):
                with self.subTest(o.path, on=where):
                    screen = where and where[0]
                    was = options.snapshot()
                    new = o.default if options.get(o.path, screen) == v else v       # (what KDE keeps may differ from Atom's own: no powerdevil here, no sound of its)
                    options.change({o.path: new}, where)
                    self.assertEqual(options.get(o.path, screen), new)
                    changed = options.snapshot()
                    self.assertNotEqual(changed, was)
                    self.assertIsNone(self.rice("undo")[1])
                    self.assertEqual(options.snapshot(), was)
                    self.assertIsNone(self.rice("redo")[1])
                    self.assertEqual(options.snapshot(), changed)
                    self.rice("undo")

    def test_a_look_brings_back_all_it_has(self):
        look = [o for o in options.every() if o.part == LOOK and another(o) is not None and not o.path.startswith("materials.")]
        shared = {o.path: another(o) for o in look if o.whose != OWN}
        own = {o.path: another(o) for o in look if o.whose == OWN} | {"windows.material": "aurora", "windows.tint": "", "ui.size": 0.8}
        options.put(shared)
        options.put(own, ["L"])
        asked = {(o.path, s): options.get(o.path, s) for o in look for s in ("Q", "L")}
        self.assertIsNone(self.rice("look", "save", "mine")[1])
        self.assertEqual(presets.current_theme(self.ss), "mine")
        options.put({o.path: None for o in look})
        self.assertEqual(presets.current_theme(self.ss), "")
        self.assertIsNone(self.rice("look", "load", "mine")[1])
        self.assertEqual({k: options.get(*k) for k in asked}, asked)
        self.assertEqual(presets.current_theme(self.ss), "mine")

    def test_the_rest_of_the_settings_arent_in_a_look(self):
        options.put({"taskbar.follow": False, "pad.speed": 900, "colours.keep": True})
        self.rice("look", "save", "mine")
        text = json.dumps(presets.presets())
        for path in ("taskbar.follow", "pad.speed", "colours.keep", "strip.height"):
            self.assertNotIn(path, text)

    def test_what_isnt_the_desks_leaves_no_step(self):
        options.change({"pad.speed": 900, "weather.city": "Porto"})
        self.assertEqual(test_undo.undo.load()["steps"], [])


class Effects(test_undo.Desk):
    def test_each_thing_is_done_once(self):
        for values, ran in (({"strip.order": "screen", "launcher.size": 1.4, "motion.ring": "glide"}, []),         # (the shell reads them live)
                            ({"desk.clock.face": "orbit", "desk.widgets": ["clock"]}, ["desk"]), ({"windows.tint": "accent", "windows.frost": 3}, ["materials"]),
                            ({"strip.size": 1.4}, ["top"]), ({"lock.face": "orbit"}, ["lock"]), ({"lights.razer.brightness": 3}, ["lights"]),
                            ({"ui.size": 1.4, "desk.clock.face": "still", "strip.size": 1.2}, ["size"]),
                            ({"ui.size": 1.1, "windows.frost": 5}, ["size", "materials"]), ({"desk.widgets": ["clock", "music"], "windows.frost": 6}, ["desk", "materials"]),
                            ({"colours.dark": 0.1, "desk.clock.face": "quiet", "windows.tint": ""}, ["theme"])):
            with self.subTest(values):
                self.ran.clear()
                options.change(values)
                self.assertEqual([r for r in self.ran if r], ran)

    def test_nothing_changed_nothing_done(self):
        options.change({"desk.clock.face": "orbit"})
        self.ran.clear()
        self.assertEqual(options.change({"desk.clock.face": "orbit"}), ([], []))
        self.assertEqual(self.ran, [])
        self.assertEqual(effects.run([]), [])


# a settings.json of 2.0 with something of everything in it
OLD = {
    "version": 2, "soft_tint": 0.4, "depth": 0.03, "light_ui": False, "icon_theme": "breeze-dark", "desk_media": "L", "wallpaper_dir": "~/Pics",
    "wallhaven_exclude": ["cars"], "ui": {"auto": True, "size": 1.2, "clock_pt": 11}, "top": {"size": 1.1}, "launcher": {"style": "atom", "size": 1.3},
    "selector": {"style": "glide"}, "lock": {"face": "orbit", "depth": True}, "desk": {"clock": "monument", "music": "off", "date": "short"},
    "bar": {"gpus": "each", "follow": False, "new_screens": False, "style": "liquid"}, "backdrop": {"style": "noise"},
    "displays": {"Q": {"size": 1.5, "keep_colours": True}, "L": {"size": 1.2}},
    "osk": {"Q": {"size": 0.8, "x": 0.5}},
    "materials": {"Q": {"taskbar": "satin", "launcher": "matte", "windows": "liquid"}, "L": {"taskbar": "satin", "launcher": "matte", "windows": "solid", "keyboard": "clear"}},
    "material_places": {"sheets": {"tint": "accent", "amount": None}, "taskbar_docked": {"frost": 0}, "L": {"sheets": {"tint": ""}, "keys": {"material": "satin", "outline": 0.5}}},
    "material_params": {"satin": {"sheen": 0.7}}, "material_mixes": {"night": {"name": "Night", "material": "liquid", "adds": {"frost": 9, "amount": None}}},
    "modules": {"claude": {"mode": "off", "enabled": False, "config": {"alerts": False}}, "voice": {"enabled": True}},
    "features": {"tiling": "on", "gamepad": "off", "room": "auto"}, "update_check": {"about": "a laptop"},
    "pad": {"mode": "auto", "speed": 900}, "tv_focus": {"rgb": True}, "mine": {"kept": 1},
}
NEW = {
    "version": 6, "colours": {"blue": 0.4, "dark": 0.03, "light": False}, "icons": {"set": "breeze-dark"}, "wallpaper": {"folder": "~/Pics"},
    "wallhaven": {"exclude": ["cars"]}, "ui": {"fit": True, "size": 1.2}, "strip": {"size": 1.1}, "launcher": {"style": "atom", "size": 1.3, "material": "matte"},
    "motion": {"ring": "glide"}, "lock": {"face": "orbit", "depth": "on"}, "desk": {"clock": {"face": "monument", "date": "short"}, "widgets": ["clock"], "media": "L"},
    "displays": {"new": "none"}, "taskbar": {"gpus": "each", "follow": False, "material": "satin", "docked": {"frost": 0}}, "panels": {"material": "satin", "tint": "accent"},
    "windows": {"material": "liquid"}, "keyboard": {"material": "liquid"},
    "materials": {"satin": {"sheen": 0.7}}, "mixes": {"night": {"name": "Night", "material": "liquid", "adds": {"frost": 9}}},
    "modules": {"claude": {"mode": "off", "config": {"alerts": False}}, "voice": {"mode": "on"}, "tiling": {"mode": "on"}, "gamekeeper": {"mode": "off"},
                "update_check": {"config": {"about": "a laptop"}}},
    "pad": {"mode": "auto", "speed": 900}, "tv_focus": {"rgb": True}, "mine": {"kept": 1},
    "screens": {"Q": {"ui": {"size": 1.5}, "colours": {"keep": True}, "keyboard": {"size": 0.8, "x": 0.5}},
                "L": {"ui": {"size": 1.0}, "windows": {"material": "solid"}, "panels": {"tint": ""},
                      "keyboard": {"material": "clear", "keys": {"material": "satin", "outline": 0.5}}}},
}


class Before(unittest.TestCase):
    """What an Atom before 3.0 wrote, in today's names."""

    def base(self, screen, fit):
        return {"Q": 1.0, "L": 1.2}.get(screen)

    def settings(self, cfg, main="Q"):
        return names.settings(cfg, lambda: main, self.base, names.machine()[2])

    def test_the_settings(self):
        got = self.settings(OLD)
        self.maxDiff = None
        self.assertEqual(got, NEW)
        self.assertEqual([w for w, _ in options.problems(got)], ["the settings have 'materials.satin.sheen', which is none", "the settings have 'mine.kept', which is none"])

    def test_the_oldest_kinds(self):
        self.assertEqual(self.settings({}), {"version": 6})
        # one material for all the bars, another for the launcher; a 0 or "" that was "nothing chosen"
        old = {"bar": {"style": "liquid"}, "blur": {"style": "noise"}, "ui": {"top": 1.05, "size": 1.2},
               "surface_modifiers": {"taskbar_docked": {"adaptive": False, "scrim": 0.0, "tint": "", "tintAlpha": 0.0, "frost": 0.0},
                                     "sheets": {"tint": "accent", "tintAlpha": 0.3, "frost": 6}}}
        self.assertEqual(self.settings(old), {
            "version": 6, "taskbar": {"material": "liquid", "docked": {"readable": False}}, "launcher": {"material": "none"},
            "panels": {"material": "liquid", "tint": "accent", "amount": 0.3, "frost": 6}, "ui": {"size": 1.2}, "strip": {"size": 1.26}})

    def test_a_screen_unplugged_keeps_what_it_wore(self):
        """The main screen decides what everybody wears; without it, only what they all did."""
        table = {"materials": {i: {"taskbar": t, "launcher": "matte", "windows": w} for i, t, w in (("A", "satin", "clear"), ("B", "satin", "solid"))}}
        got = self.settings(table, main="C")
        self.assertEqual((got["taskbar"]["material"], "windows" in got), ("satin", False))
        self.assertEqual([options.get("windows.material", s, got) for s in ("A", "B")], ["clear", "solid"])

    def test_todays_stay(self):
        import copy
        cfg = copy.deepcopy(NEW)
        self.assertEqual(self.settings(cfg), NEW)

    def test_a_size_of_its_own_stays_even_where_its_everybodys(self):
        got = self.settings({"ui": {"size": 1.2, "auto": True}, "displays": {"L": {"size": 1.44}}})
        self.assertEqual(got["screens"], {"L": {"ui": {"size": 1.2}}})

    def test_capitals_counted(self):
        self.assertEqual(self.settings({"desk": {"date": "Long", "backing": " ALWAYS"}, "wallhaven_categories": "010"}),
                         {"version": 6, "desk": {"clock": {"date": "long", "back": "shade"}}, "wallhaven": {"categories": "010"}})

    def test_the_desktop_of_format_3(self):
        """The clock was the desktop's only widget, the music a switch of its own."""
        got = lambda desk: self.settings({"version": 3, "desk": desk}).get("desk")
        self.assertEqual(got({"clock": "monument"}), {"clock": {"face": "monument"}})
        self.assertEqual(got({"music": False, "backing": "off", "media": "L"}), {"widgets": ["clock"], "clock": {"back": "none"}, "media": "L"})
        self.assertEqual(got({"music": True, "date": "off", "backing": "auto"}), {"widgets": ["clock", "music"], "clock": {"date": "off", "back": "auto"}})
        look = names.look({"name": "Night", "format": 3, "set": {"desk.clock": "orbit", "desk.music": True, "ui.size": 1.1}, "layout": [{"id": "Q", "set": {"windows.tint": ""}}]})
        self.assertEqual(look, {"name": "Night", "format": 5, "set": {"desk.clock.face": "orbit", "desk.widgets": ["clock", "music"], "ui.size": 1.1},
                                "layout": [{"id": "Q", "set": {"windows.tint": ""}}]})

    def test_docked_migration_format_6(self):
        """Format < 6: empty/auto/default values under taskbar.docked become "auto" ("as the bar"); real choices stay."""
        # Empty tint, auto amount/frost, default readable=True all clear to default ("auto")
        v5_empty = {"version": 5, "taskbar": {"tint": "primary", "docked": {"tint": "", "amount": "auto", "frost": "auto", "readable": True}}}
        self.assertEqual(self.settings(v5_empty), {"version": 6, "taskbar": {"tint": "primary"}})
        # Real choice (readable=False, surface tint, numeric frost/amount) stays
        v5_real = {"version": 5, "taskbar": {"docked": {"tint": "", "amount": "auto", "frost": "auto", "readable": False}}}
        self.assertEqual(self.settings(v5_real), {"version": 6, "taskbar": {"docked": {"readable": False}}})
        # Per-screen empty tint over global non-auto tint becomes explicit "auto" (not inheriting global); screen readable=True over global False stays
        v5_screens = {"version": 5, "taskbar": {"docked": {"tint": "surface", "amount": 0.4, "readable": False}},
                      "screens": {"L": {"taskbar": {"docked": {"tint": "", "amount": "auto", "readable": True}}},
                                  "Q": {"taskbar": {"docked": {"frost": "auto"}}}}}
        self.assertEqual(self.settings(v5_screens), {
            "version": 6, "taskbar": {"docked": {"tint": "surface", "amount": 0.4, "readable": False}},
            "screens": {"L": {"taskbar": {"docked": {"tint": "auto", "amount": "auto", "readable": True}}}}})
        # Format 6 already: explicit "" ("None added") and readable=True ("On") stay untouched
        v6 = {"version": 6, "taskbar": {"tint": "primary", "docked": {"tint": "", "readable": True}}}
        self.assertEqual(self.settings(v6), v6)
        # Format 4 saved look: empty/default docked becomes "auto", real choices stay
        look4 = {"name": "Day", "format": 4,
                 "set": {"taskbar.docked.tint": "", "taskbar.docked.amount": "auto", "taskbar.docked.frost": "auto", "taskbar.docked.readable": True},
                 "layout": [{"id": "Q", "set": {"taskbar.docked.tint": "", "taskbar.docked.readable": False}},
                            {"id": "L", "set": {"taskbar.docked.tint": "surface", "taskbar.docked.readable": True}}]}
        got = names.look(look4)
        self.assertEqual(got["format"], 5)
        self.assertEqual(got["set"], {"taskbar.docked.tint": "auto", "taskbar.docked.amount": "auto", "taskbar.docked.frost": "auto", "taskbar.docked.readable": "auto"})
        self.assertEqual(got["layout"][0]["set"], {"taskbar.docked.tint": "auto", "taskbar.docked.readable": False})
        self.assertEqual(got["layout"][1]["set"], {"taskbar.docked.tint": "surface", "taskbar.docked.readable": "auto"})

    def test_what_a_new_screen_got_in_format_4(self):
        got = lambda bar: {k: v for k, v in self.settings({"version": 4, "taskbar": bar}).items() if k != "version"}
        self.assertEqual(got({"new": False, "follow": False}), {"taskbar": {"follow": False}, "displays": {"new": "none"}})
        self.assertEqual(got({"new": True}), {})

    def test_the_switches_go_by_what_they_switch(self):
        """The Control Center's had names of their own; what's an add-on's now goes by it."""
        for v in (2, 3):
            got = self.settings({"version": v, "control": {"order": ["wifi", "saver", "module:voice", "tv"], "hidden": ["module:room"]}})
            self.assertEqual(got["control"], {"order": ["wifi", "battery_saver", "voice", "tv_focus"], "hidden": ["room"]})
        self.assertNotIn("control", self.settings({"version": 3, "desk": {"media": "L"}}))

    def test_every_places_name(self):
        """What a saved place was called is a place of today's."""
        for new in names.PLACED.values():
            self.assertIn(new, PLACES)

    def test_a_saved_look(self):
        old = {"name": "Night", "format": 2, "theme": "/q.jpg", "lead": "Q", "lights": {"razer": {"brightness": 40}}, "values": {"icon_theme": "zed"},
               "material_params": {"satin": {"sheen": 0.7}},
               "settings": {"launcher": {"style": "atom", "size": 1.1}, "top": {"size": 1.4}, "ui": {"size": 1.0, "auto": True}, "lock": {"face": "still", "depth": False}},
               "layout": [{"id": "Q", "main": True, "x": 0, "image": "/q.jpg", "size": None, "bar": {"style": "drawer"}, "overrides": {"mood": "neon", "intensity": 1.2},
                           "materials": {"taskbar": "aurora", "launcher": "noise", "windows": "solid"}},
                          {"id": "L", "main": False, "x": -1536, "image": "/l.jpg", "size": 1.2, "materials": {"taskbar": "solid"},
                           "places": {"windows": {"tint": "primary", "amount": 0.4}, "keys": {"material": "satin"}}}]}
        got = names.look(old, self.base)
        self.assertEqual((got["name"], got["format"], got["lead"]), ("Night", 5, "Q"))
        self.assertEqual(got["set"], {"launcher.style": "atom", "launcher.size": 1.1, "strip.size": 1.4, "ui.size": 1.0, "ui.fit": True, "lock.face": "still",
                                      "lock.depth": "off", "icons.set": "zed", "lights.razer.brightness": 40, "materials.satin.sheen": 0.7})
        q, lap = got["layout"]
        self.assertEqual((q["bar"], q["image"], "overrides" in q, "materials" in q), ({"style": "drawer"}, "/q.jpg", False, False))
        self.assertEqual({k: v for k, v in q["set"].items() if ".material" in k or k in ("colours.mood", "colours.strength", "colours.primary", "ui.size")},
                         {"taskbar.material": "aurora", "launcher.material": "none", "panels.material": "aurora", "windows.material": "solid", "keyboard.material": "solid",
                          "colours.mood": "neon", "colours.strength": 1.2, "colours.primary": "", "ui.size": 1.0})
        self.assertNotIn("windows.tint", q["set"])                      # (it's from before looks kept what a place adds: not said)
        self.assertEqual((lap["set"]["windows.tint"], lap["set"]["windows.amount"], lap["set"]["panels.tint"], lap["set"]["keyboard.keys.material"], lap["set"]["ui.size"]),
                         ("primary", 0.4, "", "satin", 1.0))
        self.assertIs(names.look(got, self.base), got)
        for e in [got["set"], *(e["set"] for e in got["layout"])]:
            for path, v in e.items():
                if not path.startswith("materials."):
                    self.assertIsNotNone(options.named(path).kind.near(v), path)


if __name__ == "__main__":
    unittest.main()
