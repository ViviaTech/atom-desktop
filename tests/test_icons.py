"""The icon themes the Customize page shows (atom/icons.py installed): what's in the icon folders, found as it runs."""
import contextlib
import io
import json
import os
import shutil
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import api  # noqa: F401  (puts the repo on sys.path)
import rice
from atom import icons, undo, util, walls

FOUR = ("folder", "web-browser", "utilities-terminal", "preferences-system")


class Icons(unittest.TestCase):
    def setUp(self):
        self.t = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.sys, self.own = self.t / "usr/icons", self.t / "home/icons"
        for p in (mock.patch.dict(os.environ, XDG_DATA_DIRS=str(self.t / "usr"), XDG_DATA_HOME=str(self.t / "home")),
                  mock.patch.object(Path, "home", lambda: self.t / "nobody"),
                  mock.patch.object(icons, "SRC", self.sys / "Papirus"), mock.patch.object(icons, "STATE", self.t / "colours.json"),
                  mock.patch.object(util, "SETTINGS", self.t / "settings.json"), mock.patch.object(util, "STATE", self.t),
                  mock.patch.object(util, "CACHE", self.t / "cache"), mock.patch.object(util, "_locks", {})):
            self.enterContext(p)
        icons._theme.cache_clear()
        self.addCleanup(icons._theme.cache_clear)

    def theme(self, tid, names=FOUR, where=None, head="", dirs=(("48x48/x", "Size=48"),), ext="svg"):
        """A theme's folder with an icon of each name in each of its folders."""
        d = (where or self.sys) / tid
        d.mkdir(parents=True, exist_ok=True)
        (d / "index.theme").write_text(f"[Icon Theme]\nName={tid.title()}\nDirectories={','.join(n for n, _ in dirs)}\n{head}\n"
                                       + "".join(f"[{n}]\n{size}\n" for n, size in dirs))
        for n, _ in dirs:
            (d / n).mkdir(parents=True, exist_ok=True)
            for i in names:
                (d / n / f"{i}.{ext}").write_text("<svg/>")
        return d

    def ids(self):
        return [t["id"] for t in icons.installed()]

    def test_every_theme_there_is_after_atoms_own(self):
        self.theme("zed")
        self.theme("able", where=self.own, ext="png")
        found = icons.installed()
        self.assertEqual([(t["id"], t["name"], t["atoms"]) for t in found],
                         [(icons.ATOMS, "Atom's coloured set", True), ("able", "Able", False), ("zed", "Zed", False)])
        self.assertEqual([Path(f).name for f in found[1]["samples"]], [n + ".png" for n in FOUR])

    def test_not_what_has_no_icons_to_show(self):
        self.theme("cursors", dirs=())
        self.theme("hidden", head="Hidden=true")
        self.theme("empty", names=())
        self.theme("hicolor", names=())
        (self.sys / "broken").mkdir()
        (self.sys / "broken/index.theme").write_text("not one\n[")
        (self.sys / "a file").write_text("")
        self.assertEqual(self.ids(), [icons.ATOMS])

    def test_what_a_theme_lacks_comes_from_the_ones_it_builds_on(self):
        self.theme("base")
        self.theme("dark", names=("folder",), head="Inherits=light,base")
        self.theme("light", names=(), head="Inherits=dark")        # (they name each other: no endless round)
        dark = next(t for t in icons.installed() if t["id"] == "dark")
        self.assertEqual([Path(f).relative_to(self.sys).parts[0] for f in dark["samples"]], ["dark", "base", "base", "base"])

    def test_the_picture_nearest_the_size_shown(self):
        self.theme("many", dirs=(("16", "Size=16"), ("odd", "Size=large"), ("32x2", "Size=32\nScale=2"), ("256", "Size=256"), ("s", "Size=48\nScale=1.25")))
        self.assertEqual(Path(icons.picture("many", ["folder"])).parent.name, "32x2")
        self.assertEqual(Path(icons.picture("many", ["folder"], 60)).parent.name, "s")

    def test_two_of_one_name_say_which(self):
        for i in ("blue", "red"):
            d = self.theme(i)
            (d / "index.theme").write_text((d / "index.theme").read_text().replace(i.title(), "Family"))
        self.assertEqual([t["name"] for t in icons.installed()][1:], ["blue", "red"])

    def test_atoms_own_needs_papirus(self):
        self.assertTrue(icons.installed()[0]["missing"])
        self.theme("Papirus")
        self.theme("Papirus-Dark")
        icons._theme.cache_clear()
        there = icons.installed()[0]
        self.assertFalse(there["missing"])
        self.assertEqual(len(there["samples"]), 4)

    def command(self, *args):
        out = io.StringIO()
        with contextlib.redirect_stdout(out), mock.patch.object(walls, "CURRENT", self.t / "none"), mock.patch.object(walls, "walls", lambda: []), \
                mock.patch.object(undo, "desk_now", lambda bars: {"look": None, "set": []}), mock.patch.object(icons, "use_theme") as used:
            try:
                rice.command("icons", ["icons", *args], "focused", None)
                code = 0
            except SystemExit as e:
                code = e.code or 0
        return code, out.getvalue(), [c.args[0] for c in used.call_args_list]

    def test_the_command(self):
        self.theme("zed")
        code, out, used = self.command("--json")
        self.assertEqual((code, [t["id"] for t in json.loads(out)["themes"]], used), (0, [icons.ATOMS, "zed"], []))
        self.assertEqual(self.command("ZED"), (0, "zed\n", ["zed"]))     # (without a wallpaper too)
        self.assertEqual(util.settings()["icons"]["set"], "zed")
        self.assertIn("* zed", self.command()[1])
        self.assertIn("Papirus icon theme first", self.command(icons.ATOMS)[0])     # it isn't there: said, and nothing changes
        self.assertIn("icons.set is one of", self.command("nope")[0])
        self.assertEqual(util.settings()["icons"]["set"], "zed")

    def test_installed_disk_cache_hits_and_invalidates(self):
        self.theme("zed")
        first = icons.installed()
        cache_file = util.CACHE / "icons.json"
        self.assertTrue(cache_file.is_file())

        # Warm call hits disk cache without scanning or parsing index.theme
        with mock.patch.object(icons, "_theme", side_effect=AssertionError("should hit cache")), \
                mock.patch.object(icons, "picture", side_effect=AssertionError("should hit cache")):
            self.assertEqual(icons.installed(), first)

        # Adding a theme invalidates the cache (even without clearing _theme cache manually)
        self.theme("nova", where=self.own)
        self.assertIn("nova", self.ids())

        # Updating a theme's index.theme invalidates the cache
        idx = self.own / "nova/index.theme"
        idx.write_text(idx.read_text().replace("Name=Nova", "Name=Nova Renamed"))
        st = idx.stat()
        os.utime(idx, ns=(st.st_atime_ns, st.st_mtime_ns + 1_000_000_000))
        self.assertEqual(next(t["name"] for t in icons.installed() if t["id"] == "nova"), "Nova Renamed")

        # Removing a cached sample icon invalidates the cache
        sample = Path(next(t["samples"][0] for t in icons.installed() if t["id"] == "nova"))
        sample.unlink()
        self.assertNotIn(str(sample), next(t["samples"] for t in icons.installed() if t["id"] == "nova"))

        # Removing a theme invalidates the cache
        shutil.rmtree(self.own / "nova")
        self.assertNotIn("nova", self.ids())

        # Installing Papirus + switching accent updates Atom's coloured set without rescanning
        pap = self.theme("Papirus")
        self.theme("Papirus-Dark")
        places = pap / "64x64/places"
        places.mkdir(parents=True)
        (places / "folder-red.svg").write_text('<svg><path fill="#cc2222"/></svg>')
        (places / "folder-green.svg").write_text('<svg><path fill="#22cc22"/></svg>')
        red = icons.installed("#ee2222")[0]
        self.assertFalse(red["missing"])
        self.assertEqual(Path(red["samples"][0]).name, "folder-red.svg")
        with mock.patch.object(icons, "_theme", side_effect=AssertionError("accent change should reuse theme scan")):
            green = icons.installed("#22ee22")[0]
            plain = icons.installed("")[0]
        self.assertEqual(Path(green["samples"][0]).name, "folder-green.svg")
        self.assertEqual(Path(plain["samples"][0]).name, "folder.svg")

        # Corrupt disk cache recovers cleanly
        cache_file.write_text("{broken")
        self.assertEqual(self.ids(), [icons.ATOMS, "Papirus", "Papirus-Dark", "zed"])
