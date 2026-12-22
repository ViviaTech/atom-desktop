"""Materials as plugins: the format, checking one, and building it for Qt and for KWin.

A material (what Atom's surfaces are made of: atom/materials.py) is a folder:

    <id>/material.json   its manifest: name, description, author, kind, inputs, parameters, how surfaces veil it
    <id>/material.glsl   ONE function, `vec4 atomMaterial(AtomMaterial m)`: the colour of its field at a point of
                         the screen

The contract is qml/Atom/materials/README.md. Atom's frame (qml/Atom/materials/frame.frag) puts the function
inside the shader every surface runs (the shape, the veil, the grain, the light along the top, the rim). One
material, two builds:
  Qt    a .qsb per material (Qt's qsb), which Atom Material (qml/Atom/Material.qml) loads
  KWin  plain GLSL (fragment stage) for the atom_glass effect's window underlay (pkg/atom-glass/src/material.cpp)

Built-in materials live in qml/Atom/materials/<id>/; their .qsb files are committed beside them (and builtin.js,
their manifests for QML), and the effect compiles their GLSL in at build time (pkg/atom-glass/material_shader.py).
Rebuild them after editing one, or the frame: `python3 -m atom.material_kit build` (tests/test_materials.py says
when they're stale).

Yours live in ~/.config/atom-plasma/materials/<id>/ (`rice.py material add PATH` checks one and copies it there).
Their builds go to ~/.local/state/rice/materials/<id>/ (named by a hash of what was built, so a new build is a
new file and nothing keeps an old one), and ~/.local/state/rice/materials.json lists them for the shell (Atom
Prefs.materialInfo) with the frame they were built against: built against another frame, a material is left
out until `rice.py material sync` (run by every re-theme and pick) rebuilds it.

Failure safety: `add` refuses a material that doesn't build with qsb or doesn't compile as KWin's GLSL (ES 3.00
and desktop 1.40, with glslangValidator when it's there), and one whose GLSL breaks the rules a compositor needs
(bounded loops, no texture reads of its own, no constant arrays: NVIDIA rejects them). At runtime a shader that
still fails draws nothing: Atom Material hides itself, KWin's effect draws no underlay (and logs why, once).
"""
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from . import util
from .util import HOME, ROOT, STATE

FORMAT = 1                  # material.json "format"
KIT = 1                     # how a material goes into the frame: bump when that changes (it rebuilds every one)
BUILTIN_DIR = ROOT / "qml/Atom/materials"
FRAME = BUILTIN_DIR / "frame.frag"
BUILTIN_JS = BUILTIN_DIR / "builtin.js"
USER_DIR = HOME / ".config/atom-plasma/materials"
BUILD_DIR = STATE / "materials"
REGISTRY = STATE / "materials.json"
REGISTRY_FORMAT = 1

# the built-in materials in the order the Theme page shows them (liquid isn't one of these: Liquid glass is
# LiquidGlass, its own shader; atom/materials.py places it among them)
ORDER = ("solid", "satin", "aurora", "matte", "clear", "none")
ID = re.compile(r"^[a-z][a-z0-9-]{0,31}$")
# ids `rice.py material` keeps for itself, and the materials that aren't plugins
RESERVED = {"add", "list", "remove", "set", "check", "sync", "build", "modifier", "liquid", "noise", "veil", "all"}
KINDS = ("opaque", "wallpaper", "live", "transparent")
INPUTS = ("palette", "frost", "wallpaper", "time")
MAX_PARAMS = 4
MAX_STEPS = 100             # a parameter's steps, at most
PARAM_SLOTS = "xyzw"
MAX_GLSL = 64 * 1024
MAX_LOOP = 64               # a loop's iterations, at most
QSB = os.environ.get("ATOM_QSB") or "/usr/lib/qt6/bin/qsb"
QSB_ARGS = ["--glsl", "100 es,120,150", "--hlsl", "50", "--msl", "12"]
SIGNATURE = re.compile(r"\bvec4\s+atomMaterial\s*\(\s*(?:in\s+)?(?:const\s+)?AtomMaterial\s+\w+\s*\)\s*\{")
STRUCT_FIELDS = {"uv", "pos", "screen", "dpr", "light", "time", "ripple", "base", "high", "primary", "secondary",
                 "tertiary"}
API = {"atomMaterial", "AtomMaterial", "atomFrost", "atomWallpaper", "atomHash"}
# GLSL's reserved words (a parameter can't be named like one)
GLSL_WORDS = set("""attribute const uniform varying buffer shared coherent volatile restrict readonly writeonly
layout centroid flat smooth noperspective patch sample break continue do for while switch case default if else
subroutine in out inout float double int void bool true false invariant precise discard return mat2 mat3 mat4
dmat2 dmat3 dmat4 vec2 vec3 vec4 ivec2 ivec3 ivec4 bvec2 bvec3 bvec4 dvec2 dvec3 dvec4 uint uvec2 uvec3 uvec4
lowp mediump highp precision sampler2D sampler3D samplerCube struct common partition active asm class union enum
typedef template this resource goto inline noinline public static extern external interface long short half
fixed unsigned superp input output filter sizeof cast namespace using""".split())

# KWin compiles the effect's shaders with its own first lines: what they are on a GLSL 3 context (glslangValidator
# checks the KWin build against these, and against desktop GLSL 1.40)
KWIN_PREAMBLE = ("#version 300 es\n#extension GL_OES_EGL_image_external : require\n"
                 "precision highp float;\nprecision highp sampler2D;\nprecision highp sampler3D;\n")
KWIN_VERTEX = """\
// Generated by atom/material_kit.py: Atom's surface materials, vertex stage (KWin).
uniform mat4 modelViewProjectionMatrix;
in vec2 position;
in vec2 texcoord;
out vec2 qt_TexCoord0;
void main() {
    qt_TexCoord0 = texcoord;
    gl_Position = modelViewProjectionMatrix * vec4(position, 0.0, 1.0);
}
"""


class MaterialError(ValueError):
    """A material that can't be used, and why (one line a person can act on)."""


# ------------------------------------------------------------------------------------------- reading one
def _split_single(path):
    """A single .glsl file with its manifest in a leading `/* material.json ... */` comment: (manifest, glsl)."""
    text = path.read_text()
    m = re.match(r"\s*/\*\s*material\.json\s*\n(.*?)\*/", text, re.S)
    if not m:
        raise MaterialError(f"{path.name}: a material in one file starts with its manifest in a "
                            "/* material.json ... */ comment")
    try:
        man = json.loads(m.group(1))
    except ValueError as e:
        raise MaterialError(f"{path.name}: its material.json comment isn't JSON: {e}") from None
    return man, text[m.end():]


def read(src):
    """The material at `src` (a folder with material.json and material.glsl, or one .glsl file with the manifest
    in its first comment), checked: {id, manifest, glsl, source}. Raises MaterialError."""
    src = Path(src).expanduser()
    if src.is_dir():
        mf, gf = src / "material.json", src / "material.glsl"
        if not mf.is_file() or not gf.is_file():
            raise MaterialError(f"{src}: a material folder holds material.json and material.glsl")
        try:
            man = json.loads(mf.read_text())
        except ValueError as e:
            raise MaterialError(f"{mf}: not JSON: {e}") from None
        glsl, default_id = gf.read_text(), src.name
    elif src.is_file() and src.suffix == ".glsl":
        man, glsl = _split_single(src)
        default_id = src.stem
    else:
        raise MaterialError(f"{src}: not a material (a folder, or a .glsl file with its manifest)")
    if not isinstance(man, dict):
        raise MaterialError("material.json must be an object")
    mid = str(man.get("id") or default_id)
    man = manifest(man, mid)
    lint(glsl, man)
    return {"id": mid, "manifest": man, "glsl": glsl, "source": str(src)}


def _num(v, what):
    if isinstance(v, bool) or not isinstance(v, (int, float)) or v != v or v in (float("inf"), float("-inf")):
        raise MaterialError(f"{what} must be a number")
    return float(v)


def _share(v, what, default):
    v = default if v is None else _num(v, what)
    if not 0.0 <= v <= 1.0:
        raise MaterialError(f"{what} goes from 0 to 1")
    return v


def manifest(man, mid):
    """material.json checked and filled in with its defaults (see the README). Raises MaterialError."""
    if not ID.match(mid):
        raise MaterialError(f"{mid!r}: an id is lowercase letters, digits and '-' (up to 32, a letter first)")
    if man.get("format", FORMAT) != FORMAT:
        raise MaterialError(f"material.json format {man.get('format')!r}: this Atom reads format {FORMAT}")
    name = str(man.get("name") or "").strip()
    if not name or len(name) > 32:
        raise MaterialError("a material needs a name (up to 32 characters)")
    kind = man.get("kind", "opaque")
    if kind not in KINDS:
        raise MaterialError(f"kind {kind!r}: one of {', '.join(KINDS)}")
    inputs = man.get("inputs", ["palette"])
    if not isinstance(inputs, list) or any(i not in INPUTS for i in inputs):
        raise MaterialError(f"inputs: a list of {', '.join(INPUTS)}")
    params = man.get("params", [])
    if not isinstance(params, list) or len(params) > MAX_PARAMS:
        raise MaterialError(f"params: a list of at most {MAX_PARAMS}")
    ps, seen = [], set()
    for p in params:
        if not isinstance(p, dict):
            raise MaterialError("params: each one is an object {id, name, min, max, default}")
        pid = str(p.get("id") or "")
        if not re.fullmatch(r"[a-z][A-Za-z0-9]{0,23}", pid) or pid in GLSL_WORDS or pid in STRUCT_FIELDS or pid in seen:
            raise MaterialError(f"parameter {pid!r}: an id is a short camelCase word, not a GLSL word, not one of "
                                f"AtomMaterial's own fields, and not used twice")
        seen.add(pid)
        lo, hi = _num(p.get("min", 0), f"{pid}.min"), _num(p.get("max", 1), f"{pid}.max")
        if not lo < hi:
            raise MaterialError(f"parameter {pid}: min must be below max")
        default = _num(p.get("default", lo), f"{pid}.default")
        if not lo <= default <= hi:
            raise MaterialError(f"parameter {pid}: its default lies outside {lo}..{hi}")
        step = _num(p.get("step", (hi - lo) / 20), f"{pid}.step")
        if not 0 < step <= hi - lo or (hi - lo) / step > MAX_STEPS + 1e-6:
            raise MaterialError(f"parameter {pid}: step must be above 0, at most max - min, and leave at most "
                                f"{MAX_STEPS} steps (a tick each on the Theme page's slider)")
        ps.append({"id": pid, "name": str(p.get("name") or pid)[:24], "min": lo, "max": hi, "step": step,
                   "default": default})
    windows = man.get("windows", {})
    if windows is False or windows is None:
        windows = None
    elif isinstance(windows, dict):
        windows = {"veil": _share(windows.get("veil"), "windows.veil", 0.0),
                   "grain": _share(windows.get("grain"), "windows.grain", 0.0)}
    else:
        raise MaterialError("windows: {veil, grain}, or false (nothing under app windows)")
    surfaces = man.get("surfaces", {})
    if not isinstance(surfaces, dict):
        raise MaterialError("surfaces: {veil}")
    return {
        "format": FORMAT, "name": name, "description": str(man.get("description") or "").strip()[:240],
        "author": str(man.get("author") or "").strip()[:80], "kind": kind,
        "inputs": [i for i in INPUTS if i in inputs], "params": ps,
        "grain": _share(man.get("grain"), "grain", 0.0),
        "veilScale": _share(man.get("veilScale"), "veilScale", 1.0),
        "surfaces": {"veil": _share(surfaces.get("veil"), "surfaces.veil", 0.0)},
        "windows": windows,
    }


def _strip_comments(src):
    out = re.sub(r"/\*.*?\*/", lambda m: re.sub(r"[^\n]", " ", m.group(0)), src, flags=re.S)
    return re.sub(r"//[^\n]*", "", out)


def _line(code, pos):
    return code.count("\n", 0, pos) + 1


def lint(glsl, man):
    """The rules a material's GLSL keeps (beyond compiling): one atomMaterial, nothing the frame owns, bounded
    loops, no texture reads of its own, no constant arrays. Raises MaterialError naming the line."""
    if len(glsl.encode()) > MAX_GLSL:
        raise MaterialError(f"material.glsl: at most {MAX_GLSL // 1024} KiB")
    if ')"' in glsl:
        raise MaterialError("material.glsl: the characters )\" can't appear in it (the effect embeds the shader)")
    code = _strip_comments(glsl)

    def fail(pos, why):
        raise MaterialError(f"material.glsl:{_line(code, pos)}: {why}")

    sigs = list(SIGNATURE.finditer(code))
    if len(sigs) != 1:
        raise MaterialError("material.glsl: define vec4 atomMaterial(AtomMaterial m) { ... } exactly once")
    for m in re.finditer(r"^\s*#\s*(\w+)", code, re.M):
        if m.group(1) not in ("define", "undef", "if", "ifdef", "ifndef", "else", "elif", "endif"):
            fail(m.start(), f"#{m.group(1)}: Atom's frame owns the shader's directives")
    for word, why in (("layout", "the frame owns every layout"), ("uniform", "parameters go in the manifest"),
                      ("buffer", "no buffers"), ("while", "only for loops with a fixed count"),
                      ("do", "only for loops with a fixed count"), ("attribute", "the frame owns the inputs"),
                      ("varying", "the frame owns the inputs"), ("sampler2D", "pictures come from atomFrost/atomWallpaper"),
                      ("texelFetch", "pictures come from atomFrost/atomWallpaper")):
        m = re.search(rf"\b{word}\b", code)
        if m:
            fail(m.start(), f"`{word}`: {why}")
    m = re.search(r"\btexture\w*\s*\(", code)
    if m:
        fail(m.start(), "read the pictures with atomFrost(uv) and atomWallpaper(uv): their sources are Atom's to change")
    m = re.search(r"^\s*(?:in|out|inout)\s+\w+\s+\w+\s*;", code, re.M)
    if m:
        fail(m.start(), "the frame owns the shader's inputs and output")
    for m in re.finditer(r"\b(?:atom_|qt_)\w*|\b(?:Atom|atom)[A-Z]\w*", code):
        if m.group(0) not in API:
            fail(m.start(), f"{m.group(0)}: names starting atom/Atom/qt_ are Atom's")
    m = re.search(r"\bconst\b[^;{}]*\[", code) or re.search(r"\b\w+\s*\[\s*\d*\s*\]\s*\(", code)
    if m:
        fail(m.start(), "no constant arrays or array constructors (NVIDIA's GLSL rejects them)")
    for m in re.finditer(r"\bfor\s*\(([^;]*);([^;]*);([^)]*)\)", code):
        init, cond, step = (x.strip() for x in m.groups())
        mi = re.fullmatch(r"int\s+(\w+)\s*=\s*(-?\d+)", init)
        mc = mi and re.fullmatch(rf"{mi.group(1)}\s*(<|<=|>|>=)\s*(-?\d+)", cond)
        ms = mi and re.fullmatch(rf"(?:{mi.group(1)}\s*(\+\+|--)|(\+\+|--)\s*{mi.group(1)}|{mi.group(1)}\s*(\+=|-=)\s*(\d+))", step)
        if not (mi and mc and ms):
            fail(m.start(), "a loop is `for (int i = A; i < B; i++)` with whole numbers A and B")
        a, b = int(mi.group(2)), int(mc.group(2))
        inc = int(ms.group(4)) if ms.group(3) else 1
        if inc <= 0 or abs(b - a) // inc + 1 > MAX_LOOP:
            fail(m.start(), f"a loop runs at most {MAX_LOOP} times")
    uses = {"frost": "atomFrost", "wallpaper": "atomWallpaper"}
    for inp, fn in uses.items():
        m = re.search(rf"\b{fn}\s*\(", code)
        if m and inp not in man["inputs"]:
            fail(m.start(), f"{fn}() needs \"{inp}\" in the manifest's inputs")
    if man["kind"] == "wallpaper" and not any(i in man["inputs"] for i in uses):
        raise MaterialError("a wallpaper material reads the frost or the wallpaper (inputs)")


# ------------------------------------------------------------------------------------------- building one
def frame_text():
    return FRAME.read_text()


_frame_cache = (None, "")


def frame_hash():
    """What a build depends on besides the material itself: the frame and how materials go into it."""
    global _frame_cache
    st = FRAME.stat()
    key = (st.st_mtime_ns, st.st_size)
    if _frame_cache[0] != key:
        _frame_cache = (key, hashlib.sha1(f"kit {KIT}\n".encode() + FRAME.read_bytes()).hexdigest()[:12])
    return _frame_cache[1]


def compose(mid, man, glsl):
    """The material's whole shader for Qt (Vulkan-style GLSL 440, for qsb): the frame with it inside."""
    frame = frame_text()
    head = (f"// Generated by atom/material_kit.py from material {mid!r} ({man['name']}"
            + (f", by {man['author']}" if man["author"] else "") + ") in Atom's frame (qml/Atom/materials/"
            "frame.frag). Edit those, never this.\n")
    samplers, pictures = [], []
    if "frost" in man["inputs"]:
        samplers.append("layout(binding = 1) uniform sampler2D frostTex;")
        pictures.append("// the screen's wallpaper, frosted (today: Atom's pre-blurred copy of it)\n"
                        "vec3 atomFrost(vec2 uv) {\n    return texture(frostTex, uv).rgb;\n}")
    if "wallpaper" in man["inputs"]:
        samplers.append("layout(binding = 2) uniform sampler2D wallTex;")
        pictures.append("// the screen's wallpaper, sharp\n"
                        "vec3 atomWallpaper(vec2 uv) {\n    return texture(wallTex, uv).rgb;\n}")
    fields = "".join(f"    float {p['id']};\n" for p in man["params"])
    fill = "".join(f"    m.{p['id']} = params.{PARAM_SLOTS[i]};\n" for i, p in enumerate(man["params"]))
    col = ("    vec4 col = vec4(field.rgb * field.a, field.a);\n" if man["kind"] in ("live", "transparent")
           else "    vec4 col = vec4(field.rgb, 1.0);\n")
    k = man["veilScale"]
    veil = "    float v = veil;\n" if k == 1.0 else f"    float v = clamp(veil * {k!r}, 0.0, {k!r});\n"
    dither = ("    // (an opaque field: a faint dither against banding)\n"
              "    col.rgb += vec3((atomHash(sp * dpr) + atomHash(sp * dpr + 13.7) - 1.0) / 255.0) * col.a;\n"
              if man["kind"] == "opaque" else "")
    body = glsl.rstrip() + "\n"
    parts = {
        "// @samplers": samplers,
        "// @pictures": ["\n" + p for p in pictures],
        "// @fields": [fields.rstrip("\n")] if fields else [],
        "// @material": [f"// ---- material {mid}\n#line 1\n{body}#line @RESTORE@"],
        "// @fill": [fill.rstrip("\n")] if fill else [],
        "// @col": [col.rstrip("\n")],
        "// @veil": [veil.rstrip("\n")],
        "// @dither": [dither.rstrip("\n")] if dither else [],
    }
    out = []
    for ln in frame.split("\n"):
        out.extend(parts.get(ln.strip(), [ln]))
    lines = (head + "\n".join(out)).split("\n")
    # after the material, errors name the composed shader's own lines again (#line N: the next line is N)
    at = next(i for i, ln in enumerate(lines) if ln == "#line @RESTORE@")
    lines[at] = f"#line {at + 2}"
    return "\n".join(lines)


def block(src):
    """The uniform block's members, in order: [(type, name)], and the block's match."""
    m = re.search(r"uniform\s+buf\s*\{(.*?)\};", src, re.S)
    if not m:
        raise MaterialError("no `uniform buf { ... };` block in the shader")
    members = []
    for line in m.group(1).splitlines():
        line = line.split("//")[0].strip()
        if not line:
            continue
        mm = re.fullmatch(r"(\w+)\s+(\w+)\s*;", line)
        if not mm:
            raise MaterialError(f"can't read block member {line!r}")
        members.append((mm.group(1), mm.group(2)))
    return members, m


def kwin(src):
    """A composed shader in KWin's dialect: GLSL ES 3.00 / desktop GLSL with KWin's own #version and precision
    lines put first, plain uniforms instead of Qt's std140 block, the samplers' binding qualifiers dropped."""
    members, m = block(src)
    body = src[m.end():]
    body = re.sub(r"layout\(binding\s*=\s*\d+\)\s*uniform\s+sampler2D", "uniform sampler2D", body)
    if "layout(" in body:
        raise MaterialError("a layout(...) qualifier is left in the shader's body")
    uniforms = "".join(f"uniform {t} {n};\n" for t, n in members if n != "qt_Matrix")
    notice = src[:src.index("#version")]
    return notice + "in vec2 qt_TexCoord0;\nout vec4 fragColor;\n" + uniforms + body


def qsb_available():
    return Path(QSB).is_file() or shutil.which(QSB) is not None


def build_qsb(src, out):
    """Compiles the composed shader with Qt's qsb to `out`. Raises MaterialError with qsb's own words."""
    if not qsb_available():
        raise MaterialError(f"needs Qt's shader tool ({QSB}, in qt6-shadertools)")
    with tempfile.TemporaryDirectory() as t:
        frag = Path(t) / "material.frag"
        frag.write_text(src)
        r = subprocess.run([QSB, *QSB_ARGS, "-o", str(out), str(frag)], capture_output=True, text=True, timeout=120)
    if r.returncode != 0 or not Path(out).is_file():
        raise MaterialError("it doesn't build for Qt:\n" + _errors(r.stdout + r.stderr))


def _errors(text):
    lines = [ln for ln in text.splitlines() if ln.strip()]
    return "\n".join(lines[:12]) or "(no message)"


def check_kwin(src):
    """Compiles the KWin build (both stages) as GLSL ES 3.00 and desktop GLSL 1.40 when glslangValidator is
    there; returns False when it isn't (nothing checked). Raises MaterialError."""
    tool = shutil.which("glslangValidator")
    if not tool:
        return False
    with tempfile.TemporaryDirectory() as t:
        for ver, pre in (("GLSL ES 3.00", KWIN_PREAMBLE), ("GLSL 1.40", "#version 140\n")):
            for stage, text in (("vert", KWIN_VERTEX), ("frag", src)):
                f = Path(t) / f"material.{stage}"
                f.write_text(pre + text)
                r = subprocess.run([tool, str(f)], capture_output=True, text=True, timeout=60)
                if r.returncode != 0:
                    out = "\n".join(ln for ln in (r.stdout + r.stderr).splitlines() if ln.strip() != str(f))
                    raise MaterialError(f"it doesn't compile for KWin ({ver}):\n" + _errors(out))
    return True


def info(mid, man, builtin, qsb, kwin_path, digest, source=""):
    """What the shell and the Theme page know of a material (builtin.js, the registry, rice.py page)."""
    return {"id": mid, "name": man["name"], "description": man["description"], "author": man["author"],
            "kind": man["kind"], "builtin": builtin, "frost": "frost" in man["inputs"],
            "wallpaper": "wallpaper" in man["inputs"], "animated": "time" in man["inputs"],
            "params": man["params"], "grain": man["grain"], "veilScale": man["veilScale"],
            "surfaceVeil": man["surfaces"]["veil"], "windows": man["windows"], "qsb": qsb, "kwin": kwin_path,
            "hash": digest, "source": source}


# ------------------------------------------------------------------------------------------- the built-ins
def builtins():
    """The built-in materials, read and checked: {id: read()}, in ORDER."""
    out = {}
    for mid in ORDER:
        out[mid] = read(BUILTIN_DIR / mid)
    return out


def builtin_infos():
    """{id: info} of the built-ins (their builds in the repo; qsb relative to qml/Atom/)."""
    out = {}
    for mid, mat in builtins().items():
        src = compose(mid, mat["manifest"], mat["glsl"])
        out[mid] = info(mid, mat["manifest"], True, f"materials/{mid}/material.frag.qsb", "",
                        hashlib.sha1(src.encode()).hexdigest()[:12])
    return out


def builtin_js(infos=None):
    infos = builtin_infos() if infos is None else infos
    data = json.dumps(infos, indent=4, sort_keys=False)
    built = {i: hashlib.sha1((BUILTIN_DIR / i / "material.frag.qsb").read_bytes()).hexdigest()[:12] for i in ORDER}
    return (".pragma library\n"
            "// Generated by atom/material_kit.py from qml/Atom/materials/*/material.json (`python3 -m atom.material_kit\n"
            "// build`): the built-in materials, for Atom Prefs.materialInfo(). Don't edit. FRAME: the frame they're\n"
            "// built against (the materials of yours in ~/.local/state/rice/materials.json must match it). BUILT: the\n"
            "// .qsb files made with this one (tests/test_materials.py: both were committed).\n"
            f"var FRAME = {json.dumps(frame_hash())};\n"
            f"var ORDER = {json.dumps(list(ORDER))};\n"
            f"var BUILT = {json.dumps(built)};\n"
            f"var MATERIALS = {data};\n")


def build_builtins(verbose=True):
    """Rebuilds every built-in's .qsb and builtin.js (for maintainers, after editing a material or the frame)."""
    for mid, mat in builtins().items():
        src = compose(mid, mat["manifest"], mat["glsl"])
        out = BUILTIN_DIR / mid / "material.frag.qsb"
        tmp = out.with_suffix(".qsb.new")
        build_qsb(src, tmp)
        check_kwin(kwin(src))
        os.replace(tmp, out)
        if verbose:
            print(f"built {mid}")
    util.write_if_changed(BUILTIN_JS, builtin_js())


# ------------------------------------------------------------------------------------------- yours
def registry():
    """~/.local/state/rice/materials.json: {format, frame, materials: {id: info}} ({} when there's none)."""
    r = util.load_json(REGISTRY) if REGISTRY.is_file() else None
    if not isinstance(r, dict) or not isinstance(r.get("materials"), dict):
        return {"format": REGISTRY_FORMAT, "frame": "", "materials": {}}
    return r


def _save_registry(mats):
    r = {"format": REGISTRY_FORMAT, "frame": frame_hash(), "materials": dict(sorted(mats.items()))}
    util.write_if_changed(REGISTRY, json.dumps(r, indent=2) + "\n")


_user_cache = (None, {})


def user_infos(current_only=True):
    """{id: info} of your materials that are built (and, current_only, built against this frame: the ones the
    shell uses). Read again only when the registry changed."""
    global _user_cache
    if current_only:
        try:
            st = REGISTRY.stat()
            key = (st.st_mtime_ns, st.st_size, frame_hash())
        except OSError:
            key = ("none", frame_hash())
        if _user_cache[0] == key:
            return dict(_user_cache[1])
        out = _user_infos(True)
        _user_cache = (key, out)
        return dict(out)
    return _user_infos(False)


def _user_infos(current_only):
    r = registry()
    fh = frame_hash() if current_only else None
    out = {}
    for mid, i in r["materials"].items():
        if not isinstance(i, dict) or mid in ORDER or not ID.match(mid):
            continue
        if fh and i.get("frame") != fh:
            continue
        q = str(i.get("qsb") or "")
        if not q.startswith("file://") or not Path(q[7:]).is_file():
            continue
        out[mid] = i
    return out


def user_ids():
    return set(user_infos())


def _build(mat):
    """Builds a checked material (read()) into BUILD_DIR/<id>/ and returns its info. Raises MaterialError."""
    mid, man = mat["id"], mat["manifest"]
    src = compose(mid, man, mat["glsl"])
    digest = hashlib.sha1(src.encode()).hexdigest()[:12]
    ktext = kwin(src)
    d = BUILD_DIR / mid
    qsb, kw = d / f"{digest}.frag.qsb", d / f"{digest}.kwin.frag"
    # both builds checked before anything is kept
    if qsb.is_file():
        checked = check_kwin(ktext)
    else:
        with tempfile.TemporaryDirectory() as t:
            tmp = Path(t) / "m.qsb"
            build_qsb(src, tmp)
            checked = check_kwin(ktext)
            d.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(tmp, d / f".{digest}.qsb.new")
        os.replace(d / f".{digest}.qsb.new", qsb)
    util.write_if_changed(kw, ktext)
    util.write_if_changed(d / "material.frag", src)        # (to read: what was built)
    for old in d.iterdir():                                 # earlier builds: nothing points at them any more
        if old.name.endswith((".frag.qsb", ".kwin.frag")) and not old.name.startswith(digest):
            old.unlink(missing_ok=True)
    i = info(mid, man, False, "file://" + str(qsb), str(kw), digest, str(USER_DIR / mid))
    i["frame"] = frame_hash()
    i["stamp"] = _stamp(Path(mat["source"]))
    return i, checked


def _stamp(src):
    """When a material's source last changed (its manifest and GLSL)."""
    files = [src] if src.is_file() else [src / "material.json", src / "material.glsl"]
    return max((f.stat().st_mtime for f in files if f.is_file()), default=0.0)


def check(src):
    """Reads and builds a material in a throwaway place, changing nothing: its id and manifest. Raises
    MaterialError."""
    mat = read(src)
    _not_builtin(mat["id"])
    src_text = compose(mat["id"], mat["manifest"], mat["glsl"])
    with tempfile.TemporaryDirectory() as t:
        build_qsb(src_text, Path(t) / "m.qsb")
    checked = check_kwin(kwin(src_text))
    return mat, checked


def _not_builtin(mid):
    if mid in ORDER or mid in RESERVED:
        raise MaterialError(f"{mid!r} is Atom's own: give yours another id")


def add(src):
    """Checks the material at `src`, builds it for Qt and KWin, and keeps it: its source in
    ~/.config/atom-plasma/materials/<id>/ (copied there unless it's already there), its builds in the state,
    listed in the registry. Adding one with the id of one of yours replaces it. Returns (id, info, kwin checked).
    Raises MaterialError (and keeps nothing)."""
    util.hold_lock()
    mat = read(src)
    mid = mat["id"]
    _not_builtin(mid)
    i, checked = _build(mat)
    dest = USER_DIR / mid
    if Path(mat["source"]).resolve() != dest.resolve():
        tmp = USER_DIR / f".{mid}.new"
        shutil.rmtree(tmp, ignore_errors=True)
        tmp.mkdir(parents=True)
        (tmp / "material.json").write_text(json.dumps(dict(mat["manifest"], id=mid), indent=2) + "\n")
        (tmp / "material.glsl").write_text(mat["glsl"])
        if Path(mat["source"]).is_dir():
            for extra in Path(mat["source"]).iterdir():         # a README, a preview picture: they come along
                if extra.is_file() and extra.name not in ("material.json", "material.glsl") and extra.stat().st_size < 4 << 20:
                    shutil.copy2(extra, tmp / extra.name)
        old = USER_DIR / f".{mid}.old"
        shutil.rmtree(old, ignore_errors=True)
        if dest.exists():
            os.replace(dest, old)
        os.replace(tmp, dest)
        shutil.rmtree(old, ignore_errors=True)
    mats = dict(registry()["materials"])
    mats[mid] = i
    _save_registry(mats)
    return mid, i, checked


def remove(mid):
    """Forgets one of your materials: its source, its builds, its entry. Returns False if there's none."""
    util.hold_lock()
    _not_builtin(mid)
    if not ID.match(mid):
        return False
    mats = dict(registry()["materials"])
    had = mats.pop(mid, None) is not None or (USER_DIR / mid).exists()
    shutil.rmtree(USER_DIR / mid, ignore_errors=True)
    shutil.rmtree(BUILD_DIR / mid, ignore_errors=True)
    _save_registry(mats)
    return had


def sync():
    """Brings the registry in line with what's in ~/.config/atom-plasma/materials/: builds what was built
    against another frame (or never), drops what's gone. A material that no longer builds is left out (and named).
    Cheap when nothing changed. Returns {id: error} of the ones left out."""
    errors = {}
    if not USER_DIR.is_dir() and not REGISTRY.exists():
        return errors
    fh = frame_hash()
    mats = dict(registry()["materials"])
    have = {d.name for d in USER_DIR.iterdir() if d.is_dir() and ID.match(d.name)} if USER_DIR.is_dir() else set()
    changed = False
    for mid in list(mats):
        if mid not in have:
            mats.pop(mid)
            shutil.rmtree(BUILD_DIR / mid, ignore_errors=True)
            changed = True
    for mid in sorted(have - set(ORDER) - RESERVED):
        i = mats.get(mid)
        src = USER_DIR / mid
        fresh = (isinstance(i, dict) and i.get("frame") == fh and str(i.get("qsb", "")).startswith("file://")
                 and Path(i["qsb"][7:]).is_file() and i.get("stamp") == _stamp(src))
        if fresh:
            continue
        try:
            mats[mid] = _build(read(src))[0]
        except (MaterialError, OSError, subprocess.SubprocessError) as e:
            errors[mid] = str(e)
            mats.pop(mid, None)
            util.warn("material %s left out: %s", mid, e)
        changed = True
    if changed or registry().get("frame") != fh:
        _save_registry(mats)
    return errors


# ------------------------------------------------------------------------------------------- parameters
def params(mid, cfg=None):
    """A material's parameter values ({id: value}): its defaults, with settings material_params.<id> over them
    (clamped to their ranges)."""
    cfg = util.settings() if cfg is None else cfg
    i = infos().get(mid)
    if not i:
        return {}
    own = (cfg.get("material_params") or {}).get(mid) or {}
    out = {}
    for p in i["params"]:
        v = own.get(p["id"])
        ok = isinstance(v, (int, float)) and not isinstance(v, bool) and v == v
        out[p["id"]] = min(p["max"], max(p["min"], float(v))) if ok else p["default"]
    return out


def param_vector(mid, cfg=None):
    vals = list(params(mid, cfg).values())
    return [round(float(v), 6) for v in vals] + [0.0] * (MAX_PARAMS - len(vals))


def set_param(mid, pid, value):
    """Sets one parameter of a material (settings material_params.<id>.<param>), clamped to its range and step.
    Returns the value kept. Raises MaterialError."""
    i = infos().get(mid)
    if not i:
        raise MaterialError(f"no material {mid!r}")
    p = next((p for p in i["params"] if p["id"] == pid), None)
    if not p:
        names = ", ".join(q["id"] for q in i["params"]) or "none"
        raise MaterialError(f"{mid} has no parameter {pid!r} (it has: {names})")
    if value == "default":
        v = p["default"]
    else:
        try:
            v = float(value)
        except ValueError:
            raise MaterialError(f"{value!r} isn't a number") from None
        v = min(p["max"], max(p["min"], v))
        v = round(p["min"] + round((v - p["min"]) / p["step"]) * p["step"], 6)
        v = min(p["max"], max(p["min"], v))
    with util.edit_settings() as cfg:
        table = cfg.get("material_params") if isinstance(cfg.get("material_params"), dict) else {}
        cfg["material_params"] = dict(table, **{mid: dict(table.get(mid) or {}, **{pid: v})})
    return v


# ------------------------------------------------------------------------------------------- all of them
_builtin_cache = None


def builtin_table():
    """{id: info} of the built-ins as builtin.js has them (no compiling: read once)."""
    global _builtin_cache
    if _builtin_cache is None:
        text = BUILTIN_JS.read_text() if BUILTIN_JS.is_file() else ""
        m = re.search(r"^var MATERIALS = (\{.*\});\s*$", text, re.S | re.M)
        _builtin_cache = json.loads(m.group(1)) if m else {}
    return _builtin_cache


def infos():
    """{id: info} of every material there is: the built-ins (in ORDER), then yours by name."""
    out = dict(builtin_table())
    for mid, i in sorted(user_infos().items(), key=lambda kv: str(kv[1].get("name", kv[0])).lower()):
        out.setdefault(mid, i)
    return out


def main(argv):
    if argv[:1] == ["build"]:
        try:
            build_builtins()
        except MaterialError as e:
            sys.exit(f"material build: {e}")
        return 0
    print("python3 -m atom.material_kit build    rebuild the built-in materials (.qsb + builtin.js)", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
