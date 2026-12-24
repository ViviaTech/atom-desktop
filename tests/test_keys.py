"""Atom's keys (atom/keys.py), over a stand-in for KDE's shortcut service: nothing here touches a real key."""
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from atom import bar, keys, util  # noqa: E402
from atom.keys import code_of, text  # noqa: E402

LAUNCHER = ("plasmashell", "activate application launcher")
STATUS = ("plasmashell", "activate widget 7")
OVERVIEW = ("kwin", "Overview")


class Service:
    def __init__(self):
        self.keys = {LAUNCHER: ["Alt+F1", "Meta"], STATUS: ["Meta+V"], OVERVIEW: ["Meta+W"], ("ksmserver", "Log Out"): ["Ctrl+Alt+Del"],
                     ("atom_desktop", "control-center"): ["Meta+S"], ("atom_desktop", "notifications"): ["Meta+N"],
                     ("atom_desktop", "calendar"): [], ("net.local.rice-wall-next.desktop", "_launch"): ["Meta+Alt+N"]}
        self.keys = {k: [code_of(c) for c in v] for k, v in self.keys.items()}
        self.ran, self.learns = [], True

    def known(self, who): return tuple(who) in self.keys
    def codes(self, who): return list(self.keys.get(tuple(who), []))
    def set(self, who, codes): self.keys[tuple(who)] = list(codes)
    def holders(self, code): return [(w, "Overview" if w == OVERVIEW else w[1], w[0]) for w, c in self.keys.items() if code in c]
    def run(self, who): self.ran.append(tuple(who))

    def register(self, who, name):
        if self.learns:
            self.keys.setdefault(tuple(who), [])


class Keys(unittest.TestCase):
    def setUp(self):
        self.s, t = Service(), tempfile.TemporaryDirectory()
        self.addCleanup(t.cleanup)
        self.apps, self.rc = Path(t.name) / "applications", Path(t.name) / "kglobalshortcutsrc"
        self.apps.mkdir()
        self.shell = []
        bars = [{"kind": "atom", "screen": 0, "id": 1, "widgets": [{"id": 9, "type": "com.viviatech.status"}, {"id": 7, "type": "com.viviatech.status"}]}]

        def shell(js):          # (what the widget would tell KDE)
            self.shell.append(js)
            self.s.keys[STATUS] = [c for c in [code_of(js.split('globalShortcut = "')[1].split('"')[0])] if c]
        for p in (mock.patch.object(keys, "APPS", self.apps), mock.patch.object(keys, "RC", self.rc), mock.patch.object(bar, "bars", lambda: bars),
                  mock.patch.object(bar, "_shell", shell), mock.patch.object(util, "run"), mock.patch.object(keys.modules, "discover", lambda *a, **k: []),
                  mock.patch("atom.caps.feature", lambda *a: True)):
            p.start()
            self.addCleanup(p.stop)

    def row(self, i): return next(r for r in keys.listed(self.s, {}) if r["id"] == i)
    def give(self, i, words, **k): return keys.give(i, code_of(words), service=self.s, cfg={}, **k)

    def test_words_and_numbers(self):
        for w in ("Meta+Shift+W", "Ctrl+Alt+Del", "Meta", "F5", "Alt+Space", "Meta++", "Meta+Ç", "Volume Up"):
            self.assertEqual(text(code_of(w)), w)
        self.assertEqual(code_of("super+n"), code_of("Meta+N"))
        self.assertEqual((code_of("Hyper+N"), code_of("Meta+Nope")), (None, None))

    def test_what_cannot_be_a_key(self):
        self.assertEqual([w for w in ("Meta", "F9", "Print", "Meta+G", "Volume Up", "Ctrl+Left") if keys.usable(code_of(w))], [])
        self.assertTrue(all(keys.usable(code_of(w)) for w in ("G", "Shift+G", "Left", "Return", "Space", "Del")))
        self.assertTrue(keys.usable(0x01000020))                # (Shift, alone)

    def test_the_list(self):
        self.assertEqual(self.row("launcher")["text"], ["Meta", "Alt+F1"])          # (its own order, not KDE's)
        self.assertFalse(self.row("launcher")["changed"])
        self.assertEqual((self.row("clipboard")["text"], self.row("calendar")["changed"]), (["Meta+V"], True))      # (the widget with the key)

    def test_a_new_key(self):
        self.assertEqual(self.give("control", "Meta+G"), {"ok": True})
        self.assertEqual((self.row("control")["text"], self.row("control")["changed"]), (["Meta+G"], True))

    def test_a_second_key_stays(self):
        self.give("launcher", "Meta+G")
        self.assertEqual(self.row("launcher")["text"], ["Meta+G", "Alt+F1"])
        self.give("launcher", "Meta+H")
        self.assertEqual(self.row("launcher")["text"], ["Meta+H", "Alt+F1"])

    def test_a_key_in_use_is_asked_for(self):
        self.assertEqual(self.give("control", "Meta+W"), {"ok": False, "holders": ["Overview (kwin)"]})
        self.assertEqual(self.give("control", "Meta+N"), {"ok": False, "holders": ["Notifications"]})
        self.assertEqual(self.row("control")["text"], ["Meta+S"])
        self.assertEqual(self.give("control", "Meta+W", take=True), {"ok": True})
        self.assertEqual((self.row("control")["text"], self.s.keys[OVERVIEW]), (["Meta+W"], []))

    def test_a_widget_keeps_its_key_itself(self):
        self.give("clipboard", "Meta+G")
        self.assertIn("widgetById(7)", self.shell[-1])
        self.assertEqual(self.row("clipboard")["text"], ["Meta+G"])
        self.assertEqual(self.give("control", "Meta+G", take=True), {"ok": True})       # (taken from it the same way)
        self.assertEqual((self.row("clipboard")["text"], self.row("control")["text"]), ([], ["Meta+G"]))

    def test_none(self):
        keys.give("launcher", 0, service=self.s, cfg={})
        self.assertEqual(self.row("launcher")["codes"], [])

    def test_its_own_again(self):
        self.give("control", "Meta+G")
        self.assertEqual(keys.reset("control", self.s, {}), {"ok": True, "kept": []})
        self.assertEqual(self.row("control")["text"], ["Meta+S"])
        self.s.keys[("other", "x")] = [code_of("Meta+C")]
        got = keys.reset("calendar", self.s, {})
        self.assertEqual((got["ok"], got["kept"]), (False, [("Calendar", "Meta+C", "x (other)")]))

    def test_all_of_them_even_swapped(self):
        for i, k in (("control", "Meta+N"), ("notifications", "Meta+S")):
            self.give(i, k, take=True)
        self.assertTrue(keys.reset(None, self.s, {})["ok"])
        self.assertEqual([self.row(i)["text"] for i in ("control", "notifications", "calendar", "launcher")],
                         [["Meta+S"], ["Meta+N"], ["Meta+C"], ["Meta", "Alt+F1"]])

    def app(self, i, wants, atoms=True):
        (self.apps / i).write_text(f"[Desktop Entry]\nName=Talk\nExec=x\n{'X-AtomPlasma=true' if atoms else ''}\n")
        with self.rc.open("a") as f:
            f.write(f"[services][{i}]\n_launch={wants}\n\n")

    def test_new_applications_work_without_a_new_login(self):
        self.app("net.local.rice-tiling.desktop", "Meta+Alt+T")
        self.app("talk.desktop", "Meta+N")                      # (taken: it gets none)
        self.app("theirs.desktop", "Meta+T", atoms=False)
        self.assertTrue(self.row("tiling")["waits"])
        self.assertEqual(keys.wake(self.s), ["net.local.rice-tiling.desktop", "talk.desktop"])
        self.assertEqual((self.row("tiling")["text"], self.row("tiling")["waits"]), (["Meta+Alt+T"], False))
        self.assertEqual((self.row("talk")["name"], self.row("talk")["codes"], self.row("talk")["group"]), ("Talk", [], "Modules"))
        self.assertEqual(keys.wake(self.s), [])

    def test_an_older_service_that_does_not_learn(self):
        self.s.learns = False
        self.app("net.local.rice-tiling.desktop", "Meta+Alt+T")
        self.assertEqual(keys.wake(self.s), [])
        self.assertEqual((self.row("tiling")["text"], self.row("tiling")["waits"]), (["Meta+Alt+T"], True))
        self.assertIn("log in again", self.give("tiling", "Meta+G")["why"])

    def test_do_it_now(self):
        keys.run("control", self.s, {})
        keys.run("theme", self.s, {})                           # (KDE hears of it first)
        self.assertEqual(self.s.ran, [("atom_desktop", "control-center"), ("net.local.rice-wallpapers.desktop", "_launch")])


if __name__ == "__main__":
    unittest.main()
