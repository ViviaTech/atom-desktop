"""Live liquid glass: KWin's atom_glass effect (pkg/atom-glass) and its client (Atom.Native's GlassShape).

The glass is defined once, in qml/Atom/liquid_glass.frag. pkg/atom-glass/glass_shader.py derives from it the
compositor's GLSL ES shader and the atom_glass_v1 record (the shader's inputs a client sends, in order), which
both the effect and Atom.Native build from. These tests hold the three together: the record follows the .frag,
the protocol's description says what it is, the KWin shader compiles as GLSL ES 3.00, and LiquidGlass's live
mode stays loadable where Atom.Native isn't (CI). The card app windows wear (src/card.h, a C++ port of
LiquidGlass.qml's card) sets every input, with LiquidGlass's own numbers. A big glass's frost, drawn ahead there
(src/frost.h), is as soft as the .frag's.
"""
import importlib.util
import json
import math
import os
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
MAT_FRAME = ATOM / "materials" / "frame.frag"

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
            for stage in ("glass.vert", "glass.frag", "pass.vert", "mips.frag", "frost.frag"):
                r = subprocess.run(["glslangValidator", str(Path(t) / stage)], capture_output=True, text=True)
                self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_pictures_read_upside_down(self):
        """KWin's copies keep GL's bottom-up rows: both picture reads go through ATOM_FLIP, nothing else."""
        for frag in (glass_shader.fragment(FRAG.read_text()), glass_shader.fragment(FRAG.read_text(), frost=True)):
            reads = re.findall(r"textureLod\((\w+), ([^,]+),", frag)
            self.assertEqual(sorted(t for t, _ in reads), ["aroundTex", "backTex"])
            self.assertTrue(all(at == "ATOM_FLIP(st)" for _, at in reads), reads)
            self.assertNotIn("layout(", frag)
            self.assertNotIn("uniform buf", frag)


class FrostTests(unittest.TestCase):
    """A big glass's frost is drawn ahead on a coarser grid in KWin (frost.h, frost.glsl) and has to look like the
    .frag's own 32 taps. tools/nested/test-glass-frost.sh looks at the result."""

    def test_only_the_reading_differs(self):
        glass, frost = (glass_shader.fragment(FRAG.read_text(), frost=f) for f in (False, True))
        # the same functions in both, up to the main(): the frost bends what it gathers as the glass does
        self.assertEqual(glass[:glass.index("\nvoid main() {")].rstrip(), frost[:frost.index("uniform int atomStage;")].rstrip())
        self.assertIn("toUv(center + t + bend)", frost[frost.index("uniform int atomStage;"):])
        self.assertIn("frostRead(p).rgb : frosted(p, sigma)", glass)      # (a small glass is tapped as in Qt)
        self.assertIn("return frostedRadial(q, dq, sigma);", FRAG.read_text())

    @unittest.skipUnless(shutil.which("g++"), "needs g++")
    def test_as_soft_as_the_taps(self):
        src = FRAG.read_text()
        for way in ("sqrt(f / 32.0) * 2.5 * sigma", "exp(-0.5 * r * r / (sigma * sigma))", "log2(sigma * 0.8 * unit * dpr) - 0.5"):
            self.assertEqual(src.count(way), 2, way)        # (what `taps` below works out)
        sigmas = [0.3 + 0.1 * i for i in range(600)]        # device px: frost 0..24, on screens up to 2.5x
        with tempfile.TemporaryDirectory() as t:
            t = Path(t)
            (t / "frost.cpp").write_text("""
#include "frost.h"
#include <cstdio>
#include <cstdlib>
int main(int argc, char **argv) {
    for (int i = 1; i < argc; ++i) {
        const auto p = AtomGlass::frostPlan(atof(argv[i]), 1e6);
        std::printf("%d %d %.9g %.9g\\n", p.level, p.reach, p.sigma, AtomGlass::sampledVariance(p.sigma, p.reach));
    }
    std::printf("%d %d\\n", AtomGlass::frostPlan(0, 1e6).level, AtomGlass::frostPlan(8, 200 * 200).level);
}
""")
            built = subprocess.run(["g++", "-std=c++20", "-Wall", "-Werror", "-I", str(GLASS / "src"), "-o", str(t / "frost"),
                                    str(t / "frost.cpp")], capture_output=True, text=True)
            self.assertEqual(built.returncode, 0, built.stderr)
            *plans, none = subprocess.run([str(t / "frost"), *map(str, sigmas)], capture_output=True, text=True,
                                          check=True).stdout.splitlines()
        self.assertEqual(none, "-1 -1")         # no frost, or a small glass: nothing drawn ahead
        for s, plan in zip(sigmas, plans):
            level, reach, sigma, blur = (f(v) for f, v in zip((int, int, float, float), plan.split()))
            taps = [2.5 * s * math.sqrt((i + 0.5) / 32) for i in range(32)]
            shares = [math.exp(-0.5 * (r / s) ** 2) for r in taps]
            mip = max(0.8 * s / math.sqrt(2), 1.0)      # (its box, and reading between its texels)
            want = sum(w * r * r / 2 for w, r in zip(shares, taps)) / sum(shares) + mip ** 2 / 4 - 1 / 12
            texel = 2 ** level
            half = texel / 2                            # gathered 1 2 1 half a texel apart, from the mip that size
            gather = 0 if level == 0 else 0.75 if level == 1 else half ** 2 / 2 + half ** 2 / 6 + (half ** 2 - 1) / 12
            got = gather + blur * texel ** 2 + (texel ** 2 / 6 + 1 / 12 if level else 0)
            self.assertAlmostEqual(math.sqrt(got / want), 1, delta=0.02, msg=f"{s:.1f} px: {plan}")
            # wide enough on its grid not to show it, and the taps reach as far as it does
            self.assertTrue(level == 0 or sigma > 1.0, f"{s:.1f} px: {plan}")
            self.assertTrue(reach % 2 == 0 and reach >= 2 * math.sqrt(blur), f"{s:.1f} px: {plan}")
            self.assertLessEqual(reach, 8, f"{s:.1f} px: {plan}")


class ScreenColourTests(unittest.TestCase):
    """The glass and the materials are sRGB inside; the screen's own colours (HDR, dimmed, wide) come in and go out
    through pkg/atom-glass/screen.glsl. tools/nested/test-glass-colours.sh looks at the result."""

    def test_the_glass_converts_every_picture_and_its_result(self):
        frag = glass_shader.fragment(FRAG.read_text())
        self.assertIn((GLASS / "screen.glsl").read_text(), frag)
        self.assertNotIn("vec3 fromScreen(vec3 c) { return c; }", frag)
        main = frag[frag.index("void main()"):]
        self.assertEqual(main.count("glass = fromScreen(glass);"), 2)       # the two bends; tinted glass reads nothing
        self.assertIn("seenCol = fromScreen(seenCol);", main)
        self.assertIn("under = fromScreen(under);", main)
        self.assertIn("vec4(toScreen(glass), 1.0)", main)
        # where a picture is empty, the page's colour fills it as the screen stores it
        self.assertEqual(frag.count("(1.0 - c.a) * atomPage"), 2)

    def test_every_material_converts_its_result(self):
        self.assertIn((GLASS / "screen.glsl").read_text(), material_shader.TAIL)
        self.assertIn("toScreen(", material_shader.TAIL[material_shader.TAIL.index("void main()"):])
        src = (GLASS / "src" / "material.cpp").read_text()
        # the ones people add too: they go through the same place
        self.assertIn("QByteArray(kMaterialLead) + fragment + kMaterialTail", src)
        self.assertIn("prog->screen.set(", src)

    def test_the_picture_behind_holds_what_the_frame_does(self):
        """KWin's GLTexture::allocate makes 8-bit textures whatever it's asked for."""
        src = (GLASS / "src" / "glasseffect.cpp").read_text()
        self.assertIn("pictureFormat(renderTarget)", src)
        self.assertNotIn("GLTexture::allocate", src)
        self.assertIn("glTexStorage2D(GL_TEXTURE_2D, levels, format,", (GLASS / "src" / "screen.cpp").read_text())


class MaterialShaderTests(unittest.TestCase):
    """Window material underlays: each built-in material (qml/Atom/materials/<id>/, in Atom's frame) compiled into
    the effect by pkg/atom-glass/material_shader.py; the ones people add are the same GLSL, read at runtime."""

    def test_keeps_every_uniform_of_the_frame(self):
        src = MAT_FRAME.read_text()
        block = re.search(r"uniform\s+buf\s*\{(.*?)\};", src, re.S).group(1)
        members = re.findall(r"^\s*(float|vec2|vec3|vec4|mat4)\s+(\w+)\s*;", block, re.M)
        frags = material_shader.fragments()
        self.assertEqual(list(frags), ["solid", "satin", "aurora", "matte", "clear", "none"])
        for mid, frag in frags.items():
            with self.subTest(material=mid):
                self.assertNotIn("layout(", frag)
                self.assertNotIn("uniform buf", frag)
                for typ, name in members:
                    if name == "qt_Matrix":
                        self.assertNotIn("uniform mat4 qt_Matrix;", frag)
                    else:
                        self.assertIn(f"uniform {typ} {name};", frag)
        # built-in materials no longer depend on static wallpaper pictures (user wallpaper plugins still declare them)
        for mid in ("solid", "satin", "aurora", "matte", "clear", "none"):
            self.assertNotIn("sampler2D", frags[mid], mid)
        self.assertIn("uniform mat4 modelViewProjectionMatrix;", material_shader.VERTEX)

    @unittest.skipUnless(shutil.which("glslangValidator"), "needs glslangValidator (glslang)")
    def test_kwin_material_shaders_are_valid_glsl(self):
        with tempfile.TemporaryDirectory() as t:
            subprocess.run(["python3", str(GLASS / "material_shader.py"), "--glsl", t], check=True)
            stages = ["material.vert"] + [f"{mid}.frag" for mid in material_shader.fragments()]
            for stage in stages:
                r = subprocess.run(["glslangValidator", str(Path(t) / stage)], capture_output=True, text=True)
                self.assertEqual(r.returncode, 0, stage + ": " + r.stdout + r.stderr)
            # Also validate against desktop GLSL 1.40 / 3.30 core (KWin core profile)
            for ver in ("#version 140\n", "#version 330 core\n"):
                for stage in stages:
                    body = (Path(t) / stage).read_text().removeprefix(material_shader.KWIN_PREAMBLE)
                    out = Path(t) / f"desktop_{stage}"
                    out.write_text(ver + body)
                    r = subprocess.run(["glslangValidator", str(out)], capture_output=True, text=True)
                    self.assertEqual(r.returncode, 0, f"{ver.strip()} {stage}: {r.stdout}{r.stderr}")

    def test_header_and_cmake_generate_material_shader(self):
        with tempfile.TemporaryDirectory() as t:
            out = Path(t) / "atom-material-shader.h"
            subprocess.run(["python3", str(GLASS / "material_shader.py"), str(out)], check=True)
            h = out.read_text()
        self.assertIn("kMaterialVertexSource", h)
        self.assertIn("kBuiltinMaterials", h)
        self.assertEqual(re.findall(r'^    \{"(\w+)", R"', h, re.M), list(material_shader.fragments()))
        self.assertIn("namespace AtomGlass", h)

        cmake = (GLASS / "CMakeLists.txt").read_text()
        self.assertIn("material_shader.py", cmake)
        self.assertIn("qml/Atom/materials", cmake)
        self.assertIn("frame.frag", cmake)
        self.assertIn("material_kit.py", cmake)
        self.assertIn("atom-material-shader.h", cmake)

    def test_effect_reads_what_the_contract_names(self):
        """material.cpp takes a material someone added from the contract's `shader` (compiled at runtime, failing to
        nothing), the built-ins by id (or an older contract's mode), and the two pictures by name."""
        src = (GLASS / "src" / "material.cpp").read_text()
        for key in ('"shader"', '"material"', '"frost"', '"wallpaper"', '"params"', '"picture"'):
            self.assertIn(f"QStringLiteral({key})", src)
        self.assertIn("generateCustomShader", src)
        self.assertIn("kMaxShaderBytes", src)
        self.assertIn("modelViewProjectionMatrix", src)     # (a shader that didn't link has none: dropped)


class MaterialPictureTests(unittest.TestCase):
    """A material's picture never loads inside KWin's paint (src/material.cpp): a 4K decode and upload there held one
    frame for ~80 ms on every screen. tools/nested/test-material-decode.sh measures it in a nested KWin; these hold
    the shape of the code that keeps it so."""

    SRC = (GLASS / "src" / "material.cpp").read_text()

    def body(self, name):
        m = re.search(rf"^[^\n]*MaterialUnderlay::{re.escape(name)}\(.*?^\}}", self.SRC, re.S | re.M)
        self.assertIsNotNone(m, name)
        return m.group(0)

    def test_the_paint_path_never_decodes_or_uploads(self):
        for fn in ("paint", "drawLayer", "picturesFor", "pictureFor", "readyPicture", "prepareFrame", "repaintFades"):
            b = self.body(fn)
            for bad in ("QImageReader", "GLTexture::upload", "GLTexture::allocate", "->update(", "convertTo", ".read("):
                self.assertNotIn(bad, b, f"{fn} does {bad}")

    def test_decodes_on_a_worker_and_uploads_in_steps(self):
        self.assertIn("m_decoders.start(", self.body("pictureFor"))
        decode = re.search(r"^void decodePicture\(.*?^\}", self.SRC, re.S | re.M).group(0)
        self.assertIn("QImageReader", decode)
        self.assertEqual(self.SRC.count("QImageReader reader"), 1)      # nowhere else
        step = self.body("uploadStep")
        self.assertIn("->update(", step)
        self.assertIn("kUploadStepBytes", step)
        self.assertIn("warm(", step)        # the driver takes a new texture in between frames, not at the first paint
        self.assertIn("m_uploadTimer.setInterval(kUploadStepMs)", self.SRC)

    def test_one_place_picks_the_texture_format(self):
        # (an HDR path would start there)
        code = re.sub(r"//[^\n]*", "", self.SRC)
        self.assertEqual(len(re.findall(r"\buploadFormat\(", code)), 2)     # its definition and the decode's call
        self.assertIn("uploadFormat(", re.search(r"^void decodePicture\(.*?^\}", self.SRC, re.S | re.M).group(0))

    def test_teardown_waits_for_decodes_in_flight(self):
        d = self.body("~MaterialUnderlay")
        self.assertIn("cancelled = true", d)
        self.assertLess(d.index("waitForDone"), d.index("m_pictures.clear()"))

    def test_late_decodes_are_ignored(self):
        self.assertIn("it->second.job != job", self.body("pictureDecoded"))
        self.assertIn("cancelled = true", self.body("evictUnused"))

    def test_shaders_build_between_frames(self):
        """A material's shader compiles when the contract is read, never in a paint, and what it samples says which
        pictures it reads (a contract may name a picture a material never reads)."""
        self.assertNotIn("programFor(", self.body("paint"))
        self.assertIn("programOf(", self.body("paint"))
        self.assertIn("programFor(", self.body("reload"))
        self.assertIn("frostTex >= 0", self.body("reload"))
        self.assertIn("generateCustomShader", self.body("programFor"))

    def test_keeps_the_old_picture_until_the_new_one_is_ready(self):
        """A new material waits on top of what the output shows, unseen, until its pictures are up (or failed)."""
        self.assertIn("picturesSettled(top.mat)", self.body("updateFades"))
        self.assertLess(self.body("updateFades").index("picturesSettled"), self.body("updateFades").index("begin("))
        self.assertIn("if (!layer.started)", self.body("paint"))
        self.assertIn("settlePictures", self.body("uploadStep"))
        self.assertIn("updateFades()", self.body("settlePictures"))


class MaterialFadeTests(unittest.TestCase):
    """A screen's material fades to a new one as Plasma's image wallpaper fades to a new picture (src/material.cpp,
    the contract's `fade` from atom/kde.py). tools/nested/test-material-fade.sh measures it in a nested KWin; these
    hold the shape of the code."""

    SRC = (GLASS / "src" / "material.cpp").read_text()
    HDR = (GLASS / "src" / "material.h").read_text()
    EFFECT = (GLASS / "src" / "glasseffect.cpp").read_text()

    def body(self, name, src=None):
        src = src or self.SRC
        m = re.search(rf"^[^\n]*::{re.escape(name)}\(.*?^\}}", src, re.S | re.M)
        self.assertIsNotNone(m, name)
        return m.group(0)

    def test_every_material_fades_the_same_way(self):
        """The fade is the pipeline's, not each material's: each layer is drawn with its own shader and pictures at
        its share (no material's GLSL changes, yours included)."""
        paint = self.body("paint")
        self.assertIn("drawLayer(geo, stack[i].mat", paint)
        self.assertIn("programOf(mat.program)", self.body("drawLayer"))
        self.assertIn("setUniform(prog->opacity, opacity)", self.body("drawLayer"))
        self.assertNotIn("fade", (REPO / "qml/Atom/materials/frame.frag").read_text().lower())

    def test_duration_and_curve_come_from_the_contract_and_kwins_speed(self):
        self.assertIn('QStringLiteral("fade")', self.SRC)
        self.assertIn("QMetaEnum::fromType<QEasingCurve::Type>()", self.SRC)
        self.assertIn("Effect::animationTime(std::chrono::milliseconds(m_fadeMs))", self.body("begin"))
        self.assertNotRegex(self.body("begin"), r"milliseconds\(\d")      # never a length of its own

    def test_a_change_mid_fade_starts_from_what_is_on_screen(self):
        r = self.body("retarget")
        self.assertIn("freeze(stack.back(), now)", r)       # the fading layer stops where it is
        self.assertIn("kMaxLayers", r)                      # bounded: a fourth waits for the third to end
        self.assertIn("stack.pop_back()", r)                # a layer not seen yet just goes
        self.assertIn("resume(stack.back(), now)", r)
        self.assertIn("retarget(name, false)", self.body("updateFades"))

    def test_repaints_only_while_fading_and_only_there(self):
        self.assertIn("m_gpu->material->fading()", self.body("postPaintScreen", self.EFFECT))
        rf = self.body("repaintFades")
        self.assertIn("shouldPaint(w)", rf)
        self.assertIn(".back().running", rf)
        self.assertNotIn("addRepaintFull", rf)
        self.assertIn("m_running > 0", self.HDR)

    def test_layers_under_a_finished_fade_and_their_pictures_go(self):
        u = self.body("updateFades")
        self.assertIn("stack.erase(stack.begin(), stack.end() - 1)", u)
        self.assertIn("evictUnused()", u)
        self.assertIn("for (const Layer &layer : stack)", self.body("evictUnused"))
        self.assertIn("m_fadeTimer", self.body("scheduleFadeEnd"))

    def test_the_fade_clock_is_the_frames(self):
        self.assertIn("targetPageflipTime()", self.body("prepareFrame"))
        self.assertIn("progressAt(layer, m_frameTime)", self.body("paint"))


class LiveModeTests(unittest.TestCase):
    def test_live_mode_loads_atom_native_only_when_live(self):
        lg = (ATOM / "LiquidGlass.qml").read_text()
        self.assertNotIn("import Atom.Native", lg)          # (CI's golden test loads it without Atom.Native)
        self.assertIn('source: "LiquidGlassLive.qml"', lg)
        self.assertRegex(lg, r"active: lg\.live")
        live = (ATOM / "LiquidGlassLive.qml").read_text()
        self.assertIn("import Atom.Native", live)
        self.assertIn("GlassShape", live)

    def test_live_shader_is_fresh_and_links_with_the_others_vertex_stage(self):
        frag, qsb = ATOM / "liquid_glass_live.frag", ATOM / "liquid_glass_live.frag.qsb"
        self.assertTrue(qsb.exists())
        self.assertGreaterEqual(qsb.stat().st_mtime, frag.stat().st_mtime - 1.0)
        # the two stages load one after the other: whichever is there first, the pair has to link (the same GLSL versions, no block of its own)
        built = lambda f: re.search(r'qsb --glsl "([^"]+)"', (ATOM / f).read_text()).group(1)
        self.assertEqual(built("liquid_glass_live.frag"), built("liquid_glass.vert"))
        self.assertNotIn("uniform", re.sub(r"//.*", "", frag.read_text()))
        self.assertEqual(re.findall(r"vertexShader: (.*)", (ATOM / "LiquidGlass.qml").read_text()), ['Qt.resolvedUrl("liquid_glass.vert.qsb")'])

    def test_owners_drop_their_kwin_blur_under_live_glass(self):
        sw = (ATOM / "SheetWindow.qml").read_text()
        # (not on a screen whose desktop the Customize page has in its picture: that draws the glass itself)
        self.assertIn("liveGlass: Shell.liveGlass(win.screenName)", sw)
        self.assertRegex((ATOM / "Shell.qml").read_text(), r"function liveGlass\(screenName\) \{ return LiveGlass\.available &&")
        # KWin's blur goes only under obsidian (and Blur): never under liquid glass, live or not, nor a field
        self.assertRegex(sw, r"WindowBlur \{[^}]*sheet\.glassBlurs")
        glass = (ATOM / "Glass.qml").read_text()
        self.assertIn("readonly property bool obsidian: !fielded && !liquidCard", glass)
        self.assertIn("readonly property bool blurs: obsidian", glass)
        bar = (ATOM.parent / "AtomBar/GlassStyle.qml").read_text()      # (what every built-in bar style draws with)
        self.assertIn("style.liquid && Shell.liveGlass(", bar)
        self.assertRegex(bar, r"active: style\.liquid && !style\.live")


def card_calls():
    """card.h's set("name", {values}) calls: {name: number of values}."""
    src = (GLASS / "src" / "card.h").read_text()
    out = {}
    for m in re.finditer(r'set\("(\w+)",\s*\{', src):
        depth, i, commas = 1, m.end(), 0
        while depth:
            ch = src[i]
            depth += ch in "({" and 1 or ch in ")}" and -1 or 0
            commas += ch == "," and depth == 1
            i += 1
        out[m.group(1)] = commas + 1
    return out


class CardTests(unittest.TestCase):
    """Liquid glass windows: KWin works out the card's inputs itself (card.h), for each window's size."""

    def test_card_sets_every_record_field(self):
        members, _ = glass_shader.block(FRAG.read_text())
        record = dict(glass_shader.record(members))
        self.assertEqual(card_calls(), record)

    @unittest.skipUnless(shutil.which("g++") and shutil.which("qml6"), "needs g++ and qml6")
    def test_card_matches_liquidglass_qml(self):
        """The same card and pane in LiquidGlass.qml and card.h: every input equal, for a few windows."""
        cases = [  # width, height, radius, dark, viewport w, h, material
            (720, 640, 14, 1, 1600, 900, "glass"),
            (720, 640, 14, 0, 1600, 900, "glass"),
            (1920, 1046, 0, 1, 1920, 1080, "glass"),
            (200, 43, 14, 1, 2226, 1252, "glass"),   # taskbar island scale
            (720, 640, 14, 1, 1600, 900, "pane"),
            (720, 640, 14, 0, 1600, 900, "pane"),
            (1920, 1046, 0, 1, 1920, 1080, "pane"),
            (720, 640, 14, 1, 1600, 900, "card"),
            (300, 120, 14, 0, 2226, 1252, "card"),
            (40, 30, 14, 1, 1600, 900, "card"),   # a pill (radius past its half height)
            (720, 640, 14, 1, 1600, 900, "card", "#204060", 0.4, 12),     # a place's own colour, amount and frost
            (720, 640, 14, 0, 1600, 900, "glass", "#e0c080", 0, 0),
        ]
        with tempfile.TemporaryDirectory() as tmp:
            t = Path(tmp)
            (t / "card.cpp").write_text("""
#include "card.h"
#include <cstdio>
#include <cstdlib>
#include <string>
int main(int argc, char **argv) {
    AtomGlass::Card c;
    c.width = atof(argv[1]); c.height = atof(argv[2]); c.radius = atof(argv[3]); c.dark = atoi(argv[4]);
    c.viewportWidth = atof(argv[5]); c.viewportHeight = atof(argv[6]);
    c.glass = argv[7][0] == 'g';
    c.pane = argv[7][0] == 'p';
    if (argc > 8) {
        c.coloured = true;
        for (int i = 0; i < 3; ++i) c.colour[i] = strtol(std::string(argv[8] + 1 + 2 * i, 2).c_str(), nullptr, 16) / 255.0;
        c.amount = atof(argv[9]); c.frost = atof(argv[10]);
    }
    std::printf("{");
    bool first = true;
    for (const auto &[k, v] : AtomGlass::cardValues(c)) {
        std::printf("%s\\"%s\\": [", first ? "" : ", ", k.c_str());
        for (size_t i = 0; i < v.size(); ++i) std::printf("%s%.9g", i ? ", " : "", v[i]);
        std::printf("]");
        first = false;
    }
    std::printf("}\\n");
}
""")
            built = subprocess.run(["g++", "-std=c++20", "-I", str(GLASS / "src"), "-o", str(t / "card"), str(t / "card.cpp")],
                                   capture_output=True, text=True)
            self.assertEqual(built.returncode, 0, built.stderr)
            members, _ = glass_shader.block(FRAG.read_text())
            names = [n for n, _ in glass_shader.record(members)]
            for f in (ATOM / "LiquidGlass.qml", ATOM / "liquid_glass.frag.qsb", ATOM / "liquid_glass.vert.qsb"):
                shutil.copy(f, t / f.name)
            env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_FORCE_STDERR_LOGGING="1", QT_SCALE_FACTOR="1")
            for w, h, r, dark, vw, vh, material, *own in cases:
                with self.subTest(card=(w, h, r, dark, material)):
                    (t / "scene.qml").write_text("""
import QtQuick
Item {
    width: 10; height: 10
    LiquidGlass {
        id: g
        material: "%s"
        width: %s; height: %s; radius: %s; dark: %s
        viewport: Qt.size(%s, %s)
        %s
    }
    function flat(v) {
        if (typeof v === "number") return [v]
        if (v.w !== undefined) return [v.x, v.y, v.z, v.w]
        if (v.width !== undefined) return [v.width, v.height]
        if (v.z !== undefined) return [v.x, v.y, v.z]
        return [v.x, v.y]
    }
    Component.onCompleted: {
        const out = {}
        for (const k of %s) out[k] = flat(g[k])
        console.warn("CARD " + JSON.stringify(out))
        Qt.quit()
    }
}
""" % (material, w, h, r, "true" if dark else "false", vw, vh,
       'tintColor: "%s"; tintAmount: %s; frost: %s' % tuple(own) if own else "", json.dumps(names)))
                    q = subprocess.run(["qml6", str(t / "scene.qml")], env=env, capture_output=True, text=True, timeout=60)
                    line = next((l for l in q.stderr.splitlines() if "CARD " in l), None)
                    self.assertIsNotNone(line, q.stderr)
                    want = json.loads(line.split("CARD ", 1)[1])
                    c = subprocess.run([str(t / "card"), *map(str, (w, h, r, dark, vw, vh, material, *own))],
                                       capture_output=True, text=True, check=True)
                    got = json.loads(c.stdout)
                    self.assertEqual(sorted(got), sorted(want))
                    for k in names:
                        for a, b in zip(got[k], want[k]):
                            self.assertAlmostEqual(a, b, delta=1e-4 * max(1.0, abs(b)), msg=k)

    @unittest.skipUnless(shutil.which("g++"), "needs g++")
    def test_fill_card_uniforms_matches_card_values_zero_alloc(self):
        """fillCardUniforms() writes every kFields entry bit-for-bit identical to cardValues() with 0 heap allocs."""
        with tempfile.TemporaryDirectory() as tmp:
            t = Path(tmp)
            subprocess.run(["python3", str(GLASS / "glass_shader.py"), str(FRAG), str(t / "atom-glass-shader.h")], check=True)
            (t / "check.cpp").write_text("""
#include "atom-glass-shader.h"
#include "card.h"
#include <array>
#include <atomic>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <new>

static std::atomic<size_t> g_allocs{0};
void *operator new(std::size_t n) {
    g_allocs.fetch_add(1, std::memory_order_relaxed);
    if (void *p = std::malloc(n)) return p;
    throw std::bad_alloc();
}
void operator delete(void *p) noexcept { std::free(p); }
void operator delete(void *p, std::size_t) noexcept { std::free(p); }

static int verify(const AtomGlass::Card &c, const char *label) {
    constexpr int kUniforms = AtomGlass::kStride - AtomGlass::kRecordLead;
    std::array<float, kUniforms> fast{};
    int matched = 0;
    const size_t before = g_allocs.load(std::memory_order_relaxed);
    const int wrote = AtomGlass::fillCardUniforms(c, AtomGlass::kFields, fast.data(), kUniforms, &matched);
    const size_t used = g_allocs.load(std::memory_order_relaxed) - before;
    if (used != 0) {
        std::fprintf(stderr, "%s: expected 0 allocs, got %zu\\n", label, used);
        return 1;
    }
    if (wrote != kUniforms || matched != int(std::size(AtomGlass::kFields))) {
        std::fprintf(stderr, "%s: wrote=%d/%d matched=%d/%zu\\n", label, wrote, kUniforms, matched, std::size(AtomGlass::kFields));
        return 2;
    }
    const auto map = AtomGlass::cardValues(c);
    int at = 0;
    for (const AtomGlass::Field &f : AtomGlass::kFields) {
        const auto it = map.find(f.name);
        if (it == map.end() || int(it->second.size()) != f.floats) {
            std::fprintf(stderr, "%s: missing field %s in cardValues\\n", label, f.name);
            return 3;
        }
        for (int i = 0; i < f.floats; ++i) {
            if (std::memcmp(&fast[at + i], &it->second[i], sizeof(float)) != 0) {
                std::fprintf(stderr, "%s: field %s[%d] mismatch: %.9g vs %.9g\\n",
                             label, f.name, i, fast[at + i], it->second[i]);
                return 4;
            }
        }
        at += f.floats;
    }
    // Also verify out-of-order fields fallback matches bit-for-bit.
    std::array<AtomGlass::Field, std::size(AtomGlass::kFields)> reversed{};
    const size_t n = std::size(AtomGlass::kFields);
    for (size_t i = 0; i < n; ++i) {
        reversed[i] = AtomGlass::kFields[n - 1 - i];
    }
    std::array<float, kUniforms> revOut{};
    int revMatched = 0;
    const size_t beforeRev = g_allocs.load(std::memory_order_relaxed);
    AtomGlass::fillCardUniforms(c, reversed, revOut.data(), kUniforms, &revMatched);
    if (g_allocs.load(std::memory_order_relaxed) != beforeRev || revMatched != int(n)) {
        std::fprintf(stderr, "%s: reversed fallback failed\\n", label);
        return 5;
    }
    int rat = 0;
    for (const AtomGlass::Field &f : reversed) {
        const auto &v = map.at(f.name);
        for (int i = 0; i < f.floats; ++i) {
            if (std::memcmp(&revOut[rat + i], &v[i], sizeof(float)) != 0) {
                std::fprintf(stderr, "%s: reversed field %s[%d] mismatch\\n", label, f.name, i);
                return 6;
            }
        }
        rat += f.floats;
    }
    return 0;
}

int main() {
    AtomGlass::Card c1; c1.width = 720; c1.height = 640; c1.radius = 14; c1.dark = true;
    if (int rc = verify(c1, "card-dark")) return rc;
    AtomGlass::Card c2 = c1; c2.dark = false; c2.pane = true;
    if (int rc = verify(c2, "pane-light")) return rc;
    AtomGlass::Card c3 = c1; c3.glass = true; c3.width = 200; c3.height = 43;
    if (int rc = verify(c3, "glass-island")) return rc;
    AtomGlass::Card c4 = c1; c4.clear = true; c4.radius = 0;
    if (int rc = verify(c4, "clear")) return rc;
    AtomGlass::Card c5 = c1; c5.width = 40; c5.height = 30; c5.coloured = true;
    c5.colour[0] = 0.2; c5.colour[1] = 0.4; c5.colour[2] = 0.6; c5.amount = 0.45; c5.frost = 11.0;
    c5.hueR = 0.8; c5.hueG = 0.3; c5.hueB = 0.1; c5.hueAlpha = 0.35;
    if (int rc = verify(c5, "coloured-hue-pill")) return rc;
    return 0;
}
""")
            built = subprocess.run(["g++", "-O2", "-std=c++20", "-Wall", "-Werror",
                                    "-I", str(t), "-I", str(GLASS / "src"),
                                    "-o", str(t / "check"), str(t / "check.cpp")],
                                   capture_output=True, text=True)
            self.assertEqual(built.returncode, 0, built.stderr)
            run = subprocess.run([str(t / "check")], capture_output=True, text=True)
            self.assertEqual(run.returncode, 0, run.stderr)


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
