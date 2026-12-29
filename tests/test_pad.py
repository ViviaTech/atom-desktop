"""bin/pad.py (the game controller daemon): what it can check without a controller or a session. The keyboard
layouts the on-screen keyboard draws (libxkbcommon), the characters it can type as keys and the ones that go
through the clipboard, and which focused windows count as games. The daemon itself is tested live
(it drives the real pointer and keys): see its docstring."""
import importlib.util
import re
import types
import unittest
from pathlib import Path

from atom import pads

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("pad", ROOT / "bin/pad.py")
pad = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pad)


class Layouts(unittest.TestCase):
    def test_us(self):
        k = pad.Keymap("us")
        rows = [[key["l"][0] for key in row] for row in k.rows()]
        self.assertEqual(rows[1][:10], list("qwertyuiop"))
        self.assertEqual(rows[2][:9], list("asdfghjkl"))
        self.assertFalse(k.has102)                          # (an ANSI keyboard: no key left of Z)
        self.assertEqual(rows[3][0], "z")
        self.assertEqual(k.chars["@"], (3, 1))              # Shift+2
        self.assertEqual(k.chars["A"], (30, 1))
        self.assertNotIn("é", k.chars)                      # (through the clipboard)

    def test_pt(self):
        k = pad.Keymap("pt")
        self.assertTrue(k.has102)                           # (ISO: < > left of Z)
        self.assertEqual(k.chars["ç"], (39, 0))
        self.assertEqual(k.chars["@"], (3, 2))              # AltGr+2
        acute = next(key for row in k.rows() for key in row if key["code"] == 27)
        self.assertTrue(acute["dead"][0])                   # ´ composes with the next letter
        self.assertNotIn("´", k.chars)                      # (a dead key never types itself)

    def test_json_is_what_the_keyboard_reads(self):
        j = pad.Keymap("us").json()
        self.assertEqual((j["layout"], len(j["rows"])), ("us", 4))
        self.assertTrue(all({"code", "l", "dead"} <= set(key) for row in j["rows"] for key in row))


class Typing(unittest.TestCase):
    def test_pieces_keep_their_order(self):
        chars = pad.Keymap("us").chars
        self.assertEqual(pad.pieces("aéü B\n", chars),
                         [("key", 30, 0), ("text", "éü"), ("tap", 57), ("key", 48, pad.SHIFT), ("tap", 28)])
        self.assertEqual(pad.pieces("a b", {}), [("text", "a"), ("tap", 57), ("text", "b")])   # (no layout known)
        self.assertEqual(pad.pieces("", chars), [])


class Device:
    """What Reader needs of a controller: batches of events, and the state the kernel has now."""

    def __init__(self, keys=(), axes=None, *batches):
        self.keys, self.axes, self.batches = keys, axes or {}, list(batches)

    def read(self):
        return iter([pads.Event(*ev) for ev in self.batches.pop(0)])

    def active_keys(self):
        return list(self.keys)

    def absinfo(self, code):
        return types.SimpleNamespace(value=self.axes[code])


class LostEvents(unittest.TestCase):
    """The kernel drops events when nobody reads them for a while (SYN_DROPPED)."""
    KEY, ABS, REPORT, DROPPED = 1, 3, (0, 0, 0), (0, 3, 0)
    A, B, UNKNOWN = 0x130, 0x131, 240

    def read(self, dev, axes=()):
        r = pads.Reader(dev, axes)
        return [[tuple(ev) for ev in r.read()] for _ in list(dev.batches)]

    def test_nothing_lost(self):
        batch = [(self.KEY, self.A, 1), self.REPORT, (self.ABS, 0, 500), self.REPORT]
        self.assertEqual(self.read(Device([], {}, batch)), [batch])

    def test_a_lost_release_lets_go(self):
        dev = Device([self.B, self.UNKNOWN], {0: 128, 17: 0},
                     [(self.KEY, self.A, 1), self.REPORT],
                     [self.DROPPED, (self.ABS, 0, 255)],                    # (what's left of a report: skipped)
                     [self.REPORT, (self.KEY, self.A, 1), (self.KEY, self.A, 0), self.REPORT],     # (older than the state)
                     [(self.KEY, self.B, 0), self.REPORT])
        out = self.read(dev, [0, 17])
        self.assertEqual(out[1], [])
        # A let go, the stick and the D-pad where they are, B (pressed meanwhile) down; a key that isn't a button isn't
        self.assertEqual(out[2], [(self.KEY, self.A, 0), (self.ABS, 0, 128), (self.ABS, 17, 0), (self.KEY, self.B, 1)])
        self.assertEqual(out[3], [(self.KEY, self.B, 0), self.REPORT])

    def test_a_button_still_held_stays_held(self):
        dev = Device([self.A], {}, [(self.KEY, self.A, 1), self.DROPPED, self.REPORT])
        self.assertEqual(self.read(dev), [[(self.KEY, self.A, 1)]])


class Callers(unittest.TestCase):
    """Who the daemon types for."""
    OWNERS = {pad.SHELL: ":1.20", pad.KWIN: ":1.5"}
    PIDS = {":1.20": 900, ":1.21": 900, ":1.5": 400, ":1.77": 5000}

    def test_only_the_owner_of_the_name(self):
        def ok(sender, name):
            return pad.is_owner(sender, name, self.OWNERS.__getitem__, self.PIDS.__getitem__)
        self.assertTrue(ok(":1.20", pad.SHELL))
        self.assertTrue(ok(":1.21", pad.SHELL))         # (another connection of the same process)
        self.assertFalse(ok(":1.77", pad.SHELL))
        self.assertFalse(ok(":1.5", pad.SHELL))
        self.assertTrue(ok(":1.5", pad.KWIN))

    def test_what_types_is_the_shells(self):
        """Every method of the service says whom it's for, or is on the list for anyone."""
        source = (ROOT / "bin/pad.py").read_text()
        service = source[source.index("class Service(dbus.service.Object)"):source.index("dbus.service.BusName(")]
        guard = dict(re.findall(r"def (\w+)\(self[^)]*\):[^\n]*\n\s+(only\(\w+|)", service))
        self.assertEqual({n for n, g in guard.items() if not g}, {"Layout", "Status", "Mode", "Menu"})
        self.assertEqual({n for n, g in guard.items() if g == "only(KWIN"}, {"Focus", "Screen", "OverX11"})


def drawn(picture):
    """A cursor drawn as text, as is_ibeam() takes one: each line's first and last solid pixel."""
    lines = picture.split()
    return [(s.index("#"), s.rindex("#")) if "#" in s else None for s in lines]


class Keyboard(unittest.TestCase):
    """When the on-screen keyboard comes and goes by itself."""

    def test_one_place_decides(self):
        def move(field, up=False, itself=False, recent=True, auto=True):
            return pad.osk_move(field, up, itself, recent, auto)
        self.assertIs(move(True), True)
        self.assertIsNone(move(True, auto=False))               # (switched off: only Y brings it)
        self.assertIsNone(move(True, recent=False))             # (the mouse's click, not the controller's)
        self.assertIsNone(move(True, up=True))
        self.assertIs(move(False, up=True, itself=True), False)
        self.assertIs(move(False, up=True, itself=True, auto=False), False)
        self.assertIsNone(move(False, up=True))                 # (Y brought it: B takes it away)
        self.assertIsNone(move(False))

    def test_the_ibeam_by_name(self):
        for name in ("text", "xterm", "XTerm", "ibeam"):
            self.assertTrue(pad.is_ibeam(name, [], (0, 0)), name)
        self.assertFalse(pad.is_ibeam("left_ptr", [], (0, 0)))

    def test_the_ibeam_by_shape(self):
        ibeam = drawn("""....... .#####. .#####. ...#... ...#... ...#... ...#... ...#... ...#... ...#... ...#... .#####. .#####.""")
        self.assertTrue(pad.is_ibeam("", ibeam, (3, 6)))
        self.assertFalse(pad.is_ibeam("", ibeam, (0, 1)))       # (held by its corner)
        others = {
            "arrow": "#...... ##..... ###.... ####... #####.. ######. ####... #..##.. ....#..",
            "resize": "...#... ..###.. .#####. ...#... ...#... ...#... ...#... ...#... ...#... .#####. ..###.. ...#...",
            "across": "..#...#.. .##...##. ######### .##...##. ..#...#..",
            "cross": "...#... ...#... ...#... ...#... ####### ...#... ...#... ...#... ...#...",
            "split": "...#... ...#... ...#... ....... ....... ....... ...#... ...#... ...#...",
            "empty": "....... .......",
        }
        for name, picture in others.items():
            rows = drawn(picture)
            self.assertFalse(pad.is_ibeam("", rows, (3, len(rows) // 2)), name)
        self.assertFalse(pad.is_ibeam("", [], (0, 0)))


class LockScreen(unittest.TestCase):
    """What the controller does on the lock screen: the password, and nothing that fails a login by itself."""

    def press(self, name, osk=False, pointer=False, fresh=False):
        return pad.locked_press(name, osk, pointer, fresh)

    def test_any_first_press_brings_the_keyboard(self):
        for name in ("dpad", "a", "x", "y", "menu", "stick"):
            for pointer in (False, True):
                self.assertEqual(self.press(name, pointer=pointer, fresh=True), "keyboard", name)

    def test_with_the_keyboard_away_the_stick_is_the_pointer(self):
        self.assertEqual(self.press("stick"), "pointer")
        self.assertEqual(self.press("a", pointer=True), "click")
        self.assertEqual(self.press("y", pointer=True), "keyboard")
        self.assertEqual(self.press("a"), "keyboard")           # (never Enter: an empty password is a failed login)
        self.assertEqual(self.press("b"), "esc")

    def test_the_desktops_own_buttons_rest(self):
        for name in ("lb", "rb", "lt", "rt", "l3", "r3", "view", "share", "guide"):
            self.assertIsNone(self.press(name), name)
            self.assertIsNone(self.press(name, fresh=True), name)

    def test_the_keyboard_takes_them_while_it_shows(self):
        for name in ("a", "b", "x", "lb", "menu", "stick", "dpad"):
            self.assertEqual(self.press(name, osk=True), "osk", name)


class Modifiers(unittest.TestCase):
    """The on-screen keyboard's sticky Shift, Ctrl, Alt and Super (bin/pad.py Mods): the key events they make."""
    CTRL, ALT, META, SHIFT, C, TAB = 29, 56, 125, 42, 46, 15

    def setUp(self):
        self.m = pad.Mods()
        self.m.set(live=True)

    def test_ctrl_once_is_held_down_then_spent(self):
        self.assertEqual(self.m.set(on={"ctrl": 1}), [(self.CTRL, 1)])             # (down: Ctrl+click works too)
        self.assertEqual(self.m.key(self.C, pad.CTRL), [(self.C, 1), (self.C, 0)])  # (already down: not again)
        self.assertEqual(self.m.set(on={"ctrl": 0}), [(self.CTRL, 0)])             # (used: no quiet key)

    def test_a_modifier_let_go_unused_presses_a_quiet_key_first(self):
        self.m.set(on={"alt": 1})
        self.assertEqual(self.m.set(on={}), [(pad.QUIET, 1), (pad.QUIET, 0), (self.ALT, 0)])   # (no lone Alt)

    def test_super_only_goes_down_with_a_key(self):
        self.assertEqual(self.m.set(on={"meta": 1}), [])                           # (Meta+click: KWin's window move)
        self.assertEqual(self.m.key(self.C, pad.META),
                         [(self.META, 1), (self.C, 1), (self.C, 0), (self.META, 0)])
        self.assertEqual(self.m.extra(), [self.META])                              # (the controller's own keys: X, Y...)

    def test_caps_is_never_held(self):
        self.assertEqual(self.m.set(on={"shift": 1}), [(self.SHIFT, 1)])
        self.assertEqual(self.m.set(on={"shift": 2}), [(pad.QUIET, 1), (pad.QUIET, 0), (self.SHIFT, 0)])
        self.assertEqual(self.m.bits() & pad.SHIFT, 0)

    def test_locked_alt_walks_alt_tab(self):
        self.m.set(on={"alt": 2})
        for _ in range(3):
            self.assertEqual(self.m.key(self.TAB, pad.ALT), [(self.TAB, 1), (self.TAB, 0)])
        self.assertFalse(self.m.used())                                            # (locked: nothing to spend)
        self.assertEqual(self.m.set(on={}), [(self.ALT, 0)])                       # (let go: the switcher picks)

    def test_used_says_when_one_key_modifiers_are_spent(self):
        self.m.set(on={"ctrl": 1, "alt": 2})
        self.assertTrue(self.m.used())

    def test_not_live_nothing_stays_down_and_it_comes_back(self):
        self.m.set(on={"ctrl": 1})
        self.m.used()
        self.assertEqual(self.m.set(live=False), [(self.CTRL, 0)])
        self.assertEqual(self.m.set(live=True), [(self.CTRL, 1)])
        self.assertEqual(pad.Mods().set(on={"ctrl": 1}), [])                       # (a keyboard not shown holds nothing)

    def test_junk_is_ignored(self):
        self.assertEqual(self.m.set(on={"ctrl": "x", "hyper": 1, "alt": 7}), [])


class Games(unittest.TestCase):
    def test_by_window(self):
        self.assertTrue(pad.is_game({"cls": "steam_app_1172470"}))
        self.assertTrue(pad.is_game({"cls": "gamescope"}))
        self.assertTrue(pad.is_game({"cls": "steam", "caption": "Steam Big Picture Mode"}))
        self.assertFalse(pad.is_game({"cls": "steam", "caption": "Steam"}))
        self.assertFalse(pad.is_game({"cls": "zen", "full": True}))     # (a fullscreen video isn't a game)
        self.assertFalse(pad.is_game({}))

    def test_by_process(self):
        import os
        self.assertFalse(pad.is_game({"cls": "python3", "pid": os.getpid()}))   # (this process: no Steam, no Wine)
        self.assertFalse(pad.is_game({"cls": "x", "pid": 999999999}))           # (gone)


class Modes(unittest.TestCase):
    """pick() / flip(): the mode, and View + Menu held (a choice that belongs to the window in front)."""

    def test_automatic(self):
        self.assertEqual(pad.pick(game=True), "game")
        self.assertEqual(pad.pick(game=False), "desktop")
        self.assertEqual(pad.pick(game=False, osk=True), "osk")
        self.assertEqual(pad.pick(game=False, shell="launcher"), "shell")
        self.assertEqual(pad.pick(game=True, shell="launcher"), "game")     # (game mode reads nothing anyway)

    def test_chord_in_a_game_and_back(self):
        choice = pad.flip(game=True)
        self.assertEqual(choice, "desktop")                     # (a game's launcher: the pointer)
        self.assertEqual(pad.pick(game=True, choice=choice), "desktop")
        self.assertIsNone(pad.flip(game=True, choice=choice))   # (again: automatic, so game mode, not a hold)
        # the old bug: "back" held game mode for good, and the desktop after the game had a dead controller

    def test_chord_on_the_desktop(self):
        self.assertEqual(pad.flip(game=False), "game")          # (a game Atom doesn't know)
        self.assertIsNone(pad.flip(game=False, choice="game"))

    def test_another_window_starts_automatic(self):
        # (the launcher in desktop mode starts the game: the game's window has no choice, so it gets the controller)
        self.assertEqual(pad.pick(game=True, choice=None), "game")

    def test_under_a_hold_from_settings(self):
        self.assertEqual(pad.pick(game=True, hold="desktop"), "desktop")
        self.assertEqual(pad.flip(game=True, hold="desktop"), "game")
        self.assertIsNone(pad.flip(game=True, hold="desktop", choice="game"))
        self.assertEqual(pad.pick(game=False, hold="game"), "game")
        self.assertEqual(pad.flip(game=False, hold="game"), "desktop")

    def test_a_choice_wins_over_the_keyboard_and_the_shell(self):
        self.assertEqual(pad.pick(game=False, osk=True, choice="game"), "game")
        self.assertEqual(pad.pick(game=True, shell="power", choice="desktop"), "shell")

    def test_the_sticks_are_the_pointer_on_the_shells_own_pages_too(self):
        self.assertIn(pad.pick(game=False, shell="customize"), pad.POINTS)
        self.assertIn(pad.pick(game=False, shell="launcher"), pad.POINTS)
        self.assertNotIn(pad.pick(game=True), pad.POINTS)
        self.assertNotIn(pad.pick(game=True, shell="gamemenu"), pad.POINTS)

    def test_lock_screen_wins_over_game_and_shell(self):
        self.assertEqual(pad.pick(game=True, locked=True), "desktop")
        self.assertEqual(pad.pick(game=True, hold="game", locked=True), "desktop")
        self.assertEqual(pad.pick(game=False, choice="game", locked=True), "desktop")
        self.assertEqual(pad.pick(game=False, shell="launcher", locked=True), "desktop")
        self.assertEqual(pad.pick(game=True, shell="gamemenu", locked=True), "desktop")
        self.assertEqual(pad.pick(game=True, hold="game", osk=True, locked=True), "osk")
        self.assertEqual(pad.pick(game=False, shell="power", osk=True, locked=True), "osk")

    def test_only_buttons_hold_off_the_grab(self):
        self.assertFalse(pad.buttons_down([240]))           # (KEY_UNKNOWN: an Xbox pad over Bluetooth keeps it down)
        self.assertFalse(pad.buttons_down([]))
        self.assertTrue(pad.buttons_down([240, 0x130]))     # BTN_SOUTH
        self.assertTrue(pad.buttons_down([0x222]))          # BTN_DPAD_LEFT
        self.assertTrue(pad.buttons_down([167]))            # Share


class GameMenu(unittest.TestCase):
    """The game menu (Game Keeper): menu mode over the game, who gets it, and its controller pick."""

    def test_the_menu_comes_first(self):
        # (over a game: the game must not see the buttons, so the menu wins over game mode, a hold, a choice)
        self.assertEqual(pad.pick(game=True, shell="gamemenu"), "menu")
        self.assertEqual(pad.pick(game=True, hold="game", shell="gamemenu"), "menu")
        self.assertEqual(pad.pick(game=False, choice="game", osk=True, shell="gamemenu"), "menu")
        self.assertEqual(pad.pick(game=True, shell="launcher"), "game")     # (the launcher from it: as before)

    def test_who_gets_the_menu(self):
        self.assertTrue(pad.wants_menu(game=True))
        self.assertTrue(pad.wants_menu(game=True, choice="desktop"))       # (a game given the pointer: still a game)
        self.assertTrue(pad.wants_menu(game=False, choice="game"))         # (game mode by hand)
        self.assertFalse(pad.wants_menu(game=False))

    def test_use_the_pointer_and_back(self):
        self.assertEqual(pad.choose(game=True, want="desktop"), "desktop")
        self.assertEqual(pad.pick(game=True, choice="desktop"), "desktop")
        self.assertIsNone(pad.choose(game=True, want="game"))              # (back: automatic, no hold left)
        self.assertIsNone(pad.choose(game=True, want=None))
        self.assertEqual(pad.choose(game=True, hold="desktop", want="game"), "game")
        self.assertIsNone(pad.choose(game=True, want="nonsense"))


class IdleActivity(unittest.TestCase):
    """Controller activity -> KWin idle reset & screen wakeup (bin/pad.py Activity, screens_off)."""

    def _v(self, **kw):
        v = {"lx": 0.0, "ly": 0.0, "rx": 0.0, "ry": 0.0, "lt": 0.0, "rt": 0.0}
        v.update(kw)
        return v

    def test_resting_stick_drift_inside_deadzone_is_ignored(self):
        a = pad.Activity(deadzone=0.14, move=0.06)
        for lx, ly in ((0.05, -0.04), (0.11, -0.05), (-0.10, 0.06), (0.13, 0.02)):
            self.assertFalse(a.axis("p0", "lx", self._v(lx=lx, ly=ly)))

    def test_boundary_oscillation_does_not_spam(self):
        # Stick jittering right across the deadzone edge counts at most once, never oscillates
        a = pad.Activity(deadzone=0.14, move=0.06)
        self.assertTrue(a.axis("p0", "lx", self._v(lx=0.141)))
        for lx in (0.139, 0.141, 0.138, 0.142, 0.139, 0.141):
            self.assertFalse(a.axis("p0", "lx", self._v(lx=lx)))

    def test_jammed_stick_jitter_does_not_keep_screen_awake(self):
        # Controller laid face-down with a tilted stick: counts once when dropped, then ignores ADC jitter
        a = pad.Activity(deadzone=0.14, move=0.06)
        self.assertTrue(a.axis("p0", "lx", self._v(lx=0.95, ly=0.10)))
        for lx, ly in ((0.94, 0.11), (0.96, 0.09), (0.95, 0.12), (0.93, 0.10)):
            self.assertFalse(a.axis("p0", "lx", self._v(lx=lx, ly=ly)))

    def test_deliberate_stick_motion_and_release_count(self):
        a = pad.Activity(deadzone=0.14, move=0.06)
        self.assertTrue(a.axis("p0", "lx", self._v(lx=0.40)))
        self.assertFalse(a.axis("p0", "lx", self._v(lx=0.43)))              # tiny nudge (< 0.06)
        self.assertTrue(a.axis("p0", "lx", self._v(lx=0.50)))               # moved >= 0.06
        self.assertTrue(a.axis("p0", "lx", self._v(lx=0.0)))                # returned to center
        self.assertFalse(a.axis("p0", "lx", self._v(lx=0.08)))              # back at rest inside deadzone

    def test_triggers_and_multiple_pads_are_independent(self):
        a = pad.Activity(deadzone=0.14, move=0.06)
        self.assertFalse(a.axis("p0", "rt", self._v(rt=0.04)))
        self.assertTrue(a.axis("p0", "rt", self._v(rt=0.50)))
        self.assertFalse(a.axis("p0", "rt", self._v(rt=0.52)))
        self.assertTrue(a.axis("p0", "rt", self._v(rt=0.0)))
        self.assertTrue(a.axis("p0", "rx", self._v(rx=0.60)))
        self.assertTrue(a.axis("p1", "rx", self._v(rx=0.60)))
        a.drop("p0")
        self.assertTrue(a.axis("p0", "rx", self._v(rx=0.60)))               # p0 reset after disconnect
        self.assertFalse(a.axis("p1", "rx", self._v(rx=0.61)))              # p1 untouched

    def test_poke_throttles_and_skips_sysfs_while_playing(self):
        a = pad.Activity(interval=15.0, quiet=2.0)
        off_calls = []

        def is_off():
            off_calls.append(1)
            return False

        self.assertEqual(a.poke(100.0, is_off=is_off), "poke")              # first input after start
        self.assertEqual(len(off_calls), 1)
        for t in (100.5, 102.0, 103.5, 105.0, 106.5, 108.0, 109.5, 111.0, 112.5, 114.0, 114.9):
            self.assertIsNone(a.poke(t, is_off=is_off))                     # active play (< 2 s gaps)
        self.assertEqual(a.poke(115.0, is_off=is_off), "poke")              # 15 s elapsed
        self.assertEqual(len(off_calls), 1)                                 # zero sysfs reads during play

    def test_wake_fires_immediately_after_quiet_when_screens_off(self):
        a = pad.Activity(interval=15.0, quiet=2.0)
        dark = [False]
        self.assertEqual(a.poke(100.0, is_off=lambda: dark[0]), "poke")
        dark[0] = True
        # Quiet for 3 s (< 15 s throttle, >= 2 s quiet) -> wakes immediately on button press
        self.assertEqual(a.poke(103.0, is_off=lambda: dark[0]), "wake")
        # Button release 50 ms later does not double-wake
        self.assertIsNone(a.poke(103.05, is_off=lambda: dark[0]))

    def test_screens_off_reads_connected_connectors(self):
        import tempfile
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for name, status, dpms in (("card1-HDMI-A-1", "connected", "Off"),
                                       ("card1-eDP-2", "connected", "Off"),
                                       ("card2-Writeback-1", "unknown", "On"),
                                       ("card2-DP-1", "disconnected", "Off")):
                d = root / name
                d.mkdir()
                (d / "status").write_text(status + "\n")
                (d / "dpms").write_text(dpms + "\n")
            conns = list(root.glob("card*-*"))
            self.assertTrue(pad.screens_off(conns))
            (root / "card1-HDMI-A-1" / "dpms").write_text("On\n")
            self.assertFalse(pad.screens_off(conns))
            self.assertFalse(pad.screens_off([]))


class CursorGating(unittest.TestCase):
    """cursorPosChanged KWin tracking is loaded only while at least one gamepad is connected;
    windowActivated / Focus stays active unconditionally so Meta+Esc game menu always works."""

    def test_focus_script_has_no_cursor_tracking_and_keeps_focus_and_screen(self):
        self.assertNotIn("cursorPosChanged", pad.FOCUS_JS)
        self.assertIn("workspace.windowActivated.connect", pad.FOCUS_JS)
        self.assertIn('"Focus"', pad.FOCUS_JS)
        self.assertIn('"Screen"', pad.FOCUS_JS)
        self.assertIn("hook(workspace.activeWindow)", pad.FOCUS_JS)
        self.assertIn("report();", pad.FOCUS_JS)

    def test_cursor_script_tracks_cursor_and_refreshes_immediately_on_load(self):
        self.assertIn("workspace.cursorPosChanged.connect(where)", pad.CURSOR_JS)
        self.assertIn("workspace.cursorPosChanged.connect(look)", pad.CURSOR_JS)
        self.assertIn("workspace.windowActivated.connect(activated)", pad.CURSOR_JS)
        self.assertIn('"Screen"', pad.CURSOR_JS)
        self.assertIn('"OverX11"', pad.CURSOR_JS)
        self.assertIn("where();", pad.CURSOR_JS)
        self.assertIn("activated();", pad.CURSOR_JS)

    def test_cursor_watch_lifecycle_and_transitions(self):
        events = []
        load_ok = [True]

        def load():
            events.append("load")
            return load_ok[0]

        def unload(force=False):
            events.append(("unload", force))

        def inactive():
            events.append("inactive")

        cw = pad.CursorWatch(load, unload, on_inactive=inactive)
        # Before start() (D-Bus not ready yet), pad count updates are queued without loading
        cw.set_active(True)
        self.assertEqual(events, [])
        self.assertFalse(cw.loaded)

        # Startup with 0 pads cleans up any stale script and stays unloaded
        cw.start(False)
        self.assertEqual(events, [("unload", True), "inactive"])
        self.assertFalse(cw.loaded)
        events.clear()

        # 0 -> 1 pad loads once; 1 -> 2 pads does not reload
        cw.set_active(True)
        cw.set_active(True)
        self.assertEqual(events, ["load"])
        self.assertTrue(cw.loaded)
        events.clear()

        # 1 -> 0 pads unloads and resets over_x11; repeated False is a no-op
        cw.set_active(False)
        cw.set_active(False)
        self.assertEqual(events, [("unload", False), "inactive"])
        self.assertFalse(cw.loaded)
        events.clear()

        # Failed load stays unloaded so a later connect retries cleanly
        load_ok[0] = False
        cw.set_active(True)
        self.assertFalse(cw.loaded)
        load_ok[0] = True
        cw.set_active(True)
        self.assertTrue(cw.loaded)
        events.clear()

        # Shutdown unloads cleanly
        cw.stop()
        cw.stop()
        self.assertEqual(events, [("unload", False)])
        self.assertFalse(cw.loaded)

    def test_cursor_watch_starts_loaded_when_pad_already_connected(self):
        events = []
        cw = pad.CursorWatch(lambda: events.append("load") or True,
                             lambda force=False: events.append(("unload", force)))
        cw.start(True)
        self.assertEqual(events, ["load"])
        self.assertTrue(cw.loaded)


if __name__ == "__main__":
    unittest.main()
