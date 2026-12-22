"""The end of a new install (atom/first.py): the steps go on where they stopped, KDE's panel goes only when nobody changed
it, the keys are given only where they're free, and the colours come from the wallpaper that's there. Plasma's scripting
is the stand-in tests/test_bar.py has; tools/nested/test-install.sh does it all for real."""
import json
import os
import shutil
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path[:0] = [str(ROOT), str(ROOT / "tests")]

import test_bar  # noqa: E402
from atom import bar, changes, first, screens, util  # noqa: E402

LAYOUT = """var panel = new Panel
panel.height = 2 * Math.ceil(gridUnit * 2.5 / 2)
if (panel.formFactor === "horizontal") { const geo = screenGeometry(panel.screen); if (geo.width > 9999) panel.alignment = "center" }
panel.addWidget("org.kde.plasma.kickoff")
var tasks = panel.addWidget("org.kde.plasma.icontasks")
tasks.currentConfigGroup = ["General"]
tasks.writeConfig("launchers", ["applications:a.desktop", "applications:b.desktop"])
if (["ja"].indexOf(languageId) != -1) panel.addWidget("org.kde.plasma.kimpanel")
panel.addWidget("org.kde.plasma.digitalclock")
"""
SETS_A_CLOCK = """var panel = new Panel
panel.location = "bottom"; panel.hiding = "normal"; panel.height = 40; panel.floating = false
var clock = panel.addWidget("org.kde.plasma.digitalclock")
clock.currentConfigGroup = "/Configuration/Appearance"
clock.writeConfig("showDate", false)
desktops()[0].wallpaperPlugin = "org.kde.image"
"""


def panel(**more):
    return {"id": 2, "type": "org.kde.panel", "screen": 0, "location": "bottom", "height": 46, "hiding": "none", "floating": True,
            "lengthMode": "fill", "alignment": "left", "offset": 0, "config": {"General": {"AppletOrder": "3;5;4"}},
            "widgets": [{"id": 3, "type": "org.kde.plasma.kickoff", "config": {"General": {"favoritesPortedToKAstats": True}, "": {"popupHeight": 400}}},
                        {"id": 4, "type": "org.kde.plasma.digitalclock", "config": {"Appearance": {"fontWeight": 400}}},
                        {"id": 5, "type": "org.kde.plasma.icontasks", "config": {"General": {"launchers": "applications:mine.desktop"}}}]} | more


@unittest.skipUnless(test_bar.QML6, "needs qml6 (qt6-declarative)")
class AsLaidOut(unittest.TestCase):
    """bar.kde_panels(): whose panel is it?"""

    def look(self, *panels, layouts=(LAYOUT,)):
        js = util.script("panels-as-laid-out", layouts=['loadTemplate("one")', "this isn't a script (", *layouts[1:]],
                         templates={"one": layouts[0]}, internal=bar.INTERNAL, usual=bar.USUAL)
        printed, state = test_bar.run(js, {"screens": test_bar.screens(2), "panels": list(panels)})
        self.assertEqual([p["id"] for p in state["panels"]], [p["id"] for p in panels])      # (looking makes nothing)
        return json.loads(printed[-1])

    def test_as_plasma_made_it(self):
        r, = self.look(panel())
        self.assertEqual((r["asLaidOut"], r["differs"], r["launchers"]), (True, [], "applications:mine.desktop"))

    def test_as_another_package_makes_it(self):
        p = panel(height=40, floating=False, config={}, widgets=[{"id": 9, "type": "org.kde.plasma.digitalclock",
                                                                  "config": {"Appearance": {"showDate": "false"}}}])
        self.assertTrue(self.look(p, layouts=(LAYOUT, SETS_A_CLOCK))[0]["asLaidOut"])
        self.assertFalse(self.look(p)[0]["asLaidOut"])

    def test_somebody_changed_it(self):
        def widgets(f):
            p = panel()
            f(p["widgets"])
            return p
        for name, p in {
            "moved to another edge": panel(location="top"), "thicker": panel(height=60), "hides": panel(hiding="autohide"),
            "not floating": panel(floating=False), "a widget more": widgets(lambda w: w.append({"id": 6, "type": "org.kde.plasma.pager"})),
            "a widget less": widgets(lambda w: w.pop(1)), "another order": panel(config={"General": {"AppletOrder": "3;4;5"}}),
            "a widget's setting": widgets(lambda w: w[1]["config"]["Appearance"].update(showSeconds=2)),
        }.items():
            with self.subTest(name):
                r, = self.look(p)
                self.assertFalse(r["asLaidOut"])
                self.assertTrue(r["differs"])

    def test_only_kdes_and_only_on_screens_that_are_there(self):
        self.assertEqual(self.look(panel(screen=2), panel(id=7, type="com.viviatech.bar"), panel(id=8, screen=-1)), [])


class Home(unittest.TestCase):
    def setUp(self):
        self.home = Path(tempfile.mkdtemp(prefix="atom-first-"))
        self.addCleanup(shutil.rmtree, self.home, ignore_errors=True)
        state = self.home / ".local/state/rice"
        self.patch(util, HOME=self.home, STATE=state)
        self.patch(first, HOME=self.home, STATE=state, STEPS=state / "first-run.json")
        self.patch(screens, HOME=self.home)
        self.patch(bar, CONFIG=self.home / ".config", BACKUPS=state / "backups", REGISTRY=state / "bars.json", SETTLE_WAIT=0)

    def patch(self, target, **values):
        for name, v in values.items():
            p = mock.patch.object(target, name, v)
            p.start()
            self.addCleanup(p.stop)

    def file(self, rel, text=""):
        f = self.home / rel
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_text(text)
        return f


class Steps(Home):
    def run_(self, *steps):
        self.patch(first, NAMES=[(k, k.capitalize(), f) for k, f in steps], _shell_ready=lambda: True)
        self.patch(util, hold_lock=lambda *a: None)
        said = []
        with mock.patch("builtins.print", lambda line, **_kw: said.append(line)):
            return first.run(), said

    def test_goes_on_where_it_stopped(self):
        did = []

        def stops():
            raise first.Stop("No desktop here. Log in first.")
        ok, said = self.run_(("look", lambda: did.append("look")), ("colours", stops), ("taskbar", lambda: did.append("taskbar")))
        self.assertFalse(ok)
        self.assertEqual((did, said), (["look"], ["  Look", "  Colours: this didn't work. No desktop here. Log in first."]))
        ok, said = self.run_(("look", lambda: did.append("look")), ("colours", lambda: None), ("taskbar", lambda: "kept"))
        self.assertTrue(ok)
        self.assertEqual((did, said), (["look"], ["  Look: done already", "  Colours", "  Taskbar: kept"]))

    def test_a_surprise_is_named_too(self):
        ok, said = self.run_(("look", lambda: 1 / 0),)
        self.assertFalse(ok)
        self.assertIn("ZeroDivisionError", said[0])

    def test_no_terminal_no_question(self):
        with mock.patch("builtins.open", side_effect=OSError):
            self.assertFalse(first.ask("Replace it?"))
            self.assertEqual(first.answer("City: "), "")


@unittest.skipUnless(test_bar.QML6, "needs qml6 (qt6-declarative)")
class Taskbar(Home):
    def setUp(self):
        super().setUp()
        self.shell = test_bar.FakeShell({"screens": test_bar.screens(2), "panels": [panel()]})
        self.patch(bar, _shell=self.shell, health=lambda i: {"style": "islands"})
        self.ss = [{"id": f"d{i}", "name": f"DP-{i}", "label": f"Screen {i}", "screen": i, "ui": 1.0} for i in (0, 1)]
        self.patch(screens, screens=lambda cfg=None: self.ss)
        self.file(".config/plasma-org.kde.plasma.desktop-appletsrc",
                  "[Containments][2]\nplugin=org.kde.panel\n\n[Containments][2][Applets][3]\nplugin=org.kde.plasma.kickoff\n\n[Containments][20]\nplugin=x\n")
        self.file(".config/plasmashellrc", "[PlasmaViews][Panel 2][Defaults]\nthickness=46\n")

    def go(self, as_laid_out, yes=False):
        asked = []
        found = [{"id": 2, "screen": 0, "location": "bottom", "asLaidOut": as_laid_out, "differs": ["height"], "launchers": "applications:mine.desktop"}]
        self.patch(bar, kde_panels=lambda: found if any(p["id"] == 2 for p in self.shell.state["panels"]) else [])
        self.patch(first, ask=lambda q: asked.append(q) or yes)
        return first.taskbar(), asked

    def types(self):
        return sorted((p["screen"], p["type"]) for p in self.shell.state["panels"])

    def test_kdes_own_goes_without_a_question(self):
        self.assertEqual(self.go(True), (None, []))
        self.assertEqual(self.types(), [(0, "com.viviatech.bar"), (1, "com.viviatech.bar")])
        pins = next(w for w in self.shell.state["panels"][0]["widgets"] if w["type"] == test_bar.GLIMPSE)
        self.assertEqual(pins["config"]["General"]["launchers"], ["applications:mine.desktop"])
        # what an uninstall puts back, and nobody else's
        self.assertEqual(changes.load()["panels"], {"0": {
            "id": 2, "groups": {"Containments][2": {"plugin": "org.kde.panel"}, "Containments][2][Applets][3": {"plugin": "org.kde.plasma.kickoff"}},
            "view": {"PlasmaViews][Panel 2][Defaults": {"thickness": "46"}}}})
        self.assertEqual(self.go(True), (None, []))         # (again: nothing to do)
        self.assertEqual(len(self.shell.state["panels"]), 2)

    def test_yours_stays_unless_you_say_so(self):
        note, asked = self.go(False)
        self.assertEqual(len(asked), 1)
        self.assertIn("atom bar convert 2 --yes", note)
        self.assertEqual(self.types(), [(0, "org.kde.panel"), (1, "com.viviatech.bar")])
        self.assertEqual(self.go(False, yes=True)[0], None)
        self.assertEqual(self.types(), [(0, "com.viviatech.bar"), (1, "com.viviatech.bar")])

    def test_stopped_between_the_two(self):
        with mock.patch.object(bar, "remove_panel", side_effect=KeyboardInterrupt), self.assertRaises(KeyboardInterrupt):
            self.go(True)
        self.assertEqual(len(self.shell.state["panels"]), 2)            # (both there, on the same screen)
        self.go(True)
        self.assertEqual(self.types(), [(0, "com.viviatech.bar"), (1, "com.viviatech.bar")])


@unittest.skipUnless(test_bar.QML6, "needs qml6 (qt6-declarative)")
class Keys(Home):
    CLIP = ("plasmashell", "show-on-mouse-pos")

    def give(self, held, clip="default", widget_key=""):
        """`held`: {code: (component, action)}. What's given, and what was freed."""
        accel, freed = mock.Mock(), []
        accel.shortcutKeys = lambda a: clip
        accel.defaultShortcutKeys = lambda a: "default"

        def free(action, keys):
            freed.append(tuple(action[:2]))
            held.pop(bar.META + ord("V"))
        accel.setForeignShortcutKeys = free
        self.shell = test_bar.FakeShell({"screens": test_bar.screens(), "panels": [
            {"id": 9, "type": "com.viviatech.bar", "screen": 0, "location": "bottom", "height": 52,
             "widgets": [{"id": 10, "type": "com.viviatech.status", "shortcut": widget_key}, {"id": 11, "type": "com.user.meter"}]}]})
        self.patch(bar, _shell=self.shell, _accel=lambda: accel, _keys=lambda *c: c,
                   holders=lambda a, code: [held[code]] if code in held else [])
        from atom import modules
        self.patch(modules, discover=lambda: [{"id": "m", "plasmoid": "com.user.meter", "shortcut": "Meta+U"}], is_enabled=lambda *_a: True)
        return bar.give_keys({}), freed

    def test_from_the_clipboard_list(self):
        self.assertEqual(self.give({bar.META + ord("V"): self.CLIP}),
                         ([("Meta+V", "com.viviatech.status"), ("Meta+U", "com.user.meter")], [self.CLIP]))
        self.assertEqual([w["shortcut"] for w in self.shell.state["panels"][0]["widgets"]], ["Meta+V", "Meta+U"])
        self.assertEqual(changes.load()["keys"]["~/.config/kglobalshortcutsrc"]["plasmashell"]["show-on-mouse-pos"][0].split(",")[0], "Meta+V")

    def test_never_from_you(self):
        self.assertEqual(self.give({bar.META + ord("V"): ("kwin", "Mine"), bar.META + ord("U"): ("x", "y")}), ([], []))
        self.assertEqual(self.give({bar.META + ord("V"): self.CLIP}, clip="set by hand")[1], [])
        self.assertEqual(self.give({}, widget_key="Meta+C"), ([("Meta+U", "com.user.meter")], []))


class Pictures(Home):
    """The picture behind a wallpaper setting: the colours come from it."""

    def setUp(self):
        super().setUp()
        env = mock.patch.dict(os.environ, XDG_DATA_DIRS=str(self.home / "usr"))
        env.start()
        self.addCleanup(env.stop)
        for size in ("1080x1920.png", "1920x1080.png", "7680x2160.png", "3840x2160.jpg", "1920x1080.avif"):
            self.file(f"usr/wallpapers/Nice/contents/images/{size}")
        self.file("usr/wallpapers/Nice/contents/images_dark/1920x1080.png")
        self.file("usr/wallpapers/Next/contents/images/1x1.png")
        self.file("usr/plasma/look-and-feel/org.distro/contents/defaults", "[Wallpaper]\nImage=Nice\n")
        self.file("usr/plasma/look-and-feel/org.kde.breeze.desktop/contents/defaults", "[Wallpaper]\nImage=Next\n")

    def of(self, value, *size, **kw):
        p = screens.picture(value, *size, **kw)
        return str(Path(p).relative_to(self.home / "usr/wallpapers")) if p else ""

    def test_a_package_gives_the_size_that_fits(self):
        nice = str(self.home / "usr/wallpapers/Nice")
        self.assertEqual(self.of(f"file://{nice}/", 1920, 1080), "Nice/contents/images/1920x1080.png")
        self.assertEqual(self.of(nice, 3840, 2160), "Nice/contents/images/3840x2160.jpg")
        self.assertEqual(self.of(nice, 1080, 1920), "Nice/contents/images/1080x1920.png")
        self.assertEqual(self.of(nice, 1920, 1080, dark=True), "Nice/contents/images_dark/1920x1080.png")
        self.file(".config/kdeglobals", "[Colors:Window]\nBackgroundNormal=20,20,30\n")
        self.assertEqual(self.of(nice, 1920, 1080), "Nice/contents/images_dark/1920x1080.png")

    def test_none_picked_is_the_look_and_feels(self):
        self.assertEqual(self.of(""), "Next/contents/images/1x1.png")
        self.file(".config/kdeglobals", "[KDE]\nLookAndFeelPackage=org.distro\n")
        self.assertEqual(self.of("", 1920, 1080), "Nice/contents/images/1920x1080.png")
        self.file(".config/kdeglobals", "[KDE]\nLookAndFeelPackage=org.gone\n")
        self.assertEqual(self.of(""), "Next/contents/images/1x1.png")

    def test_a_file_and_one_that_is_gone(self):
        f = self.file("usr/wallpapers/mine.jpg")
        self.assertEqual(self.of(f"file://{f}"), "mine.jpg")
        self.assertEqual(screens.picture("/nowhere/x.png"), "")


if __name__ == "__main__":
    unittest.main()
