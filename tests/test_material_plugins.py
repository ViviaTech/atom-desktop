"""Materials of your own (atom/material_kit.py, qml/Atom/materials/README.md): `atom material add|check|list|remove|
set` in a throwaway HOME, the checks that refuse a material before anything is kept, the window contract and the
Theme page's catalog for one, saved looks keeping parameters, and the example (docs/examples/materials/ember)
built and drawn: offscreen through Atom Material (Qt), compiled as KWin compiles it (glslangValidator; the nested
tools/nested/test-window-material.sh draws it under a real window)."""
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import api
from atom import material_kit as kit, materials, options, presets, util

ROOT = Path(__file__).resolve().parent.parent
EXAMPLE = ROOT / "docs/examples/materials/ember"
SS = [{"id": "AUS-1", "name": "DP-3", "main": True, "screen": 0}]
HAS_QSB = kit.qsb_available()
HAS_GLSLANG = shutil.which("glslangValidator") is not None


class Home(unittest.TestCase):
    """Everything a material touches, in a throwaway folder."""

    def setUp(self):
        self.home = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.home)
        state = self.home / "state"
        for obj, k, v in ((util, "SETTINGS", self.home / "settings.json"), (util, "STATE", state),
                          (kit, "USER_DIR", self.home / "materials"), (kit, "BUILD_DIR", state / "materials"),
                          (kit, "REGISTRY", state / "materials.json"), (kit, "_user_cache", (None, {}))):
            p = mock.patch.object(obj, k, v)
            p.start()
            self.addCleanup(p.stop)
        lock = mock.patch.object(util, "hold_lock", lambda *a, **k: None)
        lock.start()
        self.addCleanup(lock.stop)

    def material(self, mid, glsl, **man):
        d = self.home / "src" / mid
        d.mkdir(parents=True)
        (d / "material.json").write_text(json.dumps(dict({"format": 1, "name": mid.title()}, **man)))
        (d / "material.glsl").write_text(glsl)
        return d

    def nothing_kept(self, mid):
        self.assertFalse((kit.USER_DIR / mid).exists())
        self.assertFalse((kit.BUILD_DIR / mid).exists())
        self.assertNotIn(mid, kit.registry()["materials"])


@unittest.skipUnless(HAS_QSB, "needs qsb (qt6-shadertools)")
class AddRemove(Home):
    def test_the_example_adds_and_everything_knows_it(self):
        mid, info, checked = kit.add(EXAMPLE)
        self.assertEqual(mid, "ember")
        self.assertEqual(checked, HAS_GLSLANG)
        self.assertTrue((kit.USER_DIR / "ember" / "material.glsl").is_file())
        self.assertTrue((kit.USER_DIR / "ember" / "README.md").is_file())       # (what came with it)
        self.assertTrue(Path(info["qsb"].removeprefix("file://")).is_file())
        self.assertTrue(Path(info["kwin"]).is_file())
        self.assertEqual(materials.valid("ember"), "ember")
        self.assertIn("ember", materials.ids())
        cat = {m["id"]: m for m in materials.catalog({})}
        self.assertFalse(cat["ember"]["builtin"])
        self.assertTrue(cat["ember"]["animated"])
        self.assertEqual([(p["id"], p["value"]) for p in cat["ember"]["params"]], [("glow", 0.6), ("height", 0.45)])
        self.assertEqual(list(cat)[:7], list(materials.MATERIALS))         # Atom's own first, in the page's order

        # under windows: KWin compiles its build; no pictures (it reads none), its parameters, no legacy mode
        cfg = {"windows": {"material": "ember"}, "materials": {"ember": {"glow": 0.2}}}
        dp = materials.window_contract(SS, {}, cfg)["outputs"]["DP-3"]
        self.assertEqual((dp["material"], dp["mode"], dp["shader"]), ("ember", -1, info["kwin"]))
        self.assertEqual(dp["params"], [0.2, 0.45, 0.0, 0.0])
        self.assertNotIn("frost", dp)
        self.assertNotIn("wallpaper", dp)
        self.assertEqual((dp["veil"], dp["grain"]), (0.1, 0.0))

        self.assertTrue(kit.remove("ember"))
        self.assertIsNone(materials.valid("ember"))
        self.nothing_kept("ember")
        self.assertFalse(kit.remove("ember"))

    def test_adding_again_replaces_it(self):
        src = self.material("glow", "vec4 atomMaterial(AtomMaterial m) { return vec4(m.primary, 1.0); }")
        first = kit.add(src)[1]
        (src / "material.glsl").write_text("vec4 atomMaterial(AtomMaterial m) { return vec4(m.tertiary, 1.0); }")
        second = kit.add(src)[1]
        self.assertNotEqual(first["hash"], second["hash"])
        builds = sorted(p.name for p in (kit.BUILD_DIR / "glow").iterdir())
        self.assertEqual(builds, sorted([f"{second['hash']}.frag.qsb", f"{second['hash']}.kwin.frag", "material.frag"]))

    def test_one_file_with_its_manifest(self):
        f = self.home / "dusk.glsl"
        f.write_text('/* material.json\n{"format": 1, "name": "Dusk", "inputs": ["palette", "frost"], "kind": "wallpaper"}\n*/\n'
                     "vec4 atomMaterial(AtomMaterial m) { return vec4(mix(atomFrost(m.uv), m.base, 0.3), 1.0); }\n")
        mid, info, _ = kit.add(f)
        self.assertEqual((mid, info["frost"], info["wallpaper"]), ("dusk", True, False))
        self.assertEqual(json.loads((kit.USER_DIR / "dusk" / "material.json").read_text())["name"], "Dusk")
        dp = materials.window_contract(SS, {"DP-3": {"_glassFull": "/f.jpg"}},
                                       {"windows": {"material": "dusk"}})["outputs"]["DP-3"]
        self.assertEqual((dp["frost"], dp["picture"]), ("/f.jpg", ""))     # (`picture`: the built-ins' old field)

    def test_a_material_that_doesnt_build_keeps_nothing(self):
        src = self.material("broken", "vec4 atomMaterial(AtomMaterial m) { return vec3(1.0); }")
        with self.assertRaises(kit.MaterialError) as e:
            kit.add(src)
        self.assertIn("doesn't build for Qt", str(e.exception))
        self.nothing_kept("broken")
        with self.assertRaises(kit.MaterialError):
            kit.check(src)

    @unittest.skipUnless(HAS_GLSLANG, "needs glslangValidator")
    def test_kwin_is_checked_too(self):
        # Vulkan GLSL takes it; GLSL ES 3.00 (KWin's) has no implicit int -> float in a return
        src = self.material("strict", "vec4 atomMaterial(AtomMaterial m) { float a = 1; return vec4(m.base, a); }")
        with self.assertRaises(kit.MaterialError) as e:
            kit.add(src)
        self.assertIn("doesn't compile for KWin (GLSL ES 3.00)", str(e.exception))
        self.assertIn("0:1:", str(e.exception))         # (the material's own line)
        self.nothing_kept("strict")

    def test_atoms_own_ids_are_refused(self):
        for mid in ("solid", "liquid", "list"):
            src = self.material(mid, "vec4 atomMaterial(AtomMaterial m) { return vec4(1.0); }")
            with self.assertRaises(kit.MaterialError):
                kit.add(src)

    def test_parameters(self):
        kit.add(EXAMPLE)
        options.put({"materials.ember.glow": 7})                            # (in its range)
        self.assertEqual(kit.params("ember"), {"glow": 1.0, "height": 0.45})
        options.put({"materials.ember.glow": None})
        self.assertEqual(kit.params("ember")["glow"], 0.6)
        for bad in ({"materials.ember.nope": 1}, {"materials.ember.glow": "lots"}, {"materials.gone.glow": 1}):
            with self.assertRaises(ValueError):
                options.put(bad)

    def test_sync_rebuilds_for_a_new_frame_and_forgets_whats_gone(self):
        kit.add(EXAMPLE)
        r = kit.registry()
        r["materials"]["ember"]["frame"] = "older"
        kit.REGISTRY.write_text(json.dumps(r))
        self.assertNotIn("ember", kit.user_ids())       # built against another frame: left out until rebuilt
        self.assertEqual(kit.sync(), {})
        self.assertIn("ember", kit.user_ids())
        shutil.rmtree(kit.USER_DIR / "ember")
        kit.sync()
        self.nothing_kept("ember")

    def test_sync_leaves_out_one_that_no_longer_builds(self):
        kit.add(EXAMPLE)
        (kit.USER_DIR / "ember" / "material.glsl").write_text("vec4 atomMaterial(AtomMaterial m) { return 1.0; }")
        os.utime(kit.USER_DIR / "ember" / "material.glsl", (1, 1))
        with mock.patch.object(util, "warn") as warn:
            errors = kit.sync()
        warn.assert_called_once()
        self.assertIn("ember", errors)
        self.assertNotIn("ember", kit.user_ids())
        self.assertIsNone(materials.valid("ember"))     # (the screens wearing it fall back)


class Lint(unittest.TestCase):
    """What `add` refuses before compiling anything, naming the line."""
    MAN = kit.manifest({"name": "T"}, "t")

    def refuses(self, glsl, words, man=None):
        with self.assertRaises(kit.MaterialError) as e:
            kit.lint(glsl, man or self.MAN)
        self.assertIn(words, str(e.exception))

    def test_rules(self):
        body = "vec4 atomMaterial(AtomMaterial m) {\n    %s\n    return vec4(1.0);\n}\n"
        kit.lint(body % "float a = 1.0;", self.MAN)
        self.refuses("vec4 other(AtomMaterial m) { return vec4(1.0); }", "exactly once")
        self.refuses("#version 300 es\n" + body % "", "directives")
        self.refuses("uniform float x;\n" + body % "", "`uniform`")
        self.refuses(body % "while (true) {}", "`while`")
        self.refuses(body % "vec4 c = texture(q, m.uv);", "atomFrost")
        self.refuses(body % "const float w[2] = float[2](1.0, 2.0);", "constant arrays")
        self.refuses(body % "for (int i = 0; i < 1000; i++) {}", "at most 64")
        self.refuses(body % "for (float i = 0.0; i < 3.0; i += 1.0) {}", "a loop is")
        self.refuses(body % "float atomThing = 1.0;", "Atom's")
        self.refuses(body % "vec3 f = atomFrost(m.uv);", "needs \"frost\"")
        self.refuses(body % "float a = 1.0;", "reads the frost", kit.manifest({"name": "T", "kind": "wallpaper"}, "t"))
        with self.assertRaises(kit.MaterialError):
            kit.lint(body % "x" * 70000, self.MAN)

    def test_manifest(self):
        for man, words in (({"name": ""}, "needs a name"), ({"name": "T", "kind": "glass"}, "kind"),
                           ({"name": "T", "inputs": ["mouse"]}, "inputs"),
                           ({"name": "T", "params": [{"id": "time"}]}, "parameter"),
                           ({"name": "T", "params": [{"id": "a", "min": 1, "max": 0}]}, "below max"),
                           ({"name": "T", "params": [{"id": "a", "step": 0.001}]}, "100 steps"),
                           ({"name": "T", "params": [{"id": f"p{i}"} for i in range(5)]}, "at most 4"),
                           ({"name": "T", "windows": 3}, "windows")):
            with self.assertRaises(kit.MaterialError, msg=man) as e:
                kit.manifest(man, "t")
            self.assertIn(words, str(e.exception))
        with self.assertRaises(kit.MaterialError):
            kit.manifest({"name": "T"}, "Bad Id")


@unittest.skipUnless(HAS_QSB, "needs qsb (qt6-shadertools)")
class Looks(Home):
    def test_a_look_keeps_parameters_and_skips_what_was_removed(self):
        kit.add(EXAMPLE)
        ss = [dict(SS[0], label="A", image="/a.jpg", x=0, y=0, w=1, h=1)]
        api.write_settings({"taskbar": {"material": "ember"}, "materials": {"ember": {"glow": 0.3}, "solid": {}}})
        with mock.patch.object(presets, "bar_looks", lambda ss: {}):
            look = presets.look_now("x", ss)
        self.assertEqual({p: v for p, v in look["set"].items() if p.startswith("materials.")}, {"materials.ember.glow": 0.3, "materials.ember.height": 0.45})
        p = {"set": {"materials.ember.glow": 0.9, "materials.gone.x": 1}}
        want = {"AUS-1": {"set": {"taskbar.material": "ember", "windows.material": "gone"}}}
        api.write_settings({"launcher": {"material": "satin"}})
        presets.apply_look(p, want)
        self.assertEqual(materials.of("AUS-1"), {"taskbar": "ember", "launcher": "satin", "panels": "solid", "windows": "clear", "keyboard": "clear"})
        self.assertEqual(kit.params("ember")["glow"], 0.9)
        self.assertTrue(presets.look_matches(p, want, ss, options.worn(["AUS-1"])))
        options.put({"materials.ember.glow": 0.5})
        self.assertFalse(presets.look_matches(p, want, ss, options.worn(["AUS-1"])))


@unittest.skipUnless(HAS_QSB, "needs qsb (qt6-shadertools)")
class Cli(unittest.TestCase):
    """rice.py material ... as a person runs it, HOME a throwaway folder."""

    def test_add_list_set_remove(self):
        with tempfile.TemporaryDirectory() as home:
            env = dict(os.environ, HOME=home, XDG_CONFIG_HOME=f"{home}/.config", XDG_STATE_HOME=f"{home}/.local/state")

            def rice(*args, ok=True, stdout=False):
                r = subprocess.run(["python3", str(ROOT / "rice.py"), "material", *args], env=env, capture_output=True,
                                   text=True, timeout=120)
                self.assertEqual(r.returncode == 0, ok, r.stdout + r.stderr)
                return r.stdout if stdout else r.stdout + r.stderr
            self.assertIn("added ember (Ember)", rice("add", str(EXAMPLE)))
            # (the JSON alone: with no screens, as in CI, finding the displays warns on stderr)
            listed = {m["id"]: m for m in json.loads(rice("list", "--json", stdout=True))}
            self.assertFalse(listed["ember"]["builtin"])
            self.assertTrue(listed["solid"]["builtin"])
            self.assertIn("glow = 0.8", rice("set", "ember", "glow", "0.8"))
            self.assertEqual(json.loads(Path(home, ".config/atom-plasma/settings.json").read_text())["materials"],
                             {"ember": {"glow": 0.8}})
            self.assertIn("removed ember", rice("remove", "ember"))
            self.assertIn("no material of yours", rice("remove", "ember", ok=False))
            broken = Path(home, "broken")
            broken.mkdir()
            (broken / "material.json").write_text('{"format": 1, "name": "Broken"}')
            (broken / "material.glsl").write_text("vec4 atomMaterial(AtomMaterial m) { return 1; }")
            self.assertIn("doesn't build", rice("check", str(broken), ok=False))
            self.assertFalse(Path(home, ".config/atom-plasma/materials/broken").exists())


@unittest.skipUnless(HAS_QSB and shutil.which("qml6"), "needs qsb and qml6")
class Example(Home):
    """The example, added, drawn by Atom Material offscreen: the darkest surface at the top, its accents' glow
    rising from the bottom; at glow 0 no glow. Its KWin build compiles as KWin compiles it."""

    def render(self, info, params):
        from PIL import Image
        try:
            from test_materials import stage_materials          # (discover -s tests)
        except ImportError:
            from tests.test_materials import stage_materials
        with tempfile.TemporaryDirectory() as d:
            d = Path(d)
            stage_materials(d, {"ember": info}, params)
            Image.new("RGB", (8, 8)).save(d / "none.png")
            out = d / "out.png"
            env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="rhi", QSG_RHI_BACKEND="opengl",
                       QT_FORCE_STDERR_LOGGING="1")
            r = subprocess.run(["qml6", "-I", str(d), str(d / "materials.qml"), "--", str(d / "none.png"), str(d / "none.png"),
                                str(out), "ember"], env=env, capture_output=True, text=True, timeout=60)
            self.assertTrue(out.exists(), r.stderr)
            bad = [ln for ln in r.stderr.splitlines() if "rror" in ln or "Warning" in ln or "didn't load" in ln]
            self.assertEqual(bad, [])
            im = Image.open(out).convert("RGB")
        s = im.width / 600

        def at(x, y):
            return im.getpixel((round(x * s), round(y * s)))
        return at

    def test_drawn_by_atom_material(self):
        mid, info, checked = kit.add(EXAMPLE)
        at = self.render(info, {})
        top, bottom = at(50, 30), at(50, 170)
        row = [sum(at(x, 100)) / 3 for x in range(15, 85)]
        self.assertLess(max(row) - min(row), 30, "the stripes behind show through an opaque material")
        self.assertGreater(bottom[2], top[2] + 15, (top, bottom))       # the glow (primary, blue) at the bottom
        flat = self.render(info, {"ember": {"glow": 0}})
        self.assertGreater(bottom[2], flat(50, 170)[2] + 30, "glow 0 still glows: its parameters don't arrive")
        self.assertLess(flat(50, 170)[2], flat(50, 30)[2])              # (no glow: the gradient alone, lit at the top)

    @unittest.skipUnless(HAS_GLSLANG, "needs glslangValidator")
    def test_kwin_build_compiles_as_kwin_does(self):
        mid, info, checked = kit.add(EXAMPLE)
        self.assertTrue(checked)
        text = Path(info["kwin"]).read_text()
        self.assertTrue(kit.check_kwin(text))
        for ln in ("uniform vec4 params;", "uniform float time;", "out vec4 fragColor;"):
            self.assertIn(ln, text)
        self.assertNotIn("layout(", text)
        self.assertNotIn("sampler2D", text)      # (it reads no picture)


if __name__ == "__main__":
    unittest.main()
