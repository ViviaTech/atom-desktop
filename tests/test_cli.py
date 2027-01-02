"""rice.py's command line: what isn't a command, a known word or a picture never reaches the wallpaper."""
import contextlib
import io
import json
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

import rice  # noqa: E402
from atom import util  # noqa: E402
from atom.options.commands import SHORT  # noqa: E402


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

    def test_a_typo_never_reaches_the_wallpaper(self):
        for args in (("restor",), ("wat",), ("--fix",), ("nxt", "--screen", "all")):
            said, picked = self.run_cli(*args)
            self.assertIsNone(picked, args)
            self.assertIsInstance(said, str, args)          # (a message: exit status 1)
            self.assertIn("Atom has no command", said)
        self.assertIn("“restor”. Did you mean “restore”?", self.run_cli("restor")[0])
        self.assertIn("Did you mean “doctor”?", self.run_cli("doctro")[0])
        self.assertNotIn("walls-index", self.run_cli("doctro")[0])       # (the one that was meant, not all of them)
        self.assertIn("walls-index", self.run_cli("qqqqqq")[0])

    def out(self, *args):
        with contextlib.redirect_stdout(io.StringIO()) as out:
            rice.main(list(args))
        return out.getvalue()

    def test_help_says_what_there_is_and_explains_one(self):
        for args in ((), ("--screen", "all"), ("help",)):
            text = self.out(*args)
            self.assertIn("atom customize", text)
            self.assertLess(len(text.splitlines()), 40)
        for _, rows in rice.FIRST:                                      # (nothing on it that isn't there)
            for words, _ in rows:
                self.assertIn(words.split()[0], ["PICTURE", *rice.commands()])
        self.assertTrue(self.out("help", "hdr").startswith("    atom hdr"))
        self.assertEqual(self.out("hdr", "--help"), self.out("help", "hdr"))
        self.assertEqual(self.out("help", "bar", "gpus").count("atom bar"), 1)
        self.assertGreater(self.out("help", "bar").count("atom bar"), 5)
        self.assertIn("atom release", self.out("help", "all"))

    def test_the_word_rice_is_nobody_s_business(self):
        """What the command prints says Atom (paths and ids keep their names)."""
        text = rice.__doc__.split("Writes / applies:")[0]
        self.assertEqual(re.findall(r".*(?<![\w./~-])rice(?![\w/.-]).*|.*rice\.py.*", text), [])

    def test_a_panel_by_its_name(self):
        self.assertIn("Control Center", self.out("open"))
        for args, sent in ((("control",), {"panel": "control", "screen": ""}), (("control center", "--screen", "DP-2"), {"panel": "control", "screen": "DP-2"}),
                           (("power",), {"panel": "power", "screen": ""})):
            with mock.patch("atom.bar.post") as post:
                self.assertIsNone(self.run_cli("open", *args)[0])
            self.assertEqual(post.call_args.args, (sent, "open"))
        for no in ("calendr", "welcome"):                               # (that one opens by itself)
            with mock.patch("atom.bar.post") as post:
                self.assertIn("No panel is called", self.run_cli("open", no)[0])
            post.assert_not_called()

    def test_materials_by_the_names_on_the_page(self):
        from atom import materials, options
        for said, is_ in (("Blur", "clear"), ("clear", "none"), ("Clear", "none"), ("sanded glass", "matte"), ("Sanded-Glass", "matte"), ("matte", "matte"),
                          ("liquid", "liquid"), ("none", "none"), ("blurr", None), ("", None)):
            self.assertEqual(materials.find(said), is_, said)
        ss = [{"name": "DP-1", "id": "A"}, {"name": "DP-2", "id": "B"}]
        for args, mid, parts, ids in ((("taskbar", "blur"), "clear", ["taskbar"], None), (("panels,launcher", "Sanded", "glass", "--screen", "DP-2"), "matte", ["panels", "launcher"], ["B"]),
                                      (("clear",), "none", list(materials.PARTS), None), (("everywhere", "satin", "--screen", "all"), "satin", list(materials.PARTS), None),
                                      (("--id", "--part", "sheets", "clear"), "clear", ["panels"], None)):
            with mock.patch.object(rice.screens, "screens", return_value=ss), mock.patch.object(options, "change") as change:
                self.assertFalse(self.run_cli("material", *args)[0], args)
            self.assertEqual(change.call_args.args[:2], ({f"{p}.material": mid for p in parts}, ids), args)
        with mock.patch.object(rice.screens, "screens", return_value=ss):
            self.assertEqual(self.run_cli("material", "blurr")[0], "No material is called “blurr”. Did you mean “Blur”?")
            self.assertEqual(self.run_cli("material", "taskbr", "blur")[0], "No place is called “taskbr”. Did you mean “taskbar”?")

    def test_words_in_a_terminal_and_json_elsewhere(self):
        from atom import told
        st = {"mode": "managed", "current": "1.0.0", "latest": "1.1.0", "newer": True, "available": True, "channel": "beta", "summary": "Rounder corners", "blockers": [], "warnings": []}
        said = lambda tty, as_json=False: self.said(lambda: told.answer(st, told.update), tty, as_json)
        self.assertEqual(said(True).splitlines(), ["Atom Desktop 1.1.0 is out; you have 1.0.0.", "  Rounder corners", "Update with: atom update start"])
        self.assertEqual(json.loads(said(False)), st)
        self.assertEqual(json.loads(said(True, True)), st)

    def said(self, run, tty, as_json):
        from atom import told
        out = io.StringIO()
        out.isatty = lambda: tty
        with contextlib.redirect_stdout(out), mock.patch.object(told, "AS_JSON", as_json):
            run()
        return out.getvalue()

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
        have = set(re.findall(r'\barg == "([a-z][\w-]*)"', src)) | {words[0] for words in SHORT}
        for group in re.findall(r"\barg in \(([^)]*)\)", src):
            have |= set(re.findall(r'"([a-z][\w-]*)"', group))
        self.assertGreater(len(have), 25)
        self.assertEqual(have - set(rice.commands()) - {"help", "top"}, set())
        self.assertEqual(set(rice.commands()) - have, set())
        self.assertEqual(rice._SHORT_VERBS, {words[0] for words in SHORT})

    def test_every_command_with_a_way_back_keeps_one(self):
        src = (ROOT / "atom/undo.py").read_text()
        src = src[src.index("def change("):src.index("def _try(")]
        kept = set(re.findall(r'\barg == "([a-z][\w-]*)"', src))
        for group in re.findall(r"\barg in \(([^)]*)\)", src):
            kept |= set(re.findall(r'"([a-z][\w-]*)"', group))
        self.assertGreater(len(kept), 4)
        self.assertEqual(rice._UNDO_VERBS, kept)
        for picture in ("a.PNG", "~/Pictures/a", "./somewhere"):
            self.assertTrue(rice._may_undo(picture), picture)

    def test_one_kind_of_add_on_is_read_as_all_of_them_are(self):
        from atom import addons
        for kind in addons.KINDS:
            self.assertEqual([t.key for a in addons._own(("modules", addons._OWN_KIND[kind]))[0] for t in a.of(kind)] if kind in addons._OWN_KIND else [],
                             [t.key for a in addons.own() for t in a.of(kind)] if kind in addons._OWN_KIND else [], kind)

    def _imported_by(self, *args):
        """(atom.* modules, all modules) loaded by running `rice.main(args)` in a clean Python process."""
        env = os.environ | {"HOME": str(self.tmp / "home"), "XDG_CONFIG_HOME": str(self.tmp / "home/.config"),
                            "XDG_CACHE_HOME": str(self.tmp / "home/.cache")}
        code = (
            "import contextlib, io, json, sys; "
            f"sys.path.insert(0, {str(ROOT)!r}); "
            "import rice; "
            "buf = io.StringIO()\n"
            "with contextlib.redirect_stdout(buf):\n"
            "    try:\n"
            f"        rice.main({list(args)!r})\n"
            "    except SystemExit as e:\n"
            "        assert e.code in (None, 0), f'exit {e.code}'\n"
            "mods = sorted(sys.modules)\n"
            "print(json.dumps({'atom': [m for m in mods if m == 'atom' or m.startswith('atom.')], 'all': mods, 'out': buf.getvalue()}))"
        )
        r = subprocess.run([sys.executable, "-c", code], env=env, capture_output=True, text=True, check=True)
        return json.loads(r.stdout)

    def test_get_and_help_import_lazily(self):
        heavy_stdlib = {"logging", "tempfile", "shutil", "subprocess", "hashlib", "http", "ssl", "urllib",
                        "tarfile", "zipfile", "configparser", "difflib", "dbus", "PIL", "numpy", "concurrent"}

        help_res = self._imported_by("--help")
        self.assertLessEqual(set(help_res["atom"]), {"atom", "atom.told"})
        self.assertEqual(heavy_stdlib & set(help_res["all"]), set())

        fixed_res = self._imported_by("get", "strip.look")
        allowed_fixed = {"atom", "atom.util", "atom.told", "atom.lights", "atom.tokens",
                         "atom.options", "atom.options.kinds", "atom.options.stores",
                         "atom.options.table", "atom.options.commands", "atom.options.format"}
        self.assertLessEqual(set(fixed_res["atom"]), allowed_fixed)
        self.assertEqual(heavy_stdlib & set(fixed_res["all"]), set())

        mat_res = self._imported_by("get", "taskbar.material")
        allowed_mat = allowed_fixed | {"atom.addons", "atom.addons.format", "atom.addons.kinds",
                                       "atom.addons.reader", "atom.addons.store", "atom.caps", "atom.material_kit"}
        self.assertLessEqual(set(mat_res["atom"]), allowed_mat)
        self.assertEqual(heavy_stdlib & set(mat_res["all"]), set())
        self.assertIn("* solid", mat_res["out"])


if __name__ == "__main__":
    unittest.main()
