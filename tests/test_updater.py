"""The updater against a pretend GitHub: a local repo of this code with release tags, a managed copy cloned from
it, every run in dry mode (git work only) under a throwaway HOME (the real state is never touched)."""
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from atom.version import CHANNELS, OPEN, Version, allowed, default_channel, newest

ROOT = Path(__file__).resolve().parent.parent


class Versions(unittest.TestCase):
    def test_order_and_channels(self):
        vs = [Version.parse(s) for s in ("1.2.0", "1.3.0-alpha.5", "1.3.0-beta.1", "1.2.1", "1.3.0-alpha.12")]
        self.assertEqual([str(v) for v in sorted(vs)], ["1.2.0", "1.2.1", "1.3.0-alpha.5", "1.3.0-alpha.12", "1.3.0-beta.1"])
        self.assertEqual(str(newest(vs, "stable")), "1.2.1")
        self.assertEqual(str(newest(vs, "beta")), "1.3.0-beta.1")
        self.assertEqual(str(newest(vs + [Version.parse("1.3.0")], "alpha")), "1.3.0")
        self.assertFalse(allowed(Version.parse("1.3.0-alpha.1"), "beta"))
        self.assertIsNone(Version.parse("1.3"))
        self.assertIsNone(Version.parse("1.3.0-rc.1"))
        self.assertEqual(Version.parse("v2.0.0-beta.3").tag, "v2.0.0-beta.3")

    def test_open_channels(self):
        """Only open channels take releases (alpha, while Atom is alpha-only); the default is the steadiest open one."""
        self.assertTrue(OPEN and set(OPEN) <= set(CHANNELS))
        self.assertIn(default_channel(), OPEN)
        self.assertEqual(default_channel(), min(OPEN, key=CHANNELS.index))
        closed = [c for c in CHANNELS if c not in OPEN]
        if closed:
            from atom import release
            v = {"stable": "9.0.0", "beta": "9.0.0-beta.1", "alpha": "9.0.0-alpha.1"}[closed[0]]
            with self.assertRaises(SystemExit) as e:
                release.main([v])        # (refused before it looks at the tree: nothing is written)
            self.assertIn("closed", str(e.exception))


def git(cwd, *a):
    return subprocess.run(["git", "-C", str(cwd), "-c", "user.name=t", "-c", "user.email=t@t", *a],
                          check=True, capture_output=True, text=True).stdout.strip()


@unittest.skipUnless(shutil.which("git"), "needs git")
class Updater(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = Path(tempfile.mkdtemp(prefix="atom-upd-"))
        src = cls.tmp / "src"
        files = subprocess.run(["git", "ls-files", "-co", "--exclude-standard"], cwd=ROOT, capture_output=True, text=True).stdout.split()
        for f in files:
            if (ROOT / f).is_file() and not f.startswith("pkg/kwin-effect-rounded-corners-rice/kde"):
                (src / f).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(ROOT / f, src / f)
        git(src, "init", "-q", "-b", "main")

        def release(v, msg=""):
            init = src / "atom/__init__.py"
            init.write_text(__import__("re").sub(r'__version__ = "[^"]+"', f'__version__ = "{v}"', init.read_text()))
            git(src, "add", "-A")
            git(src, "commit", "-q", "-m", f"Release {v}")
            git(src, "tag", "-a", f"v{v}", "-m", f"Atom Desktop {v}\n\n{msg}")
        release("1.1.0")
        release("1.1.1", "Critical: yes\nSummary: Fixes a hole.")
        release("1.2.0-beta.1", "Summary: New things.")
        release("1.2.0-alpha.9")      # (older than the beta by semver: alpha < beta)
        subprocess.run(["git", "clone", "-q", "--bare", str(src), str(cls.tmp / "origin.git")], check=True)
        cls.client = cls.tmp / "client"
        subprocess.run(["git", "clone", "-q", str(cls.tmp / "origin.git"), str(cls.client)], check=True)
        git(cls.client, "checkout", "-q", "-B", "atom-release", "v1.1.0")
        cls.home = cls.tmp / "home"
        cls.home.mkdir()
        # a stand-in plasmashell: CI's container has no Plasma, and the updater rightly refuses a system without it
        cls.bin = cls.tmp / "bin"
        cls.bin.mkdir()
        (cls.bin / "plasmashell").write_text("#!/bin/sh\nexit 0\n")
        (cls.bin / "plasmashell").chmod(0o755)

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmp, ignore_errors=True)

    def run_upd(self, *args, fail=""):
        env = dict(os.environ, HOME=str(self.home), ATOM_UPDATE_DRY="1", ATOM_UPDATE_FAIL=fail,
                   PATH=f"{self.bin}:{os.environ.get('PATH', '')}")
        return subprocess.run(["python3", str(self.client / "rice.py"), "update", *args], env=env,
                              capture_output=True, text=True, timeout=120)

    def check(self, *extra):
        r = self.run_upd("check", *extra)
        self.assertEqual(r.returncode, 0, r.stderr)
        return json.loads(r.stdout)

    def progress(self):
        return json.loads((self.home / ".local/state/rice/update-progress.json").read_text())

    def test_1_channels_and_critical(self):
        st = self.check()       # (no channel chosen: the default, which takes every release here)
        self.assertEqual((st["channel"], st["open"]), (default_channel(), list(OPEN)))
        self.run_upd("channel", "stable")
        st = self.check()
        self.assertEqual((st["mode"], st["current"], st["latest"]), ("managed", "1.1.0", "1.1.1"))
        self.assertTrue(st["available"] and st["critical"])
        self.assertEqual(st["summary"], "Fixes a hole.")
        self.assertEqual(st["custom"], [])
        status = json.loads((self.home / ".cache/rice/manager-status.json").read_text())
        self.assertTrue(status["critical"])
        r = self.run_upd("channel", "beta")
        st = json.loads(r.stdout)
        self.assertEqual(st["latest"], "1.2.0-beta.1")
        self.assertTrue(st["critical"])         # (1.1.1 is on the way there)
        self.run_upd("channel", "stable")

    def test_2_update_and_custom(self):
        r = self.run_upd("apply", "v1.1.1")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.progress()["state"], "done")
        self.assertEqual(git(self.client, "describe", "--tags", "--exact-match"), "v1.1.1")
        self.assertEqual(git(self.client, "rev-parse", "--abbrev-ref", "HEAD"), "atom-release")
        st = self.check("--offline")
        self.assertFalse(st["available"])
        self.assertEqual(st["current"], "1.1.1")
        # a change of your own: custom, refused without --force, kept with it
        git(self.client, "checkout", "-q", "-B", "atom-release", "v1.1.0")
        (self.client / "README.md").write_text((self.client / "README.md").read_text() + "\nmine\n")
        st = self.check("--offline")
        self.assertEqual(st["custom"], ["1 changed file"])
        r = self.run_upd("apply", "v1.1.1")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("custom", self.progress()["message"])
        self.assertTrue((self.client / "README.md").read_text().endswith("mine\n"))     # (untouched)
        r = self.run_upd("apply", "v1.1.1", "--force")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(git(self.client, "stash", "list"), "")        # (anchored on backup/*-changes: stash stack stays clean)
        backup = json.loads((self.home / ".local/state/rice/update-backup.json").read_text())
        self.assertTrue(backup["changes"])
        self.assertIn("mine", git(self.client, "show", backup["branch"] + "-changes:README.md"))
        # an unrelated user stash made after the update must survive rollback untouched
        (self.client / "CHANGELOG.md").write_text((self.client / "CHANGELOG.md").read_text() + "\nuser-stash\n")
        git(self.client, "stash", "push", "-m", "user work")
        # rollback: the old build and its change come back without popping the user's stash
        r = self.run_upd("rollback")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertTrue((self.client / "README.md").read_text().endswith("mine\n"))
        self.assertEqual(git(self.client, "rev-parse", "HEAD"), git(self.client, "rev-parse", "v1.1.0^{commit}"))
        self.assertIn("user work", git(self.client, "stash", "list"))
        git(self.client, "stash", "drop")
        git(self.client, "checkout", "-q", "--", "README.md")

    def test_3_failure_rolls_back(self):
        git(self.client, "checkout", "-q", "-f", "-B", "atom-release", "v1.1.0")
        r = self.run_upd("apply", "v1.1.1", fail="verify")
        self.assertNotEqual(r.returncode, 0)
        self.assertEqual(self.progress()["state"], "rolledback")
        self.assertEqual(git(self.client, "rev-parse", "HEAD"), git(self.client, "rev-parse", "v1.1.0^{commit}"))
        r = self.run_upd("apply", "v1.1.1", fail="packages")     # (before the code moves: nothing to undo)
        self.assertEqual(self.progress()["state"], "failed")
        self.assertEqual(git(self.client, "rev-parse", "HEAD"), git(self.client, "rev-parse", "v1.1.0^{commit}"))

    def test_4_developer_copy_is_left_alone(self):
        git(self.client, "checkout", "-q", "-f", "-B", "main", "v1.1.0")
        st = self.check("--offline")
        self.assertEqual(st["mode"], "developer")
        self.assertFalse(st["available"] or st["critical"])
        self.assertTrue(st["newer"])
        r = self.run_upd("apply", "v1.1.1")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("developer", self.progress()["message"])
        git(self.client, "checkout", "-q", "-f", "atom-release")

    def test_5_fresh_persists_channel(self):
        fresh_client = self.tmp / "fresh-client"
        fresh_home = self.tmp / "fresh-home"
        fresh_home.mkdir()
        subprocess.run(["git", "clone", "-q", str(self.tmp / "origin.git"), str(fresh_client)], check=True)
        env = dict(os.environ, HOME=str(fresh_home), ATOM_UPDATE_DRY="1", ATOM_CHANNEL="beta",
                   PATH=f"{self.bin}:{os.environ.get('PATH', '')}")
        r = subprocess.run(["python3", str(fresh_client / "rice.py"), "update", "fresh"], env=env,
                           capture_output=True, text=True, timeout=120)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(git(fresh_client, "describe", "--tags", "--exact-match"), "v1.2.0-beta.1")
        cfg = json.loads((fresh_home / ".config/atom-plasma/settings.json").read_text())
        self.assertEqual(cfg["updates"]["channel"], "beta")

    def test_6_built_packages_and_error_format(self):
        from atom import updater
        pkgdest = self.tmp / "pkgdest"
        pkgdest.mkdir()
        main_pkg = pkgdest / "foo-1.0-1-x86_64.pkg.tar.xz"
        dbg_pkg = pkgdest / "foo-debug-1.0-1-x86_64.pkg.tar.xz"
        sig_pkg = pkgdest / "foo-1.0-1-x86_64.pkg.tar.xz.sig"
        main_pkg.write_text("main")
        dbg_pkg.write_text("dbg")
        sig_pkg.write_text("sig")
        # exercise the real `makepkg --packagelist` subprocess path (listed=None) with a stub makepkg on PATH
        stub = self.bin / "makepkg"
        stub.write_text(f"#!/bin/sh\nprintf '%s\\n%s\\n%s\\n' '{dbg_pkg}' '{main_pkg}' '{sig_pkg}'\n")
        stub.chmod(0o755)
        old_path = os.environ.get("PATH", "")
        try:
            os.environ["PATH"] = f"{self.bin}:{old_path}"
            picked = updater.built_packages("foo", self.tmp)
        finally:
            os.environ["PATH"] = old_path
            stub.unlink(missing_ok=True)
        self.assertEqual(picked, [main_pkg])
        # fallback glob also skips -debug and .sig
        self.assertEqual(updater.built_packages("foo", pkgdest, listed=[]), [main_pkg])
        with self.assertRaises(updater.UpdateError) as ctx:
            updater.sh("sh", "-c", "echo '   ' >&2; echo boom; exit 2")
        self.assertIn("boom", str(ctx.exception))
        self.assertNotIn("['boom']", str(ctx.exception))

    def test_7_withdrawn_releases_leave_managed_copies(self):
        """A tag removed from the repo goes from a managed copy at its next check; a developer copy keeps its own."""
        origin = self.tmp / "origin.git"
        subprocess.run(["git", "-C", str(origin), "tag", "-a", "v1.2.0-alpha.10", "-m", "Atom Desktop 1.2.0-alpha.10",
                        "v1.2.0-alpha.9^{}"], check=True)
        git(self.client, "checkout", "-q", "-f", "-B", "atom-release", "v1.1.0")
        self.check()
        self.assertIn("v1.2.0-alpha.10", git(self.client, "tag", "-l"))
        subprocess.run(["git", "-C", str(origin), "tag", "-d", "v1.2.0-alpha.10"], check=True, capture_output=True)
        git(self.client, "checkout", "-q", "-f", "-B", "main", "v1.1.0")        # a developer copy: keeps it
        self.assertEqual(self.check()["mode"], "developer")
        self.assertIn("v1.2.0-alpha.10", git(self.client, "tag", "-l"))
        git(self.client, "checkout", "-q", "-f", "atom-release")                # managed: drops it
        st = self.check()
        self.assertEqual(st["mode"], "managed")
        tags = git(self.client, "tag", "-l").split()
        self.assertNotIn("v1.2.0-alpha.10", tags)
        self.assertIn("v1.1.1", tags)
        self.assertNotIn("1.2.0-alpha.10", [r["version"] for r in st["releases"]])


if __name__ == "__main__":
    unittest.main()
