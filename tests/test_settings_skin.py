"""Unit tests for Atom Settings' Python pieces: skin generator (`atom/settings_skin.py`) and `atom/install.py`
dry-run masking (the settings router itself: tests/test_settings_route.py)."""
import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import sys

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from atom import install, settings_skin, tokens  # noqa: E402


DARK_PALETTE = dict(tokens.FALLBACK, _scheme="dark", _wallpaper="/tmp/neon.jpg")
LIGHT_PALETTE = dict(
    tokens.FALLBACK,
    _scheme="light",
    _wallpaper="/tmp/day.jpg",
    surface="#f4f5f8",
    surface_lowest="#ffffff",
    surface_low="#eceef3",
    surface_container="#e5e8f0",
    surface_high="#dce0ea",
    background="#f4f5f8",
    on_surface="#181b26",
    on_surface_variant="#4a5166",
    primary="#3b6ef5",
    on_primary="#ffffff",
)


class SettingsSkinTests(unittest.TestCase):
    def test_union_css_dark_and_light(self):
        dark_css = settings_skin.union_css(DARK_PALETTE)
        light_css = settings_skin.union_css(LIGHT_PALETTE)
        self.assertIn(f'@import "{settings_skin.BREEZE_CSS}";', dark_css)
        self.assertIn("--highlight-color: rgba(122, 162, 247, 1);", dark_css)
        self.assertIn("--combobox-popup-background-color: rgba(36, 40, 59, 1);", dark_css)
        self.assertIn("--highlight-color: rgba(59, 110, 245, 1);", light_css)
        self.assertIn("--combobox-popup-background-color: rgba(244, 245, 248, 1);", light_css)
        self.assertNotEqual(dark_css, light_css)

    def test_a_page_in_focus_has_no_frame(self):
        """Neither in this copy of the skin's CSS nor in the one Settings writes itself."""
        no_frame = "scrollview { &:visual-focus { border: none; } }"
        self.assertIn(no_frame, settings_skin.union_css(DARK_PALETTE))
        self.assertIn(no_frame, (ROOT / "pkg/atom-settings/src/skintheme.cpp").read_text())

    def test_glass_scheme_makes_only_window_and_view_transparent(self):
        text = settings_skin.glass_scheme(DARK_PALETTE)
        self.assertIn("ColorScheme=AtomGlass", text)
        section = ""
        checked = {"[Colors:Window]": 0, "[Colors:View]": 0, "[Colors:Button]": 0, "[Colors:Selection]": 0}
        for line in text.splitlines():
            if line.startswith("["):
                section = line
            elif line.startswith("Background") and "=" in line:
                val = line.split("=", 1)[1]
                if section in ("[Colors:Window]", "[Colors:View]"):
                    self.assertTrue(val.endswith(",0"), f"{section} {line} should be transparent")
                    self.assertEqual(val.count(","), 3)
                    checked[section] += 1
                elif section in checked:
                    self.assertEqual(val.count(","), 2, f"{section} {line} should stay opaque")
                    checked[section] += 1
        for sec, count in checked.items():
            self.assertEqual(count, 2, f"expected 2 Background keys in {sec}")

    def test_apply_writes_files_and_is_idempotent(self):
        with tempfile.TemporaryDirectory() as tmp:
            u_dir = Path(tmp) / "union/styles/atom"
            s_path = Path(tmp) / "atom-settings-glass.colors"
            self.assertTrue(settings_skin.apply(DARK_PALETTE, union_dir=u_dir, scheme_path=s_path))
            self.assertTrue((u_dir / "metadata.json").is_file())
            self.assertTrue((u_dir / "contents/css/style.css").is_file())
            self.assertTrue(s_path.is_file())
            meta = json.loads((u_dir / "metadata.json").read_text())
            self.assertEqual(meta["input-type"], "css")
            self.assertEqual(meta["name"], "Atom")
            # Second run with identical palette does not rewrite anything
            self.assertFalse(settings_skin.apply(DARK_PALETTE, union_dir=u_dir, scheme_path=s_path))
            # Switching to light palette triggers update
            self.assertTrue(settings_skin.apply(LIGHT_PALETTE, union_dir=u_dir, scheme_path=s_path))


class InstallMaskingDryRunTests(unittest.TestCase):
    def test_systemsettings_desktop_entry(self):
        text = install.systemsettings_desktop()
        self.assertIn("X-AtomPlasma=true", text)
        self.assertIn("Name=Settings", text)
        self.assertIn("X-KDE-Shortcuts=Tools,Meta+I", text)
        self.assertIn("kcm_kscreen", text)

    def test_dry_run_plans_masking_without_writing_or_clobbering(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            apps = home / ".local/share/applications"
            shims = home / ".local/lib/atom/shims"
            env = home / ".config/plasma-workspace/env/atom-shims.sh"
            atom_bin = home / ".local/bin/atom-settings"
            p = install.Plan(dry=True)
            for tool in install.SHIM_TOOLS:
                p.link(shims / tool, ROOT / "bin/settings-route")
            p.write(env, install.shims_env(), ours_marker="X-AtomPlasma")
            p.write(apps / "systemsettings.desktop", install.systemsettings_desktop(), ours_marker="X-AtomPlasma")
            self.assertEqual(p.blocked, [])
            self.assertTrue(any("shims/kcmshell6" in line for line in p.done))
            self.assertTrue(any("atom-shims.sh" in line for line in p.done))
            self.assertTrue(any("systemsettings.desktop" in line for line in p.done))
            # Dry run wrote nothing
            self.assertFalse((shims / "systemsettings").exists())
            self.assertFalse(env.exists())
            self.assertFalse((apps / "systemsettings.desktop").exists())

            # Non-Atom desktop file in the way is blocked, not overwritten
            apps.mkdir(parents=True, exist_ok=True)
            (apps / "systemsettings.desktop").write_text("[Desktop Entry]\nName=Custom\n")
            p2 = install.Plan(dry=True)
            p2.write(apps / "systemsettings.desktop", install.systemsettings_desktop(), ours_marker="X-AtomPlasma")
            self.assertEqual(len(p2.blocked), 1)
            self.assertIn("isn't ours", p2.blocked[0])

            # settings_stale detects missing binary
            with mock.patch.object(install, "SETTINGS_BIN", atom_bin):
                if (ROOT / "pkg/atom-settings/CMakeLists.txt").exists():
                    self.assertTrue(install.settings_stale())


if __name__ == "__main__":
    unittest.main()
