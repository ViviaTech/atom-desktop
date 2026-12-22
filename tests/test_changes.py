"""What Atom changes outside its own folders is on record with the value it had before (atom/changes.py), so that it can
be put back."""
import json
import shutil
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from atom import apps, changes, kde, kwin, util  # noqa: E402


class Home(unittest.TestCase):
    """A throwaway home, and a kwriteconfig6 that writes there without KDE."""

    def setUp(self):
        self.home = Path(tempfile.mkdtemp(prefix="atom-changes-"))
        self.addCleanup(shutil.rmtree, self.home, ignore_errors=True)
        self.state = self.home / ".local/state/rice"
        self.ran = []
        for target, value in ((util, {"HOME": self.home, "STATE": self.state}), (kde, {"HOME": self.home}),
                              (kwin, {"HOME": self.home}), (apps, {"HOME": self.home})):
            for name, v in value.items():
                p = mock.patch.object(target, name, v)
                p.start()
                self.addCleanup(p.stop)
        p = mock.patch.object(util, "run", self.run_)
        p.start()
        self.addCleanup(p.stop)

    def run_(self, *cmd, **_kw):
        self.ran.append(cmd)
        if cmd[0] == "kwriteconfig6":
            groups, key, file, value = [], None, None, None
            it = iter(cmd[1:])
            for a in it:
                if a == "--file":
                    file = Path(next(it))
                elif a == "--group":
                    groups.append(next(it))
                elif a == "--key":
                    key = next(it)
                else:
                    value = None if a == "--delete" else kde.raw(a)
            self.config(file, kde.edit_text(self.text(file), {tuple(groups): {key: value}}))
        return mock.Mock(returncode=0, stdout="", stderr="")

    def config(self, name, text):
        f = self.home / ".config" / name
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_text(text)
        return f

    def text(self, name):
        f = self.home / ".config" / name
        return f.read_text() if f.exists() else ""

    def record(self):
        return json.loads((self.state / "changes.json").read_text())


class Keys(Home):
    def test_the_value_before_the_first_change_stays(self):
        self.config("kwinrc", "[Plugins]\nblurEnabled=true\n")
        for v in (False, True, False):
            kde.kde_set("kwinrc", {"Plugins": {"blurEnabled": v, "new": 1}})
        self.assertEqual(self.record()["keys"], {"~/.config/kwinrc": {"Plugins": {"blurEnabled": ["true", "false"],
                                                                                 "new": [None, "1"]}}})

    def test_it_is_on_record_before_it_is_changed(self):
        def stops(*_cmd, **_kw):
            raise KeyboardInterrupt
        with mock.patch.object(util, "run", stops), self.assertRaises(KeyboardInterrupt):
            kde.kde_set("kwinrc", {"A": {"b": 1}})
        self.assertEqual(self.record()["keys"]["~/.config/kwinrc"]["A"]["b"], [None, "1"])

    def test_nothing_changed_nothing_on_record(self):
        self.config("kwinrc", "[A][B]\nc=x\\ty\n")
        self.assertFalse(kde.kde_set("kwinrc", {("A", "B"): {"c": "x\ty", "gone": None}}))
        self.assertFalse((self.state / "changes.json").exists())

    def test_what_another_program_writes(self):
        self.config("kdeglobals", "[General]\nColorScheme=BreezeDark\n\n[WM]\nx=1\n")
        with changes.tracked("kdeglobals"):
            self.config("kdeglobals", "[General]\nColorScheme=Rice1\n\n[Colors:Window]\ny=2\n")
        self.assertEqual(self.record()["keys"]["~/.config/kdeglobals"],
                         {"General": {"ColorScheme": ["BreezeDark", "Rice1"]}, "WM": {"x": ["1", None]},
                          "Colors:Window": {"y": [None, "2"]}})
        self.assertEqual(self.record()["pending"], {})

    def test_an_interrupted_program_is_caught_up_with(self):
        self.config("kdeglobals", "[General]\nColorScheme=BreezeDark\n")
        with changes.edit() as d:       # (as tracked() leaves it when the process dies)
            d["pending"] = {"~/.config/kdeglobals": {"General": {"ColorScheme": "BreezeDark"}}}
        self.config("kdeglobals", "[General]\nColorScheme=Rice1\n")
        kde.kde_set("kwinrc", {"A": {"b": 1}})
        self.assertEqual(self.record()["keys"]["~/.config/kdeglobals"], {"General": {"ColorScheme": ["BreezeDark", "Rice1"]}})

    def test_another_record_in_the_middle(self):
        self.config("kdeglobals", "[General]\nColorScheme=BreezeDark\n")
        with changes.tracked("kdeglobals"):
            changes.unit("x.service", "static")
            self.config("kdeglobals", "[General]\nColorScheme=Rice1\n")
        self.assertEqual(self.record()["keys"]["~/.config/kdeglobals"], {"General": {"ColorScheme": ["BreezeDark", "Rice1"]}})

    def test_outside_the_home_nothing_is_recorded(self):
        with tempfile.TemporaryDirectory() as d:
            kde.kde_set(f"{d}/x", {"A": {"b": 1}})
        self.assertFalse((self.state / "changes.json").exists())


class Files(Home):
    MINE = "# by ~/.config/plasma-rice/rice.py\n"

    def test_a_file_of_yours_stays(self):
        f = self.config("starship.toml", "mine\n")
        self.assertFalse(changes.write(f, self.MINE, ours=(changes.OURS,)))
        self.assertEqual(f.read_text(), "mine\n")
        self.assertEqual(self.record()["kept"], ["~/.config/starship.toml"])
        f.unlink()                      # you let go of it: Atom's takes its place
        self.assertTrue(changes.write(f, self.MINE, ours=(changes.OURS,)))
        self.assertEqual((self.record()["kept"], self.record()["files"]), ([], {"~/.config/starship.toml": changes.digest(self.MINE)}))

    def test_atoms_own_is_rewritten(self):
        f = self.home / ".config/btop/btop.conf"
        for text in ("a\n", "b\n"):     # (nothing in it says whose it is: the record does)
            self.assertTrue(changes.write(f, text))
        self.assertFalse(changes.write(f, "b\n"))
        f.write_text("changed by hand\n")
        self.assertFalse(changes.write(f, "c\n"))
        self.assertEqual(f.read_text(), "changed by hand\n")

    def test_one_from_before_the_record_is_known_by_its_words(self):
        f = self.config("starship.toml", self.MINE + "old\n")
        self.assertTrue(changes.write(f, self.MINE, ours=(changes.OURS,)))


class Older(Home):
    def test_a_copy_from_before_the_record(self):
        (self.state).mkdir(parents=True)
        (self.state / "state-version").write_text("5\n")
        self.config("kwinrc", "[Plugins]\nkwin4_effect_shapecornersEnabled=true\nmineEnabled=true\n\n"
                              "[org.kde.kdecoration2]\nButtonsOnLeft=M\nButtonsOnRight=HIAX\n\n[Tiling]\npadding=4\n")
        self.config("kdeglobals", "[General]\nColorScheme=RiceAbc\nfont=Inter\n\n[Colors:Window]\nx=1\n\n[Icons]\nTheme=Papirus-Rice\n")
        changes.packages(["some-package"])
        d = self.record()
        self.assertEqual(d["keys"]["~/.config/kwinrc"]["org.kde.kdecoration2"], {"ButtonsOnLeft": [None, "M"]})
        self.assertNotIn("Tiling", d["keys"]["~/.config/kwinrc"])
        self.assertNotIn("mineEnabled", d["keys"]["~/.config/kwinrc"].get("Plugins", {}))
        self.assertEqual(d["keys"]["~/.config/kdeglobals"], {
            "General": {"ColorScheme": [None, "RiceAbc"]}, "Colors:Window": {"x": [None, "1"]},
            "Icons": {"Theme": [None, "Papirus-Rice"]}})
        self.assertTrue(d["adopted"])

    def test_a_new_copy_starts_empty(self):
        self.config("kwinrc", "[org.kde.kdecoration2]\nButtonsOnLeft=M\n")
        changes.packages(["some-package"])
        self.assertEqual(self.record()["keys"], {})


class EditText(unittest.TestCase):
    def test_keys_go_come_and_change(self):
        text = "top=1\n\n[A]\nx=1\ny=2\n\n[A][B]\nz=3\n\n[C]\nk=v\n"
        self.assertEqual(kde.edit_text(text, {("A",): {"x": None, "n": "5"}, ("A", "B"): {"z": None}, ("C",): {"k": "w"},
                                              ("D",): {"q": "1", "r": None}, ("E",): {"s": None}}),
                         "top=1\n\n[A]\ny=2\nn=5\n\n[C]\nk=w\n\n[D]\nq=1\n")

    def test_the_rest_stays_as_it_is(self):
        text = "[A]\n# a note\nx[$e]=$HOME\nx=1\n"
        self.assertEqual(kde.edit_text(text, {("A",): {"x": "2"}}), "[A]\n# a note\nx[$e]=$HOME\nx=2\n")
        self.assertEqual(kde.edit_text(text, {("Z",): {"x": None}}), text)

    def test_nothing_left(self):
        self.assertEqual(kde.edit_text("[A]\nx=1\n", {("A",): {"x": None}}), "")


if __name__ == "__main__":
    unittest.main()
