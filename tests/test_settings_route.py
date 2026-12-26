"""bin/settings-route: where each way into KDE's settings lands (Atom Settings, the Customize page, a kcmshell6
window, KDE's own tool), the login script that puts its shims first on the session's PATH, and the look pages
it sends to the Customize page staying the ones Atom Settings hides."""
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from atom import install  # noqa: E402
from tests.qmljs import RUNNER, value  # noqa: E402

ROUTER = ROOT / "bin/settings-route"
# fake ids: nothing on a real system (or CI) has them, so only the fake plugin folder answers
HOSTED, WIDGETS, INFO = "kcm_atomtest_qml", "kcm_atomtest_widgets", "kcm_atomtest_info"


class RouterTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        t = Path(self.tmp.name)
        plugins = t / "plugins"
        for rel in (f"plasma/kcms/systemsettings/{HOSTED}.so", "plasma/kcms/systemsettings/kcm_icons.so",
                    f"plasma/kcms/systemsettings_qwidgets/{WIDGETS}.so",
                    f"plasma/kcms/{INFO}.so"):
            (plugins / rel).parent.mkdir(parents=True, exist_ok=True)
            (plugins / rel).write_bytes(b"")
        self.bins = {}
        for name in ("atom-settings", "systemsettings", "kcmshell6"):
            b = t / "fake" / name
            b.parent.mkdir(exist_ok=True)
            b.write_text(f"#!/bin/sh\nprintf '%s|' '{name}' \"$@\"\n")
            b.chmod(b.stat().st_mode | stat.S_IXUSR)
            self.bins[name] = str(b)
        self.env = dict(os.environ, QT_PLUGIN_PATH=str(plugins), ATOM_SETTINGS_BIN=self.bins["atom-settings"],
                        KDE_SYSTEMSETTINGS_BIN=self.bins["systemsettings"], KDE_KCMSHELL_BIN=self.bins["kcmshell6"],
                        XDG_STATE_HOME=str(t / "state"))

    def tearDown(self):
        self.tmp.cleanup()

    def route(self, *argv, **env):
        r = subprocess.run([str(ROUTER), *argv], capture_output=True, text=True, check=True,
                           env=dict(self.env, ATOM_SETTINGS_ROUTE_DRY="1", **env))
        return json.loads(r.stdout)

    def assertRoute(self, argv, to, *tail):
        r = self.route(*argv)
        self.assertEqual(r["to"], to, r)
        self.assertEqual(r["argv"][1:], list(tail), r)
        return r

    def test_atom_settings_takes_its_pages(self):
        a = self.bins["atom-settings"]
        self.assertEqual(self.assertRoute(["systemsettings"], "atom")["argv"][0], a)
        self.assertRoute(["systemsettings", HOSTED], "atom", HOSTED)
        self.assertRoute(["systemsettings", "atom_pad"], "atom", "atom_pad")
        self.assertRoute(["systemsettings", "kcm_landingpage"], "atom")
        self.assertRoute(["systemsettings", f"{HOSTED}.desktop"], "atom", HOSTED)
        self.assertRoute(["systemsettings", "--search", "night"], "atom", "--search", "night")
        self.assertRoute(["systemsettings", "--no-skin", HOSTED], "atom", "--no-skin", HOSTED)

    def test_args_reach_the_page(self):
        self.assertRoute(["systemsettings", HOSTED, "--args", "Uuid=1 x"], "atom", HOSTED, "--args", "Uuid=1 x")
        self.assertRoute(["systemsettings", "--args=dev=1", HOSTED], "atom", HOSTED, "--args", "dev=1")
        # KWin's window menu: kcmshell6 kcm_kwinrules --args "uuid=... whole-app"; caption/icon are KDE's dressing
        self.assertRoute(["kcmshell6", HOSTED, "--args", "uuid=abc whole-app"], "atom", HOSTED, "--args",
                         "uuid=abc whole-app")
        self.assertRoute(["kcmshell6", "--caption", "X", "--icon", "y", "--highlight", HOSTED], "atom", HOSTED)
        # kcmshell6 takes ids without their kcm_ prefix
        self.assertRoute(["kcmshell6", HOSTED.removeprefix("kcm_")], "atom", HOSTED)

    def test_look_pages_open_the_customize_page(self):
        for kcm, place in (("kcm_wallpaper", "wall"), ("kcm_colors", "colours"), ("kcm_lookandfeel", "look"), ("kcm_desktoptheme", "look")):
            r = self.assertRoute(["systemsettings", kcm], "customize", place)
            self.assertEqual(r["argv"][0], str(ROOT / "bin/wallpapers.sh"))
        self.assertRoute(["kcmshell6", "colors"], "customize", "colours")

    def test_what_atom_has_no_choice_for_opens_kdes_own_page(self):
        self.assertRoute(["systemsettings", "kcm_icons"], "atom", "kcm_icons")
        for splash in ("kcm_splashscreen", "kcm_plymouth"):
            self.assertRoute(["systemsettings", splash], "kde", splash)

    def test_pages_atom_cant_host_get_one_kcmshell6_window(self):
        k = self.bins["kcmshell6"]
        r = self.assertRoute(["systemsettings", WIDGETS, "--args", "VPN=f"], "kde", WIDGETS, "--args", "VPN=f")
        self.assertEqual(r["argv"][0], k)
        self.assertEqual(self.assertRoute(["systemsettings", INFO], "kde", INFO)["argv"][0], k)
        self.assertEqual(self.assertRoute(["kcmshell6", WIDGETS], "kde", WIDGETS)["argv"][0], k)

    def test_kde_keeps_what_isnt_atoms(self):
        s, k = self.bins["systemsettings"], self.bins["kcmshell6"]
        self.assertEqual(self.assertRoute(["systemsettings", "--kde", HOSTED], "kde", HOSTED)["argv"][0], s)
        self.assertEqual(self.assertRoute(["systemsettings", "--list"], "kde", "--list")["argv"][0], s)
        self.assertEqual(self.assertRoute(["systemsettings", "kcm_nobody_has"], "kde", "kcm_nobody_has")["argv"][0], s)
        self.assertRoute(["systemsettings", HOSTED, "extra"], "kde", HOSTED, "extra")
        self.assertRoute(["systemsettings", "--group"], "kde", "--group")
        self.assertRoute(["systemsettings", "--weird", HOSTED], "kde", "--weird", HOSTED)
        self.assertEqual(self.assertRoute(["kcmshell6", HOSTED, WIDGETS], "kde", HOSTED, WIDGETS)["argv"][0], k)
        self.assertEqual(self.assertRoute(["kcmshell6"], "kde")["argv"][0], k)
        missing = dict(ATOM_SETTINGS_BIN=str(Path(self.tmp.name) / "missing"))
        self.assertEqual(self.route("systemsettings", HOSTED, **missing)["to"], "kde")

    def test_real_tool_skips_atoms_own_stand_ins(self):
        """KDE's tool = the next one on PATH outside the repo (a shim folder of links to this file comes first)."""
        t = Path(self.tmp.name)
        shims = t / "shims"
        shims.mkdir()
        (shims / "systemsettings").symlink_to(ROUTER)
        kde = t / "kdebin"
        kde.mkdir()
        (kde / "systemsettings").symlink_to(self.bins["systemsettings"])
        env = {k: v for k, v in self.env.items() if k != "KDE_SYSTEMSETTINGS_BIN"}
        env.update(PATH=f"{shims}:{ROOT / 'bin'}:{kde}:{os.environ['PATH']}", ATOM_SETTINGS_ROUTE_DRY="1")
        r = subprocess.run([str(shims / "systemsettings"), "--kde"], capture_output=True, text=True, check=True,
                           env=env)
        self.assertEqual(json.loads(r.stdout)["argv"], [str(kde / "systemsettings")])

    def test_runs_the_choice_and_logs_it(self):
        """Not dry: by KDE's name (the shims' link) it execs the chosen program with its arguments."""
        link = Path(self.tmp.name) / "systemsettings"
        link.symlink_to(ROUTER)
        r = subprocess.run([str(link), HOSTED, "--args", "a b"], capture_output=True, text=True, check=True,
                           env=self.env)
        self.assertEqual(r.stdout, f"atom-settings|{HOSTED}|--args|a b|")
        r = subprocess.run([str(ROUTER), "kcmshell6", WIDGETS], capture_output=True, text=True, check=True,
                           env=self.env)
        self.assertEqual(r.stdout, f"kcmshell6|{WIDGETS}|")
        log = (Path(self.tmp.name) / "state/rice/rice.log").read_text()
        self.assertIn(f"systemsettings {HOSTED} --args a b -> atom (hosted)", log)

    def test_bin_systemsettings_is_the_router(self):
        self.assertEqual((ROOT / "bin/systemsettings").resolve(), ROUTER)


class LookPagesInStepTests(unittest.TestCase):
    def test_router_looks_are_atom_settings_hidden_pages(self):
        """The look pages the router sends to the Customize page and the splash screens are the ones Atom Settings leaves off
        its rail."""
        src = (ROOT / "pkg/atom-settings/src/settingshost.cpp").read_text()
        block = src[src.index("bool isHiddenKcm"):]
        block = block[:block.index("};")]
        hidden = set(re.findall(r'QStringLiteral\("(kcm_[a-z_]+)"\)', block))
        router = (ROUTER).read_text()
        looks = router[router.index("LOOKS = {"):]
        looks = set(re.findall(r'"(kcm_[a-z_]+)":', looks[:looks.index("}")]))
        self.assertTrue(looks)
        looks |= set(re.findall(r'"(kcm_[a-z_]+)"', re.search(r"UNLISTED = \{.*\}", router)[0]))
        not_looks = {"kcm_landingpage", "kcm_cellular_network"}         # hidden for other reasons (start page, phones)
        self.assertEqual(looks, {h for h in hidden if h not in not_looks and not h.startswith("kcm_mobile_")})

    @unittest.skipUnless(RUNNER, "needs qmltestrunner (qt6-declarative)")
    def test_every_place_asked_for_is_one_the_page_has(self):
        """The router's, and those the shell's and Atom Settings' own buttons open; Settings' cards are the page's own list."""
        there = set(value("qml/Atom/customize/places.js", "Lib.all().map(p => p.id)"))
        routed = set(re.findall(r'"kcm_\w+": "(\w+)"', ROUTER.read_text()))
        asked = {m for f in (ROOT / top for top in ("qml", "plasmoids", "modules")) for q in f.rglob("*.qml")
                 for m in re.findall(r'(?:openCustomize\("|\bcustomize\(\["|openPlace\("customize/)(\w+)', q.read_text())}
        self.assertLessEqual({"wall", "colours", "look"}, routed)
        self.assertLessEqual({"lock", "addons", "taskbar"}, asked)
        self.assertEqual((routed | asked) - there, set())
        cards = value("qml/AtomSettings/doors.js", 'Lib.customize([{ id: "keyboard_lights", active: true }]).map(d => [d.id, d.glyph, d.name, d.desc].every(Boolean) ? d.id : "")')
        self.assertLessEqual(set(cards), there)
        self.assertIn("lights", cards)
        self.assertNotIn("lights", value("qml/AtomSettings/doors.js", "Lib.customize([]).map(d => d.id)"))


class SessionPathTests(unittest.TestCase):
    def test_login_script_puts_the_shims_first_once(self):
        with tempfile.TemporaryDirectory() as tmp:
            script = Path(tmp) / "atom-shims.sh"
            script.write_text(install.shims_env())
            out = subprocess.run(["sh", "-c", f'. "{script}"; . "{script}"; printf %s "$PATH"'],
                                 capture_output=True, text=True, check=True,
                                 env={"PATH": "/usr/bin:/bin"}).stdout
            self.assertEqual(out, f"{install.SHIMS}:/usr/bin:/bin")
            self.assertIn("X-AtomPlasma", install.shims_env())

    def test_shims_on_path_reads_a_process_environment(self):
        with tempfile.TemporaryDirectory() as tmp:
            kde = Path(tmp) / "kde"
            kde.mkdir()
            (kde / "systemsettings").write_text("")
            cases = ((f"{install.SHIMS}:{kde}", True), (f"{kde}:{install.SHIMS}", False), (f"{tmp}", False))
            for path, want in cases:
                # (its environ is the parent's until it has exec'd: wait for its first line; it never execs again)
                p = subprocess.Popen([shutil.which("sh"), "-c", "echo up; sleep 5; :"], env={"PATH": path},
                                     stdout=subprocess.PIPE, text=True)
                p.stdout.readline()
                try:
                    self.assertEqual(install.shims_on_path(p.pid), want, path)
                finally:
                    p.kill()
                    p.wait()
                    p.stdout.close()

    def test_desktop_entry_goes_through_the_router(self):
        text = install.systemsettings_desktop()
        self.assertIn(f"Exec={install.SHIMS / 'systemsettings'}\n", text)
        self.assertIn(f"Exec={install.SHIMS / 'systemsettings'} kcm_kscreen\n", text)


if __name__ == "__main__":
    unittest.main()
