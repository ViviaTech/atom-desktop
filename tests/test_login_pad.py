"""Signing in with a controller on KDE's login screen (bin/login-pad.py): its keyboard without the window and the devices, the
root step that installs it (atom/boot.py), on a root of the test's, and when it and bin/pad.py let go of the controllers
(atom/pads.py). The whole of it, against KDE's own login screen: tools/nested/test-login-pad.sh."""
import contextlib
import importlib.util
import io
import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
from atom import boot, doctor, pads, uninstall, util         # noqa: E402

spec = importlib.util.spec_from_file_location("login_pad", ROOT / "bin/login-pad.py")
login = importlib.util.module_from_spec(spec)
spec.loader.exec_module(login)

SHIFT, ALTGR, ENTER = 42, 100, 28


def tap(code, *around):
    return [(c, 1) for c in around] + [(code, 1), (code, 0)] + [(c, 0) for c in reversed(around)]


class Board(unittest.TestCase):
    def board(self, layout="us"):
        return login.Board(login.Keymap(layout))

    def key(self, b, ch, level=0):
        return next(k for row in b.rows for k in row if k["t"] == "char" and k["l"][level] == ch)

    def test_shift_once_then_locked(self):
        b = self.board()
        b.act({"t": "shift"})
        self.assertEqual(b.act(self.key(b, "a")), tap(30, SHIFT))
        self.assertEqual(b.act(self.key(b, "a")), tap(30))                  # (spent)
        b.act({"t": "shift"})
        b.act({"t": "shift"})
        self.assertEqual([b.act(self.key(b, "a")), b.act(self.key(b, "1"))], [tap(30, SHIFT), tap(2)])    # (capitals: not "!")
        self.assertEqual([k["s"] for k in b.faces()[2]][:3], ["A", "S", "D"])
        b.act({"t": "shift"})
        self.assertEqual(b.act(self.key(b, "a")), tap(30))

    def test_altgr_where_the_layout_has_it(self):
        us, pt = self.board(), self.board("pt")
        self.assertNotIn("altgr", [k["t"] for row in us.rows for k in row])
        us.act({"t": "altgr"})                                              # (RT is pressed anyway)
        self.assertEqual(us.act(self.key(us, "2")), tap(3))
        pt.act({"t": "altgr"})
        self.assertEqual(pt.act(self.key(pt, "2")), tap(3, ALTGR))          # @

    def test_a_dead_key_counts_with_its_letter(self):
        b = self.board("pt")
        dead = self.key(b, "~")
        self.assertTrue(dead["dead"][0])
        self.assertEqual((b.act(dead), b.typed), (tap(dead["code"]), 0))
        b.act(self.key(b, "a"))
        self.assertEqual(b.typed, 1)

    def test_enter_never_with_nothing_typed(self):
        b = self.board()
        enter, delete = {"t": "enter"}, {"t": "del"}
        self.assertEqual(b.act(enter), [])
        b.act(self.key(b, "a"))
        self.assertEqual(b.act(delete), tap(14))
        self.assertEqual(b.act(enter), [])                                  # (deleted again)
        b.act(self.key(b, "a"))
        self.assertEqual(b.act(enter), tap(ENTER))
        self.assertEqual(b.act(enter), [])                                  # (wrong: it's typed again)

    def test_the_focus_walks_every_key(self):
        for layout in ("us", "pt", "de", "fr"):
            b, seen = self.board(layout), set()
            for r in range(len(b.rows)):
                b.move(0, -9) if not r else b.move(0, 1)
                for _ in b.rows[r]:
                    seen.add((b.r, b.c))
                    b.move(1, 0)
            self.assertEqual(seen, {(r, c) for r, row in enumerate(b.rows) for c in range(len(row))}, layout)
            for row in b.rows:
                self.assertLessEqual(sum(k["w"] for k in row), login.COLS, layout)
            for r, c in seen:                                               # (up and down never leaves it)
                b.r, b.c = r, c
                b.move(0, 1), b.move(0, 1), b.move(0, -1)
                self.assertLess(b.c, len(b.rows[b.r]))

    def test_every_press_ends_and_is_a_key_it_has(self):
        """No key is ever left down, and the virtual keyboard has each one: not the power and sleep keys."""
        for layout in ("us", "pt", "fr"):
            b = self.board(layout)
            b.typed = 1
            for mods in ((), ("shift",), ("altgr",), ("shift", "shift", "altgr")):
                for key in [k for row in b.rows for k in row]:
                    b.shift, b.altgr = 0, False
                    for m in mods:
                        b.act({"t": m})
                    down = []
                    for code, value in b.act(key) or []:
                        self.assertIn(code, login.KEYS)
                        down.append(code) if value else down.remove(code)
                    self.assertEqual(down, [])
        self.assertFalse({116, 142, 143, 205} & set(login.KEYS))


class Installed(unittest.TestCase):
    """The root step on another root: the commands themselves, run as this user."""

    def setUp(self):
        t = tempfile.TemporaryDirectory()
        self.addCleanup(t.cleanup)
        self.root, self.stage = Path(t.name) / "root", Path(t.name) / "stage"
        self.root.mkdir()

    def do(self, remove=False):
        boot.stage_login_keyboard(self.stage)
        old = os.umask(0o077)                   # (sudo keeps a strict one: the login screen's user must read it all the same)
        try:
            for cmd in boot.login_keyboard_steps(remove, root=self.root, stage=self.stage):
                subprocess.run(cmd, check=True)
        finally:
            os.umask(old)

    def there(self):
        return sorted(str(p.relative_to(self.root)) for p in self.root.rglob("*") if not p.is_dir())

    def test_there_then_gone(self):
        other = self.root / "usr/local/lib/atom-plasma/greeter-sync"
        other.parent.mkdir(parents=True)
        other.touch()
        self.assertIsNone(boot.login_keyboard_state(self.root))
        self.do()
        lib, units = "usr/local/lib/atom-plasma/login", "etc/systemd/user"
        self.assertEqual(self.there(), sorted([
            f"{units}/atom-plasma-login-pad.service", f"{units}/plasma-login-wayland.target.wants/atom-plasma-login-pad.service",
            f"{lib}/atom/__init__.py", f"{lib}/atom/pads.py", f"{lib}/bin/login-pad.py", f"{lib}/qml/AtomLogin/Keyboard.qml",
            "usr/local/lib/atom-plasma/greeter-sync"]))
        for p in [p for d in ("usr/local/lib/atom-plasma", "etc/systemd/user") for p in (self.root / d).rglob("*") if p != other]:
            if not p.is_symlink():
                self.assertEqual(p.stat().st_mode & 0o777, 0o755 if p.is_dir() else 0o644, p)
        self.assertEqual(os.readlink(self.root / units / "plasma-login-wayland.target.wants/atom-plasma-login-pad.service"),
                         "/etc/systemd/user/atom-plasma-login-pad.service")
        self.assertIs(boot.login_keyboard_state(self.root), True)
        self.do()                               # (again: an update)
        self.assertIs(boot.login_keyboard_state(self.root), True)
        self.do(remove=True)
        self.assertEqual(self.there(), ["usr/local/lib/atom-plasma/greeter-sync"])
        self.assertIsNone(boot.login_keyboard_state(self.root))
        self.do(remove=True)                    # (nothing there: no complaint)

    def test_an_older_or_partial_copy_shows(self):
        for spoil in (lambda f: (f / "atom/pads.py").write_text("old"), lambda f: (f / "qml/AtomLogin/Keyboard.qml").unlink(),
                      lambda f: (self.root / "etc/systemd/user/plasma-login-wayland.target.wants/atom-plasma-login-pad.service").unlink()):
            self.do()
            spoil(self.root / "usr/local/lib/atom-plasma/login")
            self.assertIs(boot.login_keyboard_state(self.root), False)

    def test_the_doctor_says_when(self):
        for state, want in ((None, []), (True, [True]), (False, [False])):
            with mock.patch.object(boot, "login_keyboard_state", lambda: state):
                self.assertEqual([ok for ok, what, fix in doctor.login_keyboard()], want)

    def test_uninstall_names_it(self):
        (self.root / "boot").mkdir()
        self.do()
        commands = [c for c, _ in uninstall.by_hand({"packages": []}, self.root)]
        self.assertEqual(len(commands), 1)
        for cmd in boot.login_keyboard_steps(remove=True):
            self.assertIn(" ".join(cmd), commands[0])

    def test_a_dry_run_only_says(self):
        said, ran = io.StringIO(), []
        with (mock.patch.object(boot, "OUT", self.stage), mock.patch.object(boot, "sudo", lambda *cmd, **_: ran.append(cmd)),
              mock.patch.object(boot, "LOGIN_KDE", ROOT / "README.md"), contextlib.redirect_stdout(said)):
            boot.main(["login-keyboard", "--dry-run"])
            boot.main(["login-keyboard", "--remove", "--dry-run"])
            self.assertEqual((ran, self.stage.exists()), ([], False))
            lines = said.getvalue().splitlines()
            self.assertTrue(lines and all(x.startswith("sudo ") for x in lines), lines)
            boot.main(["login-keyboard"])
            self.assertEqual(len(ran), len(lines) - 1)
            self.assertRaises(SystemExit, boot.main, ["login-keyboard", "--remov"])

    def test_only_where_kdes_login_screen_is(self):
        ran = []
        with (mock.patch.object(boot, "OUT", self.stage), mock.patch.object(boot, "sudo", lambda *cmd, **_: ran.append(cmd)),
              mock.patch.object(boot, "LOGIN_KDE", self.root / "none"), contextlib.redirect_stdout(io.StringIO())):
            boot.main(["login-keyboard"])
        self.assertEqual(ran, [])


class Alone(unittest.TestCase):
    """What runs as the login screen's user: the installed copy and the system's own Python, nothing of anybody's home."""

    def test_the_copy_needs_nothing_else(self):
        with tempfile.TemporaryDirectory() as d:
            boot.stage_login_keyboard(d)
            copy = d + str(boot.LOGIN_DIR)
            code = ("import runpy, sys\n"
                    f"runpy.run_path('{copy}/bin/login-pad.py')\n"
                    "print(*sorted(n for n in sys.modules if n.split('.')[0] == 'atom'))\n"
                    f"assert sys.modules['atom.pads'].__file__.startswith('{copy}')\n")
            r = subprocess.run([sys.executable, "-I", "-B", "-c", code], cwd="/", env={"HOME": "/nonexistent", "PATH": "/usr/bin"},
                               capture_output=True, text=True, timeout=60)
            self.assertEqual((r.stdout.split(), r.stderr), (["atom", "atom.pads"], ""))

    def test_it_names_nobodys_home(self):
        for p, text in boot.login_files().items():
            self.assertIsNone(re.search(r"/home/|expanduser|Path\.home|settings\.json\"|plasma-rice", text), p)
            self.assertNotIn(str(util.HOME), text, p)

    def test_kdes_login_screen_doesnt_depend_on_it(self):
        """The unit: the target's `wants` link is all that ties it to KDE's units; it orders itself after them, never them
        after it."""
        unit = boot.LOGIN_SERVICE
        for word in ("Before=", "Requires=", "BindsTo=", "RequiredBy=", "Conflicts=", "OnFailure=", "[Install]"):
            self.assertNotIn(word, unit)
        for line in ("ConditionUser=plasmalogin", "NoNewPrivileges=yes", "StartLimitBurst=3", "Restart=on-failure",
                     f"ExecStart=/usr/bin/python3 -I -B {boot.LOGIN_DIR}/bin/login-pad.py run"):
            self.assertIn(line, unit.splitlines())

    def test_it_never_grabs_and_opens_only_controllers(self):
        source = (ROOT / "bin/login-pad.py").read_text()
        self.assertNotIn(".grab(", source)
        self.assertEqual(source.count("InputDevice("), 1)       # (rescan's, of pads.controllers())
        self.assertIn("KeyboardInteractivityNone", (ROOT / "qml/AtomLogin/Keyboard.qml").read_text())

    def test_what_counts_as_a_controller(self):
        with tempfile.TemporaryDirectory() as d:
            for i, (key, axes) in enumerate((("7fff000000000000 0 0 0 0", "3003f"),             # a pad: BTN_SOUTH, axes
                                             ("10000 0 0 0 fffffffffffffffe", "0"),             # a keyboard
                                             ("1f0000 0 0 0 0", "0"),                           # a mouse
                                             ("e520 10000 0 0 0 0", "2608000 3"))):             # a touchpad
                caps = Path(d, f"event{i}/device/capabilities")
                caps.mkdir(parents=True)
                (caps / "key").write_text(key + "\n")
                (caps / "abs").write_text(axes + "\n")
            self.assertEqual(pads.controllers(Path(d)), ["/dev/input/event0"])


class Logind:
    """The system bus as pads.watch_front uses it: the questions wait here until the test answers them."""

    def __init__(self):
        self.asked, self.said = [], []
        pads.watch_front(self, self.said.append)

    def add_signal_receiver(self, fn, *_):
        self.changed = lambda: fn("Seat", {"ActiveSession": ()}, [])

    def call_async(self, _name, path, _iface, _member, _sig, _args, ok, err, timeout):
        self.asked.append((path, ok, err))

    def answer(self, value, n=0):
        self.asked.pop(n)[1](value)

    def session(self, uid):
        self.answer(("2", "/session/2"))
        self.answer((uid, "/user"))


class InFront(unittest.TestCase):
    """Whose session is on the screens (pads.watch_front)."""

    def test_ours_then_theirs_then_a_console(self):
        bus = Logind()
        bus.session(os.getuid())
        bus.changed()
        bus.session(os.getuid() + 1)
        bus.changed()
        bus.answer(("", "/"))
        self.assertEqual(bus.said, [True, False, False])

    def test_no_answer_is_no_yes(self):
        bus = Logind()
        bus.asked.pop()[2](Exception("no logind"))
        self.assertEqual(bus.said, [None])

    def test_a_late_answer_is_dropped(self):
        bus = Logind()
        bus.answer(("2", "/session/2"))         # (whose is it? asked, and meanwhile:)
        bus.changed()
        bus.answer(("", "/"), 1)
        bus.answer((os.getuid(), "/user"))
        self.assertEqual(bus.said, [False])


if __name__ == "__main__":
    unittest.main()
