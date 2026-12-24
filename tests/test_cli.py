"""rice.py's command line: what isn't a command, a known word or a picture never reaches the wallpaper."""
import contextlib
import io
import re
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

import rice  # noqa: E402
from atom import util  # noqa: E402


class CommandLine(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory()
        self.addCleanup(t.cleanup)
        self.tmp = Path(t.name)
        for p in (mock.patch.object(util, "STATE", self.tmp / "state"), mock.patch.object(rice.undo, "keep")):       # (the desk: tests/test_undo.py)
            p.start()
            self.addCleanup(p.stop)

    def run_cli(self, *args):
        """(the exit message or None, the wallpaper it would pick or None)"""
        with mock.patch.object(rice.theme, "pick") as pick, contextlib.redirect_stdout(io.StringIO()):
            try:
                rice.main(list(args))
                said = None
            except SystemExit as e:
                said = e.code
        return said, pick.call_args and pick.call_args.args

    def test_nothing_or_a_typo_prints_the_usage(self):
        for args in ((), ("--screen", "all"), ("restor",), ("wat",), ("--fix",), ("nxt", "--screen", "all")):
            said, picked = self.run_cli(*args)
            self.assertIsNone(picked, args)
            self.assertIsInstance(said, str, args)          # (a message: exit status 1)
            self.assertIn("screens-changed", said)
        self.assertTrue(self.run_cli("restor")[0].endswith("\nno command 'restor': did you mean restore?"))
        self.assertTrue(self.run_cli("doctro")[0].endswith("did you mean doctor?"))
        self.assertTrue(self.run_cli("qqqqqq")[0].endswith("\nno command 'qqqqqq'"))

    def test_the_known_words_and_pictures_still_work(self):
        for word in ("next", "prev", "random", "restore"):
            self.assertEqual(self.run_cli(word, "--screen", "all"), (None, (word, "all")))
        (self.tmp / "plain").write_text("")
        for img in ("~/Pictures/a.jpg", "a.PNG", "./somewhere", str(self.tmp / "plain")):
            self.assertEqual(self.run_cli(img), (None, (img, "focused")))

    def test_help_is_no_failure(self):
        for h in ("-h", "--help", "help"):
            self.assertEqual(self.run_cli(h), (None, None))

    def test_the_usage_names_every_command(self):
        src = (ROOT / "rice.py").read_text()
        src = src[src.index("def main("):]
        have = set(re.findall(r'\barg == "([a-z][\w-]*)"', src))
        for group in re.findall(r"\barg in \(([^)]*)\)", src):
            have |= set(re.findall(r'"([a-z][\w-]*)"', group))
        self.assertGreater(len(have), 25)
        self.assertEqual(have - set(rice.commands()) - {"help", "blur"}, set())      # (blur: backdrop's old name)
        self.assertEqual(set(rice.commands()) - have, set())


if __name__ == "__main__":
    unittest.main()
