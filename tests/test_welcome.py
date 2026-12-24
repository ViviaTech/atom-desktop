"""The first steps after an install (atom/welcome.py): once per install, back once at the next login, then over."""
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from atom import first, util, welcome

PADS = """I: Bus=0003 Vendor=054c Product=0ce6 Version=8111
N: Name="Sony Interactive Entertainment DualSense Wireless Controller"
H: Handlers=event20 js0
B: PROP=0

"""
MOUSE = """N: Name="Logitech G305"
H: Handlers=event4 mouse0
"""


class Welcome(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory()
        self.addCleanup(t.cleanup)
        self.file = Path(t.name) / welcome.NAME
        self.login = "boot/2"
        env = {k: v for k, v in os.environ.items() if k not in ("ATOM_NESTED", "ATOM_WELCOME_FILE")}
        for p in (mock.patch.object(util, "STATE", Path(t.name)), mock.patch.object(welcome, "session", lambda: self.login),
                  mock.patch.dict(os.environ, env, clear=True)):
            p.start()
            self.addCleanup(p.stop)

    def saved(self):
        return json.loads(self.file.read_text())

    def test_without_an_install_there_is_nothing(self):
        self.assertEqual(welcome.start(), "")
        welcome.tried("launcher")
        welcome.done()
        self.assertFalse(self.file.exists())

    def test_the_card_then_small_then_the_card_once_more_then_over(self):
        welcome.begin()
        self.assertEqual([welcome.start(), welcome.start()], ["card", "small"])      # (plasmashell restarted)
        self.login = "boot/3"
        self.assertEqual([welcome.start(), welcome.start()], ["card", "small"])
        self.login = "another boot/2"
        self.assertEqual(welcome.start(), "")
        self.assertTrue(self.saved()["done"])

    def test_done_is_done(self):
        welcome.begin()
        welcome.start()
        welcome.done()
        self.login = "boot/3"
        self.assertEqual(welcome.start(), "")
        welcome.begin()             # (a first run asked for again)
        self.assertEqual(welcome.start(), "")

    def test_what_was_tried(self):
        welcome.begin()
        for name in ("edge", "launcher", "edge"):
            welcome.tried(name)
        self.assertEqual(self.saved()["tried"], ["edge", "launcher"])
        self.assertRaises(util.Refused, welcome.tried, "lunch")

    def test_a_broken_file_is_no_card(self):
        self.file.write_text("{")
        self.assertEqual(welcome.start(), "")

    def test_a_tests_desktop_leaves_this_ones_alone(self):
        welcome.begin()
        with mock.patch.dict(os.environ, {"ATOM_NESTED": "/run/x"}):
            self.assertEqual(welcome.start(), "")
            welcome.done()
        self.assertFalse(self.saved()["done"])

    def test_a_controller(self):
        self.assertTrue(welcome.controller(MOUSE + PADS))
        self.assertFalse(welcome.controller(MOUSE))

    def test_the_first_run_starts_it_only_when_it_went_through(self):
        with mock.patch.object(first, "farewell", lambda: ""), mock.patch("builtins.print"):
            with mock.patch.object(first, "run", lambda: False):
                self.assertEqual(first.main(), 1)
            self.assertFalse(self.file.exists())
            with mock.patch.object(first, "run", lambda: True):
                self.assertEqual(first.main(), 0)
        self.assertEqual(welcome.start(), "card")

    def test_the_names_are_the_cards(self):
        text = (util.ROOT / "qml/Atom/Welcome.qml").read_text()
        for name in welcome.TRIES:
            self.assertIn(f'{{ id: "{name}"', text)


if __name__ == "__main__":
    unittest.main()
