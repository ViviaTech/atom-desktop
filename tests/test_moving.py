"""Wallpapers that move (atom/moving.py): a video's still stands in for it everywhere, taken once. ffmpeg is a stand-in here."""
import os
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

from PIL import Image

from atom import moving, util, walls
from atom.desk import show

FFMPEG = """#!/usr/bin/env python3
import sys
from pathlib import Path
from PIL import Image
a = sys.argv[1:]
f = Path(a[a.index("-i") + 1])
with open(f.parent.parent / "asked", "a") as said: said.write(f.name + " " + a[a.index("-ss") + 1] + "\\n")
if f.read_text() == "broken" or f.read_text() == "short" and a[a.index("-ss") + 1] == "1": sys.exit(1)
Image.new("RGB", (32, 18), "blue").save(a[-1], "JPEG")
"""


class Moving(unittest.TestCase):
    def setUp(self):
        self.home = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.walls = self.home / "walls"
        (self.home / "bin").mkdir()
        self.walls.mkdir()
        (self.home / "bin/ffmpeg").write_text(FFMPEG)
        (self.home / "bin/ffmpeg").chmod(0o755)
        self.enterContext(mock.patch.object(util, "HOME", self.home))
        self.enterContext(mock.patch.object(walls, "WALLDIR", self.walls))
        self.enterContext(mock.patch.dict(os.environ, {"PATH": f"{self.home / 'bin'}:{os.environ['PATH']}"}))
        Image.new("RGB", (32, 18), "red").save(self.walls / "sea.jpg")

    def video(self, name, text="fine"):
        f = self.walls / name
        f.write_text(text)
        return f

    def asked(self):
        return util.text(self.home / "asked").splitlines()

    def test_its_still_stands_in_for_it(self):
        sea, rain = self.video("sea.mp4"), self.video("rain.webm", "short")
        there = walls.walls()
        self.assertEqual([w.name for w in there], ["rain.webm.jpg", "sea.jpg", "sea.mp4.jpg"])
        self.assertEqual([moving.moves(w) for w in there], [rain, None, sea])
        self.assertEqual(self.asked().count("sea.mp4 1"), 1)
        self.assertEqual([walls.unusable(w) for w in [*there, sea]], [""] * 4)
        self.assertEqual(len({walls.thumb_file(w) for w in there}), 3)
        self.assertEqual(walls.pick(str(sea)), there[2])
        self.assertEqual(walls.pick("next", cur=there[0]), there[1])
        n = len(self.asked())
        walls.walls()
        self.assertEqual(len(self.asked()), n)          # (taken once)
        os.utime(sea, (time.time() + 60,) * 2)
        walls.walls()
        self.assertEqual(len(self.asked()), n + 1)      # (another video under that name)
        sea.unlink()
        self.assertIsNone(moving.moves(there[2]))       # (gone: the still is a picture like any other)
        self.assertEqual(walls.unusable(there[2]), "")

    def test_one_that_cant_be_read_is_left_out_and_asked_once(self):
        bad = self.video("bad.mov", "broken")
        self.assertEqual([[w.name for w in walls.walls()] for _ in range(2)], [["sea.jpg"]] * 2)
        self.assertEqual(self.asked(), ["bad.mov 1", "bad.mov 0"])
        self.assertIn("can't be read", walls.unusable(bad))
        with self.assertRaisesRegex(SystemExit, "can't be read"):
            walls.pick(str(bad))

    def test_without_ffmpeg_they_wait(self):
        rain = self.video("rain.mp4")
        self.assertEqual(walls.waiting(), 0)
        with mock.patch.object(moving, "can", lambda: False):
            self.assertEqual((walls.waiting(), [w.name for w in walls.walls()]), (1, ["sea.jpg"]))
            with self.assertRaisesRegex(SystemExit, "ffmpeg"):
                walls.pick(str(rain))
        self.assertEqual(len(walls.walls()), 2)         # (it wasn't held against the file)

    def test_the_desktop_plays_it_and_nothing_is_cut_out_of_the_widgets(self):
        still = moving.still(self.video("sea.mp4"))
        self.assertEqual(show._moves({"image": str(still)}), (self.walls / "sea.mp4").as_uri())
        self.assertEqual([show._moves({"image": i}) for i in (str(self.walls / "sea.jpg"), "", None)], ["", "", ""])

    def test_a_picture_from_elsewhere_joins_the_collection(self):
        away = self.home / "Downloads"
        away.mkdir()
        Image.new("RGB", (32, 18), "green").save(away / "sea.jpg")
        got = walls.keep(away / "sea.jpg")
        self.assertEqual((got, got.read_bytes()), (self.walls / "sea 2.jpg", (away / "sea.jpg").read_bytes()))
        self.assertEqual([walls.keep(away / "sea.jpg"), walls.keep(got)], [got, got])
        self.assertEqual(sorted(f.name for f in self.walls.iterdir()), ["sea 2.jpg", "sea.jpg"])
        (away / "words.jpg").write_text("no picture")
        with self.assertRaisesRegex(SystemExit, "can't be read"):
            walls.keep(away / "words.jpg")


if __name__ == "__main__":
    unittest.main()
