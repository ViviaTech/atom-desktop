"""The looks that come with Atom (atom/presets.py READY), the top strip's own settings and the way into the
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
from atom import bar, materials, options, presets, util, widgets  # noqa: E402


class Ready(test_undo.Desk):
    def test_each_wears_what_there_is(self):
        styles = {s["id"]: {o["key"]: o["values"] for o in s["options"]} for s in widgets.styles()}
        for r in presets.READY:
            with self.subTest(r["name"]):
                self.assertEqual(set(r["set"]), {f"{p}.material" for p in materials.PARTS})
                self.assertTrue(all(materials.valid(m) == m for m in r["set"].values()))
                self.assertTrue(all(v in styles[r["bar"]["style"]][k] for k, v in r["bar"]["options"].items()))
                self.assertEqual(len(r["name"].split()), 2)
        self.assertEqual(len({json.dumps([r["bar"], r["set"]], sort_keys=True) for r in presets.READY}), len(presets.READY))

    def test_worn_on_one_screen_leaves_the_other_the_wallpapers_and_the_colours(self):
        options.put({"taskbar.tint": "accent", "windows.material": "satin"})
        before, colours = self.files(), presets.overrides()
        self.assertIsNone(self.rice("look", "wear", "northern-light", "--screen", "DP-1")[1])
        self.assertEqual(set(materials.of("Q").values()), {"aurora"})
        self.assertEqual(materials.of("L")["windows"], "satin")
        self.assertEqual([b["style"] for b in self.bars], ["islands", "islands"])
        self.assertEqual(json.loads(self.bars[0]["styleOptions"]), {"corner": "round", "gap": "wide"})
        self.assertEqual(self.bars[1]["styleOptions"], "")
        self.assertEqual((options.get("taskbar.tint", "Q"), options.get("taskbar.tint", "L")), ("", "accent"))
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
        self.assertEqual([options.get(f"strip.{k}") for k in ("show", "look", "height", "names", "music")], [True, "line", 16, False, False])

    def test_a_word_it_doesnt_know(self):
        for bad, says in (("look=dots", "one of pills, line"), ("show=maybe", "on or off"), ("height=tall", "a number from 3 to 16"),
                          ("width=3", "no setting 'strip.width'"), ("names", "atom top strip [KEY=VALUE...]")):
            self.assertIn(says, str(self.rice("top", "strip", bad)[1]))
        self.assertFalse((util.STATE / "glimpse.json").exists())

    def test_its_choices_are_glimpses(self):
        xml = (ROOT / "plasmoids/com.viviatech.glimpse/contents/config/main.xml").read_text()
        own = dict(re.findall(r'<entry name="(\w+)" type="\w+"><default>([^<]*)</default>', xml))
        for o in options.TABLE:
            if o.store == "strip":
                word = options.STORES["strip"].SAYS.get(o.path, {}).get(o.default, o.default) if isinstance(o.default, str) else o.default
                self.assertEqual(own[o.key], str(word).lower() if isinstance(word, bool) else str(word), o.path)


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
