"""Display topologies: identity, arrangement checks and fixes, UI size. All pure: each case is built from
the JSON `kscreen-doctor -j` prints and parsed EDIDs, nothing asks the desktop.

    python3 -m unittest discover -s tests
"""
import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import api  # noqa: F401  (puts the repo on sys.path)
from atom import displays as D
from atom import screens as S

ASUS4K = {"maker": "AUS", "product": "2755", "serial": "SBLMQS095780", "model": "VG27UQ1A", "mm_w": 600, "mm_h": 340}
ASUS2K = {"maker": "AUS", "product": "27fa", "serial": "S1LMQS102173", "model": "VG27AQA1A", "mm_w": 600, "mm_h": 340}
LG4K = {"maker": "GSM", "product": "5b55", "serial": "LG1234", "model": "27GP950", "mm_w": 600, "mm_h": 340}
MITV = {"maker": "XMD", "product": "0030", "serial": "1", "model": "Mi TV", "mm_w": 1440, "mm_h": 810}
PANEL = {"maker": "CMN", "product": "1556", "serial": "", "model": "N156HMA-GA1", "mm_w": 340, "mm_h": 190}


def out(name, x, y, w, h, scale=1.0, mm=(0, 0), priority=2, rotation=1, mirror=0, typ=14, enabled=True):
    return {"name": name, "enabled": enabled, "connected": True, "pos": {"x": x, "y": y}, "scale": scale,
            "rotation": rotation, "priority": priority, "type": typ, "replicationSource": mirror,
            "sizeMM": {"width": mm[0], "height": mm[1]}, "currentModeId": "m",
            "modes": [{"id": "m", "size": {"width": w, "height": h}, "refreshRate": 60}]}


def topo(*outs, edid=None):
    return D.parse({"outputs": list(outs)}, edid or {})


def today(dp_x=1536, hdmi_x=3795):
    """This machine on 2026-10-28 (dp_x=1504: the overlap that made the maximize preview a band)."""
    return topo(out("eDP-1", 0, 195, 1920, 1080, 1.25, (344, 193), typ=7),
                out("DP-1", dp_x, 0, 3840, 2160, 1.7, (597, 336), priority=3),
                out("HDMI-A-1", hdmi_x, 18, 2560, 1440, 1.15, (597, 336), priority=1),
                edid={"eDP-1": PANEL, "DP-1": ASUS4K, "HDMI-A-1": ASUS2K})


def apply(ds, moves):
    for d in ds:
        if d.connector in moves:
            d.x, d.y = moves[d.connector]
    return ds


class Identity(unittest.TestCase):
    def test_ids_survive_a_connector_rename(self):
        a = {d.connector: d.id for d in today()}
        renamed = topo(out("DP-3", 1536, 0, 3840, 2160, 1.7), edid={"DP-3": ASUS4K})
        self.assertEqual(a["DP-1"], renamed[0].id)
        self.assertEqual(a["DP-1"], "AUS-2755-SBLMQS095780")
        self.assertEqual(a["eDP-1"], "CMN-1556")            # a panel without a serial: maker and product

    def test_identical_serialless_twins_get_the_connector(self):
        twin = dict(ASUS2K, serial="")
        ds = topo(out("DP-1", 0, 0, 1920, 1080), out("DP-2", 1920, 0, 1920, 1080), edid={"DP-1": twin, "DP-2": twin})
        self.assertEqual(sorted(d.id for d in ds), ["AUS-27fa@DP-1", "AUS-27fa@DP-2"])

    def test_no_edid_falls_back_to_the_connector(self):
        self.assertEqual(topo(out("HDMI-A-2", 0, 0, 1920, 1080))[0].id, "conn:HDMI-A-2")

    def test_asleep_when_every_connected_screen_is_off(self):
        import tempfile
        from pathlib import Path
        with tempfile.TemporaryDirectory() as tmp:
            conns = []
            for name, status, dpms in (("card1-DP-1", "connected", "Off"), ("card2-eDP-1", "connected", "Off"),
                                       ("card2-DP-3", "disconnected", "On")):
                d = Path(tmp) / name
                d.mkdir()
                (d / "status").write_text(status + "\n")
                (d / "dpms").write_text(dpms + "\n")
                conns.append(str(d))
            self.assertTrue(D.asleep(conns))
            (Path(tmp) / "card1-DP-1/dpms").write_text("On\n")
            self.assertFalse(D.asleep(conns))
            self.assertFalse(D.asleep([]))              # (none to read: awake, so nothing is hidden)

    def test_edid_parse(self):
        b = bytearray(128)
        b[0:8] = b"\x00\xff\xff\xff\xff\xff\xff\x00"
        b[8], b[9] = 0x06, 0xB3                             # AUS (5-bit letters)
        b[10], b[11] = 0x55, 0x27
        b[12:16] = (0x01010101).to_bytes(4, "little")       # "no serial" filler
        b[21], b[22] = 60, 34
        b[54:72] = b"\x00\x00\x00\xfc\x00" + b"VG27UQ1A\n    "
        b[72:90] = b"\x00\x00\x00\xff\x00" + b"SBLMQS095780\n"
        e = D.parse_edid(bytes(b))
        self.assertEqual((e["maker"], e["product"], e["model"], e["serial"], e["mm_w"]),
                         ("AUS", "2755", "VG27UQ1A", "SBLMQS095780", 600))

    def test_registry_maps_old_connector_names(self):
        with tempfile.TemporaryDirectory() as tmp:
            old = D.REGISTRY
            D.REGISTRY = Path(tmp) / "displays.json"
            try:
                D.remember(topo(out("DP-3", 0, 0, 3840, 2160, 1.7), edid={"DP-3": ASUS4K}), now=1)
                ds = today()
                moved = D.remember(ds, now=2)
                self.assertEqual(moved, {"AUS-2755-SBLMQS095780": "DP-3"})
                self.assertEqual(D.id_for("DP-3", ds), "AUS-2755-SBLMQS095780")     # gone connector -> its monitor
                self.assertEqual(D.id_for("DP-1", ds), "AUS-2755-SBLMQS095780")
                self.assertEqual(D.id_for("CMN-1556", ds), "CMN-1556")
                self.assertEqual(D.id_for("DP-9", ds), "")
            finally:
                D.REGISTRY = old

    def test_tv_and_duplicate_labels_are_distinguished(self):
        # 4K monitor + 4K TV get distinct natural labels ("4K" vs "4K TV") and XMD resolves to Xiaomi
        ds = topo(out("DP-9", 0, 0, 3840, 2160, 1.6, (597, 336), priority=1),
                  out("HDMI-A-1", 2400, 0, 3840, 2160, 1.5, (1440, 810)),
                  edid={"DP-9": ASUS4K, "HDMI-A-1": MITV})
        by_conn = {d.connector: d for d in ds}
        self.assertEqual(by_conn["HDMI-A-1"].name, "Xiaomi Mi TV")
        self.assertTrue(by_conn["HDMI-A-1"].is_tv)
        self.assertEqual((by_conn["DP-9"].label, by_conn["HDMI-A-1"].label), ("4K", "4K TV"))

        # Two 4K monitors from different makers use the maker name
        diff = topo(out("DP-1", 0, 0, 3840, 2160, 1.5, (597, 336), priority=1),
                    out("DP-2", 2560, 0, 3840, 2160, 1.5, (597, 336)),
                    edid={"DP-1": ASUS4K, "DP-2": LG4K})
        self.assertEqual([d.label for d in diff], ["ASUS 4K", "LG 4K"])

        # Two identical 4K monitors fall back to connector disambiguation
        same = topo(out("DP-1", 0, 0, 3840, 2160, 1.5, (597, 336), priority=1),
                    out("DP-2", 2560, 0, 3840, 2160, 1.5, (597, 336)),
                    edid={"DP-1": ASUS4K, "DP-2": dict(ASUS4K, serial="OTHER")})
        self.assertEqual([d.label for d in same], ["4K · DP-1", "4K · DP-2"])

        # Model already starting with maker doesn't double-prefix
        pref = topo(out("DP-1", 0, 0, 2560, 1440), edid={"DP-1": dict(ASUS2K, model="ASUS ProArt")})
        self.assertEqual(pref[0].name, "ASUS ProArt")


class Arrangement(unittest.TestCase):
    def assertSound(self, ds):
        issues = D.check(ds)
        self.assertEqual(issues, {"overlaps": [], "apart": []}, issues)

    def test_today_is_sound(self):
        self.assertSound(today())
        self.assertEqual(D.proposal(today()), "")

    def test_the_overlap_that_made_the_band(self):
        ds = today(dp_x=1504, hdmi_x=3763)
        self.assertEqual(D.check(ds)["overlaps"], [["eDP-1", "DP-1", 32.0, 864.0]])
        self.assertSound(apply(ds, D.fix(ds)))

    def test_a_sub_pixel_overlap_counts(self):
        """2560 / 1.15 = 2226.09: flush at x=4627 the laptop overlapped it by 0.09 px, and KWin applied the
        laptop's top strut to the 1440p (a dead band at its top, 2026-12-05)."""
        ds = topo(out("DP-1", 0, 0, 3840, 2160, 1.6, (597, 336), priority=3),
                  out("DP-3", 2401, 98, 2560, 1440, 1.15, (597, 336), priority=1),
                  out("eDP-2", 4627, 270, 1920, 1080, 1.0, (344, 193), priority=2, typ=7))
        self.assertEqual(D.check(ds)["overlaps"], [["DP-3", "eDP-2", 0.09, 1080.0]])
        moved = D.fix(ds)
        self.assertSound(apply(ds, moved))
        self.assertGreaterEqual(dict((d.connector, d.x) for d in ds)["eDP-2"], 4628)

    def test_a_gap_is_closed(self):
        ds = topo(out("DP-1", 0, 0, 1920, 1080, priority=1), out("DP-2", 2400, 100, 1920, 1080))
        self.assertEqual(D.check(ds)["apart"], ["DP-2"])
        moved = D.fix(ds)
        self.assertEqual(moved, {"DP-2": (1920, 100)})
        self.assertSound(apply(ds, moved))

    def test_seven_in_a_row(self):
        ds = topo(*[out(f"DP-{i}", i * 1920, 0, 1920, 1080, priority=1 if i == 3 else 2) for i in range(7)])
        self.assertSound(ds)
        self.assertEqual(D.shared_edges(ds[3], ds), {"left", "right"})

    def test_stacked_screens_share_top_and_bottom(self):
        ds = topo(out("DP-1", 0, 0, 2560, 1440, priority=1), out("DP-2", 320, 1440, 1920, 1080))
        self.assertSound(ds)
        low = next(d for d in ds if d.connector == "DP-2")
        self.assertEqual(D.shared_edges(low, ds), {"top"})          # Glimpse can't use this top edge

    def test_odd_trio(self):
        """A portrait 4K, an 8K at scale 2 and an 800x800 panel, all touching."""
        ds = topo(out("DP-1", 0, 0, 3840, 2160, 1.5, (336, 597), rotation=2),
                  out("DP-2", 1440, 0, 7680, 4320, 2.0, (697, 392), priority=1),
                  out("HDMI-A-1", 5280, 0, 800, 800, 1.0, (200, 200)))
        self.assertSound(ds)
        portrait = ds[0]
        self.assertEqual((portrait.w, portrait.h), (1440, 2560))
        self.assertTrue(portrait.portrait)
        self.assertEqual(portrait.label, "4K portrait")
        self.assertEqual(ds[1].label, "8K")

    def test_two_by_two_grid(self):
        ds = topo(out("A", 0, 0, 1920, 1080, priority=1), out("B", 1920, 0, 1920, 1080),
                  out("C", 0, 1080, 1920, 1080), out("D", 1920, 1080, 1920, 1080))
        self.assertSound(ds)
        self.assertEqual(D.shared_edges(ds[0], ds), {"right", "bottom"})

    def test_mirrors_overlap_by_design(self):
        ds = topo(out("eDP-1", 0, 0, 1920, 1080, priority=1, typ=7), out("HDMI-A-1", 0, 0, 1920, 1080, mirror=1))
        self.assertSound(ds)
        self.assertEqual(D.fix(ds), {})

    def test_a_fix_never_leaves_negative_positions(self):
        ds = today(dp_x=1504, hdmi_x=3763)
        moved = D.fix(ds)
        self.assertTrue(all(x >= 0 and y >= 0 for x, y in moved.values()), moved)

    def test_a_fix_normalizes_positive_origin_to_zero(self):
        ds = topo(out("DP-1", 1920, 120, 2560, 1440, priority=1),
                  out("DP-2", 4480, 120, 1920, 1080))
        moved = D.fix(ds)
        self.assertEqual(moved, {"DP-1": (0, 0), "DP-2": (2560, 0)})
        self.assertSound(apply(ds, moved))

    def test_horizontal_row_overlap_separates_sideways_not_vertically(self):
        # Regression: DP-9 (2400x1350) at x=1920 overlapping DP-2 (2226x1252) at x=2400 used to get
        # pushed *below* DP-2 to (1920, 1253) because 1252 < 1920. It must stay in the row on the left.
        ds = topo(out("DP-9", 1920, 0, 3840, 2160, 1.6, (597, 336), priority=3),
                  out("DP-2", 2400, 0, 2560, 1440, 1.15, (597, 336), priority=1),
                  out("eDP-2", 4627, 310, 1920, 1080, 1.0, (344, 193), priority=2, typ=7))
        moved = D.fix(ds)
        apply(ds, moved)
        self.assertSound(ds)
        by_conn = {d.connector: (d.x, d.y) for d in ds}
        self.assertEqual(by_conn["DP-9"], (0, 0))
        self.assertEqual(by_conn["DP-2"], (2400, 0))
        self.assertEqual(by_conn["eDP-2"], (4627, 310))

    def test_one_screen_needs_nothing(self):
        ds = topo(out("eDP-1", 0, 0, 1920, 1080, typ=7))
        self.assertSound(ds)
        self.assertTrue(ds[0].primary)


class ScreenMatching(unittest.TestCase):
    def test_screens_matches_by_connector_and_normalized_origin(self):
        # KScreen reports a shifted origin (1920, 0) while Plasma reports (0, 0)
        ds = topo(out("DP-2", 1920, 0, 2560, 1440, 1.0, (597, 336), priority=1),
                  out("HDMI-A-1", 4480, 0, 3840, 2160, 1.5, (1440, 810)),
                  edid={"DP-2": ASUS2K, "HDMI-A-1": MITV})
        with tempfile.TemporaryDirectory() as tmp:
            img_a = Path(tmp) / "a.jpg"
            img_b = Path(tmp) / "b.jpg"
            img_a.write_bytes(b"a")
            img_b.write_bytes(b"b")

            # 1. Direct connector mapping from screenForConnector()
            fake_by_conn = [
                {"id": 10, "screen": 0, "connector": "DP-2", "x": 0, "y": 0, "w": 2560, "h": 1440, "image": f"file://{img_a}"},
                {"id": 11, "screen": 1, "connector": "HDMI-A-1", "x": 2560, "y": 0, "w": 2560, "h": 1440, "image": f"file://{img_b}"},
            ]
            with mock.patch.object(S.displays, "probe", return_value=ds), \
                 mock.patch.object(S.displays, "remember", return_value={}), \
                 mock.patch.object(S.migrate, "upgrade"), \
                 mock.patch.object(S.panel, "shell", return_value=json.dumps(fake_by_conn)):
                matched = S.screens(cfg={})
            self.assertEqual([(s["name"], s["label"], s["image"]) for s in matched],
                             [("DP-2", "1440p", str(img_a)), ("HDMI-A-1", "4K TV", str(img_b))])

            # 2. Coordinate fallback when Plasma has normalized origin to (0, 0) and connector is omitted
            fake_no_conn = [
                {"id": 10, "screen": 0, "connector": "", "x": 0, "y": 0, "w": 2560, "h": 1440, "image": str(img_a)},
                {"id": 11, "screen": 1, "connector": "", "x": 2560, "y": 0, "w": 2560, "h": 1440, "image": str(img_b)},
            ]
            with mock.patch.object(S.displays, "probe", return_value=ds), \
                 mock.patch.object(S.displays, "remember", return_value={}), \
                 mock.patch.object(S.migrate, "upgrade"), \
                 mock.patch.object(S.panel, "shell", return_value=json.dumps(fake_no_conn)):
                matched_fb = S.screens(cfg={})
            self.assertEqual([(s["name"], s["image"]) for s in matched_fb],
                             [("DP-2", str(img_a)), ("HDMI-A-1", str(img_b))])


class Size(unittest.TestCase):
    def comfort(self, *a, **k):
        return D.comfort(topo(out(*a, **k))[0])

    def test_standard_sizes(self):
        ds = {d.connector: d for d in today()}
        laptop, k4, qhd = (D.comfort(ds[c]) for c in ("eDP-1", "DP-1", "HDMI-A-1"))
        self.assertLess(laptop, k4)                         # a 1080p laptop panel, seen close: smaller
        self.assertAlmostEqual(k4, qhd, delta=0.05)         # the 27" 4K and 27" 1440p look alike
        self.assertTrue(0.75 <= laptop <= 1.0 and 0.85 <= k4 <= 1.1, (laptop, k4))

    def test_an_8k_left_at_scale_1_gets_a_big_ui(self):
        big = self.comfort("DP-1", 0, 0, 7680, 4320, 1.0, (697, 392))
        self.assertGreaterEqual(big, 2.5)
        self.assertEqual(D.ui_scale(topo(out("DP-1", 0, 0, 7680, 4320, 1.0, (697, 392)))[0], {}), big)
        self.assertIsNotNone(D.scale_advice(topo(out("DP-1", 0, 0, 7680, 4320, 1.0, (697, 392)))[0]))

    def test_everything_grows_with_the_systems_text(self):
        with tempfile.TemporaryDirectory() as d:
            f = Path(d) / "kdeglobals"

            def at(font, before="[Colors:Window]\nfont=9\n\n"):
                f.write_text(f"{before}[General]\nColorScheme=RiceA\n{font}\n\n[KDE]\nfont=Other,20,-1\n")
                return D.text_scale(f)
            self.assertEqual(at("font=Inter,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"), 1.0)
            self.assertEqual(at("font=Inter,12.5,-1,5,400,0,0,0,0,0"), 1.25)
            self.assertEqual(at("font=Inter,16,-1,5,400,0,0,0,0,0"), 1.5)                  # (no further than their room goes)
            self.assertEqual(at("font=Inter,8,-1,5,400,0,0,0,0,0"), 1.0)                   # (smaller letters: nothing shrinks)
            self.assertEqual(at("font=Inter,-1,16,5,400,0,0,0,0,0"), 1.2)                  # (a size in pixels)
            self.assertEqual((at("fixed=Hack,20,-1"), at("font="), at("font=Inter")), (1.0, 1.0, 1.0))
            f.unlink()
            self.assertEqual(D.text_scale(f), 1.0)
        one = topo(out("DP-1", 0, 0, 2560, 1440, 1.0, (597, 336)))[0]
        with mock.patch.object(D, "text_scale", return_value=1.0):
            was = [D.ui_scale(one, c) for c in ({}, {"ui": {"auto": False, "size": 1.1}}, {"displays": {one.id: {"size": 1.3}}})]
        with mock.patch.object(D, "text_scale", return_value=1.5):
            now = [D.ui_scale(one, c) for c in ({}, {"ui": {"auto": False, "size": 1.1}}, {"displays": {one.id: {"size": 1.3}}})]
            advice = D.scale_advice(one)
            self.assertAlmostEqual(D.standard(one), D.comfort(one) * 1.5, delta=0.01)       # (the launcher and the top bar too)
        self.assertAlmostEqual(now[0], was[0] * 1.5, delta=0.02)
        self.assertAlmostEqual(now[1], 1.65)
        self.assertEqual(now[2], 1.3)               # a size picked for this very screen is that size
        self.assertIsNone(advice)                   # (Plasma's own scale isn't questioned for it)

    def test_unknown_physical_size_is_guessed_from_resolution(self):
        self.assertTrue(0.8 <= self.comfort("HDMI-A-1", 0, 0, 1920, 1080, 1.0, (16, 9)) <= 1.2)
        self.assertGreater(self.comfort("HDMI-A-1", 0, 0, 7680, 4320, 1.0), 2.0)

    def test_a_tv_is_seen_from_further(self):
        """A 55" 4K TV at scale 1 seen from the couch needs ~2.5x (TVs ship at 200-250 %); at that scale it's
        standard."""
        tv = self.comfort("HDMI-A-1", 0, 0, 3840, 2160, 1.0, (1210, 680))
        self.assertTrue(2.0 <= tv <= 3.0, tv)
        self.assertAlmostEqual(self.comfort("HDMI-A-1", 0, 0, 3840, 2160, 2.5, (1210, 680)), 1.0, delta=0.1)

    def test_settings(self):
        d = today()[1]
        auto = D.comfort(d)
        self.assertEqual(D.ui_scale(d, {}), round(auto, 2))
        self.assertEqual(D.ui_scale(d, {"ui": {"size": 1.2}}), round(auto * 1.2, 2))
        self.assertEqual(D.ui_scale(d, {"ui": {"auto": False, "size": 1.3}}), 1.3)
        self.assertEqual(D.ui_scale(d, {"ui": {"size": 1.2}, "displays": {d.id: {"size": 1.5}}}), 1.5)
        self.assertEqual(D.ui_scale(d, {"ui": {"auto": False, "size": 9}}), 3.5)

    def test_seam_free_scales(self):
        ds = {d.connector: d for d in today()}
        self.assertEqual(D.seam_free(ds["DP-1"]), 1.6)      # 3840 / 1.7 = 2258.82 -> 1.6 gives 2400 x 1350
        self.assertIsNone(D.seam_free(ds["eDP-1"]))         # 1920 / 1.25 = 1536: already whole


class Themes(unittest.TestCase):
    """presets.plan: a theme saved on some screens, loaded on others."""
    LAYOUT = [{"id": "L", "x": 0, "y": 0, "main": False, "image": "/w/laptop.jpg"},
              {"id": "K", "x": 1536, "y": 0, "main": False, "image": "/w/4k.jpg", "overrides": {"mood": "neon"}},
              {"id": "Q", "x": 3795, "y": 0, "main": True, "image": "/w/1440.jpg"}]

    def screens(self, *spec):
        return [{"id": i, "x": x, "main": m, "name": i.lower()} for i, x, m in spec]

    def test_same_setup(self):
        plan = api.presets.plan({"layout": self.LAYOUT}, self.screens(("L", 0, False), ("K", 1536, False), ("Q", 3795, True)))
        self.assertEqual({i: (w["image"], w["how"]) for i, w in plan.items()},
                         {"L": ("/w/laptop.jpg", "same"), "K": ("/w/4k.jpg", "same"), "Q": ("/w/1440.jpg", "same")})
        self.assertEqual(plan["K"]["overrides"], {"mood": "neon"})

    def test_laptop_alone_gets_its_own(self):
        plan = api.presets.plan({"layout": self.LAYOUT}, self.screens(("L", 0, True)))
        self.assertEqual(plan["L"]["image"], "/w/laptop.jpg")

    def test_another_machine_maps_by_role(self):
        plan = api.presets.plan({"layout": self.LAYOUT}, self.screens(("A", 0, True), ("B", 1920, False)))
        self.assertEqual((plan["A"]["image"], plan["A"]["how"], plan["A"]["from"]), ("/w/1440.jpg", "role", "Q"))
        self.assertEqual((plan["B"]["image"], plan["B"]["how"]), ("/w/laptop.jpg", "role"))   # then left to right

    def test_more_screens_than_saved_mirror_the_main_one(self):
        one = [{"id": "L", "x": 0, "main": True, "image": "/w/laptop.jpg"}]
        plan = api.presets.plan({"layout": one}, self.screens(("L", 0, False), ("K", 1536, False), ("Q", 3795, True)))
        self.assertEqual(plan["L"]["how"], "same")
        self.assertEqual({i: (w["image"], w["how"]) for i, w in plan.items() if i != "L"},
                         {"K": ("/w/laptop.jpg", "mirror"), "Q": ("/w/laptop.jpg", "mirror")})

    def test_materials_go_with_the_wallpaper_sizes_stay_with_the_monitor(self):
        mats = {"L": {"taskbar": "solid", "launcher": "matte", "windows": "satin"},
                "Q": {"taskbar": "liquid", "launcher": "liquid", "windows": "solid"}}
        layout = [dict(e, materials=mats.get(e["id"], {}), size=1.2 if e["id"] == "L" else None) for e in self.LAYOUT]
        same = api.presets.plan({"layout": layout}, self.screens(("L", 0, False), ("Q", 3795, True)))
        self.assertEqual((same["L"]["materials"], same["L"]["size"]), (mats["L"], 1.2))
        self.assertIsNone(same["Q"]["size"])
        other = api.presets.plan({"layout": layout}, self.screens(("A", 0, True), ("B", 1920, False), ("C", 4000, False), ("D", 6000, False)))
        self.assertEqual(other["A"]["materials"], mats["Q"])           # the main screen's, by role
        self.assertNotIn("size", other["A"])                           # a size fits a monitor, not a role
        self.assertEqual(other["D"]["materials"], mats["Q"])           # a screen left over mirrors the main one
        old = api.presets.plan({"layout": self.LAYOUT}, self.screens(("L", 0, True)))
        self.assertEqual(old["L"]["materials"], {})                    # an older look has none
        self.assertNotIn("size", old["L"])

    def test_a_look_brings_back_everything_it_has(self):
        P = api.presets
        look = {"layout": [{"id": "Q", "x": 0, "main": True, "image": "/w/q.jpg", "size": None,
                            "materials": {"taskbar": "aurora", "launcher": "noise", "windows": "solid"}},
                           {"id": "L", "x": -1536, "main": False, "image": "/w/l.jpg", "size": 1.2,
                            "materials": {"taskbar": "solid", "launcher": "matte", "windows": "clear"},
                            "places": {"windows": {"tint": "primary", "amount": 0.4}}}],
                "settings": {"launcher": {"style": "atom", "size": 1.1}, "selector": {"style": "glide"},
                             "top": {"size": 1.4}, "ui": {"size": 1.0, "auto": True}, "modules": {"voice": True}},
                "lights": {"razer": {"brightness": 40}}}
        ss = self.screens(("Q", 0, True), ("L", -1536, False))
        want = P.plan(look, ss)
        cfg = {"launcher": {"style": "simplified", "size": 1.0}, "ui": {"size": 1.0},
               "displays": {"Q": {"size": 1.3}}, "modules": {"voice": False},
               "material_places": {"sheets": {"frost": 9}, "Q": {"keys": {"outline": 1.0}}}}
        with tempfile.TemporaryDirectory() as t, mock.patch.object(P, "LIGHTS", Path(t) / "rgb.json"):
            self.assertFalse(P.look_matches(look, want, ss, cfg))
            self.assertTrue(P.apply_look(look, want, cfg))             # the own sizes changed: the bars refit
            self.assertEqual(json.loads((Path(t) / "rgb.json").read_text()), look["lights"])
            self.assertTrue(P.look_matches(look, want, ss, cfg))
            self.assertFalse(P.apply_look(look, want, cfg))            # (again: nothing to refit)
        self.assertEqual(cfg["launcher"], {"style": "atom", "size": 1.1})
        self.assertEqual((cfg["selector"], cfg["top"], cfg["ui"]), ({"style": "glide"}, {"size": 1.4}, {"size": 1.0, "auto": True}))
        self.assertEqual(cfg["modules"], {"voice": False})              # modules are never in a look
        self.assertEqual(cfg["materials"]["Q"], {"taskbar": "aurora", "launcher": "none", "sheets": "aurora",
                                                  "windows": "solid", "keyboard": "solid"})
        self.assertEqual(cfg["displays"], {"L": {"size": 1.2}})         # Q follows the taskbar size again
        from atom import materials
        self.assertEqual(materials.chosen("L", cfg), {"windows": {"tint": "primary", "amount": 0.4}})   # (not the sheets'
        self.assertEqual(materials.chosen("Q", cfg), {"sheets": {"frost": 9.0}, "keys": {"outline": 1.0}})  # frost: Q's stays,
                                                                        # its entry is from before looks kept the places)

    def test_an_older_look_leaves_the_rest_alone(self):
        P = api.presets
        ss = self.screens(("L", 0, True))
        cfg = {"launcher": {"style": "atom"}, "materials": {"L": {"taskbar": "liquid"}}, "displays": {"L": {"size": 1.2}}}
        before = json.loads(json.dumps(cfg))
        with tempfile.TemporaryDirectory() as t, mock.patch.object(P, "LIGHTS", Path(t) / "rgb.json"):
            self.assertFalse(P.apply_look({"layout": self.LAYOUT}, P.plan({"layout": self.LAYOUT}, ss), cfg))
            self.assertFalse((Path(t) / "rgb.json").exists())
        self.assertEqual(cfg, before)


class DeskLayout(unittest.TestCase):
    """The desk's clock block stays on screen whatever the screen's shape: landscape-shaped on landscape and
    square screens, stacked (portrait-shaped) on portrait ones, never stretched, never too small to read."""
    IMG = sorted((Path(__file__).parent / "fixtures").glob("*.jpg"))[0]

    def test_shapes(self):
        from atom import layout
        wide = layout.place(self.IMG, 2560, 1440)["clock"]
        for w, h in ((1440, 2560), (800, 800), (3440, 1440), (1080, 1920), (1024, 600), (800, 480)):
            L = layout.place(self.IMG, w, h)
            self.assertEqual(L["stacked"], h > w, (w, h))
            c = L["clock"]
            self.assertTrue(c["h"] > c["w"] if h > w else c["w"] > c["h"], (w, h, c))
            self.assertTrue(L["media"]["w"] > L["media"]["h"], (w, h, L["media"]))    # the music card stays wide
            for box in (L["clock"], L["media"]):
                self.assertTrue(0 <= box["x"] and box["x"] + box["w"] <= w, (w, h, box))
                self.assertTrue(0 <= box["y"] and box["y"] + box["h"] <= h, (w, h, box))
            self.assertGreaterEqual(c["h"], min(layout.MIN_H, h * 0.6) - layout.CELL, (w, h, c))   # tiny: still readable
        ultra = layout.place(self.IMG, 3440, 1440)["clock"]
        self.assertEqual((ultra["w"], ultra["h"]), (wide["w"], wide["h"]))           # not stretched

    def test_backing_measures(self):
        """The clock reports how busy its spot is and the contrast left for its ink; a flat picture is calm, a
        noisy one asks for the backing."""
        from PIL import Image
        import numpy as np
        from atom import layout
        with tempfile.TemporaryDirectory() as t:
            flat, noise = Path(t) / "flat.png", Path(t) / "noise.png"
            Image.new("RGB", (640, 360), (20, 24, 40)).save(flat)
            rng = np.random.default_rng(1)
            Image.fromarray(rng.integers(0, 255, (360, 640, 3), dtype=np.uint8)).save(noise)
            calm, busy = layout.place(flat, 1920, 1080), layout.place(noise, 1920, 1080)
        self.assertLess(calm["busy"], 0.05)
        self.assertGreater(calm["contrast"], 10)
        self.assertEqual((calm["ink"], calm["backing"]), ("light", False))
        self.assertGreater(busy["busy"], layout.BUSY)
        self.assertTrue(busy["backing"])
        self.assertTrue(layout.needs_backing(0.1, 2.5) and not layout.needs_backing(0.1, 9))
        # Per-edge wallpaper strip metrics for docked taskbar adaptive readability
        for edge in ("bottom", "top", "left", "right"):
            self.assertIn(edge, calm["barStrips"])
            self.assertLess(calm["barStrips"][edge]["busy"], 0.05)
            self.assertGreater(busy["barStrips"][edge]["busy"], 0.4)

    def test_backing_setting(self):
        """settings desk.backing: off, auto (the default, also for anything unknown) or always; a saved look
        keeps it (the Theme page's Desktop)."""
        from atom import layout, presets
        self.assertEqual(layout.backing_mode({}), "auto")
        self.assertEqual(layout.backing_mode({"desk": {"backing": "Always"}}), "always")
        self.assertEqual(layout.backing_mode({"desk": {"backing": "off"}}), "off")
        self.assertEqual(layout.backing_mode({"desk": {"backing": "loud"}}), "auto")
        repo = Path(__file__).resolve().parent.parent
        self.assertEqual(layout.backing_mode(json.loads((repo / "settings.default.json").read_text())), "auto")
        self.assertIn("backing", presets.LOOK_SETTINGS["desk"])

    def test_date_and_gpu_ring_settings(self):
        """settings desk.date (auto, short, long, off) and bar.gpus (busiest, each): anything unknown is the default;
        a saved look keeps both."""
        from atom import gpus, layout, presets
        self.assertEqual(layout.date_mode({}), "auto")
        self.assertEqual(layout.date_mode({"desk": {"date": "Long"}}), "long")
        self.assertEqual(layout.date_mode({"desk": {"date": "weekday"}}), "auto")
        self.assertEqual(gpus.rings_mode({}), "busiest")
        self.assertEqual(gpus.rings_mode({"bar": {"gpus": "each", "style": "liquid"}}), "each")
        self.assertEqual(gpus.rings_mode({"bar": {"gpus": 2}}), "busiest")
        repo = Path(__file__).resolve().parent.parent
        dflt = json.loads((repo / "settings.default.json").read_text())
        self.assertEqual((layout.date_mode(dflt), gpus.rings_mode(dflt)), ("auto", "busiest"))
        self.assertEqual([S.music_mode(c) for c in ({}, {"desk": {"music": "Off"}}, {"desk": {"music": "loud"}}, dflt)], ["on", "off", "on", "on"])
        self.assertLessEqual({"clock", "date", "music"}, set(presets.LOOK_SETTINGS["desk"]))
        self.assertIn("gpus", presets.LOOK_SETTINGS["bar"])


class Hdr(unittest.TestCase):
    def hdr_topo(self, tv_hdr=False, desk_hdr=False, tv_wcg=True):
        tv = dict(out("HDMI-A-1", 2400, 0, 3840, 2160, 1.5, (1440, 810), typ=6), hdr=tv_hdr)
        if tv_wcg:
            tv["wcg"] = tv_hdr
        desk = dict(out("DP-9", 0, 0, 3840, 2160, 1.6, (597, 336), priority=1), hdr=desk_hdr, wcg=desk_hdr)
        sdr = out("eDP-2", 4960, 0, 1920, 1080, 1.0, (344, 193), typ=7)
        return topo(desk, tv, sdr, edid={"DP-9": ASUS4K, "HDMI-A-1": MITV, "eDP-2": PANEL})

    def test_parse_detects_hdr_and_wcg_capabilities(self):
        ds = {d.connector: d for d in self.hdr_topo(tv_hdr=True, desk_hdr=False, tv_wcg=False)}
        self.assertEqual((ds["HDMI-A-1"].hdr_capable, ds["HDMI-A-1"].hdr, ds["HDMI-A-1"].wcg_capable), (True, True, False))
        self.assertEqual((ds["DP-9"].hdr_capable, ds["DP-9"].hdr, ds["DP-9"].wcg_capable), (True, False, True))
        self.assertEqual((ds["eDP-2"].hdr_capable, ds["eDP-2"].hdr, ds["eDP-2"].wcg_capable), (False, False, False))
        # hdrEnabled fallback (older/alternate kscreen-doctor JSON)
        alt = topo(dict(out("DP-1", 0, 0, 2560, 1440), hdrEnabled=True))[0]
        self.assertTrue(alt.hdr_capable and alt.hdr)

    def test_hdr_state_and_args(self):
        ds = self.hdr_topo(tv_hdr=False, desk_hdr=True, tv_wcg=False)
        st = D.hdr_state(ds)
        self.assertEqual(st["total"], 3)
        self.assertEqual([(s["connector"], s["label"], s["hdr"], s["tv"]) for s in st["screens"]],
                         [("DP-9", "4K", True, False), ("HDMI-A-1", "4K TV", False, True)])
        # Enabling/disabling includes wcg only when the output advertises wcg capability
        self.assertEqual(D.hdr_args(ds, ["DP-9"], False), ["output.DP-9.hdr.disable", "output.DP-9.wcg.disable"])
        self.assertEqual(D.hdr_args(ds, ["HDMI-A-1"], True), ["output.HDMI-A-1.hdr.enable"])
        # Match by display id too; SDR screens yield no args
        self.assertEqual(D.hdr_args(ds, ["AUS-2755-SBLMQS095780"], True), ["output.DP-9.hdr.enable", "output.DP-9.wcg.enable"])
        self.assertEqual(D.hdr_args(ds, ["eDP-2"], True), [])
        # Toggle on mixed state turns off; when all off turns on
        self.assertEqual(D.hdr_args(ds, [], None),
                         ["output.DP-9.hdr.disable", "output.DP-9.wcg.disable", "output.HDMI-A-1.hdr.disable"])
        all_off = self.hdr_topo(tv_hdr=False, desk_hdr=False, tv_wcg=True)
        self.assertEqual(D.hdr_args(all_off, [], None),
                         ["output.DP-9.hdr.enable", "output.DP-9.wcg.enable",
                          "output.HDMI-A-1.hdr.enable", "output.HDMI-A-1.wcg.enable"])

    def test_write_hdr_and_set_hdr(self):
        with tempfile.TemporaryDirectory() as tmp:
            state_dir = Path(tmp) / "state"
            hdr_file = state_dir / "hdr.json"
            with mock.patch.object(D, "HDR_STATE", hdr_file), mock.patch.object(D.util, "STATE", state_dir):
                # Non-empty probe writes hdr.json
                ds_off = self.hdr_topo(tv_hdr=False, desk_hdr=False)
                st = D.write_hdr(ds_off)
                self.assertEqual(st["total"], 3)
                self.assertEqual(json.loads(hdr_file.read_text()), st)
                # Empty probe (KScreen unavailable) keeps the last saved state
                self.assertEqual(D.write_hdr([]), st)
                self.assertEqual(json.loads(hdr_file.read_text()), st)
                # set_hdr calls kscreen-doctor and writes the updated state
                ds_on = self.hdr_topo(tv_hdr=True, desk_hdr=False)
                fake_ok = mock.Mock(returncode=0, stdout="", stderr="")
                with mock.patch.object(D, "probe", side_effect=[ds_off, ds_on]), \
                     mock.patch.object(D.util, "run", return_value=fake_ok) as run_mock:
                    ok, after, err = D.set_hdr(["HDMI-A-1"], True)
                self.assertTrue(ok)
                self.assertEqual(err, "")
                run_mock.assert_called_once_with("kscreen-doctor", "output.HDMI-A-1.hdr.enable", "output.HDMI-A-1.wcg.enable")
                self.assertTrue(next(s for s in after["screens"] if s["connector"] == "HDMI-A-1")["hdr"])
                # Non-HDR target fails cleanly without invoking kscreen-doctor
                with mock.patch.object(D, "probe", return_value=ds_off), \
                     mock.patch.object(D.util, "run") as run_mock:
                    ok, _, err = D.set_hdr(["eDP-2"], True)
                self.assertFalse(ok)
                self.assertIn("HDR", err)
                run_mock.assert_not_called()


if __name__ == "__main__":
    unittest.main()
