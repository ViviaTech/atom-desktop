"""Atom goes and KDE's desktop comes back (atom/uninstall.py): the settings nobody touched since get their value from before,
the layout loses Atom's bars and gets KDE's panel, files somebody changed stay, --dry-run changes nothing. All of it in
a throwaway home, without a session; tools/nested/test-install.sh does it in a running one."""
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
sys.path[:0] = [str(ROOT), str(ROOT / "tests")]

import test_updater  # noqa: E402
from atom import changes, kde, uninstall  # noqa: E402
from modules.claude import claude_hooks  # noqa: E402

KDEGLOBALS = "~/.config/kdeglobals"
LAYOUT = """[Containments][1]
lastScreen=0
plugin=org.kde.plasma.folder

[Containments][1][Applets][30]
plugin=com.viviatech.desk

[Containments][1][Applets][31]
plugin=org.kde.plasma.notes

[Containments][5]
lastScreen=0
location=4
plugin=com.viviatech.bar

[Containments][5][Applets][6]
plugin=com.viviatech.glimpse

[Containments][5][Applets][6][Configuration][General]
launchers=applications:a.desktop,applications:b.desktop

[Containments][5][General]
AppletOrder=6
"""
PANEL = {"0": {"id": 5, "view": {"PlasmaViews][Panel 5": {"floating": "1"}}, "groups": {
    "Containments][5": {"lastScreen": "0", "location": "4", "plugin": "org.kde.panel"},
    "Containments][5][Applets][7": {"plugin": "org.kde.plasma.systemtray", "SystrayContainmentId": "8"},
    "Containments][5][Applets][7][Applets][30": {"plugin": "org.kde.plasma.volume"},
    "Containments][5][General": {"AppletOrder": "7"}}}}


def groups(text):
    with tempfile.NamedTemporaryFile("w") as f:
        f.write(text)
        f.flush()
        return kde.kde_read(f.name)


class Settings(unittest.TestCase):
    def test_only_what_nobody_changed_since(self):
        rec = {"A": {"same": ["1", "2"], "new": [None, "2"], "theirs": ["1", "2"], "gone": ["1", "2"], "back": ["1", "2"]}}
        self.assertEqual(uninstall.put_back("~/.config/x", rec, {("A",): {"same": "2", "new": "2", "theirs": "3", "back": "1"}}),
                         ({("A",): {"same": "1", "new": None}}, ["theirs", "gone"]))

    def test_a_colour_scheme_goes_or_stays_as_one(self):
        rec = {"General": {"ColorScheme": ["BreezeDark", "RiceA"]}, "Colors:View": {"x": ["1", "2"]}, "WM": {"y": [None, "2"]}}
        now = {("General",): {"ColorScheme": "RiceB"}, ("Colors:View",): {"x": "9"}, ("WM",): {"y": "9"}}
        self.assertEqual(uninstall.put_back(KDEGLOBALS, rec, now), (
            {("General",): {"ColorScheme": "BreezeDark"}, ("Colors:View",): {"x": "1"}, ("WM",): {"y": None}}, []))
        now[("General",)] = {"ColorScheme": "Mine"}
        self.assertEqual(uninstall.put_back(KDEGLOBALS, rec, now), ({}, ["ColorScheme"]))

    def test_never_back_to_one_of_atoms_own(self):
        rec = {"General": {"ColorScheme": ["RiceA", "RiceB"]}, "Icons": {"Theme": ["Papirus-Rice", "Papirus-Rice"]}}
        now = {("General",): {"ColorScheme": "RiceB"}, ("Icons",): {"Theme": "Papirus-Rice"}}
        self.assertEqual(uninstall.put_back(KDEGLOBALS, rec, now)[0], {("General",): {"ColorScheme": None}, ("Icons",): {"Theme": None}})


class Taskbar(unittest.TestCase):
    def go(self, layout=LAYOUT, panels=PANEL, views="[PlasmaViews][Panel 5]\nfloating=0\n"):
        return uninstall.without_atom(groups(layout), groups(views), panels, set(), ["org.kde.plasma.kickoff", "org.kde.plasma.icontasks"])

    def test_kdes_panel_is_back_as_it_was(self):
        layout, views, said = self.go(LAYOUT.replace("[30]", "[29]"))
        self.assertEqual(said, ["KDE's panel as it was"])
        self.assertNotIn("com.viviatech", kde.kde_dump(layout))
        self.assertEqual(layout[("Containments", "5")]["plugin"], "org.kde.panel")
        self.assertEqual(layout[("Containments", "5", "Applets", "7")], {"plugin": "org.kde.plasma.systemtray"})
        self.assertIn(("Containments", "1", "Applets", "31"), layout)
        self.assertEqual(views, {("PlasmaViews", "Panel 5"): {"floating": "1"}})

    def test_with_new_numbers_where_its_own_are_taken(self):
        layout, views, _ = self.go(LAYOUT.replace("[31]", "[7]"))
        self.assertEqual(layout[("Containments", "1", "Applets", "7")]["plugin"], "org.kde.plasma.notes")
        self.assertEqual({g[1:]: ks.get("plugin") for g, ks in layout.items() if g[1] == "31"},
                         {("31",): "org.kde.panel", ("31", "Applets", "32"): "org.kde.plasma.systemtray",
                          ("31", "Applets", "32", "Applets", "33"): "org.kde.plasma.volume", ("31", "General"): None})
        self.assertEqual(layout[("Containments", "31", "General")]["AppletOrder"], "32")
        self.assertEqual(list(views), [("PlasmaViews", "Panel 31")])

    def test_the_standard_one_when_none_is_known(self):
        layout, views, said = self.go(panels={})
        self.assertEqual(said, ["KDE's standard panel with your pinned apps"])
        self.assertEqual(layout[("Containments", "32", "Applets", "34", "Configuration", "General")]["launchers"],
                         "applications:a.desktop,applications:b.desktop")
        self.assertIn(("PlasmaViews", "Panel 32", "Defaults"), views)

    def test_a_panel_of_theirs_only_loses_atoms_widgets(self):
        mine = LAYOUT.replace("com.viviatech.bar", "org.kde.panel").replace("AppletOrder=6", "AppletOrder=6;9") \
            + "\n[Containments][5][Applets][9]\nplugin=org.kde.plasma.digitalclock\n"
        layout, views, said = self.go(mine)
        self.assertEqual(said, [])
        self.assertEqual(layout[("Containments", "5", "General")]["AppletOrder"], "9")
        self.assertEqual(views, {("PlasmaViews", "Panel 5"): {"floating": "0"}})

    def test_nothing_to_do_again(self):
        once = self.go()
        self.assertEqual(self.go(kde.kde_dump(once[0]), views=kde.kde_dump(once[1])), (once[0], once[1], []))


class ByHand(unittest.TestCase):
    def test_only_what_is_there(self):
        with tempfile.TemporaryDirectory() as d:
            root, rec = Path(d), {"packages": ["klassy", "atoms-own"]}
            (root / "boot").mkdir()
            self.assertEqual([c for c, _ in uninstall.by_hand(rec, root, ["atoms-own"])], ["sudo pacman -R atoms-own", "sudo pacman -Rs klassy"])
            for f in ("usr/share/plymouth/themes/rice/x", "usr/share/plymouth/themes/bgrt/x", "boot/limine-rice.png"):
                (root / f).parent.mkdir(parents=True, exist_ok=True)
                (root / f).touch()
            (root / "etc/plymouth").mkdir(parents=True)
            (root / "etc/plymouth/plymouthd.conf").write_text("[Daemon]\nTheme=rice\n")
            splash, menu = [c for c, _ in uninstall.by_hand({"packages": []}, root)]
            self.assertEqual(splash, "sudo plymouth-set-default-theme bgrt && sudo mkinitcpio -P && sudo rm -rf /usr/share/plymouth/themes/rice")
            self.assertIn("sed -i", menu)


class ClaudesHooks(unittest.TestCase):
    def test_only_atoms_go(self):
        theirs = {"model": "x", "statusLine": {"command": "mine.sh"},
                  "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "mine.sh"}]}]}}
        text = claude_hooks.plan(json.dumps(theirs))[0]
        self.assertEqual(json.loads(claude_hooks.without(text)[0]), theirs)
        self.assertEqual(claude_hooks.without(json.dumps(theirs)), (None, []))
        self.assertEqual(claude_hooks.without(claude_hooks.plan("")[0])[0], "{}\n")


class Whole(unittest.TestCase):
    """The command itself, in a home where Atom's files are. systemctl and the rest are stand-ins that do nothing: this
    must never reach the session the tests run in."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="atom-uninstall-"))
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)
        self.home, bin_ = self.tmp / "home", self.tmp / "bin"
        self.dest, self.state = self.home / ".config/plasma-rice", self.home / ".local/state/rice"
        test_updater.Releases.copy_tree(self.dest)
        for d in (bin_, self.tmp / "run", self.state):
            d.mkdir(parents=True)
        for name in ("systemctl", "pgrep", "pacman", "qdbus6", "kquitapp6", "code"):
            (bin_ / name).write_text("#!/bin/sh\nexit 1\n")
            (bin_ / name).chmod(0o755)
        self.env = {"HOME": str(self.home), "PATH": f"{bin_}:/usr/bin", "XDG_RUNTIME_DIR": str(self.tmp / "run"), "LANG": "C.UTF-8",
                    "DBUS_SESSION_BUS_ADDRESS": f"unix:path={self.tmp}/none", "PYTHONDONTWRITEBYTECODE": "1"}
        rec = {k: {} for k in ("keys", "files", "texts", "links", "units", "panels", "pending")} | {"kept": [], "packages": []}
        rec["keys"] = {KDEGLOBALS: {"KDE": {"widgetStyle": ["Breeze", "Darkly"]}}, "~/.config/klassy/klassyrc": {"A": {"b": [None, "1"]}}}
        rec["panels"] = PANEL
        for name, text in {"kdeglobals": "[KDE]\nwidgetStyle=Darkly\nmine=1\n", "klassy/klassyrc": "[A]\nb=1\n",
                           "plasma-org.kde.plasma.desktop-appletsrc": LAYOUT, "plasmashellrc": "",
                           "kglobalshortcutsrc": "[atom_desktop]\n_k_friendly_name=Atom Desktop\nnotifications=Meta+N,Meta+N,Notifications\n\n"
                                                 "[kwin]\nOverview=Meta+W,Meta+W,Toggle Overview\n", "btop/btop.conf": "as atom wrote it\n",
                           "starship.toml": "atom's, with a line of theirs\n", "MangoHud/MangoHud.conf": "theirs\n"}.items():
            self.write(name, text)
        rec["files"] = {"~/.config/btop/btop.conf": changes.digest("as atom wrote it\n"), "~/.config/starship.toml": changes.digest("atom's\n")}
        for link, to in ((".local/share/plasma/plasmoids/com.viviatech.bar", self.dest / "plasmoids/com.viviatech.bar"),
                         (".local/bin/atom", self.dest / "bin/atom"), (".local/bin/theirs", "/usr/bin/true")):
            (self.home / link).parent.mkdir(parents=True, exist_ok=True)
            (self.home / link).symlink_to(to)
        rec["links"] = {"~/.local/bin/atom": "/usr/bin/env"}
        self.write("atom-plasma/settings.json", "{}\n")
        self.write("atom-plasma/settings.last-good.json", "{}\n")
        (self.home / "Pictures/Wallpapers").mkdir(parents=True)
        (self.home / "Pictures/Wallpapers/a.jpg").write_text("a picture")
        (self.state / "changes.json").write_text(json.dumps(rec))

    def write(self, name, text):
        f = self.home / ".config" / name
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_text(text)

    def read(self, name):
        f = self.home / ".config" / name
        return f.read_text() if f.exists() else None

    def rice(self, *args):
        return subprocess.run([sys.executable, str(self.dest / "rice.py"), "uninstall", *args], env=self.env, capture_output=True,
                              text=True, timeout=120, start_new_session=True, stdin=subprocess.DEVNULL)

    def everything(self):
        out = {}
        for d, dirs, names in os.walk(self.home):
            for n in names + dirs:
                p = Path(d) / n
                if p.is_symlink():
                    out[str(p)] = os.readlink(p)
                elif p.is_file() and p.suffix not in (".log", ".lock"):
                    out[str(p)] = p.read_bytes()
        return out

    def test_it_says_everything_and_changes_nothing_until_told(self):
        was = self.everything()
        r = self.rice("--dry-run", "--purge")
        for words in ("widgetStyle", "KDE's panel as it was", "~/.config/btop/btop.conf", "starship.toml (changed since)", "~/.config/atom-plasma: deleted"):
            self.assertIn(words, r.stdout, r.stderr)
        no = self.rice()
        self.assertEqual((r.returncode, no.returncode), (0, 1), r.stderr + no.stderr)
        self.assertIn("Nothing was changed", no.stdout)
        self.assertEqual(self.rice("--force").returncode, 2)
        now = self.everything()
        self.assertEqual([k for k in {**was, **now} if was.get(k) != now.get(k)], [])

    def test_it_all_goes_back(self):
        r = self.rice("--yes")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.read("kdeglobals"), "[KDE]\nwidgetStyle=Breeze\nmine=1\n")
        self.assertEqual([self.read(f) for f in ("klassy/klassyrc", "btop/btop.conf", "MangoHud/MangoHud.conf")], [None, None, "theirs\n"])
        self.assertIn("a line of theirs", self.read("starship.toml"))
        self.assertEqual(self.read("kglobalshortcutsrc").strip(), "[kwin]\nOverview=Meta+W,Meta+W,Toggle Overview")
        self.assertIn("org.kde.panel", self.read("plasma-org.kde.plasma.desktop-appletsrc"))
        links = {f.name: os.readlink(f) for f in (self.home / ".local/bin").iterdir()}
        self.assertEqual(links, {"atom": "/usr/bin/env", "theirs": "/usr/bin/true"})
        self.assertFalse((self.home / ".local/share/plasma").exists())
        self.assertFalse((self.state / "changes.json").exists())
        # (not a release's checkout: it isn't Atom's to delete)
        self.assertTrue((self.dest / "rice.py").exists() and self.read("atom-plasma/settings.json"))
        self.assertIn("isn't installed", self.rice("--yes").stdout)

    def test_purge_takes_the_settings_and_no_picture(self):
        r = self.rice("--yes", "--purge")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertFalse(self.state.exists() or (self.home / ".config/atom-plasma").exists())
        self.assertTrue((self.home / "Pictures/Wallpapers/a.jpg").exists())


class OwnCopy(unittest.TestCase):
    def test_only_the_installers_own_as_it_came_goes(self):
        for root, mode, why, status, stays in ((True, "managed", [], "", False), (True, "managed", ["2 changed files"], "", True),
                                               (True, "managed", [], "?? mine.py", True), (True, "developer", [], "", True),
                                               (False, "managed", [], "", True)):
            with mock.patch.multiple(uninstall.updater, mode=lambda m=mode: m, custom_reasons=lambda w=why: list(w),
                                     is_checkout=lambda: True, out=lambda *_a, s=status: s), \
                    mock.patch.object(uninstall.install, "CANONICAL", uninstall.ROOT if root else Path("/elsewhere")):
                self.assertEqual(bool(uninstall.own_copy()), stays, (root, mode, why, status))


if __name__ == "__main__":
    unittest.main()
