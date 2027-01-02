"""The way back (atom/undo.py): what rice.py changes of the look, undone and redone, ends in the very files it began with.
rice.py's own commands run, in throwaway folders; the desktop is a stand-in (its screens and taskbars are data, a re-theme
is only noted). The real thing: tools/nested/test-undo.sh."""
import contextlib
import copy
import io
import json
import re
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
import kdefiles  # noqa: E402
import rice  # noqa: E402
from atom import apps, bar, barkeep, kde, lock, materials, modules, options, panel, presets, reconcile, screens, theme, undo, util, walls, widgets  # noqa: E402
from atom.desk import show  # noqa: E402

BLUE, RED, GREEN = "blue.png", "red.png", "green.png"


class Desk(unittest.TestCase):
    """Two screens with a wallpaper and a taskbar each, colours picked by hand on the first."""

    def setUp(self):
        self.t = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.state = self.t / "state"
        self.walls = self.t / "walls"
        for d in (self.state, self.walls, self.t / "config"):
            d.mkdir()
        from PIL import Image
        for n in (BLUE, RED, GREEN):
            Image.new("RGB", (32, 18), n.partition(".")[0]).save(self.walls / n)
        self.ss = [{"id": i, "name": c, "label": c, "screen": n, "main": n == 0, "x": 1600 * n, "y": 0, "w": 1600, "h": 900,
                    "ui": 1.0, "comfort": 1.0, "desktops": [n], "image": str(self.walls / BLUE), "display": {"portrait": False, "name": c}}
                   for n, (i, c) in enumerate((("Q", "DP-1"), ("L", "eDP-1")))]
        win = {"location": "bottom", "alignment": "center", "lengthMode": "fill", "hiding": "none", "opacity": "adaptive",
               "floating": False, "floatingApplets": False, "offset": 0, "minimumLength": 1600, "maximumLength": 1600, "focusShortcut": ""}
        self.bars = [{"id": n + 10, "kind": "atom", "type": bar.CONTAINER, "screen": n, "geometry": [0, 0, 1600, 900], "location": "bottom",
                      "height": 48, "order": "", "style": "islands", "styleOptions": "", "window": dict(win), "widgets": [{"id": 5, "type": w}],
                      "layout": json.dumps({"version": 1, "zones": {"start": [{"id": "a", "items": [5]}], "center": [], "end": []}, "stash": []})}
                     for n, w in enumerate(("com.viviatech.clock", "com.viviatech.sysstats"))]
        self.ran = []

        def ran(name, out=None):
            return lambda *a, **k: self.ran.append(name) or out

        def set_images(targets, img):
            for t in targets:
                next(s for s in self.ss if s["id"] == t["id"])["image"] = str(img)

        def set_config(ids, values):
            for b in self.bars:
                if b["id"] in ids:
                    b.update({"style": values.get("Style", b["style"]), "styleOptions": values.get("StyleOptions", b["styleOptions"]),
                              "layout": values.get("Layout", b["layout"])})
            return ids

        def lay_out(i, t, style=None, config=None):
            b = next(b for b in self.bars if b["id"] == i)
            b["widgets"], new = [], lambda w: b["widgets"].append({"id": len(b["widgets"]), "type": w}) or len(b["widgets"]) - 1
            zones = {z: [{"id": isl["id"], "items": [new(w) for w in isl["widgets"]]} for isl in t["zones"][z]] for z in bar.ZONES}
            b["layout"] = json.dumps({"version": 1, "zones": zones, "stash": [new(w) for w in t["stash"]]})
            return {"id": i}

        def place(i, values):
            b = next(b for b in self.bars if b["id"] == i)
            b["window"].update({k: v for k, v in values.items() if k in b["window"]})
            if "location" in values:
                b["location"] = values["location"]
            b["height"] = values.get("thickness", b["height"])
            self.ran.append("window")

        def make(screen, location, height, t, style, window=None, config=None):
            i = max(b["id"] for b in self.bars) + 1
            self.bars.append({"id": i, "kind": "atom", "type": bar.CONTAINER, "screen": screen, "geometry": [0, 0, 1600, 900], "location": location, "height": height,
                              "order": "", "style": style, "styleOptions": "", "window": dict(win, location=location, **window or {}), "widgets": [], "layout": ""})
            return lay_out(i, t)

        def delete(i):
            n, self.bars[:] = len(self.bars), [b for b in self.bars if b["id"] != int(i)]
            return len(self.bars) < n

        (self.t / "data/plasma").mkdir(parents=True)            # (Atom's own widgets, whatever is installed here)
        (self.t / "data/plasma/plasmoids").symlink_to(ROOT / "plasmoids")
        for obj, name, value in (
                (widgets, "_data_dirs", lambda: [self.t / "data"]), (bar, "create", make), (barkeep, "delete", delete), (barkeep, "settings", lambda ids: {}),
                (util, "SETTINGS", self.t / "config/settings.json"), (util, "STATE", self.state), (util, "_locks", {}),
                (presets, "PRESETS", self.state / "presets.json"), (presets, "OVERRIDES", self.state / "overrides.json"),
                (presets, "LEAD", self.state / "theme-screen"), (presets, "LIGHTS", self.state / "rgb.json"),
                (presets, "CURRENT", self.state / "wallpaper"), (walls, "CURRENT", self.state / "wallpaper"),
                (walls, "WALLDIR", self.walls), (walls, "THUMBS", self.t / "thumbs"),
                (screens, "screens", lambda *a: copy.deepcopy(self.ss)), (screens, "set_images", set_images), (screens, "retop", ran("top")),
                (theme, "retheme", ran("theme", [])), (theme, "refit", ran("size")), (reconcile, "run", ran("size")),
                (screens, "refresh", ran("desk")), (show, "again", lambda *a: False), (show, "publish", ran("desk")), (theme, "focused_output", lambda: "DP-1"), (theme, "apply_rgb", ran("lights")),
                (theme.tokens, "write", ran("")), (kde, "set_lockscreen", ran("")), (walls, "thumb", lambda i: walls.thumb_file(i)),
                (bar, "bars", lambda: copy.deepcopy(self.bars)), (bar, "set_config", set_config), (bar, "apply", lay_out),
                (bar, "window", place), (bar, "REGISTRY", self.state / "bars.json"), (bar, "backup", lambda: self.t), (panel, "ensure_bars", ran("bars")), (lock, "WORKS", self.state / "lock-works.json"), (lock, "start", ran("lock")), (lock, "sync", ran("lock")),
                (materials, "apply", ran("materials")), (undo.subprocess, "Popen", ran("offer")), (undo, "_kept", None)):
            self.enterContext(mock.patch.object(obj, name, value))
        kdefiles.stand_in(self, self.t)
        self.enterContext(mock.patch.object(apps, "dress_terminals", ran("")))
        self.enterContext(mock.patch.object(apps, "follow", ran("")))
        self.enterContext(mock.patch.object(materials, "windows_again", ran("")))
        self.addCleanup(self.unlock)
        walls.set_current(self.walls / BLUE)
        presets.set_lead("Q")
        util.save_json(util.SETTINGS, {"version": 6, "launcher": {"size": 1.1}, "screens": {"L": {"ui": {"size": 1.2}}}, "other": {"kept": 1}})
        presets.save_overrides({"Q": {"mood": "neon", "primary": "#ff0066"}})
        util.save_json(presets.LIGHTS, {"razer": {"brightness": 40}})
        util.save_json(lock.WORKS, {"ok": True})            # (Plasma's greeter has opened Atom's)

    def files(self):
        """All there is of the look: the files word for word (but for an empty section left in the settings), the screens'
        wallpapers, the taskbars."""
        texts = {f.name: util.text(f) for f in (presets.OVERRIDES, presets.LEAD, presets.PRESETS, presets.LIGHTS)}
        texts["strip"] = {o.path: options.get(o.path) for o in options.TABLE if o.store == "strip"}
        texts["settings"] = {k: v for k, v in json.loads(util.text(util.SETTINGS)).items() if v != {}}
        return texts, presets.current_wallpaper(), [s["image"] for s in self.ss], [(bar.look(b), bar.template_of(b)) for b in self.bars]

    def unlock(self):
        while util._locks:
            util._locks.popitem()[1].close()

    def rice(self, *args):
        """`rice.py ARGS`: (what it printed, why it failed or None)"""
        out, undo._kept = io.StringIO(), None
        self.unlock()
        self.ran.clear()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(io.StringIO()):
            try:
                rice.main(list(args))
                code = None
            except SystemExit as e:
                code = e.code or None
        return out.getvalue().strip(), code

    def later(self, seconds=undo.SAME + 1):
        """As if the last change had been a while ago."""
        h = undo.load()
        for s in h["steps"]:
            s["at"] -= seconds
            s["last"] -= seconds
        undo._save(h)

    def pick(self, name, screen="DP-1"):
        said, code = self.rice(str(self.walls / name), "--screen", screen)
        self.assertIsNone(code)


class OneWayBack(Desk):
    CHANGES = (("a wallpaper, which takes the picked colours along", ["{red}", "--screen", "all"], "Undone: the new wallpaper"),
               ("the shortcut's next", ["next"], "Undone: the new wallpaper"),
               ("a mood", ["theme", "set", "--screen", "eDP-1", "--mood", "void"], "Undone: the change to the mood"),
               ("the wallpaper's own colours", ["theme", "reset", "--screen", "DP-1"], "Undone: the wallpaper's own colours"),
               ("a material", ["material", "--screen", "DP-1", "--part", "taskbar", "liquid"], "Undone: the new material"),
               ("a material's option", ["material", "modifier", "taskbar", "tint", "primary"], "Undone: the change to the taskbar's colour"),
               ("a material by its id", ["material", "--id", "--screen", "DP-1", "--part", "taskbar", "liquid"], "Undone: the new material"),
               ("the taskbar", ["bar", "style", "bubbles"], "Undone: the taskbar's new style"),
               ("the taskbar's widgets moved", ["bar", "arrange", "--screen", "DP-1", "--too", "--as", "Clock put away", '{{"zones": {{}}, "stash": [5]}}'], "Undone: Clock put away"),
               ("a widget on the taskbar", ["bar", "add", "com.viviatech.sysstats", "--screen", "DP-1"], "Undone: the taskbar's new widget"),
               ("a second taskbar", ["bar", "new", "--screen", "DP-1"], "Undone: the taskbar you added"),
               ("a taskbar taken away", ["bar", "delete", "11"], "Undone: the taskbar you took away"),
               ("the screen that leads", ["look", "lead", "eDP-1"], "Undone: the screen that leads"),
               ("a taskbar copied", ["bar", "copy", "--screen", "DP-1"], "Undone: the taskbar's copies"),
               ("the launcher's size", ["launcher", "size", "1.5"], "Undone: the change to the launcher's size"),
               ("the launcher", ["launcher", "style", "atom"], "Undone: the change to the launcher"),
               ("a screen's own size", ["ui", "set", "--size", "1.3"], "Undone: the change to the size"),
               ("the app drawer", ["top", "size", "1.4"], "Undone: the change to the app drawer's size"),
               ("the clock", ["desk", "date", "off"], "Undone: the change to Clock: Date"),
               ("the desktop's clock", ["desk", "clock", "monument"], "Undone: the change to Clock: Face"),
               ("the music on the desk", ["desk", "music", "off"], "Undone: music on the desktop"),
               ("a widget", ["desk", "add", "weather", "--screen", "eDP-1"], "Undone: Weather on the desktop"),
               ("a widget moved", ["desk", "move", "clock", "bottom", "left", "--screen", "all"], "Undone: the change to Clock: Place"),
               ("the selector", ["selector", "glide"], "Undone: the change to the selection ring"),
               ("one of Atom's looks, on one screen", ["look", "wear", "clear-water", "--screen", "eDP-1"], "Undone: “Clear water”"),
               ("one of Atom's looks, everywhere", ["look", "wear", "Bare desk"], "Undone: “Bare desk”"),
               ("the app drawer's look", ["top", "strip", "look=line", "names=on"], "Undone: the change to the app drawer's look and 1 more"),
               ("the lock screen", ["lockscreen", "orbit"], "Undone: the change to the lock screen"))

    def test_every_change_comes_back_whole_and_goes_again(self):
        for name, args, says in self.CHANGES:
            with self.subTest(name):
                before = self.files()
                self.assertIsNone(self.rice(*(a.format(red=self.walls / RED) for a in args))[1])
                after = self.files()
                self.assertNotEqual(after, before)
                self.assertEqual(self.rice("undo"), (says, None))
                self.assertEqual(self.files(), before)
                self.assertIsNone(self.rice("redo")[1])
                self.assertEqual(self.files(), after)
                self.assertIsNone(self.rice("undo")[1])
                self.assertEqual(self.files(), before)

    def test_one_change_alone_is_taken_back(self):
        """`atom undo --only`: that one goes, what came later stays; and it's a step like the others."""
        self.rice("launcher", "size", "1.5")
        self.later()
        self.rice("bar", "style", "bubbles")
        self.later()
        self.rice("bar", "arrange", "--screen", "DP-1", "--as", "Clock put away", '{"zones": {}, "stash": [5]}')
        self.later()
        self.rice("top", "strip", "look=line")
        self.later()
        self.pick(RED)
        before = self.files()
        ids = [s["id"] for s in undo.load()["steps"]]
        look = lambda: (options.get("launcher.size"), self.bars[0]["style"], bar.template_of(self.bars[0])["stash"], options.get("strip.look"), Path(self.ss[0]["image"]).name)
        self.assertEqual(look(), (1.5, "bubbles", ["com.viviatech.clock"], "line", RED))
        self.assertEqual(self.rice("undo", "--only", str(ids[1])), ("Taken back: the taskbar's new style", None))
        self.assertEqual(look(), (1.5, "islands", ["com.viviatech.clock"], "line", RED))
        self.assertEqual(self.rice("undo"), ("Undone: taking back the taskbar's new style", None))
        self.assertEqual(self.files(), before)
        for i, name, want in ((2, "Clock put away", (1.5, "bubbles", [], "line", RED)), (3, "the change to the app drawer's look", (1.5, "bubbles", [], "pills", RED)),
                              (4, "the new wallpaper", (1.5, "bubbles", [], "pills", BLUE)), (0, "the change to the launcher's size", (1.1, "bubbles", [], "pills", BLUE))):
            self.assertEqual(self.rice("undo", "--only", str(ids[i])), ("Taken back: " + name, None))
            self.assertEqual(look(), want)
            self.later()
        self.assertEqual(self.rice("undo", "--only", str(ids[0]))[0], "That's as it was already")
        self.assertEqual(self.rice("undo", "--only", "12"), ("", "nothing to undo"))

    def test_the_settings_of_a_widget(self):
        """A widget of KDE's was set on the Customize page (`atom undo --widget`): the bar it's on is told what they were, and are again."""
        told = []
        with mock.patch.object(bar, "post", told.append):
            said = lambda was, now: self.rice("undo", "--widget", "31", json.dumps(was), json.dumps(now), "Weather")
            said({"unit": "C"}, {"unit": "F"})
            said({"unit": "F", "wind": True}, {"unit": "K", "wind": False})       # (right after: the same change goes on)
            self.assertEqual([s["what"] for s in undo.load()["steps"]], ["the change to Weather", "the change to Weather"])
            self.later()
            said({"wind": False}, {"wind": True})
            first = undo.load()["steps"][0]["id"]
            self.assertEqual(self.rice("undo"), ("Undone: the change to Weather", None))
            self.assertEqual(told.pop(), {"bar": "all", "op": "widget", "id": 31, "values": {"wind": False}})
            self.assertEqual(self.rice("redo")[1], None)
            self.assertEqual(told.pop()["values"], {"wind": True})
            self.assertEqual(self.rice("undo", "--only", str(first)), ("Taken back: the change to Weather", None))
            self.assertEqual(told.pop()["values"], {"unit": "C"})

    def test_the_pinned_apps(self):
        """Each one moved or taken off is a step, however soon after the last (qml/Atom/customize/rows/PinsRow.qml)."""
        told = []
        with mock.patch.object(bar, "post", told.append):
            for was, now in ((["a", "b", "c"], ["b", "a", "c"]), (["b", "a", "c"], ["b", "c"])):
                self.rice("undo", "--widget", "31", json.dumps({"launchers": was}), json.dumps({"launchers": now}), "the app icons")
            self.assertEqual([s["did"] for s in undo.load()["steps"]], ["App icons changed"] * 2)
            for want in (["b", "a", "c"], ["a", "b", "c"]):
                self.assertEqual(self.rice("undo"), ("Undone: the change to the app icons", None))
                self.assertEqual(told.pop()["values"], {"launchers": want})

    def test_the_icons(self):
        there = [{"id": i, "name": i, "atoms": False, "missing": False, "samples": []} for i in ("breeze-dark", "char-white")]
        options.put({"icons.set": "breeze-dark"})
        before = self.files()
        with mock.patch.object(theme.icons, "installed", lambda accent="": there), mock.patch.object(theme.icons, "apply") as used:
            self.assertIsNone(self.rice("icons", "char-white")[1])
            self.assertEqual((util.settings()["icons"]["set"], used.call_args.args[1]), ("char-white", "char-white"))
            self.assertEqual(self.rice("undo"), ("Undone: the change to the icons", None))
        self.assertEqual(self.files(), before)

    def test_a_loaded_look_replaces_everything_and_undo_brings_everything_back(self):
        self.pick(GREEN, "all")
        for args in (["material", "liquid"], ["bar", "style", "bubbles"], ["launcher", "size", "1.4"], ["selector", "glide"],
                     ["look", "save", "green"]):
            self.assertIsNone(self.rice(*args)[1])
        self.pick(RED)
        self.rice("theme", "set", "--screen", "DP-1", "--primary", "#123456")
        self.rice("bar", "style", "drawer")
        self.rice("lockscreen", "still")
        self.later()
        before = self.files()
        self.assertIsNone(self.rice("look", "load", "green")[1])
        self.assertEqual([s["image"] for s in self.ss], [str(self.walls / GREEN)] * 2)
        self.assertEqual(undo.load()["steps"][-1]["did"], "“green” is on")
        self.assertEqual(self.rice("undo"), ("Undone: “green”", None))
        self.assertEqual(self.files(), before)

    def test_the_picked_colours_that_went_with_the_wallpaper_are_said_and_come_back(self):
        self.pick(RED)
        self.assertEqual(presets.overrides(), {})
        self.assertIn("The colours you picked went with the old one", undo.load()["steps"][-1]["did"])
        self.assertIn("offer", self.ran)                                # (the notification has the button)
        self.rice("undo")
        self.assertEqual(presets.overrides(), {"Q": {"mood": "neon", "primary": "#ff0066"}})
        self.pick(RED, "eDP-1")                                         # (none picked on that one)
        self.assertEqual(undo.load()["steps"][-1]["did"], "New wallpaper")

    def test_the_keyboards_lighting(self):
        self.rice("theme", "set", "--mood", "void")
        util.save_json(presets.LIGHTS, {"razer": {"brightness": 90}})
        self.rice("undo")
        self.assertEqual(presets.lights(), {"razer": {"brightness": 40}})

    def test_a_module_there_is_something_of_to_see(self):
        before = self.files()
        with mock.patch.object(modules, "_sync_units", lambda *a: []), \
                mock.patch.object(modules, "_sync_hooks", lambda *a: []):
            self.rice("modules", "enable", "depth")
            self.assertTrue(modules.is_enabled("depth"))
            self.assertEqual(self.rice("undo"), ("Undone: the change to Depth effect", None))
            self.assertFalse(modules.is_enabled("depth"))
        self.assertEqual(self.files(), before)

    def test_a_screen_unplugged_since_is_left_alone(self):
        self.pick(RED, "all")
        gone = self.ss.pop()
        self.assertIsNone(self.rice("undo")[1])
        self.assertEqual(([s["image"] for s in self.ss], gone["image"]), ([str(self.walls / BLUE)], str(self.walls / RED)))

    def test_a_wallpaper_deleted_since_leaves_its_screen_as_it_is(self):
        self.pick(RED, "eDP-1")
        self.pick(GREEN, "eDP-1")
        self.later()
        self.pick(BLUE, "eDP-1")
        (self.walls / GREEN).unlink()
        self.assertIsNone(self.rice("undo")[1])
        self.assertEqual(self.ss[1]["image"], str(self.walls / BLUE))

    def test_undo_keeps_a_custom_length_taskbar_whole(self):
        """A custom-length taskbar never collapses to 0 on undo, even from an old step saved without geometry."""
        self.bars[0]["window"].update(lengthMode="custom", minimumLength=300, maximumLength=800, offset=120)
        # changing style and undoing must keep the exact 300..800 pixel lengths (neither 0 nor a rounded 301)
        self.assertIsNone(self.rice("bar", "style", "--bar", "10", "bubbles")[1])
        self.assertIsNone(self.rice("undo")[1])
        w = self.bars[0]["window"]
        self.assertEqual((w["lengthMode"], w["minimumLength"], w["maximumLength"], w["offset"]), ("custom", 300, 800, 120))
        # changing away from custom and undoing from an old step on disk that lacks `geometry`
        self.assertIsNone(self.rice("bar", "set", "--bar", "10", "lengthMode=fill", "minimumLength=1600", "maximumLength=1600", "offset=0")[1])
        h = undo.load()
        for b in h["steps"][-1]["desk"]["bars"]:
            b.pop("geometry", None)
        undo._save(h)
        self.assertIsNone(self.rice("undo")[1])
        w = self.bars[0]["window"]
        self.assertEqual((w["lengthMode"], w["minimumLength"], w["maximumLength"], w["offset"]), ("custom", 300, 800, 120))
        # and an old step with only `share` and no geometry anywhere never writes 0 lengths
        old = barkeep.kept(self.ss)[0]
        old.pop("geometry", None)
        old["window"] = {k: v for k, v in old["window"].items() if k not in ("minimumLength", "maximumLength")}
        now = dict(old, look=dict(old["look"], style="bubbles"))
        self.bars[0]["style"] = "bubbles"
        self.bars[0]["window"].update(minimumLength=300, maximumLength=800)
        barkeep._dress(old, now)
        self.assertEqual((self.bars[0]["window"]["minimumLength"], self.bars[0]["window"]["maximumLength"]), (300, 800))

    def test_undo_of_windowsgobelow_and_focus_shortcut_takes_back_only_that_step(self):
        self.assertIsNone(self.rice("theme", "set", "--screen", "DP-1", "--mood", "void")[1])
        self.later()
        self.assertIsNone(self.rice("bar", "set", "--bar", "10", "hiding=windowsgobelow")[1])
        self.assertEqual(self.bars[0]["window"]["hiding"], "windowsgobelow")
        self.assertIsNone(self.rice("undo")[1])
        self.assertEqual(self.bars[0]["window"]["hiding"], "none")
        self.assertEqual(options.get("colours.mood", "Q"), "void")         # (the step before stayed)
        self.assertIsNone(self.rice("bar", "set", "--bar", "10", "focusShortcut=Meta+Alt+B")[1])
        self.assertEqual(self.bars[0]["window"]["focusShortcut"], "Meta+Alt+B")
        self.assertIsNone(self.rice("undo")[1])
        self.assertEqual(self.bars[0]["window"]["focusShortcut"], "")
        self.assertEqual(options.get("colours.mood", "Q"), "void")
        self.assertIsNone(self.rice("redo")[1])
        self.assertEqual(self.bars[0]["window"]["focusShortcut"], "Meta+Alt+B")

    def test_bar_copy_takes_material_and_settings_in_one_undo_step(self):
        self.bars[0]["style"] = "bubbles"
        options.put({"taskbar.material": "liquid", "taskbar.frost": 8, "taskbar.clock.secs": True}, ["Q"])
        options.put({"taskbar.material": "solid", "taskbar.clock.secs": False}, ["L"])
        before = self.files()
        self.assertIsNone(self.rice("bar", "copy", "--screen", "DP-1")[1])
        self.assertEqual(len(undo.load()["steps"]), 1)
        self.assertEqual((self.bars[1]["style"], options.get("taskbar.material", "L"), options.get("taskbar.frost", "L"),
                          options.get("taskbar.clock.secs", "L")), ("bubbles", "liquid", 8, True))
        self.assertIsNone(self.rice("undo")[1])
        self.assertEqual(self.files(), before)

    def test_look_copy_copies_a_screens_whole_look_in_one_undo_step(self):
        """`atom look copy --screen X [--to Y]` puts X's whole look on the other screens (or Y), undoable in one step."""
        self.ss[0]["image"] = str(self.walls / RED)
        self.bars[0]["style"] = "bubbles"
        options.put({"taskbar.material": "liquid", "panels.material": "aurora", "windows.material": "matte",
                     "ui.size": 1.35, "desk.widgets": ["clock", "weather"]}, ["Q"])
        options.put({"colours.mood": "neon", "colours.primary": "#ff0066"}, ["Q"])
        options.put({"taskbar.material": "solid", "panels.material": "solid", "windows.material": "clear",
                     "ui.size": 1.2, "desk.widgets": ["clock"]}, ["L"])
        before = self.files()
        self.assertIsNone(self.rice("look", "copy", "--screen", "DP-1")[1])
        self.assertEqual(len(undo.load()["steps"]), 1)
        self.assertEqual(Path(self.ss[1]["image"]).name, RED)
        self.assertEqual(self.bars[1]["style"], "bubbles")
        self.assertEqual((options.get("taskbar.material", "L"), options.get("panels.material", "L"),
                          options.get("windows.material", "L"), options.get("ui.size", "L"),
                          options.get("desk.widgets", "L")),
                         ("liquid", "aurora", "matte", 1.2, ["clock", "weather"]))
        self.assertEqual((options.get("colours.mood", "L"), options.get("colours.primary", "L")), ("neon", "#ff0066"))
        self.assertIsNone(self.rice("undo")[1])
        self.assertEqual(self.files(), before)
        # taking another screen's look onto one screen (--to)
        self.assertIsNone(self.rice("look", "copy", "--screen", "eDP-1", "--to", "DP-1")[1])
        self.assertEqual(len(undo.load()["steps"]), 1)
        self.assertEqual((Path(self.ss[0]["image"]).name, self.bars[0]["style"], options.get("taskbar.material", "Q"),
                          options.get("colours.primary", "Q")), (BLUE, "islands", "solid", ""))
        self.assertIsNone(self.rice("undo")[1])
        self.assertEqual(self.files(), before)


class Shell(unittest.TestCase):
    def test_what_reads_the_files_knows_their_format(self):
        """The shell reads undo.json and the desktops' files by the number they say."""
        for qml, var, module in (("qml/Atom/customize/Commands.qml", "undoFile", undo), ("plasmoids/com.viviatech.desk/contents/ui/main.qml", "file", show)):
            self.assertEqual(re.findall(var + r"\.value\.format === (\d+)", (util.ROOT / qml).read_text()), [str(module.FORMAT)], qml)


class Nested(unittest.TestCase):
    def test_a_test_session_keeps_its_own_history(self):
        """A nested session that reads this desktop's settings never writes in its history (it once pushed all of it out)."""
        with tempfile.TemporaryDirectory() as t, mock.patch.dict(os.environ, {"ATOM_NESTED": t}):
            with mock.patch.object(util, "STATE", Path("/home/somebody/.local/state/rice")):
                self.assertEqual(undo._file(), Path(t) / "undo.json")
            own = Path(t) / "home/.local/state/rice"
            with mock.patch.object(util, "STATE", own):
                self.assertEqual(undo._file(), own / "undo.json")
        with mock.patch.dict(os.environ):
            os.environ.pop("ATOM_NESTED", None)
            self.assertEqual(undo._file(), util.STATE / "undo.json")


class Steps(Desk):
    def whats(self):
        return [s["what"] for s in undo.load()["steps"]]

    def test_a_slider_dragged_is_one_step(self):
        before = self.files()
        for v in ("1.15", "1.2", "1.25", "1.3"):
            self.rice("launcher", "size", v)
        self.assertEqual(self.whats(), ["the change to the launcher's size"])
        self.rice("undo")
        self.assertEqual(self.files(), before)

    def test_bar_thickness_slider_is_one_step(self):
        for px in ("52", "56", "60"):
            self.assertIsNone(self.rice("bar", "set", "--bar", "10", f"thickness={px}")[1])
        self.assertEqual(len(self.whats()), 1)
        self.assertIsNone(self.rice("undo")[1])
        self.assertEqual(self.bars[0]["height"], 48)

    def test_two_choices_for_the_same_setting_are_two_steps(self):
        """Discrete choices seconds apart never collapse into one step."""
        self.assertIsNone(self.rice("theme", "set", "--screen", "DP-1", "--mood", "soft")[1])
        self.assertIsNone(self.rice("theme", "set", "--screen", "DP-1", "--mood", "void")[1])
        self.assertEqual(len(self.whats()), 2)
        self.assertIsNone(self.rice("undo")[1])
        self.assertEqual(options.get("colours.mood", "Q"), "soft")
        self.assertIsNone(self.rice("undo")[1])
        self.assertEqual(options.get("colours.mood", "Q"), "neon")
        self.assertIsNone(self.rice("bar", "style", "--bar", "10", "bubbles")[1])
        self.assertIsNone(self.rice("bar", "style", "--bar", "10", "full")[1])
        self.assertEqual(len(self.whats()), 2)
        self.assertIsNone(self.rice("undo")[1])
        self.assertEqual(self.bars[0]["style"], "bubbles")
        self.assertIsNone(self.rice("undo")[1])
        self.assertEqual(self.bars[0]["style"], "islands")

    def test_accent_reset_and_edge_roundtrip_do_not_undo_earlier_steps(self):
        """1-bugs.md #11: Mood Neon -> accent -> Back to wallpaper's -> Undo brings the accent back, not the mood."""
        presets.save_overrides({})
        self.assertIsNone(self.rice("theme", "set", "--screen", "DP-1", "--mood", "neon")[1])
        self.assertIsNone(self.rice("theme", "set", "--screen", "DP-1", "--primary", "#123456")[1])
        self.assertIsNone(self.rice("set", "colours.primary", "none", "--screen", "DP-1")[1])
        self.assertIsNone(self.rice("undo")[1])
        self.assertEqual((options.get("colours.mood", "Q"), options.get("colours.primary", "Q")), ("neon", "#123456"))
        # Edge: Top -> Bottom -> Undo restores Top, never touching the mood/accent before it
        self.assertIsNone(self.rice("bar", "set", "--bar", "10", "location=top")[1])
        self.assertIsNone(self.rice("bar", "set", "--bar", "10", "location=bottom")[1])
        self.assertIsNone(self.rice("undo")[1])
        self.assertEqual(self.bars[0]["window"]["location"], "top")
        self.assertEqual((options.get("colours.mood", "Q"), options.get("colours.primary", "Q")), ("neon", "#123456"))

    def test_slider_returned_to_start_does_not_eat_earlier_step(self):
        self.assertIsNone(self.rice("theme", "set", "--screen", "DP-1", "--mood", "void")[1])
        self.assertIsNone(self.rice("launcher", "size", "1.4")[1])
        self.assertIsNone(self.rice("launcher", "size", "1.1")[1])
        self.assertIsNone(self.rice("undo")[1])
        self.assertEqual((options.get("launcher.size"), options.get("colours.mood", "Q")), (1.4, "void"))
        # also when the slider started at its unwritten default (motion.page = 1.0)
        self.assertIsNone(self.rice("set", "motion.page", "1.5")[1])
        self.assertIsNone(self.rice("set", "motion.page", "1.0")[1])
        self.assertIsNone(self.rice("undo")[1])
        self.assertEqual((options.get("motion.page"), options.get("launcher.size")), (1.5, 1.4))

    def test_unchanged_top_step_never_silently_undoes_earlier_step(self):
        self.assertIsNone(self.rice("theme", "set", "--screen", "DP-1", "--mood", "void")[1])
        self.assertIsNone(self.rice("selector", "glide")[1])
        options.put({"motion.ring": None})                  # (reverted outside undo: top step now matches now)
        self.assertEqual(self.rice("undo"), ("That's as it was already", None))
        self.assertEqual(options.get("colours.mood", "Q"), "void")
        self.assertEqual(self.rice("undo"), ("Undone: the change to the mood", None))
        self.assertEqual(options.get("colours.mood", "Q"), "neon")

    def test_bar_set_and_widget_words_are_plain(self):
        """Steps and undo replies use plain words: no raw ids or Plasma code names."""
        cases = (
            (["bar", "set", "--bar", "10", "location=left"], "Taskbar: left", "Undone: the taskbar's edge"),
            (["bar", "set", "--bar", "10", "lengthMode=fit"], "Taskbar: as needed", "Undone: the taskbar's length"),
            (["bar", "set", "--bar", "10", "hiding=windowsgobelow"], "Taskbar: it goes over", "Undone: how the taskbar hides"),
            (["bar", "set", "--bar", "10", "opacity=opaque"], "Taskbar: always one plate", "Undone: when the taskbar docks"),
            (["bar", "set", "--bar", "10", "focusShortcut=Meta+Alt+B"], "Taskbar shortcut: Meta+Alt+B", "Undone: the taskbar's shortcut"),
        )
        for args, want_did, want_undo in cases:
            with self.subTest(args):
                self.assertIsNone(self.rice(*args)[1])
                step = undo.load()["steps"][-1]
                self.assertEqual(step["did"], want_did)
                self.assertEqual(self.rice("undo"), (want_undo, None))

    def test_whats_put_on_a_list_is_a_step_by_itself(self):
        for args in (("add", "weather"), ("add", "rings"), ("remove", "clock")):
            self.assertIsNone(self.rice("desk", *args, "--screen", "all")[1])
        self.assertEqual(self.whats(), ["Weather on the desktop", "System rings on the desktop", "Clock off the desktop"])
        self.assertEqual(self.rice("undo")[0], "Undone: Clock off the desktop")
        self.assertEqual(options.get("desk.widgets"), ["clock", "music", "weather", "rings"])

    def test_walking_the_wallpapers_is_one_step_a_while_later_another(self):
        for _ in range(3):
            self.rice("next")
        self.assertEqual(len(self.whats()), 1)
        self.later()
        self.rice("random")
        self.assertEqual(len(self.whats()), 2)
        self.rice("theme", "set", "--mood", "void")         # (something else in between is a step of its own)
        self.rice("next")
        self.assertEqual(self.whats()[-2:], ["the change to the mood", "the new wallpaper"])

    def test_only_the_last_few_are_kept(self):
        for n in range(undo.KEEP + 3):
            self.rice("launcher", "size", f"1.{n}")
            self.later()
        self.assertEqual(len(self.whats()), undo.KEEP)

    def test_back_to_an_older_one_is_one_undo(self):
        before = self.files()
        self.pick(RED)
        self.rice("launcher", "size", "1.4")
        self.rice("bar", "style", "bubbles")
        after = self.files()
        first = undo.load()["steps"][0]["id"]
        self.assertEqual(self.rice("undo", str(first)), ("Back to before the new wallpaper", None))
        self.assertEqual((self.files(), self.whats()), (before, []))
        self.assertEqual(self.rice("redo")[1], None)
        self.assertEqual(self.files(), after)
        self.assertEqual(len(self.whats()), 3)

    def test_a_change_after_an_undo_ends_the_redo(self):
        self.rice("launcher", "size", "1.4")
        self.rice("undo")
        self.rice("selector", "glide")
        self.assertEqual(self.rice("redo")[1], "nothing to redo")

    def test_what_changed_nothing_is_no_step(self):
        self.assertEqual(self.rice("undo")[1], "nothing to undo")
        self.assertIsNotNone(self.rice("look", "load", "nosuch")[1])
        self.assertIsNotNone(self.rice("selector", "nosuch")[1])
        self.assertIsNotNone(self.rice("/not/there.png")[1])
        self.assertEqual(self.whats(), [])
        self.rice("selector", "glide")
        self.rice("launcher", "size", "1.1")                # (as it was)
        self.assertEqual(self.rice("undo")[0], "Undone: the change to the selection ring")

    def test_a_question_keeps_nothing(self):
        for args in (["selector"], ["material"], ["material", "list"], ["bar"], ["desk", "date"], ["desk", "clock"], ["lockscreen"], ["looks"]):
            with mock.patch.object(theme, "presets_info", lambda: []):
                self.rice(*args)
        self.assertFalse(undo._file().exists())

    def test_a_desk_that_cant_be_read_is_no_reason_not_to_change_it(self):
        with mock.patch.object(undo, "desk_now", side_effect=RuntimeError("no plasmashell")):
            self.assertIsNone(self.rice("launcher", "size", "1.4")[1])
        self.assertEqual(util.settings()["launcher"]["size"], 1.4)

    def test_a_broken_file_starts_over(self):
        undo._file().write_text("{nope")
        with contextlib.redirect_stderr(io.StringIO()):
            self.rice("launcher", "size", "1.4")
        self.assertEqual(len(self.whats()), 1)


class SavedLooks(Desk):
    def names(self):
        return [p["name"] for p in presets.presets()]

    def test_replaced_and_deleted_looks_come_back_as_they_were(self):
        for n in ("prof", "black"):
            self.rice("look", "save", n)
        before = self.files()
        self.pick(RED, "all")
        self.assertIsNone(self.rice("look", "save", "Prof")[1])
        self.assertEqual(undo.load()["steps"][-1]["did"], "Replaced “Prof”")
        self.assertEqual(self.rice("undo"), ("“Prof” is as it was", None))
        self.rice("look", "delete", "prof")
        self.assertEqual((self.names(), undo.load()["steps"][-1]["did"]), (["black"], "Deleted “prof”"))
        self.assertEqual(self.rice("undo"), ("“prof” is back", None))
        self.assertEqual(self.names(), ["prof", "black"])               # (in its place)
        self.assertEqual(self.files()[0]["presets.json"], before[0]["presets.json"])
        self.assertEqual([s["image"] for s in self.ss], [str(self.walls / RED)] * 2)       # (the desk itself: untouched)

    def test_a_look_of_other_monitors_leaves_a_screens_own_size(self):
        self.rice("look", "save", "mine")
        ps = presets.presets()
        for e in ps[0]["layout"]:
            e["id"] += "-elsewhere"
        ps[0]["set"]["ui.size"] = 1.1
        presets.save_presets(ps)
        self.assertIsNone(self.rice("look", "load", "mine")[1])
        self.assertEqual([options.get("ui.size", s) for s in ("Q", "L")], [1.1, 1.2])

    def test_the_commands_old_name(self):
        self.assertIsNone(self.rice("preset", "save", "mine")[1])
        self.assertEqual((self.names(), undo.load()["steps"][-1]["did"]), (["mine"], "Saved “mine”"))

    def test_a_new_one(self):
        self.rice("look", "save", "mine")
        self.assertEqual(self.rice("undo"), ("“mine” isn't saved any more", None))
        self.assertEqual(self.names(), [])
        self.rice("redo")
        self.assertEqual(self.names(), ["mine"])

    def test_a_look_holds_the_lock_screen_the_icons_and_its_colours(self):
        util.save_json(self.state / "palette-DP-1.json", {"primary": "#ff0066", "fg": "#eeeeee", "_mood": "neon", "outline": "#333333"})
        options.put({"lock.face": "still", "lock.depth": "off", "icons.set": "breeze-dark"})
        self.rice("look", "save", "Late evening, two screens")
        look = presets.presets()[0]
        self.assertEqual(look["name"], "Late evening, two screen")        # (24 characters)
        self.assertEqual([look["set"][p] for p in ("lock.face", "lock.depth", "icons.set")], ["still", "off", "breeze-dark"])
        self.assertEqual([e["colours"] for e in look["layout"]], [{"primary": "#ff0066", "fg": "#eeeeee"}, {}])
        self.assertEqual(presets.current_theme(self.ss), look["name"])
        for change, mine in (({"icons.set": "Papirus"}, "the icons"), ({"lock.face": "plasma"}, "the lock screen")):
            options.put(change)
            self.assertEqual(presets.current_theme(self.ss), "", mine)
        self.assertIsNone(self.rice("look", "load", look["name"])[1])
        cfg = util.settings()
        self.assertEqual((cfg["lock"], cfg["icons"]), ({"face": "still", "depth": "off"}, {"set": "breeze-dark", "follow": True}))

    def test_a_look_with_plasmas_lock_screen_takes_atoms_off(self):
        options.put({"lock.face": "plasma"})
        self.rice("look", "save", "plain")
        options.put({"lock.face": "still"})
        self.rice("look", "load", "plain")
        self.assertIn("lock", self.ran)
        self.rice("look", "load", "plain")
        self.assertNotIn("lock", self.ran)              # (it's off already)

    def test_a_look_from_before_leaves_the_rest_as_it_is(self):
        self.rice("look", "save", "old")
        ps = presets.presets()
        for p in ("lock.face", "lock.depth", "icons.set"):
            del ps[0]["set"][p]
        presets.save_presets(ps)
        options.put({"lock.face": "orbit", "icons.set": "Papirus"})
        self.assertIsNone(self.rice("look", "load", "old")[1])
        self.assertEqual((options.get("lock.face"), options.get("icons.set")), ("orbit", "Papirus"))

    def test_each_one_deleted_is_a_step_and_an_older_desk_brings_them_back_too(self):
        for n in ("a", "b"):
            self.rice("look", "save", n)
        self.later()
        self.pick(RED)
        self.rice("look", "delete", "a")
        self.rice("look", "delete", "b")
        step = undo.load()["steps"][-3]["id"]
        self.assertEqual(self.rice("undo", str(step)), ("Back to before the new wallpaper", None))
        self.assertEqual((self.names(), self.ss[0]["image"]), (["a", "b"], str(self.walls / BLUE)))

    def test_the_steps_never_show_among_the_users_looks(self):
        self.pick(RED)
        self.assertEqual(presets.presets(), [])


class InWords(Desk):
    def test_what_a_terminal_is_told(self):
        """Each answer that is JSON into a pipe is words for a person, made from the very same data (atom/told.py)."""
        self.rice("look", "save", "mine")
        for what, v in (("told.in_words", True), ("displays.probe", []), ("caps.found", {})):
            self.enterContext(mock.patch(f"atom.{what}", lambda v=v: v))
        for args, words in ((("screens",), "DP-1"), (("looks",), "mine"), (("theme", "show"), "DP-1"), (("ui",), "suits each screen"),
                            (("modules",), "Tiling"), (("material",), "sanded glass")):
            with self.subTest(args):
                said, why = self.rice(*args)
                self.assertIsNone(why, args)
                self.assertIn(words.lower(), said.lower(), args)
                self.assertFalse(said.startswith(("[", "{")), args)


class KeptColours(Desk):
    def test_a_new_wallpaper_takes_the_colours_unless_theyre_kept(self):
        mine = {"mood": "neon", "primary": "#ff0066"}
        self.assertIsNone(self.rice("theme", "keep", "on", "--screen", "DP-1")[1])
        self.pick(RED, "all")
        self.assertEqual(presets.overrides(), {"Q": mine})
        with mock.patch.object(walls.random, "choice", lambda ws: self.walls / GREEN):          # (never the first one again: that's no step back)
            self.rice("random", "--screen", "all")
        self.assertEqual(presets.overrides(), {"Q": mine})
        info = {s["id"]: s["keepColours"] for s in theme.screens_info(copy.deepcopy(self.ss))}
        self.assertEqual(info, {"Q": True, "L": False})
        self.rice("undo")                                               # (the lock stays: it's no part of the desk)
        self.assertTrue(options.get("colours.keep", "Q"))
        self.rice("theme", "keep", "off", "--screen", "DP-1")
        self.assertEqual(json.loads(util.text(util.SETTINGS))["screens"], {"L": {"ui": {"size": 1.2}}})
        self.pick(GREEN, "all")
        self.assertEqual(presets.overrides(), {})


class Asking(unittest.TestCase):
    """util.ask against a stand-in notify-send."""

    def ask(self, script, wait=5):
        with tempfile.TemporaryDirectory() as t:
            for name, text in {"notify-send": script, "busctl": f'echo "$@" > {t}/closed'}.items():
                f = Path(t) / name
                f.write_text("#!/bin/sh\n" + text)
                f.chmod(0o755)
            with mock.patch.dict(os.environ, {"PATH": f"{t}:/usr/bin"}):
                said = util.ask("Theme", "Theme updated", "x", {"undo": "Undo"}, icon="i", tag="wallpaper", wait=wait)
            return said, util.text(Path(t) / "closed")

    def test_the_answer(self):
        self.assertEqual(self.ask("echo 12; echo undo"), ("undo", ""))
        self.assertEqual(self.ask("echo 12"), ("", ""))

    def test_nobody_answers_and_the_notification_goes(self):
        said, closed = self.ask("echo 12; exec sleep 5", wait=0.5)
        self.assertEqual(said, "")
        self.assertIn("CloseNotification u 12", closed)


if __name__ == "__main__":
    unittest.main()
