"""The Atom Bar's Python side (atom/bar.py): templates, and the plasmashell scripts that list, create, re-lay and
configure Atom bars, run against a stand-in for Plasma's scripting API (tests/scripting/plasma.qml, offscreen
qml6). Nothing here touches plasmashell."""
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
import added  # noqa: E402
from atom import addons, bar, barkeep, util, widgets  # noqa: E402

QML6 = shutil.which("qml6") or next((p for p in ("/usr/lib/qt6/bin/qml",) if Path(p).exists()), None)
TILING_ON = {"modules": {"tiling": {"mode": "on"}}}
GLIMPSE = "com.viviatech.glimpse"


def run(js, state):
    """Runs a plasmashell script against `state` (tests/scripting/plasma.qml): (printed lines, state after)."""
    with tempfile.TemporaryDirectory() as d:
        (Path(d) / "s.js").write_text(js)
        (Path(d) / "state.json").write_text(json.dumps(state))
        env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_FORCE_STDERR_LOGGING="1", QML_XHR_ALLOW_FILE_READ="1")
        out = subprocess.run([QML6, str(ROOT / "tests/scripting/plasma.qml"), "--", f"{d}/s.js", f"{d}/state.json"],
                             env=env, capture_output=True, text=True, timeout=60)
    line = next((l for l in (out.stdout + out.stderr).splitlines() if "SCRIPTING " in l), None)
    if line is None:
        raise AssertionError("the stand-in printed nothing:\n" + (out.stdout + out.stderr)[-2000:])
    r = json.loads(line.split("SCRIPTING ", 1)[1])
    if r["error"]:
        raise AssertionError(f"the script failed: {r['error']}")
    return r["printed"], r["state"]


def screens(n=1):
    return [[i * 2226, 0, 2226, 1252] for i in range(n)]


def kde_panel(pid=1, screen=0, pins="applications:org.kde.konsole.desktop"):
    return {"id": pid, "type": "org.kde.panel", "screen": screen, "location": "bottom", "height": 52,
            "widgets": [{"id": pid * 20 + 2, "type": "com.viviatech.launcher"},
                        {"id": pid * 20 + 3, "type": GLIMPSE, "config": {"General": {"launchers": pins}}}]}


def typed(panel):
    """A panel's saved Layout with each id as its widget's plugin (what tests compare)."""
    types = {w["id"]: w["type"] for w in panel["widgets"]}
    layout = json.loads(panel["config"]["General"]["Layout"])
    return {"zones": {z: [[isl["id"], [types[i] for i in isl["items"]], isl["props"]] for isl in islands]
                      for z, islands in layout["zones"].items()},
            "stash": [types[i] for i in layout["stash"]]}


class Roles(unittest.TestCase):
    """Plasma's "Show Alternatives" swaps widgets that say they play the same role (X-Plasma-Provides)."""
    def provides(self, name):
        return json.loads((ROOT / "plasmoids" / name / "metadata.json").read_text()).get("X-Plasma-Provides")

    def test_status_and_quick_settings_swap(self):
        self.assertTrue(self.provides("com.viviatech.status"))
        self.assertEqual(self.provides("com.viviatech.status"), self.provides("com.viviatech.quick"))

    def test_the_others_play_plasmas_roles(self):
        self.assertIn("org.kde.plasma.time", self.provides("com.viviatech.clock"))
        for name in ("sysstats", "network", "storage"):
            self.assertIn("org.kde.plasma.systemmonitor", self.provides("com.viviatech." + name))


class Templates(unittest.TestCase):
    def test_default_template_is_todays_bar(self):
        t = bar.default_template(TILING_ON)
        self.assertEqual(bar.check_template(t), [])
        self.assertEqual([i["id"] for i in t["zones"]["start"]], ["launcher", "pins"])
        self.assertEqual([i["id"] for i in t["zones"]["end"]], ["meters", "status", "clock"])
        self.assertEqual(t["zones"]["start"][0]["props"], {"role": "jewel"})
        self.assertEqual(t["zones"]["end"][0]["widgets"][-1], "com.viviatech.sysstats")
        self.assertEqual(t["zones"]["end"][1]["widgets"], ["com.viviatech.status", "com.viviatech.tiling",
                                                           "com.viviatech.session"])
        self.assertEqual(t["stash"], [])

    def test_arrangements(self):
        found = {a["id"]: a for a in bar.arrangements(TILING_ON)}
        self.assertEqual(list(found)[:3], ["atom", "centred", "quiet"])
        self.assertEqual(found["atom"]["template"], bar.default_template(TILING_ON))
        for a in found.values():
            self.assertEqual(bar.check_template(a["template"]), [], a["id"])
            self.assertTrue(a["name"] and a["line"], a["id"])
        self.assertEqual([i["id"] for i in found["centred"]["template"]["zones"]["center"]], ["pins"])
        self.assertEqual(found["quiet"]["template"]["zones"]["end"][0]["widgets"][0], "com.viviatech.quick")

    def test_a_style_brings_its_own_arrangements(self):
        zones = {"end": [{"id": "clock", "widgets": ["com.viviatech.clock"], "props": {}}]}
        style = {"kind": "style", "layouts": [{"id": "clock", "name": "Only a clock", "zones": zones}]}
        added.add(added.make(added.home(self) / "it", "marta.mine", [style]))
        own = bar.arrangements(TILING_ON)[3:]
        self.assertEqual([(a["id"], a["style"], a["name"]) for a in own], [("marta.mine/clock", "marta.mine", "Only a clock")])
        self.assertEqual(own[0]["template"]["zones"], {"start": [], "center": [], **zones})

    def test_tiling_off_leaves_it_out(self):
        off = {"modules": {"tiling": {"mode": "off"}}}
        t = bar.default_template(off)
        self.assertNotIn("com.viviatech.tiling", t["zones"]["end"][1]["widgets"])

    def test_check_template_names_the_problems(self):
        bad = bar.check_template({"zones": {"middle": [], "start": [{"id": "a", "widgets": [1]},
                                                                    {"id": "b", "widgets": ["x"], "props": []},
                                                                    {"id": "b", "widgets": ["y"]}]}, "stash": "x"})
        self.assertEqual(len(bad), 5, bad)
        self.assertTrue(any("middle" in b for b in bad))
        self.assertTrue(any("two islands" in b for b in bad))
        self.assertEqual(bar.check_template([]), bar.check_template(None))

    def test_template_of_a_listed_bar(self):
        b = {"kind": "atom", "widgets": [{"id": 5, "type": "a.x"}, {"id": 6, "type": "a.y"}, {"id": 7, "type": "a.z"}],
             "layout": json.dumps({"version": 1, "zones": {"start": [{"id": "i", "items": [5, 6], "props": {"k": 1}}],
                                                          "center": [], "end": []}, "stash": [7]})}
        self.assertEqual(bar.template_of(b), {"version": 1, "zones": {
            "start": [{"id": "i", "widgets": ["a.x", "a.y"], "props": {"k": 1}}], "center": [], "end": []},
            "stash": ["a.z"]})
        self.assertIsNone(bar.template_of({"widgets": [], "layout": "no"}))

    def test_styles_have_a_style_qml(self):
        self.assertIn("islands", bar.style_ids())
        for t in addons.things("style"):
            self.assertTrue(t.file.is_file(), t.key)

    def test_window_values_from_words(self):
        self.assertEqual(bar.parse_values(["location=top", "thickness=44", "floating=off", "screen=DP-2"]),
                         {"location": "top", "thickness": 44, "floating": False, "screen": "DP-2"})
        for words in (["colour=red"], ["thickness=wide"], ["floating=maybe"], ["location"],
                      ["location=mars"], ["alignment=middle"], ["lengthMode=wide"], ["hiding=fly"],
                      ["opacity=glass"], ["thickness=0"], ["thickness=-5"], ["offset=-1"]):
            with self.assertRaises(ValueError, msg=words):
                bar.parse_values(words)

    def test_window_keys_are_the_bridges(self):
        # qml/AtomBar/bridge.js KEYS + what PanelBridge.set() takes besides, and its ENUMS
        js = (ROOT / "qml/AtomBar/bridge.js").read_text()
        start = js.index("var KEYS = [") + len("var KEYS = ")
        keys = json.loads(js[start:js.index("]", start) + 1].replace("\n", " "))
        self.assertEqual(set(bar.WINDOW_KEYS), set(keys) | {"focusShortcut"})
        estart = js.index("var ENUMS = {") + len("var ENUMS = ")
        raw = js[estart:js.index("}", estart) + 1]
        for k, vals in bar.WINDOW_ENUMS.items():
            self.assertIn(f"{k}: {json.dumps(list(vals))}", raw)


@unittest.skipUnless(QML6, "needs qml6 (qt6-declarative)")
class Scripts(unittest.TestCase):
    def test_create_lays_out_a_new_bar(self):
        state = {"screens": screens(2), "panels": [kde_panel()]}
        t = bar.default_template(TILING_ON)
        printed, after = run(bar.layout_script(t, create={"screen": 1, "location": "bottom", "height": 52},
                                               style="islands"), state)
        r = json.loads(printed[-1])
        new = next(p for p in after["panels"] if p["id"] == r["id"])
        self.assertEqual((new["type"], new["screen"], new["location"], new["height"], new["floating"], new["lengthMode"]),
                         (bar.CONTAINER, 1, "bottom", 52, False, "fill"))
        flat = [w for z in bar.ZONES for isl in t["zones"][z] for w in isl["widgets"]] + t["stash"]
        self.assertEqual([w["type"] for w in new["widgets"]], flat)
        self.assertEqual(r["widgets"], [w["id"] for w in new["widgets"]])
        self.assertEqual(r["stashed"], [])
        self.assertEqual(typed(new), {"zones": {z: [[i["id"], i["widgets"], i["props"]] for i in t["zones"][z]]
                                                for z in bar.ZONES}, "stash": t["stash"]})
        g = new["config"]["General"]
        self.assertEqual(g["AppletOrder"], ";".join(str(i) for i in r["widgets"]))
        self.assertEqual(g["Style"], "islands")
        self.assertEqual(new["reloaded"], 1)
        glimpse = next(w for w in new["widgets"] if w["type"] == GLIMPSE)
        self.assertEqual(glimpse["config"]["General"]["launchers"], ["applications:org.kde.konsole.desktop"])

    def test_apply_reuses_adds_and_stashes(self):
        atom = {"id": 3, "type": bar.CONTAINER, "screen": 0, "location": "bottom", "height": 52,
                "widgets": [{"id": 70, "type": "com.viviatech.clock"}, {"id": 71, "type": "org.kde.plasma.kickoff"},
                            {"id": 72, "type": "com.viviatech.launcher"}]}
        t = {"zones": {"start": [{"id": "launcher", "widgets": ["com.viviatech.launcher"], "props": {"role": "jewel"}}],
                       "end": [{"id": "clock", "widgets": ["com.viviatech.clock", "org.kde.plasma.digitalclock"]}]},
             "stash": []}
        printed, after = run(bar.layout_script(t, bar_id=3), {"screens": screens(), "panels": [atom]})
        r = json.loads(printed[-1])
        self.assertEqual(r["stashed"], [71])
        p = after["panels"][0]
        self.assertEqual(typed(p), {"zones": {"start": [["launcher", ["com.viviatech.launcher"], {"role": "jewel"}]],
                                              "center": [], "end": [["clock", ["com.viviatech.clock",
                                                                               "org.kde.plasma.digitalclock"], {}]]},
                                    "stash": ["org.kde.plasma.kickoff"]})
        self.assertEqual(json.loads(p["config"]["General"]["Layout"])["zones"]["start"][0]["items"], [72])
        self.assertNotIn("Style", p["config"]["General"])          # (no style asked: it keeps its own)
        self.assertEqual(len(p["widgets"]), 4)                      # one added, none removed

    def test_refusals(self):
        state = {"screens": screens(), "panels": [kde_panel(), dict(kde_panel(2), type=bar.CONTAINER, screen=4)]}
        t = bar.default_template(TILING_ON)
        for kw, why in (({"bar_id": 1}, "no Atom bar 1"), ({"bar_id": 9}, "no Atom bar 9"),
                        ({"bar_id": 2}, "its screen is unplugged"),
                        ({"create": {"screen": 3, "location": "top", "height": 40}}, "no screen 3")):
            printed, after = run(bar.layout_script(t, **kw), state)
            self.assertEqual(json.loads(printed[-1]), {"error": why})
            self.assertEqual(len(after["panels"]), 2)

    def test_list_skips_unplugged_screens(self):
        atom = {"id": 3, "type": bar.CONTAINER, "screen": 1, "location": "top", "height": 40,
                "config": {"General": {"Layout": "{}", "Style": "islands", "AppletOrder": "61"}},
                "widgets": [{"id": 61, "type": "com.viviatech.clock"}]}
        gone = dict(kde_panel(5), screen=2)
        printed, _ = run(util.script("atombar-list", container=bar.CONTAINER),
                         {"screens": screens(2), "panels": [kde_panel(), atom, gone]})
        out = json.loads(printed[-1])
        self.assertEqual([(b["id"], b["kind"]) for b in out], [(1, "kde"), (3, "atom")])
        a = out[1]
        self.assertEqual((a["screen"], a["geometry"], a["location"], a["style"], a["order"], a["widgets"]),
                         (1, [2226, 0, 2226, 1252], "top", "islands", "61", [{"id": 61, "type": "com.viviatech.clock"}]))
        self.assertNotIn("layout", out[0])

    def test_list_reads_windowsgobelow_and_focus_shortcut(self):
        p3 = {"id": 3, "type": bar.CONTAINER, "screen": 0, "location": "bottom", "height": 48, "hiding": "none",
              "config": {"General": {"Layout": "{}", "Style": "islands"}, "Shortcuts": {"global": "Meta+Alt+B"}}, "widgets": []}
        p4 = {"id": 4, "type": bar.CONTAINER, "screen": 1, "location": "top", "height": 48, "hiding": "none",
              "config": {"General": {"Layout": "{}", "Style": "islands"}}, "widgets": []}
        p6 = {"id": 6, "type": bar.CONTAINER, "screen": 1, "location": "left", "height": 48, "hiding": "autohide",
              "config": {"General": {"Layout": "{}", "Style": "islands"}}, "widgets": []}
        gone = {"id": 9, "type": bar.CONTAINER, "screen": 3, "location": "bottom", "height": 48, "hiding": "none", "widgets": []}
        cfg = {"plasmashellrc": {"PlasmaViews/Panel 3": {"panelVisibility": "3"}, "PlasmaViews/Panel 4": {"panelVisibility": "0"},
                                 "PlasmaViews/Panel 6": {"panelVisibility": "3"}}}
        printed, _ = run(util.script("atombar-list", container=bar.CONTAINER, button=bar.buttons.WIDGET),
                         {"screens": screens(2), "panels": [p3, p4, p6, gone], "config": cfg})
        by = {b["id"]: b["window"] for b in json.loads(printed[-1])}
        self.assertEqual(set(by), {3, 4, 6})
        self.assertEqual((by[3]["hiding"], by[3]["focusShortcut"]), ("windowsgobelow", "Meta+Alt+B"))
        self.assertEqual((by[4]["hiding"], by[4]["focusShortcut"]), ("none", ""))
        self.assertEqual((by[6]["hiding"], by[6]["focusShortcut"]), ("autohide", ""))

    def test_config_writes_atom_bars_only(self):
        a = lambda i: {"id": i, "type": bar.CONTAINER, "screen": 0, "location": "bottom", "height": 52, "widgets": []}
        state = {"screens": screens(), "panels": [kde_panel(), a(3), a(4)]}
        js = util.script("atombar-config", container=bar.CONTAINER, ids=[4], values={"Style": "islands"})
        printed, after = run(js, state)
        self.assertEqual(json.loads(printed[-1]), [4])
        self.assertEqual([p.get("config", {}).get("General", {}).get("Style") for p in after["panels"]],
                         [None, None, "islands"])
        printed, after = run(util.script("atombar-config", container=bar.CONTAINER, ids=[], values={"Style": "x"}), state)
        self.assertEqual(json.loads(printed[-1]), [3, 4])

    def test_clock_sizes_skips_unplugged_screens(self):
        clock = lambda pid, scr: {"id": pid, "type": bar.CONTAINER, "screen": scr, "location": "bottom", "height": 48,
                                  "widgets": [{"id": pid * 10, "type": "org.kde.plasma.digitalclock", "config": {"Appearance": {"fontSize": 11}}}]}
        _, after = run(util.script("clock-sizes", want={"3": 14, "5": 14}),
                       {"screens": screens(1), "panels": [clock(3, 0), clock(5, 2)]})
        self.assertEqual(after["panels"][0]["widgets"][0]["config"]["Appearance"]["fontSize"], 14)
        self.assertEqual(after["panels"][1]["widgets"][0]["config"]["Appearance"]["fontSize"], 11)


class Command(unittest.TestCase):
    """`rice.py bar ...` with bars() and the writes stood in for."""

    def setUp(self):
        self.listed = [
            {"id": 1, "kind": "kde", "type": "org.kde.panel", "screen": 0, "location": "bottom", "widgets": [{"id": 2, "type": "x"}]},
            {"id": 3, "kind": "atom", "type": bar.CONTAINER, "screen": 1, "location": "top", "style": "islands",
             "widgets": [{"id": 61, "type": "com.viviatech.clock"}],
             "layout": json.dumps({"zones": {"start": [], "center": [], "end": [{"id": "clock", "items": [61]}]}, "stash": []})}]
        self.calls = []
        data = Path(self.enterContext(tempfile.TemporaryDirectory()))            # (Atom's own widgets, whatever is installed here)
        (data / "plasma").mkdir()
        (data / "plasma/plasmoids").symlink_to(util.ROOT / "plasmoids")
        self.enterContext(mock.patch.object(widgets, "_data_dirs", lambda: [data]))
        self.saved = (bar.bars, bar.set_config, bar.post, bar.apply)
        bar.bars = lambda: self.listed
        bar.set_config = lambda ids, values: self.calls.append(("config", ids, values)) or ids
        bar.post = lambda c: self.calls.append(("post", c))
        bar.apply = lambda i, t, style=None, config=None: self.calls.append(("apply", i, t)) or {"id": i}

    def tearDown(self):
        bar.bars, bar.set_config, bar.post, bar.apply = self.saved

    def cmd(self, *args):
        out = []
        code = bar.command(list(args), out=out.append)
        return code, out

    def test_list(self):
        code, out = self.cmd()
        self.assertEqual(code, 0)
        self.assertIn("KDE's panel", out[0])
        self.assertIn("islands", out[1])
        self.assertIn("clock", out[1])

    def test_style(self):
        self.assertEqual(self.cmd("style", "islands")[0], 0)
        self.assertEqual(self.calls[-1], ("config", [3], {"Style": "islands"}))
        # another style brings its window settings, and takes them away again
        self.assertEqual(self.cmd("style", "drawer")[0], 0)
        self.assertEqual(self.calls[-2], ("config", [3], {"Style": "drawer"}))
        self.assertEqual(self.calls[-1][1]["values"], {"floating": False, "floatingApplets": False, "lengthMode": "fit",
                                                       "alignment": "center", "hiding": "dodgewindows"})
        self.assertEqual(bar.style_window("drawer", "islands"), {"floating": False, "floatingApplets": False,
                                                                 "lengthMode": "fill", "alignment": "center", "hiding": "none"})
        self.assertEqual(bar.style_window("islands", "full")["opacity"], "opaque")
        # switching styles drops options invalid for the new style while keeping shared valid ones
        self.listed[1]["style"] = "bubbles"
        self.listed[1]["styleOptions"] = json.dumps({"corner": "pill", "gap": "wide"})
        self.calls.clear()
        self.assertEqual(self.cmd("style", "--bar", "3", "islands")[0], 0)
        self.assertEqual(self.calls[0], ("config", [3], {"Style": "islands", "StyleOptions": json.dumps({"gap": "wide"})}))
        with self.assertRaises(ValueError):
            self.cmd("style", "--bar", "1", "islands")              # (KDE's panel: not an Atom bar)
        with self.assertRaises(ValueError):
            self.cmd("style", "nope")

    def test_layout(self):
        code, out = self.cmd("layout")
        self.assertEqual(json.loads(out[0])["zones"]["end"][0]["widgets"], ["com.viviatech.clock"])
        with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as f:
            json.dump({"zones": {"start": [{"id": "a", "widgets": ["x.y"]}]}, "stash": []}, f)
        try:
            self.assertEqual(self.cmd("layout", "--bar", "3", f.name)[0], 0)
        finally:
            os.unlink(f.name)
        self.assertEqual(self.calls[-1][:2], ("apply", 3))

    def test_a_widget_comes_on(self):
        """`atom bar add`: into the island asked for, or one of its own; one of its kind that waits comes out of the stash."""
        self.listed[1]["widgets"].append({"id": 62, "type": "com.viviatech.sysstats"})
        self.listed[1]["layout"] = json.dumps({"zones": {"start": [], "center": [], "end": [{"id": "clock", "items": [61]}]}, "stash": [62]})
        self.assertEqual(self.cmd("add", "--island", "clock", "com.viviatech.session")[0], 0)
        self.assertEqual(self.calls[-1][2]["zones"]["end"][0]["widgets"], ["com.viviatech.clock", "com.viviatech.session"])
        self.assertEqual(self.calls[-1][2]["stash"], ["com.viviatech.sysstats"])
        self.assertEqual(self.cmd("add", "com.viviatech.sysstats")[0], 0)
        t = self.calls[-1][2]
        self.assertEqual((t["zones"]["center"], t["stash"]), ([{"id": "i1", "widgets": ["com.viviatech.sysstats"], "props": {}}], []))
        self.cmd("add", "--island", "clock:0", "com.viviatech.session")
        self.assertEqual(self.calls[-1][2]["zones"]["end"][0]["widgets"], ["com.viviatech.session", "com.viviatech.clock"])
        self.cmd("add", "--zone", "end:0", "com.viviatech.session")
        self.assertEqual([i["id"] for i in self.calls[-1][2]["zones"]["end"]], ["i1", "clock"])
        self.cmd("add", "--instead", "61", "com.viviatech.session")                    # (in its place, and that one waits)
        t = self.calls[-1][2]
        self.assertEqual((t["zones"]["end"][0]["widgets"], t["stash"]), (["com.viviatech.session"], ["com.viviatech.sysstats", "com.viviatech.clock"]))
        for wrong in (["nope"], ["--instead", "999", "com.viviatech.session"], ["--island", "nope", "com.viviatech.session"], ["--zone", "middle", "com.viviatech.session"], []):
            with self.subTest(wrong), self.assertRaises(ValueError):
                self.cmd("add", *wrong)

    def test_its_widgets_are_put_where_a_layout_says(self):
        """`atom bar arrange`: every widget of the bar once, the ones it doesn't name out of sight; nothing that isn't there."""
        self.listed[1]["widgets"].append({"id": 62, "type": "com.viviatech.sysstats"})
        want = {"zones": {"start": [{"id": "a", "items": [61], "props": {"role": "jewel"}}, {"id": "b", "items": []}]}}
        self.assertEqual(self.cmd("arrange", "--as", "Clock moved", json.dumps(want))[0], 0)
        _, ids, values = self.calls[-1]
        self.assertEqual((ids, values["AppletOrder"]), ([3], "61;62"))
        self.assertEqual(json.loads(values["Layout"]), {"version": 1, "stash": [62], "zones": {
            "start": [{"id": "a", "items": [61], "props": {"role": "jewel"}}], "center": [], "end": []}})
        for wrong in ('{"zones": {"start": [{"id": "a", "items": [99]}]}}', '{"zones": {"start": [{"id": "a", "items": [61, 61]}]}}',
                      '{"zones": {"start": [{"id": "a", "items": [61]}, {"id": "a", "items": [62]}]}}', "[]", "nope"):
            with self.subTest(wrong), self.assertRaises(ValueError):
                self.cmd("arrange", wrong)

    def test_set(self):
        self.assertEqual(self.cmd("set", "location=left", "thickness=48")[0], 0)
        self.assertEqual(self.calls[-1], ("post", {"bar": 3, "op": "set", "values": {"location": "left", "thickness": 48}}))
        self.cmd("set", "--bar", "3", "hiding=autohide")
        self.assertEqual(self.calls[-1][1]["bar"], 3)
        with self.assertRaises(ValueError):
            self.cmd("set")
        with self.assertRaises(ValueError):
            self.cmd("set", "--bar", "1", "hiding=none")

    def test_a_second_one_on_a_screen_is_its_own(self):
        """"Every taskbar" is each screen's first; a new one on a screen that has one takes a free edge."""
        self.listed.append(dict(self.listed[1], id=9, location="bottom"))
        self.assertEqual([b["id"] for b in bar.firsts(self.listed)], [3])
        self.cmd("style", "bubbles")
        self.assertEqual([c[1] for c in self.calls if c[0] == "config"], [[3]])
        self.cmd("option", "--bar", "9", "gap=wide")
        self.assertEqual(self.calls[-1][1], [9])
        s = lambda n: {"screen": n, "label": "It", "ui": 1.0, "id": str(n)}
        self.assertEqual(barkeep.free_edge(s(0), self.listed), "top")
        self.assertEqual(barkeep.free_edge(s(1), self.listed), "left")
        self.assertEqual(barkeep.free_edge(s(2), self.listed), "bottom")
        made = []
        with mock.patch.object(bar, "create", lambda *a, **k: made.append((a, k)) or {"id": 12}):
            barkeep.new(s(1))
            self.assertEqual((made[-1][0][:2], made[-1][0][4], made[-1][1]["window"]["lengthMode"]), ((1, "left"), "islands", "fit"))
            self.assertEqual([i["id"] for i in made[-1][0][3]["zones"]["center"]], ["pins", "clock"])
            barkeep.new(s(2))                       # (like the others' where it has none)
            self.assertEqual((made[-1][0][:2], made[-1][0][3], made[-1][1]["window"]), ((2, "bottom"), bar.template_of(self.listed[1]), None))

    def test_edit(self):
        self.cmd("edit")
        self.assertEqual(self.calls[-1], ("post", {"bar": "here", "op": "edit"}))   # (where the islands are)
        self.cmd("edit", "--bar", "3")
        self.assertEqual(self.calls[-1], ("post", {"bar": 3, "op": "edit"}))
        with self.assertRaises(ValueError):
            self.cmd("edit", "--bar", "1")                           # (KDE's panel: not an Atom bar)

    def test_rice_py_hands_screen_to_bar_verbs(self):
        """rice.py takes --screen for itself (the wallpaper verbs); `bar new|edit --screen` must still see it."""
        spec = importlib.util.spec_from_file_location("rice_main", Path(__file__).resolve().parent.parent / "rice.py")
        rice = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(rice)
        seen, saved = [], bar.command
        bar.command = lambda args, out=print: seen.append(list(args)) or 0
        try:
            with self.assertRaises(SystemExit):
                rice.main(["bar", "edit", "--screen", "HDMI-A-1"])
        finally:
            bar.command = saved
        self.assertEqual(seen, [["edit", "--screen", "HDMI-A-1"]])

    def test_unknown_verb_shows_the_usage(self):
        with self.assertRaises(ValueError) as e:
            self.cmd("fly")
        self.assertIn("atom bar set", str(e.exception))


class FakeShell:
    """plasmashell for atom/bar.py: every script runs against one state (the stand-in), which carries over."""

    def __init__(self, state):
        self.state, self.scripts, self.answers = state, [], []

    def __call__(self, js):
        self.scripts.append(js)
        printed, self.state = run(js, self.state)
        self.answers.append(printed[-1] if printed else "")
        return self.answers[-1]


def screen(i, did, ui=1.0):
    return {"screen": i, "id": did, "name": f"DP-{i}", "ui": ui, "display": {}}


@unittest.skipUnless(QML6, "needs qml6 (qt6-declarative)")
class Ensure(unittest.TestCase):
    """reconcile's bars (bar.ensure): Atom's bars in charge once the main screen's bar is one."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.saved = (bar._shell, bar.REGISTRY, bar.SETTLE_WAIT, bar.health)
        bar.REGISTRY = Path(self.tmp.name) / "bars.json"
        bar.SETTLE_WAIT = 0
        bar.health = lambda i: None                     # (no bar runs here: settle_screen() lets it be)

    def tearDown(self):
        bar._shell, bar.REGISTRY, bar.SETTLE_WAIT, bar.health = self.saved
        self.tmp.cleanup()

    def test_a_new_bar_goes_through_another_screen_once_it_runs(self):
        # a new panel's window can map on another output than Plasma's screen for it, and stays there: once the bar
        # runs it moves to another screen and back (settle_screen)
        sh = self.shell([])
        bar.health = lambda i: {"style": "islands"}
        r = bar.create(1, height=40)
        self.assertNotIn("born", r)
        self.assertEqual(sh.answers[-1], "moved 0")
        self.assertEqual(next(p for p in sh.state["panels"] if p["id"] == r["id"])["screen"], 1)
        r = bar.create(0, height=40)                    # (made on its screen: through the other one all the same)
        self.assertEqual(sh.answers[-1], "moved 1")
        self.assertEqual(next(p for p in sh.state["panels"] if p["id"] == r["id"])["screen"], 0)
        sh = self.shell([], n=1)
        bar.create(0, height=40)                        # (one screen: nothing to do)
        self.assertEqual(sh.answers[-1], "stays")

    def shell(self, panels, n=2):
        bar._shell = FakeShell({"screens": screens(n), "panels": panels})
        return bar._shell

    def main_bar(self):
        layout = {"version": 1, "zones": {"start": [{"id": "go", "items": [61], "props": {"role": "jewel"}}],
                                          "center": [], "end": [{"id": "time", "items": [62, 63], "props": {}}]},
                  "stash": []}
        return {"id": 3, "type": bar.CONTAINER, "screen": 0, "location": "bottom", "height": 40,
                "config": {"General": {"Layout": json.dumps(layout), "Style": "islands",
                                       "StyleOptions": json.dumps({"glow": 2})}},
                "widgets": [{"id": 61, "type": "com.viviatech.launcher"}, {"id": 62, "type": "com.viviatech.clock"},
                            {"id": 63, "type": "org.kde.plasma.digitalclock"}]}

    def test_kdes_own_panel_stays_and_other_screens_get_atom_bars(self):
        sh = self.shell([kde_panel()])                                  # (no Colorizer: the user's own panel)
        made = bar.ensure([screen(0, "A"), screen(1, "B")], TILING_ON)
        self.assertEqual(len(made), 1)
        kde, new = sh.state["panels"]
        self.assertEqual((kde["type"], kde["height"]), ("org.kde.panel", 52))      # (untouched)
        self.assertEqual((new["type"], new["screen"]), (bar.CONTAINER, 1))

    def test_atoms_bars_from_before_switch_main_first(self):
        main = dict(kde_panel(4, screen=0))
        main["widgets"] = main["widgets"] + [{"id": 198, "type": bar.COLORIZER}]
        other = dict(kde_panel(5, screen=1))
        other["widgets"] = other["widgets"] + [{"id": 199, "type": bar.COLORIZER}]
        self.shell([other, main])
        calls = []
        saved = bar.convert
        bar.convert = lambda pid, **kw: calls.append(pid) or {"id": 100 + pid, "removed": True}
        try:
            made = bar.ensure([screen(0, "A"), screen(1, "B")], TILING_ON)
        finally:
            bar.convert = saved
        self.assertEqual(calls, [4, 5])                                   # (the main screen's first)
        self.assertEqual(made, [104, 105])

    def test_atoms_old_bars_on_present_screens_switch_too(self):
        old = kde_panel(5, screen=1)
        old["widgets"].append({"id": 199, "type": bar.COLORIZER})
        mine = kde_panel(6, screen=1)                                   # (no Colorizer: the user's own panel)
        gone = dict(kde_panel(7, screen=2), widgets=[{"id": 299, "type": bar.COLORIZER}])   # (no such screen now)
        self.shell([self.main_bar(), old, mine, gone])
        calls = []
        saved = bar.convert
        bar.convert = lambda pid, **kw: calls.append((pid, kw)) or {"id": 100 + pid, "removed": True}
        try:
            made = bar.ensure([screen(0, "A"), screen(1, "B")], TILING_ON)
        finally:
            bar.convert = saved
        self.assertEqual(calls, [(5, {"style": "islands"})])           # (the main bar's style)
        self.assertEqual(made, [105])                                   # (screen 1 has a bar now: no new one)

    def registry(self):
        r = json.loads(bar.REGISTRY.read_text())
        return {"made": r["made"], "declined": r["declined"]}

    def test_new_screen_gets_a_bar_like_the_main_one(self):
        sh = self.shell([self.main_bar()])
        made = bar.ensure([screen(0, "A"), screen(1, "B", ui=1.2)], TILING_ON)
        self.assertEqual(len(made), 1)
        main, new = sh.state["panels"]
        self.assertEqual(main["height"], 43)                          # (each bar takes its screen's thickness)
        self.assertEqual((new["type"], new["screen"], new["location"], new["height"]), (bar.CONTAINER, 1, "bottom", 52))
        self.assertEqual(typed(new), typed(main))
        self.assertEqual(new["config"]["General"]["Style"], "islands")
        self.assertEqual(json.loads(new["config"]["General"]["StyleOptions"]), {"glow": 2})
        self.assertEqual(self.registry(), {"made": {"B": new["id"]}, "declined": []})
        # nothing to do the second time
        self.assertEqual(bar.ensure([screen(0, "A"), screen(1, "B", ui=1.2)], TILING_ON), [])
        self.assertEqual(len(bar._shell.state["panels"]), 2)

    def test_a_deleted_bar_stays_deleted(self):
        sh = self.shell([self.main_bar()])
        ss = [screen(0, "A"), screen(1, "B")]
        new = bar.ensure(ss, TILING_ON)[0]
        sh.state["panels"] = [p for p in sh.state["panels"] if p["id"] != new]    # (the user removes it)
        self.assertEqual(bar.ensure(ss, TILING_ON), [])
        self.assertEqual(len(sh.state["panels"]), 1)
        self.assertEqual(self.registry(), {"made": {}, "declined": ["B"]})
        # one of its own there again (Add Panel, `rice.py bar new`): the display isn't declined anymore, and deleting
        # that one counts just as much
        again = dict(self.main_bar(), id=new + 40, screen=1, widgets=[])
        sh.state["panels"].append(again)
        self.assertEqual(bar.ensure(ss, TILING_ON), [])
        self.assertEqual(self.registry(), {"made": {"B": new + 40}, "declined": []})
        sh.state["panels"].remove(next(p for p in sh.state["panels"] if p["id"] == new + 40))
        self.assertEqual(bar.ensure(ss, TILING_ON), [])
        self.assertEqual(self.registry(), {"made": {}, "declined": ["B"]})

    def test_a_replaced_layout_isnt_a_deleted_bar(self):
        sh = self.shell([dict(self.main_bar(), id=80)])
        ss = [screen(0, "A"), screen(1, "B")]
        bar.ensure(ss, TILING_ON)
        # Plasma's layout reset, or put back from a backup: other panels, with lower ids
        sh.state["panels"] = [kde_panel(2)]
        made = bar.ensure(ss, TILING_ON)
        self.assertEqual(len(made), 1)
        self.assertEqual(self.registry(), {"made": {"B": made[0]}, "declined": []})

    def test_a_resized_bar_keeps_its_size(self):
        sh = self.shell([self.main_bar()])
        height = lambda i: next(p["height"] for p in sh.state["panels"] if p["id"] == i)

        def resize(i, px):
            next(p for p in sh.state["panels"] if p["id"] == i)["height"] = px
        ss = [screen(0, "A"), screen(1, "B")]
        new = bar.ensure(ss, TILING_ON)[0]
        self.assertEqual((height(3), height(new)), (43, 43))
        resize(3, 60)
        resize(new, 30)                                                 # (right after it was made too)
        for ui in (1.0, 1.2):                                           # (at login, and at another UI size)
            bar.ensure([screen(0, "A", ui=ui), screen(1, "B", ui=ui)], TILING_ON)
            self.assertEqual((height(3), height(new)), (60, 30))
        # a size chosen for its screen counts for it too, from then on; the other screen's is still the user's
        bar.take_size(["A"])
        for ui, h in ((1.2, 52), (1.0, 43)):
            bar.ensure([screen(0, "A", ui=ui), screen(1, "B", ui=ui)], TILING_ON)
            self.assertEqual((height(3), height(new)), (h, 30))
        resize(3, 60)
        bar.take_size(["*"])                                            # (every screen without a size of its own)
        bar.ensure(ss, dict(TILING_ON, screens={"B": {"ui": {"size": 1.1}}}))
        self.assertEqual((height(3), height(new)), (43, 30))
        resize(3, 60)
        bar.ensure(ss, TILING_ON)
        self.assertEqual(height(3), 60)
        # back at its screen's size it follows again; the other one is still the user's
        resize(3, 52)
        bar.ensure([screen(0, "A", ui=1.2), screen(1, "B", ui=1.2)], TILING_ON)
        bar.ensure(ss, TILING_ON)
        self.assertEqual((height(3), height(new)), (43, 30))

    def test_unplugged_bars_dont_count_and_new_screens_can_be_off(self):
        gone = dict(kde_panel(5), screen=1)              # (a panel Plasma keeps for screen 1, which is unplugged)
        sh = self.shell([self.main_bar(), gone], n=1)
        self.assertEqual(bar.ensure([screen(0, "A")], TILING_ON), [])
        sh.state["screens"] = screens(3)
        sh.state["panels"] = [self.main_bar()]
        off = dict(TILING_ON, displays={"new": "none"})
        self.assertEqual(bar.ensure([screen(0, "A"), screen(1, "B"), screen(2, "C")], off), [])
        self.assertEqual(len(sh.state["panels"]), 1)

    def test_no_main_layout_means_todays_bar(self):
        m = self.main_bar()
        del m["config"]
        sh = self.shell([m])
        made = bar.ensure([screen(0, "A"), screen(1, "B")], TILING_ON)
        new = next(p for p in sh.state["panels"] if p["id"] == made[0])
        t = bar.default_template(TILING_ON)
        self.assertEqual([w["type"] for w in new["widgets"]],
                         [w for z in bar.ZONES for i in t["zones"][z] for w in i["widgets"]] + t["stash"])
        self.assertNotIn("StyleOptions", new["config"]["General"])


@unittest.skipUnless(QML6, "needs qml6 (qt6-declarative)")
class AddPanel(unittest.TestCase):
    def test_layout_template_makes_todays_bar_where_plasma_says(self):
        files = bar.layout_template(TILING_ON)
        meta = json.loads(files["metadata.json"])
        self.assertEqual((meta["KPackageStructure"], meta["KPlugin"]["Id"], meta["KPlugin"]["Name"],
                          meta["X-Plasma-ContainmentCategories"]),
                         ("Plasma/LayoutTemplate", bar.TEMPLATE_ID, "Atom Taskbar", ["panel"]))
        self.assertIn(bar.CONTAINER, files["contents/layout.js"])          # (install's "ours" marker)
        _, after = run(files["contents/layout.js"], {"screens": screens(), "panels": [kde_panel()]})
        new = after["panels"][1]
        self.assertEqual((new["type"], new["screen"], new["location"], new["height"], new["floating"]),
                         (bar.CONTAINER, 0, "bottom", 52, False))
        t = bar.default_template(TILING_ON)
        self.assertEqual(typed(new)["zones"]["end"][1][1], t["zones"]["end"][1]["widgets"])
        glimpse = next(w for w in new["widgets"] if w["type"] == GLIMPSE)
        self.assertEqual(glimpse["config"]["General"]["launchers"], ["applications:org.kde.konsole.desktop"])


def kde_bar(pid=23, screen=0):
    """A KDE panel as Atom's bars are today (tools/nested/bar-applets.sh's order), widget ids pid*20+2.."""
    order = ["com.viviatech.launcher", "S", GLIMPSE, "E", "com.viviatech.shell", "luisbocanegra.panel.colorizer", "S",
             "com.viviatech.claudeusage", "com.viviatech.sysstats", "S", "com.viviatech.status", "com.viviatech.tiling",
             "com.viviatech.session", "S", "com.viviatech.clock"]
    widgets = []
    for n, t in enumerate(order):
        w = {"id": pid * 20 + 2 + n, "type": "org.kde.plasma.panelspacer" if t in "SE" else t}
        if t in "SE":
            w["config"] = {"General": {"expanding": "true" if t == "E" else "false", "length": 4}}
        if t == GLIMPSE:
            w["config"] = {"General": {"launchers": "applications:org.kde.konsole.desktop"}, "": {"popupWidth": 300}}
        if t == "com.viviatech.status":
            w["shortcut"] = "Meta+V"
        widgets.append(w)
    ids = [w["id"] for w in widgets]
    return {"id": pid, "type": "org.kde.panel", "screen": screen, "location": "bottom", "height": 48,
            "lengthMode": "fill", "alignment": "center", "offset": 0, "minimumLength": 1200, "maximumLength": 1200,
            "hiding": "none", "floating": False, "floatingApplets": False, "opacity": "adaptive",
            "config": {"General": {"AppletOrder": ";".join(str(i) for i in ids)}}, "widgets": widgets}


class ConvertPlan(unittest.TestCase):
    def read(self, types, config=None):
        return {"id": 1, "type": "org.kde.panel", "window": {"screen": 0, "location": "top", "lengthMode": "custom", "length": 900},
                "widgets": [{"id": 10 + i, "type": "org.kde.plasma.panelspacer" if t in "SE" else t,
                             "config": ({"General": {"expanding": "false"}} if t == "S" else
                                        {} if t == "E" else (config or {}).get(t, {}))} for i, t in enumerate(types)]}

    def zones(self, plan):
        return {z: [(i["id"], i["items"]) for i in plan["layout"]["zones"][z]] for z in bar.ZONES}

    def test_islands_between_spacers_zones_between_expanding_ones(self):
        plan = bar.plan_convert(self.read(["a.x", "S", "a.y", "a.z", "E", "a.w"]))
        self.assertEqual(self.zones(plan), {"start": [("x", [10]), ("y", [12, 13])], "center": [], "end": [("w", [15])]})
        plan = bar.plan_convert(self.read(["a.x", "E", "a.y", "S", "a.y", "E", "a.v", "E", "a.w"]))
        self.assertEqual(self.zones(plan), {"start": [("x", [10])], "center": [("y", [12]), ("y-2", [14]), ("v", [16])],
                                            "end": [("w", [18])]})
        self.assertEqual(self.zones(bar.plan_convert(self.read(["a.x", "S", "a.y"]))),
                         {"start": [("x", [10]), ("y", [12])], "center": [], "end": []})

    def test_a_spacer_expands_unless_told_not_to(self):
        r = self.read(["a.x", "E", "a.y"])
        r["widgets"][1]["config"] = {}
        self.assertEqual(self.zones(bar.plan_convert(r))["end"], [("y", [12])])

    def test_todays_bar(self):
        b = kde_bar()
        read = {"id": 23, "type": b["type"], "window": {k: b[k] for k in bar.WINDOW_ORDER if k in b},
                "widgets": [dict(w, config=w.get("config", {}), shortcut=w.get("shortcut", "")) for w in b["widgets"]]}
        plan = bar.plan_convert(read)
        self.assertEqual([(i["id"], i["props"]) for z in bar.ZONES for i in plan["layout"]["zones"][z]],
                         [("launcher", {"role": "jewel"}), ("pins", {}), ("meters", {}), ("status", {}), ("clock", {})])
        self.assertEqual(plan["layout"]["stash"], [])
        self.assertEqual(sorted(d["type"].split(".")[-1] for d in plan["dropped"]), ["colorizer"] + ["panelspacer"] * 5 + ["shell"])
        self.assertNotIn("com.viviatech.shell", [w["type"] for w in plan["widgets"]])  # (an Atom bar hosts the shell itself)
        self.assertNotIn("minimumLength", plan["window"])            # (fill: the old custom lengths mean nothing)
        self.assertEqual(next(w["shortcut"] for w in plan["widgets"] if w["type"] == "com.viviatech.status"), "Meta+V")
        text = bar.describe_plan(dict(plan, id=23, type="org.kde.panel"))
        self.assertIn("start  launcher   launcher  {\"role\": \"jewel\"}", text)
        self.assertIn("gone   panelspacer x5, shell, colorizer", text)
        self.assertIn("keys   status Meta+V", text)


@unittest.skipUnless(QML6, "needs qml6 (qt6-declarative)")
class Convert(unittest.TestCase):
    """convert() with the stand-in for scripting, and the bar's side stood in: it runs at once and its "adopt" moves
    the widgets over (as Plasma's panel-to-panel move does: same ids, config and shortcut)."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        t = Path(self.tmp.name)
        self.saved = (bar._shell, bar.BACKUPS, bar.CONFIG, bar.post, bar.health, bar.REHOME_AFTER)
        bar.BACKUPS, bar.CONFIG, bar.REHOME_AFTER = t / "backups", t / "config", 0
        bar.CONFIG.mkdir()
        (bar.CONFIG / "plasma-org.kde.plasma.desktop-appletsrc").write_text("[Containments][23]\n")
        self.posts = []
        bar.health = lambda i: {"style": "islands"}

        def post(c):
            self.posts.append(c)
            if c["op"] == "adopt" and getattr(self, "moves", True):
                st = bar._shell.state
                old = next(p for p in st["panels"] if p["id"] == c["from"])
                new = next(p for p in st["panels"] if p["id"] == c["bar"])
                taken = [w for w in old["widgets"] if w["id"] in c["applets"]]
                old["widgets"] = [w for w in old["widgets"] if w not in taken]
                new.setdefault("widgets", []).extend(taken)
        bar.post = post

    def tearDown(self):
        bar._shell, bar.BACKUPS, bar.CONFIG, bar.post, bar.health, bar.REHOME_AFTER = self.saved
        self.tmp.cleanup()

    def test_read_gives_the_order_spacers_and_shortcuts(self):
        b = kde_bar()
        ids = [w["id"] for w in b["widgets"]]
        b["config"]["General"]["AppletOrder"] = ";".join(str(i) for i in ids[2:])      # (two it doesn't list: after)
        printed, _ = run(util.script("atombar-read", id=23, spacer=bar.SPACER), {"screens": screens(), "panels": [b]})
        r = json.loads(printed[-1])
        self.assertEqual([w["id"] for w in r["widgets"]], ids[2:] + ids[:2])
        self.assertEqual(next(w for w in r["widgets"] if w["id"] == ids[3])["config"], {"General": {"expanding": "true"}})
        self.assertEqual(next(w["shortcut"] for w in r["widgets"] if w["type"] == "com.viviatech.status"), "Meta+V")
        self.assertEqual((r["window"]["location"], r["window"]["height"], r["window"]["lengthMode"]), ("bottom", 48, "fill"))
        printed, _ = run(util.script("atombar-read", id=23, spacer=bar.SPACER),
                         {"screens": screens(), "panels": [b], "config": {"plasmashellrc": {"PlasmaViews/Panel 23": {"panelVisibility": "3"}}}})
        self.assertEqual(json.loads(printed[-1])["window"]["hiding"], "windowsgobelow")

    def test_convert_moves_the_widgets_to_a_new_atom_bar(self):
        sh = FakeShell({"screens": screens(), "panels": [kde_bar(), kde_panel(1, screen=0)]})
        bar._shell = sh
        dry = bar.convert(23, dry=True)
        self.assertEqual((len(sh.state["panels"]), self.posts), (2, []))
        self.assertFalse(bar.BACKUPS.exists())
        r = bar.convert(23, wait=2)
        self.assertTrue(r["removed"], r)
        self.assertTrue((Path(r["backup"]) / "plasma-org.kde.plasma.desktop-appletsrc").exists())
        self.assertEqual([p["id"] for p in sh.state["panels"]], [1, r["id"]])          # (23 is gone)
        new = sh.state["panels"][1]
        self.assertEqual((new["type"], new["screen"], new["location"], new["height"], new["alignment"], new["floating"]),
                         (bar.CONTAINER, 0, "bottom", 48, "center", False))
        self.assertNotIn("minimumLength", new)
        self.assertEqual(self.posts, [{"bar": r["id"], "op": "adopt", "from": 23, "applets": [w["old"] for w in dry["widgets"]]},
                                      {"bar": r["id"], "op": "rehome"}])           # (after the old panel went)
        self.assertEqual(sorted(w["id"] for w in new["widgets"]), sorted(r["widgets"]))       # (the same widgets, ids kept)
        t = typed(new)
        self.assertEqual([i[0] for z in bar.ZONES for i in t["zones"][z]], ["launcher", "pins", "meters", "status", "clock"])
        self.assertEqual(t["stash"], [])
        self.assertEqual(new["config"]["General"]["Style"], "islands")
        self.assertEqual(bar.convert(r["id"], dry=True), {"error": f"panel {r['id']} is an Atom bar already"})

    def test_widgets_that_dont_arrive_leave_the_old_panel(self):
        self.moves = False
        sh = FakeShell({"screens": screens(), "panels": [kde_bar()]})
        bar._shell = sh
        r = bar.convert(23, wait=0.6)
        self.assertIn("not every widget moved", r["error"])
        self.assertIn(23, [p["id"] for p in sh.state["panels"]])
        self.assertIn("backup", r)

    def test_refusals_and_undo_without_a_backup(self):
        bar._shell = FakeShell({"screens": screens(), "panels": [dict(kde_bar(), screen=3)]})
        self.assertEqual(bar.convert(23), {"error": "its screen is unplugged"})
        self.assertEqual(bar.convert(9), {"error": "no panel 9"})
        self.assertFalse(bar.BACKUPS.exists())
        bar._shell = FakeShell({"screens": screens(), "panels": [kde_bar()], "locked": True})
        r = bar.convert(23)
        self.assertIn("locked", r["error"])
        self.assertEqual(len(bar._shell.state["panels"]), 1)
        with self.assertRaises(ValueError):
            bar.undo(Path(self.tmp.name) / "nothing")
