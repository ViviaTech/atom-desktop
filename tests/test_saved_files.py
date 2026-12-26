"""What the user chose is never lost (atom/util.py): settings.json, saved looks, colours, the materials' index and the
keyboards' lighting. A file that can't be read is left alone, one process at a time reads and changes it, and a write is
whole or not at all. Everything runs in throwaway folders."""
import fcntl
import json
import os
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
from atom import migrate, options, presets, util  # noqa: E402

BROKEN = '{"launcher": {"style": "atom"},\n  "ui": {"size": 1.2},\n}\n'       # (a comma too many: a slip in a hand edit)


class Folder(unittest.TestCase):
    """A throwaway settings.json and state folder."""

    def setUp(self):
        self.t = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.settings = self.t / "config/settings.json"
        self.settings.parent.mkdir()
        for k, v in {"SETTINGS": self.settings, "STATE": self.t / "state",
                     "_locks": {}}.items():
            self.enterContext(mock.patch.object(util, k, v))

    def write(self, text):
        self.settings.write_text(text)


class Settings(Folder):
    def test_a_broken_file_is_never_saved_over(self):
        self.write(BROKEN)
        with self.assertRaises(util.Refused) as e, util.edit_settings() as cfg:
            cfg["selector"] = {"style": "glide"}
        self.assertEqual(self.settings.read_text(), BROKEN)
        self.assertIn("line 2", str(e.exception))

    def test_while_its_broken_atom_goes_on_with_the_last_good_one(self):
        self.write('{"launcher": {"style": "atom"}}')
        self.assertEqual(util.settings()["launcher"]["style"], "atom")
        self.write(BROKEN)
        self.assertEqual(util.settings()["launcher"]["style"], "atom")
        self.assertEqual(self.settings.read_text(), BROKEN)

    def test_a_section_set_in_part_keeps_the_other_defaults(self):
        self.write('{"launcher": {"style": "atom"}}')
        self.assertEqual({k: v for k, v in options.section("launcher").items() if k in ("style", "size")}, {"size": 1.0, "style": "atom"})

    def test_missing_or_empty_is_a_start_from_the_defaults(self):
        for text in (None, "", "\n"):
            if text is not None:
                self.write(text)
            with util.edit_settings() as cfg:
                self.assertEqual(cfg, {})
                cfg["ui"] = {"size": 1}
            self.assertEqual(json.loads(self.settings.read_text()), {"version": 4, "ui": {"size": 1}})
            self.settings.unlink()

    def test_not_an_object_counts_as_broken(self):
        self.write("[1]")
        with self.assertRaises(util.Refused), util.edit_settings() as cfg:
            cfg["a"] = 1

    def test_an_error_while_editing_saves_nothing(self):
        self.write('{"a": 1}')
        with self.assertRaises(KeyError), util.edit_settings() as cfg:
            cfg["a"] = 2
            cfg["nope"]["b"] = 1
        self.assertEqual(json.loads(self.settings.read_text()), {"a": 1})

    def test_patch_changes_only_what_it_names(self):
        self.write('{"version": 4, "pad": {"mode": "game", "speed": 1700}, "mine": [1], "gamekeeper": {"notify": false}}')
        options.patch({"pad": {"speed": 900}, "gamekeeper": {"notify": None}, "battery_saver": {"auto_start": True}, "screens": {"X-1": {"keyboard": {"size": 0.8}}}})
        now = {"version": 4, "pad": {"mode": "game", "speed": 900}, "mine": [1], "battery_saver": {"auto_start": True}, "screens": {"X-1": {"keyboard": {"size": 0.8}}}}
        self.assertEqual(json.loads(self.settings.read_text()), now)
        for wrong in ({"pad": {"sped": 900}}, {"pad": {"speed": "fast"}}, {"screens": {"X-1": {"pad": {"speed": 900}}}}):
            with self.assertRaises(ValueError):
                options.patch(wrong)
        self.assertEqual(json.loads(self.settings.read_text()), now)

    def test_the_patch_command_atom_settings_uses(self):
        home = self.t / "home/.config/atom-plasma"
        home.mkdir(parents=True)
        (home / "settings.json").write_text('{"pad": {"mode": "game", "speed": 1500}}')

        def patch(text):
            return subprocess.run([sys.executable, str(ROOT / "rice.py"), "settings", "patch"], input=text, text=True,
                                  capture_output=True, env={**os.environ, "HOME": str(self.t / "home")}, timeout=60)
        self.assertEqual(patch('{"pad": {"mode": null}}').returncode, 0)
        self.assertEqual(json.loads((home / "settings.json").read_text()), {"version": 4, "pad": {"speed": 1500}})
        r = subprocess.run([sys.executable, str(ROOT / "rice.py"), "settings", "patch", '{"screens": {"AUS-1": {"keyboard": {"size": 0.8}}}}'],
                           stdin=subprocess.DEVNULL, env={**os.environ, "HOME": str(self.t / "home")}, timeout=60)     # (the keyboard's)
        self.assertEqual(r.returncode, 0)
        self.assertEqual(json.loads((home / "settings.json").read_text()), {"version": 4, "pad": {"speed": 1500}, "screens": {"AUS-1": {"keyboard": {"size": 0.8}}}})
        for wrong in ("[1]", "{", "", '{"pad": {"mode": "fly"}}'):
            self.assertNotEqual(patch(wrong).returncode, 0)
        (home / "settings.json").write_text(BROKEN)
        r = patch('{"pad": {"mode": "auto"}}')
        self.assertEqual(r.returncode, 1)
        self.assertRegex(r.stderr.strip().splitlines()[-1], "^~/.config/atom-plasma/settings.json can't be read")
        self.assertEqual((home / "settings.json").read_text(), BROKEN)

    def test_two_processes_changing_settings_both_get_their_way(self):
        code = ("import sys; from pathlib import Path; sys.path.insert(0, sys.argv[1]); from atom import util; t = Path(sys.argv[2])\n"
                "util.SETTINGS, util.STATE = t / 'config/settings.json', t / 'state'\n"
                "for i in range(25):\n"
                "    with util.edit_settings() as cfg: cfg[f'{sys.argv[3]}{i}'] = i\n")
        ps = [subprocess.Popen([sys.executable, "-c", code, str(ROOT), str(self.t), n]) for n in "abc"]
        self.assertEqual([p.wait(60) for p in ps], [0, 0, 0])
        self.assertEqual(len(json.loads(self.settings.read_text())), 76)      # (and the version)


class OtherChoices(Folder):
    def test_saved_looks_and_colours_that_cant_be_read_stay(self):
        for name, save in (("PRESETS", lambda: presets.save_presets([{"name": "x"}])),
                           ("OVERRIDES", lambda: presets.save_overrides({"id": {"mood": "neon"}}))):
            f = self.t / f"{name}.json"
            f.write_text('[{"name": "Night",]')
            with mock.patch.object(presets, name, f), self.assertRaises(util.Refused):
                save()
            self.assertEqual(f.read_text(), '[{"name": "Night",]')


class Lock(Folder):
    def test_waits_only_so_long_and_says_for_whom(self):
        util.STATE.mkdir()
        with open(util.STATE / "rice.lock", "a+") as f:
            fcntl.flock(f, fcntl.LOCK_EX)
            f.write("4242 rice.py next")
            f.flush()
            t = time.monotonic()
            with self.assertRaises(util.Refused) as e:
                util.hold_lock(wait=0.3)
            self.assertLess(time.monotonic() - t, 5)
            self.assertIn("4242 rice.py next", str(e.exception))
        util.hold_lock(wait=0.3)        # (free again)

    def test_an_edit_gives_it_back(self):
        with util.edit_settings() as cfg:
            cfg["a"] = 1
        with open(util.STATE / "rice.lock") as f:
            fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)

    def test_an_edit_inside_a_locked_command_keeps_it(self):
        util.hold_lock()
        with util.edit_settings() as cfg:
            cfg["a"] = 1
        with open(util.STATE / "rice.lock") as f, self.assertRaises(BlockingIOError):
            fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)


class Writing(Folder):
    def test_a_link_stays_a_link_and_the_mode_stays(self):
        real, link = self.t / "dotfiles.json", self.t / "link.json"
        real.write_text("{}")
        real.chmod(0o600)
        link.symlink_to(real)
        self.assertTrue(util.save_json(link, {"a": 1}))
        self.assertTrue(link.is_symlink())
        self.assertEqual(json.loads(real.read_text()), {"a": 1})
        self.assertEqual(real.stat().st_mode & 0o777, 0o600)

    def test_a_link_into_atoms_own_folder_is_replaced(self):
        repo, link = self.t / "repo", self.t / "file"
        repo.mkdir()
        (repo / "file").write_text("tracked")
        link.symlink_to(repo / "file")
        with mock.patch.object(util, "ROOT", repo):
            util.write_if_changed(link, "made")
        self.assertEqual(((repo / "file").read_text(), link.read_text(), link.is_symlink()), ("tracked", "made", False))

    def test_a_new_file_has_the_usual_mode_and_nothing_is_left_beside_it(self):
        f, other = self.t / "new.json", self.t / "other"
        other.touch()
        util.save_json(f, {})
        self.assertEqual(f.stat().st_mode, other.stat().st_mode)
        with self.assertRaises(UnicodeEncodeError):
            util.write_if_changed(f, "\ud800")
        self.assertEqual(sorted(p.name for p in self.t.iterdir()), ["config", "new.json", "other"])

    def test_a_picture_is_made_whole_or_not_at_all(self):
        out = self.t / "pics/a.jpg"
        self.assertFalse(util.make(out, "sh", "-c", 'printf half > "$1"; exit 1', "sh"))
        self.assertFalse(out.exists())
        self.assertTrue(util.make(out, "sh", "-c", 'printf whole > "$1"', "sh"))
        self.assertEqual(out.read_text(), "whole")
        self.assertEqual([p.name for p in out.parent.iterdir()], ["a.jpg"])


class Upgrades(Folder):
    def setUp(self):
        super().setUp()
        self.v = self.t / "state/state-version"
        self.enterContext(mock.patch.object(migrate, "VERSION_FILE", self.v))

    def test_a_new_install_has_nothing_to_upgrade(self):
        with mock.patch.object(migrate, "namespace_v4") as n, mock.patch.object(migrate, "colorizer_v5") as c:
            migrate.upgrade()
        self.assertEqual((n.called, c.called, self.v.read_text()), (False, False, f"{migrate.VERSION}\n"))

    def test_the_names_of_before(self):
        """7: settings.json and the saved looks in today's names, once; what they were stays beside."""
        self.v.parent.mkdir()
        self.v.write_text("5\n")
        old = '{"version": 2, "icon_theme": "breeze-dark", "desk": {"music": "off"}}'
        self.write(old)
        looks = self.t / "looks.json"
        night = '[{"name": "Night", "format": 2, "layout": [{"id": "Q", "image": "/q.jpg"}], "values": {"icon_theme": "zed"}}]'
        looks.write_text(night)
        with mock.patch.object(presets, "PRESETS", looks):
            migrate.upgrade()
            self.assertEqual(json.loads(self.settings.read_text()), {"version": 4, "icons": {"set": "breeze-dark"}, "desk": {"widgets": ["clock"]}})
            self.assertEqual((self.settings.with_name("settings.v2.json").read_text(), self.v.read_text()), (old, f"{migrate.VERSION}\n"))
            self.assertEqual([(p["format"], p["set"]) for p in json.loads(looks.read_text())], [(4, {"icons.set": "zed"})])
            self.assertEqual(looks.with_name("presets.v2.json").read_text(), night)
            self.assertFalse(migrate.names_v7())
            self.assertEqual(looks.with_name("presets.v2.json").read_text(), night)

    def test_settings_that_cant_be_read_wait(self):
        self.v.parent.mkdir()
        self.v.write_text("5\n")
        self.write(BROKEN)
        with mock.patch.object(presets, "PRESETS", self.t / "none.json"):
            migrate.upgrade()
        self.assertEqual((self.settings.read_text(), self.v.read_text()), (BROKEN, "5\n"))

    def test_an_older_state_runs_what_it_lacks(self):
        self.v.parent.mkdir()
        self.v.write_text("4\n")
        with mock.patch.object(migrate, "namespace_v4") as n, mock.patch.object(migrate, "colorizer_v5") as c:
            migrate.upgrade()
        self.assertEqual((n.called, c.called, self.v.read_text()), (False, True, f"{migrate.VERSION}\n"))


if __name__ == "__main__":
    unittest.main()
