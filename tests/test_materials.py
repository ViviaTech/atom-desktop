"""Surface materials per screen (atom/materials.py): what a screen wears (its own, the main screen's, the old
settings), a pick changing only what it names, the palettes' `_materials` and the windows' file for KWin, and the
built-in materials (plugins in qml/Atom/materials/, atom/material_kit.py) building for every backend."""
import json
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from atom import apps, kde, materials, util

ROOT = Path(__file__).resolve().parent.parent
SS = [{"id": "AUS-1", "name": "DP-3", "main": True, "screen": 0},
      {"id": "XMD-2", "name": "HDMI-A-1", "main": False, "screen": 1}]


class Choose(unittest.TestCase):
    def setUp(self):
        self.home = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.home)
        for k, v in (("SETTINGS", self.home / "settings.json"), ("DEFAULTS", self.home / "defaults.json")):
            p = mock.patch.object(util, k, v)
            p.start()
            self.addCleanup(p.stop)

    def write(self, cfg):
        util.SETTINGS.write_text(json.dumps(cfg))

    def test_old_settings_until_a_pick(self):
        self.write({"bar": {"style": "liquid"}, "backdrop": {"style": "noise"}})
        self.assertEqual(materials.of("XMD-2", util.settings(), "AUS-1"),
                         {"taskbar": "liquid", "launcher": "none", "sheets": "liquid", "windows": "clear", "keyboard": "clear"})
        self.write({})
        self.assertEqual(materials.of("XMD-2", util.settings(), "AUS-1"), materials.DEFAULTS)

    def test_a_new_screen_mirrors_the_main_one(self):
        self.write({"materials": {"AUS-1": {"taskbar": "satin", "launcher": "aurora", "windows": "solid"}}})
        self.assertEqual(materials.of("NEW-9", util.settings(), "AUS-1"),
                         {"taskbar": "satin", "launcher": "aurora", "sheets": "satin", "windows": "solid", "keyboard": "solid"})

    def test_a_mix_kept_and_worn_elsewhere(self):
        """A material and its options under a name: worn, it writes plain values; saved over or deleted, nothing changes."""
        self.write({"materials": {"AUS-1": {"taskbar": "liquid", "windows": "clear"}, "XMD-2": {"windows": "solid"}},
                    "material_places": {"sheets": {"readable": False}, "windows": {"tint": "primary"},
                                        "AUS-1": {"taskbar_docked": {"tint": "#102030", "amount": 0.4, "frost": 9}}}})
        m = materials.save_mix("  Night   glass ", "taskbar_docked", "AUS-1", SS)
        self.assertEqual(m, {"id": "night-glass", "name": "Night glass", "material": "liquid",
                             "adds": {"tint": "#102030", "amount": 0.4, "frost": 9.0}})
        self.assertEqual(materials.mixes(), [m])

        materials.wear_mix("night-glass", "windows", "XMD-2", SS)               # one screen
        cfg = util.settings()
        self.assertEqual(materials.of("XMD-2", cfg, "AUS-1")["windows"], "liquid")
        self.assertEqual(materials.of("AUS-1", cfg, "AUS-1")["windows"], "clear")
        self.assertEqual(materials.chosen("XMD-2")["windows"], m["adds"])
        self.assertEqual(materials.chosen("AUS-1")["windows"], {"tint": "primary"})

        materials.wear_mix("night-glass", "sheets", None, SS)                   # every one
        for s in SS:
            self.assertEqual(materials.of(s["id"], util.settings(), "AUS-1")["sheets"], "liquid")
            self.assertEqual(materials.chosen(s["id"])["sheets"], m["adds"])    # (only the mix's: text isn't left as it is)

        materials.set_modifier("taskbar_docked", "frost", "3", "AUS-1")
        again = materials.save_mix("NIGHT GLASS", "taskbar_docked", "AUS-1", SS)
        self.assertEqual([x["id"] for x in materials.mixes()], ["night-glass"])
        self.assertEqual(again["adds"]["frost"], 3.0)
        self.assertEqual(materials.chosen("XMD-2")["windows"]["frost"], 9.0)
        self.assertEqual(materials.save_mix("Night-glass", "windows", "XMD-2", SS)["id"], "night-glass-2")
        self.assertTrue(materials.remove_mix("night-glass"))
        self.assertFalse(materials.remove_mix("night-glass"))
        self.assertEqual(materials.of("XMD-2", util.settings(), "AUS-1")["windows"], "liquid")

    def test_a_mix_that_cant_be(self):
        self.write({"material_mixes": {"gone": {"name": "Gone", "material": "no-such"}, "odd": 3,
                                       "ok": {"material": "satin", "adds": {"tint": "red", "outline": 1, "readable": False}}}})
        self.assertEqual(materials.mixes(), [{"id": "ok", "name": "ok", "material": "satin", "adds": {"readable": False}}])
        for name, area in (("", "windows"), ("x", "keys"), ("x", "nowhere")):
            with self.assertRaises(ValueError):
                materials.save_mix(name, area, "AUS-1", SS)
        with self.assertRaises(ValueError):
            materials.wear_mix("gone", "windows", None, SS)

    def test_the_panels_and_the_keyboard_have_their_own(self):
        """An entry from before they did: they go on wearing its taskbar's and its windows' until one is picked."""
        self.write({"materials": {"AUS-1": {"taskbar": "satin", "launcher": "matte", "windows": "liquid"}}})
        materials.choose("solid", ["keyboard"], ["AUS-1"], SS[:1])
        materials.choose("aurora", ["taskbar"], ["AUS-1"], SS[:1])
        self.assertEqual(materials.of("AUS-1", util.settings(), "AUS-1"),
                         {"taskbar": "aurora", "launcher": "matte", "sheets": "satin", "windows": "liquid", "keyboard": "solid"})

    def test_a_pick_changes_only_what_it_names(self):
        self.write({"bar": {"style": "matte"}})
        materials.choose("solid", ["windows"], ["XMD-2"], SS)
        table = util.load_json(util.SETTINGS)["materials"]
        before = {"taskbar": "matte", "launcher": "matte", "sheets": "matte", "windows": "clear", "keyboard": "clear"}
        self.assertEqual(table["XMD-2"], dict(before, windows="solid"))
        self.assertEqual(table["AUS-1"], before)
        # the main screen changes later: the TV keeps what it wears (no hidden link)
        materials.choose("liquid", ["taskbar", "launcher"], ["AUS-1"], SS)
        cfg = util.settings()
        self.assertEqual(materials.of("XMD-2", cfg, "AUS-1")["taskbar"], "matte")
        self.assertEqual(materials.of("AUS-1", cfg, "AUS-1"),
                         dict(before, taskbar="liquid", launcher="liquid"))

    def test_everything_everywhere(self):
        materials.choose("aurora", list(materials.PARTS), [s["id"] for s in SS], SS)
        for s in SS:
            self.assertEqual(set(materials.of(s["id"], util.settings(), "AUS-1").values()), {"aurora"})

    def test_bad_names(self):
        self.assertIsNone(materials.valid("glass"))
        with self.assertRaises(ValueError):
            materials.choose("glass", ["taskbar"], ["AUS-1"], SS)

    def test_window_contract(self):
        self.write({"materials": {"AUS-1": {"windows": "matte"}, "XMD-2": {"windows": "liquid"}}})
        pals = {"DP-3": {"_glassFull": "/f.jpg", "_wallFit": "/w.jpg", "primary": "#112233", "_scheme": "light"},
                "HDMI-A-1": {"surface_lowest": "#0b0c12", "on_surface": "#e6e6f0", "on_surface_variant": "#b0b0c0"}}
        c = materials.window_contract(SS, pals, util.settings())
        self.assertEqual(c["radius"], 14)
        dp = c["outputs"]["DP-3"]
        self.assertEqual((dp["material"], dp["mode"], dp["picture"], dp["light"], dp["primary"]),
                         ("matte", 3, "", True, "#112233"))
        self.assertEqual((dp["veil"], dp["grain"], dp["opaque"], dp["transparent"]), (0.0, 0.05, False, False))
        self.assertNotIn("liquid", dp)
        tv = c["outputs"]["HDMI-A-1"]
        self.assertEqual((tv["material"], tv["mode"], tv["picture"]), ("liquid", -1, ""))   # no underlay...
        self.assertEqual(tv["liquid"], materials.WINDOW_LIQUID)                              # ...the card, as it comes
        self.assertTrue(tv["surface_high"].startswith("#"))                                   # (fallback colours)

    def test_window_contract_clear_is_transparent(self):
        self.write({"materials": {"AUS-1": {"windows": "none"}}})
        c = materials.window_contract(SS[:1], {}, util.settings())
        dp = c["outputs"]["DP-3"]
        self.assertEqual(dp["mode"], -1)
        self.assertTrue(dp["transparent"])
        self.assertFalse(dp["opaque"])
        self.assertNotIn("liquid", dp)

    def test_window_contract_fades_as_plasmas_wallpaper(self):
        """The contract says how a screen's material fades (Plasma's image wallpaper fade, read from Plasma) and
        whether each one covers what's behind it (what fades under an opaque one stays until it's covered)."""
        from atom import kde
        self.write({"materials": {"AUS-1": {"windows": "solid"}, "XMD-2": {"windows": "clear"}}})
        with mock.patch.object(kde, "wallpaper_fade", return_value={"ms": 700, "curve": "InOutCubic"}):
            c = materials.window_contract(SS, {}, util.settings())
        self.assertEqual(c["fade"], {"ms": 700, "curve": "InOutCubic"})
        self.assertTrue(c["outputs"]["DP-3"]["opaque"])
        self.assertFalse(c["outputs"]["HDMI-A-1"]["opaque"])         # (Blur: live, and nothing drawn anyway)
        src = (ROOT / "pkg/atom-glass/src/material.cpp").read_text()
        self.assertIn('QStringLiteral("opaque")', src)
        self.assertIn('QStringLiteral("fade")', src)

    def test_window_contract_blur_draws_nothing(self):
        self.write({"materials": {"AUS-1": {"windows": "clear"}}})
        c = materials.window_contract(SS[:1], {}, util.settings())
        dp = c["outputs"]["DP-3"]
        self.assertEqual(dp["mode"], -1)
        self.assertNotIn("liquid", dp)

    def test_window_liquid_is_what_the_effect_reads(self):
        """App windows carry text: they wear the reference's card, with the place's own colour, amount and frost."""
        self.assertEqual(materials.WINDOW_LIQUID, {"glass": "card"})
        src = (ROOT / "pkg/atom-glass/src/material.cpp").read_text()
        for key in ("glass", "card", "color", "amount", "frost", "tint", "tintAlpha"):
            self.assertRegex(src, rf'(QStringLiteral\(|u)"{key}"', key)
        self.write({"materials": {"AUS-1": {"windows": "liquid"}},
                    "material_places": {"windows": {"tint": "#102030", "amount": 0.4}, "AUS-1": {"windows": {"frost": 12}}}})
        c = materials.window_contract(SS[:1], {"DP-3": {}}, util.settings())["outputs"]["DP-3"]["liquid"]
        self.assertEqual({k: c[k] for k in ("glass", "color", "amount", "frost")},
                         {"glass": "card", "color": "#102030", "amount": 0.4, "frost": 12.0})
        self.assertGreater(c["tintAlpha"], 0.3)        # so little of it needs help for text over a white window

    def test_what_a_place_adds(self):
        area = "windows"
        with mock.patch.object(materials, "refresh_windows"):
            self.assertEqual(materials.modifiers(area), materials.MODIFIERS)
            self.assertFalse(materials.is_modified(area))
            materials.set_modifier(area, "tint", "primary")                 # on every screen
            materials.set_modifier(area, "amount", "0.4", "XMD-2")          # on one
            self.assertEqual(materials.modifiers(area)["amount"], None)
            self.assertEqual(materials.modifiers(area, None, "XMD-2"), dict(materials.MODIFIERS, tint="primary", amount=0.4))
            self.assertEqual(materials.modifiers(area, None, "AUS-1"), dict(materials.MODIFIERS, tint="primary"))
            materials.set_modifier(area, "amount", "0.1")                   # on every screen: the one's own goes
            self.assertEqual(materials.modifiers(area, None, "XMD-2")["amount"], 0.1)
            materials.reset_modifiers(area, "XMD-2")                        # as it comes on one, the rest keep theirs
            self.assertEqual(materials.modifiers(area, None, "XMD-2"), materials.MODIFIERS)
            self.assertEqual(materials.modifiers(area, None, "AUS-1")["amount"], 0.1)
            materials.reset_modifiers(area)
            self.assertEqual(util.load_json(util.SETTINGS).get("material_places"), {})
            for bad in (("nowhere", "tint", "primary"), (area, "colour", "x"), (area, "amount", "lots"), (area, "amount", "2x"),
                        (area, "tint", "mauve"), ("keys", "material", "liquid")):
                with self.assertRaises(ValueError, msg=bad):
                    materials.set_modifier(*bad)
            self.assertEqual(materials.set_modifier("keys", "material", "satin")["material"], "satin")

    def test_choices_from_before_mean_what_they_did(self):
        """`surface_modifiers` wrote every key out, a 0 for "nothing chosen": in the new table a 0 is a choice."""
        old = {"taskbar_docked": {"adaptive": False, "scrim": 0.0, "tint": "", "tintAlpha": 0.0, "frost": 0.0},
               "sheets": {"tint": "accent", "tintAlpha": 0.3, "frost": 6}, "taskbar": {"tint": "", "tintAlpha": 0.0}}
        self.write({"surface_modifiers": old})
        want = {"taskbar_docked": {"readable": False}, "sheets": {"tint": "accent", "amount": 0.3, "frost": 6.0}}
        self.assertEqual(materials.chosen("AUS-1"), want)
        materials.set_modifier("keys", "outline", "0.5")
        cfg = util.load_json(util.SETTINGS)
        self.assertNotIn("surface_modifiers", cfg)
        self.assertEqual(materials.chosen("AUS-1"), dict(want, keys={"outline": 0.5}))

    def test_text_reads_over_a_window_behind(self):
        """The least shade that makes text reach 4.5:1 over the worst that can lie behind: none over what's dark already,
        more over white; and what KWin is told to draw under windows is that much."""
        from atom import palette
        for p, worst, calm in (({"surface_lowest": "#0b0c12", "on_surface": "#e6e6f0", "on_surface_variant": "#b0b0c0"}, "#ffffff", "#101018"),
                               ({"surface_lowest": "#fbfbff", "on_surface": "#1a1b22", "on_surface_variant": "#44464f"}, "#000000", "#f0f0f4")):
            self.assertEqual(materials.readable(p, calm), 0.0)
            a = materials.readable(p, worst)
            self.assertTrue(0.3 < a < 0.94, a)
            bg = materials.cover(worst, p["surface_lowest"], a)
            self.assertGreaterEqual(palette.contrast(p["on_surface"], bg), 4.49)
            self.assertGreaterEqual(palette.contrast(p["on_surface_variant"], bg), 2.99)
            self.assertLess(materials.readable(p, worst, 0.3), a)
        dark = {"surface_lowest": "#0b0c12", "on_surface": "#e6e6f0", "on_surface_variant": "#b0b0c0"}
        for mat, helped in (("none", True), ("solid", False), ("matte", False), ("clear", False)):
            self.write({"materials": {"AUS-1": {"windows": mat}}})
            o = materials.window_contract(SS[:1], {"DP-3": dark}, util.settings())["outputs"]["DP-3"]
            self.assertEqual("tintAlpha" in o, helped, mat)
        self.write({"materials": {"AUS-1": {"windows": "none"}}, "material_places": {"windows": {"readable": False}}})
        self.assertNotIn("tintAlpha", materials.window_contract(SS[:1], {"DP-3": dark}, util.settings())["outputs"]["DP-3"])


class ShellSide(unittest.TestCase):
    @unittest.skipUnless(shutil.which("qml6"), "needs qml6 (qt6-declarative)")
    def test_prefs_and_python_agree(self):
        """qml/Atom/Prefs.qml works out for the shell what atom/materials.py does for KWin and the CLI: what a place adds,
        the glass it wears, how much shade makes text readable."""
        import os

        from atom import palette
        pals = {"dark": {"surface_lowest": "#0b0c12", "surface_high": "#262838", "on_surface": "#e6e6f0", "on_surface_variant": "#b0b0c0",
                         "primary": "#7aa2f7", "tertiary": "#e79182"},
                "light": {"surface_lowest": "#fbfbff", "surface_high": "#e4e6ee", "on_surface": "#1a1b22", "on_surface_variant": "#44464f",
                          "primary": "#2f5bd0", "tertiary": "#a23c2c"}}
        cfg = {"material_places": {"sheets": {"tint": "accent"}, "windows": {"readable": False, "frost": 40},
                                   "keys": {"material": "satin", "outline": 0.5, "amount": "x"},
                                   "AUS-1": {"sheets": {"amount": 0.35}, "keyboard": {"tint": "#ff8800", "amount": 0.6},
                                             "keys": {"material": "liquid"}}}}
        old = {"surface_modifiers": {"taskbar_docked": {"adaptive": False, "tint": "", "tintAlpha": 0.0, "frost": 0.0, "scrim": 0.0},
                                     "sheets": {"tint": "primary", "tintAlpha": 0.2}}}
        scene = """
import QtQuick
import "."
import Rice
Item {
    readonly property var given: %s
    RicePalette { id: ink; property var on: dark; fg: on.fg }
    component Pal: QtObject {
        property var c; property bool light: false; property string display: ""
        readonly property var values: ({ _display: { id: display } })
        readonly property color surfaceLowest: c.surface_lowest
        readonly property color surfaceHigh: c.surface_high
        readonly property color fg: c.on_surface
        readonly property color fgDim: c.on_surface_variant
        readonly property color primary: c.primary
        readonly property color tertiary: c.tertiary
    }
    Pal { id: dark; c: given.dark; display: "AUS-1" }
    Pal { id: light; c: given.light; light: true; display: "XMD-2" }
    Timer {
        interval: 50; repeat: true; running: true
        property int n: 0
        onTriggered: {
            if (!Object.keys(Prefs.value).length && n++ < 100) return
            running = false
            const out = {}
            for (const p of [dark, light]) {
                const o = out[p.light ? "light" : "dark"] = { adds: {}, readable: [], tints: {}, card: Prefs.glass("launcher", p) }
                for (const a of ["taskbar", "taskbar_docked", "launcher", "sheets", "windows", "keyboard", "keys"]) o.adds[a] = Prefs.adds(a, p)
                for (const b of ["#ffffff", "#000000", "#808080"]) o.readable.push(Prefs.readable(p, b))
                o.ground = {}
                for (const m of ["solid", "satin", "clear", "none", "liquid"]) {
                    ink.on = p; ink.ground = Prefs.ground("sheets", m, p)
                    o.ground[m] = ink.ground ? [ink.ground, ink.inkOn(p.fgDim, 4.5), ink.inkOn(p.fgDim, 3)].map(c => String(Qt.color(c))) : null
                }
                for (const t of ["surface", "accent", "primary", "tertiary", "#123456"]) o.tints[t] = String(Qt.color(Prefs.tintColor(t, p)))
            }
            out.every = Prefs.adds("sheets", null)
            console.warn("PREFS " + JSON.stringify(out))
            Qt.quit()
        }
    }
}
""" % json.dumps(pals)
        for settings in (cfg, old):
            with tempfile.TemporaryDirectory() as t:
                t = Path(t)
                (t / "home/.config/atom-plasma").mkdir(parents=True)
                (t / "home/.config/atom-plasma/settings.json").write_text(json.dumps(settings))
                (t / "materials").mkdir()
                shutil.copy(ROOT / "qml/Atom/materials/builtin.js", t / "materials/builtin.js")
                shutil.copy(ROOT / "qml/Atom/Prefs.qml", t / "Prefs.qml")
                (t / "qmldir").write_text("singleton Prefs 1.0 Prefs.qml\n")
                (t / "scene.qml").write_text(scene)
                env = dict(os.environ, HOME=str(t / "home"), QT_QPA_PLATFORM="offscreen", QT_FORCE_STDERR_LOGGING="1",
                           QML_XHR_ALLOW_FILE_READ="1")
                run = subprocess.run(["qml6", "-I", str(ROOT / "qml"), str(t / "scene.qml")], env=env, capture_output=True,
                                     text=True, timeout=60)
            line = next((ln for ln in run.stderr.splitlines() if "PREFS " in ln), None)
            self.assertIsNotNone(line, run.stderr)
            got = json.loads(line.split("PREFS ", 1)[1])
            self.assertEqual(got["every"], materials.modifiers("sheets", settings))
            for name, display in (("dark", "AUS-1"), ("light", "XMD-2")):
                p, g = pals[name], got[name]
                self.assertEqual(g["adds"], materials.all_modifiers(settings, display), name)
                for b, a in zip(("#ffffff", "#000000", "#808080"), g["readable"]):
                    self.assertAlmostEqual(a, materials.readable(p, b), delta=0.01, msg=(name, b))
                # small text over see-through glass, a window as bright as the text behind it: it still reads
                self.assertIsNone(g["ground"]["solid"])
                for mat in ("clear", "none", "liquid"):
                    self.assertIsNotNone(g["ground"][mat], (name, mat))
                    ground, small, quiet = g["ground"][mat]
                    self.assertGreaterEqual(palette.contrast(small, ground), 4.45, (name, mat, g["ground"][mat]))
                    self.assertGreaterEqual(palette.contrast(quiet, ground), 2.95, (name, mat, g["ground"][mat]))
                for tint, colour in g["tints"].items():
                    self.assertEqual(colour, materials.tint_color(tint, p), (name, tint))
                self.assertEqual((g["card"]["color"], g["card"]["amount"], g["card"]["frost"]), materials.CARD[name == "light"])


class WallpaperFade(unittest.TestCase):
    """atom/kde.py reads how Plasma's image wallpaper fades to a new picture, so the materials fade with it."""

    def test_reads_plasmas_transition(self):
        from atom import kde
        qml = """
            replaceEnter: Transition {
                NumberAnimation {
                    id: replaceEnterOpacityAnimator
                    property: "opacity"
                    from: 0
                    to: 1
                    // The value is to keep compatible with the old feeling (default: 1000)
                    duration: Math.round(Kirigami.Units.veryLongDuration * 2.5)
                }
                enabled: !view.doesSkipAnimation
            }
            replaceExit: Transition { PauseAnimation { duration: 9999 } }"""
        self.assertEqual(kde.parse_wallpaper_fade(qml), {"ms": 1000, "curve": "Linear"})
        self.assertEqual(kde.parse_wallpaper_fade(
            'replaceEnter: Transition { NumberAnimation { property: "opacity"; duration: 700; '
            'easing.type: Easing.InOutCubic } }'), {"ms": 700, "curve": "InOutCubic"})
        self.assertEqual(kde.parse_wallpaper_fade(
            "replaceEnter: Transition { OpacityAnimator { duration: Kirigami.Units.longDuration } }"),
            {"ms": 200, "curve": "Linear"})
        # what it can't read: None (the caller falls back to Plasma 6's fade)
        self.assertIsNone(kde.parse_wallpaper_fade("replaceEnter: Transition { NumberAnimation { "
                                                   "property: 'opacity'; duration: root.mystery } }"))
        self.assertIsNone(kde.parse_wallpaper_fade("Item {}"))

    def test_finds_the_package_or_falls_back(self):
        from atom import kde
        with tempfile.TemporaryDirectory() as d:
            with mock.patch.dict("os.environ", {"XDG_DATA_HOME": d, "XDG_DATA_DIRS": d}):
                self.assertEqual(kde.wallpaper_fade(), kde.WALLPAPER_FADE)
                f = Path(d) / kde.WALLPAPER_QML
                f.parent.mkdir(parents=True)
                f.write_text('replaceEnter: Transition { NumberAnimation { property: "opacity"; duration: 400 } }')
                self.assertEqual(kde.wallpaper_fade(), {"ms": 400, "curve": "Linear"})

    @unittest.skipUnless(Path("/usr/share/" + "plasma/wallpapers/org.kde.image").exists(), "needs Plasma's image wallpaper")
    def test_reads_the_installed_plasma(self):
        from atom import kde
        f = Path("/usr/share") / kde.WALLPAPER_QML
        self.assertIsNotNone(kde.parse_wallpaper_fade(f.read_text()), f"Plasma's fade moved: read {f} again")

    def test_palettes_and_material_carry_it(self):
        self.assertIn("_wallFade=kde.wallpaper_fade()", (ROOT / "atom/screens.py").read_text())
        qml = (ROOT / "qml/Atom/Material.qml").read_text()
        self.assertIn("m.vals._wallFade", qml)
        self.assertIn("Tokens.ms(", qml)                # at the animation speed, as Plasma's (Kirigami's units)
        self.assertIn("Easing[m.fadeSpec.curve]", qml)


class Shader(unittest.TestCase):
    QSB = Path("/usr/lib/qt6/bin/qsb")

    @unittest.skipUnless(QSB.exists(), "needs qsb (qt6-shadertools)")
    def test_builtin_materials_build_and_are_committed(self):
        """Every built-in material builds in Atom's frame, and its committed .qsb (and builtin.js) is what its
        sources make now: else `python3 -m atom.material_kit build`."""
        from atom import material_kit as kit
        self.assertEqual(kit.BUILTIN_JS.read_text(), kit.builtin_js(),
                         "a built-in material or the frame changed: python3 -m atom.material_kit build")
        for mid, mat in kit.builtins().items():
            src = kit.compose(mid, mat["manifest"], mat["glsl"])
            with tempfile.TemporaryDirectory() as d:
                kit.build_qsb(src, Path(d) / "m.qsb")
        self.assertFalse((ROOT / "qml/Atom/material.frag.qsb").exists(), "the one shader is per material now")

    def test_builtins_are_the_materials(self):
        """The built-in plugins are atom/materials.py's field materials, with the Theme page's names and kinds."""
        from atom import material_kit as kit
        fields = [m for m, (name, kind, mode) in materials.MATERIALS.items() if m != "liquid"]
        self.assertEqual(sorted(fields), sorted(kit.ORDER))
        for mid, mat in kit.builtins().items():
            name, kind, mode = materials.MATERIALS[mid]
            self.assertEqual((mat["manifest"]["name"], mat["manifest"]["kind"]), (name, kind), mid)


def stage_materials(d, user=None, params=None):
    """Material.qml, the built-in materials and a stand-in Prefs (tests/qml/StandInPrefs.qml) in folder `d`, with
    the materials of `user` ({id: info}) and their parameters' values (`params`) known too, and Rice's Tokens
    (qml6 -I d)."""
    shutil.copy(ROOT / "qml/Atom/Material.qml", d / "Material.qml")
    shutil.copytree(ROOT / "qml/Atom/materials", d / "materials", ignore=shutil.ignore_patterns("README.md"))
    shutil.copy(ROOT / "tests/qml/materials.qml", d / "materials.qml")
    shutil.copy(ROOT / "tests/qml/fields.qml", d / "fields.qml")
    shutil.copy(ROOT / "tests/qml/StandInPrefs.qml", d / "Prefs.qml")
    (d / "user.js").write_text(".pragma library\nvar MATERIALS = %s;\nvar PARAMS = %s;\n"
                               % (json.dumps(user or {}), json.dumps(params or {})))
    (d / "qmldir").write_text("singleton Prefs 1.0 Prefs.qml\nMaterial 1.0 Material.qml\n")
    # Rice's Tokens (the fade's length at the animation speed), alone: run qml6 with -I d
    (d / "Rice").mkdir()
    shutil.copy(ROOT / "qml/Rice/Tokens.qml", d / "Rice" / "Tokens.qml")
    (d / "Rice" / "qmldir").write_text("module Rice\nsingleton Tokens 1.0 Tokens.qml\n")


class Component(unittest.TestCase):
    def test_material_feeds_every_shader_input(self):
        """A uniform the component has no property for reads 0 in the shader, silently: every input of
        the frame's block, and its pictures, must be a property of Material.qml's ShaderEffect."""
        import re
        from atom import material_kit as kit
        frag = kit.FRAME.read_text()
        block = re.search(r"uniform buf \{(.*?)\};", frag, re.S).group(1)
        names = re.findall(r"^\s*(?:float|vec2|vec3|vec4|mat4)\s+(\w+);", block, re.M)
        for mid, mat in kit.builtins().items():     # (the pictures: only the materials reading them declare them)
            names += re.findall(r"uniform sampler2D (\w+);", kit.compose(mid, mat["manifest"], mat["glsl"]))
        # Also verify picture samplers (used by user wallpaper materials)
        pic_man = kit.manifest({"name": "Pic", "kind": "wallpaper", "inputs": ["frost", "wallpaper"]}, "pic")
        names += re.findall(r"uniform sampler2D (\w+);",
                            kit.compose("pic", pic_man, "vec4 atomMaterial(AtomMaterial m){return vec4(atomFrost(m.uv)+atomWallpaper(m.uv),1.0);}"))
        self.assertIn("frostTex", names)
        self.assertIn("wallTex", names)
        qml = (ROOT / "qml/Atom/Material.qml").read_text()
        props = set(re.findall(r"^\s*(?:readonly\s+)?property\s+\w+\s+(\w+)", qml, re.M))
        self.assertGreater(len(names), 20)
        self.assertEqual([n for n in names if not n.startswith("qt_") and n not in props], [])

    @unittest.skipUnless(shutil.which("qml6"), "needs qml6 (qt6-declarative)")
    def test_every_field_material_draws(self):
        """Offscreen: each material over black and white stripes. The opaque ones hide the stripes;
        live (Blur, Sanded glass) and transparent (Clear) let what lies behind show straight through."""
        import os
        from PIL import Image
        with tempfile.TemporaryDirectory() as d:
            d = Path(d)
            stage_materials(d)
            Image.new("RGB", (150, 50), (200, 40, 40)).save(d / "frost.png")
            Image.new("RGB", (600, 200), (40, 200, 40)).save(d / "wall.png")
            out = d / "out.png"
            env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="rhi", QSG_RHI_BACKEND="opengl",
                       QT_FORCE_STDERR_LOGGING="1")
            run = subprocess.run(["qml6", "-I", str(d), str(d / "materials.qml"), "--", str(d / "frost.png"), str(d / "wall.png"),
                                  str(out)], env=env, capture_output=True, text=True, timeout=60)
            self.assertTrue(out.exists(), run.stderr)
            bad = [ln for ln in run.stderr.splitlines() if "rror" in ln or "not assigned" in ln or "Warning" in ln]
            self.assertEqual(bad, [])
            im = Image.open(out).convert("RGB")
        scale = im.width / 600

        def spread(i):
            """the brightness range across the middle of cell i (stripes showing through: a wide range)"""
            y = round(100 * scale)
            row = [sum(im.getpixel((round((i * 100 + x) * scale), y))) / 3 for x in range(20, 80)]
            return max(row) - min(row), [round(c) for c in im.getpixel((round((i * 100 + 50) * scale), y))]
        names = ["solid", "satin", "aurora", "matte", "none", "clear"]
        got = {n: spread(i) for i, n in enumerate(names)}
        for n in ("solid", "satin", "aurora"):
            self.assertLess(got[n][0], 40, f"{n} lets what's behind show through: {got[n]}")
        for n in ("matte", "none", "clear"):
            self.assertGreater(got[n][0], 80, f"{n} hid what's behind: {got[n]}")


    @unittest.skipUnless(shutil.which("qml6"), "needs qml6 (qt6-declarative)")
    def test_text_reads_on_every_opaque_field(self):
        """Offscreen: a whole screen of each material that hides what's behind it, on the golden palettes. Its worst
        spot leaves text 4.5:1 and muted text 3:1."""
        import os
        from PIL import Image
        from atom import material_kit as kit, palette
        mats = [i for i, m in kit.builtins().items() if m["manifest"]["kind"] == "opaque"]
        self.assertIn("aurora", mats)
        pals = {f"{f.stem[8:]}/{form}": p for f in sorted((ROOT / "tests/golden").glob("palette-*.json"))
                for form, p in json.loads(f.read_text()).items() if form != "analysis"}
        given = [{"light": p["_scheme"] == "light", "base": p["surface_lowest"], "high": p["surface_high"],
                  "a": p["primary"], "b": p["secondary"], "c": p["tertiary"]} for p in pals.values()]
        with tempfile.TemporaryDirectory() as d:
            d = Path(d)
            stage_materials(d)
            out = d / "out.png"
            env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="rhi", QSG_RHI_BACKEND="opengl",
                       QT_FORCE_STDERR_LOGGING="1")
            run = subprocess.run(["qml6", "-I", str(d), str(d / "fields.qml"), "--", str(out), json.dumps(given),
                                  ",".join(mats)], env=env, capture_output=True, text=True, timeout=60)
            self.assertTrue(out.exists(), run.stderr)
            im = Image.open(out).convert("RGB")
        w, h = im.width / len(pals), im.height / len(mats)
        for col, (name, p) in enumerate(pals.items()):
            for row, mat in enumerate(mats):
                cell = im.crop((round(col * w) + 2, round(row * h) + 2, round((col + 1) * w) - 2, round((row + 1) * h) - 2))
                spots = {"#%02x%02x%02x" % c for _, c in cell.getcolors(cell.width * cell.height)}
                self.assertGreater(len(spots), 3 if mat != "solid" else 0, f"{mat} on {name} is flat")
                for text, least in (("on_surface", 4.5), ("on_surface_variant", 3.0)):
                    worst = min(palette.contrast(p[text], s) for s in spots)
                    self.assertGreaterEqual(worst, least, f"{mat}, {name}: {text} is {worst:.2f}:1 at its worst")

    @unittest.skipUnless(shutil.which("qml6") and Path("/usr/lib/qt6/bin/qsb").exists(), "needs qml6 and qsb")
    def test_a_new_wallpaper_fades_in(self):
        """Offscreen: a wallpaper material on picture a, then b (it fades in), and halfway a blue one comes:
        the fade starts again from what's on screen (no jump), and once it's all there only one layer is left."""
        import os
        import re
        from PIL import Image
        from atom import material_kit as kit
        with tempfile.TemporaryDirectory() as d:
            d = Path(d)
            man = kit.manifest({"name": "Wall", "kind": "wallpaper", "inputs": ["wallpaper"]}, "walltest")
            glsl = "vec4 atomMaterial(AtomMaterial m) { return vec4(atomWallpaper(m.uv), 1.0); }\n"
            qsb = d / "walltest.frag.qsb"
            kit.build_qsb(kit.compose("walltest", man, glsl), qsb)
            user = {"walltest": kit.info("walltest", man, False, "file://" + str(qsb), "", "test")}
            stage_materials(d, user=user)
            shutil.copy(ROOT / "tests/qml/material_fade.qml", d / "material_fade.qml")
            for name, c in (("a", (30, 200, 40)), ("b", (210, 30, 40)), ("c", (30, 40, 220))):
                Image.new("RGB", (240, 120), c).save(d / f"{name}.png")
            out = d / "out"
            out.mkdir()
            env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="rhi", QSG_RHI_BACKEND="opengl",
                       QT_FORCE_STDERR_LOGGING="1")
            run = subprocess.run(["qml6", "-I", str(d), str(d / "material_fade.qml"), "--",
                                  *(str(d / f"{n}.png") for n in "abc"), str(out), "walltest"],
                                 env=env, capture_output=True, text=True, timeout=60)
            bad = [ln for ln in run.stderr.splitlines()
                   if any(w in ln for w in ("rror", "Warning", "timed out", "matching property"))]
            self.assertEqual(bad, [], run.stderr)
            shots = []
            for f in sorted(out.iterdir()):
                m = re.match(r"\d+-(\w+)-t([\d.x]+)-n(\d)\.png", f.name)
                im = Image.open(f).convert("RGB")
                px = im.getpixel((im.width // 2, im.height // 2))
                shots.append((m[1], m[2], int(m[3]), px))
        tags = [s[0] for s in shots]
        self.assertEqual((tags[0], tags[-1]), ("a", "end"), tags)
        self.assertIn("pre", tags)
        for tag, t, n, (r, g, b) in shots:
            self.assertGreater(r + g + b, 150, f"a frame of nothing at {tag} t={t}")         # no blink
        r, g, b = shots[0][3]
        self.assertGreater(g, r + 100)                                                       # a: green
        fading = [s for s in shots if s[0] == "b" and s[2] == 2]
        mixed = [s for s in fading if s[3][0] > 60 and s[3][1] > 60]
        self.assertGreaterEqual(len(mixed), 2, f"no frames between green and red: {shots}")
        reds = [s[3][0] for s in fading]
        self.assertEqual(reds, sorted(reds), "the fade went back")
        pre, post = (next(s[3] for s in shots if s[0] == k) for k in ("pre", "post"))
        self.assertLess(max(abs(x - y) for x, y in zip(pre, post)), 12, f"jumped at the retarget: {pre} -> {post}")
        self.assertEqual(max(s[2] for s in shots), 3)                   # green, red stopped halfway, blue over both
        r, g, b = shots[-1][3]
        self.assertGreater(b, max(r, g) + 100)                          # c: blue, and alone
        self.assertEqual(shots[-1][2], 1)

    def test_launcher_artwork_uniform_across_materials(self):
        """Launcher game art must stay sharp and uniform regardless of the chosen launcher material."""
        scene = (ROOT / "plasmoids/com.viviatech.launcher/contents/ui/styles/atom/Scene.qml").read_text()
        for forbidden in ("bd.sharp", "softEffect", "blurEnabled", "fadeMask"):
            self.assertNotIn(forbidden, scene, f"Scene.qml re-introduced material-dependent art blur: {forbidden}")
        room = (ROOT / "plasmoids/com.viviatech.launcher/contents/ui/StageRoom.qml").read_text()
        for forbidden in ("room.style.sharp", "room.style.matte", "room.style.frostSource"):
            self.assertNotIn(forbidden, room, f"StageRoom.qml re-introduced material-specific backdrop branch: {forbidden}")


class AppFills(unittest.TestCase):
    """Over a glass that shows what's behind, the apps' own fills are thinner, and what was there comes back after."""
    def setUp(self):
        self.home = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.home)
        (self.home / ".config").mkdir()
        self.rc = self.home / ".config/darklyrc"
        for obj, k, v in ((apps, "HOME", self.home), (kde, "HOME", self.home), (apps, "DARKLY_BEFORE", self.home / "before.json")):
            p = mock.patch.object(obj, k, v)
            p.start()
            self.addCleanup(p.stop)

    def style(self):
        return kde.kde_read(self.rc).get(("Style",), {})

    @unittest.skipUnless(shutil.which("kwriteconfig6"), "needs kwriteconfig6 (kconfig)")
    def test_thin_over_glass_and_back(self):
        self.rc.write_text("[Style]\nDolphinSidebarOpacity=20\nDolphinViewOpacity=72\nToolBarOpacity=70\n")
        apps.darkly_fills(True)
        self.assertEqual(self.style(), {"DolphinSidebarOpacity": "20", "DolphinViewOpacity": "45", "ToolBarOpacity": "45", "TabBarOpacity": "45"})
        apps.darkly_fills(True)                                                 # (again: what was before stays known)
        kde.kde_set("darklyrc", {"Style": {"DolphinViewOpacity": 60}})          # yours, in between
        apps.darkly_fills(False)
        self.assertEqual(self.style(), {"DolphinSidebarOpacity": "20", "DolphinViewOpacity": "60", "ToolBarOpacity": "70"})
        apps.darkly_fills(False)
        self.assertEqual(self.style()["ToolBarOpacity"], "70")

    def test_without_darkly_nothing_is_written(self):
        apps.darkly_fills(True)
        self.assertEqual(list(self.home.iterdir()), [self.home / ".config"])
        self.assertFalse(self.rc.exists())

    def test_the_main_screens_windows_decide_and_never_in_a_light_theme(self):
        cfg = {"materials": {"AUS-1": {"windows": "liquid"}, "XMD-2": {"windows": "satin"}}}
        self.assertTrue(materials.under_apps(SS, cfg, {}))
        self.assertFalse(materials.under_apps(SS, cfg, {"_scheme": "light"}))
        self.assertFalse(materials.under_apps(list(reversed([dict(s, main=not s["main"]) for s in SS])), cfg, {}))
        self.assertGreaterEqual(min(*apps.ZEN_FILL[True], *(v / 100 for v in apps.DARKLY_GLASS_FILL.values())), materials.APP_FILL)


if __name__ == "__main__":
    unittest.main()
