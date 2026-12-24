"""The updater against a pretend GitHub: a local repo of this code with release tags signed by a throwaway key, a
managed copy cloned from it, every run in dry mode (git work only) under a throwaway HOME (the real state is never
touched)."""
import contextlib
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from atom import updater, util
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


def git(cwd, *a, stdin=None):
    return subprocess.run(["git", "-C", str(cwd), "-c", "user.name=t", "-c", "user.email=t@t", *a], input=stdin,
                          check=True, capture_output=True, text=True).stdout.strip()


@unittest.skipUnless(shutil.which("git") and shutil.which("ssh-keygen"), "needs git and ssh-keygen")
class Releases(unittest.TestCase):
    """The pretend GitHub (origin.git), a copy on 1.1.0 (client) and what a test does with them."""

    @classmethod
    def setUpClass(cls):
        cls.tmp = Path(tempfile.mkdtemp(prefix="atom-upd-"))
        for k in ("key", "other"):
            subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", k, "-f", str(cls.tmp / k)], check=True)
        src = cls.tmp / "src"
        cls.copy_tree(src)
        git(src, "init", "-q", "-b", "main")
        cls.trust(src, "key")
        cls.release(src, "1.1.0")
        cls.release(src, "1.1.1", "Critical: yes\nSummary: Fixes a hole.")
        cls.release(src, "1.2.0-beta.1", "Summary: New things.")
        cls.release(src, "1.2.0-alpha.9")      # (older than the beta by semver: alpha < beta)
        subprocess.run(["git", "clone", "-q", "--bare", str(src), str(cls.tmp / "origin.git")], check=True)
        cls.client = cls.tmp / "client"
        subprocess.run(["git", "clone", "-q", str(cls.tmp / "origin.git"), str(cls.client)], check=True)
        git(cls.client, "checkout", "-q", "-B", "atom-release", "v1.1.0")
        cls.home = cls.tmp / "home"
        cls.home.mkdir()
        # a stand-in Plasma, on a version this build supports: CI's container has none, and the updater rightly refuses
        # a system without it
        plasma = json.loads((ROOT / "atom/data/requirements.json").read_text())["plasma"]["max"]
        cls.bin = cls.tmp / "bin"
        cls.bin.mkdir()
        for tool, says in (("plasmashell", ""), ("kinfo", f"KDE Plasma Version: {plasma}.0\nGraphics Platform: Wayland")):
            (cls.bin / tool).write_text(f"#!/bin/sh\necho '{says}'\n")
            (cls.bin / tool).chmod(0o755)

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmp, ignore_errors=True)

    @staticmethod
    def copy_tree(to):
        """This checkout's files, saved or not."""
        files = subprocess.run(["git", "ls-files", "-co", "--exclude-standard"], cwd=ROOT, capture_output=True, text=True).stdout.split()
        for f in files:
            if (ROOT / f).is_file() and not f.startswith("pkg/kwin-effect-rounded-corners-rice/kde"):
                (to / f).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(ROOT / f, to / f)

    @classmethod
    def trust(cls, repo, *keys):
        """The keys a build takes releases from, from its next commit on."""
        lines = [f'releases@atom-desktop namespaces="git" {(cls.tmp / f"{k}.pub").read_text()}' for k in keys]
        (repo / "atom/data/allowed_signers").write_text("".join(lines))

    @classmethod
    def tag(cls, repo, v, msg="", at="HEAD", key="key", force=False):
        sign = ["-c", "gpg.format=ssh", "-c", f"user.signingKey={cls.tmp / key}"] if key else []
        git(repo, *sign, "tag", "-s" if key else "-a", *(["-f"] if force else []), f"v{v}", "-m", f"Atom Desktop {v}\n\n{msg}", at)

    @classmethod
    def release(cls, repo, v, msg="", key="key"):
        init = repo / "atom/__init__.py"
        init.write_text(re.sub(r'__version__ = "[^"]+"', f'__version__ = "{v}"', init.read_text()))
        git(repo, "add", "-A")
        git(repo, "commit", "-q", "-m", f"Release {v}")
        cls.tag(repo, v, msg, key=key)

    def run_upd(self, *args, fail="", **env):
        env = dict(os.environ, HOME=str(self.home), ATOM_UPDATE_DRY="1", ATOM_UPDATE_FAIL=fail,
                   PATH=f"{self.bin}:{os.environ.get('PATH', '')}") | env
        return subprocess.run([sys.executable, str(self.client / "rice.py"), "update", *args], env=env,
                              capture_output=True, text=True, timeout=120)

    def check(self, *extra, **env):
        r = self.run_upd("check", *extra, **env)
        self.assertEqual(r.returncode, 0, r.stderr)
        return json.loads(r.stdout)

    def state(self, name):
        return (self.home / ".local/state/rice" / name).read_text()

    def progress(self):
        return json.loads(self.state("update-progress.json"))


class Updater(Releases):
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

    def test_5_built_packages_and_error_format(self):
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
        with mock.patch.object(updater, "LOG", self.tmp / "update.log"), self.assertRaises(updater.UpdateError) as ctx:
            updater.sh("sh", "-c", "echo '   ' >&2; echo boom; exit 2")
        self.assertIn("boom", str(ctx.exception))
        self.assertNotIn("['boom']", str(ctx.exception))

    def test_6_withdrawn_releases_leave_managed_copies(self):
        """A tag removed from the repo goes from a managed copy at its next check; a developer copy keeps its own."""
        origin = self.tmp / "origin.git"
        self.tag(origin, "1.2.0-alpha.10", at="v1.2.0-alpha.9^{}")
        git(self.client, "checkout", "-q", "-f", "-B", "atom-release", "v1.1.0")
        self.check()
        self.assertIn("v1.2.0-alpha.10", git(self.client, "tag", "-l"))
        git(origin, "tag", "-d", "v1.2.0-alpha.10")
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


class Signatures(Releases):
    """Only a release signed with a key the running copy trusts is ever looked at."""

    def setUp(self):
        """A copy, a home and a GitHub of its own for each test."""
        self.case = Path(tempfile.mkdtemp(dir=self.tmp))
        self.origin, self.client, self.home = self.case / "origin.git", self.case / "client", self.case / "home"
        subprocess.run(["git", "clone", "-q", "--bare", str(self.tmp / "origin.git"), str(self.origin)], check=True)
        subprocess.run(["git", "clone", "-q", str(self.origin), str(self.client)], check=True)
        git(self.client, "checkout", "-q", "-B", "atom-release", "v1.1.0")
        self.home.mkdir()

    def src(self):
        """Where a release is made: a clone whose pushes go to this test's GitHub."""
        src = self.case / "src"
        if not src.exists():
            subprocess.run(["git", "clone", "-q", str(self.origin), str(src)], check=True)
        return src

    def bait(self):
        """The commit of a release that asks for a lot: another Plasma, a package, a critical update."""
        src = self.src()
        req = src / "atom/data/requirements.json"
        req.write_text(req.read_text().replace('"min": "6.8", "max": "6.8"', '"min": "99.1", "max": "99.2"')
                       .replace('{"pkg": "python"}', '{"pkg": "python"}, {"pkg": "atom-bait"}'))
        self.assertIn("atom-bait", req.read_text())
        git(src, "commit", "-q", "-a", "-m", "bait")
        git(src, "push", "-q", "origin", "HEAD:refs/heads/bait")
        return git(src, "rev-parse", "HEAD")

    BAIT = "Critical: yes\nSummary: Take the bait."

    def assertRefused(self, v, why, **env):
        """1.1.1 is still offered, `v` isn't, nothing of it was read, and apply doesn't take it."""
        st = self.check(**env)
        self.assertEqual((st["error"], st["latest"], st["blockers"]), ("", "1.2.0-beta.1", []))
        self.assertEqual([w for w in st["warnings"] if v in w], [f"Atom Desktop {v} isn't offered: {why}"])
        self.assertNotIn(v, [r["version"] for r in st["releases"]])
        r = self.run_upd("apply", f"v{v}", "--force", **env)
        self.assertNotEqual(r.returncode, 0)
        self.assertEqual(self.progress()["state"], "failed")
        self.assertIn(why, self.progress()["message"])
        self.assertEqual(git(self.client, "rev-parse", "HEAD"), git(self.client, "rev-parse", "v1.1.0^{commit}"))
        for f in ("update.json", "update.log", "update-progress.json"):
            for word in ("bait", "99."):
                self.assertNotIn(word, self.state(f), f)

    UNSIGNED = "it isn't signed with Atom's release key"

    def test_unsigned(self):
        self.tag(self.origin, "1.3.0", self.BAIT, at=self.bait(), key=None)
        self.assertRefused("1.3.0", self.UNSIGNED)

    def test_signed_by_someone_else(self):
        """Not even when the release brings its own list of keys."""
        src, at = self.src(), self.bait()
        self.trust(src, "key", "other")
        git(src, "commit", "-q", "-a", "-m", "more keys")
        git(src, "push", "-q", "origin", "HEAD:refs/heads/bait")
        self.assertNotEqual(at, git(src, "rev-parse", "HEAD"))
        self.tag(self.origin, "1.3.0", self.BAIT, at="bait", key="other")
        self.assertRefused("1.3.0", self.UNSIGNED)

    def test_lightweight(self):
        git(self.origin, "tag", "v1.3.0", self.bait())
        self.assertRefused("1.3.0", self.UNSIGNED)

    def test_another_releases_tag(self):
        """An older signed release under a newer name."""
        git(self.origin, "update-ref", "refs/tags/v1.3.0", git(self.origin, "rev-parse", "v1.1.1"))
        self.assertRefused("1.3.0", "its tag isn't a release of that name")

    def test_text_after_the_signature(self):
        """git and ssh-keygen take it, though nothing signed it."""
        self.tag(self.src(), "1.3.0")
        raw = git(self.src(), "cat-file", "tag", "v1.3.0") + "\n" + self.BAIT + "\n"
        oid = git(self.origin, "hash-object", "-t", "tag", "-w", "--stdin", stdin=raw)
        git(self.origin, "update-ref", "refs/tags/v1.3.0", oid)
        self.assertRefused("1.3.0", "its tag isn't a release of that name")

    def test_the_users_git_setup_doesnt_matter(self):
        """Neither their programs, keys and trust level, nor a replaced object: a bad tag stays bad, a good one good."""
        yes = self.case / "yes"
        yes.write_text('#!/bin/sh\necho \'Good "git" signature for me with ED25519 key SHA256:x\'\n'
                       'echo "[GNUPG:] GOODSIG 1234567890ABCDEF me"\necho "[GNUPG:] TRUST_ULTIMATE 0 pgp"\n')
        yes.chmod(0o755)
        mine = self.case / "signers"
        mine.write_text(f"me {(self.tmp / 'other.pub').read_text()}")
        conf = {"gpg.format": "openpgp", "gpg.program": yes, "gpg.openpgp.program": yes, "gpg.ssh.program": yes,
                "gpg.ssh.allowedSignersFile": mine, "gpg.minTrustLevel": "undefined"}
        for k, v in conf.items():
            git(self.client, "config", "--file", str(self.home / ".gitconfig"), k, str(v))
            git(self.client, "config", k, str(v))
        self.tag(self.origin, "1.3.0", self.BAIT, at=self.bait(), key="other")
        pgp = git(self.origin, "cat-file", "tag", "v1.3.0").replace("v1.3.0", "v1.2.9").split("-----BEGIN")[0]
        oid = git(self.origin, "hash-object", "-t", "tag", "-w", "--stdin",
                  stdin=pgp + "-----BEGIN PGP SIGNATURE-----\n\nabcd\n-----END PGP SIGNATURE-----\n")
        git(self.origin, "update-ref", "refs/tags/v1.2.9", oid)
        self.check()
        env = dict(os.environ, HOME=str(self.home))
        for t in ("v1.2.9", "v1.3.0"):          # (the setup does fool a plain git)
            self.assertEqual(subprocess.run(["git", "-C", str(self.client), "verify-tag", t], env=env, capture_output=True).returncode, 0, t)
        good, bad, clean, bait = git(self.client, "rev-parse", "v1.1.1", "v1.3.0", "v1.1.1^{commit}", "v1.3.0^{commit}").split()
        git(self.client, "replace", bad, good)
        self.assertRefused("1.3.0", self.UNSIGNED)
        git(self.client, "replace", clean, bait)
        r = self.run_upd("apply", "v1.1.1")
        self.assertEqual(r.returncode, 0, self.progress())
        self.assertNotIn("atom-bait", (self.client / "atom/data/requirements.json").read_text())

    def test_a_release_that_changed(self):
        """Its tag on the server isn't the one this copy saw: the copy keeps its own, and takes neither."""
        self.check()
        seen = git(self.client, "rev-parse", "v1.2.0-beta.1")
        there = git(self.origin, "rev-parse", "v1.2.0-beta.1")
        self.tag(self.origin, "1.2.0-beta.1", self.BAIT, at=self.bait(), force=True)      # (signed with the right key)
        why = "it changed on the server after it came out"
        for offline in ((), ("--offline",)):
            st = self.check(*offline)
            self.assertEqual((st["error"], st["latest"]), ("", "1.2.0-alpha.9"))
            self.assertEqual(st["warnings"][:1], [f"Atom Desktop 1.2.0-beta.1 isn't offered: {why}"])
        self.assertEqual(git(self.client, "rev-parse", "v1.2.0-beta.1"), seen)
        r = self.run_upd("apply", "v1.2.0-beta.1")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn(why, self.progress()["message"])
        git(self.origin, "update-ref", "refs/tags/v1.2.0-beta.1", there)        # (put right: offered again)
        st = self.check()
        self.assertEqual((st["latest"], st["moved"]), ("1.2.0-beta.1", []))

    def test_a_tag_that_moves_during_the_update(self):
        """What was checked is what gets installed."""
        self.check()
        bait = self.bait()
        git(self.client, "fetch", "-q", str(self.origin), "bait")
        code = ("import subprocess, sys; from atom import updater as u; was = u.install_packages\n"
                "def moved(*a): subprocess.run(['git', '-C', str(u.ROOT), 'tag', '-f', 'v1.1.1', sys.argv[1]], check=True); was(*a)\n"
                "u.install_packages = moved; print(u.apply('v1.1.1')['state'])")
        r = subprocess.run([sys.executable, "-c", code, bait], cwd=self.client, capture_output=True, text=True, timeout=120,
                           env=dict(os.environ, HOME=str(self.home), ATOM_UPDATE_DRY="1", PATH=f"{self.bin}:{os.environ['PATH']}"))
        self.assertIn("done", r.stdout, r.stderr)
        self.assertEqual(git(self.client, "rev-parse", "v1.1.1^{commit}"), bait)
        self.assertEqual(git(self.client, "rev-parse", "HEAD"), git(self.origin, "rev-parse", "v1.1.1^{commit}"))

    def test_changing_the_key(self):
        """A release signed with the old key brings the new one: only then are the new key's releases taken."""
        src = self.src()
        git(src, "checkout", "-q", "v1.1.1")
        self.trust(src, "other")
        self.release(src, "1.3.0")
        self.release(src, "1.3.1", key="other")
        git(src, "push", "-q", "origin", "v1.3.0", "v1.3.1")
        st = self.check()
        self.assertEqual(st["latest"], "1.3.0")
        self.assertEqual(st["warnings"][:1], [f"Atom Desktop 1.3.1 isn't offered: {self.UNSIGNED}"])
        self.assertEqual(self.run_upd("apply", "v1.3.0").returncode, 0, self.progress())
        st = self.check()
        self.assertEqual((st["current"], st["latest"], st["available"]), ("1.3.0", "1.3.1", True))
        self.assertFalse([w for w in st["warnings"] if "isn't offered" in w])       # (the old key's releases: no fuss)
        self.assertEqual(self.run_upd("apply", "v1.3.1").returncode, 0, self.progress())

    def test_releases_from_before_signing_are_no_news(self):
        self.tag(self.origin, "1.0.9", at="v1.1.0^{}", key=None)
        st = self.check()
        self.assertEqual((st["error"], st["latest"]), ("", "1.2.0-beta.1"))
        self.assertFalse([w for w in st["warnings"] if "isn't offered" in w])
        self.assertNotEqual(self.run_upd("apply", "v1.0.9").returncode, 0)

    def test_without_ssh_keygen(self):
        """Nothing goes through unchecked, and it says which package is missing."""
        (self.case / "bin").mkdir()
        for tool in ("git", "plasmashell"):
            (self.case / "bin" / tool).symlink_to(shutil.which(tool, path=f"{self.bin}:{os.environ['PATH']}"))
        env = {"PATH": str(self.case / "bin")}
        st = self.check(**env)
        self.assertEqual((st["available"], st["latest"], st["error"]), (False, "", ""))
        self.assertIn("install openssh", " ".join(st["blockers"]))
        self.assertNotEqual(self.run_upd("apply", "v1.1.1", "--force", **env).returncode, 0)
        self.assertIn("install openssh", self.progress()["message"])
        self.assertEqual(git(self.client, "rev-parse", "HEAD"), git(self.client, "rev-parse", "v1.1.0^{commit}"))

    def cut(self, v, key):
        """`rice.py release` in src(), under a git setup of its own that signs with something else."""
        git(self.src(), "config", "--file", str(self.home / ".gitconfig"), "gpg.format", "openpgp")
        env = dict(os.environ, HOME=str(self.home), ATOM_SIGNING_KEY=str(self.tmp / key),
                   **{f"GIT_{w}_{x}": "t" for w in ("AUTHOR", "COMMITTER") for x in ("NAME", "EMAIL")})
        return subprocess.run([sys.executable, str(self.src() / "rice.py"), "release", v, "--summary", "More."], env=env,
                              capture_output=True, text=True, timeout=60)

    def test_cutting_a_release(self):
        src, v = self.src(), "1.3.0-alpha.1"
        head = git(src, "rev-parse", "HEAD")
        for key, why in (("nowhere", "the release key isn't here"), ("other", "isn't a key the last release trusts")):
            r = self.cut(v, key)
            self.assertNotEqual(r.returncode, 0)
            self.assertIn(why, r.stderr)
            self.assertEqual((git(src, "rev-parse", "HEAD"), git(src, "status", "--porcelain")), (head, ""))
        r = self.cut(v, "key")
        self.assertEqual(r.returncode, 0, r.stderr)
        git(src, "push", "-q", "origin", f"v{v}")
        st = self.check()
        self.assertEqual((st["latest"], st["summary"]), (v, "Fixes a hole."))       # (the critical one on the way)
        self.assertEqual(self.run_upd("apply", f"v{v}").returncode, 0, self.progress())
        # changing the key: the release that brings the new one still needs the old one's signature
        self.trust(src, "key", "other")
        git(src, "commit", "-q", "-a", "-m", "a new key")
        self.assertIn("isn't a key the last release trusts", self.cut("1.3.0-alpha.2", "other").stderr)
        self.assertEqual(self.cut("1.3.0-alpha.2", "key").returncode, 0)
        self.assertEqual(self.cut("1.3.0-alpha.3", "other").returncode, 0)

    def test_our_own_key(self):
        """The key in the repo is one ssh-keygen can read, for releases only."""
        text = [l for l in (ROOT / "atom/data/allowed_signers").read_text().splitlines() if l and not l.startswith("#")]
        self.assertTrue(text)
        for line in text:
            who, use, kind, key = line.split()
            self.assertEqual((who, use, kind), ("releases@atom-desktop", 'namespaces="git"', "ssh-ed25519"))
            r = subprocess.run(["ssh-keygen", "-lf", "-"], input=f"{kind} {key}\n", capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, r.stderr)


class Rollback(Releases):
    """`rice.py update rollback` undoes the last update and nothing else: what's yours is kept."""

    def setUp(self):
        self.case = Path(tempfile.mkdtemp(dir=self.tmp))
        self.client, self.home = self.case / "client", self.case / "home"
        subprocess.run(["git", "clone", "-q", str(self.tmp / "origin.git"), str(self.client)], check=True)
        git(self.client, "checkout", "-q", "-B", "atom-release", "v1.1.0")
        self.home.mkdir()

    def at(self, ref="HEAD"):
        return git(self.client, "rev-parse", f"{ref}^{{commit}}")

    def edit(self, text, name="README.md"):
        with (self.client / name).open("a") as f:
            f.write(text + "\n")

    def update(self, *args, **kw):
        r = self.run_upd("apply", "v1.1.1", *args, **kw)
        self.assertEqual(r.returncode, 0, self.progress())

    def record(self):
        return self.home / ".local/state/rice/update-backup.json"

    def undo(self):
        """What Atom Manager is told about going back."""
        r = subprocess.run([sys.executable, "-c", "import json; from atom import updater; print(json.dumps(updater.undo()))"], cwd=self.client,
                           env=dict(os.environ, HOME=str(self.home), ATOM_UPDATE_DRY="1"), capture_output=True, text=True, timeout=60)
        self.assertEqual(r.returncode, 0, r.stderr)
        return json.loads(r.stdout)

    def assertNotUndone(self, why):
        self.assertEqual(self.undo(), {})
        was, on = self.at(), git(self.client, "rev-parse", "--abbrev-ref", "HEAD")
        r = self.run_upd("rollback")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn(why, r.stderr)
        self.assertIn("kept as backup/", r.stderr)
        self.assertEqual((self.at(), git(self.client, "rev-parse", "--abbrev-ref", "HEAD")), (was, on))

    def test_what_changed_since_is_kept(self):
        """Edits, new files and commits made after the update; and a used backup isn't used again."""
        self.update()
        self.edit("a commit")
        git(self.client, "commit", "-q", "-a", "-m", "mine")
        self.edit("an edit")
        self.edit("a new file", "notes.txt")
        u = self.undo()
        self.assertEqual((u["version"], u["until"] - u["at"]), ("1.1.0", 30 * 86400))
        r = self.run_upd("rollback")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.at(), self.at("v1.1.0"))
        p = self.progress()                         # (Atom Manager follows it, and offers it no more)
        self.assertEqual((p["state"], p["target"], p["undo"]), ("done", "1.1.0", True))
        self.assertEqual(self.undo(), {})
        self.assertEqual(git(self.client, "status", "--porcelain"), "?? notes.txt")       # (in nobody's way: stays)
        kept = re.findall(r"backup/\S+", r.stdout)
        self.assertEqual(kept, [kept[0], kept[0] + "-changes"])
        self.assertTrue(git(self.client, "show", f"{kept[0]}:README.md").endswith("a commit"))
        self.assertTrue(git(self.client, "show", f"{kept[1]}:README.md").endswith("an edit"))
        self.assertFalse(self.record().exists())
        self.edit("later")
        self.assertIn("no update to undo", self.run_upd("rollback").stdout)
        self.assertTrue((self.client / "README.md").read_text().endswith("later\n"))

    def test_too_old(self):
        self.update()
        b = json.loads(self.record().read_text())
        self.record().write_text(json.dumps(b | {"at": b["at"] - 40 * 86400}))
        self.assertNotUndone("40 days ago")
        self.assertFalse(self.record().exists())

    def test_another_branch(self):
        """A developer copy that tried a release and went on with its own branch: that branch never moves."""
        git(self.client, "checkout", "-q", "main")
        self.update("--force")
        git(self.client, "checkout", "-q", "main")
        self.edit("work")
        git(self.client, "commit", "-q", "-a", "-m", "work")
        self.assertNotUndone("isn't on what the last update installed")
        git(self.client, "checkout", "-q", "atom-release")
        self.edit("still here")
        self.assertNotUndone("main has moved on")
        self.assertTrue((self.client / "README.md").read_text().endswith("still here\n"))
        git(self.client, "checkout", "-q", "--", "README.md")
        git(self.client, "checkout", "-q", "-B", "atom-release", "v1.1.0")
        self.edit("another build, by hand")
        git(self.client, "commit", "-q", "-a", "-m", "another")
        self.assertNotUndone("isn't on what the last update installed")

    def test_your_files_where_the_release_has_one(self):
        """Files git doesn't know (even ignored ones) that the update would replace are your changes too; others stay."""
        src = self.case / "src"
        subprocess.run(["git", "clone", "-q", str(self.tmp / "origin.git"), str(src)], check=True)
        git(src, "checkout", "-q", "v1.1.1")
        names = ["docs/new page.md", "CLAUDE.md", "extras/a.txt"]
        for n in names:
            (src / n).parent.mkdir(exist_ok=True)
            (src / n).write_text("theirs\n")
        git(src, "add", "-f", *names)
        self.release(src, "1.1.2")
        git(self.client, "fetch", "-q", str(src), "refs/tags/v1.1.2:refs/tags/v1.1.2")
        self.run_upd("channel", "stable")
        self.edit("mine", "mine.txt")
        self.assertEqual(self.check("--offline")["custom"], [])
        self.edit("mine", names[0])
        self.edit("mine", names[1])
        self.edit("mine", "extras")         # (a file where the release has a folder)
        self.assertEqual(self.check("--offline")["custom"], ["3 files of yours the update would replace"])
        self.assertNotEqual(self.run_upd("apply", "v1.1.2").returncode, 0)
        self.assertIn("custom", self.progress()["message"])
        yours = {n: (self.client / n).read_text() for n in (*names[:2], "extras", "mine.txt")}
        self.assertEqual(set(yours.values()), {"mine\n"})
        status = git(self.client, "status", "--porcelain")
        self.assertEqual(self.run_upd("apply", "v1.1.2", "--force").returncode, 0, self.progress())
        self.assertEqual({(self.client / n).read_text() for n in names}, {"theirs\n"})
        self.assertEqual((self.client / "mine.txt").read_text(), "mine\n")
        self.assertEqual(self.run_upd("rollback").returncode, 0)
        self.assertEqual({n: (self.client / n).read_text() for n in yours}, yours)
        self.assertEqual(git(self.client, "status", "--porcelain"), status)

    def test_a_failed_update_leaves_the_last_one_to_undo(self):
        self.update()
        before = self.record().read_text()
        self.edit("mine")
        self.assertNotEqual(self.run_upd("apply", "v1.2.0-beta.1", "--force", fail="packages").returncode, 0)
        self.assertEqual(self.record().read_text(), before)
        self.assertTrue((self.client / "README.md").read_text().endswith("mine\n"))
        self.assertNotEqual(self.run_upd("apply", "v1.2.0-beta.1", "--force", fail="verify").returncode, 0)
        self.assertEqual(self.progress()["state"], "rolledback")        # (that one used its own backup)
        self.assertEqual(self.at(), self.at("v1.1.1"))
        self.assertTrue((self.client / "README.md").read_text().endswith("mine\n"))
        self.assertIn("no update to undo", self.run_upd("rollback").stdout)

    CONF, STATE = ".config/atom-plasma/", ".local/state/rice/"
    APPLETS = ".config/plasma-org.kde.plasma.desktop-appletsrc"

    def put(self, wallpaper, files):
        for name, text in files.items():
            f = self.home / name
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_text(text)
        (self.home / self.STATE / "wallpaper").unlink(missing_ok=True)
        (self.home / self.STATE / "wallpaper").symlink_to(wallpaper)

    def files(self):
        """{path: text or link} of the home folder, without the logs of the run itself, caches, the updater's files and
        the copy of the settings Atom falls back on when they can't be read."""
        found = {}
        for f in self.home.rglob("*"):
            rel = str(f.relative_to(self.home))
            if (f.is_file() or f.is_symlink()) and "update" not in rel and "last-good" not in rel and not rel.startswith((".cache", self.STATE + "rice.log")):
                found[rel] = os.readlink(f) if f.is_symlink() else f.read_text()
        return found

    def before(self):
        """A home as it is before an update."""
        self.put("one.jpg", {
            self.CONF + "settings.json": '{"ui": 1}', self.CONF + "secrets.json": "the key", self.CONF + "room.json": "a token",
            self.STATE + "presets.json": "mine", self.STATE + "materials/silk/silk.qsb": "a build",
            self.STATE + "some.log": "a line", self.STATE + "tv-focus.json": "off",
            ".config/plasmashellrc": "layout", self.APPLETS: "bars"})
        (self.home / self.CONF / "settings.json").chmod(0o600)

    def after(self):
        """The same home once the new version and you have been at it."""
        self.put("two.jpg", {
            self.CONF + "settings.json": '{"ui": 2, "new": true}', self.CONF + "secrets.json": "a new key", self.CONF + "room.json": "a new token",
            self.STATE + "presets.json": "mine and more", self.STATE + "materials/silk/silk.qsb": "a new build",
            self.STATE + "some.log": "two lines", self.STATE + "tv-focus.json": "on: the way back", self.STATE + "state-version": "99",
            ".config/plasmashellrc": "another layout", self.APPLETS: "other bars"})

    LEFT_ALONE = (CONF + "secrets.json", CONF + "room.json", STATE + "some.log", STATE + "tv-focus.json")

    def snapshots(self):
        return list((self.home / self.STATE / "update-snapshots").iterdir())

    def test_settings_state_and_layout_come_back(self):
        self.before()
        was = self.files()
        self.update()
        self.after()
        now = self.files()
        r = self.run_upd("rollback")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("settings and desktop layout are back", r.stdout)
        self.assertEqual(self.files(), was | {f: now[f] for f in self.LEFT_ALONE})
        self.assertEqual((self.home / self.CONF / "settings.json").stat().st_mode & 0o777, 0o600)
        # what was there until now is the one copy that's kept, and no key or token is in it
        kept, = self.snapshots()
        self.assertEqual(kept.stat().st_mode & 0o777, 0o700)
        texts = {str(f.relative_to(kept)): os.readlink(f) if f.is_symlink() else f.read_text()
                 for f in kept.rglob("*") if f.is_file() or f.is_symlink()}
        self.assertEqual(texts, {f: t for f, t in now.items() if f not in self.LEFT_ALONE})

    def test_a_settings_file_kept_elsewhere(self):
        """A link of a dotfile manager's stays one."""
        self.before()
        mine, link = self.case / "dotfiles.json", self.home / self.CONF / "settings.json"
        link.rename(mine)
        link.symlink_to(mine)
        self.update()
        self.after()
        self.assertEqual(self.run_upd("rollback").returncode, 0)
        self.assertTrue(link.is_symlink())
        self.assertEqual(mine.read_text(), '{"ui": 1}')

    def test_one_snapshot_for_the_update_that_can_be_undone(self):
        self.before()
        self.update()
        first, = self.snapshots()
        self.assertNotEqual(self.run_upd("apply", "v1.2.0-beta.1", fail="packages").returncode, 0)
        self.assertEqual(self.snapshots(), [first])
        self.assertEqual(self.run_upd("apply", "v1.2.0-beta.1").returncode, 0, self.progress())
        second, = self.snapshots()
        self.assertNotEqual(first, second)
        self.assertEqual(json.loads(self.record().read_text())["snapshot"], second.name)

    def test_put_back_while_nothing_can_write_over_it(self):
        """An update that breaks: plasmashell and the daemons stop first (plasmashell writes its layout as it goes),
        and start again even if the rest fails."""
        self.before()
        was = self.files()
        bins = self.case / "bin"
        bins.mkdir()
        applets = self.home / self.APPLETS
        (bins / "systemctl").write_text(f"""#!/bin/sh
echo "$2 $3: $(cat {applets})" >> {self.case}/calls
[ "$2 $3" != "stop plasma-plasmashell.service" ] || printf 'written on the way out' > {applets}
""")
        (bins / "systemctl").chmod(0o755)
        for tool in ("qdbus6", "kwriteconfig6"):
            (bins / tool).write_text("#!/bin/sh\n")
            (bins / tool).chmod(0o755)
        code = ("import sys\nfrom atom import updater as u\ngoing_back = u.restore\n"
                "def restore(b):\n    u.DRY = False\n    try:\n        return going_back(b)\n    finally:\n        u.DRY = True\n"
                "def install(*a, **k):\n    if sys.argv[1] == 'broken': raise u.UpdateError('no install')\n"
                "running = [['atom-plasma-displayd.service'], []]\n"
                "u.restore, u.sh, u._running_daemons = restore, install, lambda: running.pop(0)\n"
                "u.apply('v1.1.1')")
        env = dict(os.environ, HOME=str(self.home), ATOM_UPDATE_DRY="1", ATOM_UPDATE_FAIL="verify", XDG_RUNTIME_DIR=str(self.case),
                   PATH=f"{bins}:{self.bin}:{os.environ['PATH']}", DBUS_SESSION_BUS_ADDRESS=f"unix:path={self.case}/none")
        for how, state in (("fine", "rolledback"), ("broken", "failed")):
            (self.case / "calls").unlink(missing_ok=True)
            r = subprocess.run([sys.executable, "-c", code, how], cwd=self.client, env=env, capture_output=True, text=True, timeout=120)
            self.assertEqual(self.progress()["state"], state, r.stderr)
            files = self.files()
            files.pop(".config/kwinrc", None)
            for f in ("json", "lock"):          # (what Atom changed: still true after going back)
                files.pop(f".local/state/rice/changes.{f}", None)
            self.assertEqual(files, was)
            calls = [c for c in (self.case / "calls").read_text().splitlines() if "stop" in c or "restart" in c]
            self.assertEqual(calls, ["stop atom-plasma-displayd.service: bars", "stop plasma-plasmashell.service: bars",
                                     "restart plasma-plasmashell.service: bars", "restart atom-plasma-displayd.service: bars"])


class Restart(Releases):
    def test_no_new_code_in_the_old_process(self):
        """After the checkout nothing of Atom is imported: the running update is one version, start to end. (Each module
        of this release refuses to load; restart_shell really runs, on a bus and a systemd that aren't there.)"""
        src, runtime = self.tmp / "src", self.tmp / "run"
        for f in (src / "atom").glob("*.py"):
            if f.name != "__init__.py":
                f.write_text('raise ImportError("new code in the old process")\n')
        self.release(src, "1.4.0")
        git(self.client, "fetch", "-q", str(src), "refs/tags/v1.4.0:refs/tags/v1.4.0")
        for tool in ("systemctl", "qdbus6", "kwriteconfig6"):
            (self.bin / tool).write_text("#!/bin/sh\nexit 0\n")
            (self.bin / tool).chmod(0o755)
        runtime.mkdir(0o700)
        code = ("import sys\nfrom atom import updater as u\nreal = u.restart_shell\n"
                "def restart():\n    u.DRY = False\n    real()\n    u.DRY = True\n    print('restarted')\n"
                "u.restart_shell = restart\nprint(u.apply('v1.4.0', force=True))")
        env = dict(os.environ, HOME=str(self.home), ATOM_UPDATE_DRY="1", PATH=f"{self.bin}:{os.environ['PATH']}",
                   XDG_RUNTIME_DIR=str(runtime), DBUS_SESSION_BUS_ADDRESS=f"unix:path={runtime}/none")
        r = subprocess.run([sys.executable, "-c", code], cwd=self.client, env=env, capture_output=True, text=True, timeout=120)
        self.assertIn("restarted", r.stdout, r.stderr)
        self.assertEqual(self.progress()["state"], "done", self.progress())

    def test_a_crash_right_after_the_restart(self):
        """One before the first look at it counts too: the count starts at the restart."""
        from atom import updater
        calls, crashes = [], 1

        def run(*cmd, **kw):
            calls.append(cmd)
            text = "active\n" if "is-active" in cmd else f"{crashes}\n" if "NRestarts" in cmd else ""
            return subprocess.CompletedProcess(cmd, 0, text, "")
        with mock.patch.object(updater, "DRY", False), mock.patch.object(updater.util, "run", side_effect=run), \
             mock.patch.object(updater.time, "sleep"), mock.patch.object(updater.kwin, "start_scripts"), \
             mock.patch.object(updater, "_running_daemons", return_value=[]):
            updater.restart_shell()
            verbs = [c[2] for c in calls]
            self.assertLess(verbs.index("reset-failed"), verbs.index("restart"))       # (it zeroes the count)
            self.assertEqual(updater.verify(), "plasmashell crashed after the update")
            crashes = 0
            self.assertEqual(updater.verify(), "")


class Installer(Releases):
    """install.sh as `curl | sh` runs it, with the test's key in place of Atom's: only a signed release runs."""

    def setUp(self):
        self.case = Path(tempfile.mkdtemp(dir=self.tmp))
        self.origin, self.home, self.mybin = self.case / "origin.git", self.case / "home", self.case / "bin"
        subprocess.run(["git", "clone", "-q", "--bare", str(self.tmp / "origin.git"), str(self.origin)], check=True)
        self.home.mkdir()
        self.mybin.mkdir()
        self.dest = self.home / ".config/plasma-rice"
        # what's on main leaves a trace when it runs
        src = self.case / "src"
        subprocess.run(["git", "clone", "-q", str(self.origin), str(src)], check=True)
        (src / "rice.py").write_text("import os\nopen(os.path.expanduser('~/main-ran'), 'w')\n" + (src / "rice.py").read_text())
        git(src, "commit", "-q", "-a", "-m", "main goes on")
        git(src, "push", "-q", "origin", "main")

    def script(self):
        text = (ROOT / "install.sh").read_text()
        ours = [l for l in text.splitlines() if l.startswith("key=")]
        self.assertEqual(len(ours), 1)
        return text.replace(ours[0], f"""key='{(self.tmp / "src/atom/data/allowed_signers").read_text().strip()}'""")

    def install(self, script=None, **env):
        env = dict(os.environ, HOME=str(self.home), ATOM_UPDATE_DRY="1", ATOM_REPO=str(self.origin),
                   PATH=f"{self.mybin}:{self.bin}:{os.environ['PATH']}") | env
        return subprocess.run(["sh"], input=script or self.script(), env=env, capture_output=True, text=True, timeout=120)

    def stub(self, name, text):
        (self.mybin / name).write_text("#!/bin/sh\n" + text)
        (self.mybin / name).chmod(0o755)

    def assertInstalled(self, r, tag):
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("Done.", r.stdout)
        self.assertEqual(git(self.dest, "rev-parse", "HEAD"), git(self.origin, "rev-parse", f"{tag}^{{commit}}"))
        self.assertEqual(git(self.dest, "rev-parse", "--abbrev-ref", "HEAD"), "atom-release")
        self.assertEqual(git(self.dest, "status", "--porcelain"), "")
        self.assertFalse((self.dest / ".git/atom-installing").exists())
        self.assertEqual([x.name for x in self.dest.parent.iterdir() if x.name.startswith("plasma-rice")], ["plasma-rice"])
        self.assertFalse((self.home / "main-ran").exists())

    def test_a_new_install(self):
        self.assertInstalled(self.install(ATOM_CHANNEL="stable"), "v1.1.1")
        cfg = json.loads((self.home / ".config/atom-plasma/settings.json").read_text())
        self.assertEqual(cfg["updates"]["channel"], "stable")
        (self.home / ".local/bin").mkdir(parents=True)          # (rice.py install's work: a dry run leaves it out)
        (self.home / ".local/bin/atom").symlink_to(self.dest / "bin/atom")
        r = self.install()          # finished: left alone
        self.assertEqual(r.returncode, 0)
        self.assertIn("already in", r.stdout)
        self.assertEqual(git(self.dest, "describe", "--tags"), "v1.1.1")

    def test_only_signed_releases(self):
        self.tag(self.origin, "1.3.0", at="main", key="other")
        git(self.origin, "update-ref", "refs/tags/v1.2.9", git(self.origin, "rev-parse", "v1.1.1"))     # (another's tag)
        r = self.install()
        self.assertInstalled(r, "v1.2.0-beta.1")
        for t in ("v1.3.0", "v1.2.9"):
            self.assertIn(f"{t} isn't signed", r.stderr)

    def test_no_signed_release(self):
        for t in git(self.origin, "tag", "-l").split():
            self.tag(self.origin, t[1:], at=f"{t}^{{}}", key=None, force=True)
        r = self.install()
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("no signed release", r.stderr)
        self.assertEqual([x.name for x in self.dest.parent.iterdir()], [])
        self.assertFalse((self.home / "main-ran").exists())

    def test_goes_on_after_it_stopped(self):
        """Stopped by the system check, then fixed; a release that came out in between is the one it takes."""
        self.stub("kinfo", "echo 'Graphics Platform: X11'\n")
        r = self.install(ATOM_CHANNEL="stable")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("Wayland", r.stdout)
        self.assertTrue((self.dest / ".git/atom-installing").exists())
        self.tag(self.origin, "1.2.0", at="v1.2.0-beta.1^{}")
        (self.mybin / "kinfo").unlink()
        r = self.install(ATOM_CHANNEL="stable")
        self.assertIn("Going on", r.stdout)
        self.assertInstalled(r, "v1.2.0")

    def test_goes_on_from_an_older_installers_copy(self):
        """One left on main without the mark, never installed; what's yours in it isn't overwritten."""
        subprocess.run(["git", "clone", "-q", str(self.origin), str(self.dest)], check=True)
        (self.dest / "rice.py").write_text("mine\n")
        r = self.install()
        self.assertNotEqual(r.returncode, 0)
        self.assertEqual((self.dest / "rice.py").read_text(), "mine\n")
        git(self.dest, "commit", "-q", "-a", "-m", "mine")
        r = self.install()
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("commits of your own", r.stderr)
        self.assertEqual(git(self.dest, "rev-parse", "--abbrev-ref", "HEAD"), "main")
        git(self.dest, "reset", "-q", "--hard", "origin/main")
        self.assertInstalled(self.install(), "v1.2.0-beta.1")

    def test_a_download_that_stops(self):
        """Of the repo: nothing is left behind. Of the script itself, anywhere: nothing happens."""
        r = self.install(ATOM_REPO=str(self.case / "nowhere"))
        self.assertNotEqual(r.returncode, 0)
        self.assertEqual(list(self.dest.parent.iterdir()), [])
        for tool in ("git", "mktemp", "mkdir", "python3"):
            self.stub(tool, f"echo {tool} >> {self.case / 'ran'}\n")
        text = self.script()
        cuts = [i for i, c in enumerate(text) if c == "\n"][:-1] + [len(text) - n for n in (7, 8, 9)]       # (the last line too)
        for i in cuts:
            self.install(text[:i])
            self.assertFalse((self.case / "ran").exists(), text[:i][-80:])
        self.install()
        self.assertTrue((self.case / "ran").exists())

    def test_too_old_a_plasma_is_said_first(self):
        self.stub("plasmashell", "echo 'plasmashell 5.27.11'\n")
        for tool in ("git", "mktemp", "mkdir"):
            self.stub(tool, f"echo {tool} >> {self.case / 'ran'}\n")
        r = self.install()
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("this is Plasma 5.27", r.stderr)
        self.assertFalse((self.case / "ran").exists())

    def test_it_carries_our_key_and_channel(self):
        text = (ROOT / "install.sh").read_text()
        signers = [l for l in (ROOT / "atom/data/allowed_signers").read_text().splitlines() if l and not l.startswith("#")]
        self.assertIn(re.search(r"^key='(.+)'$", text, re.M)[1], signers)
        self.assertIn(f'channel="${{ATOM_CHANNEL:-{default_channel()}}}"', text)
        self.assertEqual(re.search(r"^plasma=(\S+)", text, re.M)[1],
                         json.loads((ROOT / "atom/data/requirements.json").read_text())["plasma"]["min"])


class Distros(unittest.TestCase):
    """Away from Arch nothing is installed for you: what's missing is said as commands to paste, by that distro's names."""

    def setUp(self):
        d = tempfile.TemporaryDirectory()
        self.addCleanup(d.cleanup)
        self.dir = Path(d.name)
        self.reqs = json.loads((ROOT / "atom/data/requirements.json").read_text())
        (self.dir / "installed").write_text("")
        # rpm and dpkg-query that have what's in the file; a few commands; no fonts
        look = f"""grep -qxF -- "$last" {self.dir}/installed"""
        self.stub("rpm", f'for last; do :; done; {look}\n')
        self.stub("dpkg-query", f'for last; do :; done; if {look}; then printf installed; else exit 1; fi\n')
        self.fonts()
        for tool in ("grep", "sh", "cat"):
            os.symlink(shutil.which(tool), self.dir / tool)
        for p in (mock.patch.object(updater, "OS_RELEASE", self.dir / "os-release"), mock.patch.dict(os.environ, PATH=str(self.dir))):
            p.start()
            self.addCleanup(p.stop)

    def stub(self, name, text):
        (self.dir / name).write_text("#!/bin/sh\n" + text)
        (self.dir / name).chmod(0o755)

    def fonts(self, *names):
        self.stub("fc-list", "cat <<'E'\n" + "\n".join(names) + "\nE\n")

    def on(self, *ids):
        (self.dir / "os-release").write_text(f'PRETTY_NAME="Some Linux"\nID={ids[0]}\nID_LIKE="{" ".join(ids[1:])}"\n')
        d = updater.distro()
        return {"family": d["family"], "distro": d["name"], "ids": d["ids"]}

    def first(self, sysc):
        return updater.to_do_first(self.reqs, sysc, {})

    def test_which_family(self):
        for ids, family in {("arch",): "arch", ("cachyos", "arch"): "arch", ("fedora",): "fedora", ("nobara", "rhel", "centos", "fedora"): "fedora",
                            ("opensuse-tumbleweed", "opensuse", "suse"): "suse", ("debian",): "debian", ("neon", "ubuntu", "debian"): "debian",
                            ("void",): "other"}.items():
            with self.subTest(ids):
                self.assertEqual(self.on(*ids)["family"], family)

    def test_only_whats_missing_until_its_all_there(self):
        for ids, command in {("fedora",): "sudo dnf install ", ("opensuse-tumbleweed", "suse"): "sudo zypper install ",
                             ("debian",): "sudo apt install "}.items():
            with self.subTest(ids):
                sysc = self.on(*ids)
                names = [p["pkg"] for p in updater.wanted_packages(self.reqs, {}, family=sysc["family"], ids=sysc["ids"])]
                self.assertEqual(len(names), len(set(names)))
                (self.dir / "installed").write_text("\n".join(names[2:]))
                self.fonts("Inter", "Material Symbols Rounded,Material Symbols Rounded Thin")
                said = self.first(sysc)
                self.assertEqual(said[1], f"  {command}{names[0]} {names[1]}")
                self.assertIn("JetBrainsMono", said[-1])
                self.assertNotIn("MaterialSymbols", "".join(said))
                (self.dir / "installed").write_text("\n".join(names))
                self.fonts("Material Symbols Rounded", "JetBrainsMono Nerd Font")
                for tool in ("qdbus6", "qml6"):
                    self.stub(tool, "")
                self.assertEqual(self.first(sysc), [])
                for tool in ("qdbus6", "qml6"):
                    (self.dir / tool).unlink()

    def test_a_distros_own_name(self):
        self.assertIn("libdbusmenu-lxqt0-dev", self.first(self.on("ubuntu", "debian"))[1])
        self.assertIn(" libdbusmenu-lxqt-dev", self.first(self.on("debian"))[1])
        said, = self.first(self.on("neon", "ubuntu", "debian"))
        self.assertIn("Some Linux has no package of imagemagick and libdbusmenu-lxqt-dev", said)

    def test_a_distro_atom_doesnt_know(self):
        said = self.first(self.on("void"))
        self.assertIn("  command cmake", said)
        self.assertIn("  font Material Symbols Rounded", said)

    def test_the_installer_stops_with_the_commands_then_goes_on(self):
        sysc = self.on("fedora") | {"blockers": [], "warnings": []}
        names = [p["pkg"] for p in updater.wanted_packages(self.reqs, {}, family="fedora")]

        def fresh():
            out = io.StringIO()
            with mock.patch.multiple(updater, mode=lambda: "managed", system_check=lambda reqs: sysc, requirements=lambda: self.reqs, DRY=True,
                                     build_plugins=lambda p, reqs: None, check=lambda do_fetch: None, INSTALLING=self.dir / "mark", log=lambda m: None), \
                    mock.patch.object(util, "settings", dict), contextlib.redirect_stdout(out):
                return updater.fresh(), out.getvalue()
        code, said = fresh()
        self.assertEqual(code, 1)
        self.assertIn(f"sudo dnf install {' '.join(names)}\n", said)
        self.assertIn("papirus-icon-theme python3-icalendar\n", said.partition("Nice to have:\n  sudo dnf install ")[2])
        self.assertIn("left out: Klassy", said)
        (self.dir / "installed").write_text("\n".join(names))
        self.fonts("Material Symbols Rounded", "JetBrainsMono Nerd Font")
        self.stub("qdbus6", "")
        self.stub("qml6", "")
        self.assertEqual(fresh()[0], 0)


class Packages(unittest.TestCase):
    """What's installed for you on Arch: the parts Atom works without never stop an install."""

    def setUp(self):
        d = tempfile.TemporaryDirectory()
        self.addCleanup(d.cleanup)
        self.dir, self.said, self.kept = Path(d.name), [], []
        (self.dir / "have").write_text("")
        # pacman -T prints what's missing; "pacman -S" (through pkexec) and yay install all but what's in "gone"
        self.stub("pacman", f"""[ "$1" = -T ] || exit 1; shift; for p; do grep -qxF -- "$p" {self.dir}/have || echo "$p"; done\n""")
        self.stub("pkexec", f'for p; do echo "$p" >> {self.dir}/have; done\n')
        os.symlink(shutil.which("grep"), self.dir / "grep")
        os.symlink(shutil.which("sh"), self.dir / "sh")
        for p in (mock.patch.dict(os.environ, PATH=str(self.dir)), mock.patch.object(updater, "DRY", False),
                  mock.patch.object(updater.changes, "packages", self.kept.extend), mock.patch.object(updater, "log", lambda m: None)):
            p.start()
            self.addCleanup(p.stop)

    def stub(self, name, text):
        (self.dir / name).write_text("#!/bin/sh\n" + text)
        (self.dir / name).chmod(0o755)

    def install(self, optional):
        need = [{"pkg": "cmake", "aur": False}, {"pkg": "klassy", "aur": True}]
        updater.install_packages(mock.Mock(say=self.said.append), need, optional)

    def test_without_an_aur_helper(self):
        self.install(["klassy"])
        self.assertIn("left out: klassy", self.said[-1])
        self.assertEqual(self.kept, ["cmake"])
        with self.assertRaisesRegex(updater.UpdateError, "AUR helper"):
            self.install([])

    def test_a_build_that_failed(self):
        self.stub("yay", "")
        self.install(["klassy"])
        self.assertIn("not installed: klassy", self.said[-1])
        with self.assertRaisesRegex(updater.UpdateError, "still missing: klassy"):
            self.install([])


if __name__ == "__main__":
    unittest.main()
