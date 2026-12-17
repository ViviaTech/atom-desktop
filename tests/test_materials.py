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
        util.save_settings(cfg)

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
        table = util.user_settings()["materials"]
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
                         ("matte", 3, "/f.jpg", True, "#112233"))
        self.assertEqual((dp["veil"], dp["grain"]), (0.34, 0.05))
        self.assertNotIn("liquid", dp)
        tv = c["outputs"]["HDMI-A-1"]
        self.assertEqual((tv["material"], tv["mode"], tv["picture"]), ("liquid", -1, ""))   # no underlay...
        self.assertEqual(tv["liquid"], materials.WINDOW_LIQUID)                              # ...a liquid card
        self.assertTrue(tv["surface_lowest"].startswith("#"))                                 # (fallback colours)

    def test_window_contract_blur_draws_nothing(self):
        self.write({"materials": {"AUS-1": {"windows": "clear"}}})
        c = materials.window_contract(SS[:1], {}, util.settings())
        dp = c["outputs"]["DP-3"]
        self.assertEqual(dp["mode"], -1)
        self.assertNotIn("liquid", dp)

    def test_window_liquid_is_what_the_effect_reads(self):
        """Windows wear the reference's pane; material.cpp reads which glass from the liquid entry."""
        self.assertEqual(materials.WINDOW_LIQUID, {"glass": "pane"})
        src = (ROOT / "pkg/atom-glass/src/material.cpp").read_text()
        self.assertIn('QStringLiteral("glass")', src)
        self.assertIn('QStringLiteral("card")', src)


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
    the materials of `user` ({id: info}) and their parameters' values (`params`) known too."""
    shutil.copy(ROOT / "qml/Atom/Material.qml", d / "Material.qml")
    shutil.copytree(ROOT / "qml/Atom/materials", d / "materials", ignore=shutil.ignore_patterns("README.md"))
    shutil.copy(ROOT / "tests/qml/materials.qml", d / "materials.qml")
    shutil.copy(ROOT / "tests/qml/StandInPrefs.qml", d / "Prefs.qml")
    (d / "user.js").write_text(".pragma library\nvar MATERIALS = %s;\nvar PARAMS = %s;\n"
                               % (json.dumps(user or {}), json.dumps(params or {})))
    (d / "qmldir").write_text("singleton Prefs 1.0 Prefs.qml\nMaterial 1.0 Material.qml\n")


class Component(unittest.TestCase):
    def test_material_feeds_every_shader_input(self):
        """A uniform the component has no property for reads 0 in the shader, silently: every input of
        material.frag's block, and its picture, must be a property of Material.qml's ShaderEffect."""
        import re
        from atom import material_kit as kit
        frag = kit.FRAME.read_text()
        block = re.search(r"uniform buf \{(.*?)\};", frag, re.S).group(1)
        names = re.findall(r"^\s*(?:float|vec2|vec3|vec4|mat4)\s+(\w+);", block, re.M)
        for mid, mat in kit.builtins().items():     # (the pictures: only the materials reading them declare them)
            names += re.findall(r"uniform sampler2D (\w+);", kit.compose(mid, mat["manifest"], mat["glsl"]))
        self.assertIn("frostTex", names)
        self.assertIn("wallTex", names)
        qml = (ROOT / "qml/Atom/Material.qml").read_text()
        props = set(re.findall(r"^\s*(?:readonly\s+)?property\s+\w+\s+(\w+)", qml, re.M))
        self.assertGreater(len(names), 20)
        self.assertEqual([n for n in names if not n.startswith("qt_") and n not in props], [])

    @unittest.skipUnless(shutil.which("qml6"), "needs qml6 (qt6-declarative)")
    def test_every_field_material_draws(self):
        """Offscreen: each material over black and white stripes. The opaque ones and the wallpaper ones hide the
        stripes (what matters on the TV: no text of the windows behind shows through); the frost and the sharp
        wallpaper show their pictures; Blur's veil alone lets them show."""
        import os
        from PIL import Image
        with tempfile.TemporaryDirectory() as d:
            d = Path(d)
            stage_materials(d)
            Image.new("RGB", (150, 50), (200, 40, 40)).save(d / "frost.png")      # (a red frost, a green wallpaper)
            Image.new("RGB", (600, 200), (40, 200, 40)).save(d / "wall.png")
            out = d / "out.png"
            env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="rhi", QSG_RHI_BACKEND="opengl",
                       QT_FORCE_STDERR_LOGGING="1")
            run = subprocess.run(["qml6", str(d / "materials.qml"), "--", str(d / "frost.png"), str(d / "wall.png"),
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
        for n in ("solid", "satin", "aurora", "matte", "none"):
            self.assertLess(got[n][0], 40, f"{n} lets what's behind show through: {got[n]}")
        self.assertGreater(got["clear"][0], 80, f"Blur's veil hid what's behind: {got['clear']}")
        r, g, b = got["matte"][1]
        self.assertGreater(r, g + 60)           # the frost (red)
        r, g, b = got["none"][1]
        self.assertGreater(g, r + 60)           # the wallpaper (green)


if __name__ == "__main__":
    unittest.main()
