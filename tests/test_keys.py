"""Atom's keys (atom/keys.py), over a stand-in for KDE's shortcut service: nothing here touches a real key."""
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from atom import keys, util  # noqa: E402
from atom.keys import code_of, text  # noqa: E402

LAUNCHER = ("plasmashell", "activate application launcher")
CLIPBOARD = ("atom_desktop", "clipboard")
OVERVIEW = ("kwin", "Overview")
SWITCHER, BACK = ("kwin", "Walk Through Windows"), ("kwin", "Walk Through Windows (Reverse)")


class Service:
    def __init__(self):
        self.keys = {LAUNCHER: ["Alt+F1", "Meta"], CLIPBOARD: ["Meta+V"], OVERVIEW: ["Meta+W"], ("ksmserver", "Log Out"): ["Ctrl+Alt+Del"],
                     ("atom_desktop", "control-center"): ["Meta+S"], ("atom_desktop", "notifications"): ["Meta+N"],
                     SWITCHER: ["Alt+Tab", "Meta+Tab"], BACK: ["Alt+Shift+Tab", "Meta+Shift+Tab"], ("atom_desktop", "calendar"): [], ("net.local.rice-wall-next.desktop", "_launch"): ["Meta+Alt+N"]}
        self.keys = {k: [code_of(c) for c in v] for k, v in self.keys.items()}
        self.ran, self.learns, self.first = [], True, {}

    def known(self, who): return tuple(who) in self.keys
    def codes(self, who): return list(self.keys.get(tuple(who), []))
    def at_first(self, who): return self.first.get(tuple(who), [])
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
        for p in (mock.patch.object(keys, "APPS", self.apps), mock.patch.object(keys, "RC", self.rc), mock.patch.object(util, "run"),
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
        self.assertEqual((self.row("clipboard")["text"], self.row("calendar")["changed"]), (["Meta+V"], True))

    def test_the_panels_are_what_the_add_ons_bring(self):
        there = lambda cfg: {r["id"]: r for r in keys.listed(self.s, {"version": 5, "modules": cfg})}
        got = there({"claude": {"mode": "on"}, "room": {"mode": "off"}})
        self.assertEqual([i for i, r in got.items() if r["group"] == "Everywhere"],
                         ["launcher", "search", "control", "notifications", "calendar", "clipboard", "stats", "settings", "power"])
        self.assertEqual((got["claude"]["group"], got["claude"]["name"], got["claude"]["own"]), ("Modules", "Claude", [code_of("Meta+U")]))
        self.assertNotIn("room", got)
        self.assertFalse({"traymenu", "welcome", "quick"} & set(got))               # (something else opens those)
        self.assertNotIn("claude", there({"claude": {"mode": "off"}}))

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

    def test_the_way_back_follows_the_switchers_key(self):
        self.assertFalse(self.row("switcher")["changed"])
        self.give("switcher", "Ctrl+Tab")
        self.assertEqual(self.row("switcher")["text"], ["Ctrl+Tab", "Meta+Tab"])
        self.assertEqual([text(c) for c in self.s.keys[BACK]], ["Ctrl+Shift+Tab", "Meta+Shift+Tab"])
        self.s.keys[("other", "x")] = [code_of("Meta+Shift+G")]
        self.give("switcher", "Meta+G")                         # (what somebody else has with Shift stays theirs)
        self.assertEqual(([text(c) for c in self.s.keys[BACK]], self.s.keys[("other", "x")]), (["Meta+Shift+Tab"], [code_of("Meta+Shift+G")]))
        self.assertTrue(keys.reset("switcher", self.s, {})["ok"])
        self.assertEqual([text(c) for c in self.s.keys[BACK]], ["Alt+Shift+Tab", "Meta+Shift+Tab"])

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

    def test_cli_prints_key_name_not_numeric_code_on_conflict(self):
        import contextlib, io
        out = io.StringIO()
        code = code_of("Meta+W")
        with mock.patch.object(keys, "Service", lambda: self.s), contextlib.redirect_stdout(out):
            rc = keys.cli(["set", "control", str(code)])
        self.assertEqual(rc, 1)
        self.assertIn("Meta+W", out.getvalue())
        self.assertNotIn(str(code), out.getvalue())


class First(unittest.TestCase):
    """What a panel gets on a first run (keys.give_first())."""
    CFG = {"version": 5, "modules": {i: {"mode": "on" if i == "claude" else "off"} for i in ("claude", "gemini", "room", "gamekeeper")}}

    def give(self, *held, at_first="Meta+V"):
        """`held`: (who, key). What's given."""
        self.s = Service()
        self.s.keys = {}
        for who, k in held:
            self.s.keys.setdefault(who, []).append(code_of(k))
        self.s.first = {keys.CLIPBOARD: [code_of(at_first)]}
        with mock.patch.object(keys.changes, "keys") as self.noted:
            return keys.give_first(self.s, self.CFG)

    def test_what_they_ask_for(self):
        self.assertEqual(self.give(), ["Meta+S", "Meta+N", "Meta+C", "Meta+V", "Meta+U"])
        self.assertEqual(self.s.keys[("atom_desktop", "control-center")], [code_of("Meta+S")])
        self.noted.assert_not_called()

    def test_from_the_clipboard_list(self):
        self.assertIn("Meta+V", self.give((keys.CLIPBOARD, "Meta+V")))
        self.assertEqual((self.s.keys[keys.CLIPBOARD], self.s.keys[CLIPBOARD]), ([], [code_of("Meta+V")]))
        ((_, noted), _) = self.noted.call_args
        self.assertEqual(noted[("plasmashell",)]["show-on-mouse-pos"][0].split(",")[0], "Meta+V")       # (to give it back)

    def test_never_from_you(self):
        given = self.give((("kwin", "Mine"), "Meta+S"), (keys.CLIPBOARD, "Meta+V"), (("atom_desktop", "calendar"), "Meta+D"), at_first="Meta+B")
        self.assertEqual(given, ["Meta+N", "Meta+U"])                   # (the clipboard list's was set by hand)
        self.assertEqual(self.s.keys[("kwin", "Mine")], [code_of("Meta+S")])
        self.assertEqual(self.s.keys[("atom_desktop", "calendar")], [code_of("Meta+D")])


if __name__ == "__main__":
    unittest.main()
