"""A Razer keyboard's one-time setup (bin/rgb.py setup): what root is asked to do, once, and how it ends. pkexec and udevadm
are stand-ins on PATH, the rule lands in a throwaway folder: nothing here asks for a password or touches a keyboard."""
import os
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import api  # noqa: F401  (puts the repo on sys.path)
from atom import util

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "bin"))
import rgb  # noqa: E402


class Setup(unittest.TestCase):
    def setUp(self):
        self.t = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.asked, self.lit = self.t / "asked", []
        self.ready = False
        for p in (mock.patch.dict(os.environ, PATH=f"{self.t}:/usr/bin:/bin"), mock.patch.object(util, "STATE", self.t),
                  mock.patch.object(util, "_locks", {}), mock.patch.object(rgb, "devices", self.devices),
                  mock.patch.object(rgb, "apply", lambda cfg, only, force: self.lit.append((only, force)) or [])):
            self.enterContext(p)

    def devices(self):
        return [{"id": "laptop", "name": "Laptop", "connected": False, "ready": False},
                {"id": "razer", "name": "Razer X", "connected": True, "ready": self.ready or (self.t / "given").exists()}]

    def pkexec(self, body):
        f = self.t / "pkexec"
        f.write_text(f'#!/bin/sh\nprintf "%s\\n" "$@" > {self.asked}\n{body}\n')
        f.chmod(0o755)

    def test_once_with_a_password_then_it_shines(self):
        self.pkexec(f"touch {self.t}/given")
        self.assertEqual(rgb.setup(), (True, "Its keys wear your colours now."))
        self.assertEqual(self.asked.read_text().splitlines(), ["/bin/sh", "-c", *rgb.ROOT_STEP.splitlines()])
        self.assertEqual(self.lit, [("razer", True)])

    def test_nothing_to_ask_for_when_it_works_already(self):
        self.pkexec("")
        self.ready = True
        self.assertTrue(rgb.setup()[0])
        self.assertFalse(self.asked.exists())

    def test_how_it_ends_otherwise_in_words(self):
        for body, says in (("exit 126", "no password"), ("exit 127", "didn't allow"), ("echo no space >&2; exit 1", "Atom's log"),
                           ("exit 0", "unplug the keyboard")):
            with self.subTest(body):
                self.pkexec(body)
                ok, said = rgb.setup(wait=0)
                self.assertFalse(ok)
                self.assertIn(says, said)
                self.assertNotIn("no space", said)
        (self.t / "pkexec").unlink()
        with mock.patch.dict(os.environ, PATH=str(self.t)):
            self.assertIn("didn't allow", rgb.setup()[1])
        self.assertEqual(self.lit, [])

    def test_what_root_does(self):
        """The command is a constant: run here with its folder swapped, it leaves one readable rule per keyboard and tells udev."""
        udev = self.t / "udevadm"
        udev.write_text(f'#!/bin/sh\necho "$@" >> {self.t}/told\n')
        udev.chmod(0o755)
        rules = self.t / "etc/rules.d"
        self.assertEqual(rgb.ROOT_STEP.count(str(Path(rgb.RULE_PATH).parent)), 4)
        step = rgb.ROOT_STEP.replace(str(Path(rgb.RULE_PATH).parent), str(rules))
        for _ in range(2):                                      # (a second time: the same)
            subprocess.run(["/bin/sh", "-c", step], check=True)
            f = rules / Path(rgb.RULE_PATH).name
            self.assertEqual(f.read_text().splitlines(), [rgb.RULE % pid for pid in rgb.RAZER])
            self.assertEqual(stat.S_IMODE(f.stat().st_mode), 0o644)
            self.assertEqual([p.name for p in rules.iterdir()], [f.name])
        self.assertEqual((self.t / "told").read_text().splitlines()[:2], ["control --reload", "trigger --subsystem-match=hidraw"])
