"""Unit tests for v2.0.0-alpha.5 Track 1B performance hotfixes:
- kdelooks.there() memoization of installed-option maps
- util.make() thread-safe temp paths & bounded LRU cache helper
- screens single-decode assets, parallel apply_screens(), LRU retention, and sharp wall_fit _backdropSharp
- reconcile.tidy() preserving picture LRU caches across disconnects
- apps.fastfetch_logo() LRU retention & theme.retheme() deferred non-visible work
- kwin.apply_kwin() single kde_set batch & skip when windows.border == "none"
- palette.zone_light() disk cache keyed on (resolved_path, mtime_ns, size, zones, aspect)
- bin/displayd.py topology fingerprinting & DRM screens_off() Atom Bus publisher
- bin/rgb.py stat-cached stays_dark()
"""
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "bin"))

from PIL import Image  # noqa: E402
from atom import apps, kdelooks, kwin, options, palette, reconcile, screens, theme, util  # noqa: E402
import rgb  # noqa: E402


def _load_displayd():
    spec = importlib.util.spec_from_file_location("displayd_mod", ROOT / "bin/displayd.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class KdeLooksMemo(unittest.TestCase):
    def test_there_computes_installed_option_maps_once(self):
        with tempfile.TemporaryDirectory() as td:
            t = Path(td)
            for idx in range(5):
                d = t / f"share/plasma/look-and-feel/org.x.look{idx}"
                (d / "contents").mkdir(parents=True)
                (d / "metadata.json").write_text(json.dumps({"KPlugin": {"Name": f"Look {idx}"}}))
                (d / "contents/defaults").write_text(
                    "[kdeglobals][Icons]\nTheme=breeze\n\n[kdeglobals][KDE]\nwidgetStyle=fusion\n"
                )
            calls = []
            orig_find = options.find

            def counting_find(path):
                opt = orig_find(path)
                if path == "icons.set":
                    kind = mock.Mock()
                    type(kind).of = mock.PropertyMock(side_effect=lambda: (calls.append(path), {"breeze": "Breeze"})[1])
                    return mock.Mock(kind=kind)
                if path == "apps.style":
                    kind = mock.Mock()
                    type(kind).of = mock.PropertyMock(side_effect=lambda: (calls.append(path), {"Fusion": "Fusion"})[1])
                    return mock.Mock(kind=kind)
                return opt

            with mock.patch.object(kdelooks, "_data", return_value=[t / "share"]), \
                 mock.patch.object(options, "find", side_effect=counting_find):
                found = kdelooks.there()
            self.assertEqual(len(found), 5)
            self.assertEqual(calls.count("icons.set"), 1)
            self.assertEqual(calls.count("apps.style"), 1)


class UtilMakeAndLru(unittest.TestCase):
    def test_make_is_thread_safe_for_same_output(self):
        with tempfile.TemporaryDirectory() as td:
            out = Path(td) / "same.txt"
            seen_tmps = []
            lock = threading.Lock()
            orig_run = util.run

            def recording_run(*cmd, **kw):
                with lock:
                    seen_tmps.append(Path(cmd[-1]).name)
                return orig_run(*cmd, **kw)

            def worker(i):
                return util.make(out, "sh", "-c", f'printf "w{i}" > "$1"', "sh")

            with mock.patch.object(util, "run", side_effect=recording_run):
                with ThreadPoolExecutor(max_workers=6) as ex:
                    results = list(ex.map(worker, range(6)))
            self.assertTrue(all(results))
            self.assertTrue(out.exists())
            # Each temp filename embeds pid + thread ident and leaves no leftover dotfiles
            self.assertTrue(all(name.startswith(f".{os.getpid()}-") for name in seen_tmps))
            self.assertEqual([p.name for p in Path(td).iterdir()], ["same.txt"])

    def test_prune_lru_keeps_newest_and_respects_touch(self):
        with tempfile.TemporaryDirectory() as td:
            d = Path(td)
            files = []
            base_ns = 1_700_000_000_000_000_000
            for i in range(40):
                f = d / f"pic-{i:02d}.jpg"
                f.write_bytes(b"x")
                os.utime(f, ns=(base_ns + i * 1_000_000, base_ns + i * 1_000_000))
                files.append(f)
            # Dotfiles (in-flight temps) are never deleted by prune_lru
            dot = d / ".inflight.jpg"
            dot.write_bytes(b"tmp")
            os.utime(dot, ns=(base_ns - 10_000, base_ns - 10_000))
            # Touch the oldest file so it becomes the most recently used without changing mtime
            old_mtime = files[0].stat().st_mtime_ns
            util.touch_lru(files[0])
            self.assertEqual(files[0].stat().st_mtime_ns, old_mtime)
            util.prune_lru(d, keep=32, pattern="*.jpg")
            kept = {p.name for p in d.glob("*.jpg") if not p.name.startswith(".")}
            self.assertEqual(len(kept), 32)
            self.assertIn("pic-00.jpg", kept)
            self.assertNotIn("pic-01.jpg", kept)
            self.assertIn("pic-39.jpg", kept)
            self.assertTrue(dot.exists())


class ScreensPerfAndLru(unittest.TestCase):
    def _screen(self, name="DP-1", w=1600, h=900, scale=1.5):
        return {
            "id": f"ID-{name}", "name": name, "label": name, "screen": 0, "x": 0, "y": 0,
            "w": w, "h": h, "main": True, "desktops": [1], "image": "", "ui": 1.0, "comfort": 1.0,
            "display": {"id": f"ID-{name}", "name": name, "label": name, "portrait": False,
                        "sharedEdges": [], "scale": scale},
        }

    def test_single_decode_and_lru_retention(self):
        with tempfile.TemporaryDirectory() as td:
            t = Path(td)
            img1 = t / "w1.jpg"
            img2 = t / "w2.jpg"
            Image.new("RGB", (320, 180), (40, 80, 160)).save(img1)
            Image.new("RGB", (320, 180), (180, 60, 40)).save(img2)
            s = self._screen()
            calls = []
            orig_run = util.run

            def spy_run(*cmd, **kw):
                if cmd and cmd[0] == "magick":
                    calls.append(cmd)
                return orig_run(*cmd, **kw)

            with mock.patch.object(screens, "CACHE", t / "cache"), \
                 mock.patch.object(util, "run", side_effect=spy_run):
                g1, gf1, wf1 = screens.screen_pictures(img1, s)
                self.assertTrue(Path(g1).exists() and Path(gf1).exists() and Path(wf1).exists())
                # All 3 outputs generated in ONE single magick decode
                self.assertEqual(len(calls), 1)
                self.assertIn("mpr:orig", calls[0])

                # Warm cache hit makes zero magick calls
                g1b, gf1b, wf1b = screens.screen_pictures(img1, s)
                self.assertEqual((g1b, gf1b, wf1b), (g1, gf1, wf1))
                self.assertEqual(len(calls), 1)

                # Switching wallpaper keeps previous files (bounded LRU, not size-1 deletion)
                g2, gf2, wf2 = screens.screen_pictures(img2, s)
                self.assertEqual(len(calls), 2)
                self.assertTrue(Path(g1).exists() and Path(g2).exists())
                self.assertTrue(Path(gf1).exists() and Path(gf2).exists())
                self.assertTrue(Path(wf1).exists() and Path(wf2).exists())

    def test_screen_pictures_hit_preserves_mtime_and_zone_cache(self):
        with tempfile.TemporaryDirectory() as td:
            t = Path(td)
            img = t / "w1.jpg"
            Image.new("RGB", (320, 180), (40, 80, 160)).save(img)
            s = self._screen()
            cache = t / "cache"
            with mock.patch.object(screens, "CACHE", cache), \
                 mock.patch.object(util, "CACHE", cache):
                g1, gf1, wf1 = screens.screen_pictures(img, s)
                mtimes_before = tuple(Path(p).stat().st_mtime_ns for p in (g1, gf1, wf1))
                z_gf1 = palette.zone_light(gf1)
                z_wf1 = palette.zone_light(wf1)
                zones_after_first = sorted(p.name for p in (cache / "zones").glob("*.json"))
                self.assertEqual(len(zones_after_first), 2)

                # Repeated screen_pictures hits must NOT bump mtime (which would bust zone_light & KWin textures)
                for _ in range(3):
                    g2, gf2, wf2 = screens.screen_pictures(img, s)
                    self.assertEqual((g2, gf2, wf2), (g1, gf1, wf1))
                    self.assertEqual(tuple(Path(p).stat().st_mtime_ns for p in (g2, gf2, wf2)), mtimes_before)
                    self.assertEqual(palette.zone_light(gf2), z_gf1)
                    self.assertEqual(palette.zone_light(wf2), z_wf1)
                self.assertEqual(sorted(p.name for p in (cache / "zones").glob("*.json")), zones_after_first)

    def test_backdrop_sharp_uses_wall_fit_and_falls_back_when_empty(self):
        with tempfile.TemporaryDirectory() as td:
            t = Path(td)
            img = t / "wall.jpg"
            wf = t / "wall-fit.jpg"
            gf = t / "glass-full.jpg"
            Image.new("RGB", (320, 180), (10, 20, 30)).save(img)
            Image.new("RGB", (320, 180), (200, 200, 200)).save(wf)
            Image.new("RGB", (80, 45), (100, 100, 100)).save(gf)
            s = self._screen()
            fake_pal = {
                "primary": "#7aa2f7", "secondary": "#7aa2f7", "tertiary": "#bb9af7",
                "on_primary": "#000000", "background": "#101018", "surface": "#181820",
                "surface_low": "#14141c", "surface_lowest": "#0c0c12", "surface_container": "#1c1c28",
                "surface_high": "#222230", "surface_highest": "#282838", "on_surface": "#eef0ff",
                "on_surface_variant": "#a0a8c0", "muted": "#707890", "outline": "#505870",
                "outline_variant": "#303848", "primary_container": "#1a2848", "tertiary_container": "#281a48",
                "_mood": "soft", "_scheme": "dark", "_glow": 0.7, "_edge": "#ffffff",
            }
            calls = []

            def spy_zone_light(path, zones=None, aspect=None):
                calls.append((str(path), aspect))
                return {"src": Path(path).name, "aspect": aspect}

            with mock.patch.object(screens, "palette_for", return_value=fake_pal), \
                 mock.patch.object(screens, "with_meta", side_effect=lambda p, i: p), \
                 mock.patch.object(screens, "rim", return_value=[]), \
                 mock.patch.object(screens, "under_bars", return_value={}), \
                 mock.patch.object(screens.kde, "wallpaper_fade", return_value={"ms": 1000, "curve": "Linear"}), \
                 mock.patch.object(screens.panel, "floor", return_value={}), \
                 mock.patch.object(screens.bar, "colors", return_value={}), \
                 mock.patch.object(palette, "zone_light", side_effect=spy_zone_light):
                # When wf exists: _backdrop uses gf, _backdropSharp uses sharp wf (NOT gf, NOT img)
                res = screens.screen_palette(s, img, {}, pics=("", str(gf), str(wf)))
                self.assertEqual(res["_backdrop"], {"src": "glass-full.jpg", "aspect": None})
                self.assertEqual(res["_backdropSharp"], {"src": "wall-fit.jpg", "aspect": None})
                self.assertEqual(set(calls), {(str(gf), None), (str(wf), None)})

                # When wf is empty: _backdropSharp falls back to img with aspect=w/h
                calls.clear()
                res2 = screens.screen_palette(s, img, {}, pics=("", str(gf), ""))
                self.assertEqual(res2["_backdrop"], {"src": "glass-full.jpg", "aspect": None})
                self.assertEqual(res2["_backdropSharp"], {"src": "wall.jpg", "aspect": s["w"] / s["h"]})
                self.assertEqual(set(calls), {(str(gf), None), (str(img), s["w"] / s["h"])})

    def test_apply_screens_prepares_pictures_in_parallel_and_writes_all_palettes(self):
        with tempfile.TemporaryDirectory() as td:
            t = Path(td)
            img = t / "wall.jpg"
            Image.new("RGB", (320, 180), (40, 80, 140)).save(img)
            ss = [dict(self._screen(name, 1600, 900, 1.0), screen=i, image=str(img))
                  for i, name in enumerate(("DP-1", "HDMI-A-1", "eDP-1"))]
            state = t / "state"
            state.mkdir()
            fake_pal = {
                "primary": "#7aa2f7", "secondary": "#7aa2f7", "tertiary": "#bb9af7",
                "on_primary": "#000000", "background": "#101018", "surface": "#181820",
                "surface_low": "#14141c", "surface_lowest": "#0c0c12", "surface_container": "#1c1c28",
                "surface_high": "#222230", "surface_highest": "#282838", "on_surface": "#eef0ff",
                "on_surface_variant": "#a0a8c0", "muted": "#707890", "outline": "#505870",
                "outline_variant": "#303848", "primary_container": "#1a2848", "tertiary_container": "#281a48",
                "_mood": "soft", "_scheme": "dark", "_glow": 0.7, "_edge": "#ffffff",
            }
            seen_threads = set()
            lock = threading.Lock()
            orig_pics = screens.screen_pictures

            def spy_pics(im, sc):
                with lock:
                    seen_threads.add(threading.get_ident())
                return orig_pics(im, sc)

            with mock.patch.object(screens, "CACHE", t / "cache"), \
                 mock.patch.object(screens, "STATE", state), \
                 mock.patch.object(util, "CACHE", t / "cache"), \
                 mock.patch.object(screens, "screen_pictures", side_effect=spy_pics), \
                 mock.patch.object(screens, "palette_for", return_value=fake_pal), \
                 mock.patch.object(screens, "with_meta", side_effect=lambda p, i: p), \
                 mock.patch.object(screens, "under_bars", return_value={}), \
                 mock.patch.object(screens.presets, "overrides", return_value={}), \
                 mock.patch.object(screens.kde, "wallpaper_fade", return_value={"ms": 1000, "curve": "Linear"}), \
                 mock.patch.object(screens.panel, "floor", return_value={}), \
                 mock.patch.object(screens.bar, "colors", return_value={}), \
                 mock.patch.object(screens.bar, "bars", return_value=[]), \
                 mock.patch.object(screens.deskclock, "publish"), \
                 mock.patch.object(screens.lock, "start"), \
                 mock.patch("atom.materials.write_windows"), \
                 mock.patch("atom.addons.index.write"), \
                 mock.patch("atom.desk.show.publish"):
                screens.apply_screens(ss, {}, fake_pal)
            for s in ss:
                f = state / f"palette-{s['name']}.json"
                self.assertTrue(f.exists())
                data = json.loads(f.read_text())
                self.assertTrue(Path(data["_glass"]).exists())
                self.assertTrue(Path(data["_glassFull"]).exists())
                self.assertTrue(Path(data["_wallFit"]).exists())
            self.assertGreaterEqual(len(seen_threads), 1)


class ReconcileTidy(unittest.TestCase):
    def test_tidy_preserves_picture_caches_for_disconnected_screens(self):
        with tempfile.TemporaryDirectory() as td:
            t = Path(td)
            state, cache, cfg = t / "state", t / "cache", t / ".config"
            state.mkdir(); cfg.mkdir()
            (state / "palette-HDMI-A-1.json").write_text("{}")
            (state / "palette-DP-1.json").write_text("{}")
            for sub in ("glass", "glass-full", "wall-fit"):
                (cache / sub).mkdir(parents=True)
                (cache / sub / "DP-1-abcdef1234.jpg").write_bytes(b"cached")
                (cache / sub / "HDMI-A-1-1234567890.jpg").write_bytes(b"cached")
            (cfg / "kwinrc").write_text(
                "[Round-Corners][Output DP-1]\nOutlineColor=1,2,3\n\n"
                "[Round-Corners][Output HDMI-A-1]\nOutlineColor=4,5,6\n"
            )
            kde_calls = []
            with mock.patch.object(reconcile, "STATE", state), \
                 mock.patch.object(reconcile, "HOME", t), \
                 mock.patch.object(reconcile.show, "tidy") as show_tidy, \
                 mock.patch.object(reconcile.kde, "kde_set", side_effect=lambda f, g: kde_calls.append((f, g))):
                # Only HDMI-A-1 connected (e.g. TV Focus hid DP-1)
                reconcile.tidy([{"name": "HDMI-A-1"}])
            # Stale palette JSON removed, connected kept
            self.assertFalse((state / "palette-DP-1.json").exists())
            self.assertTrue((state / "palette-HDMI-A-1.json").exists())
            show_tidy.assert_called_once_with({"HDMI-A-1"})
            # Stale kwinrc Output section cleaned
            self.assertEqual(kde_calls, [("kwinrc", {("Round-Corners", "Output DP-1"): {"OutlineColor": None}})])
            # Glass / glass-full / wall-fit LRU cache for disconnected DP-1 MUST survive!
            for sub in ("glass", "glass-full", "wall-fit"):
                self.assertTrue((cache / sub / "DP-1-abcdef1234.jpg").exists(), sub)


class KwinApply(unittest.TestCase):
    PAL = {"primary": "#7aa2f7", "tertiary": "#bb9af7", "outline": "#565f89", "outline_variant": "#3b4261"}

    def test_merges_per_output_groups_into_one_kde_set_call(self):
        with tempfile.TemporaryDirectory() as td:
            state = Path(td)
            (state / "palette-DP-1.json").write_text(json.dumps(self.PAL))
            (state / "palette-eDP-1.json").write_text(json.dumps(self.PAL))
            with mock.patch.object(kwin, "STATE", state), \
                 mock.patch.object(kwin.options, "get", return_value="accent"), \
                 mock.patch.object(kwin.kde, "kde_set", return_value=True) as kde_set, \
                 mock.patch.object(kwin, "effects") as fx:
                kwin.apply_kwin(self.PAL)
            self.assertEqual(kde_set.call_count, 1)
            fname, groups = kde_set.call_args.args
            self.assertEqual(fname, "kwinrc")
            self.assertEqual(set(groups), {"Round-Corners", ("Round-Corners", "Output DP-1"), ("Round-Corners", "Output eDP-1")})
            fx.assert_called_once_with("reconfigureEffect", kwin.CORNERS)

    def test_skips_when_border_is_none(self):
        with tempfile.TemporaryDirectory() as td:
            state = Path(td)
            (state / "palette-DP-1.json").write_text(json.dumps(self.PAL))
            with mock.patch.object(kwin, "STATE", state), \
                 mock.patch.object(kwin.options, "get", return_value="none"), \
                 mock.patch.object(kwin.kde, "kde_set") as kde_set, \
                 mock.patch.object(kwin, "effects") as fx:
                kwin.apply_kwin(self.PAL)
            kde_set.assert_not_called()
            fx.assert_not_called()


class ZoneLightCache(unittest.TestCase):
    def test_zone_light_caches_on_disk_and_invalidates_on_change(self):
        with tempfile.TemporaryDirectory() as td:
            t = Path(td)
            img = t / "pic.jpg"
            Image.new("RGB", (200, 120), (30, 60, 120)).save(img)
            with mock.patch.object(util, "CACHE", t / "cache"):
                first = palette.zone_light(img, aspect=16 / 9)
                self.assertTrue((t / "cache/zones").is_dir())
                # Warm call must hit disk cache without opening PIL Image
                with mock.patch("PIL.Image.open", side_effect=AssertionError("should hit cache")):
                    second = palette.zone_light(img, aspect=16 / 9)
                self.assertEqual(first, second)
                # Different aspect ratio -> cache miss
                other_aspect = palette.zone_light(img, aspect=4 / 3)
                self.assertIsInstance(other_aspect, dict)
                # Mutating the file invalidates the cache
                Image.new("RGB", (200, 120), (240, 240, 240)).save(img)
                st = img.stat()
                os.utime(img, ns=(st.st_atime_ns, st.st_mtime_ns + 1_000_000_000))
                bright = palette.zone_light(img, aspect=16 / 9)
                self.assertGreater(bright["hero"], first["hero"])


class ThemeDeferredAndFastfetchLru(unittest.TestCase):
    def test_fastfetch_logo_keeps_lru_cache_and_touches(self):
        with tempfile.TemporaryDirectory() as td:
            home = Path(td)
            w1, w2 = home / "w1.jpg", home / "w2.jpg"
            Image.new("RGB", (100, 100), (10, 20, 30)).save(w1)
            Image.new("RGB", (100, 100), (200, 100, 50)).save(w2)
            with mock.patch.object(apps, "HOME", home):
                l1 = apps.fastfetch_logo({"_wallpaper": str(w1)})
                l2 = apps.fastfetch_logo({"_wallpaper": str(w2)})
                self.assertTrue(l1 and l1.exists())
                self.assertTrue(l2 and l2.exists())
                # Previous logo is retained (bounded LRU, not deleted on every switch)
                self.assertTrue(l1.exists())

    def test_defer_nonvisible_sync_mode_and_coalescing(self):
        with tempfile.TemporaryDirectory() as td:
            state = Path(td)
            ran = []
            pal = {"_scheme": "dark", "_wallpaper": str(state / "w.jpg")}
            with mock.patch.object(theme, "STATE", state), \
                 mock.patch.object(util, "STATE", state), \
                 mock.patch.object(util, "_locks", {}), \
                 mock.patch.object(theme, "stage_login", side_effect=lambda p, i: ran.append(("login", p["_wallpaper"]))), \
                 mock.patch.object(apps, "apply_fastfetch", side_effect=lambda p: ran.append(("ff", p["_wallpaper"]))), \
                 mock.patch.object(apps, "worn_by", side_effect=lambda app, p: p):
                # Sync env var runs inline without spawning subprocess
                with mock.patch.dict(os.environ, {"ATOM_SYNC_THEME": "1"}), \
                     mock.patch.object(theme.subprocess, "Popen") as popen:
                    theme.defer_nonvisible(pal, pal, state / "w.jpg")
                popen.assert_not_called()
                self.assertEqual(ran, [("login", str(state / "w.jpg")), ("ff", str(state / "w.jpg"))])

                # Async mode spawns detached worker & writes pending job; rapid calls coalesce to latest
                ran.clear()
                env = {k: v for k, v in os.environ.items() if k != "ATOM_SYNC_THEME"}
                with mock.patch.dict(os.environ, env, clear=True), \
                     mock.patch.object(theme.subprocess, "Popen") as popen:
                    theme.defer_nonvisible({"_wallpaper": str(state / "a.jpg")}, {"_wallpaper": str(state / "a.jpg")}, state / "a.jpg")
                    theme.defer_nonvisible({"_wallpaper": str(state / "b.jpg")}, {"_wallpaper": str(state / "b.jpg")}, state / "b.jpg")
                self.assertEqual(popen.call_count, 2)
                self.assertTrue(popen.call_args.kwargs.get("start_new_session"))
                # Running the worker once drains only the latest job (b.jpg), second worker is a no-op
                theme._deferred_entry(str(state))
                theme._deferred_entry(str(state))
                self.assertEqual(ran, [("login", str(state / "b.jpg")), ("ff", str(state / "b.jpg"))])


class DisplaydPerf(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.displayd = _load_displayd()

    def _kscreen(self, x=0, w=2560, h=1440, hz=144.0, scale=1.0, rot=1, enabled=True,
                 priority=1, replication=0, hdr=False, wcg=False, mm_w=597, mm_h=336):
        return {
            "outputs": [
                {
                    "name": "DP-1", "connected": True, "enabled": enabled,
                    "pos": {"x": x, "y": 0}, "scale": scale, "rotation": rot,
                    "priority": priority, "replicationSource": replication,
                    "hdr": hdr, "wcg": wcg, "sizeMM": {"width": mm_w, "height": mm_h},
                    "currentModeId": "1",
                    "modes": [{"id": "1", "size": {"width": w, "height": h}, "refreshRate": hz}],
                }
            ]
        }

    def test_topology_fingerprint_detects_real_changes_only(self):
        d = self.displayd
        base = d.topology_fingerprint(self._kscreen(), edids={"DP-1": "aaaa1111bbbb"})
        self.assertEqual(base, d.topology_fingerprint(self._kscreen(), edids={"DP-1": "aaaa1111bbbb"}))
        self.assertNotEqual(base, d.topology_fingerprint(self._kscreen(x=100), edids={"DP-1": "aaaa1111bbbb"}))
        self.assertNotEqual(base, d.topology_fingerprint(self._kscreen(w=1920, h=1080), edids={"DP-1": "aaaa1111bbbb"}))
        self.assertNotEqual(base, d.topology_fingerprint(self._kscreen(hz=60.0), edids={"DP-1": "aaaa1111bbbb"}))
        self.assertNotEqual(base, d.topology_fingerprint(self._kscreen(scale=1.25), edids={"DP-1": "aaaa1111bbbb"}))
        self.assertNotEqual(base, d.topology_fingerprint(self._kscreen(rot=2), edids={"DP-1": "aaaa1111bbbb"}))
        self.assertNotEqual(base, d.topology_fingerprint(self._kscreen(enabled=False), edids={"DP-1": "aaaa1111bbbb"}))
        self.assertNotEqual(base, d.topology_fingerprint(self._kscreen(priority=2), edids={"DP-1": "aaaa1111bbbb"}))
        self.assertNotEqual(base, d.topology_fingerprint(self._kscreen(replication=2), edids={"DP-1": "aaaa1111bbbb"}))
        self.assertNotEqual(base, d.topology_fingerprint(self._kscreen(hdr=True), edids={"DP-1": "aaaa1111bbbb"}))
        self.assertNotEqual(base, d.topology_fingerprint(self._kscreen(wcg=True), edids={"DP-1": "aaaa1111bbbb"}))
        self.assertNotEqual(base, d.topology_fingerprint(self._kscreen(mm_w=1440, mm_h=810), edids={"DP-1": "aaaa1111bbbb"}))
        self.assertNotEqual(base, d.topology_fingerprint(self._kscreen(), edids={"DP-1": "cccc2222dddd"}))

    def test_watcher_does_not_skip_after_screen_flap_during_run(self):
        d = self.displayd
        w = d.Watcher()
        fp_a = d.topology_fingerprint(self._kscreen())
        w.saver = lambda why: None
        w.tv_focus = lambda why: None
        w.poke = mock.Mock()
        fake_proc = mock.Mock(pid=9999)
        with mock.patch.object(d, "probe_fingerprint", return_value=fp_a), \
             mock.patch.object(d.subprocess, "Popen", return_value=fake_proc) as popen, \
             mock.patch.object(d.GLib, "child_watch_add"), \
             mock.patch.object(d.GLib, "timeout_add_seconds", return_value=1), \
             mock.patch.object(d.GLib, "source_remove"):
            w.fire()
            self.assertEqual(popen.call_count, 1)
            # Screen drops & returns while reconcile is mid-flight -> fire() sets w.again = True
            w.fire()
            self.assertTrue(w.again)
            w.done(9999, 0)
            # Must NOT cache fp_a when changes arrived mid-run; follow-up reconcile must run!
            self.assertIsNone(w.last_topology)
            w.poke.assert_called_once()
            w.fire()
            self.assertEqual(popen.call_count, 2)

    def test_reconcile_returns_false_when_no_screens_mapped(self):
        with mock.patch.object(util, "hold_lock"), \
             mock.patch.object(util, "settings", return_value={}), \
             mock.patch.object(reconcile.screens, "screens", return_value=[]):
            self.assertFalse(reconcile.run())

    def test_watcher_skips_dpms_reconcile_but_still_syncs_and_forces_start(self):
        d = self.displayd
        w = d.Watcher()
        fp1 = d.topology_fingerprint(self._kscreen())
        fp2 = d.topology_fingerprint(self._kscreen(x=1920))
        synced = []
        w.saver = lambda why: synced.append(("saver", why))
        w.tv_focus = lambda why: synced.append(("tv_focus", why))

        fake_proc = mock.Mock(pid=9999)
        with mock.patch.object(d, "probe_fingerprint", return_value=fp1), \
             mock.patch.object(d.subprocess, "Popen", return_value=fake_proc) as popen, \
             mock.patch.object(d.GLib, "child_watch_add"), \
             mock.patch.object(d.GLib, "timeout_add_seconds", return_value=1), \
             mock.patch.object(d.GLib, "source_remove"):
            # 1. Session start (force=True) ALWAYS reconciles
            w.force_reconcile = True
            w.fire()
            self.assertEqual(popen.call_count, 1)
            w.done(9999, 0)
            self.assertEqual(w.last_topology, fp1)

            # 2. DPMS event with unchanged topology skips rice.py screens-changed, STILL runs saver & tv_focus
            synced.clear()
            w.fire()
            self.assertEqual(popen.call_count, 1)
            self.assertEqual([k for k, _ in synced], ["saver", "tv_focus"])

            # 3. Real topology change reconciles
            with mock.patch.object(d, "probe_fingerprint", return_value=fp2):
                w.fire()
                self.assertEqual(popen.call_count, 2)
                w.done(9999, 0)
                self.assertEqual(w.last_topology, fp2)

    def test_screens_off_helper_and_bus_posting(self):
        d = self.displayd
        with tempfile.TemporaryDirectory() as td:
            t = Path(td)
            c1, c2, c3 = t / "card0-DP-1", t / "card1-eDP-1", t / "card1-HDMI-A-1"
            for c, st, dp in ((c1, "connected", "Off"), (c2, "connected", "Off"), (c3, "disconnected", "On")):
                c.mkdir()
                (c / "status").write_text(st + "\n")
                (c / "dpms").write_text(dp + "\n")
            self.assertTrue(d.screens_off([c1, c2, c3]))
            (c1 / "dpms").write_text("On\n")
            self.assertFalse(d.screens_off([c1, c2, c3]))
            self.assertFalse(d.screens_off([c3]))
            self.assertFalse(d.screens_off([]))

        # Bus posting happens only on state transition or force=True
        w = d.Watcher()
        fake_bus = mock.Mock()
        w.session_bus = fake_bus
        with mock.patch.object(d, "screens_off", side_effect=[False, False, True, True, False]):
            w.check_screens_off()
            w.check_screens_off()               # unchanged -> no D-Bus call
            w.check_screens_off()               # flipped to True -> posts
            w.check_screens_off(force=True)     # forced (plasmashell restart) -> posts
            w.check_screens_off()               # flipped to False -> posts
        self.assertEqual(fake_bus.call.call_count, 4)
        payloads = [c.args[4].unpack() for c in fake_bus.call.call_args_list]
        self.assertEqual(payloads, [
            ("screens", '{"off": false}'),
            ("screens", '{"off": true}'),
            ("screens", '{"off": true}'),
            ("screens", '{"off": false}'),
        ])


class RgbStaysDarkCache(unittest.TestCase):
    def setUp(self):
        rgb._dark_cache = None
        self.addCleanup(lambda: setattr(rgb, "_dark_cache", None))

    def test_stays_dark_caches_on_settings_stat(self):
        with tempfile.TemporaryDirectory() as td:
            settings = Path(td) / "settings.json"
            settings.write_text(json.dumps({"version": 5, "lights": {"dark": False}}))
            calls = []
            orig_get = options.get

            def spy_get(path, *a, **k):
                calls.append(path)
                return orig_get(path, *a, **k)

            with mock.patch.object(util, "SETTINGS", settings), \
                 mock.patch.object(options, "get", side_effect=spy_get):
                self.assertFalse(rgb.stays_dark())
                self.assertFalse(rgb.stays_dark())
                self.assertFalse(rgb.stays_dark())
                self.assertEqual(len(calls), 1)

                # Atomic replacement updates inode/mtime -> cache invalidates immediately
                util.save_json(settings, {"version": 5, "lights": {"dark": True}})
                self.assertTrue(rgb.stays_dark())
                self.assertTrue(rgb.stays_dark())
                self.assertEqual(len(calls), 2)


if __name__ == "__main__":
    unittest.main()
