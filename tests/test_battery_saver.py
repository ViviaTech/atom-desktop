"""bin/battery-saver.py: the pure parts (which screen, which rate, when to restore). Nothing here touches the
real screens, profile or keyboards."""
import importlib.util
import json
import re
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("battery_saver", ROOT / "bin/battery-saver.py")
bs = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bs)
from atom import caps  # noqa: E402  (battery-saver.py put the repo on the path)


def mode(i, w, h, hz):
    return {"id": str(i), "name": f"{w}x{h}@{round(hz)}", "refreshRate": hz, "size": {"width": w, "height": h}}


LAPTOP = [mode(1, 1920, 1080, 60.004), mode(2, 1920, 1080, 144), mode(3, 640, 480, 59.94)]
MONITOR = [mode(1, 2560, 1440, 144), mode(2, 2560, 1440, 60), mode(3, 1920, 1080, 60)]


def output(name, cur, modes, typ=6, enabled=True):
    return {"name": name, "type": typ, "connected": True, "enabled": enabled, "currentModeId": str(cur), "modes": modes}


class FindPanel(unittest.TestCase):
    def test_laptop_screen_whatever_its_connector(self):
        for conn in ("eDP-1", "eDP-2"):
            ks = {"outputs": [output("HDMI-A-1", 1, MONITOR), output(conn, 2, LAPTOP, typ=7)]}
            name, cur, _ = bs.find_panel(ks)
            self.assertEqual((name, cur["refreshRate"]), (conn, 144))

    def test_externals_are_never_the_panel(self):
        self.assertIsNone(bs.find_panel({"outputs": [output("HDMI-A-1", 1, MONITOR), output("DP-1", 1, MONITOR)]}))

    def test_lid_closed(self):
        self.assertIsNone(bs.find_panel({"outputs": [output("eDP-1", 2, LAPTOP, typ=7, enabled=False)]}))


class Rates(unittest.TestCase):
    def test_slowest_at_the_same_resolution(self):
        self.assertEqual(bs.slower(LAPTOP[1], LAPTOP)["id"], "1")

    def test_already_slow(self):
        self.assertIsNone(bs.slower(LAPTOP[0], LAPTOP))

    def test_never_under_60(self):
        modes = [mode(1, 1920, 1080, 144), mode(2, 1920, 1080, 48), mode(3, 1920, 1080, 90)]
        self.assertEqual(bs.slower(modes[0], modes)["id"], "3")

    def test_restore(self):
        saved = {"size": [1920, 1080], "was": 144, "set": 60.0}
        self.assertEqual(bs.back_to(LAPTOP[0], LAPTOP, saved)["id"], "2")

    def test_ids_changed_since(self):        # the panel came back on another connector, its modes renumbered
        modes = [mode(7, 1920, 1080, 144), mode(8, 1920, 1080, 60.004)]
        self.assertEqual(bs.back_to(modes[1], modes, {"size": [1920, 1080], "was": 144, "set": 60.0})["id"], "7")

    def test_user_changed_it_meanwhile(self):
        modes = [mode(1, 1920, 1080, 60), mode(2, 1920, 1080, 120), mode(3, 1920, 1080, 144)]
        self.assertIsNone(bs.back_to(modes[1], modes, {"size": [1920, 1080], "was": 144, "set": 60}))
        self.assertIsNone(bs.back_to(LAPTOP[2], LAPTOP, {"size": [1920, 1080], "was": 144, "set": 60}))

    def test_already_back(self):
        self.assertIsNone(bs.back_to(LAPTOP[1], LAPTOP, {"size": [1920, 1080], "was": 144, "set": 144}))


class State(unittest.TestCase):
    def test_legacy_screens_entry(self):
        old = {"on": True, "screens": {"HDMI-A-1": ["2560x1440@144", "2560x1440@60"],
                                       "eDP-2": ["1920x1080@144", "1920x1080@60"]}}
        self.assertEqual(bs.legacy_panel(old), {"size": [1920, 1080], "was": 144.0, "set": 60.0})
        self.assertIsNone(bs.legacy_panel({"on": True}))

    def test_powerdevil_ac_profile(self):
        self.assertEqual(bs.powerdevil_ac_profile("[AC][Display]\nDimDisplayWhenIdle=false\n"), "")
        self.assertEqual(bs.powerdevil_ac_profile("[AC][Performance]\nPowerProfile=performance\n"
                                                  "[Battery][Performance]\nPowerProfile=power-saver\n"), "performance")
        self.assertEqual(bs.powerdevil_ac_profile("[Battery][Performance]\nPowerProfile=power-saver\n"), "")


class WayBack(unittest.TestCase):
    def test_saved_before_the_first_change(self):
        """Whatever stops it halfway, `off` (or the charger) can put everything back."""
        f, seen = Path(self.enterContext(tempfile.TemporaryDirectory())) / "saver.json", []

        def step(name):
            return lambda *a: seen.append((name, a, json.loads(f.read_text()) if f.exists() else {}))
        for k, v in {"FILE": f, "on_battery": lambda: True, "profile": lambda: "balanced",
                     "lit_keyboards": lambda: ["laptop"], "kscreen": lambda: {"outputs": [output("eDP-1", 2, LAPTOP)]},
                     "set_profile": step("profile"), "lights": step("lights"), "set_mode": step("mode")}.items():
            self.enterContext(mock.patch.object(bs, k, v))
        bs.turn_on()
        self.assertEqual([(n, a) for n, a, _ in seen], [("profile", ("power-saver",)), ("lights", (["laptop"], False)),
                                                        ("mode", ("eDP-1", "1"))])
        for _, _, saved in seen:
            self.assertEqual({k: saved[k] for k in ("on", "profile", "keyboards", "panel")},
                             {"on": True, "profile": "balanced", "keyboards": ["laptop"],
                              "panel": {"size": [1920, 1080], "was": 144, "set": 60.0, "connector": "eDP-1"}})


class ItsOptions(unittest.TestCase):
    """What it does is chosen (atom/options: battery_saver.*): a part that's off is neither touched nor put back."""

    def setUp(self):
        self.file, self.did, self.cfg = Path(self.enterContext(tempfile.TemporaryDirectory())) / "saver.json", [], {}
        self.battery = True
        for k, v in {"FILE": self.file, "on_battery": lambda: self.battery, "profile": lambda: "balanced",
                     "lit_keyboards": lambda: ["laptop"], "kscreen": lambda: {"outputs": [output("eDP-1", 2, LAPTOP)]},
                     "set_profile": lambda *a: self.did.append("profile"), "lights": lambda ids, on: ids and self.did.append("lights"),
                     "set_mode": lambda *a: self.did.append("screen")}.items():
            self.enterContext(mock.patch.object(bs, k, v))
        self.enterContext(mock.patch.object(bs.util, "settings", lambda: self.cfg))
        self.enterContext(mock.patch.dict(caps.found(), battery=True))          # (CI's machine has none)

    def test_each_part_can_be_left_out(self):
        parts = {"power_profile": "profile", "keyboard_lights": "lights", "laptop_screen": "screen"}
        for off, step in parts.items():
            self.did.clear()
            self.file.unlink(missing_ok=True)
            self.cfg = {"battery_saver": {off: False}}
            bs.turn_on()
            self.assertEqual(self.did, [s for s in parts.values() if s != step], off)
        saved = json.loads(self.file.read_text())
        self.assertEqual((saved["profile"], saved["keyboards"], saved["panel"]), ("balanced", ["laptop"], None))

    def test_by_itself_only_when_asked_to(self):
        bs.sync()
        self.assertFalse(self.file.exists())
        self.cfg = {"battery_saver": {"auto_start": True}}
        bs.sync()
        self.assertTrue(json.loads(self.file.read_text())["on"])

    def test_not_where_its_module_is_off(self):
        self.cfg = {"battery_saver": {"auto_start": True}, "modules": {"battery_saver": {"mode": "off"}}}
        bs.sync()
        self.assertFalse(self.file.exists())

    def test_ended_by_hand_it_waits_for_the_next_unplug(self):
        self.cfg = {"battery_saver": {"auto_start": True}}
        on = lambda: json.loads(self.file.read_text())["on"]
        bs.sync()
        bs.turn_off()
        bs.sync()
        self.assertFalse(on())
        self.battery = False
        bs.sync()
        self.battery = True
        bs.sync()
        self.assertTrue(on())


class LeavesTheRadiosAlone(unittest.TestCase):
    """Power saving never costs connectivity (the user's rule, 2026-12-02): on battery the user is on a hotspot or
    café Wi-Fi, where Wi-Fi power save stalled the link for seconds; Bluetooth carries their headphones."""

    def test_no_network_or_radio_tools(self):
        src = (ROOT / "bin/battery-saver.py").read_text()
        code = src.split('"""', 2)[2]          # (past the docstring, which may name them)
        for word in ("iw", "rfkill", "ethtool", "powertop", "tlp", "nmcli", "bluetoothctl", "/sys/class/net",
                     "/sys/bus/pci", "power/control", "pcie_aspm", "power_save", "powersave"):
            self.assertNotRegex(code, rf"[\"'/ ]{re.escape(word)}[\"' /]", word)


if __name__ == "__main__":
    unittest.main()
