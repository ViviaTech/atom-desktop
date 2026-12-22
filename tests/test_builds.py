"""atom/builds.py: what a system update outgrew is built again, once per system; a glass that keeps itself off is said
once. No real build, KWin or notification: each is a stand-in. (The effect's side: tools/nested/test-glass-guard.sh.)"""
import json
import os
import sys
import tempfile
import time
import unittest
from pathlib import Path
from subprocess import CompletedProcess
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from atom import builds, install, util          # noqa: E402


class Builds(unittest.TestCase):
    """A machine on KWin 6.8.5 and Qt 6.12.1, with an effect made for 6.8.4 and a KWin running the old 6.8.4 or not."""

    def setUp(self):
        t = tempfile.TemporaryDirectory()
        self.addCleanup(t.cleanup)
        self.t = Path(t.name)
        self.glass, self.native, self.settings = (self.t / n for n in ("atom_glass.so", "native", "atom-settings"))
        (self.native).mkdir()
        self.made(self.glass, kwin="6.8.4")
        self.made(self.native / "libatomnative.so")
        self.made(self.settings)
        self.built, self.said, self.answers, self.builds_ok = [], [], [], True
        self.running, self.loaded, self.can_load, self.updating = "6.8.5", False, True, "inactive"
        for obj, name, value in ((builds, "STATE", self.t), (builds, "GUARD", self.t / "glass-guard.json"),
                                 (builds, "NOTES", self.t / "builds.json"), (builds, "LOCK", self.t / "builds.lock"),
                                 (builds, "glass_wanted", lambda: True), (builds, "_say", self.say),
                                 (builds, "log", lambda *a: None), (builds, "warn", lambda *a: None),
                                 (install, "GLASS", self.glass), (install, "NATIVE", self.native),
                                 (install, "SETTINGS_BIN", self.settings), (install, "kwin_version", lambda: "6.8.5"),
                                 (install, "qt_version", lambda: "6.12.1"), (util, "run", self.run_)):
            p = mock.patch.object(obj, name, value)
            p.start()
            self.addCleanup(p.stop)

    def made(self, f, kwin="", qt="6.12"):
        f.write_bytes(b"\x7fELF" + (f"org.kde.kwin.EffectPluginFactory{kwin}\x03".encode() if kwin else b"") + f"\0Qt_{qt}\0".encode())

    def say(self, title, body, actions=None):
        self.said.append(title)
        return self.answers.pop(0) if self.answers else ""

    def run_(self, *cmd, **_):
        said = ""
        if cmd[0] == "nice":
            pkg = Path(cmd[3]).parent.name
            self.built.append(pkg)
            if not self.builds_ok:
                return CompletedProcess(cmd, 1, "", "no headers")
            self.made({"atom-glass": self.glass, "atom-native": self.native / "libatomnative.so", "atom-settings": self.settings}[pkg],
                      kwin="6.8.5" if pkg == "atom-glass" else "")
        elif cmd[-1].endswith("supportInformation"):
            said = f"Version\n=======\nKWin version: {self.running}\nQt Version: 6.12.1\n"
        elif "isEffectLoaded" in cmd[-2]:
            said = str(self.loaded).lower()
        elif "loadEffect" in cmd[-2]:
            self.loaded = self.can_load
        elif cmd[0] == "systemctl":
            said = self.updating
        return CompletedProcess(cmd, 0, said + "\n", "")

    def keep_off(self, at=None, build=None):
        at = at or int(time.time())
        builds.GUARD.write_text(json.dumps({"build": int(self.glass.stat().st_mtime) if build is None else build, "starts": [], "off": at}))
        return at

    def test_only_what_the_system_outgrew(self):
        self.assertEqual(builds.outgrown(), {"atom-glass": "KWin 6.8.4"})
        self.made(self.settings, qt="6.11")
        self.assertEqual(set(builds.outgrown()), {"atom-glass", "atom-settings"})
        self.glass.unlink()                 # (never built here: the install's work, not this one's)
        self.assertEqual(set(builds.outgrown()), {"atom-settings"})

    def test_it_is_built_again_and_taken_in(self):
        did = builds.tend()
        self.assertEqual((self.built, self.loaded, self.said), (["atom-glass"], True, []), did)
        self.assertEqual(builds.tend(), [])
        self.assertEqual(self.built, ["atom-glass"])

    def test_the_old_kwin_still_running_is_left_alone(self):
        self.running = "6.8.4"              # (updated a moment ago: the new one comes with the next login)
        builds.tend()
        self.assertEqual((self.built, self.loaded), (["atom-glass"], False))

    def test_a_build_that_fails_is_said_once_per_system(self):
        self.builds_ok = False
        builds.tend()
        builds.tend()
        self.assertEqual((self.built, len(self.said)), (["atom-glass"], 1))
        self.assertIn("didn't build here", "\n".join(builds.status()))
        with mock.patch.object(install, "kwin_version", lambda: "6.8.6"):
            self.builds_ok = True
            builds.tend()
        self.assertEqual(self.built, ["atom-glass"] * 2)

    def test_atoms_own_update_builds_for_itself(self):
        self.updating = "active"
        builds.tend()
        self.assertEqual(self.built, [])

    def test_a_glass_that_keeps_itself_off_is_said_once(self):
        self.made(self.glass, kwin="6.8.5")
        self.keep_off()
        builds.tend()
        builds.tend()
        self.assertEqual((self.said, self.loaded), (["Live glass is off"], False))
        self.assertIn("keeps itself off", "\n".join(builds.status()))
        self.keep_off(at=int(time.time()) + 9)
        self.answers = ["again"]            # ("Try it now")
        builds.tend()
        self.assertTrue(self.loaded)
        self.assertFalse(builds.GUARD.exists())

    def test_another_build_is_no_longer_kept_off(self):
        self.made(self.glass, kwin="6.8.5")
        self.keep_off(build=int(self.glass.stat().st_mtime) - 60)
        self.assertEqual(builds.glass_off(), 0)
        builds.tend()
        self.assertEqual((self.said, self.loaded), ([], True))

    def test_it_waits_for_the_package_manager(self):
        lock = self.t / "db.lck"
        lock.touch()
        naps = []

        def nap(s):
            naps.append(s)
            if len(naps) == 3:
                lock.unlink()
        with mock.patch.object(builds, "BUSY", (str(lock),)), mock.patch.object(builds.time, "sleep", nap), \
                mock.patch.object(builds.shutil, "which", lambda _: None):
            self.assertTrue(builds.settle(quiet=-10**10))
        self.assertEqual(len(naps), 3)


if __name__ == "__main__":
    unittest.main()
