"""The Theme page's small pictures: `rice.py page` answers without making any, its background job makes them and says so."""
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from PIL import Image

from atom import presets, theme, undo, util, walls


class Thumbs(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory()
        self.addCleanup(t.cleanup)
        d = self.d = Path(t.name)
        for name, v in (("THUMBS", d / "thumbs"), ("MADE", d / "thumbs.json"), ("WALLDIR", d)):
            p = mock.patch.object(walls, name, v)
            p.start()
            self.addCleanup(p.stop)
        for i, c in enumerate(((220, 30, 40), (30, 60, 220), (20, 160, 90))):
            Image.new("RGB", (640, 360), c).save(d / f"{i}.jpg")
        self.imgs = [d / f"{i}.jpg" for i in range(3)]

    def made(self):
        return json.loads(walls.MADE.read_text())["made"]

    def test_the_missing_ones_are_made_and_named(self):
        self.assertFalse(any(map(walls.has_thumb, self.imgs)))
        broken = self.d / "broken.png"
        broken.write_bytes(b"not a picture")
        walls.make_thumbs([*self.imgs, broken, self.imgs[0]])
        self.assertTrue(all(map(walls.has_thumb, self.imgs)))
        self.assertEqual(sorted(self.made()), [str(walls.thumb_file(i)) for i in self.imgs])       # (the broken one isn't there)
        self.assertFalse(walls.has_thumb(broken))
        with Image.open(walls.thumb_file(self.imgs[0])) as im:
            self.assertEqual(im.size, (480, 270))

    def test_only_what_is_missing_or_older_is_made_again(self):
        walls.make_thumbs(self.imgs)
        later = walls.thumb_file(self.imgs[1]).stat().st_mtime + 60
        os.utime(self.imgs[1], (later, later))
        with mock.patch.object(walls, "thumb", wraps=walls.thumb) as thumb:
            walls.make_thumbs(self.imgs)
        self.assertEqual([c.args[0] for c in thumb.call_args_list], [self.imgs[1]])
        # the page that asked before still reads the others here
        self.assertLessEqual({str(walls.thumb_file(i)) for i in (self.imgs[0], self.imgs[2])}, set(self.made()))

    def test_nothing_to_make_says_nothing(self):
        walls.make_thumbs(self.imgs)
        walls.MADE.unlink()
        walls.make_thumbs(self.imgs)
        self.assertFalse(walls.MADE.exists())

    def test_what_the_page_shows_comes_first(self):
        looks = [{"name": "one", "layout": [{"image": str(self.imgs[2])}, {"image": "/gone.jpg"}]}]
        with mock.patch.object(presets, "presets", lambda: looks), mock.patch.object(undo, "desks", list):
            self.assertEqual(theme.pictures([{"image": str(self.imgs[1])}, {"image": ""}]), [self.imgs[1], self.imgs[2], self.imgs[0]])

    def test_the_page_makes_none(self):
        """What it lists as pending is what isn't there; the thumbs it names are where they'll be."""
        ss = [{"name": "DP-1", "id": "a", "image": str(self.imgs[0]), "main": True, "x": 0, "y": 0, "w": 1, "h": 1}]
        walls.thumb(self.imgs[0])
        with mock.patch.object(util, "make", side_effect=AssertionError("the page made a picture")), \
                mock.patch.object(presets, "presets", lambda: [{"name": "x", "layout": [{"id": "a", "image": str(self.imgs[1])}]}]), \
                mock.patch.object(presets, "current_theme", return_value=""), mock.patch.object(undo, "desks", list):
            info = theme.presets_info(ss)[0]
            pending = [str(walls.thumb_file(i)) for i in theme.pictures(ss) if not walls.has_thumb(i)]
        self.assertEqual(info["thumbs"], {"DP-1": str(walls.thumb_file(self.imgs[1]))})
        self.assertEqual(pending, [str(walls.thumb_file(i)) for i in self.imgs[1:]])


if __name__ == "__main__":
    unittest.main()
