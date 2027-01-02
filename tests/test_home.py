"""atom/home.py: the launcher's data (Steam's art per game, trimmed logos, hero depth maps, KActivities' usage)."""
import importlib.util
import io
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from atom import depth, home, util  # noqa: E402


def _make_rgba_logo(path, size=(200, 120), box=(30, 20, 150, 80), faint=None, extra_visible=None, interior=None):
    im = Image.new("RGBA", size, (0, 0, 0, 0))
    if box is not None:
        ImageDraw.Draw(im).rectangle((box[0], box[1], box[2] - 1, box[3] - 1), fill=(220, 180, 60, 255))
    for pt, a in (faint or ()):
        im.putpixel(pt, (255, 255, 255, a))
    for pt, a in (extra_visible or ()):
        im.putpixel(pt, (255, 255, 255, a))
    for pt, a in (interior or ()):
        im.putpixel(pt, (80, 90, 100, a))
    im.save(path, format="PNG")


def _make_hero(path, size=(320, 100), bg=(30, 60, 140), fg=(230, 60, 40), fg_box=(110, 20, 210, 90)):
    im = Image.new("RGB", size, bg)
    if fg_box is not None:
        ImageDraw.Draw(im).rectangle(fg_box, fill=fg)
    im.save(path, format="JPEG" if str(path).endswith((".jpg", ".jpeg")) else "PNG")


class _FakeModel:
    class Input:
        name = "pixel_values"

    def get_inputs(self):
        return [self.Input()]

    def run(self, _, feeds):
        x = feeds["pixel_values"]
        return [x[:, 0] - x[:, 2]]


class HomeData(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.art_cache = self.tmp / "cache/game-art"
        self.started = []
        for obj, name, v in (
            (home, "GAME_ART", self.art_cache),
            (home, "LIGHT", self.tmp / "cache/art-light.json"),
            (home, "OUT", self.tmp / "cache/launcher.json"),
            (home, "STEAM_USERDATA", self.tmp / "userdata"),
            (home, "CUSTOM_ART", self.tmp / "custom-art"),
            (util, "CACHE", self.tmp / "cache"),
            (util, "STATE", self.tmp / "state"),
            (depth, "VENV", self.tmp / "depth/venv"),
            (depth, "MODELS", self.tmp / "depth/models"),
            (depth, "DIR", self.tmp / "cache/depth"),
            (depth, "start_games", lambda: self.started.append(1)),
        ):
            self.enterContext(mock.patch.object(obj, name, v))
        self.addCleanup(lambda: ([f.close() for f in util._locks.values()], util._locks.clear()))
        apps = self.tmp / "applications"
        apps.mkdir()
        (apps / "Yakuza 0.desktop").write_text("[Desktop Entry]\nName=Yakuza 0\nExec=steam steam://rungameid/638970\n")
        (apps / "org.kde.konsole.desktop").write_text("[Desktop Entry]\nName=Konsole\nExec=konsole\n")
        sub = apps / "kde"
        sub.mkdir()
        (sub / "game.desktop").write_text("[Desktop Entry]\nExec=steam steam://rungameid/42\n")
        cache = self.tmp / "librarycache"
        flat = cache / "638970"
        flat.mkdir(parents=True)
        for n in ("library_600x900.jpg", "library_hero.jpg", "logo.png", "header.jpg"):
            (flat / n).write_bytes(b"x")
        hashed = cache / "42" / "0a1b"
        hashed.mkdir(parents=True)
        (hashed / "library_capsule.jpg").write_bytes(b"x")
        (cache / "42" / "ff09").mkdir()
        (cache / "42" / "ff09" / "library_hero.jpg").write_bytes(b"x")
        db = self.tmp / "database"
        c = sqlite3.connect(db)
        c.execute("create table ResourceScoreCache (usedActivity, initiatingAgent, targettedResource, scoreType, cachedScore, firstUpdate, lastUpdate)")
        rows = [(":global", "a", "applications:org.kde.konsole.desktop", 0, 10.5, 1, 100),
                ("x", "b", "applications:org.kde.konsole.desktop", 0, 2.0, 1, 300),
                (":global", "a", "file:///home/x.txt", 0, 5, 1, 400)]
        c.executemany("insert into ResourceScoreCache values (?,?,?,?,?,?,?)", rows)
        c.commit()
        c.close()
        self.apps, self.cache, self.db = [apps], cache, db

    def test_games_and_their_art(self):
        d = home.build(self.apps, self.cache, self.db)
        y = d["games"]["Yakuza 0.desktop"]
        self.assertEqual(y["appid"], "638970")
        self.assertTrue(y["portrait"].endswith("library_600x900.jpg"))
        self.assertTrue(y["header"].endswith("header.jpg"))
        g = d["games"]["kde-game.desktop"]           # a subfolder's file: its id joins the path with '-'
        self.assertTrue(g["portrait"].endswith("library_capsule.jpg"))      # hashed subfolders, the older name
        self.assertTrue(g["hero"].endswith("library_hero.jpg"))
        self.assertNotIn("logo", g)
        self.assertNotIn("org.kde.konsole.desktop", d["games"])

    def test_grid_art_for_non_steam_games_and_custom_picks(self):
        appid = 3993613248                           # a non-Steam game: rungameid = appid << 32 | 0x02000000
        (self.apps[0] / "Port.desktop").write_text(
            f"[Desktop Entry]\nName=Port\nExec=steam steam://rungameid/{appid << 32 | 0x02000000}\n")
        grid = self.tmp / "userdata" / "300" / "config" / "grid"
        grid.mkdir(parents=True)
        for n in (f"{appid}.png", f"{appid}p.jpg", f"{appid}_hero.png", f"{appid}_logo.png", f"{appid}_icon.png",
                  "638970_hero.jpg"):
            (grid / n).write_bytes(b"x")
        d = home.build(self.apps, self.cache, self.db, userdata=self.tmp / "userdata")
        p = d["games"]["Port.desktop"]
        self.assertEqual(p["header"], str(grid / f"{appid}.png"))
        self.assertEqual(p["portrait"], str(grid / f"{appid}p.jpg"))
        self.assertEqual(p["hero"], str(grid / f"{appid}_hero.png"))
        self.assertEqual(p["logo"], str(grid / f"{appid}_logo.png"))
        y = d["games"]["Yakuza 0.desktop"]           # a store game: the custom hero wins, the cache fills the rest
        self.assertEqual(y["hero"], str(grid / "638970_hero.jpg"))
        self.assertTrue(y["header"].endswith("header.jpg"))
        self.assertEqual(home.grid_art(1, self.tmp / "nope"), {})

    def test_custom_art_for_non_steam_apps_and_overrides(self):
        (self.apps[0] / "nadare-silver-palace.desktop").write_text(
            "[Desktop Entry]\nName=Silver Palace\nExec=nadare launch -p silver-palace\nCategories=Game;\n")
        custom = self.tmp / "game-art"
        sp = custom / "nadare-silver-palace"
        sp.mkdir(parents=True)
        for n in ("header.png", "hero.jpg", "logo.png", "portrait.webp"):
            (sp / n).write_bytes(b"x")
        # override one role of an existing Steam game
        y_override = custom / "Yakuza 0"
        y_override.mkdir(parents=True)
        (y_override / "header.png").write_bytes(b"x")
        # art for an uninstalled desktop id is ignored
        stale = custom / "ghost-game"
        stale.mkdir(parents=True)
        (stale / "header.png").write_bytes(b"x")

        d = home.build(self.apps, self.cache, self.db, userdata=self.tmp / "nope", custom=custom)
        entry = d["games"]["nadare-silver-palace.desktop"]
        self.assertNotIn("appid", entry)
        self.assertEqual(entry["header"], str(sp / "header.png"))
        self.assertEqual(entry["hero"], str(sp / "hero.jpg"))
        self.assertEqual(entry["logo"], str(sp / "logo.png"))
        self.assertEqual(entry["portrait"], str(sp / "portrait.webp"))
        self.assertEqual(d["games"]["Yakuza 0.desktop"]["header"], str(y_override / "header.png"))
        self.assertTrue(d["games"]["Yakuza 0.desktop"]["hero"].endswith("library_hero.jpg"))
        self.assertNotIn("ghost-game.desktop", d["games"])

        # the same role picked in Steam too: yours wins
        grid = self.tmp / "userdata" / "300" / "config" / "grid"
        grid.mkdir(parents=True)
        (grid / "638970.jpg").write_bytes(b"x")
        (grid / "638970_hero.jpg").write_bytes(b"x")
        d = home.build(self.apps, self.cache, self.db, userdata=self.tmp / "userdata", custom=custom)
        y = d["games"]["Yakuza 0.desktop"]
        self.assertEqual(y["header"], str(y_override / "header.png"))
        self.assertEqual(y["hero"], str(grid / "638970_hero.jpg"))

    def test_usage_adds_up_activities(self):
        u = home.build(self.apps, self.cache, self.db)["usage"]
        self.assertEqual(u["org.kde.konsole.desktop"], {"last": 300, "score": 12.5})
        self.assertEqual(len(u), 1)                  # files aren't apps

    def test_missing_sources_are_empty(self):
        d = home.build([], self.tmp / "nope", self.tmp / "nodb")
        self.assertEqual(d, {"games": {}, "usage": {}})


class TrimmedLogos(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.apps = self.tmp / "applications"
        self.apps.mkdir()
        self.cache = self.tmp / "librarycache"
        self.userdata = self.tmp / "userdata"
        self.custom = self.tmp / "custom-art"
        self.db = self.tmp / "nodb"
        self.art_cache = self.tmp / "cache/game-art"
        self.started = []
        for obj, name, v in (
            (home, "GAME_ART", self.art_cache),
            (home, "LIGHT", self.tmp / "cache/art-light.json"),
            (home, "OUT", self.tmp / "cache/launcher.json"),
            (home, "STEAM_CACHE", self.cache),
            (home, "STEAM_USERDATA", self.userdata),
            (home, "CUSTOM_ART", self.custom),
            (home, "ACTIVITY_DB", self.db),
            (util, "CACHE", self.tmp / "cache"),
            (util, "STATE", self.tmp / "state"),
            (depth, "VENV", self.tmp / "depth/venv"),
            (depth, "MODELS", self.tmp / "depth/models"),
            (depth, "DIR", self.tmp / "cache/depth"),
            (depth, "start_games", lambda: self.started.append(1)),
        ):
            self.enterContext(mock.patch.object(obj, name, v))
        self.addCleanup(lambda: ([f.close() for f in util._locks.values()], util._locks.clear()))

    def add_game(self, name, appid):
        (self.apps / f"{name}.desktop").write_text(f"[Desktop Entry]\nName={name}\nExec=steam steam://rungameid/{appid}\n")
        d = self.cache / str(appid)
        d.mkdir(parents=True, exist_ok=True)
        return d

    def test_trims_transparent_margins_with_alpha_over_24(self):
        d = self.add_game("Wukong", 100)
        _make_rgba_logo(
            d / "logo.png",
            size=(200, 120),
            box=(30, 20, 150, 80),
            faint=[((5, 5), 24), ((195, 115), 24)],          # alpha == 24: cut off
            extra_visible=[((150, 80), 25)],                  # alpha == 25: kept
            interior=[((40, 30), 10)],                        # too faint to see: gone
        )
        res = home.build([self.apps], self.cache, self.db, userdata=self.userdata, custom=self.custom)
        g = res["games"]["Wukong.desktop"]
        trimmed = Path(g["logo"])
        self.assertEqual(trimmed.parent, self.art_cache)
        self.assertTrue(trimmed.is_file())
        self.assertEqual(g["logoSize"], [121, 61])
        with Image.open(trimmed) as im:
            self.assertEqual(im.size, (121, 61))
            self.assertEqual(im.mode, "RGBA")
            self.assertEqual(im.getpixel((10, 10))[3], 0)
            self.assertEqual(im.getpixel((120, 60))[3], 1)     # a glow ends at nothing where it's cut: no edge of a picture
            self.assertEqual(im.getpixel((60, 30))[3], 255)

    def test_handles_la_palette_transparency_and_opaque_logos(self):
        # LA mode (like Lost Judgment)
        d_la = self.add_game("LA", 101)
        im_la = Image.new("LA", (120, 80), (0, 0))
        ImageDraw.Draw(im_la).rectangle((10, 15, 89, 54), fill=(240, 255))
        im_la.putpixel((2, 2), (255, 24))
        im_la.save(d_la / "logo.png", format="PNG")

        # Palette PNG with tRNS transparency
        d_p = self.add_game("Pal", 102)
        im_p = Image.new("P", (100, 90), 0)
        im_p.putpalette([0, 0, 0, 255, 0, 0] + [0] * 762)
        ImageDraw.Draw(im_p).rectangle((20, 10, 69, 49), fill=1)
        im_p.save(d_p / "logo.png", format="PNG", transparency=0)

        # Opaque RGB JPEG via custom art
        (self.apps / "Opaque.desktop").write_text("[Desktop Entry]\nName=Opaque\nExec=opaque\n")
        cdir = self.custom / "Opaque"
        cdir.mkdir(parents=True)
        Image.new("RGB", (90, 45), (50, 100, 150)).save(cdir / "logo.jpg", format="JPEG")

        res = home.build([self.apps], self.cache, self.db, userdata=self.userdata, custom=self.custom)["games"]
        self.assertEqual(res["LA.desktop"]["logoSize"], [80, 40])
        self.assertEqual(Path(res["LA.desktop"]["logo"]).parent, self.art_cache)
        self.assertEqual(res["Pal.desktop"]["logoSize"], [50, 40])
        self.assertEqual(Path(res["Pal.desktop"]["logo"]).parent, self.art_cache)
        self.assertEqual(res["Opaque.desktop"]["logoSize"], [90, 45])
        self.assertEqual(Path(res["Opaque.desktop"]["logo"]).parent, self.art_cache)

    def test_unmakeable_logos_fall_back_never_stop_others_and_never_retry(self):
        # 1. All-transparent (alpha <= 24): header readable -> stays original + original size
        d_empty = self.add_game("Invisible", 201)
        Image.new("RGBA", (180, 90), (255, 255, 255, 24)).save(d_empty / "logo.png", format="PNG")

        # 2. Truncated PNG: valid IHDR header (160x80) but truncated body -> stays original + [160, 80]
        d_trunc = self.add_game("Truncated", 202)
        buf = io.BytesIO()
        Image.new("RGBA", (160, 80), (10, 20, 30, 255)).save(buf, format="PNG")
        raw = buf.getvalue()
        (d_trunc / "logo.png").write_bytes(raw[:len(raw) // 2])

        # 3. Garbage bytes: size unreadable -> stays original, no logoSize
        d_bad = self.add_game("Broken", 203)
        (d_bad / "logo.png").write_bytes(b"not a png at all")

        # 4. Valid logo in the same run -> still trimmed
        d_ok = self.add_game("Good", 204)
        _make_rgba_logo(d_ok / "logo.png", size=(100, 100), box=(20, 25, 70, 65))

        res = home.build([self.apps], self.cache, self.db, userdata=self.userdata, custom=self.custom)["games"]
        self.assertEqual(res["Invisible.desktop"]["logo"], str(d_empty / "logo.png"))
        self.assertEqual(res["Invisible.desktop"]["logoSize"], [180, 90])
        self.assertEqual(res["Truncated.desktop"]["logo"], str(d_trunc / "logo.png"))
        self.assertEqual(res["Truncated.desktop"]["logoSize"], [160, 80])
        self.assertEqual(res["Broken.desktop"]["logo"], str(d_bad / "logo.png"))
        self.assertNotIn("logoSize", res["Broken.desktop"])
        self.assertEqual(Path(res["Good.desktop"]["logo"]).parent, self.art_cache)
        self.assertEqual(res["Good.desktop"]["logoSize"], [50, 40])

        # Second run with nothing changed: must not re-open or retry any of the four logos
        with mock.patch.object(home, "_trim_logo", side_effect=AssertionError("should not retry")):
            res2 = home.build([self.apps], self.cache, self.db, userdata=self.userdata, custom=self.custom)["games"]
        self.assertEqual(res2, res)

    def test_redoes_changed_source_rebuilds_deleted_copy_and_deletes_gone_games(self):
        d1 = self.add_game("Alpha", 301)
        d2 = self.add_game("Beta", 302)
        _make_rgba_logo(d1 / "logo.png", size=(120, 80), box=(10, 10, 50, 40))
        _make_rgba_logo(d2 / "logo.png", size=(120, 80), box=(20, 20, 70, 50))
        _make_hero(d2 / "library_hero.jpg")

        res1 = home.build([self.apps], self.cache, self.db, userdata=self.userdata, custom=self.custom)["games"]
        alpha_old = Path(res1["Alpha.desktop"]["logo"])
        beta_logo = Path(res1["Beta.desktop"]["logo"])
        self.assertEqual(res1["Alpha.desktop"]["logoSize"], [40, 30])
        self.assertTrue(alpha_old.is_file() and beta_logo.is_file())

        # Pretend Beta also had a cached near map
        beta_near = self.art_cache / f"{home.near_key(str(d2 / 'library_hero.jpg'))}-near.png"
        Image.new("L", (774, 242), 120).save(beta_near, format="PNG")

        # Change Alpha's source logo
        _make_rgba_logo(d1 / "logo.png", size=(120, 80), box=(5, 5, 95, 65))
        res2 = home.build([self.apps], self.cache, self.db, userdata=self.userdata, custom=self.custom)["games"]
        alpha_new = Path(res2["Alpha.desktop"]["logo"])
        self.assertNotEqual(alpha_new, alpha_old)
        self.assertEqual(res2["Alpha.desktop"]["logoSize"], [90, 60])
        self.assertFalse(alpha_old.exists(), "stale logo from changed source must be deleted")
        self.assertTrue(alpha_new.is_file() and beta_logo.is_file() and beta_near.is_file())

        # Manual deletion of cached PNG triggers rebuild even when logos.json still mentions it
        alpha_new.unlink()
        res3 = home.build([self.apps], self.cache, self.db, userdata=self.userdata, custom=self.custom)["games"]
        self.assertTrue(Path(res3["Alpha.desktop"]["logo"]).is_file())

        # Uninstall Beta: both its trimmed logo and near map must be deleted
        (self.apps / "Beta.desktop").unlink()
        res4 = home.build([self.apps], self.cache, self.db, userdata=self.userdata, custom=self.custom)["games"]
        self.assertNotIn("Beta.desktop", res4)
        self.assertFalse(beta_logo.exists())
        self.assertFalse(beta_near.exists())
        self.assertTrue(alpha_new.is_file())

    def test_unwritable_cache_falls_back_to_original_with_original_size(self):
        d = self.add_game("Locked", 350)
        _make_rgba_logo(d / "logo.png", size=(140, 70), box=(30, 15, 90, 55))
        self.art_cache.parent.mkdir(parents=True, exist_ok=True)
        self.art_cache.write_text("")           # (a file where the folder goes: nobody can write in it, root either)
        res = home.build([self.apps], self.cache, self.db, userdata=self.userdata, custom=self.custom)["games"]
        g = res["Locked.desktop"]
        self.assertEqual(g["logo"], str(d / "logo.png"))
        self.assertEqual(g["logoSize"], [140, 70])

    def test_warm_launcher_data_stays_lazy_without_pil_or_subprocess(self):
        # Build a clean isolated HOME with one real game (valid logo + valid hero + existing near)
        h = self.tmp / "lazy-home"
        apps = h / ".local/share/applications"
        apps.mkdir(parents=True)
        (apps / "Game.desktop").write_text("[Desktop Entry]\nName=Game\nExec=steam steam://rungameid/500\n")
        gdir = h / ".local/share/Steam/appcache/librarycache/500"
        gdir.mkdir(parents=True)
        _make_rgba_logo(gdir / "logo.png", size=(120, 80), box=(10, 10, 80, 60))
        _make_hero(gdir / "library_hero.jpg")

        env = dict(os.environ, HOME=str(h), XDG_DATA_HOME=str(h / ".local/share"),
                   XDG_CONFIG_HOME=str(h / ".config"), XDG_CACHE_HOME=str(h / ".cache"))
        # Cold run populates caches
        subprocess.run([sys.executable, str(ROOT / "rice.py"), "launcher-data"], env=env, check=True, capture_output=True)

        # Warm run in a fresh interpreter must not import PIL, numpy, or subprocess
        probe = (
            f"import io, json, sys, contextlib; sys.path.insert(0, {str(ROOT)!r}); "
            "import rice\n"
            "with contextlib.redirect_stdout(io.StringIO()):\n"
            "    rice.main(['launcher-data'])\n"
            "print(json.dumps([m for m in ('PIL', 'numpy', 'onnxruntime', 'subprocess') if m in sys.modules]))"
        )
        out = subprocess.run([sys.executable, "-c", probe], env=env, check=True, capture_output=True, text=True).stdout
        self.assertEqual(json.loads(out), [])


class HeroDepthPipeline(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.apps = self.tmp / "applications"
        self.apps.mkdir()
        self.cache = self.tmp / "librarycache"
        self.userdata = self.tmp / "userdata"
        self.custom = self.tmp / "custom-art"
        self.db = self.tmp / "nodb"
        self.art_cache = self.tmp / "cache/game-art"
        self.venv = self.tmp / "depth/venv"
        self.models = self.tmp / "depth/models"
        self.depth_dir = self.tmp / "cache/depth"
        self.started = []
        for obj, name, v in (
            (home, "GAME_ART", self.art_cache),
            (home, "LIGHT", self.tmp / "cache/art-light.json"),
            (home, "OUT", self.tmp / "cache/launcher.json"),
            (home, "STEAM_CACHE", self.cache),
            (home, "STEAM_USERDATA", self.userdata),
            (home, "CUSTOM_ART", self.custom),
            (home, "ACTIVITY_DB", self.db),
            (util, "CACHE", self.tmp / "cache"),
            (util, "STATE", self.tmp / "state"),
            (depth, "VENV", self.venv),
            (depth, "MODELS", self.models),
            (depth, "DIR", self.depth_dir),
            (depth, "start_games", lambda: self.started.append(1)),
        ):
            self.enterContext(mock.patch.object(obj, name, v))
        self.addCleanup(lambda: ([f.close() for f in util._locks.values()], util._locks.clear()))
        spec = importlib.util.spec_from_file_location("depth_games_test", ROOT / "bin/depth.py")
        self.job = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.job)

    def install_fake_runtime(self, with_venv=True, with_model=True):
        if with_venv:
            (self.venv / "bin").mkdir(parents=True, exist_ok=True)
            (self.venv / "bin/python").write_text("#!/bin/sh\nexit 0\n")
            (self.venv / "bin/python").chmod(0o755)
            (self.venv / ".atom-depth").write_text("fake\n")
        if with_model:
            self.models.mkdir(parents=True, exist_ok=True)
            depth.model_path().write_bytes(b"fake-model")

    def add_game(self, name, appid):
        (self.apps / f"{name}.desktop").write_text(f"[Desktop Entry]\nName={name}\nExec=steam steam://rungameid/{appid}\n")
        d = self.cache / str(appid)
        d.mkdir(parents=True, exist_ok=True)
        return d

    def test_never_starts_or_downloads_unless_runtime_and_model_exist(self):
        d = self.add_game("Solo", 401)
        _make_hero(d / "library_hero.jpg")

        # Neither installed
        home.write(dirs=[self.apps], cache=self.cache, db=self.db, userdata=self.userdata, custom=self.custom)
        self.assertEqual(self.started, [])
        with mock.patch.object(self.job, "setup", side_effect=AssertionError("must not download")), \
                mock.patch.object(self.job, "build_venv", side_effect=AssertionError("must not build venv")), \
                mock.patch.object(self.job, "download", side_effect=AssertionError("must not download")):
            self.assertEqual(self.job.games(), 0)

        # Only model, no venv
        self.install_fake_runtime(with_venv=False, with_model=True)
        home.write(dirs=[self.apps], cache=self.cache, db=self.db, userdata=self.userdata, custom=self.custom)
        self.assertEqual(self.started, [])

        # Only venv, no model
        depth.model_path().unlink()
        self.install_fake_runtime(with_venv=True, with_model=False)
        home.write(dirs=[self.apps], cache=self.cache, db=self.db, userdata=self.userdata, custom=self.custom)
        self.assertEqual(self.started, [])

        # Both installed: now launcher-data triggers the background job
        self.install_fake_runtime(with_venv=True, with_model=True)
        home.write(dirs=[self.apps], cache=self.cache, db=self.db, userdata=self.userdata, custom=self.custom)
        self.assertEqual(self.started, [1])

    def test_games_compute_writes_launcher_json_skips_broken_and_handles_changes(self):
        self.install_fake_runtime()
        d_ok1 = self.add_game("Wukong", 501)
        d_bad = self.add_game("Corrupt", 502)
        d_ok2 = self.add_game("Wide", 503)
        _make_hero(d_ok1 / "library_hero.jpg", size=(640, 207))   # ~1920x620 ratio -> 774x250
        _make_rgba_logo(d_ok1 / "logo.png", size=(100, 60), box=(10, 10, 90, 50))
        (d_bad / "library_hero.jpg").write_bytes(b"broken hero bytes")
        _make_hero(d_ok2 / "library_hero.jpg", size=(160, 90))    # 16:9 -> 774x435

        home.write(dirs=[self.apps], cache=self.cache, db=self.db, userdata=self.userdata, custom=self.custom)
        self.assertEqual(self.started, [1])
        before = json.loads(home.OUT.read_text())["games"]
        self.assertNotIn("near", before["Wukong.desktop"])
        self.assertNotIn("near", before["Wide.desktop"])

        opened = []
        with mock.patch.object(depth, "session", lambda path: opened.append(path) or _FakeModel()):
            rc = self.job.games_compute(dirs=[self.apps], cache=self.cache, db=self.db,
                                        userdata=self.userdata, custom=self.custom, art_cache=self.art_cache)
        self.assertEqual(rc, 0)
        self.assertEqual(len(opened), 1, "model session opens once per batch")

        after = json.loads(home.OUT.read_text())["games"]
        self.assertIn("near", after["Wukong.desktop"])
        self.assertIn("near", after["Wide.desktop"])
        self.assertNotIn("near", after["Corrupt.desktop"])

        p1 = Path(after["Wukong.desktop"]["near"])
        p2 = Path(after["Wide.desktop"]["near"])
        with Image.open(p1) as im1, Image.open(p2) as im2:
            self.assertEqual((im1.mode, im1.size), ("L", (774, 250)))
            self.assertEqual((im2.mode, im2.size), ("L", (774, 435)))

        # Nothing missing anymore (Corrupt is marked failed): launcher-data must NOT start the job again
        self.started.clear()
        home.write(dirs=[self.apps], cache=self.cache, db=self.db, userdata=self.userdata, custom=self.custom)
        self.assertEqual(self.started, [])

        # Replace Corrupt's broken hero with a valid image & change Wukong's hero
        fail_files = list(self.art_cache.glob("*-near.failed"))
        self.assertEqual(len(fail_files), 1)
        _make_hero(d_bad / "library_hero.jpg", size=(200, 100))
        _make_hero(d_ok1 / "library_hero.jpg", size=(320, 100), fg_box=(20, 10, 120, 90))

        home.write(dirs=[self.apps], cache=self.cache, db=self.db, userdata=self.userdata, custom=self.custom)
        self.assertEqual(self.started, [1])
        self.assertFalse(p1.exists(), "old near map deleted when source hero changes")
        self.assertFalse(fail_files[0].exists(), "old failed marker deleted when source hero changes")
        mid = json.loads(home.OUT.read_text())["games"]
        self.assertNotIn("near", mid["Wukong.desktop"])
        self.assertIn("near", mid["Wide.desktop"])

        with mock.patch.object(depth, "session", lambda path: _FakeModel()):
            self.assertEqual(
                self.job.games_compute(dirs=[self.apps], cache=self.cache, db=self.db,
                                       userdata=self.userdata, custom=self.custom, art_cache=self.art_cache),
                0,
            )
        rebuilt = json.loads(home.OUT.read_text())["games"]
        self.assertIn("near", rebuilt["Wukong.desktop"])
        self.assertIn("near", rebuilt["Corrupt.desktop"])
        with Image.open(rebuilt["Corrupt.desktop"]["near"]) as im_c:
            self.assertEqual((im_c.mode, im_c.size), ("L", (774, 387)))

        # Remove Wide: its near map must be deleted
        (self.apps / "Wide.desktop").unlink()
        home.write(dirs=[self.apps], cache=self.cache, db=self.db, userdata=self.userdata, custom=self.custom)
        self.assertFalse(p2.exists())

    def test_session_open_error_does_not_mark_valid_heroes_failed(self):
        self.install_fake_runtime()
        d = self.add_game("Valid", 510)
        _make_hero(d / "library_hero.jpg")
        with mock.patch.object(depth, "session", side_effect=RuntimeError("model load boom")):
            rc = self.job.games_compute(dirs=[self.apps], cache=self.cache, db=self.db,
                                        userdata=self.userdata, custom=self.custom, art_cache=self.art_cache)
        self.assertEqual(rc, 1)
        self.assertEqual(list(self.art_cache.glob("*-near.failed")), [])

    def test_games_job_one_at_a_time_lock_and_subprocess_end_to_end(self):
        import fcntl
        self.install_fake_runtime()
        self.depth_dir.mkdir(parents=True, exist_ok=True)
        lock_path = self.depth_dir / "games.lock"
        again_path = self.depth_dir / "games.again"
        with open(lock_path, "a+") as f:
            fcntl.flock(f, fcntl.LOCK_EX)
            with mock.patch.object(self.job.subprocess, "run", side_effect=AssertionError("must not run while locked")):
                self.assertEqual(self.job.games(), 0)
            self.assertTrue(again_path.exists())

        # End-to-end subprocess test in a completely isolated HOME with a fake venv python + fake onnxruntime
        h = self.tmp / "e2e-home"
        apps = h / ".local/share/applications"
        apps.mkdir(parents=True)
        (apps / "E2E.desktop").write_text("[Desktop Entry]\nName=E2E\nExec=steam steam://rungameid/601\n")
        gdir = h / ".local/share/Steam/appcache/librarycache/601"
        gdir.mkdir(parents=True)
        _make_rgba_logo(gdir / "logo.png", size=(160, 100), box=(20, 20, 100, 70))
        _make_hero(gdir / "library_hero.jpg", size=(320, 103))

        venv_bin = h / ".local/share/atom-plasma/depth/venv/bin"
        venv_bin.mkdir(parents=True)
        (h / ".local/share/atom-plasma/depth/venv/.atom-depth").write_text("fake\n")
        models = h / ".local/share/atom-plasma/depth/models"
        models.mkdir(parents=True)
        (models / depth.MODEL["file"]).write_bytes(b"fake-onnx")

        # Fake venv python: drops -I, injects a fake onnxruntime module, runs bin/depth.py games-compute
        fake_py = venv_bin / "python"
        fake_py.write_text(
            f"#!{sys.executable}\n"
            "import runpy, sys, types\n"
            "args = [a for a in sys.argv[1:] if a != '-I']\n"
            "mod = types.ModuleType('onnxruntime')\n"
            "class SessionOptions:\n"
            "    intra_op_num_threads = 1\n"
            "    inter_op_num_threads = 1\n"
            "    log_severity_level = 3\n"
            "class _In:\n"
            "    name = 'pixel_values'\n"
            "class InferenceSession:\n"
            "    def __init__(self, path, opts, providers=None): pass\n"
            "    def get_inputs(self): return [_In()]\n"
            "    def run(self, _, feeds):\n"
            "        x = feeds['pixel_values']\n"
            "        return [x[:, 0] - x[:, 2]]\n"
            "mod.SessionOptions = SessionOptions\n"
            "mod.InferenceSession = InferenceSession\n"
            "sys.modules['onnxruntime'] = mod\n"
            "sys.argv = args\n"
            "runpy.run_path(args[0], run_name='__main__')\n"
        )
        fake_py.chmod(0o755)

        env = dict(os.environ, HOME=str(h), XDG_DATA_HOME=str(h / ".local/share"),
                   XDG_CONFIG_HOME=str(h / ".config"), XDG_CACHE_HOME=str(h / ".cache"),
                   ATOM_DEPTH_CACHE=str(h / ".cache/rice/depth"))
        # Run bin/depth.py games synchronously in the isolated HOME
        r = subprocess.run([sys.executable, str(ROOT / "bin/depth.py"), "games"],
                           env=env, capture_output=True, text=True, check=True)
        self.assertEqual(r.returncode, 0)
        out_json = json.loads((h / ".cache/rice/launcher.json").read_text())
        g = out_json["games"]["E2E.desktop"]
        self.assertEqual(g["logoSize"], [80, 50])
        self.assertEqual(Path(g["logo"]).parent, h / ".cache/rice/game-art")
        self.assertIn("near", g)
        near_path = Path(g["near"])
        self.assertEqual(near_path.parent, h / ".cache/rice/game-art")
        with Image.open(near_path) as nim:
            self.assertEqual((nim.mode, nim.size), ("L", (774, 249)))
        self.assertFalse((h / ".cache/rice/depth/status.json").exists(), "games job must not touch Customize status")

    def test_games_job_runs_second_round_when_again_is_touched(self):
        self.install_fake_runtime()
        self.depth_dir.mkdir(parents=True, exist_ok=True)
        again_path = self.depth_dir / "games.again"
        calls = []

        def fake_run(cmd, **kwargs):
            calls.append(cmd)
            if len(calls) == 1:
                again_path.touch()
            return subprocess.CompletedProcess(cmd, 0, "", "")

        with mock.patch.object(self.job.subprocess, "run", side_effect=fake_run), \
                mock.patch.object(os, "nice", lambda n: None):
            self.assertEqual(self.job.games(), 0)
        self.assertEqual(len(calls), 2)
        self.assertEqual(calls[0][1:], ["-I", str(ROOT / "bin/depth.py"), "games-compute"])
        self.assertFalse(again_path.exists())


class SteamPlaytime(unittest.TestCase):
    def test_reads_playtime_and_last_played(self):
        import tempfile
        from atom import home
        with tempfile.TemporaryDirectory() as d:
            cfg = Path(d) / "123" / "config"
            cfg.mkdir(parents=True)
            (cfg / "localconfig.vdf").write_text('''"UserLocalConfigStore"
{
	"Software" { "Valve" { "Steam" { "apps" {
		"2358720"
		{
			"LastPlayed"		"1791970303"
			"Playtime"		"3430"
		}
		"638970"
		{
			"Playtime"		"88"
		}
	} } } }
}
''')
            got = home.steam_playtime(Path(d))
        self.assertEqual(got["2358720"], {"played": 3430, "lastPlayed": 1791970303})
        self.assertEqual(got["638970"], {"played": 88})

    def test_no_steam(self):
        from atom import home
        self.assertEqual(home.steam_playtime(Path("/nonexistent/steam")), {})


if __name__ == "__main__":
    unittest.main()
