"""atom/gpus.py and bin/gpus.py against fake machines (tests/gpu_trees.py): this laptop (an RTX 4060 + a Radeon
680M APU, the RTX awake or asleep), a desktop with one AMD card, an Intel-only laptop, two NVIDIA cards and no GPU.
A fake nvidia-smi logs its calls: a sleeping GPU must never be asked."""
import json
import os
import subprocess
import sys
import tempfile
import types
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(Path(__file__).resolve().parent))
from atom import gpus  # noqa: E402
import gpu_trees as T  # noqa: E402

GIB, MIB = T.GIB, T.MIB


class Machines(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = Path(self._tmp.name)

    def tearDown(self):
        self._tmp.cleanup()

    def machine(self, name, **kw):
        root = T.build(self.tmp / ("asleep" if kw.get("nvidia_asleep") else "awake"), name, **kw)
        return root, gpus.find(root, cache="", smi_path=T.smi_path(root))

    def by_id(self, rows):
        return {r["id"]: r for r in rows}

    def test_this_laptop_awake(self):
        root, found = self.machine("laptop")
        nv, amd = found["gpus"]
        self.assertEqual((nv["id"], nv["vendor"], nv["driver"], nv["smi"]), ("0000:01:00.0", "nvidia", "nvidia", True))
        self.assertEqual((nv["name"], nv["short"], nv["integrated"]), ("NVIDIA GeForce RTX 4060 Laptop GPU", "RTX 4060", False))
        self.assertEqual((amd["name"], amd["short"], amd["integrated"]), ("Radeon 680M", "Radeon 680M", True))
        # the APU's hwmon power is its package's (CPU included): not offered as the GPU's
        self.assertNotIn("power", amd["files"])
        self.assertEqual(amd["missing"], ["power"])
        self.assertEqual(len(amd["files"]["mem"]), 2)             # its carve-out + GTT
        self.assertTrue(found["smi"]["cmd"][0].endswith("smi/nvidia-smi"))
        rows = self.by_id(gpus.sample(found))
        r = rows["0000:01:00.0"]
        self.assertFalse(r["asleep"])
        self.assertAlmostEqual(r["load"], 50)
        self.assertEqual((r["mem"], r["memTotal"], r["temp"], r["power"]), (2048 * MIB, 8188 * MIB, 45, 18.5))
        a = rows["0000:36:00.0"]
        self.assertEqual((a["load"], a["mem"], a["memTotal"], a["temp"], a["power"]), (7, GIB, 8 * GIB, 58, None))
        self.assertEqual(gpus.busiest(rows.values())["short"], "RTX 4060")
        # one ask, for the awake NVIDIA only
        calls = T.smi_calls(root)
        self.assertEqual(len(calls), 1)
        self.assertTrue(calls[0].endswith("-i 0000:01:00.0"), calls)

    def test_this_laptop_asleep(self):
        root, found = self.machine("laptop", nvidia_asleep=True)
        nv = found["gpus"][0]
        # named from the PCI database: the driver's own name could wake it
        self.assertEqual((nv["name"], nv["short"]), ("GeForce RTX 4060 Max-Q / Mobile", "RTX 4060"))
        rows = self.by_id(gpus.sample(found))
        self.assertTrue(rows["0000:01:00.0"]["asleep"])
        self.assertIsNone(rows["0000:01:00.0"]["load"])
        self.assertEqual(gpus.busiest(rows.values())["short"], "Radeon 680M")
        self.assertEqual(T.smi_calls(root), [])                    # never woken
        gpus.top(found, root, wait=0)
        self.assertEqual(T.smi_calls(root), [])

    def test_amd_desktop(self):
        root, found = self.machine("amd-desktop")
        self.assertIsNone(found["smi"])                           # no NVIDIA: nvidia-smi isn't offered
        (g,) = found["gpus"]
        self.assertEqual((g["vendor"], g["integrated"], g["estimate"], g["missing"]), ("amd", False, False, []))
        self.assertEqual(g["name"], "Radeon RX 7900 XTX Pulse")  # its subsystem's name
        self.assertTrue(g["files"]["temp"].endswith("temp1_input"))  # "edge", not junction or memory
        (r,) = gpus.sample(found)
        self.assertEqual((r["load"], r["mem"], r["memTotal"], r["temp"], r["power"]), (63, 6 * GIB, 24 * GIB, 61, 212))

    def test_intel_laptop(self):
        root, found = self.machine("intel-laptop")
        (g,) = found["gpus"]
        self.assertEqual((g["vendor"], g["driver"], g["name"], g["short"]), ("intel", "i915", "Iris Xe Graphics", "Iris Xe"))
        self.assertTrue(g["integrated"])
        self.assertTrue(g["estimate"])                              # busy % needs root: from its clock
        self.assertEqual(g["missing"], ["temperature", "power"])  # shared memory isn't "missing"
        (r,) = gpus.sample(found)
        self.assertAlmostEqual(r["load"], 50)                     # 700 MHz between 100 and 1300
        self.assertIsNone(r["mem"])

    def test_intel_asleep_in_rc6(self):
        self.assertEqual(gpus.intel_load(0, 100, 1300), 0)
        self.assertEqual(gpus.intel_load(1300, 100, 1300), 100)
        self.assertIsNone(gpus.intel_load(None, 100, 1300))

    def test_two_nvidia(self):
        root, found = self.machine("two-nvidia")
        self.assertEqual([g["short"] for g in found["gpus"]], ["RTX 4090", "RTX 4060"])
        rows = self.by_id(gpus.sample(found))
        self.assertAlmostEqual(rows["0000:01:00.0"]["load"], 90)    # 2700 MHz is its highest yet: full weight
        self.assertAlmostEqual(rows["0000:02:00.0"]["load"], 5)     # 10 % busy at half of 60 % of its top clock
        self.assertEqual(rows["0000:01:00.0"]["power"], 410)
        calls = T.smi_calls(root)
        self.assertEqual(len(calls), 1)                             # one nvidia-smi for both
        self.assertTrue(calls[0].endswith("-i 0000:01:00.0,0000:02:00.0"), calls)

    def test_two_nvidia_one_asleep(self):
        root, found = self.machine("two-nvidia", nvidia_asleep=True)
        rows = self.by_id(gpus.sample(found))
        self.assertTrue(rows["0000:02:00.0"]["asleep"])
        self.assertAlmostEqual(rows["0000:01:00.0"]["load"], 90)
        self.assertTrue(T.smi_calls(root)[0].endswith("-i 0000:01:00.0"))

    def test_no_gpu(self):
        root, found = self.machine("no-gpu")
        self.assertEqual(found["gpus"], [])                         # the vfio-bound card isn't ours
        self.assertIsNone(found["smi"])
        self.assertEqual(gpus.sample(found), [])
        self.assertIsNone(gpus.busiest([]))

    def test_nvidia_without_nvidia_smi(self):
        root, found = self.machine("laptop", smi_present=False)
        nv = found["gpus"][0]
        self.assertFalse(nv["smi"])
        self.assertEqual(nv["missing"], ["load", "memory", "temperature", "power"])
        rows = self.by_id(gpus.sample(found))
        self.assertIsNone(rows["0000:01:00.0"]["load"])
        self.assertEqual(gpus.busiest(rows.values())["short"], "Radeon 680M")

    def test_names_remembered(self):
        """Seen awake once, the NVIDIA driver's name stays when it sleeps (no name flip between boots)."""
        cache = self.tmp / "names.json"
        root = T.build(self.tmp / "a", "laptop")
        self.assertEqual(gpus.discover(root, cache)[0]["name"], "NVIDIA GeForce RTX 4060 Laptop GPU")
        asleep = T.build(self.tmp / "b", "laptop", nvidia_asleep=True)
        self.assertEqual(gpus.discover(asleep, cache)[0]["name"], "NVIDIA GeForce RTX 4060 Laptop GPU")
        self.assertEqual(gpus.discover(asleep, "")[0]["name"], "GeForce RTX 4060 Max-Q / Mobile")

    def test_card_numbers_are_not_identity(self):
        """cardN changes between boots: the id is the PCI address, and no path keeps a card number it doesn't need."""
        root, found = self.machine("laptop")
        self.assertEqual([g["id"] for g in found["gpus"]], ["0000:01:00.0", "0000:36:00.0"])
        self.assertNotIn("card", json.dumps(found["gpus"][1]["files"]))

    def test_short_names(self):
        for name, short in [("NVIDIA GeForce RTX 4060 Laptop GPU", "RTX 4060"), ("Iris Xe Graphics", "Iris Xe"),
                            ("UHD Graphics 620", "UHD 620"), ("Radeon 680M", "Radeon 680M"),
                            ("Radeon RX 7600/7600 XT/7600M XT/7600S/7700S / PRO W7600", "Radeon RX 7600"),
                            ("Intel Arc Graphics", "Arc"), ("Arc A770", "Arc A770")]:
            self.assertEqual(gpus.short_name(name), short)
        self.assertEqual(gpus.short_name("Intel Graphics", "intel"), "Intel Graphics")

    def test_top(self):
        root, found = self.machine("laptop")
        T.add_drm_client(root, 777, "blender", 9, "0000:36:00.0", {"gfx": 1_000_000_000, "compute": 0})
        T.add_drm_client(root, 778, "idle-app", 4, "0000:36:00.0", {"gfx": 5_000})

        clock = [100.0]

        def sleep(s):          # half a second passes: blender's gfx engine was busy 250 ms of it
            T.add_drm_client(root, 777, "blender", 9, "0000:36:00.0", {"gfx": 1_250_000_000, "compute": 0})
            clock[0] += 0.5

        real = gpus.time
        gpus.time = types.SimpleNamespace(sleep=sleep, monotonic=lambda: clock[0])
        try:
            rows = gpus.top(found, root)
        finally:
            gpus.time = real
        self.assertEqual([(r["name"], round(r["value"]), r["gpu"]) for r in rows],
                         [("blender", 50, "Radeon 680M"), ("game bin", 40, "RTX 4060")])

    def test_cli(self):
        root = T.build(self.tmp, "intel-laptop")
        env = dict(os.environ, PATH="/usr/bin:/bin")
        out = subprocess.run([sys.executable, str(ROOT / "bin/gpus.py"), "find", "--root", str(root)], env=env,
                             capture_output=True, text=True, timeout=30)
        self.assertEqual(json.loads(out.stdout)["gpus"][0]["short"], "Iris Xe", out.stderr)
        out = subprocess.run([sys.executable, str(ROOT / "bin/gpus.py"), "read", "--root", str(root)], env=env,
                             capture_output=True, text=True, timeout=30)
        self.assertIn("load 50% (from its clock)", out.stdout, out.stderr)
        self.assertIn("not readable: temperature, power", out.stdout)


if __name__ == "__main__":
    unittest.main()
