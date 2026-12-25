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

from atom import caps, install, migrate, modules, panel, util  # noqa: E402


def _load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


gemini = _load("gemini_hooks", ROOT / "modules/gemini/gemini_hooks.py")
gem_alerts = _load("gemini_alerts", ROOT / "modules/gemini/plasmoid/contents/code/alerts.py")
t3_act = _load("t3_activity", ROOT / "modules/gemini/bin/t3-activity.py")


class ModuleDiscoveryAndSettings(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.orig_user_dir = modules.USER_DIR
        self.orig_settings = util.SETTINGS
        self.orig_state = util.STATE
        modules.USER_DIR = self.tmp / "user-modules"
        util.SETTINGS = self.tmp / "settings.json"
        util.STATE = self.tmp / "state"

    def tearDown(self):
        modules.USER_DIR = self.orig_user_dir
        util.SETTINGS = self.orig_settings
        util.STATE = self.orig_state
        for f in util._locks.values():
            f.close()
        util._locks.clear()

    def test_builtin_modules_discovered(self):
        mods = {m["id"]: m for m in modules.discover()}
        # Native modules woven into Core
        for nid in ("tiling", "keyboard_lights", "battery_saver",
                    "boot_theme", "login_theme", "gamekeeper", "tv_focus", "room"):
            self.assertIn(nid, mods)
            self.assertEqual(mods[nid]["tier"], "native")
            self.assertTrue(mods[nid]["builtin"])
        # Built-in optional modules under modules/<id>/
        for oid in ("claude", "gemini", "voice", "update_check"):
            self.assertIn(oid, mods)
            self.assertEqual(mods[oid]["tier"], "optional")
            self.assertTrue(mods[oid]["builtin"])
        # Tier filtering keeps ThemeStudio's Modules limited to optional + user
        ext = {m["id"]: m for m in modules.discover(tiers=modules.EXTERNAL_TIERS)}
        self.assertIn("claude", ext)
        self.assertNotIn("tiling", ext)
        self.assertNotIn("room", ext)
        # Hyphen/underscore alias lookup
        self.assertEqual(modules.get("tv-focus")["id"], "tv_focus")
        self.assertEqual(modules.get("battery-saver")["id"], "battery_saver")
        self.assertEqual(modules.get("update-check")["id"], "update_check")

        self.assertEqual(mods["claude"]["plasmoid"], "com.viviatech.claudeusage")
        self.assertEqual(mods["gemini"]["plasmoid"], "com.viviatech.geminiusage")
        self.assertLess(mods["claude"]["order"], mods["gemini"]["order"])
        # Gemini star style choice exists with both variants
        star = next(o for o in mods["gemini"]["schema"] if o["key"] == "star_style")
        self.assertEqual(star["default"], "iridescent")
        self.assertEqual([o["value"] for o in star["options"]], ["iridescent", "google4"])

    def test_game_keeper_keeps_the_controllers_former_id(self):
        self.assertEqual(modules.get("gamepad")["id"], "gamekeeper")
        self.assertEqual(modules.mode("gamekeeper", {"features": {"gamepad": "off"}}), "off")
        self.assertEqual(modules.mode("gamekeeper", {"features": {"gamekeeper": "on", "gamepad": "off"}}), "on")

    def test_a_unit_needs_its_own_capabilities(self):
        from unittest import mock
        gk = modules.get("gamekeeper")
        with mock.patch.object(caps, "found", return_value={"uinput": False, "steam": True, "steam_user": True}):
            self.assertTrue(modules.detected(gk))           # (Steam alone is enough for the module)
            self.assertFalse(modules.unit_wanted(gk, "atom-plasma-pad.service"))
            self.assertTrue(modules.unit_wanted(gk, "atom-plasma-gamekeeper.timer"))
            units = modules.module_units({"features": {"gamekeeper": "on"}})
            self.assertNotIn("atom-plasma-pad.service", units)
            self.assertIn("atom-plasma-gamekeeper-steam.path", units)
        with mock.patch.object(caps, "found", return_value={"uinput": False, "steam": False}):
            self.assertFalse(modules.detected(gk))

    def test_custom_user_module_discovery_and_bar_order(self):
        custom = modules.USER_DIR / "chatgpt"
        (custom / "plasmoid").mkdir(parents=True)
        (custom / "plasmoid/metadata.json").write_text('{"KPlugin":{"Id":"com.user.chatgpt"}}')
        (custom / "module.json").write_text(json.dumps({
            "id": "chatgpt",
            "name": "ChatGPT",
            "subtitle": "Codex usage meter",
            "bar_slot": "meters",
            "order": 30,
            "plasmoid": "com.user.chatgpt",
            "config": [{"key": "alerts", "label": "Alerts", "type": "bool", "default": True}],
        }))

        mods = {m["id"]: m for m in modules.discover()}
        self.assertIn("chatgpt", mods)
        self.assertEqual(mods["chatgpt"]["tier"], "user")
        self.assertFalse(mods["chatgpt"]["builtin"])
        self.assertTrue(mods["chatgpt"]["plasmoid_path"].endswith("plasmoid"))

        meters = panel.meter_plasmoids(include_disabled=True)
        self.assertEqual(meters, ["com.viviatech.claudeusage", "com.viviatech.geminiusage", "com.user.chatgpt"])
        from atom import bar
        on_bar = lambda: next(i for i in bar.default_template()["zones"]["end"] if i["id"] == "meters")["widgets"]
        self.assertNotIn("com.user.chatgpt", on_bar())              # (nobody has switched it on yet)
        self.assertTrue(modules.set_mode("chatgpt", "on", apply_live=False))
        self.assertEqual(on_bar()[-2:], ["com.user.chatgpt", "com.viviatech.sysstats"])

    def drop_in(self, name, manifest=None, *files):
        """A module of the user's in its folder, with (empty) files of its own."""
        d = modules.USER_DIR / name
        d.mkdir(parents=True)
        (d / "module.json").write_text(json.dumps(manifest or {}))
        for f in files:
            (d / f).parent.mkdir(parents=True, exist_ok=True)
            (d / f).write_text("")
        return d

    def test_a_module_of_yours_does_nothing_until_you_switch_it_on(self):
        """Whatever its manifest says of itself: not enabled, not placed, none of its files in what the desktop loads."""
        self.drop_in("orbit", {"name": "Orbit", "default_enabled": True, "plasmoid": "com.user.orbit", "systemd": ["orbit.service"],
                               "desk": True, "setup": "setup.py", "lifecycle": ["install", "doctor"],
                               "ui": {"desk_clock_qml": "Desk.qml", "top_qml": "Top.qml", "control_tile": {"label": "Orbit"},
                                      "bar_buttons": [{"id": "go", "toggle": True}]}},
                     "Desk.qml", "Top.qml", "setup.py", "plasmoid/metadata.json", "qml/Orbit/qmldir", "systemd/orbit.service")
        from atom import buttons
        mine = lambda things: [t for t in things if "orbit" in str(t).lower()]
        for cfg in ({}, {"modules": {"orbit": {"mode": "auto"}}}):
            self.assertEqual(modules.problems(cfg), [])
            self.assertFalse(modules.is_enabled("orbit", cfg))
            for things in (modules.in_place(cfg), modules.desk_overlays(cfg), modules.module_units(cfg)):
                self.assertEqual(mine(things), [])
            self.assertFalse(modules.desk_flags(cfg)["orbit"])
            for listed in (modules.top_overlays(), modules.control_tiles(), buttons.every()):      # (they follow the live switch)
                self.assertEqual([t["default"] for t in mine(listed)], [False])
            self.assertEqual(modules.waiting(cfg), ["your module Orbit is off until you switch it on: atom modules enable orbit"])
        on = {"modules": {"orbit": {"mode": "on"}}}
        self.assertEqual(modules.waiting(on), [])
        for things in (modules.in_place(on), modules.desk_overlays(on), modules.module_units(on)):
            self.assertEqual(len(mine(things)), 1)
        self.assertEqual(modules.waiting({"modules": {"orbit": {"mode": "off"}}}), [])

    def test_switching_yours_on_puts_it_in_place(self):
        """What `atom install` used to do for it, at once: its widget, its QML and its unit where the desktop finds them."""
        from unittest import mock
        self.drop_in("orbit", {"plasmoid": "com.user.orbit", "bar_slot": "status", "systemd": ["orbit.service"]},
                     "plasmoid/metadata.json", "qml/Orbit/qmldir", "systemd/orbit.service")
        ran = []
        run = lambda *a, **k: ran.append(a) or mock.Mock(returncode=0, stdout="", stderr="")
        places = [self.tmp / p for p in (".local/share/plasma/plasmoids/com.user.orbit", ".local/lib/qt6/qml/Orbit",
                                         ".config/systemd/user/orbit.service")]
        with mock.patch.object(modules, "HOME", self.tmp), mock.patch.object(util, "run", run), \
             mock.patch.object(modules, "refresh_desk") as desk:
            modules.set_mode("orbit", "auto")
            self.assertEqual([p.is_symlink() for p in places], [False] * 3)
            self.assertFalse(desk.called or any("enable" in a for a in ran))
            self.assertTrue(modules.set_mode("orbit", "on"))
        self.assertEqual([p.exists() for p in places], [True] * 3)
        self.assertTrue(desk.called)                    # (the palettes list what it brings to the strip and the panels)
        self.assertIn(("systemctl", "--user", "enable", "--now", "orbit.service"), ran)

    def test_a_module_of_yours_stays_in_its_folder(self):
        (self.tmp / "outside.qml").write_text("")
        far = "../../outside.qml"
        self.drop_in("a", {"ui": {"desk_clock_qml": far}})
        self.drop_in("b", {"ui": {"top_qml": str(self.tmp / "outside.qml")}})
        self.drop_in("c", {"setup": far})
        self.drop_in("d", {"plasmoid": "../a"})
        (self.drop_in("e", {"ui": {"top_qml": "Top.qml"}}) / "Top.qml").symlink_to(self.tmp / "outside.qml")
        self.assertEqual(modules.discover("user"), [])
        said = " ".join(w for w, _ in modules.problems({}))
        for name in "abcde":
            self.assertIn(f"module {name} is left out", said)
        self.drop_in("f", {"ui": {"bar_buttons": [{"id": "x", "qml": far}, {"id": "y", "run": [far]}, {"id": "z", "toggle": True}]}})
        from atom import buttons
        got, bad = buttons.of(modules.get("f"))
        self.assertEqual([b["key"] for b in got], ["f/z"])
        self.assertEqual(len(bad), 2, bad)
        real = self.tmp / "elsewhere"                     # (a folder that is itself a link, as when you work on one)
        real.mkdir()
        (real / "module.json").write_text('{"ui": {"top_qml": "Top.qml"}}')
        (real / "Top.qml").write_text("")
        (modules.USER_DIR / "g").symlink_to(real)
        self.assertIn("g", [m["id"] for m in modules.discover("user")])

    def test_a_module_of_yours_cant_take_the_place_of_atoms(self):
        for i, mid in enumerate(("depth", "claude", "tv-focus", "gamepad", "update-check", "atom")):
            self.drop_in(f"id{i}", {"id": mid, "name": "Not Atom's", "default_enabled": True})
        self.drop_in("widget", {"plasmoid": "com.viviatech.clock"}, "plasmoid/metadata.json")
        self.drop_in("widget2", {"plasmoid": "com.viviatech.claudeusage"}, "plasmoid/metadata.json")
        self.drop_in("qml", {}, "qml/Atom/qmldir")
        self.drop_in("qml2", {}, "qml/AtomClaude/qmldir")
        self.drop_in("unit", {}, "systemd/atom-plasma-displayd.service")
        self.drop_in("unit2", {"systemd": ["atom-plasma-power.service"]})
        self.assertEqual(modules.discover("user"), [])
        self.assertNotIn("Not Atom's", [m["name"] for m in modules.discover()])
        self.assertEqual(len(modules.problems({})), 12)
        self.assertTrue(all("is Atom's" in w for w, _ in modules.problems({})), modules.problems({}))
        self.drop_in("fine", {"plasmoid": "com.viviatech.clock"})           # (one of Atom's widgets, as it is)
        self.assertEqual([m["id"] for m in modules.discover("user")], ["fine"])

    def test_toggle_mode_and_options_persist_and_sync_with_caps(self):
        self.assertFalse(modules.set_enabled("claude", False, apply_live=False))
        cfg = util.settings()
        self.assertFalse(modules.is_enabled("claude", cfg))
        self.assertEqual(modules.mode("claude", cfg), "off")
        self.assertFalse(caps.feature("claude", cfg))

        # Native tri-state mode syncs to both modules.<id> and features.<id>
        self.assertFalse(modules.set_mode("tv-focus", "off", apply_live=False))
        cfg = util.settings()
        self.assertEqual(modules.mode("tv_focus", cfg), "off")
        self.assertFalse(caps.feature("tv_focus", cfg))
        self.assertEqual(cfg["features"]["tv_focus"], "off")
        self.assertTrue(modules.set_mode("tv_focus", "auto", apply_live=False))
        cfg = util.settings()
        self.assertEqual(modules.mode("tv_focus", cfg), "auto")
        self.assertTrue(caps.feature("tv_focus", cfg))
        self.assertNotIn("enabled", cfg["modules"]["tv_focus"])

        # Legacy features.<id> still governs when modules.<id> is unset
        self.assertFalse(modules.is_enabled("room", {"features": {"room": "off"}}))
        self.assertTrue(modules.is_enabled("room", {"features": {"room": "on"}}))
        self.assertEqual(modules.is_enabled("room", {}), caps.found()["room_drivers"])
        self.assertTrue(modules.is_enabled("tv_focus", {}))

        # Desk flags driven declaratively by module manifests
        self.assertEqual(modules.desk_flags({"modules": {"claude": {"enabled": False}}})["clawd"], False)
        self.assertEqual(
            modules.desk_flags({"modules": {"claude": {"enabled": True, "config": {"clawd_desk": False}}}})["clawd"],
            False,
        )
        self.assertEqual(
            modules.desk_flags({"modules": {"claude": {"enabled": True, "config": {"clawd_desk": True}}}})["clawd"],
            True,
        )

        self.assertTrue(modules.set_enabled("gemini", True, apply_live=False))
        self.assertEqual(modules.set_option("gemini", "star_style", "google4", apply_live=False), "google4")
        self.assertEqual(modules.set_option("gemini", "ripples", "false", apply_live=False), False)

        gcfg = modules.module_config("gemini")
        self.assertEqual(gcfg["star_style"], "google4")
        self.assertFalse(gcfg["ripples"])
        self.assertTrue(gcfg["alerts"])

        # several at once are one write, and one that isn't right leaves them all as they were
        self.assertEqual(modules.set_options("gemini", {"ripples": "true", "alerts": "off"}, apply_live=False),
                         {"ripples": True, "alerts": False})
        with self.assertRaises(SystemExit):
            modules.set_options("gemini", {"ripples": "false", "nonexistent": "1"}, apply_live=False)
        self.assertTrue(modules.module_config("gemini")["ripples"])

        with self.assertRaises(SystemExit):
            modules.set_option("gemini", "star_style", "neon_rainbow", apply_live=False)
        with self.assertRaises(SystemExit):
            modules.set_option("gemini", "nonexistent", "true", apply_live=False)
        with self.assertRaises(SystemExit):
            modules.set_mode("room", "maybe", apply_live=False)

    def test_generic_lifecycle_hooks_install_and_doctor(self):
        custom = modules.USER_DIR / "acme"
        custom.mkdir(parents=True)
        (custom / "setup.py").write_text(
            "import json, sys\n"
            "cmd = sys.argv[1]\n"
            "if cmd == 'install':\n"
            "    print(json.dumps({'done': ['acme installed'], 'blocked': [], 'notes': ['restart acme'], 'rewritten': ['/tmp/acme.json']}))\n"
            "elif cmd == 'doctor':\n"
            "    print(json.dumps([{'ok': True, 'what': 'acme healthy', 'fix': ''}]))\n"
            "else:\n"
            "    print(json.dumps({'done': [cmd]}))\n"
        )
        (custom / "module.json").write_text(json.dumps({
            "id": "acme",
            "name": "Acme",
            "default_enabled": True,
            "setup": "setup.py",
            "lifecycle": ["enable", "disable", "install", "doctor"],
        }))

        class FakePlan:
            dry = True
            done = []
            blocked = []

        plan = FakePlan()
        notes, rewritten = modules.run_install_hooks(plan, cfg={"modules": {"acme": {"enabled": True},
                                                                            "claude": {"enabled": False},
                                                                            "gemini": {"enabled": False}}})
        self.assertIn("acme installed", plan.done)
        self.assertIn("restart acme", notes)
        self.assertIn(Path("/tmp/acme.json"), rewritten)

        checks = modules.doctor_checks(cfg={"modules": {"acme": {"enabled": True},
                                                        "claude": {"enabled": False},
                                                        "gemini": {"enabled": False}}})
        self.assertIn((True, "acme healthy", ""), checks)

    def test_a_bad_drop_in_is_left_out_and_named(self):
        """Nothing that reads the modules breaks on one whose manifest can't be used; problems() (the doctor) names it."""
        bad = {"abc-order": '{"order": "abc"}', "needs-list": '{"unit_needs": ["x"]}', "needs-word": '{"unit_needs": {"a": "x"}}',
               "units-number": '{"systemd": 5}', "units-word": '{"systemd": "a.service"}', "config-true": '{"config": true}',
               "ui-word": '{"ui": "x"}', "overlay-number": '{"desk": true, "ui": {"desk_clock_qml": 5}}',
               "bad-id": '{"id": "a b/c"}', "not-json": "{", "a-list": "[1]", "not-text": b"\xff\xfe"}
        for name, text in bad.items():
            (modules.USER_DIR / name).mkdir(parents=True)
            (modules.USER_DIR / name / "module.json").write_bytes(text if isinstance(text, bytes) else text.encode())
        (modules.USER_DIR / "good").mkdir()
        (modules.USER_DIR / "good/module.json").write_text('{"order": "7", "subtitle": "still here"}')
        cfg = {"features": {}}
        self.assertEqual([m["id"] for m in modules.discover(tiers="user")], ["good"])
        for read in (modules.state_list, modules.desk_flags, modules.desk_overlays, modules.module_units, caps.report):
            read(cfg)
        modules.top_overlays(), modules.control_tiles(), modules.all_module_units(), modules.inactive_units()
        named = [what for what, fix in modules.problems(cfg)]
        self.assertEqual(sorted(n.split(" is left out: ")[0] for n in named), sorted(f"module {b}" for b in bad))
        self.assertIn('module abc-order is left out: "order" should be a number', named)
        self.assertIn('module units-word is left out: "systemd" should be a list', named)
        self.assertTrue(all((False, what, fix) in modules.doctor_checks({"features": {m: "off" for m in ("claude", "gemini", "update_check")}})
                            for what, fix in modules.problems(cfg)))

    def test_settings_that_are_not_objects_are_ignored_and_named(self):
        """`"modules": {"claude": true}`: read as if it weren't there, named by the doctor, replaced when you set it."""
        for cfg in ({"modules": {"claude": True}}, {"modules": {"claude": "on", "gemini": 3}}, {"modules": True},
                    {"modules": {"claude": {"config": [1]}}}, {"modules": ["claude"], "features": True}):
            self.assertEqual(modules.mode("claude", cfg), "auto")
            self.assertTrue(modules.module_config("claude", cfg)["clawd_seat"])
            modules.state_list(cfg), modules.desk_flags(cfg), modules.desk_overlays(cfg), modules.module_units(cfg)
            self.assertTrue(modules.problems(cfg), cfg)
            util.save_json(util.SETTINGS, cfg)
            modules.set_mode("claude", "off", apply_live=False)
            modules.set_option("claude", "alerts", "false", apply_live=False)
            self.assertEqual(json.loads(util.SETTINGS.read_text())["modules"]["claude"],
                             {"mode": "off", "enabled": False, "config": {"alerts": False}})
        self.assertEqual(modules.problems({"modules": {"claude": {"mode": "off", "config": {}}, "voice": {}}}), [])
        self.assertEqual([w for w, _ in modules.problems({"modules": {"claude": True}})],
                         ['"modules.claude" in the settings is ignored: it should be an object'])

    def test_what_you_see_is_on_the_theme_page_and_the_rest_in_atom_settings(self):
        """`look` options are drawn by the Theme page, which knows switches and choices; the others by their page in
        Atom Settings, whose sections come from the manifest."""
        for m in modules.discover():
            for o in m["schema"]:
                self.assertIn(o["type"], ("bool", "choice", "int", "number", "string"), f"{m['id']}.{o['key']}")
                if o["look"]:
                    self.assertIn(o["type"], ("bool", "choice"), f"{m['id']}.{o['key']}")
        opts = {o["key"]: o for o in modules.get("claude")["schema"]}
        self.assertTrue(opts["clawd_seat"]["look"])
        self.assertFalse(opts["alerts"]["look"])

    def test_auto_is_what_it_comes_to_here(self):
        """A module that asks to be turned on by hand is off on Auto, with everything it needs there."""
        state = {m["id"]: m for m in modules.state_list({})}
        self.assertTrue(state["depth"]["detected"])
        self.assertFalse(state["depth"]["auto"])
        self.assertFalse(state["depth"]["enabled"])
        self.assertTrue(state["tv_focus"]["auto"])
        self.assertFalse({m["id"]: m for m in modules.state_list({"modules": {"tv_focus": {"mode": "off"}}})}["tv_focus"]["enabled"])

    def test_every_built_in_manifest_can_be_used(self):
        self.assertEqual([what for what, _ in modules.problems({})], [])

    # where Core may say a module's name, and why
    MAY_NAME = {
        "atom/migrate.py": "the names things had in older versions",
        "atom/data/credits.json": "whose work the product is made with, its modules' parts included",
        "atom/manager.py": "who wrote the commits, by the names in them",
        "plasmoids/com.viviatech.launcher/contents/ui/manager/ManagerPage.qml": "the pages of who wrote the commits",
        "atom/install.py": "the files of the user's that may call Atom's scripts",
        "qml/Atom/panels/parts/audio.js": "what a browser calls a call's audio stream",
    }

    def test_core_never_names_an_optional_module(self):
        """Atom Core (everything that ships but modules/) doesn't name a module of modules/, in code or in words: what
        it needs to know of one is in the module's manifest (modules/README.md)."""
        core = ("atom", "bin", "qml", "plasmoids", "kwin", "lnf", "wallpapers", "pkg", "templates", "shell", "systemd", "plasma-style",
                "rice.py", "install.sh", "settings.default.json")
        names = set()
        for m in modules.discover(("optional",)):
            d = Path(m["dir"])
            names |= {m["id"], m["id"].replace("_", "-"), d.name, m["plasmoid"], m["portal_kind"], m["desk_flag"], m["desk_opt"],
                      *m["systemd"], *m["systemd_inactive"], *(Path(q).name for q in m["qml_paths"]),
                      *(o["key"] for o in m["schema"] if "_" in o["key"])}         # (a one-word key is anybody's)
        names -= {""}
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
        for f in ("qml/Atom/RoomLight.qml", "qml/Atom/panels/Room.qml", "qml/Atom/panels/Control.qml",
                  "plasmoids/com.viviatech.status/contents/ui/main.qml"):
            text = (ROOT / f).read_text()
            self.assertEqual([d for d in devices if d in text], [], f)

    def test_what_a_module_brings_itself(self):
        """Its own capability probe, its own colour in every palette, the packages it needs: all from its manifest."""
        from atom import updater, walls
        with tempfile.TemporaryDirectory() as d:
            d = Path(d)
            mod = d / "modules/orbit"
            mod.mkdir(parents=True)
            manifest = {"id": "orbit", "capabilities": ["orbit_cli"], "colours": {"orbit": "#10a37f", "primary": "#ff0000"},
                        "probes": {"orbit_cli": {"commands": ["no-such-orbit"], "paths": ["~/.orbit"]}}}
            (mod / "module.json").write_text(json.dumps(manifest))
            with mock.patch.object(modules, "USER_DIR", d / "modules"), mock.patch.object(caps, "HOME", d):
                found = caps.found.__wrapped__
                self.assertIs(found()["orbit_cli"], False)
                (d / ".orbit").mkdir()
                self.assertIs(found()["orbit_cli"], True)
                with mock.patch.object(walls, "thumb", lambda img: "thumb"):
                    p = walls.with_meta({"primary": "#7aa2f7"}, "wall.jpg")
                self.assertEqual((p["orbit"], p["primary"]), ("#10a37f", "#7aa2f7"))      # (the palette's own names win)
                for bad in ({"probes": {"x": ["orbit"]}}, {"probes": {"x": {"paths": "~/.orbit"}}}, {"colours": {"x": "red"}},
                            {"colours": ["#10a37f"]}):
                    (mod / "module.json").write_text(json.dumps(manifest | bad))
                    self.assertIsNone(modules.get("orbit"), bad)
                    self.assertIn("orbit is left out", " ".join(w for w, _ in modules.problems({})))
        feats = updater.requirements()["families"]["arch"]["features"]
        self.assertEqual(feats["claude"], [{"pkg": "jq"}])
        wanted = lambda cfg: [p["pkg"] for p in updater.wanted_packages(updater.requirements(), cfg)]
        self.assertIn("jq", wanted({"modules": {"claude": {"mode": "on"}}}))
        self.assertNotIn("jq", wanted({"modules": {"claude": {"mode": "off"}}, "features": True}))

    def test_a_module_colour_has_the_same_fallback_in_its_qml(self):
        text = (ROOT / "modules/claude/qml/AtomClaude/ClaudePalette.qml").read_text()
        self.assertIn(f'values.claude ?? "{modules.get("claude")["colours"]["claude"]}"', text)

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

    def test_desk_overlays_discovery(self):
        ovs = modules.desk_overlays(cfg={"modules": {"claude": {"enabled": True}, "update_check": {"enabled": True}}})
        ids = [o["id"] for o in ovs]
        self.assertIn("claude", ids)
        self.assertIn("update_check", ids)
        for o in ovs:
            self.assertTrue(Path(o["qml"]).is_file(), o)
        # Disabling claude leaves update_check standalone overlay active
        ovs_uc = modules.desk_overlays(cfg={"modules": {"claude": {"enabled": False}, "update_check": {"enabled": True}}})
        self.assertEqual([o["id"] for o in ovs_uc], ["update_check"])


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
            gem_alerts.SETTINGS.write_text(json.dumps({"modules": {"gemini": {"enabled": True, "config": {"alerts": False}}}}))
            self.assertFalse(gem_alerts._alerts_enabled())
            gem_alerts.SETTINGS.write_text(json.dumps({"modules": {"gemini": {"enabled": False, "config": {"alerts": True}}}}))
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
