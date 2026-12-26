"""Tests for modules (atom/modules.py), Antigravity hooks (atom/gemini.py, bin/gemini-hook.sh),
Gemini usage alerts, and dynamic meters-island panel ordering."""
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from datetime import datetime, timezone
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

import added  # noqa: E402
from atom import addons, caps, install, migrate, modules, options, panel, undo, util  # noqa: E402
from atom.addons import index  # noqa: E402


def _load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


gemini = _load("gemini_hooks", ROOT / "modules/gemini/gemini_hooks.py")
gem_alerts = _load("gemini_alerts", ROOT / "modules/gemini/plasmoid/contents/code/alerts.py")
t3_act = _load("t3_activity", ROOT / "modules/gemini/bin/t3-activity.py")


class Modules(unittest.TestCase):
    """What modules.py knows of the add-ons: which there are, which are on, and what goes with that. (What one may say of itself,
    and adding one: tests/test_addons.py.)"""

    def setUp(self):
        self.home = added.home(self)
        self.enterContext(mock.patch.object(undo, "keep", lambda **k: None))       # (the desk: tests/test_undo.py)

    def tearDown(self):
        for f in util._locks.values():
            f.close()
        util._locks.clear()

    def add(self, aid="marta.orbit", *brings, files=None, on=None, **more):
        """One of the person's, switched on or off (None: nobody chose)."""
        a = added.add(added.make(self.home / "made" / aid, aid, brings or [added.BUTTON], files, **more))
        if on is not None:
            modules.set_mode(a.id, "on" if on else "off", apply_live=False)
        return a

    # ------------------------------------------------------------ which there are
    def test_atoms_own_are_found_by_tier(self):
        mods = {m.id: m for m in modules.discover()}
        for nid in ("tiling", "keyboard_lights", "battery_saver", "boot_theme", "login_theme", "gamekeeper", "tv_focus", "room"):
            self.assertEqual((mods[nid].tier, mods[nid].own), ("native", True), nid)
        for oid in ("claude", "gemini", "voice", "update_check"):
            self.assertEqual((mods[oid].tier, mods[oid].own), ("optional", True), oid)
        self.assertLess(mods["claude"].order, mods["gemini"].order)
        ext = [m.id for m in modules.discover(modules.EXTERNAL_TIERS)]
        self.assertIn("claude", ext)
        self.assertNotIn("tiling", ext)
        for a, b in (("tv-focus", "tv_focus"), ("battery-saver", "battery_saver"), ("Update-Check", "update_check")):      # (- or _, both do)
            self.assertEqual(modules.get(a).id, b)
        self.assertIsNone(modules.get("orbit"))
        self.assertIsNone(modules.get("islands"), "what is part of Atom itself is no module")
        self.assertEqual([(m.widget, m.slot) for m in (mods["claude"], mods["gemini"])],
                         [("com.viviatech.claudeusage", "meters"), ("com.viviatech.geminiusage", "meters")])
        star = mods["gemini"].option("star_style")
        self.assertEqual((star.default, list(star.kind.of)), ("iridescent", ["iridescent", "google4"]))

    def test_game_keeper_keeps_the_controllers_former_id(self):
        self.assertEqual(modules.get("gamepad").id, "gamekeeper")
        for old, want in (({"gamepad": "off"}, "off"), ({"gamekeeper": "on", "gamepad": "off"}, "on"), ({"gamepad": "off", "gamekeeper": "on"}, "on")):
            util.save_json(util.SETTINGS, {"features": old})
            self.assertEqual(modules.mode("gamekeeper", util.settings()), want)

    def test_an_added_one_is_a_module_like_any_other(self):
        self.add("marta.chat", {"kind": "bar", "widget": "com.marta.chat", "slot": "meters"}, files={"plasmoid/metadata.json": '{"KPlugin": {"Id": "com.marta.chat"}}'},
                 name="Chat", line="How much of it is left", options=[{"id": "alerts", "type": "switch", "default": True}])
        a = modules.get("marta.chat")
        self.assertEqual((a.tier, a.own, a.widget), ("user", False, "com.marta.chat"))
        self.assertTrue(modules.is_enabled(a), "adding it was saying yes to it")
        self.assertEqual(panel.meter_plasmoids(include_disabled=True), ["com.viviatech.claudeusage", "com.viviatech.geminiusage", "com.marta.chat"])
        from atom import bar
        on_bar = lambda: next(i for i in bar.default_template()["zones"]["end"] if i["id"] == "meters")["widgets"]
        self.assertEqual(on_bar()[-2:], ["com.marta.chat", "com.viviatech.sysstats"])
        self.assertFalse(modules.set_mode(a, "off", apply_live=False))
        self.assertNotIn("com.marta.chat", on_bar())
        self.assertEqual(modules.set_options("marta.chat", {"alerts": "off"}, apply_live=False), {"alerts": False})
        self.assertEqual(util.settings()["modules"], {"marta": {"chat": {"mode": "off", "config": {"alerts": False}}}})
        self.assertEqual(modules.module_config("marta.chat"), {"alerts": False})

    # ------------------------------------------------------------ on or off
    def test_mode_and_options_are_kept_and_the_features_go_by_them(self):
        self.assertFalse(modules.set_mode("claude", "off", apply_live=False))
        self.assertEqual((modules.mode("claude"), modules.is_enabled("claude"), caps.feature("claude")), ("off", False, False))
        self.assertFalse(modules.set_mode("tv-focus", "off", apply_live=False))         # (by either of its names)
        self.assertEqual((modules.mode("tv_focus"), caps.feature("tv_focus")), ("off", False))
        self.assertEqual(util.settings()["modules"], {"claude": {"mode": "off"}, "tv_focus": {"mode": "off"}})
        self.assertTrue(modules.set_mode("tv_focus", "auto", apply_live=False))
        self.assertTrue(caps.feature("tv_focus"))
        self.assertFalse(modules.is_enabled("room", {"modules": {"room": {"mode": "off"}}}))
        self.assertTrue(modules.is_enabled("room", {"modules": {"room": {"mode": "on"}}}))
        self.assertEqual(modules.is_enabled("room", {}), caps.found()["room_drivers"])

        self.assertEqual(modules.set_options("gemini", {"star_style": "google4"}, apply_live=False), {"star_style": "google4"})
        self.assertEqual(modules.set_options("gemini", {"ripples": "false"}, apply_live=False), {"ripples": False})
        got = modules.module_config("gemini")
        self.assertEqual((got["star_style"], got["ripples"], got["alerts"]), ("google4", False, True))
        # several at once are one write, and one that isn't right leaves them all as they were
        self.assertEqual(modules.set_options("gemini", {"ripples": "true", "alerts": "off"}, apply_live=False), {"ripples": True, "alerts": False})
        for wrong in ({"ripples": "false", "nonexistent": "1"}, {"star_style": "neon_rainbow"}):
            with self.assertRaises(SystemExit):
                modules.set_options("gemini", wrong, apply_live=False)
        self.assertTrue(modules.module_config("gemini")["ripples"])
        with self.assertRaises(SystemExit):
            modules.set_mode("room", "maybe", apply_live=False)

    def test_auto_is_what_it_comes_to_here(self):
        """One that asks to be turned on by hand is off on auto, with everything it needs there."""
        state = {m["id"]: m for m in modules.state_list({})}
        self.assertEqual([state["depth"][k] for k in ("here", "auto", "on")], [True, False, False])
        self.assertTrue(state["tv_focus"]["auto"])
        self.assertFalse({m["id"]: m for m in modules.state_list({"modules": {"tv_focus": {"mode": "off"}}})}["tv_focus"]["on"])
        waits = added.add(added.make(self.home / "made/waits", "marta.waits", on=False))
        self.assertFalse(modules.is_enabled(waits), "it asks to be switched on by hand")

    def test_settings_that_are_not_objects_are_ignored_and_named(self):
        """`"modules": {"claude": true}`: read as if it weren't there, named by the doctor, replaced when you set it."""
        for cfg in ({"modules": {"claude": True}}, {"modules": {"claude": "on", "gemini": 3}}, {"modules": True},
                    {"modules": {"claude": {"config": [1]}}}, {"modules": ["claude"]}):
            self.assertEqual(modules.mode("claude", cfg), "auto")
            self.assertTrue(modules.module_config("claude", cfg)["clawd_seat"])
            modules.state_list(cfg), modules.module_units(cfg), index.here(cfg)
            self.assertTrue(options.problems(cfg), cfg)
            for version in (2, 3):
                util.save_json(util.SETTINGS, {"version": version} | cfg)
                modules.set_mode("claude", "off", apply_live=False)
                modules.set_options("claude", {"alerts": "false"}, apply_live=False)
                self.assertEqual(json.loads(util.SETTINGS.read_text())["modules"]["claude"], {"mode": "off", "config": {"alerts": False}})
        self.assertEqual(options.problems({"modules": {"claude": {"mode": "off", "config": {}}, "voice": {}}}), [])
        self.assertIn("'modules.claude'", options.problems({"modules": {"claude": True}})[0][0])

    # ------------------------------------------------------------ what goes with being on
    def test_a_unit_needs_its_own_capabilities(self):
        gk = modules.get("gamekeeper")
        with mock.patch.object(caps, "found", return_value={"uinput": False, "steam": True, "steam_user": True}):
            self.assertTrue(modules.detected(gk))           # (Steam alone is enough for the module)
            self.assertFalse(modules.unit_wanted(gk, "atom-plasma-pad.service"))
            self.assertTrue(modules.unit_wanted(gk, "atom-plasma-gamekeeper.timer"))
            units = modules.module_units({"modules": {"gamekeeper": {"mode": "on"}}})
            self.assertNotIn("atom-plasma-pad.service", units)
            self.assertIn("atom-plasma-gamekeeper-steam.path", units)
        with mock.patch.object(caps, "found", return_value={"uinput": False, "steam": False}):
            self.assertFalse(modules.detected(gk))
            self.assertEqual(len(modules.missing(gk)), 1)
        self.assertIn("atom-plasma-gamekeeper.service", modules.inactive_units())

    ORBIT = [{"kind": "bar", "widget": "com.marta.orbit", "slot": "status"}, {"kind": "service", "units": ["orbit.service"]}]
    ITS_FILES = {"plasmoid/metadata.json": '{"KPlugin": {"Id": "com.marta.orbit"}}', "qml/Orbit/qmldir": "module Orbit\n", "systemd/orbit.service": "[Service]\n"}

    def test_switching_one_on_puts_it_in_place_and_off_stops_it(self):
        """Its widget, its QML and its unit where the desktop finds them, without `atom install`."""
        a = self.add("marta.orbit", *self.ORBIT, files=self.ITS_FILES, on=False)
        places = [modules.PLASMOIDS / "com.marta.orbit", modules.QML / "Orbit", modules.UNITS / "orbit.service"]
        self.assertNotIn(a, modules.in_place())
        self.assertEqual([p.is_symlink() for p in places], [False] * 3)
        with mock.patch.object(panel, "sync_meter_modules", return_value=[]):
            self.assertTrue(modules.set_mode("marta.orbit", "on"))
            self.assertEqual([p.exists() for p in places], [True] * 3)
            self.assertIn("now", places[0].readlink().parts, "a new version moves with it")
            self.assertIn("enable --now orbit.service", self.ran)
            self.assertIn(a.id, [x.id for x in modules.in_place()])
            self.assertFalse(modules.set_mode("marta.orbit", "off"))
        self.assertIn("disable --now orbit.service", self.ran)

    def test_hooks_run_and_say_what_they_did(self):
        self.add("marta.acme", files={"setup.py": "import json, sys\ncmd = sys.argv[1]\n"
                 "if cmd == 'install':\n    print(json.dumps({'done': ['acme installed'], 'notes': ['restart acme'], 'rewritten': ['/tmp/acme.json']}))\n"
                 "elif cmd == 'doctor':\n    print(json.dumps([{'ok': True, 'what': 'acme healthy', 'fix': ''}]))\n"},
                 setup="setup.py", hooks=["enable", "disable", "install", "doctor"])

        class Plan:
            dry, done, blocked = True, [], []

        cfg = {"modules": {m.id: {"mode": "off"} for m in modules.discover("optional")}}
        notes, rewritten = modules.run_install_hooks(Plan, cfg)
        self.assertEqual((Plan.done, notes, rewritten), (["acme installed"], ["restart acme"], {Path("/tmp/acme.json")}))
        self.assertIn((True, "acme healthy", ""), modules.doctor_checks(cfg))
        off = cfg | {"modules": cfg["modules"] | {"marta": {"acme": {"mode": "off"}}}}
        self.assertEqual(modules.run_install_hooks(Plan, off), ([], set()))

    def test_what_one_brings_itself(self):
        """How it's found on a machine, its own colour in every palette, the packages it needs: all from its addon.json."""
        from atom import updater, walls
        self.add("marta.orbit", needs=[{"id": "orbit_cli", "name": "Orbit", "commands": ["no-such-orbit"], "paths": ["~/.orbit"]}],
                 colours={"orbit": "#10a37f", "primary": "#ff0000"})
        a = modules.get("marta.orbit")
        with mock.patch.object(caps, "HOME", self.home):
            caps._looked.cache_clear()
            self.assertEqual((modules.detected(a), modules.missing(a)), (False, ["Orbit"]))
            (self.home / ".orbit").mkdir()
            caps._looked.cache_clear()
            self.assertTrue(modules.detected(a))
        with mock.patch.object(walls, "thumb", lambda img: "thumb"):
            p = walls.with_meta({"primary": "#7aa2f7"}, "wall.jpg")
        self.assertEqual((p["orbit"], p["primary"]), ("#10a37f", "#7aa2f7"))      # (the palette's own names win)
        self.assertEqual(updater.requirements()["families"]["arch"]["features"]["claude"], [{"pkg": "jq"}])
        wanted = lambda cfg: [p["pkg"] for p in updater.wanted_packages(updater.requirements(), cfg)]
        self.assertIn("jq", wanted({"modules": {"claude": {"mode": "on"}}}))
        self.assertNotIn("jq", wanted({"modules": {"claude": {"mode": "off"}}}))

    # ------------------------------------------------------------ Atom's own, each in its place
    def test_what_you_see_is_on_the_theme_page_and_the_rest_in_atom_settings(self):
        """`look` options are drawn by the Customize page, which knows switches and choices; the others by their page in Atom Settings."""
        for m in modules.discover():
            for o in m.options:
                if o.look:
                    self.assertIn(type(o.kind).__name__, ("Switch", "Choice"), o.path)
                if type(o.kind).__name__ == "Data":
                    self.assertTrue(o.hidden, o.path)
        claude = modules.get("claude")
        self.assertTrue(claude.option("clawd_seat").look)
        self.assertFalse(claude.option("alerts").look)

    def test_everything_of_atoms_own_can_be_read(self):
        self.assertEqual([what for what, _ in addons.problems()], [])
        self.assertEqual([(a.id, a.notes) for a in addons.own() if a.notes], [])

    # where Core may say a module's name, and why
    MAY_NAME = {
        "atom/migrate.py": "the names things had in older versions",
        "atom/data/credits.json": "whose work the product is made with, its modules' parts included",
        "atom/manager.py": "who wrote the commits, by the names in them",
        "plasmoids/com.viviatech.launcher/contents/ui/manager/ManagerPage.qml": "the pages of who wrote the commits",
        "atom/install.py": "the files of the user's that may call Atom's scripts",
        "qml/Rice/things.js": "made from every addon.json that comes with this copy (atom/addons/index.py)",
        "qml/Atom/panels/control/audio.js": "what a browser calls a call's audio stream",
    }

    def test_core_never_names_an_optional_module(self):
        """Atom Core (everything that ships but modules/) doesn't name a module of modules/, in code or in words: what
        it needs to know of one is in the module's addon.json (docs/ADDONS.md)."""
        core = ("atom", "bin", "qml", "plasmoids", "kwin", "lnf", "wallpapers", "pkg", "templates", "shell", "systemd", "plasma-style",
                "rice.py", "install.sh")
        names = set()
        for a in modules.discover("optional"):
            ids = [o.path.rpartition(".")[2] for o in a.options]
            names |= {a.id, a.id.replace("_", "-"), a.folder.name, a.widget, *a.units, *(q.name for q in a.extras),
                      *(t.id for k in ("figure", "panel") for t in a.of(k)), *(i for i in ids if "_" in i)}         # (a one-word option is anybody's)
        names -= {"", "notice"}
        self.assertGreaterEqual(names, {"claude", "clawd", "gemini", "voice", "update-check", "AtomClaude"})
        named = {}
        files = subprocess.run(["git", "-C", str(ROOT), "ls-files", "-co", "--exclude-standard", "--", *core], capture_output=True,
                               text=True, check=True).stdout.splitlines()
        for f in files:
            try:
                text = (ROOT / f).read_text().lower()
            except (UnicodeDecodeError, OSError):       # (a picture, a built shader; a link to a folder; one just deleted)
                continue
            for n in names:
                if n.lower() in text:
                    named.setdefault(f, set()).add(n)
        self.assertGreater(len(files), 300)
        self.assertEqual({f: sorted(n) for f, n in named.items() if f not in self.MAY_NAME}, {})
        self.assertEqual(sorted(set(self.MAY_NAME) - set(named)), [], "these don't name a module any more: take them off MAY_NAME")

    def test_the_room_connector_knows_no_device(self):
        """The Room connector and its controls ship no port, header or name of anybody's own lights."""
        devices = ("48723", "48724", "X-Lamp", "X-Roomlight", "Bedside lamp", "Pixel screen", "LED strip")
        for f in ("qml/Atom/RoomLight.qml", "modules/room/Panel.qml", "qml/Atom/panels/control/RoomCard.qml",
                  "plasmoids/com.viviatech.status/contents/ui/main.qml"):
            text = (ROOT / f).read_text()
            self.assertEqual([d for d in devices if d in text], [], f)

    def test_a_module_colour_has_the_same_fallback_in_its_qml(self):
        text = (ROOT / "modules/claude/qml/AtomClaude/ClaudePalette.qml").read_text()
        self.assertIn(f'values.claude ?? "{modules.get("claude").colours["claude"]}"', text)

    def test_optional_modules_live_in_their_own_folder(self):
        self.assertFalse((ROOT / "atom/claude.py").exists())
        self.assertFalse((ROOT / "atom/gemini.py").exists())
        self.assertFalse((ROOT / "plasmoids/com.viviatech.claudeusage").exists())
        self.assertFalse((ROOT / "plasmoids/com.viviatech.geminiusage").exists())
        self.assertFalse((ROOT / "bin/update-check.py").exists())
        rice_files = [p.name for p in (ROOT / "qml/Rice").iterdir()]
        for name in rice_files:
            self.assertFalse(name.startswith(("Clawd", "Claude", "Gemini")),
                             f"qml/Rice/{name} belongs inside modules/, not Core Design System")


class GeminiHooks(unittest.TestCase):
    def test_plan_fresh_idempotent_and_remove(self):
        text, done = gemini.plan("", enabled=True)
        self.assertTrue(done)
        data = json.loads(text)
        self.assertIn(gemini.HOOK_NAME, data)
        spec = data[gemini.HOOK_NAME]
        self.assertIn("PreInvocation", spec)
        self.assertIn("PostToolUse", spec)
        self.assertIn("Stop", spec)
        # Never register PreToolUse so permission prompts are untouched
        self.assertNotIn("PreToolUse", spec)

        # Idempotent
        self.assertEqual(gemini.plan(text, enabled=True), (None, []))

        # Preserves unrelated user hooks when adding/removing
        data["my-linter"] = {"PostToolUse": [{"matcher": "run_command", "hooks": [{"command": "./lint.sh"}]}]}
        removed, rdone = gemini.plan(json.dumps(data), enabled=False)
        self.assertTrue(rdone)
        after = json.loads(removed)
        self.assertNotIn(gemini.HOOK_NAME, after)
        self.assertIn("my-linter", after)

    def test_invalid_json_raises(self):
        with self.assertRaises(ValueError):
            gemini.plan("[1, 2]")

    def test_hook_script_writes_activity_and_outputs_json(self):
        tmp = Path(tempfile.mkdtemp())
        env = dict(os.environ, HOME=str(tmp))
        payload = json.dumps({"toolCall": {"name": "run_command"}, "modelName": "gemini-4-neon"})
        res = subprocess.run(
            ["bash", str(ROOT / "modules/gemini/bin/gemini-hook.sh"), "post"],
            input=payload, text=True, capture_output=True, env=env, check=True,
        )
        self.assertEqual(json.loads(res.stdout.strip()), {})
        act = json.loads((tmp / ".cache/gemini/activity.json").read_text())
        self.assertEqual(act["event"], "post")
        self.assertEqual(act["tool"], "run_command")
        self.assertEqual(act["model"], "gemini-4-neon")
        self.assertGreater(act["ts"], 0)

    def test_hook_script_works_without_jq(self):
        tmp = Path(tempfile.mkdtemp())
        # Build a minimal PATH with bash, python3, cat, mkdir, date, mv — explicitly excluding jq
        no_jq_bin = tmp / "bin"
        no_jq_bin.mkdir()
        for cmd in ("bash", "python3", "cat", "mkdir", "date", "mv"):
            src = shutil.which(cmd)
            if src:
                (no_jq_bin / cmd).symlink_to(src)
        env = dict(os.environ, HOME=str(tmp), PATH=str(no_jq_bin))
        payload = json.dumps({"toolCall": {"name": "run_command"}, "modelName": "gemini-4-neon"})
        res = subprocess.run(
            ["bash", str(ROOT / "modules/gemini/bin/gemini-hook.sh"), "post"],
            input=payload, text=True, capture_output=True, env=env, check=True,
        )
        self.assertEqual(json.loads(res.stdout.strip()), {})
        act = json.loads((tmp / ".cache/gemini/activity.json").read_text())
        self.assertEqual(act["event"], "post")
        self.assertEqual(act["tool"], "run_command")
        self.assertEqual(act["model"], "gemini-4-neon")
        self.assertGreater(act["ts"], 0)


class GeminiAlerts(unittest.TestCase):
    def test_parses_t3_and_local_and_picks_newer(self):
        tmp = Path(tempfile.mkdtemp())
        saved = (gem_alerts.T3_CACHE, gem_alerts.LOCAL_CACHE, gem_alerts.SETTINGS)
        try:
            gem_alerts.T3_CACHE = tmp / "antigravity.json"
            gem_alerts.LOCAL_CACHE = tmp / "gemini-usage.json"
            gem_alerts.SETTINGS = tmp / "settings.json"
            t1 = "2026-11-24T22:00:00.000Z"
            r5 = "2026-11-25T02:00:00.000Z"
            gem_alerts.T3_CACHE.write_text(json.dumps({
                "usageLimits": {
                    "checkedAt": t1,
                    "windows": [
                        {"id": "3p-5h", "usedPercent": 10},
                        {"id": "gemini-5h", "usedPercent": 45.7, "resetsAt": r5},
                        {"id": "gemini-weekly", "usedPercent": 36.6, "resetsAt": "2026-11-30T20:00:00.000Z"},
                    ],
                }
            }))
            wins = gem_alerts.newest()
            self.assertEqual([w[0] for w in wins], ["gemini-5h", "gemini-weekly"])
            self.assertAlmostEqual(wins[0][2], 45.7)
            self.assertEqual(wins[0][3], datetime(2026, 11, 25, 2, 0, tzinfo=timezone.utc).timestamp())

            # Newer local cache wins
            t2 = int(datetime(2026, 11, 24, 22, 10, tzinfo=timezone.utc).timestamp())
            gem_alerts.LOCAL_CACHE.write_text(json.dumps({
                "updated": t2,
                "five_hour": {"used_percentage": 84, "resets_at": t2 + 3600},
            }))
            wins2 = gem_alerts.newest()
            self.assertEqual(wins2[0][0], "gemini-5h")
            self.assertEqual(wins2[0][2], 84.0)

            # Settings disable alerts cleanly
            gem_alerts.SETTINGS.write_text(json.dumps({"modules": {"gemini": {"mode": "on", "config": {"alerts": False}}}}))
            self.assertFalse(gem_alerts._alerts_enabled())
            gem_alerts.SETTINGS.write_text(json.dumps({"modules": {"gemini": {"mode": "off", "config": {"alerts": True}}}}))
            self.assertFalse(gem_alerts._alerts_enabled())
        finally:
            gem_alerts.T3_CACHE, gem_alerts.LOCAL_CACHE, gem_alerts.SETTINGS = saved


class T3ActivityProbe(unittest.TestCase):
    def test_detects_running_and_completed_runs(self):
        import sqlite3
        tmp = Path(tempfile.mkdtemp())
        db = tmp / "statev2.sqlite"
        con = sqlite3.connect(db)
        con.execute(
            "CREATE TABLE orchestration_v2_projection_runs "
            "(run_id TEXT, provider TEXT, status TEXT, requested_at TEXT, completed_at TEXT)"
        )
        now = datetime(2026, 11, 24, 23, 0, 0, tzinfo=timezone.utc)
        con.execute(
            "INSERT INTO orchestration_v2_projection_runs VALUES ('r1', 'antigravity', 'running', ?, NULL)",
            ("2026-11-24T22:59:30.000Z",),
        )
        con.execute(
            "INSERT INTO orchestration_v2_projection_runs VALUES ('r2', 'antigravity', 'completed', ?, ?)",
            ("2026-11-24T22:50:00.000Z", "2026-11-24T22:52:00.000Z"),
        )
        con.execute(
            "INSERT INTO orchestration_v2_projection_runs VALUES ('r3', 'claudeAgent', 'running', ?, NULL)",
            ("2026-11-24T22:59:45.000Z",),
        )
        con.commit()
        con.close()

        res = t3_act.query("antigravity", db_path=db, now=now.timestamp())
        self.assertEqual(res["running"], 1)
        self.assertEqual(res["status"], "running")

        # Stale run > 2 hours old is ignored
        res_stale = t3_act.query("antigravity", db_path=db, now=now.timestamp() + 3 * 3600)
        self.assertEqual(res_stale["running"], 0)
        self.assertEqual(res_stale["status"], "idle")

        # Missing DB cleanly returns idle
        res_missing = t3_act.query("antigravity", db_path=tmp / "nope.sqlite", now=now.timestamp())
        self.assertEqual(res_missing["running"], 0)


class NamespaceMigrationAndBranding(unittest.TestCase):
    def test_namespace_v4_migration(self):
        with tempfile.TemporaryDirectory() as td:
            tmp = Path(td)
            cfg = tmp / ".config"
            cfg.mkdir()
            applets = cfg / "plasma-org.kde.plasma.desktop-appletsrc"
            applets.write_text(
                "[Containments][1][Applets][2]\n"
                "plugin=com.legacy.launcher\n"
                "[Containments][1][Applets][3]\n"
                "plugin=com.legacy.clock\n"
                "[Containments][1][Applets][4]\n"
                "plugin=com.viviatech.status\n"
                "[Containments][1][Applets][5]\n"
                "plugin=org.kde.plasma.panelspacer\n"
                "[Containments][1][Applets][6]\n"
                "plugin=com.user.chatgpt\n"
            )
            kdeglobals = cfg / "kdeglobals"
            kdeglobals.write_text("[KDE]\nLookAndFeelPackage=com.legacy.rice\n")
            ksplashrc = cfg / "ksplashrc"
            ksplashrc.write_text("[KSplash]\nTheme=com.legacy.rice\n")
            kwinrc = cfg / "kwinrc"
            kwinrc.write_text("[Wayland]\nInputMethod=/home/user/.local/share/applications/org.legacy.atom-pad-im.desktop\n")

            self.assertGreaterEqual(migrate.VERSION, 4)
            migrate.namespace_v4(config_dir=cfg)

            applets_after = applets.read_text()
            self.assertIn("plugin=com.viviatech.launcher", applets_after)
            self.assertIn("plugin=com.viviatech.clock", applets_after)
            self.assertIn("plugin=com.viviatech.status", applets_after)
            self.assertIn("plugin=org.kde.plasma.panelspacer", applets_after)
            self.assertIn("plugin=com.user.chatgpt", applets_after)
            self.assertNotIn("com.legacy.", applets_after)
            self.assertEqual(kdeglobals.read_text(), "[KDE]\nLookAndFeelPackage=com.viviatech.rice\n")
            self.assertEqual(ksplashrc.read_text(), "[KSplash]\nTheme=com.viviatech.rice\n")
            self.assertEqual(
                kwinrc.read_text(),
                "[Wayland]\nInputMethod=/home/user/.local/share/applications/org.viviatech.atom-pad-im.desktop\n",
            )

            # Idempotent on already-migrated files
            migrate.namespace_v4(config_dir=cfg)
            self.assertEqual(applets.read_text(), applets_after)

            # Full upgrade() advances state-version from 3 to the latest
            state_dir = tmp / "state"
            state_dir.mkdir()
            vfile = state_dir / "state-version"
            vfile.write_text("3\n")
            orig_vfile, orig_home = migrate.VERSION_FILE, util.HOME
            try:
                migrate.VERSION_FILE = vfile
                util.HOME = tmp
                migrate.upgrade()
                self.assertEqual(vfile.read_text().strip(), str(migrate.VERSION))
            finally:
                migrate.VERSION_FILE, util.HOME = orig_vfile, orig_home

    def test_migrate_drops_colorizer_leftovers(self):
        from atom import migrate
        with tempfile.TemporaryDirectory() as tmp:
            state, cache = Path(tmp) / "state", Path(tmp) / "cache"
            (state / "colorizer/23-abc-free").mkdir(parents=True)
            (state / "colorizer/23-abc-free/settings.json").write_text("{}")
            (cache / "colorizer").mkdir(parents=True)
            (cache / "colorizer/23.sha1").write_text("x")
            (state / "palette.json").write_text("{}")
            migrate.colorizer_v5(state=state, cache=cache)
            self.assertFalse((state / "colorizer").exists())
            self.assertFalse((cache / "colorizer").exists())
            self.assertTrue((state / "palette.json").exists())
            migrate.colorizer_v5(state=state, cache=cache)          # (nothing left: still fine)

    def test_install_unlinks_stale_repo_symlinks_only(self):
        with tempfile.TemporaryDirectory() as td:
            tmp = Path(td)
            plasmoids_dir = tmp / "plasmoids"
            plasmoids_dir.mkdir()
            # Broken symlink pointing inside ROOT/plasmoids -> removed
            stale = plasmoids_dir / "com.legacy.launcher"
            stale.symlink_to(ROOT / "plasmoids/com.legacy.launcher")
            # Valid symlink pointing inside ROOT/plasmoids -> kept
            valid = plasmoids_dir / "com.viviatech.launcher"
            valid.symlink_to(ROOT / "plasmoids/com.viviatech.launcher")
            # Broken symlink pointing elsewhere -> left alone
            unrelated = plasmoids_dir / "com.other.widget"
            unrelated.symlink_to(tmp / "nonexistent/com.other.widget")

            plan = install.Plan(dry=False)
            plan.unlink_stale(plasmoids_dir, ROOT / "plasmoids")
            self.assertFalse(stale.is_symlink())
            self.assertTrue(valid.is_symlink())
            self.assertTrue(unrelated.is_symlink())
            self.assertEqual(plan.done, [f"unlink stale {stale}"])

    def test_viviatech_branding_and_no_legacy_personal_refs(self):
        import base64
        import re

        for d in sorted((ROOT / "plasmoids").iterdir()):
            if not d.is_dir():
                continue
            self.assertTrue(d.name.startswith("com.viviatech."), d.name)
            kp = json.loads((d / "metadata.json").read_text())["KPlugin"]
            self.assertEqual(kp["Id"], d.name)
            self.assertEqual(kp["Authors"], [{"Name": "ViVia Technologies"}])
            self.assertEqual(kp["Website"], "https://viviatechnologies.com/atom/")

        lnf_dirs = [d for d in (ROOT / "lnf").iterdir() if d.is_dir()]
        self.assertEqual([d.name for d in lnf_dirs], ["com.viviatech.rice"])
        kp = json.loads((lnf_dirs[0] / "metadata.json").read_text())["KPlugin"]
        self.assertEqual(kp["Id"], "com.viviatech.rice")
        self.assertEqual(kp["Authors"], [{"Name": "ViVia Technologies"}])
        self.assertEqual(kp["Website"], "https://viviatechnologies.com/atom/")

        if (ROOT / ".git").exists():
            tokens = [base64.b64decode(b).decode() for b in (b"emlub3h4", b"c2FtaXI=")]
            pat = re.compile("|".join(tokens), re.IGNORECASE)
            tracked = subprocess.check_output(["git", "ls-files"], cwd=ROOT, text=True).splitlines()
            hits = []
            for rel in tracked:
                p = ROOT / rel
                if not p.is_file():
                    continue
                try:
                    txt = p.read_text()
                except UnicodeDecodeError:
                    continue
                if pat.search(txt):
                    hits.append(rel)
            self.assertEqual(hits, [], f"Legacy personal references remain in: {hits}")


if __name__ == "__main__":
    unittest.main()
