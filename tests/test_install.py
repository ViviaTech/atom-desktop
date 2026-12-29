"""`rice.py install` for real, on a copy of the repo under a throwaway HOME: a step that fails is named and fails the
install, the others are done all the same. Stand-ins for everything that would reach the session (systemctl, D-Bus,
KDE's settings) or build (cmake) are first on PATH, so nothing here touches the desktop it runs on."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

sys.path.insert(0, str(ROOT / "tests"))

import added  # noqa: E402
from atom import caps, install, modules, undo, util  # noqa: E402

# FAKE_FAIL: words; a command with one of them in its arguments fails
FAIL = 'for f in $FAKE_FAIL; do case "$*" in *"$f"*) echo "error: $f is broken" >&2; exit 1;; esac; done\n'
STUBS = {
    "systemctl": FAIL + 'echo "$*" >> "$HOME/systemctl.log"\n'
                 'case "$*" in *is-enabled*) for u; do :; done; [ -e "$HOME/.config/systemd/user/$u" ] || '
                 '[ "$u" = plasma-krunner.service ] || { echo not-found; exit 4; }; echo disabled; exit 1;; esac\n',
    "cmake": FAIL + '[ "$1" = --build ] || exit 0\nmkdir -p "$2/qml/Atom/Native"\n'
             'for f in qml/Atom/Native/qmldir qml/Atom/Native/libatomnative.so atom_glass.so atom-settings; do echo built > "$2/$f"; done\n',
    "ldd": "exit 0\n", "kwriteconfig6": FAIL, "kreadconfig6": "", "notify-send": "", "kwin_wayland": "",
    "qdbus6": "exit 1\n", "busctl": "exit 1\n", "kscreen-doctor": "exit 1\n", "plasmashell": "",
}


class Install(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = Path(tempfile.mkdtemp(prefix="atom-install-"))
        cls.repo, cls.bin = cls.tmp / "repo", cls.tmp / "bin"
        files = subprocess.run(["git", "ls-files", "-co", "--exclude-standard"], cwd=ROOT, capture_output=True, text=True).stdout.split("\n")
        for f in files:
            if f and (ROOT / f).is_file():
                (cls.repo / f).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(ROOT / f, cls.repo / f)
        cls.bin.mkdir()
        for name, body in STUBS.items():
            (cls.bin / name).write_text("#!/bin/sh\n" + body)
            (cls.bin / name).chmod(0o755)

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmp, ignore_errors=True)

    def setUp(self):
        self.home = Path(tempfile.mkdtemp(dir=self.tmp, prefix="home-"))
        self.settings({"features": {m: "off" for m in ("gamekeeper", "keyboard_lights")}})

    def settings(self, cfg):
        f = self.home / ".config/atom-plasma/settings.json"
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_text(json.dumps({"modules": {m: {"mode": "off"} for m in ("claude", "gemini", "voice", "update_check")}} | cfg))

    def run_install(self, *args, fail=""):
        env = {k: v for k, v in os.environ.items() if not k.startswith(("XDG_", "DBUS_", "WAYLAND_", "ATOM_"))}
        env |= {"HOME": str(self.home), "XDG_RUNTIME_DIR": str(self.home), "PATH": f"{self.bin}:{env['PATH']}", "FAKE_FAIL": fail}
        return subprocess.run([sys.executable, str(self.repo / "rice.py"), "install", *args], env=env,
                              capture_output=True, text=True, timeout=120)

    def test_everything_works(self):
        r = self.run_install()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("then: log out and in once", r.stdout)
        self.assertTrue((self.home / ".local/bin/atom-settings").exists())
        self.assertIn("enable --now atom-plasma-displayd.service", (self.home / "systemctl.log").read_text())

    def test_a_home_behind_a_link(self):
        """/home is a link to /var/home on Fedora's atomic desktops: the copy in the installer's place is still that one."""
        copy = self.home / ".config/plasma-rice"
        shutil.copytree(self.repo / "atom", copy / "atom")
        link = self.home.with_name(f"{self.home.name}-link")
        link.symlink_to(self.home)
        say = "from atom import install, uninstall, util; print(util.ROOT == install.CANONICAL, uninstall.ours(util.ROOT.resolve() / 'x'))"
        r = subprocess.run([sys.executable, "-c", say], cwd=copy, env=dict(os.environ, HOME=str(link)), capture_output=True, text=True)
        self.assertEqual(r.stdout.split(), ["True", "True"], r.stderr)

    def test_a_failed_build_fails_the_install_and_the_rest_is_done(self):
        r = self.run_install(fail="atom-glass")
        self.assertEqual(r.returncode, 1)
        last = r.stderr.strip().splitlines()[-1]            # (what the updater shows)
        self.assertIn("1 step of the install failed", last)
        self.assertIn("pkg/atom-glass/build.sh: error: atom-glass is broken", last)
        self.assertIn("didn't work", r.stdout)
        self.assertNotIn("log out and in once", r.stdout)
        self.assertTrue((self.home / ".local/bin/atom-settings").exists())                   # (built after it)
        self.assertIn("enable --now atom-plasma-displayd.service", (self.home / "systemctl.log").read_text())

    def test_a_unit_that_does_not_start_and_a_file_that_cannot_be_written(self):
        (self.home / ".local/share").mkdir(parents=True)
        (self.home / ".local/share/kio").write_text("a file where a folder goes\n")
        r = self.run_install(fail="atom-plasma-displayd")
        self.assertEqual(r.returncode, 1)
        last = r.stderr.strip().splitlines()[-1]
        self.assertIn("2 steps of the install failed", last)
        self.assertIn("enable --now atom-plasma-displayd.service", last)
        self.assertIn("servicemenus/rice.desktop", last)

    def test_a_dry_run_fails_nothing_and_writes_nothing(self):
        r = self.run_install("--dry-run", fail="atom-glass atom-plasma-displayd")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertFalse((self.home / ".local/bin/atom-settings").exists())

    def test_what_is_yours_is_said_not_failed(self):
        """A file in the way, and a module of yours from before there were add-ons, whose unit and hook don't work."""
        (self.home / ".local/bin").mkdir(parents=True)
        (self.home / ".local/bin/atom").write_text("mine\n")
        mod = self.home / ".config/atom-plasma/modules/acme"
        (mod / "systemd").mkdir(parents=True)
        (mod / "systemd/acme.service").write_text("[Service]\nExecStart=/bin/true\n")
        (mod / "module.json").write_text(json.dumps({"id": "acme", "systemd": ["acme.service"], "setup": "setup.py", "lifecycle": ["install"]}))
        (mod / "setup.py").write_text("raise SystemExit('error: no luck')\n")
        r = self.run_install(fail="acme.service")
        self.assertIn("Acme (off until you switch it on: atom addon on acme) is an add-on now", r.stdout)
        self.assertNotIn("acme.service", r.stdout)                      # (nothing of it is placed or run before that)
        self.assertFalse((self.home / ".config/systemd/user/acme.service").is_symlink())
        self.settings({"modules": {"acme": {"mode": "on"}}})
        r = self.run_install(fail="acme.service")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn(f"skipped: {self.home}/.local/bin/atom is in the way", r.stdout)
        self.assertRegex(r.stdout, r"skipped: run systemctl --user enable --now acme\.service: error: .*\(a module you added\)")
        self.assertIn("skipped: the install hook of acme: error: no luck", r.stdout)

    def test_a_built_in_modules_hook_that_fails_fails_the_install(self):
        self.settings({"modules": {"claude": {"mode": "on"}, "gemini": {"mode": "off"}, "update_check": {"mode": "off"}}})
        setup = self.repo / "modules/claude/setup.py"
        text = setup.read_text()
        try:
            setup.write_text("raise SystemExit('error: no luck')\n")
            r = self.run_install()
        finally:
            setup.write_text(text)
        self.assertEqual(r.returncode, 1)
        self.assertIn("the install hook of claude: error: no luck", r.stderr.strip().splitlines()[-1])


class RebuildChecks(unittest.TestCase):
    """native_stale / glass_stale / settings_stale: every source that goes into a build counts, another Qt or KWin too,
    and nothing else does."""
    BUILT = {"atom-native": "libatomnative.so", "atom-glass": "atom_glass.so", "atom-settings": "atom-settings"}

    def test_the_sources_are_the_ones_the_build_reads(self):
        names = lambda pkg: {str(f.relative_to(ROOT)) for f in install.build_inputs(pkg)}
        shared = {"pkg/atom-glass/atom-glass-v1.xml", "pkg/atom-glass/glass_shader.py", "qml/Atom/liquid_glass.frag"}
        self.assertLessEqual(shared | {"pkg/atom-native/CMakeLists.txt", "pkg/atom-native/src/tray.cpp"}, names("atom-native"))
        self.assertLessEqual(shared | {"pkg/atom-glass/material_shader.py", "atom/material_kit.py", "pkg/atom-glass/src/card.h",
                                       "qml/Atom/materials/frame.frag"}, names("atom-glass"))
        for f in ROOT.glob("qml/Atom/materials/*/material.*"):
            (self.assertNotIn if f.suffix == ".qsb" else self.assertIn)(str(f.relative_to(ROOT)), names("atom-glass"))
        for pkg in self.BUILT:
            self.assertFalse([n for n in names(pkg) if "/build/" in n], pkg)

    def test_ninja_reads_nothing_else(self):
        """(after a build here, as in CI: what ninja knows of is all in build_inputs)"""
        checked = 0
        for pkg in self.BUILT:
            build = ROOT / "pkg" / pkg / "build"
            if not (build / "build.ninja").exists() or not shutil.which("ninja"):
                continue
            seen = "".join(subprocess.run(["ninja", "-C", str(build), "-t", tool], capture_output=True, text=True).stdout
                           for tool in ("inputs", "deps"))
            files = {Path(os.path.normpath(build / w)) for w in seen.split()}
            mine = {f for f in files if f.is_relative_to(ROOT) and not f.is_relative_to(build) and f.is_file()}
            self.assertTrue(mine, pkg)
            self.assertEqual(mine - set(install.build_inputs(pkg)), set(), pkg)
            checked += 1
        if not checked:
            self.skipTest("nothing is built here")

    def stale(self, qt="6.12.1", kwin="6.8.4", newer=None):
        """[atom-native, atom-glass, atom-settings] stale? for builds made on Qt 6.12.1 and KWin 6.8.4 after every source;
        `newer`: a file of the repo changed since."""
        with tempfile.TemporaryDirectory() as t:
            t = Path(t)
            sources = {f for pkg in self.BUILT for f in install.build_inputs(pkg)}
            for f in sources:
                (t / f.relative_to(ROOT)).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy(f, t / f.relative_to(ROOT))
                os.utime(t / f.relative_to(ROOT), (1000, 1000))
            if newer:
                (t / newer).parent.mkdir(parents=True, exist_ok=True)
                (t / newer).touch()
                os.utime(t / newer, (3000, 3000))
            (t / "qmldir").touch()
            for so in self.BUILT.values():
                (t / so).write_bytes(b"\0Qt_6\0Qt_6.12\0org.kde.kwin.EffectPluginFactory6.8.4\0")
                os.utime(t / so, (2000, 2000))
            with mock.patch.multiple(install, ROOT=t, NATIVE=t, GLASS=t / "atom_glass.so", SETTINGS_BIN=t / "atom-settings",
                                     qt_version=lambda: qt, kwin_version=lambda: kwin):
                return [install.native_stale(), install.glass_stale(), install.settings_stale()]

    def test_what_makes_a_rebuild(self):
        self.assertEqual(self.stale(), [False, False, False])
        for f, want in (("qml/Atom/liquid_glass.frag", [True, True, False]), ("pkg/atom-glass/atom-glass-v1.xml", [True, True, False]),
                        ("qml/Atom/materials/frame.frag", [False, True, False]),
                        ("qml/Atom/materials/satin/material.glsl", [False, True, False]),
                        ("qml/Atom/materials/new/addon.json", [False, True, False]),
                        ("pkg/atom-glass/material_shader.py", [False, True, False]),
                        ("pkg/atom-native/src/tray.cpp", [True, False, False]),
                        ("pkg/atom-settings/src/main.cpp", [False, False, True]),
                        ("qml/Atom/Shell.qml", [False, False, False]), ("qml/Atom/materials/README.md", [False, False, False]),
                        ("pkg/atom-glass/build/atom-glass-shader.h", [False, False, False])):
            self.assertEqual(self.stale(newer=f), want, f)

    def test_another_qt_or_kwin_makes_a_rebuild(self):
        self.assertEqual(self.stale(qt="6.12.4"), [False, False, False])     # (a patch release keeps built things working)
        self.assertEqual(self.stale(qt="6.13.0"), [True, True, False])
        self.assertEqual(self.stale(kwin="6.8.5"), [False, True, False])     # (KWin wants its exact version)
        self.assertEqual(self.stale(qt=None, kwin=None), [False, False, False])


class SwitchingAModule(unittest.TestCase):
    """modules.set_mode: "on" is only said when its units started, its hook ran and its widget is on the bars."""

    def setUp(self):
        self.tmp, self.broken = added.home(self), ()
        for target, name, value in ((util, "run", self.fake_run), (undo, "keep", lambda **k: None)):       # (the desk: tests/test_undo.py)
            self.enterContext(mock.patch.object(target, name, value))
        self.addCleanup(util._locks.clear)
        self.addCleanup(lambda: [f.close() for f in util._locks.values()])

    def fake_run(self, *cmd, **kw):
        self.ran.append(" ".join(map(str, cmd)))
        bad = any(b in self.ran[-1] for b in self.broken)
        return subprocess.CompletedProcess(cmd, int(bad), "", "Job failed. See the journal." if bad else "")

    def module(self):
        added.add(added.make(self.tmp / "it", "you.acme", [{"kind": "service", "units": ["acme.service"]}], {"systemd/acme.service": "[Service]\nExecStart=/bin/true\n", "setup.py": ""},
                             setup="setup.py"))
        modules.set_mode("you.acme", "off", apply_live=False)

    def test_a_unit_that_does_not_start_is_named(self):
        self.module()
        self.broken = ("enable --now acme.service",)
        with self.assertRaises(modules.Incomplete) as e:
            modules.set_mode("you.acme", "on")
        self.assertTrue(e.exception.on)
        self.assertEqual(e.exception.failed, ["acme.service didn't start: Job failed. See the journal."])
        self.assertEqual(modules.mode("you.acme"), "on")         # (what you asked for stays: the next install tries again)

    def test_the_command_says_it_and_exits_non_zero(self):
        import contextlib
        import io
        self.module()
        self.broken = ("setup.py enable",)
        out = io.StringIO()
        with contextlib.redirect_stdout(out), self.assertRaises(SystemExit) as e:
            modules.main(["enable", "you.acme"])
        self.assertEqual(json.loads(out.getvalue()),
                         {"id": "you.acme", "on": True, "mode": "on",
                          "failed": ["its enable hook failed: Job failed. See the journal."]})
        self.assertEqual(str(e.exception), "Acme is on, but its enable hook failed: Job failed. See the journal.")
        self.broken = ()
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            modules.main(["disable", "you.acme"])
        self.assertEqual(json.loads(out.getvalue()), {"id": "you.acme", "on": False, "mode": "off"})

    def test_a_native_modules_unit_is_linked_again(self):
        """`systemctl disable` drops the link to a unit file outside systemd's folders: switching on puts it back."""
        with mock.patch.object(caps, "found", return_value={"uinput": True, "steam": True, "steam_user": False}):
            modules.set_mode("gamekeeper", "on")
        self.assertTrue((self.tmp / ".config/systemd/user/atom-plasma-pad.service").exists())
        self.assertIn("systemctl --user enable --now atom-plasma-pad.service", self.ran)
        self.assertFalse(any("enable --now atom-plasma-gamekeeper-steam.path" in r for r in self.ran))   # (nobody logged in to Steam)


class SteamsPathUnit(unittest.TestCase):
    def test_it_is_wanted_exactly_when_it_is_written(self):
        with tempfile.TemporaryDirectory() as t:
            home = Path(t)
            (home / ".local/share/Steam/steamapps").mkdir(parents=True)
            with mock.patch.object(caps, "HOME", home), mock.patch.object(install, "HOME", home), \
                    mock.patch.object(caps, "_bus_has", return_value=False):
                probe = caps.found.__wrapped__
                self.assertFalse(probe()["steam_user"])
                self.assertIsNone(install.gamekeeper_path_unit())
                cfg = home / ".local/share/Steam/userdata/1/config"
                cfg.mkdir(parents=True)
                (cfg / "localconfig.vdf").write_text("")
                self.assertTrue(probe()["steam_user"])
                self.assertIn("localconfig.vdf", install.gamekeeper_path_unit())


class OldPaths(unittest.TestCase):
    def test_catches_stale_plasma_workspace_env_scripts(self):
        with tempfile.TemporaryDirectory() as t:
            home = Path(t)
            env_dir = home / ".config/plasma-workspace/env"
            env_dir.mkdir(parents=True)
            stale = env_dir / "old-rice.sh"
            stale.write_text("#!/bin/sh\n~/.config/plasma-rice/rgb.py apply &\n")
            clean = env_dir / "atom-shims.sh"
            clean.write_text('export PATH="$HOME/.local/lib/atom/shims:$PATH"\n')
            with mock.patch.object(install, "HOME", home):
                found = install.old_paths()
            self.assertEqual([(f, n) for f, n, _ in found], [(stale, 2)])


if __name__ == "__main__":
    unittest.main()
