"""The looks that come with Atom (atom/presets.py READY), the top strip's own settings (atom/strip.py) and the way into the
place where both are tried on (`rice.py look edit`)."""
import json
import re
import sys
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tests"))
import test_undo  # noqa: E402
from atom import bar, materials, presets, strip, util, widgets  # noqa: E402


class Ready(test_undo.Desk):
    def test_each_wears_what_there_is(self):
        styles = {s["id"]: {o["key"]: o["values"] for o in s["options"]} for s in widgets.styles()}
        for r in presets.READY:
            with self.subTest(r["name"]):
                self.assertEqual(set(r["materials"]), set(materials.PARTS))
                self.assertTrue(all(materials.valid(m) == m for m in r["materials"].values()))
                self.assertTrue(all(v in styles[r["bar"]["style"]][k] for k, v in r["bar"]["options"].items()))
                self.assertEqual(len(r["name"].split()), 2)
        self.assertEqual(len({json.dumps([r["bar"], r["materials"]], sort_keys=True) for r in presets.READY}), len(presets.READY))

    def test_worn_on_one_screen_leaves_the_other_the_wallpapers_and_the_colours(self):
        util.patch_settings({"material_places": {"taskbar": {"tint": "accent"}}})
        materials.choose("satin", ["windows"], ["Q", "L"], self.ss)
        before, colours = self.files(), presets.overrides()
        self.assertIsNone(self.rice("look", "wear", "northern-light", "--screen", "DP-1")[1])
        now = materials.of_screens(self.ss)
        self.assertEqual(set(now["Q"].values()), {"aurora"})
        self.assertEqual(now["L"]["windows"], "satin")
        self.assertEqual([b["style"] for b in self.bars], ["islands", "islands"])
        self.assertEqual(json.loads(self.bars[0]["styleOptions"]), {"corner": "round", "gap": "wide"})
        self.assertEqual(self.bars[1]["styleOptions"], "")
        self.assertEqual((materials.modifiers("taskbar", display="Q")["tint"], materials.modifiers("taskbar", display="L")["tint"]), ("", "accent"))
        self.assertEqual((self.files()[1], self.files()[2], presets.overrides()), (before[1], before[2], colours))
        self.rice("undo")
        self.assertEqual(self.files(), before)

    def test_walking_them_is_one_step(self):
        for r in presets.READY[:3]:
            self.rice("look", "wear", r["id"])
        self.assertEqual([s["what"] for s in test_undo.undo.load()["steps"]], ["“Frosted glass”"])

    def test_one_there_isnt(self):
        self.assertIn("no look", self.rice("look", "wear", "nothing")[1])
        self.assertEqual(test_undo.undo.load()["steps"], [])


class Strip(test_undo.Desk):
    def test_a_choice_is_what_every_taskbar_reads_and_leaves_the_icons_own(self):
        util.save_json(util.STATE / "glimpse.json", {"launcherMark": "glow", "stripHeight": 6})
        self.assertIsNone(self.rice("top", "strip", "look=line", "height=99", "music=off")[1])
        self.assertEqual(util.load_json(util.STATE / "glimpse.json"),
                         {"launcherMark": "glow", "stripHeight": 16, "glimpseStyle": "hairline", "showMedia": False})
        self.assertEqual({k: strip.now()[k] for k in ("show", "look", "height", "names")}, {"show": True, "look": "hairline", "height": 16, "names": False})

    def test_a_word_it_doesnt_know(self):
        for bad in ("look=dots", "show=maybe", "height=tall", "width=3", "names"):
            self.assertIn("top strip:", str(self.rice("top", "strip", bad)[1]))
        self.assertFalse((util.STATE / "glimpse.json").exists())

    def test_its_choices_are_glimpses(self):
        xml = (ROOT / "plasmoids/com.viviatech.glimpse/contents/config/main.xml").read_text()
        own = dict(re.findall(r'<entry name="(\w+)" type="\w+"><default>([^<]*)</default>', xml))
        for key, default, _ in strip.CHOICES.values():
            self.assertEqual(own[key], str(default).lower() if isinstance(default, bool) else str(default))


class WayIn(unittest.TestCase):
    def test_the_command_opens_the_place_it_names(self):
        import rice
        with mock.patch.object(bar, "post") as post:
            rice.main(["look", "edit", "strip", "--screen", "DP-1"])
            rice.main(["look", "edit"])
            with self.assertRaises(SystemExit):
                rice.main(["look", "edit", "nowhere"])
        self.assertEqual([c.args for c in post.call_args_list], [({"op": "edit", "tab": "strip", "screen": "DP-1"}, "look"),
                                                                 ({"op": "edit", "tab": "", "screen": ""}, "look")])


if __name__ == "__main__":
    unittest.main()
