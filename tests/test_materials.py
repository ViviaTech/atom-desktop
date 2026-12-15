"""Surface materials per screen (atom/materials.py): what a screen wears (its own, the main screen's, the old
settings), a pick changing only what it names, the palettes' `_materials` and the windows' file for KWin, and the
one material shader (qml/Atom/material.frag) building for every backend."""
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
        tv = c["outputs"]["HDMI-A-1"]
        self.assertEqual((tv["material"], tv["mode"], tv["picture"]), ("liquid", -1, ""))   # live: KWin draws nothing
        self.assertTrue(tv["surface_lowest"].startswith("#"))                                 # (fallback colours)


class Shader(unittest.TestCase):
    QSB = Path("/usr/lib/qt6/bin/qsb")

    @unittest.skipUnless(QSB.exists(), "needs qsb (qt6-shadertools)")
    def test_material_frag_builds_and_is_committed(self):
        src = ROOT / "qml/Atom/material.frag"
        with tempfile.TemporaryDirectory() as d:
            out = Path(d) / "m.qsb"
            r = subprocess.run([str(self.QSB), "--glsl", "100 es,120,150", "--hlsl", "50", "--msl", "12",
                                "-o", str(out), str(src)], capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, r.stderr)
        self.assertTrue((ROOT / "qml/Atom/material.frag.qsb").exists())
        self.assertGreaterEqual((ROOT / "qml/Atom/material.frag.qsb").stat().st_mtime, src.stat().st_mtime - 1,
                                "material.frag changed after its .qsb: rebuild it (command in its header)")

    def test_modes_match_the_spec(self):
        text = (ROOT / "qml/Atom/material.frag").read_text()
        for mid, (name, kind, mode) in materials.MATERIALS.items():
            if mode is not None:
                self.assertIn(f"mode {mode} ", text, mid)


if __name__ == "__main__":
    unittest.main()
