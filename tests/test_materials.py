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

from atom import materials, util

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
                         {"taskbar": "liquid", "launcher": "none", "windows": "clear"})   # (noise is Clear now)
        self.write({})
        self.assertEqual(materials.of("XMD-2", util.settings(), "AUS-1"), materials.DEFAULTS)

    def test_a_new_screen_mirrors_the_main_one(self):
        self.write({"materials": {"AUS-1": {"taskbar": "satin", "launcher": "aurora", "windows": "solid"}}})
        self.assertEqual(materials.of("NEW-9", util.settings(), "AUS-1"),
                         {"taskbar": "satin", "launcher": "aurora", "windows": "solid"})

    def test_a_pick_changes_only_what_it_names(self):
        self.write({"bar": {"style": "matte"}})
        materials.choose("solid", ["windows"], ["XMD-2"], SS)
        table = util.load_json(util.SETTINGS)["materials"]
        self.assertEqual(table["XMD-2"], {"taskbar": "matte", "launcher": "matte", "windows": "solid"})
        self.assertEqual(table["AUS-1"], {"taskbar": "matte", "launcher": "matte", "windows": "clear"})
        # the main screen changes later: the TV keeps what it wears (no hidden link)
        materials.choose("liquid", ["taskbar", "launcher"], ["AUS-1"], SS)
        cfg = util.settings()
        self.assertEqual(materials.of("XMD-2", cfg, "AUS-1")["taskbar"], "matte")
        self.assertEqual(materials.of("AUS-1", cfg, "AUS-1"),
                         {"taskbar": "liquid", "launcher": "liquid", "windows": "clear"})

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
        pals = {"DP-3": {"_glassFull": "/f.jpg", "_wallFit": "/w.jpg", "primary": "#112233", "_scheme": "light"}}
        c = materials.window_contract(SS, pals, util.settings())
        self.assertEqual(c["radius"], 14)
        dp = c["outputs"]["DP-3"]
        self.assertEqual((dp["material"], dp["mode"], dp["picture"], dp["light"], dp["primary"]),
                         ("matte", 3, "", True, "#112233"))
        self.assertEqual((dp["veil"], dp["grain"], dp["opaque"], dp["transparent"]), (0.0, 0.05, False, False))
        self.assertNotIn("liquid", dp)
        tv = c["outputs"]["HDMI-A-1"]
        self.assertEqual((tv["material"], tv["mode"], tv["picture"]), ("liquid", -1, ""))   # no underlay...
        self.assertEqual(tv["liquid"], materials.WINDOW_LIQUID)                              # ...unified liquid glass
        self.assertTrue(tv["surface_lowest"].startswith("#"))                                 # (fallback colours)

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
        """Windows wear Atom's unified liquid glass; material.cpp reads which glass from the liquid entry."""
        self.assertEqual(materials.WINDOW_LIQUID, {"glass": "glass"})
        src = (ROOT / "pkg/atom-glass/src/material.cpp").read_text()
        self.assertIn('QStringLiteral("glass")', src)
        self.assertIn('QStringLiteral("card")', src)

    def test_surface_modifiers_defaults_and_edits(self):
        self.assertTrue(materials.is_locally_modified("taskbar_docked"))
        self.assertTrue(materials.modifiers("taskbar_docked")["adaptive"])
        for area in ("taskbar", "launcher", "windows", "sheets"):
            self.assertFalse(materials.is_locally_modified(area), area)
        with mock.patch.object(materials, "refresh_windows"):
            m = materials.set_modifier("windows", "tint", "primary")
            self.assertEqual(m["tint"], "primary")
            m = materials.set_modifier("windows", "tintAlpha", "0.25")
            self.assertEqual(m["tintAlpha"], 0.25)
            self.assertTrue(materials.is_locally_modified("windows"))
            c = materials.window_contract(SS[:1], {"DP-3": {"primary": "#112233"}}, util.settings())
            self.assertEqual(c["outputs"]["DP-3"]["tint"], "#112233")
            self.assertEqual(c["outputs"]["DP-3"]["tintAlpha"], 0.25)
            # Composing scrim + tint blends both into one contract tint
            materials.set_modifier("windows", "scrim", "0.4")
            c2 = materials.window_contract(SS[:1], {"DP-3": {"primary": "#112233", "surface_lowest": "#000000"}}, util.settings())
            self.assertGreater(c2["outputs"]["DP-3"]["tintAlpha"], 0.5)
            # Clear ("none") marks transparent=True, opaque=False so KWin bypasses blur
            self.write({"materials": {"AUS-1": {"windows": "none"}}})
            c3 = materials.window_contract(SS[:1], {}, util.settings())
            self.assertTrue(c3["outputs"]["DP-3"]["transparent"])
            self.assertFalse(c3["outputs"]["DP-3"]["opaque"])
            materials.reset_modifiers("windows")
            self.assertFalse(materials.is_locally_modified("windows"))
            materials.reset_modifiers("taskbar_docked")
            self.assertFalse(materials.is_locally_modified("taskbar_docked"))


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
        js = kit.BUILTIN_JS.stat().st_mtime
        for mid, mat in kit.builtins().items():
            src = kit.compose(mid, mat["manifest"], mat["glsl"])
            with tempfile.TemporaryDirectory() as d:
                kit.build_qsb(src, Path(d) / "m.qsb")
            qsb = kit.BUILTIN_DIR / mid / "material.frag.qsb"
            self.assertTrue(qsb.exists(), mid)
            self.assertGreaterEqual(qsb.stat().st_mtime, js - 1, f"{mid}'s .qsb is older than builtin.js: rebuild")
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


if __name__ == "__main__":
    unittest.main()
