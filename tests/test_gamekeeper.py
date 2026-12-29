"""Game Keeper (atom/gamekeeper): launch profiles, the watcher, Steam's files, Proton builds. Runs in a
throwaway HOME (GK_HOME), never the real Steam."""

import atexit
import contextlib
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

TMP = tempfile.mkdtemp(prefix="gk-test-")
atexit.register(shutil.rmtree, TMP, True)
os.environ["GK_HOME"] = TMP
os.environ["GK_STEAM_ROOT"] = os.path.join(TMP, "steam")
os.environ["GK_NO_NOTIFY"] = "1"
ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from atom import util  # noqa: E402
from atom.gamekeeper import check, cli, launch, options, paths, profiles, proton, steam, ui  # noqa: E402

LOCALCONFIG = '''"UserLocalConfigStore"
{
	"Software"
	{
		"Valve"
		{
			"Steam"
			{
				"apps"
				{
					"3513350"
					{
						"LaunchOptions"		"PROTON_ENABLE_WAYLAND=1 game-performance %command%"
						"LastPlayed"		"1796944737"
					}
					"4508340"
					{
						"LastPlayed"		"1792792940"
					}
				}
			}
		}
	}
	"apps"
	{
		"3513350"
		{
			"LaunchOptions"		"decoy"
		}
	}
}
'''


def setUpModule():
    unittest.enterModuleContext(mock.patch.object(util, "SETTINGS", Path(TMP) / "settings.json"))


class Versions(unittest.TestCase):
    def test_vbelow(self):
        self.assertTrue(proton.vbelow("3.1.0", "3.2"))
        self.assertFalse(proton.vbelow("3.2", "3.2.0"))
        self.assertFalse(proton.vbelow("3.10", "3.2"))
        self.assertTrue(proton.vbelow("dwproton-11.0-14", "dwproton-11.0-18"))
        self.assertFalse(proton.vbelow("dwproton-11.0-18", "dwproton-11.0-18"))

    def test_dll_version(self):
        f = Path(TMP, "d3d12core.dll")
        f.write_bytes(b"MZ\x00junk\x001.2\x00\x003.1.0\x00more\x004.5.6\x00")
        self.assertEqual(proton._dll_version(f), "3.1.0")


class Rules(unittest.TestCase):
    DATA = {
        "defaults": {"performance": True, "session_log": True},
        "games": {"3513350": {
            "env": {"PROTON_ENABLE_WAYLAND": "1"},
            "fps_log": True,
            "rules": [
                {"why": "heap", "if_gpu": "nvidia", "if_vkd3d_below": "3.2",
                 "env": {"VKD3D_CONFIG": "descriptor_heap"}},
                {"why": "future", "if_moon_phase": "full", "env": {"X": "1"}},
            ]}},
    }

    def test_rule_applies_on_old_vkd3d(self):
        env, notes, opts = profiles.plan(self.DATA, "3513350", {"gpu": "nvidia", "vkd3d": "3.1.0"})
        self.assertEqual(env["VKD3D_CONFIG"], "descriptor_heap")
        self.assertNotIn("X", env)  # unknown test fails closed
        self.assertTrue(opts["fps_log"] and opts["performance"])

    def test_rule_drops_on_new_vkd3d_or_amd(self):
        for ctx in ({"gpu": "nvidia", "vkd3d": "3.2.0"}, {"gpu": "amd", "vkd3d": "3.1.0"},
                    {"gpu": "nvidia"}):
            env, _, _ = profiles.plan(self.DATA, "3513350", ctx)
            self.assertNotIn("VKD3D_CONFIG", env, ctx)

    def test_unknown_game_gets_defaults_only(self):
        env, notes, opts = profiles.plan(self.DATA, "999", {"gpu": "nvidia", "vkd3d": "3.1.0"})
        self.assertEqual(env, {})
        self.assertFalse(opts["fps_log"])

    def test_user_values_win_and_lists_merge(self):
        env, applied, kept = profiles.apply_env(
            {"PROTON_ENABLE_WAYLAND": "0", "VKD3D_CONFIG": "dxr"},
            {"PROTON_ENABLE_WAYLAND": "1", "VKD3D_CONFIG": "descriptor_heap", "NEW": "1"})
        self.assertEqual(env["PROTON_ENABLE_WAYLAND"], "0")
        self.assertEqual(kept, {"PROTON_ENABLE_WAYLAND": "0"})
        self.assertEqual(env["VKD3D_CONFIG"], "dxr,descriptor_heap")
        self.assertEqual(env["NEW"], "1")

    def test_default_profiles_parse(self):
        import tomllib
        text = profiles.DEFAULT_FILE.read_text()
        self.assertEqual(tomllib.loads(text), {})       # (nobody's games: the example is commented out)
        example = text.split("# Example:\n", 1)[1]
        data = tomllib.loads("\n".join(l[2:] if l.startswith("# ") else "" for l in example.splitlines()))
        env, notes, _ = profiles.plan(data, "3513350", {"gpu": "nvidia", "vkd3d": "3.1.0"})
        self.assertEqual(env.get("VKD3D_CONFIG"), "descriptor_heap")


class Vdf(unittest.TestCase):
    def test_replace_only_the_steam_apps_block(self):
        new = steam.set_launch_options_text(LOCALCONFIG, "3513350", '/x/gamekeeper run %command% -a "b"')
        b = steam.find_app_block(new, "3513350")
        self.assertEqual(b["launch"][2], '/x/gamekeeper run %command% -a "b"')
        self.assertIn('"decoy"', new)
        self.assertEqual(new.count("LaunchOptions"), 2)

    def test_insert_when_missing(self):
        new = steam.set_launch_options_text(LOCALCONFIG, "4508340", "A=1 %command%")
        self.assertEqual(steam.find_app_block(new, "4508340")["launch"][2], "A=1 %command%")
        self.assertIn('\t\t\t\t\t\t"LaunchOptions"\t\t"A=1 %command%"', new)

    def test_missing_app(self):
        self.assertIsNone(steam.set_launch_options_text(LOCALCONFIG, "1", "x"))


    def test_steams_file_keeps_every_byte(self):
        """A friend's or a game's name in another encoding (or \\r\\n) comes back out as it went in."""
        f = paths.steam_root() / "userdata/77/config/localconfig.vdf"
        f.parent.mkdir(parents=True, exist_ok=True)
        self.addCleanup(shutil.rmtree, f.parents[1])
        raw = LOCALCONFIG.encode().replace(b'"Software"', b'"PersonaName"\t\t"caf\xe9 \xff"\r\n\t"Software"', 1)
        f.write_bytes(raw)
        f.chmod(0o600)
        with mock.patch.object(steam, "steam_running", lambda: False):
            changed = steam.set_launch_options("3513350", "A=1 %command%")
        self.assertIn(str(f), changed)
        self.assertEqual(f.read_bytes(), raw.replace(
            b"PROTON_ENABLE_WAYLAND=1 game-performance %command%", b"A=1 %command%"))
        self.assertEqual(f.stat().st_mode & 0o777, 0o600)
        self.assertEqual(next(f.parent.glob("*.bak")).read_bytes(), raw)


class State(unittest.TestCase):
    def setUp(self):
        paths.STATE.unlink(missing_ok=True)
        self.addCleanup(paths.STATE.unlink, missing_ok=True)

    def test_a_long_run_saves_only_what_it_changed(self):
        paths.save_state({"adopted": {"1": {"original": "a"}}, "driver": "1", "old": 1, "proton": {"DW": {"x": 1}}})
        run = paths.LongEdit()
        run.st["driver"] = "2"
        run.st.pop("old")
        run.st["proton"]["DW"]["installed"] = "9"
        with paths.edit_state() as st:          # a game adopted while Proton downloads
            st["adopted"]["2"] = {"original": "b"}
            st["proton"]["DW"]["skip_tag"] = "8"
        run.save()
        self.assertEqual(paths.load_state(), {"adopted": {"1": {"original": "a"}, "2": {"original": "b"}}, "driver": "2",
                                              "proton": {"DW": {"x": 1, "installed": "9", "skip_tag": "8"}}})
        self.assertEqual(run.st, paths.load_state())
        run.st["proton"] = {}
        run.save()
        self.assertEqual(paths.load_state()["proton"], {})

    def test_an_exception_saves_nothing(self):
        paths.save_state({"a": 1})
        with self.assertRaises(RuntimeError), paths.edit_state() as st:
            st["a"] = 2
            raise RuntimeError
        self.assertEqual(paths.load_state(), {"a": 1})

    def test_a_broken_file_steps_aside(self):
        paths.STATE.parent.mkdir(parents=True, exist_ok=True)
        paths.STATE.write_text('{"adopted": {"1": {"orig')
        with paths.edit_state() as st:
            self.assertEqual(st, {})
            st["driver"] = "2"
        aside = paths.STATE.with_name("state.json.broken")
        self.addCleanup(aside.unlink)
        self.assertIn("adopted", aside.read_text())
        self.assertEqual(paths.load_state(), {"driver": "2"})

    def test_a_failed_adopt_leaves_no_trace(self):
        f = paths.steam_root() / "userdata/77/config/localconfig.vdf"
        f.parent.mkdir(parents=True, exist_ok=True)
        self.addCleanup(shutil.rmtree, f.parents[1])
        f.write_text(LOCALCONFIG)
        with mock.patch.object(steam, "steam_running", lambda: False), \
                mock.patch.object(steam, "set_launch_options", side_effect=OSError("disk full")), \
                contextlib.redirect_stdout(io.StringIO()), self.assertRaises(OSError):
            cli.adopt("4508340")
        self.assertEqual(paths.load_state().get("adopted"), {})


class ShaderLog(unittest.TestCase):
    LOG = """[2026-12-10 16:47:38] Starting processing job for app 3513350!
[2026-12-10 16:47:43] Still replaying 3513350 (33%, 0/459510).
[2026-12-10 16:48:13] Still replaying 3513350 (33%, 4228/463798).
[2026-12-10 16:48:20] [ App ID 3513350 ] fossilize_replay wait() returned exit code -10, is_process_complete() returned 0.  Considering it killed.
[2026-12-10 23:18:57] Processing NVIDIA cache file at /h/steamapps/shadercache/570/nvidiav1/GLCache/a/b/x.toc.
[2026-12-10 23:18:58] Mismatching key! Entry 10/20.
[2026-12-10 23:18:58] Mismatching key! Entry 11/20.
[2026-12-10 23:19:00] Starting processing job for app 570!
[2026-12-10 23:29:00] [ App ID 570 ] fossilize_replay completed, remove from build queue.
"""

    def test_parse(self):
        mism, replay, cur = steam.parse_shader_log(self.LOG)
        self.assertEqual(mism, {"570": 2})
        self.assertEqual(replay["3513350"]["state"], "skipped")
        self.assertEqual(replay["3513350"]["done"], 4228)
        self.assertEqual(replay["570"]["state"], "completed")

    def test_precaching(self):
        f = paths.steam_root() / "config/config.vdf"
        f.parent.mkdir(parents=True, exist_ok=True)
        self.addCleanup(f.unlink, True)
        self.assertTrue(steam.precaching())                    # (no file: Steam's default)
        for value, on in (("0", True), ("1", False)):
            f.write_text(f'"ShaderCacheManager"\n{{\n\t"DisableShaderCache"\t\t"{value}"\n}}\n')
            self.assertEqual(steam.precaching(), on)


class Adopt(unittest.TestCase):
    def test_split(self):
        env, perf, rest = cli.split_launch_options("PROTON_ENABLE_WAYLAND=1 A='x y' game-performance %command% -dx11")
        self.assertEqual(env, {"PROTON_ENABLE_WAYLAND": "1", "A": "x y"})
        self.assertTrue(perf)
        self.assertEqual(rest, ["%command%", "-dx11"])

    def test_bare_args_are_game_args(self):
        self.assertEqual(cli.split_launch_options("-dx11")[2], ["%command%", "-dx11"])
        self.assertEqual(cli.split_launch_options("")[2], ["%command%"])


class EnvFile(unittest.TestCase):
    def test_off_takes_only_its_block_away(self):
        mine = "MY_VAR=1\n"
        t = check.env_file_text(mine)
        self.assertIn("SKIP_CLEANUP", t)
        self.assertEqual(check.env_file_text(t, on=False), mine)

    def test_an_older_marker_is_replaced_not_doubled(self):
        old = ("# >>> gamekeeper (managed: see ~/.config/gamekeeper/profiles.toml [watch])\n"
               "__GL_SHADER_DISK_CACHE_SIZE=12000000000\n__GL_SHADER_DISK_CACHE_SKIP_CLEANUP=1\n# <<< gamekeeper\n")
        t = check.env_file_text(old)
        self.assertEqual(t.count(">>> gamekeeper"), 1)
        self.assertIn(check.BEGIN, t)

    def test_block(self):
        t = check.env_file_text("__GL_SHADER_DISK_CACHE_SIZE=12000000000\n")
        self.assertIn("__GL_SHADER_DISK_CACHE_SKIP_CLEANUP=1", t)
        self.assertEqual(t.count("__GL_SHADER_DISK_CACHE_SIZE"), 1)
        self.assertEqual(check.env_file_text(t), t)  # idempotent
        both = "__GL_SHADER_DISK_CACHE_SIZE=1\n__GL_SHADER_DISK_CACHE_SKIP_CLEANUP=1\n"
        self.assertEqual(check.env_file_text(both), both)  # user's own lines suffice


WUWA = """
[games.3513350]
name = "Wuthering Waves"
env = { PROTON_ENABLE_WAYLAND = "1" }
fps_log = true

[[games.3513350.rules]]
why = "heap"
if_gpu = "nvidia"
if_vkd3d_below = "3.2"
env = { VKD3D_CONFIG = "descriptor_heap" }
"""


class Options(unittest.TestCase):
    def tearDown(self):
        util.SETTINGS.unlink(missing_ok=True)

    def test_defaults_suit_anyone_and_specific_things_are_opt_in(self):
        o = options.load()
        self.assertTrue(o["notify"] and o["cache_watch"] and o["driver_notice"])
        self.assertFalse(o["proton_autoupdate"] or o["nvidia_cache_env"] or o["fps_log"])

    def test_settings_win_key_by_key(self):
        util.SETTINGS.parent.mkdir(parents=True, exist_ok=True)
        util.SETTINGS.write_text(json.dumps({"gamekeeper": {"proton_autoupdate": True, "bogus": 1,
                                                              "notify": "yes"}}))
        o = options.load()
        self.assertTrue(o["proton_autoupdate"])
        self.assertTrue(o["cache_watch"])           # (untouched keys keep their default)
        self.assertNotIn("bogus", o)
        self.assertIs(o["notify"], True)            # (a switch is on or off)

    def test_settings_reach_a_game_without_a_profile_value(self):
        util.SETTINGS.parent.mkdir(parents=True, exist_ok=True)
        util.SETTINGS.write_text(json.dumps({"gamekeeper": {"performance": False, "fps_log": True}}))
        _, _, opts = profiles.plan({"games": {"1": {}}}, "1", {})
        self.assertFalse(opts["performance"])
        self.assertTrue(opts["fps_log"])


class Launch(unittest.TestCase):
    def test_prepare_never_needs_steam(self):
        tool = Path(TMP, "tool")
        (tool / "files/lib/wine/vkd3d-proton/x86_64-windows").mkdir(parents=True)
        (tool / "files/lib/wine/vkd3d-proton/x86_64-windows/d3d12core.dll").write_bytes(b"\x003.1.0\x00")
        (tool / "proton").write_text("#!/bin/sh\n")
        (tool / "version").write_text("1 dwproton-11.0-18\n")
        paths.PROFILES.parent.mkdir(parents=True, exist_ok=True)
        paths.PROFILES.write_text(profiles.DEFAULT_FILE.read_text() + WUWA)
        argv = ["/srt/_v2-entry-point", "--verb=waitforexitandrun", "--", str(tool / "proton"),
                "waitforexitandrun", "/g/Client.exe"]
        env, final, info = launch.prepare(argv, {"SteamAppId": "3513350", "PATH": os.environ["PATH"]})
        self.assertEqual(info["versions"]["vkd3d"], "3.1.0")
        self.assertEqual(env["PROTON_ENABLE_WAYLAND"], "1")
        self.assertEqual(final[-len(argv):], argv)
        if profiles.gpu_vendor() == "nvidia":
            self.assertEqual(env["VKD3D_CONFIG"], "descriptor_heap")
        self.assertEqual(env["MANGOHUD"], "1")
        conf = Path(env["MANGOHUD_CONFIGFILE"]).read_text()
        self.assertIn("launcher_main.exe", conf.split("blacklist=")[1])       # (its log thread crashes launchers)



class AlwaysStarts(unittest.TestCase):
    """A game starts whatever is wrong with Atom: `gamekeeper run` hands it on as it was given."""

    def test_when_its_settings_cant_be_read(self):
        with mock.patch.object(options, "load", side_effect=RuntimeError("no settings")), mock.patch.object(launch.os, "execvpe") as go, \
                mock.patch.object(launch, "_start_sampler") as sampler, mock.patch.dict(os.environ, {"SteamAppId": "570"}):
            launch.run(["/games/dota", "-novid"])
        self.assertEqual(go.call_args.args[1][-2:], ["/games/dota", "-novid"])
        self.assertFalse(sampler.called)

    def test_when_atom_itself_doesnt_load(self):
        t = Path(self.enterContext(tempfile.TemporaryDirectory()))
        (t / "bin").mkdir()
        shutil.copy(ROOT / "bin/gamekeeper", t / "bin")
        (t / "atom").mkdir()
        (t / "atom/__init__.py").write_text("raise RuntimeError('broken')\n")
        r = subprocess.run([sys.executable, str(t / "bin/gamekeeper"), "run", "--", "echo", "the game"], capture_output=True, text=True)
        self.assertEqual((r.returncode, r.stdout), (0, "the game\n"))


class ProtonSwap(unittest.TestCase):
    def setUp(self):
        import io
        import tarfile
        self.base = Path(os.environ["GK_STEAM_ROOT"]) / "compatibilitytools.d"
        old = self.base / "DW-Proton Latest"
        old.mkdir(parents=True, exist_ok=True)
        (old / "proton").write_text("old")
        (old / "version").write_text("1 dwproton-11.0-14\n")
        # a release tarball with one top directory, like dawn.wine's
        buf = io.BytesIO()
        with tarfile.open(fileobj=buf, mode="w:xz") as tf:
            for name, data in (("dwproton-11.0-18-x86_64/proton", b"new"),
                               ("dwproton-11.0-18-x86_64/version", b"2 dwproton-11.0-18\n")):
                ti = tarfile.TarInfo(name)
                ti.size = len(data)
                tf.addfile(ti, io.BytesIO(data))
            link = tarfile.TarInfo("dwproton-11.0-18-x86_64/z:")
            link.type, link.linkname = tarfile.SYMTYPE, "/"
            tf.addfile(link)
        self.blob = buf.getvalue()
        import hashlib
        self.sha = hashlib.sha512(self.blob).hexdigest()
        proton.latest_release = lambda spec=proton.DW: {
            "tag": "dwproton-11.0-18", "url": "https://x/dwproton-11.0-18-x86_64.tar.xz",
            "sha_url": "https://x/sha", "size": len(self.blob), "notes": "- fixed things", "date": ""}

        class R(io.BytesIO):
            def __enter__(s): return s
            def __exit__(s, *a): return False
        proton._get = lambda url, timeout=30: R(self.blob if url.endswith(".tar.xz")
                                                else f"{self.sha}  f\n".encode())
        steam.running_games = lambda: {}
        steam.processes_using = lambda p: []
        room = mock.patch.object(proton.shutil, "disk_usage", return_value=mock.Mock(free=50 * 1024 ** 3))      # (a full /tmp postpones it)
        room.start()
        self.addCleanup(room.stop)

    def test_update_then_rollback(self):
        st = {}
        r = proton.update(st)
        self.assertTrue(r["changed"], r)
        latest, prev = self.base / "DW-Proton Latest", self.base / "DW-Proton Previous"
        self.assertEqual((latest / "proton").read_text(), "new")
        self.assertEqual((prev / "proton").read_text(), "old")
        self.assertIn('"DW-Proton Previous"', (prev / "compatibilitytool.vdf").read_text())
        self.assertTrue((latest / "z:").is_symlink())
        self.assertFalse((self.base / ".gamekeeper-download").exists())
        self.assertEqual(proton.update(st)["why"], "up to date")
        bad, good = proton.rollback(st)
        self.assertEqual((bad, good), ("dwproton-11.0-18", "dwproton-11.0-14"))
        self.assertEqual((latest / "proton").read_text(), "old")
        self.assertIn("rolled back", proton.update(st)["why"])  # not re-installed

    def test_postponed_while_a_game_runs(self):
        steam.running_games = lambda: {"3513350": 1}
        r = proton.update({})
        self.assertFalse(r["changed"])
        self.assertIn("is running", r["why"])

    def test_bad_checksum_keeps_old(self):
        self.sha = "0" * 128
        with self.assertRaises(RuntimeError):
            proton.update({})
        self.assertEqual((self.base / "DW-Proton Latest" / "proton").read_text(), "old")


class Ui(unittest.TestCase):
    """What the shell's game menu and side panel read (gamekeeper menu / panel --json): art, play times, notices."""

    @classmethod
    def setUpClass(cls):
        root = Path(os.environ["GK_STEAM_ROOT"])
        apps = root / "steamapps"
        apps.mkdir(parents=True, exist_ok=True)
        for appid, name in (("9100", "Old Game"), ("9200", "New Game"), ("9300", "Proton 9.0")):
            (apps / f"appmanifest_{appid}.acf").write_text(
                f'"AppState"\n{{\n\t"appid"\t\t"{appid}"\n\t"name"\t\t"{name}"\n\t"installdir"\t\t"{name}"\n}}\n')
        cfg = root / "userdata/1/config"
        cfg.mkdir(parents=True, exist_ok=True)
        (cfg / "localconfig.vdf").write_text('''"UserLocalConfigStore"
{
	"Software" { "Valve" { "Steam" { "apps"
	{
		"9100"
		{
			"LastPlayed"		"1700000000"
			"Playtime"		"90"
		}
		"9200"
		{
			"LastPlayed"		"1790000000"
			"LaunchOptions"		"gamekeeper run %command%"
		}
	} } } }
}
''')
        art = root / "appcache/librarycache/9200/abc123"
        art.mkdir(parents=True, exist_ok=True)
        (art / "library_hero.jpg").write_bytes(b"x")
        (art.parent / "library_header.jpg").write_bytes(b"x")
        (cfg / "grid").mkdir(exist_ok=True)
        (cfg / "grid/9200_hero.png").write_bytes(b"x")

    def test_art_and_the_users_pick(self):
        a = ui.art("9200")
        self.assertTrue(a["header"].endswith("9200/library_header.jpg"))     # (flat, older layout)
        self.assertTrue(a["hero"].endswith("grid/9200_hero.png"))            # (picked in Steam: wins)
        self.assertEqual(ui.art("1"), {})

    def test_play_times(self):
        t = ui.played()
        self.assertEqual(t["9100"], {"lastPlayed": 1700000000, "played": 90})
        self.assertEqual(t["9200"]["lastPlayed"], 1790000000)

    def test_panel_lists_games_by_last_played(self):
        data = ui.panel()
        names = [g["name"] for g in data["games"]]
        self.assertEqual(names[:2], ["New Game", "Old Game"])
        self.assertNotIn("Proton 9.0", names)                                 # (a tool, not a game)
        self.assertEqual([(g["state"], g["tuned"], g["can"]) for g in data["games"][:2]], [("Tuned", True, True), ("Not tuned", False, True)])

    def test_menu_for_a_game(self):
        st = paths.load_state()
        st["private_cache"] = {"9200": {"since": "2026-01-01 10:00", "reason": "Steam's merged cache is 5 GB (> 4 GiB)"}}
        paths.save_state(st)
        try:
            m = ui.menu(appid="9200")
            self.assertEqual(m["name"], "New Game")
            self.assertTrue(m["art"]["hero"].endswith("9200_hero.png"))
            self.assertEqual(m["cache"], "Own shader cache")
            self.assertEqual(m["notice"]["title"], "This game keeps its own shader cache now")
            self.assertIn("gsr", m["tools"])
            self.assertIsNone(ui.menu(appid="9100")["notice"])
        finally:
            st.pop("private_cache")
            paths.save_state(st)

    def test_notices_kept_and_their_time(self):
        st = {}
        for i in range(14):
            ui.remember(st, f"n{i}", "body")
        self.assertEqual(len(st["notices"]), 12)
        self.assertEqual(st["notices"][0]["title"], "n13")
        ui.remember(st, "n13", "again")
        self.assertEqual([n["title"] for n in st["notices"]].count("n13"), 1)
        st = {"notices": [{"when": "2026-01-02 10:00", "title": "X: Steam's shader cache broke", "body": "", "appid": "9100"}]}
        self.assertEqual(len(ui.notices(st, "9100")), 1)
        session = paths.SESSIONS / "9100-test.json"
        paths.write_json(session, {"appid": "9100", "start": 1, "end": ui._when("2026-01-03 10:00")})
        try:
            self.assertEqual(ui.notices(st, "9100"), [])      # (a session has ended since: it said what it had to)
            self.assertEqual(len(ui.notices(st)), 1)          # (the panel still lists it)
        finally:
            session.unlink()


class Tune(unittest.TestCase):
    """The switch that lets Game Keeper tune a game, and what its notices offer."""

    def setUp(self):
        root = Path(os.environ["GK_STEAM_ROOT"])
        self.cfg = root / "userdata/7/config/localconfig.vdf"
        self.cfg.parent.mkdir(parents=True, exist_ok=True)
        self.cfg.write_text(LOCALCONFIG)
        self.before = self.cfg.read_text()
        self.state = paths.STATE.read_text() if paths.STATE.exists() else None
        paths.save_state({})
        self.steam = mock.patch.object(steam, "steam_running", return_value=False)
        self.running = self.steam.start()
        self.quiet = contextlib.redirect_stdout(io.StringIO())
        self.quiet.__enter__()

    def tearDown(self):
        self.quiet.__exit__(None, None, None)
        self.steam.stop()
        shutil.rmtree(self.cfg.parent.parent)
        if self.state is not None:
            paths.STATE.write_text(self.state)

    def options(self):
        return steam.get_launch_options("3513350")[str(self.cfg)]

    def test_on_and_back(self):
        self.assertEqual(ui.tuning({}, "3513350")["state"], "Not tuned")
        cli.tune("3513350", True)
        self.assertIn("gamekeeper run", self.options())
        self.assertEqual(ui.tuning(paths.load_state(), "3513350")["state"], "Tuned")
        cli.tune("3513350", False)
        self.assertEqual(self.cfg.read_text(), self.before)

    def test_changed_since_only_our_words_go(self):
        cli.tune("3513350", True)
        steam.set_launch_options("3513350", "FOO=1 " + self.options() + " -novid")
        cli.tune("3513350", False)
        self.assertEqual(self.options(), "FOO=1 %command% -novid")

    def test_waits_for_steam_to_close_both_ways(self):
        self.running.return_value = True
        cli.tune("3513350", True)
        self.assertEqual(self.cfg.read_text(), self.before)
        t = ui.tuning(paths.load_state(), "3513350")
        self.assertEqual((t["tuned"], t["soon"], t["state"]), (True, True, "Tuned once Steam closes"))
        cli.tune("3513350", False)                          # (taken back before Steam closed)
        self.assertEqual(ui.tuning(paths.load_state(), "3513350")["soon"], False)
        cli.tune("3513350", True)
        self.running.return_value = False
        cli.apply_pending()
        self.assertEqual(ui.tuning(paths.load_state(), "3513350")["state"], "Tuned")
        self.running.return_value = True
        cli.tune("3513350", False)
        t = ui.tuning(paths.load_state(), "3513350")
        self.assertEqual((t["tuned"], t["soon"]), (False, True))
        self.running.return_value = False
        cli.apply_pending()
        self.assertEqual(self.options(), "PROTON_ENABLE_WAYLAND=1 game-performance %command%")
        self.assertFalse(paths.load_state().get("pending_unadopt"))

    def test_a_game_steam_never_ran(self):
        self.assertFalse(ui.tuning({}, "42")["can"])
        with self.assertRaises(SystemExit):
            cli.tune("42", True)

    def test_the_broken_caches_notice_is_fixed_by_tuning(self):
        st = {"cache_warned": {"3513350": "2026-01-02 10:00"},
              "notices": [{"when": "2026-01-02 10:00", "title": "X: Steam's shader cache broke", "appid": "3513350",
                           "body": "It isn't launched through Game Keeper. To fix: close Steam, then run gamekeeper adopt 3513350"}]}
        paths.save_state(st)
        n = ui.notices(paths.load_state())[0]
        self.assertEqual(n["action"], {"do": "tune", "label": "Fix it"})
        self.assertNotIn("gamekeeper", n["body"])
        self.running.return_value = True
        cli.tune("3513350", True)
        n = ui.notices(paths.load_state())[0]
        self.assertEqual((n.get("action"), n["done"]), (None, "Fixed once Steam closes"))
        self.running.return_value = False
        cli.apply_pending()
        self.assertIn("3513350", paths.load_state()["private_cache"])       # (its own cache with it: that's the fix)
        ns = ui.notices(paths.load_state())
        self.assertEqual([n["title"][-29:] for n in ns], ["keeps its own shader cache now"[-29:]])

    def test_a_proton_update_can_be_undone(self):
        title = "DW-Proton updated: dwproton-1 → dwproton-2"
        st = {"proton": {"DW-Proton": {"installed": "dwproton-2", "previous": "dwproton-1"}},
              "notices": [{"title": title, "body": 'Notes.\nOld build kept as "DW-Proton Previous"; undo with: gamekeeper rollback'},
                          {"title": "DW-Proton updated: dwproton-0 → dwproton-1", "body": "Old"}]}
        a, b = ui.notices(st)
        self.assertEqual((a["action"]["do"], a["body"]), ("rollback", "Notes."))
        self.assertNotIn("action", b)                       # (only the newest)
        st["proton"]["DW-Proton"] = {"installed": "dwproton-1", "previous": "dwproton-2", "skip_tag": "dwproton-2"}
        self.assertIn("Undone", ui.notices(st)[0]["done"])

    def test_no_text_tells_to_run_a_command(self):
        here = Path(__file__).resolve().parent.parent
        self.assertNotRegex((here / "atom/gamekeeper/check.py").read_text(), r"run gamekeeper|undo with")
        self.assertNotRegex((here / "qml/AtomSettings/AtomPadPage.qml").read_text(), r"run gamekeeper|gamekeeper report")

    def test_launch_options_read_in_one_pass(self):
        self.assertEqual(steam._launch_options_in(LOCALCONFIG),
                         {"3513350": "PROTON_ENABLE_WAYLAND=1 game-performance %command%", "4508340": None})


class Kill(unittest.TestCase):
    """gamekeeper kill: a frozen game's whole tree, Steam's reaper left to go by itself."""

    def wait_gone(self, pids, proc=None):
        import time
        for _ in range(50):
            if proc is not None:
                proc.poll()
            if all(not Path(f"/proc/{p}").exists() or "Z" in (ui._stat(p) or (0, 0, ""))[2:] or self.zombie(p) for p in pids):
                return True
            time.sleep(0.05)
        return False

    def zombie(self, pid):
        try:
            return Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()[0] == "Z"
        except OSError:
            return True

    def children(self, pid, n):
        import time
        for _ in range(50):
            kids = ui.tree(pid)
            if len(kids) >= n:
                return kids
            time.sleep(0.05)
        return ui.tree(pid)

    def test_a_game_without_steam(self):
        import subprocess
        p = subprocess.Popen(["sh", "-c", "sleep 60 & sleep 60 & wait"])
        kids = self.children(p.pid, 2)
        self.assertEqual(sorted(ui.kill(p.pid, dry=True)), sorted([p.pid] + kids))
        self.assertTrue(Path(f"/proc/{p.pid}").exists())      # (a dry run ends nothing)
        ui.kill(p.pid)
        p.wait(timeout=5)
        self.assertTrue(self.wait_gone(kids))

    def test_under_steams_reaper(self):
        import subprocess
        import sys as _sys
        code = "import subprocess; a = subprocess.Popen(['sleep', '60']); b = subprocess.Popen(['sleep', '60']); a.wait(); b.wait()"
        reaper = subprocess.Popen([os.path.join(TMP, "reaper"), "-c", code, "SteamLaunch", "AppId=9200"], executable=_sys.executable)
        kids = self.children(reaper.pid, 2)
        self.assertEqual(ui.game_of(kids[0]), {"appid": "9200", "root": reaper.pid})
        ended = ui.kill(kids[0])
        self.assertEqual(sorted(ended), sorted(kids))          # (everything under the reaper, not the reaper)
        self.assertEqual(reaper.wait(timeout=5), 0)            # (it goes by itself once they're gone)

    def test_the_appid_from_the_environment(self):
        import subprocess
        p = subprocess.Popen(["sleep", "60"], env=dict(os.environ, SteamAppId="4242"))
        try:
            import time
            time.sleep(0.05)
            self.assertEqual(ui.game_of(p.pid)["appid"], "4242")
        finally:
            p.kill()
            p.wait()


class NvmlSuspended(unittest.TestCase):
    """sampler._nvidia_suspended() prevents Nvml() from waking a runtime-suspended dGPU."""

    def _pci_dev(self, root, name, vendor, cls, status=None):
        d = root / name
        d.mkdir(parents=True)
        (d / "vendor").write_text(vendor + "\n")
        (d / "class").write_text(cls + "\n")
        if status is not None:
            (d / "power").mkdir()
            (d / "power/runtime_status").write_text(status + "\n")

    def test_nvidia_suspended_detection(self):
        from atom.gamekeeper import sampler
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            # No NVIDIA display devices -> False
            self._pci_dev(root, "0000:00:02.0", "0x1002", "0x030000", "active")
            self.assertFalse(sampler._nvidia_suspended(root))
            # NVIDIA audio device (class 0x040300) ignored
            self._pci_dev(root, "0000:01:00.1", "0x10de", "0x040300", "suspended")
            self.assertFalse(sampler._nvidia_suspended(root))
            # NVIDIA 3D/VGA display device suspended -> True
            self._pci_dev(root, "0000:01:00.0", "0x10de", "0x030000", "suspended")
            self.assertTrue(sampler._nvidia_suspended(root))
            # Active NVIDIA display device -> False
            (root / "0000:01:00.0/power/runtime_status").write_text("active\n")
            self.assertFalse(sampler._nvidia_suspended(root))
            # Second NVIDIA display device suspended while first active -> False
            self._pci_dev(root, "0000:02:00.0", "0x10de", "0x030200", "suspended")
            self.assertFalse(sampler._nvidia_suspended(root))
            # Both NVIDIA display devices suspended -> True
            (root / "0000:01:00.0/power/runtime_status").write_text("suspended\n")
            self.assertTrue(sampler._nvidia_suspended(root))

    def test_nvml_raises_before_cdll_when_suspended(self):
        from atom.gamekeeper import sampler
        with mock.patch.object(sampler, "_nvidia_suspended", return_value=True), \
             mock.patch.object(sampler.ctypes, "CDLL") as cdll:
            with self.assertRaisesRegex(OSError, "runtime-suspended"):
                sampler.Nvml()
            cdll.assert_not_called()
            # ui._gpu() handles the OSError cleanly and returns {}
            self.assertEqual(ui._gpu(), {})

    def test_sampler_retries_nvml_when_gpu_wakes_mid_session(self):
        import csv
        from atom.gamekeeper import sampler
        with tempfile.TemporaryDirectory() as td:
            meta = Path(td) / "sess.json"
            meta.write_text(json.dumps({"appid": "999", "start": 0}))
            attempts = [0]

            class FakeNvml:
                def __init__(self):
                    attempts[0] += 1
                    if attempts[0] < 2:
                        raise OSError("NVIDIA GPU is runtime-suspended")
                def read(self):
                    return {"gpu_util": 88, "gpu_clock": 2100, "mem_clock": 7000,
                            "gpu_temp": 64, "power_w": 72.5, "vram_mib": 4096,
                            "vram_total_mib": 8192, "reasons": 0}

            alive_calls = iter([True, True, False])
            with mock.patch.object(sampler, "Nvml", FakeNvml), \
                 mock.patch.object(sampler, "_alive", side_effect=lambda *_: next(alive_calls, False)), \
                 mock.patch.object(sampler.paths, "log"):
                sampler.sample(1, "0", meta, interval=0.01)

            rows = list(csv.DictReader(meta.with_suffix(".csv").open()))
            self.assertGreaterEqual(len(rows), 1)
            self.assertEqual(rows[-1]["gpu_util"], "88")
            self.assertEqual(json.loads(meta.read_text())["vram_total_mib"], 8192)


if __name__ == "__main__":
    unittest.main()
