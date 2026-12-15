"""Live liquid glass: KWin's atom_glass effect (pkg/atom-glass) and its client (Atom.Native's GlassShape).

The glass is defined once, in qml/Atom/liquid_glass.frag. pkg/atom-glass/glass_shader.py derives from it the
compositor's GLSL ES shader and the atom_glass_v1 record (the shader's inputs a client sends, in order), which
both the effect and Atom.Native build from. These tests hold the three together: the record follows the .frag,
the protocol's description says what it is, the KWin shader compiles as GLSL ES 3.00, and LiquidGlass's live
mode stays loadable where Atom.Native isn't (CI).
"""
import importlib.util
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
ATOM = REPO / "qml" / "Atom"
GLASS = REPO / "pkg" / "atom-glass"
FRAG = ATOM / "liquid_glass.frag"
MAT_FRAG = ATOM / "material.frag"

spec = importlib.util.spec_from_file_location("glass_shader", GLASS / "glass_shader.py")
glass_shader = importlib.util.module_from_spec(spec)
spec.loader.exec_module(glass_shader)

mat_spec = importlib.util.spec_from_file_location("material_shader", GLASS / "material_shader.py")
material_shader = importlib.util.module_from_spec(mat_spec)
mat_spec.loader.exec_module(material_shader)

SIZES = {"float": 1, "vec2": 2, "vec3": 3, "vec4": 4}


def block_members():
    block = re.search(r"uniform buf \{(.*?)\};", FRAG.read_text(), re.S).group(1)
    return re.findall(r"^\s*(float|vec2|vec3|vec4|mat4)\s+(\w+);", block, re.M)


class RecordTests(unittest.TestCase):
    def test_record_is_the_block_from_unit_to_shadowFlush(self):
        members = block_members()
        names = [n for _, n in members]
        a, b = names.index("unit"), names.index("shadowFlush")
        want = [(n, SIZES[t]) for t, n in members[a:b + 1] if n not in glass_shader.RECORD_SKIP]
        self.assertEqual(glass_shader.record(glass_shader.block(FRAG.read_text())[0]), want)
        # what the compositor sets itself is in the block, and never in the record
        for n in glass_shader.RECORD_SKIP:
            self.assertIn(n, names)

    def test_header_matches_the_record(self):
        with tempfile.TemporaryDirectory() as t:
            out = Path(t) / "h.h"
            subprocess.run(["python3", str(GLASS / "glass_shader.py"), str(FRAG), str(out)], check=True)
            h = out.read_text()
        fields = re.findall(r'\{"(\w+)", (\d)\},', h)
        stride = int(re.search(r"kStride = (\d+);", h).group(1))
        self.assertEqual(stride, glass_shader.RECORD_LEAD + sum(int(f) for _, f in fields))
        self.assertEqual([(n, int(f)) for n, f in fields],
                         glass_shader.record(glass_shader.block(FRAG.read_text())[0]))
        # the optics' notice travels with the shader
        self.assertIn("MIT License", h)

    def test_protocol_describes_the_record(self):
        xml = (GLASS / "atom-glass-v1.xml").read_text()
        self.assertIn(f"from `{glass_shader.FIRST}` to\n             `{glass_shader.LAST}`", xml)
        for n in glass_shader.RECORD_SKIP:
            self.assertIn(n, xml, f"the protocol should say {n} is left out")

    def test_both_builds_make_the_header(self):
        for cmake in (GLASS / "CMakeLists.txt", REPO / "pkg" / "atom-native" / "CMakeLists.txt"):
            text = cmake.read_text()
            self.assertIn("glass_shader.py", text, cmake)
            self.assertIn("liquid_glass.frag", text, cmake)
            # the protocol's glue is C: a C++-only project links a library missing it (it won't load)
            self.assertRegex(text, r"project\([^)]*LANGUAGES C CXX\)", cmake)


class ShaderTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which("glslangValidator"), "needs glslangValidator (glslang)")
    def test_kwin_shader_is_glsl_es_300(self):
        with tempfile.TemporaryDirectory() as t:
            subprocess.run(["python3", str(GLASS / "glass_shader.py"), str(FRAG), "--glsl", t], check=True)
            for stage in ("glass.vert", "glass.frag"):
                r = subprocess.run(["glslangValidator", str(Path(t) / stage)], capture_output=True, text=True)
                self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_pictures_read_upside_down(self):
        """KWin's copies keep GL's bottom-up rows: both picture reads go through ATOM_FLIP, nothing else."""
        frag = glass_shader.fragment(FRAG.read_text())
        reads = re.findall(r"textureLod\((\w+), ([^,]+),", frag)
        self.assertEqual(sorted(t for t, _ in reads), ["aroundTex", "backTex"])
        self.assertTrue(all(at == "ATOM_FLIP(st)" for _, at in reads), reads)
        self.assertNotIn("layout(", frag)
        self.assertNotIn("uniform buf", frag)


class MaterialShaderTests(unittest.TestCase):
    """Window material underlay shader (pkg/atom-glass/material_shader.py from qml/Atom/material.frag)."""

    def test_keeps_every_uniform_of_material_frag(self):
        src = MAT_FRAG.read_text()
        block = re.search(r"uniform\s+buf\s*\{(.*?)\};", src, re.S).group(1)
        members = re.findall(r"^\s*(float|vec2|vec3|vec4|mat4)\s+(\w+)\s*;", block, re.M)
        samplers = re.findall(r"layout\(binding\s*=\s*\d+\)\s*uniform\s+(sampler2D)\s+(\w+)\s*;", src)
        self.assertEqual(samplers, [("sampler2D", "picTex")])

        frag = material_shader.fragment(src)
        self.assertNotIn("layout(", frag)
        self.assertNotIn("uniform buf", frag)
        for typ, name in members:
            if name == "qt_Matrix":
                self.assertNotIn("uniform mat4 qt_Matrix;", frag)
            else:
                self.assertIn(f"uniform {typ} {name};", frag)
        for typ, name in samplers:
            self.assertIn(f"uniform {typ} {name};", frag)
        self.assertIn("uniform mat4 modelViewProjectionMatrix;", material_shader.VERTEX)

    @unittest.skipUnless(shutil.which("glslangValidator"), "needs glslangValidator (glslang)")
    def test_kwin_material_shader_is_valid_glsl(self):
        with tempfile.TemporaryDirectory() as t:
            subprocess.run(["python3", str(GLASS / "material_shader.py"), str(MAT_FRAG), "--glsl", t], check=True)
            for stage in ("material.vert", "material.frag"):
                r = subprocess.run(["glslangValidator", str(Path(t) / stage)], capture_output=True, text=True)
                self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            # Also validate against desktop GLSL 1.40 / 3.30 core (KWin core profile)
            for ver in ("#version 140\n", "#version 330 core\n"):
                for stage in ("material.vert", "material.frag"):
                    body = (Path(t) / stage).read_text().removeprefix(material_shader.KWIN_PREAMBLE)
                    out = Path(t) / f"desktop_{stage}"
                    out.write_text(ver + body)
                    r = subprocess.run(["glslangValidator", str(out)], capture_output=True, text=True)
                    self.assertEqual(r.returncode, 0, f"{ver.strip()} {stage}: {r.stdout}{r.stderr}")

    def test_header_and_cmake_generate_material_shader(self):
        with tempfile.TemporaryDirectory() as t:
            out = Path(t) / "atom-material-shader.h"
            subprocess.run(["python3", str(GLASS / "material_shader.py"), str(MAT_FRAG), str(out)], check=True)
            h = out.read_text()
        self.assertIn("kMaterialVertexSource", h)
        self.assertIn("kMaterialFragmentSource", h)
        self.assertIn("namespace AtomGlass", h)

        cmake = (GLASS / "CMakeLists.txt").read_text()
        self.assertIn("material_shader.py", cmake)
        self.assertIn("material.frag", cmake)
        self.assertIn("atom-material-shader.h", cmake)


class LiveModeTests(unittest.TestCase):
    def test_live_mode_loads_atom_native_only_when_live(self):
        lg = (ATOM / "LiquidGlass.qml").read_text()
        self.assertNotIn("import Atom.Native", lg)          # (CI's golden test loads it without Atom.Native)
        self.assertIn('source: "LiquidGlassLive.qml"', lg)
        self.assertRegex(lg, r"active: lg\.live")
        live = (ATOM / "LiquidGlassLive.qml").read_text()
        self.assertIn("import Atom.Native", live)
        self.assertIn("GlassShape", live)

    def test_live_shader_is_fresh_and_takes_the_default_vertex_stage(self):
        frag, qsb = ATOM / "liquid_glass_live.frag", ATOM / "liquid_glass_live.frag.qsb"
        self.assertTrue(qsb.exists())
        self.assertGreaterEqual(qsb.stat().st_mtime, frag.stat().st_mtime - 1.0)
        block = re.search(r"uniform buf \{(.*?)\};", frag.read_text(), re.S).group(1)
        self.assertEqual(re.findall(r"(\w+)\s+(\w+);", block), [("mat4", "qt_Matrix"), ("float", "qt_Opacity")])
        # Qt's default vertex stage is GLSL ES 100 only: the live fragment must have it too
        self.assertIn('qsb --glsl "100 es', frag.read_text())

    def test_owners_drop_their_kwin_blur_under_live_glass(self):
        sw = (ATOM / "SheetWindow.qml").read_text()
        self.assertIn("liveGlass: LiveGlass.available", sw)
        # KWin's blur goes only under obsidian (and Blur): never under liquid glass, live or not, nor a field
        self.assertRegex(sw, r"BlurBehind \{[^}]*sheet\.glassBlurs")
        glass = (ATOM / "Glass.qml").read_text()
        self.assertIn("readonly property bool obsidian: !fielded && !liquidCard", glass)
        self.assertIn("readonly property bool blurs: obsidian", glass)
        bar = (ATOM / "LiquidBar.qml").read_text()
        self.assertIn("LiveGlass.available", bar)
        self.assertRegex(bar, r"active: bar\.liquid && !bar\.live")


class InstallTests(unittest.TestCase):
    """build.sh installs the effect where KWin's drop-in points it, and where rice.py install/doctor look."""

    def test_one_place(self):
        import sys
        sys.path.insert(0, str(REPO))
        from atom import install
        build = (GLASS / "build.sh").read_text()
        self.assertIn('dest="${ATOM_PLUGIN_DEST:-$HOME/.local/lib/qt6/plugins}/kwin/effects/plugins"', build)
        self.assertIn('"$dest/atom_glass.so"', build)
        self.assertIn("Environment=QT_PLUGIN_PATH=%h/.local/lib/qt6/plugins\n", install.KWIN_DROPIN_TEXT)
        self.assertEqual(install.GLASS, install.HOME / ".local/lib/qt6/plugins/kwin/effects/plugins/atom_glass.so")
        self.assertEqual(install.KWIN_DROPIN.parent.name, "plasma-kwin_wayland.service.d")
        self.assertIn("Atom Desktop", install.KWIN_DROPIN_TEXT)     # (Plan.write's ours-marker)

    def test_kwin_version_of_a_build(self):
        import sys
        sys.path.insert(0, str(REPO))
        from atom import install
        with tempfile.TemporaryDirectory() as t:
            so = Path(t) / "atom_glass.so"
            so.write_bytes(b"\x7fELF..org.kde.kwin.EffectPluginFactory6.8.4\x00..")
            self.assertEqual(install.glass_built_for(so), "6.8.4")
            so.write_bytes(b"nothing here")
            self.assertIsNone(install.glass_built_for(so))
            self.assertIsNone(install.glass_built_for(Path(t) / "missing.so"))


if __name__ == "__main__":
    unittest.main()
