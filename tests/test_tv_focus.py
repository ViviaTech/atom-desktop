"""bin/tv-focus.py: pure tests for TV discovery, atomic kscreen-doctor plans (focus & restore), mode matching,
EDID remapping and displayd sync decisions. Nothing here touches the real displays or KWin."""
import contextlib
import importlib.util
import io
import json
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("tv_focus", ROOT / "bin/tv-focus.py")
tf = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tf)


def mode(i, w, h, hz):
    return {"id": str(i), "name": f"{w}x{h}@{round(hz)}", "refreshRate": hz, "size": {"width": w, "height": h}}


def out(name, modes, cur, pos=(0, 0), scale=1.0, rot=1, prio=1, enabled=True, connected=True, typ=14, mm=(597, 336),
        pref=None):
    return {
        "name": name, "type": typ, "connected": connected, "enabled": enabled, "currentModeId": str(cur),
        "modes": modes, "preferredModes": [str(x) for x in (pref or [modes[0]["id"]])],
        "pos": {"x": pos[0], "y": pos[1]}, "scale": scale, "rotation": rot, "priority": prio,
        "sizeMM": {"width": mm[0], "height": mm[1]}, "replicationSource": 0,
    }


M_4K = [mode(71, 3840, 2160, 60.0), mode(73, 3840, 2160, 143.99)]
M_1440 = [mode(1, 2560, 1440, 59.95), mode(3, 2560, 1440, 160.0)]
M_LAPTOP = [mode(38, 1920, 1080, 60.0), mode(39, 1920, 1080, 144.0)]
M_TV = [mode(40, 3840, 2160, 60.0), mode(47, 3840, 2160, 119.88)]

EDIDS = {
    "DP-1": {"maker": "AUS", "product": "2755", "serial": "SBLMQS095780", "model": "VG27UQ1A", "mm_w": 600, "mm_h": 340},
    "DP-3": {"maker": "AUS", "product": "27fa", "serial": "S1LMQS102173", "model": "VG27AQA1A", "mm_w": 600, "mm_h": 340},
    "eDP-2": {"maker": "CMN", "product": "1556", "serial": "", "model": "N156HMA-GA1", "mm_w": 340, "mm_h": 190},
    "HDMI-A-1": {"maker": "XMD", "product": "0030", "serial": "1", "model": "Mi TV", "mm_w": 1440, "mm_h": 810},
}


def full_setup(tv_enabled=True, others_enabled=True, tv_connected=True, dp1_connected=True):
    return {"outputs": [
        out("DP-1", M_4K, 73, pos=(0, 0), scale=1.6, prio=3, enabled=others_enabled, connected=dp1_connected),
        out("DP-3", M_1440, 3, pos=(2401, 98), scale=1.15, prio=1, enabled=others_enabled),
        out("eDP-2", M_LAPTOP, 39, pos=(4628, 270), scale=1.0, prio=2, enabled=others_enabled, typ=7, mm=(344, 193)),
        out("HDMI-A-1", M_TV, 47, pos=(6548, 0), scale=1.5, prio=4, enabled=tv_enabled, connected=tv_connected,
            mm=(1440, 810)),
    ]}


class Discovery(unittest.TestCase):
    def test_detects_tv_even_when_disabled(self):
        items = tf.connected_outputs(full_setup(tv_enabled=False), EDIDS)
        tv = tf.find_tv(items)
        self.assertIsNotNone(tv)
        self.assertEqual(tv.connector, "HDMI-A-1")
        self.assertEqual(tv.id, "XMD-0030-1")
        self.assertFalse(tv.enabled)

    def test_explicit_selector_matches_id_connector_and_name(self):
        items = tf.connected_outputs(full_setup(), EDIDS)
        self.assertEqual(tf.find_tv(items, "AUS-2755-SBLMQS095780").connector, "DP-1")
        self.assertEqual(tf.find_tv(items, "DP-3").connector, "DP-3")
        self.assertEqual(tf.find_tv(items, "mi tv").connector, "HDMI-A-1")
        self.assertIsNone(tf.find_tv(items, "asus"))       # ambiguous: two ASUS monitors

    def test_no_tv_returns_none(self):
        items = tf.connected_outputs(full_setup(tv_connected=False), EDIDS)
        self.assertIsNone(tf.find_tv(items))


class FocusPlan(unittest.TestCase):
    def test_focus_when_tv_already_enabled(self):
        items = tf.connected_outputs(full_setup(tv_enabled=True), EDIDS)
        tv = tf.find_tv(items)
        others = [c for c in items if c.enabled and c.connector != tv.connector]
        args = tf.build_focus_args(tv, others)
        self.assertIn("output.HDMI-A-1.priority.1", args)
        self.assertNotIn("output.HDMI-A-1.enable", args)
        for conn in ("DP-1", "DP-3", "eDP-2"):
            self.assertIn(f"output.{conn}.disable", args)

    def test_focus_enables_tv_when_disabled(self):
        items = tf.connected_outputs(full_setup(tv_enabled=False), EDIDS)
        tv = tf.find_tv(items)
        others = [c for c in items if c.enabled and c.connector != tv.connector]
        args = tf.build_focus_args(tv, others)
        self.assertEqual(args[0], "output.HDMI-A-1.enable")
        self.assertIn("output.HDMI-A-1.mode.47", args)
        self.assertIn("output.DP-3.disable", args)


class RestorePlan(unittest.TestCase):
    def _saved(self, tv_enabled=True):
        before = tf.connected_outputs(full_setup(tv_enabled=tv_enabled), EDIDS)
        tv = tf.find_tv(before)
        others = [c for c in before if c.enabled and c.connector != tv.connector]
        return {
            "on": True,
            "tv": {"id": tv.id, "connector": tv.connector, "name": tv.name, "was_enabled": tv.enabled},
            "outputs": [tf.snapshot_output(c) for c in before if c.enabled],
            "disabled": [c.id for c in others],
        }

    def test_full_atomic_restore_preserves_positions_scales_and_priorities(self):
        saved = self._saved(tv_enabled=True)
        # During TV focus, only HDMI-A-1 is enabled (and KScreen shifted it to 0,0 priority 1)
        focused = full_setup(tv_enabled=True, others_enabled=False)
        focused["outputs"][3]["pos"] = {"x": 0, "y": 0}
        focused["outputs"][3]["priority"] = 1
        items = tf.connected_outputs(focused, EDIDS)

        args, conn_map, restored = tf.build_restore_args(saved, items)
        self.assertEqual(set(restored), {"DP-1", "DP-3", "eDP-2", "HDMI-A-1"})
        self.assertEqual(conn_map["AUS-27fa-S1LMQS102173"], "DP-3")
        # Every saved monitor + the TV's original position/priority are restored
        for expected in (
            "output.DP-1.enable", "output.DP-1.mode.73", "output.DP-1.position.0,0", "output.DP-1.scale.1.6",
            "output.DP-1.priority.3",
            "output.DP-3.enable", "output.DP-3.mode.3", "output.DP-3.position.2401,98", "output.DP-3.scale.1.15",
            "output.DP-3.priority.1",
            "output.eDP-2.enable", "output.eDP-2.mode.39", "output.eDP-2.position.4628,270", "output.eDP-2.scale.1",
            "output.eDP-2.priority.2",
            "output.HDMI-A-1.enable", "output.HDMI-A-1.mode.47", "output.HDMI-A-1.position.6548,0",
            "output.HDMI-A-1.scale.1.5", "output.HDMI-A-1.priority.4",
        ):
            self.assertIn(expected, args)

    def test_edid_rematch_when_connector_and_mode_ids_change(self):
        saved = self._saved(tv_enabled=True)
        # Laptop panel shifted eDP-2 -> eDP-1 and its modes renumbered 38/39 -> 8/9
        shifted_modes = [mode(8, 1920, 1080, 60.0), mode(9, 1920, 1080, 144.01)]
        ks = {"outputs": [
            out("eDP-1", shifted_modes, 8, enabled=False, typ=7, mm=(344, 193)),
            out("HDMI-A-1", M_TV, 47, pos=(0, 0), scale=1.5, prio=1, enabled=True, mm=(1440, 810)),
        ]}
        eds = {"eDP-1": EDIDS["eDP-2"], "HDMI-A-1": EDIDS["HDMI-A-1"]}
        items = tf.connected_outputs(ks, eds)

        args, conn_map, restored = tf.build_restore_args(saved, items)
        self.assertEqual(set(restored), {"eDP-1", "HDMI-A-1"})
        self.assertEqual(conn_map["CMN-1556"], "eDP-1")
        self.assertIn("output.eDP-1.enable", args)
        self.assertIn("output.eDP-1.mode.9", args)          # matched 144 Hz despite new mode id
        # Origin normalized since DP-1 and DP-3 are disconnected (min_x = 4628, min_y = 0)
        self.assertIn("output.eDP-1.position.0,270", args)
        self.assertIn("output.HDMI-A-1.position.1920,0", args)

    def test_disables_tv_back_if_it_was_originally_off(self):
        saved = self._saved(tv_enabled=False)
        items = tf.connected_outputs(full_setup(tv_enabled=True, others_enabled=False), EDIDS)
        args, _, restored = tf.build_restore_args(saved, items)
        self.assertEqual(set(restored), {"DP-1", "DP-3", "eDP-2"})
        self.assertIn("output.HDMI-A-1.disable", args)

    def test_never_disables_tv_if_no_other_displays_are_connected(self):
        saved = self._saved(tv_enabled=False)
        ks = {"outputs": [out("HDMI-A-1", M_TV, 47, enabled=True, mm=(1440, 810))]}
        items = tf.connected_outputs(ks, {"HDMI-A-1": EDIDS["HDMI-A-1"]})
        args, _, restored = tf.build_restore_args(saved, items)
        self.assertEqual(args, [])
        self.assertEqual(restored, [])


class SyncDecisions(unittest.TestCase):
    def _saved(self):
        before = tf.connected_outputs(full_setup(tv_enabled=True), EDIDS)
        tv = tf.find_tv(before)
        others = [c for c in before if c.enabled and c.connector != tv.connector]
        return {
            "on": True,
            "tv": {"id": tv.id, "connector": tv.connector, "name": tv.name, "was_enabled": True},
            "outputs": [tf.snapshot_output(c) for c in before],
            "disabled": [c.id for c in others],
        }

    def test_noop_while_tv_active_and_others_off(self):
        items = tf.connected_outputs(full_setup(tv_enabled=True, others_enabled=False), EDIDS)
        self.assertEqual(tf.sync_action(self._saved(), items), "noop")

    def test_recovers_when_tv_disconnects(self):
        items = tf.connected_outputs(full_setup(tv_connected=False, others_enabled=False), EDIDS)
        self.assertEqual(tf.sync_action(self._saved(), items), "recover")

    def test_recovers_when_tv_is_disabled(self):
        items = tf.connected_outputs(full_setup(tv_enabled=False, others_enabled=False), EDIDS)
        self.assertEqual(tf.sync_action(self._saved(), items), "recover")

    def test_clears_when_user_manually_reenabled_other_displays(self):
        items = tf.connected_outputs(full_setup(tv_enabled=True, others_enabled=True), EDIDS)
        self.assertEqual(tf.sync_action(self._saved(), items), "clear")

    def test_noop_when_already_off(self):
        items = tf.connected_outputs(full_setup(), EDIDS)
        self.assertEqual(tf.sync_action({"on": False}, items), "noop")

    def test_power_blip_keeps_the_snapshot(self):
        # (2026-12-18: TV and monitors gone, KWin lit the laptop as a fallback: that is no manual restore)
        blip = full_setup(tv_connected=False, dp1_connected=False)
        blip["outputs"] = [o for o in blip["outputs"] if o["name"] != "DP-3"]
        items = tf.connected_outputs(blip, EDIDS)
        self.assertEqual(tf.sync_action(self._saved(), items), "noop")

    def test_noop_when_some_desk_monitors_are_back_lit_and_others_missing(self):
        items = tf.connected_outputs(full_setup(tv_enabled=True, others_enabled=True, dp1_connected=False), EDIDS)
        self.assertEqual(tf.sync_action(self._saved(), items), "noop")

    def test_clears_when_tv_gone_and_every_desk_monitor_back_lit(self):
        items = tf.connected_outputs(full_setup(tv_connected=False, others_enabled=True), EDIDS)
        self.assertEqual(tf.sync_action(self._saved(), items), "clear")

    def test_noop_when_nothing_is_seen(self):
        self.assertEqual(tf.sync_action(self._saved(), []), "noop")


class Presence(unittest.TestCase):
    """tv-present.json, for the Control Center's tile: shown while switching would do something."""
    def test_ready_when_the_tv_shares_the_desk(self):
        items = tf.connected_outputs(full_setup(), EDIDS)
        p = tf.presence({"on": False}, items)
        self.assertTrue(p["ready"])
        self.assertEqual((p["tv"]["id"], p["tv"]["connector"]), ("XMD-0030-1", "HDMI-A-1"))
        self.assertEqual(sorted(p["tv"]), ["connector", "id", "name"])

    def test_ready_when_the_tv_is_off(self):
        items = tf.connected_outputs(full_setup(tv_enabled=False), EDIDS)
        self.assertTrue(tf.presence({"on": False}, items)["ready"])

    def test_alone_when_the_tv_is_lit_alone_with_focus_off(self):
        # (TV focus in all but name: the tile shows it on, so there is a way back to the desk screens)
        items = tf.connected_outputs(full_setup(others_enabled=False), EDIDS)
        p = tf.presence({"on": False}, items)
        self.assertTrue(p["ready"])
        self.assertTrue(p["alone"])
        self.assertEqual(p["tv"]["connector"], "HDMI-A-1")

    def test_not_alone_when_nothing_else_is_connected(self):
        setup = full_setup()
        setup["outputs"] = [o for o in setup["outputs"] if o["name"] == "HDMI-A-1"]
        p = tf.presence({"on": False}, tf.connected_outputs(setup, EDIDS))
        self.assertEqual((p["ready"], p["alone"]), (False, False))

    def test_not_alone_while_on(self):
        saved = {"on": True, "tv": {"id": "XMD-0030-1", "connector": "HDMI-A-1", "name": "TV"}}
        items = tf.connected_outputs(full_setup(others_enabled=False), EDIDS)
        self.assertFalse(tf.presence(saved, items)["alone"])

    def test_no_tv(self):
        items = tf.connected_outputs(full_setup(tv_connected=False), EDIDS)
        self.assertEqual(tf.presence({"on": False}, items), {"tv": None, "ready": False, "alone": False})


class WakeDark(unittest.TestCase):
    """`off` with no snapshot while the TV is lit alone: the rest come back where KWin kept them."""
    def test_lights_the_rest_by_priority_tv_last(self):
        items = tf.connected_outputs(full_setup(others_enabled=False), EDIDS)
        tv = tf.find_tv(items)
        dark = tf.left_dark(items, tv)
        self.assertEqual([c.connector for c in dark], ["DP-3", "eDP-2", "DP-1"])
        self.assertEqual(tf.wake_args(tv, dark), [
            "output.DP-3.enable", "output.DP-3.priority.1", "output.eDP-2.enable", "output.eDP-2.priority.2",
            "output.DP-1.enable", "output.DP-1.priority.3", "output.HDMI-A-1.priority.4"])

    def test_nothing_while_another_display_is_lit(self):
        items = tf.connected_outputs(full_setup(), EDIDS)
        self.assertEqual(tf.left_dark(items, tf.find_tv(items)), [])

    def test_nothing_while_the_tv_is_off(self):
        items = tf.connected_outputs(full_setup(tv_enabled=False, others_enabled=False), EDIDS)
        self.assertEqual(tf.left_dark(items, tf.find_tv(items)), [])

    def test_while_on_the_staged_tv(self):
        before = tf.connected_outputs(full_setup(), EDIDS)
        saved = {"on": True, "tv": {"id": "XMD-0030-1", "connector": "HDMI-A-1", "name": "TV"}}
        items = tf.connected_outputs(full_setup(others_enabled=False), EDIDS)
        p = tf.presence(saved, items)
        self.assertTrue(p["ready"])
        self.assertEqual(p["tv"]["id"], tf.find_tv(before).id)

    def test_selector_from_settings(self):
        items = tf.connected_outputs(full_setup(), EDIDS)
        self.assertEqual(tf.presence({"on": False}, items, "DP-3")["tv"]["connector"], "DP-3")


class WayBack(unittest.TestCase):
    """The layout is saved before anything is switched, and never dropped before the desk is back."""

    def setUp(self):
        d = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.saved, self.calls, self.fail, self.items = d / "tv-focus.json", [], False, None
        for k, v in {"FILE": self.saved, "PRESENT": d / "tv-present.json",
                     "probe_all": lambda: self.items or tf.connected_outputs(full_setup(), EDIDS),
                     "snapshot_windows": self.windows, "restore_windows": lambda *a: self.calls.append("restored") or 1,
                     "wait_for_kwin_screens": lambda *a: True}.items():
            self.enterContext(mock.patch.object(tf, k, v))
        self.enterContext(mock.patch.object(tf.util, "run", self.run_))
        self.enterContext(mock.patch.object(tf.util, "settings", lambda: {}))
        self.enterContext(mock.patch.object(tf.time, "sleep", lambda s: None))
        self.enterContext(contextlib.redirect_stderr(io.StringIO()))

    def state(self):
        return json.loads(self.saved.read_text()) if self.saved.exists() else {}

    def windows(self, conns, ids, minimize=True, act=True):
        self.calls.append(("windows", act, bool(self.state().get("on"))))
        return [{"id": "w1", "auto_minimized": minimize}], "w1"

    def run_(self, *cmd, **kw):
        self.calls.append((cmd[0], bool(self.state().get("on"))))
        return subprocess.CompletedProcess(cmd, 1 if self.fail else 0, "", "no")

    def test_saved_before_the_first_change(self):
        tf.turn_on()
        self.assertEqual(self.calls, [("windows", False, False), ("windows", True, True), ("kscreen-doctor", True)])
        self.assertEqual(self.state()["windows"], [{"id": "w1", "auto_minimized": True}])
        self.assertEqual(len(self.state()["outputs"]), 4)

    def test_keeping_the_windows_touches_none(self):
        tf.turn_on(keep_windows=True)
        self.assertNotIn(("windows", True, True), self.calls)

    def test_a_failed_switch_ends_off_with_the_windows_back(self):
        self.fail = True
        with self.assertRaises(SystemExit):
            tf.turn_on()
        self.assertIn("restored", self.calls)
        self.assertFalse(self.state()["on"])

    def test_off_with_the_desk_unplugged_keeps_the_layout(self):
        tf.turn_on()
        before, self.items = self.state(), tf.connected_outputs({"outputs": full_setup()["outputs"][3:]}, EDIDS)
        with self.assertRaises(SystemExit):
            tf.turn_off()
        self.assertEqual(self.state(), before)
        self.items = tf.connected_outputs(full_setup(others_enabled=False), EDIDS)
        tf.turn_off()
        self.assertFalse(self.state()["on"])


class CliParsing(unittest.TestCase):
    def test_parse_flags(self):
        self.assertEqual(tf.parse_args([]), ("status", None, False, False, False))
        self.assertEqual(tf.parse_args(["on", "--tv", "HDMI-A-1", "--keep-windows", "--rgb"]),
                         ("on", "HDMI-A-1", True, False, True))
        self.assertEqual(tf.parse_args(["off", "--no-windows"]), ("off", None, False, True, False))


if __name__ == "__main__":
    unittest.main()
