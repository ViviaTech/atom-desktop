"""Materials somebody added (atom/material_kit.py, atom/addons, docs/ADDONS.md): the checks that refuse one before anything is
kept, its two builds and when they're made again, its options, the window contract and a saved look with one, and the example
(docs/examples/material) built and drawn: offscreen through Atom Material (Qt), compiled as KWin compiles it
(glslangValidator; the nested tools/nested/test-window-material.sh draws it under a real window)."""
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import added
import api
from atom import addons, material_kit as kit, materials, options, presets
from atom.addons import check, store

ROOT = Path(__file__).resolve().parent.parent
EXAMPLE = ROOT / "docs/examples/material"
SS = [{"id": "AUS-1", "name": "DP-3", "main": True, "screen": 0}]
HAS_QSB = kit.qsb_available()
HAS_GLSLANG = shutil.which("glslangValidator") is not None
PLAIN = "vec4 atomMaterial(AtomMaterial m) { return vec4(m.primary, 1.0); }\n"


class Home(unittest.TestCase):
    def setUp(self):
        self.home = added.home(self)

    def source(self, name, glsl=PLAIN, **more):
        return added.make(self.home / "src" / name, f"marta.{name}", [{"kind": "material"} | more], {"material.glsl": glsl})

    def built(self, src=EXAMPLE):
        """It's added, and built."""
        t = added.add(src).things[0]
        kit.build(t)
        return t


@unittest.skipUnless(HAS_QSB, "needs qsb (qt6-shadertools)")
class Builds(Home):
    def test_the_example_is_worn_and_everything_knows_it(self):
        t = self.built()
        has = kit.ready(t)
        self.assertTrue(has["qsb"].is_file() and has["kwin"].is_file())
        self.assertEqual(has["frame"], kit.frame_hash())
        self.assertEqual((materials.valid("you.ember"), materials.find("ember")), ("you.ember", "you.ember"))
        cat = {m["key"]: m for m in materials.catalog({})}
        self.assertTrue(cat["you.ember"]["yours"] and not cat["solid"]["yours"])
        self.assertEqual([o["value"] for o in cat["you.ember"]["options"]], [0.6, 0.45])
        self.assertEqual(list(cat)[-1], "you.ember")                    # (Atom's own first, in the page's order)

        # under windows: KWin compiles its build; no pictures (it reads none), its options, no legacy mode
        cfg = {"windows": {"material": "you.ember"}, "materials": {"you": {"ember": {"glow": 0.2}}}}
        dp = materials.window_contract(SS, {}, cfg)["outputs"]["DP-3"]
        self.assertEqual((dp["material"], dp["mode"], dp["shader"]), ("you.ember", -1, str(has["kwin"])))
        self.assertEqual(dp["params"], [0.2, 0.45, 0.0, 0.0])
        self.assertNotIn("frost", dp)
        self.assertNotIn("wallpaper", dp)
        self.assertEqual((dp["veil"], dp["grain"]), (0.1, 0.0))

    def test_what_isnt_built_yet_cant_be_worn(self):
        t = added.add(EXAMPLE).things[0]
        self.assertIsNone(kit.ready(t))
        self.assertIsNone(materials.valid("you.ember"))
        self.assertEqual(kit.sync(), {})
        self.assertEqual(materials.valid("you.ember"), "you.ember")

    def test_a_new_version_is_another_build_and_the_old_one_goes(self):
        src = self.source("glow")
        first = kit.ready(self.built(src))["qsb"]
        (src / "material.glsl").write_text(PLAIN.replace("primary", "tertiary"))
        second = kit.ready(self.built(src))["qsb"]
        self.assertNotEqual(first.name, second.name)
        self.assertEqual(sorted(p.name for p in second.parent.iterdir()), sorted([second.name, second.name.replace(".frag.qsb", ".kwin.frag"), "material.frag"]))

    def test_a_picture_it_reads_is_handed_to_it(self):
        t = self.built(self.source("dusk", "vec4 atomMaterial(AtomMaterial m) { return vec4(mix(atomFrost(m.uv), m.base, 0.3), 1.0); }", ground="wallpaper", inputs=["frost"]))
        dp = materials.window_contract(SS, {"DP-3": {"_glassFull": "/f.jpg"}}, {"windows": {"material": t.key}})["outputs"]["DP-3"]
        self.assertEqual((dp["frost"], dp["picture"]), ("/f.jpg", ""))     # (`picture`: Atom's own ones' old field)

    def test_another_frame_builds_them_again_and_whats_gone_is_forgotten(self):
        t = self.built()
        old = kit.ready(t)["qsb"]
        with mock.patch.object(kit, "KIT", kit.KIT + 1), mock.patch.object(kit, "_frame_cache", (None, "")), mock.patch.object(kit, "compose", lambda t, g, was=kit.compose: was(t, g) + "// new\n"):
            self.assertIsNone(kit.ready(t))                             # built for another frame: nothing wears it until it's built again
            self.assertEqual(kit.sync(), {})
            self.assertTrue(kit.ready(t)["qsb"].is_file() and not old.exists())
        store.drop("you.ember")
        kit.sync()
        self.assertEqual(list(kit.BUILD_DIR.iterdir()), [])

    def test_one_that_no_longer_builds_is_said_and_left_out(self):
        added.add(self.source("late", "vec4 atomMaterial(AtomMaterial m) { return 1.0; }"))
        self.assertIn("doesn't build for Qt", kit.sync()["marta.late"])
        self.assertIsNone(materials.valid("marta.late"))                # (the screens wearing it have the default)
        with mock.patch.object(kit, "build_qsb") as tried:              # (and it isn't tried at every change of the look)
            self.assertIn("marta.late", kit.sync())
        tried.assert_not_called()

    def test_options(self):
        self.built()
        glow = lambda: options.get("materials.you.ember.glow")
        options.put({"materials.you.ember.glow": 7})                    # (in its range)
        self.assertEqual((glow(), options.get("materials.you.ember.height")), (1.0, 0.45))
        options.put({"materials.you.ember.glow": None})
        self.assertEqual(glow(), 0.6)
        for bad in ({"materials.you.ember.nope": 1}, {"materials.you.ember.glow": "lots"}, {"materials.you.gone.glow": 1}):
            with self.assertRaises(ValueError):
                options.put(bad)

    def test_a_look_keeps_its_options_and_skips_what_was_removed(self):
        self.built()
        ss = [dict(SS[0], label="A", image="/a.jpg", x=0, y=0, w=1, h=1)]
        api.write_settings({"taskbar": {"material": "you.ember"}, "materials": {"you": {"ember": {"glow": 0.3}}}})
        with mock.patch.object(presets, "bar_looks", lambda ss: {}):
            look = presets.look_now("x", ss)
        self.assertEqual({p: v for p, v in look["set"].items() if p.startswith("materials.")}, {"materials.you.ember.glow": 0.3, "materials.you.ember.height": 0.45})
        p = {"set": {"materials.you.ember.glow": 0.9, "materials.you.gone.x": 1}}
        want = {"AUS-1": {"set": {"taskbar.material": "you.ember", "windows.material": "you.gone"}}}
        api.write_settings({"launcher": {"material": "satin"}})
        presets.apply_look(p, want)
        self.assertEqual(materials.of("AUS-1"), {"taskbar": "you.ember", "launcher": "satin", "panels": "solid", "windows": "clear", "keyboard": "clear"})
        self.assertEqual(options.get("materials.you.ember.glow"), 0.9)
        self.assertTrue(presets.look_matches(p, want, ss, options.worn(["AUS-1"])))
        options.put({"materials.you.ember.glow": 0.5})
        self.assertFalse(presets.look_matches(p, want, ss, options.worn(["AUS-1"])))


class Refused(Home):
    """What the check says before anything is compiled, naming the line; and what the compilers say."""

    def refuses(self, words, glsl=PLAIN, **more):
        with self.assertRaises(addons.Bad) as e:
            check.look(self.source("t", glsl, **more))
        self.assertIn(words, "\n".join(e.exception.wrong))

    def test_rules(self):
        body = "vec4 atomMaterial(AtomMaterial m) {\n    %s\n    return vec4(1.0);\n}\n"
        for words, glsl in (("exactly once", "vec4 other(AtomMaterial m) { return vec4(1.0); }"), ("directives", "#version 300 es\n" + body % ""),
                            ("`uniform`", "uniform float x;\n" + body % ""), ("`while`", body % "while (true) {}"),
                            ("material.glsl:2:", body % "while (true) {}"), ("atomFrost", body % "vec4 c = texture(q, m.uv);"),
                            ("constant arrays", body % "const float w[2] = float[2](1.0, 2.0);"),
                            ("at most 64", body % "for (int i = 0; i < 1000; i++) {}"), ("a loop is", body % "for (float i = 0.0; i < 3.0; i += 1.0) {}"),
                            ("Atom's", body % "float atomThing = 1.0;"), ("needs \"frost\"", body % "vec3 f = atomFrost(m.uv);"),
                            ("at most 64 KiB", body % "x" * 70000)):
            with self.subTest(words):
                self.refuses(words, glsl)
        self.refuses("reads the frost", body % "float a = 1.0;", ground="wallpaper")

    def test_what_its_addon_json_says(self):
        for more, words in (({"ground": "glass"}, "ground"), ({"inputs": ["mouse"]}, "inputs"), ({"windows": 3}, "windows"),
                            ({"options": [{"id": "time", "type": "number", "name": "T", "min": 0, "max": 1}]}, "a field of AtomMaterial's"),
                            ({"options": [{"id": "a", "type": "number", "name": "A", "min": 1, "max": 0}]}, "max"),
                            ({"options": [{"id": "a", "type": "number", "name": "A", "min": 0, "max": 1, "step": 0.001}]}, "100 steps"),
                            ({"options": [{"id": "a", "type": "switch", "name": "A"}]}, "numbers"),
                            ({"options": [{"id": f"p{i}", "type": "number", "name": "P", "min": 0, "max": 1} for i in range(5)]}, "at most 4")):
            with self.subTest(words):
                self.refuses(words, **more)

    @unittest.skipUnless(HAS_QSB, "needs qsb (qt6-shadertools)")
    def test_one_that_doesnt_build(self):
        self.refuses("doesn't build for Qt", "vec4 atomMaterial(AtomMaterial m) { return vec3(1.0); }")

    @unittest.skipUnless(HAS_QSB and HAS_GLSLANG, "needs qsb and glslangValidator")
    def test_kwins_build_is_tried_too(self):
        # Vulkan GLSL takes it; GLSL ES 3.00 (KWin's) has no implicit int -> float in a return
        self.refuses("doesn't compile for KWin (GLSL ES 3.00)", "vec4 atomMaterial(AtomMaterial m) { float a = 1; return vec4(m.base, a); }")
        self.refuses("0:1:", "vec4 atomMaterial(AtomMaterial m) { float a = 1; return vec4(m.base, a); }")       # (its own line)


@unittest.skipUnless(HAS_QSB, "needs qsb (qt6-shadertools)")
class Cli(unittest.TestCase):
    """As a person does it, HOME a throwaway folder."""

    def test_add_list_set_remove(self):
        with tempfile.TemporaryDirectory() as home:
            env = dict(os.environ, HOME=home, XDG_CONFIG_HOME=f"{home}/.config", XDG_STATE_HOME=f"{home}/.local/state")

            def rice(*args, ok=True, stdout=False):
                r = subprocess.run(["python3", str(ROOT / "rice.py"), *args], env=env, capture_output=True, text=True, timeout=120)
                self.assertEqual(r.returncode == 0, ok, r.stdout + r.stderr)
                return r.stdout if stdout else r.stdout + r.stderr
            self.assertIn("say --yes", rice("addon", "add", str(EXAMPLE), ok=False))         # (nobody there to ask)
            rice("addon", "add", str(EXAMPLE), "--yes")
            # (the JSON alone: with no screens, as in CI, finding the displays warns on stderr)
            listed = {m["key"]: m for m in json.loads(rice("material", "list", "--json", stdout=True))}
            self.assertEqual((listed["you.ember"]["yours"], listed["solid"]["yours"]), (True, False))
            rice("material", "set", "you.ember", "glow", "0.8")
            kept = Path(home, ".config/atom-plasma/settings.json")
            self.assertEqual(json.loads(kept.read_text())["materials"], {"you": {"ember": {"glow": 0.8}}})
            rice("addon", "remove", "you.ember")
            self.assertNotIn("ember", kept.read_text())
            self.assertIn("no add-on", rice("addon", "remove", "you.ember", ok=False))
            broken = added.make(Path(home, "broken"), "marta.broken", [{"kind": "material"}], {"material.glsl": "vec4 atomMaterial(AtomMaterial m) { return 1; }"})
            self.assertIn("doesn't build", rice("addon", "add", str(broken), "--yes", ok=False))
            self.assertFalse(Path(home, ".config/atom-plasma/addons/marta.broken").exists())


@unittest.skipUnless(HAS_QSB and shutil.which("qml6"), "needs qsb and qml6")
class Example(Home):
    """The example, added, drawn by Atom Material offscreen: the darkest surface at the top, its accents' glow
    rising from the bottom; at glow 0 no glow. Its KWin build compiles as KWin compiles it."""

    def render(self, t, params):
        from PIL import Image
        from test_materials import stage_materials
        with tempfile.TemporaryDirectory() as d:
            d = Path(d)
            stage_materials(d, [t], params)
            Image.new("RGB", (8, 8)).save(d / "none.png")
            out = d / "out.png"
            env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="rhi", QSG_RHI_BACKEND="opengl",
                       QT_FORCE_STDERR_LOGGING="1")
            r = subprocess.run(["qml6", "-I", str(d), str(d / "materials.qml"), "--", str(d / "none.png"), str(d / "none.png"),
                                str(out), t.key], env=env, capture_output=True, text=True, timeout=60)
            self.assertTrue(out.exists(), r.stderr)
            bad = [ln for ln in r.stderr.splitlines() if "rror" in ln or "Warning" in ln or "didn't load" in ln]
            self.assertEqual(bad, [])
            im = Image.open(out).convert("RGB")
        s = im.width / 600

        def at(x, y):
            return im.getpixel((round(x * s), round(y * s)))
        return at

    def test_drawn_by_atom_material(self):
        t = self.built()
        at = self.render(t, {})
        top, bottom = at(50, 30), at(50, 170)
        row = [sum(at(x, 100)) / 3 for x in range(15, 85)]
        self.assertLess(max(row) - min(row), 30, "the stripes behind show through an opaque material")
        self.assertGreater(bottom[2], top[2] + 15, (top, bottom))       # the glow (primary, blue) at the bottom
        flat = self.render(t, {t.key: {"glow": 0}})
        self.assertGreater(bottom[2], flat(50, 170)[2] + 30, "glow 0 still glows: its options don't arrive")
        self.assertLess(flat(50, 170)[2], flat(50, 30)[2])              # (no glow: the gradient alone, lit at the top)

    @unittest.skipUnless(HAS_GLSLANG, "needs glslangValidator")
    def test_kwin_build_compiles_as_kwin_does(self):
        text = kit.ready(self.built())["kwin"].read_text()
        self.assertTrue(kit.check_kwin(text))
        for ln in ("uniform vec4 params;", "uniform float time;", "out vec4 fragColor;"):
            self.assertIn(ln, text)
        self.assertNotIn("layout(", text)
        self.assertNotIn("sampler2D", text)      # (it reads no picture)


if __name__ == "__main__":
    unittest.main()
