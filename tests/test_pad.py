"""bin/pad.py (the game controller daemon): what it can check without a controller or a session. The keyboard
layouts the on-screen keyboard draws (libxkbcommon), the characters it can type as keys and the ones that go
through the clipboard, and which focused windows count as games. The daemon itself is tested live
(it drives the real pointer and keys): see its docstring."""
import importlib.util
import unittest
from pathlib import Path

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


if __name__ == "__main__":
    unittest.main()
