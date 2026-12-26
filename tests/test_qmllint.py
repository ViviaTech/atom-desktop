"""qmllint over the shell's QML, for the mistakes that break a component at load time (a missing required
property, a syntax error, a duplicate binding...): plasmashell only logs those, and a widget or the whole
launcher silently doesn't show. Fast (a few seconds); style warnings (unqualified access...) aren't failures."""
import re
import shutil
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
# Qt 6's (a bare `qmllint` on PATH may be Qt 5's, which knows none of this and checks nothing)
QMLLINT = next((c for c in ("/usr/lib/qt6/bin/qmllint", "/usr/lib64/qt6/bin/qmllint", shutil.which("qmllint6"), shutil.which("qmllint-qt6"))
                if c and Path(c).exists()), None)
# the categories that are errors; everything else is off (--only-explicit-categories)
ERRORS = ["syntax", "required", "signal-handler-parameters", "duplicate-property-binding", "read-only-property",
          "alias-cycle", "inheritance-cycle", "duplicated-name"]
# ...and what two others say of a type that isn't imported and of a property its type doesn't have (the rest they say is what Qt only knows as it runs)
LOADS = {"missing-property": re.compile(r"Could not find property"), "import": re.compile(r"was not found\. Did you add all imports")}
# (what's written in C++, KDE's own or Atom's, may not be built here)
KNOWN = {"GlobalConfigSkeleton"} | {m for f in (ROOT / "pkg").glob("*/src/*.h") for m in re.findall(r"^class (\w+)[^;{]*\{\s*Q_OBJECT\s*QML_ELEMENT", f.read_text(), re.M)}


@unittest.skipUnless(QMLLINT, "needs qmllint (qt6-declarative)")
class QmlLint(unittest.TestCase):
    def test_no_load_errors(self):
        files = subprocess.run(["git", "ls-files", "plasmoids/*.qml", "qml/*.qml", "lnf/*.qml", "wallpapers/*.qml", "modules/*.qml"], cwd=ROOT,
                               capture_output=True, text=True, check=True).stdout.split()
        self.assertTrue(files)
        mod_qml_args = []
        for qdir in sorted((ROOT / "modules").glob("*/qml")):
            if qdir.is_dir():
                mod_qml_args += ["-I", str(qdir.relative_to(ROOT))]
        cmd = [QMLLINT, "-I", "qml", "-I", "qml/AtomSettings/skin", *mod_qml_args,
               "-I", str(Path.home() / ".local/lib/qt6/qml"),
               "-I", "/usr/lib/qt6/qml", "--only-explicit-categories"]
        for c in (*ERRORS, *LOADS):
            cmd += [f"--{c}", "error"]
        out = subprocess.run(cmd + files, cwd=ROOT, capture_output=True, text=True, timeout=300)
        text = out.stdout + out.stderr
        self.assertNotIn("Unknown option", text)            # (a qmllint too old for these options)
        said = {c: re.compile(rf"\[{c}\]$") for c in LOADS}
        # what a file takes from a module that isn't installed here can't be known (CI has no plasma-nm; qmllint doesn't always say that it's missing)
        paths = [Path(b) for a, b in zip(cmd, cmd[1:]) if a == "-I"]
        there = lambda module: any((ROOT / p / module.replace(".", "/") / "qmldir").exists() for p in paths)
        def unknown(line):
            m = re.match(r"Error: (\S+?):\d+:\d+: (\w+)\.\w+ was not found", line)
            return bool(m) and any(not there(x) for x in re.findall(rf"^import ([\w.]+)(?: [\d.]+)? as {m[2]}\b", (ROOT / m[1]).read_text(), re.M))
        errors = [x for x in text.splitlines() if x.startswith("Error") and not any(k in x for k in KNOWN) and not unknown(x)
                  and all(LOADS[c].search(x) for c in LOADS if said[c].search(x))]
        self.assertEqual(errors, [], "\n" + "\n".join(errors))


class QmlTraps(unittest.TestCase):
    # Words that make a value flip INSIDE a geometry notification (a resize, a Loader's item completing).
    GEOMETRY = re.compile(r"\b(overflows?|scrolled|content(X|Y|Width|Height)|(implicit)?([Ww]idth|[Hh]eight))\b")

    def test_layer_not_toggled_by_geometry(self):
        """layer.enabled bound to a geometry-driven value SEGVs plasmashell: switching it off inside a geometry
        notification deletes the layer's ShaderEffectSource while QQuickItem::geometryChange still walks its COPY
        of the listeners (crashed ThemeStudio 2026-12-06). Defer the switch: `property bool fade`, set from
        Qt.callLater (ThemeStudio otherWrap, Stage rowsBox)."""
        bad = []
        for top in ("qml", "plasmoids", "modules", "lnf", "wallpapers", "kwin"):
            for f in sorted((ROOT / top).rglob("*.qml")):
                for n, line in enumerate(f.read_text(errors="replace").splitlines(), 1):
                    m = re.search(r"\blayer\.enabled\s*:\s*(.+)", line)
                    if m and self.GEOMETRY.search(m.group(1).split("//")[0]):
                        bad.append(f"{f.relative_to(ROOT)}:{n}: {line.strip()}")
        self.assertEqual(bad, [], "\n" + "\n".join(bad))

    def test_what_a_file_calls_is_imported(self):
        """A singleton (or a script of a module: C, M, Words...) called in a file that doesn't import its module is only a
        ReferenceError when that line runs (the colour editor's Reader, 2026-12-24); qmllint counts it with the
        unqualified names, which are off here."""
        at = {}
        for q in sorted((ROOT / "qml").glob("*/qmldir")):
            for m in re.finditer(r"^(?:singleton\s+(\w+)(?:\s+[\d.]+)?\s+\S+\.qml|(\w+)(?:\s+[\d.]+)?\s+\S+\.js)\s*$", q.read_text(), re.M):
                at.setdefault(m[1] or m[2], set()).add(q.parent)
        native = (ROOT / "pkg/atom-native/CMakeLists.txt").read_text()
        module = {src: m[1] for m in re.finditer(r"URI (Atom\.\w+)(.*?)\n *\)", native, re.S) for src in re.findall(r"src/\w+\.h", m[2])}
        for f in (ROOT / "pkg/atom-native/src").glob("*.h"):
            for name in re.findall(r"^class (\w+)[^;{]*\{(?:\s*(?!QML_SINGLETON)[A-Z]\w+(?:\(.*\))?$)*\s*QML_SINGLETON", f.read_text(), re.M):
                at[name] = {Path(module[f"src/{f.name}"])}
        self.assertIn("Reader", at)
        self.assertIn("Bus", at)
        self.assertIn("C", at)
        bad = []
        for top in ("qml", "plasmoids", "modules"):
            for f in sorted((ROOT / top).rglob("*.qml")):
                code = re.sub(r"/\*.*?\*/|//[^\n]*|\"(?:\\.|[^\"\\\n])*\"|'(?:\\.|[^'\\\n])*'", '""', f.read_text(errors="replace"), flags=re.S)
                have = set(re.findall(r"^import\s+([\w.]+)", code, re.M))
                named = {w for found in re.findall(r"\bas\s+(\w+)|\bid:\s*(\w+)|\bproperty\s+\S+\s+(\w+)", code) for w in found if w}
                for name in sorted(set(re.findall(r"(?<![\w.])([A-Z]\w*)\.[a-z]", code)) & set(at) - named):
                    if f.parent not in at[name] and not have & {d.name for d in at[name]}:
                        bad.append(f"{f.relative_to(ROOT)}: {name} without importing {' or '.join(sorted(d.name for d in at[name]))}")
        self.assertEqual(bad, [], "\n" + "\n".join(bad))

    def test_what_a_file_asks_of_a_singleton_is_there(self):
        """A singleton's property that isn't there (any more) is undefined, and a handler of its change never runs; Qt says
        so only when that line does (Prefs.barFollow went, its Connections in Shell stayed, 2026-12-26)."""
        own = re.compile(r"^ {4}(?:(?:readonly |required |default )*property\s+(?:[\w.<>]+\s+)?|signal\s+|function\s+)(\w+)", re.M)
        has = {}
        for q in sorted((ROOT / "qml").glob("*/qmldir")):
            for name, file in re.findall(r"^singleton\s+(\w+)(?:\s+[\d.]+)?\s+(\S+\.qml)", q.read_text(), re.M):
                has[name] = set(own.findall((q.parent / file).read_text())) | {"objectName", "toString"}
        self.assertIn("get", has["Prefs"])
        bad = []
        for top in ("qml", "plasmoids", "modules"):
            for f in sorted((ROOT / top).rglob("*.qml")):
                code = re.sub(r"/\*.*?\*/|//[^\n]*|\"(?:\\.|[^\"\\\n])*\"|'(?:\\.|[^'\\\n])*'", '""', f.read_text(errors="replace"), flags=re.S)
                named = {w for found in re.findall(r"\bid:\s*(\w+)|\bproperty\s+\S+\s+(\w+)", code) for w in found if w}
                for name in set(has) - named:
                    # (Atom.Prefs, or Prefs where the module has no name; another module's Prefs isn't ours to know)
                    for word in sorted(set(re.findall(rf"(?:\bAtom\.|(?<![\w.])){name}\.([a-z]\w*)", code)) - has[name]):
                        if not (word.endswith("Changed") and word.removesuffix("Changed") in has[name]):
                            bad.append(f"{f.relative_to(ROOT)}: {name}.{word}")
                    for block in re.findall(rf"target:\s*(?:\w+\.)?{name}\b([^\n]*(?:\n(?!\s*\}}\s*$)[^\n]*)*)", code, re.M):
                        line = block.partition("\n")[0]
                        for on in re.findall(r"function on([A-Z]\w*)", line if line.count("}") > line.count("{") else block):
                            what = on[0].lower() + on[1:]
                            if what not in has[name] and what.removesuffix("Changed") not in has[name]:
                                bad.append(f"{f.relative_to(ROOT)}: {name} never says {what}")
        self.assertEqual(bad, [], "\n" + "\n".join(bad))

    def test_no_property_named_like_a_handler(self):
        """A property named on + capital is a signal handler's name: beside a property or signal of the rest of it, its
        value is silently ignored. RicePalette.onPrimary was black on every palette that way until 2026-12-22 (with
        others it only works by luck)."""
        bad = []
        for top in ("qml", "plasmoids", "modules", "lnf", "wallpapers", "kwin"):
            for f in sorted((ROOT / top).rglob("*.qml")):
                for n, line in enumerate(f.read_text(errors="replace").splitlines(), 1):
                    if re.search(r"\bproperty\s+[\w<>.]+\s+on[A-Z]", line):
                        bad.append(f"{f.relative_to(ROOT)}:{n}: {line.strip()}")
        self.assertEqual(bad, [], "\n" + "\n".join(bad))

    # What a QtQuick Item has already and doesn't let a type of its own redeclare (FINAL in Qt's qquickitem.h)
    FINAL = ("parent", "x", "y", "z", "width", "height", "opacity", "visible", "childrenRect", "anchors", "left", "right",
             "horizontalCenter", "top", "bottom", "verticalCenter", "baseline", "focus", "activeFocus", "activeFocusOnTab",
             "transform", "layer")
    NOT_ITEMS = ("QtObject", "Window", "DeskWindow", "Motion", "Singleton")

    def test_no_final_property_redeclared(self):
        """An Item with a property named like one of Item's own FINAL ones doesn't load, nor does any file that uses it:
        `property var layer` in Glass.qml took the whole shell with it (nested, 2026-12-22; qmllint says nothing). A function or a signal of that name is ignored."""
        prop = re.compile(r"^(\s*)(?:(?:readonly |required |default )*property\s+[\w<>.]+|function|signal)\s+(\w+)\b")
        bad = []
        for top in ("qml", "plasmoids", "modules", "lnf", "wallpapers", "kwin"):
            for f in sorted((ROOT / top).rglob("*.qml")):
                lines = f.read_text(errors="replace").splitlines()
                for n, line in enumerate(lines):
                    m = prop.match(line)
                    if not m or m.group(2) not in self.FINAL:
                        continue
                    owner = next((o.group(2) for o in (re.match(r"^(\s*)(?:.*?\b)?([A-Z]\w*)\s*\{[^}]*$", x) for x in reversed(lines[:n]))
                                  if o and len(o.group(1)) < len(m.group(1))), "")
                    if owner not in self.NOT_ITEMS:
                        bad.append(f"{f.relative_to(ROOT)}:{n + 1}: {line.strip()} (in {owner})")
        self.assertEqual(bad, [], "\n" + "\n".join(bad))

    def test_gridview_width_has_slack(self):
        """GridView counts its columns as floor(width / cellWidth): sized to exactly N cells, the float division can
        land on N - 0.0001 and it lays out one column fewer than the page's own maths (the Customize page's wallpapers on
        the 1440p, 2026-12-08: 6 tiles a row, the lens on an empty 7th). Give every GridView's width a +1 px slack."""
        bad = []
        for top in ("qml", "plasmoids", "modules", "lnf", "wallpapers"):
            for f in sorted((ROOT / top).rglob("*.qml")):
                lines = f.read_text(errors="replace").splitlines()
                for n, line in enumerate(lines):
                    if not re.match(r"\s*GridView\s*\{", line):
                        continue
                    ind = len(line) - len(line.lstrip()) + 4
                    for inner in lines[n + 1:]:
                        if inner.strip() and len(inner) - len(inner.lstrip()) < ind:
                            break
                        m = re.match(r"\s*width\s*:\s*(.+)", inner)
                        if m and len(inner) - len(inner.lstrip()) == ind:
                            if not re.search(r"\+\s*1\b", m.group(1).split("//")[0]):
                                bad.append(f"{f.relative_to(ROOT)}:{n + 1}: GridView width {m.group(1).strip()}")
                            break
        self.assertEqual(bad, [], "\n" + "\n".join(bad))


if __name__ == "__main__":
    unittest.main()
