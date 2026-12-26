"""Atom draws, KDE runs (AGENTS.md section 1): Atom's looks never reach into Plasma, and Plasma is reached only
through named adapters. A failure here names the file and what it touched: route it through the adapter instead
(BarContext and the bar's own properties, PanelBridge, atom/panel.py, Atom.Shell, Atom.Native)."""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# what ships (tools/ and tests/ drive nested sessions through Plasma's scripting on purpose)
SHIPPED = ["atom", "bin", "qml", "plasmoids", "modules", "kwin", "lnf", "wallpapers", "rice.py"]
CODE = {".py", ".qml", ".js", ".sh"}

# Atom's looks: they see Plasma only through what the bar or the shell hands them. A folder of looks is one whose
# folders are add-ons (styles/<id>/addon.json, materials/<id>/addon.json ...). The panels and the Control Center's switches are no looks: they're what KDE's services (networks, sound, power,
# notifications) are used through.
SERVICES = {"qml/Atom/panels", "qml/Atom/switches"}
LOOKS = sorted({str(f.parent.parent.relative_to(ROOT)) for f in (ROOT / "qml").rglob("addon.json")} - SERVICES)
PLASMA_IN_LOOKS = re.compile(r"^\s*import\s+org\.kde\.plasma|\bPlasmoid\b|\bPlasmaCore\b|\bPanelView\b|evaluateScript", re.M)

# ...and the Customize page, but for the one file that reads the settings pages of KDE's widgets
PAGE, READS_KDE = "qml/Atom/customize", "qml/Atom/customize/widget/Reader.qml"

# the adapters allowed to script plasmashell, and to know PanelView by name
SCRIPTING = {"atom/panel.py", "qml/AtomBar/PanelBridge.qml", "qml/AtomBar/bridge.js"}
PANELVIEW = {"qml/AtomBar/Bar.qml", "qml/AtomBar/PanelBridge.qml", "qml/AtomBar/bridge.js"}


def files(*roots):
    for r in roots:
        p = ROOT / r
        for f in ([p] if p.is_file() else sorted(p.rglob("*"))):
            if f.is_file() and f.suffix in CODE and "__pycache__" not in f.parts:
                yield f


def code_only(text, suffix):
    """The text with comments blanked (QML/JS // and /* */, Python and shell #), so prose may name Plasma."""
    if suffix in (".qml", ".js"):
        text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
        return re.sub(r"(^|[^:\"'])//.*$", r"\1", text, flags=re.M)
    return re.sub(r"^\s*#.*$", "", text, flags=re.M)


def rel(f):
    return str(f.relative_to(ROOT))


class Boundaries(unittest.TestCase):
    def test_looks_never_reach_into_plasma(self):
        bad = []
        for f in files(*LOOKS, PAGE):
            if rel(f) == READS_KDE:
                continue
            for m in PLASMA_IN_LOOKS.finditer(code_only(f.read_text(errors="replace"), f.suffix)):
                bad.append(f"{rel(f)}: {m.group(0).strip()}")
        self.assertEqual(bad, [], "Atom's looks reach into Plasma (use the bar's own properties, BarContext, Atom.Shell)")

    def test_only_the_adapters_script_plasmashell(self):
        bad = sorted({rel(f) for f in files(*SHIPPED)
                      if "evaluateScript" in code_only(f.read_text(errors="replace"), f.suffix)} - SCRIPTING)
        self.assertEqual(bad, [], "plasmashell scripting outside its adapters (atom/panel.py shell(), PanelBridge)")

    def test_only_the_bar_and_its_bridge_know_panelview(self):
        bad = sorted({rel(f) for f in files(*SHIPPED) if f.suffix in (".qml", ".js")
                      and re.search(r"\bPanelView\b", code_only(f.read_text(errors="replace"), f.suffix))} - PANELVIEW)
        self.assertEqual(bad, [], "PanelView named outside the bar container and PanelBridge")

    def test_the_guard_sees_what_it_guards(self):
        """(the folders exist and hold code: a rename would otherwise pass every check above silently)"""
        self.assertGreaterEqual(set(LOOKS), {"qml/AtomBar/styles", "qml/Atom/materials", "qml/Rice/selectors", "qml/AtomLock/faces"})
        for r in LOOKS:
            self.assertTrue(any(files(r)) or any((ROOT / r).rglob("*.glsl")), r)
        for r in SCRIPTING | PANELVIEW | {READS_KDE}:
            self.assertTrue((ROOT / r).is_file(), r)
        for r in SERVICES:
            self.assertTrue((ROOT / r).is_dir(), r)


if __name__ == "__main__":
    unittest.main()
