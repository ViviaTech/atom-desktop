"""atom/gpus.py and bin/gpus.py against fake machines (tests/gpu_trees.py): this laptop (an RTX 4060 + a Radeon
680M APU, the RTX awake or asleep), a desktop with one AMD card, an Intel-only laptop, two NVIDIA cards and no GPU.
A fake nvidia-smi logs its calls: a sleeping GPU must never be asked."""
import importlib.util
import json
import os
import shutil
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

    def test_intel_fallback_files(self):
        root = T.build(self.tmp, "intel-laptop")
        card = root / "sys/bus/pci/devices/0000:00:02.0/drm/card0"
        (card / "gt_RP0_freq_mhz").unlink()                        # the top clock under its other name
        (g,) = gpus.discover(root, cache="")
        self.assertTrue(g["files"]["freqMax"].endswith("gt_max_freq_mhz"))
        (card / "gt_max_freq_mhz").unlink()                        # no top clock at all: no estimate,
        (g,) = gpus.discover(root, cache="")                       # and no file that isn't there
        self.assertNotIn("freqMax", g["files"])
        self.assertFalse(g["estimate"])
        self.assertIn("load", g["missing"])
        self.assertTrue(all(Path(f).exists() for f in g["files"].values()))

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
        root = T.build(self.tmp / "amd", "amd-desktop")
        out = subprocess.run([sys.executable, str(ROOT / "bin/gpus.py"), "read", "--root", str(root)], env=env,
                             capture_output=True, text=True, timeout=30)
        self.assertIn("VRAM 6.0 / 24.0 GB", out.stdout, out.stderr)
        spec = importlib.util.spec_from_file_location("gpus_cli", ROOT / "bin/gpus.py")
        cli = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(cli)
        self.assertEqual(cli._mem(51380224, 8482713600), "49 MB / 7.9 GB")
        self.assertEqual(cli._mem(51380224, None), "49 MB")


@unittest.skipUnless(shutil.which("qml6"), "needs qml6 (qt6-declarative)")
class QmlReader(unittest.TestCase):
    """The widget's reader (qml/Atom/Gpus.qml) offscreen, on the same machines:
    it must read what atom/gpus.py's sample() reads, ask nvidia-smi only about awake GPUs, leave an idle one a quiet
    gap, and ask at once when one wakes up."""

    @classmethod
    def setUpClass(cls):
        cls._tmp = tempfile.TemporaryDirectory()
        tmp = Path(cls._tmp.name)
        plan, cls.expected = [], {}

        def case(name, machine, steps, edit=None, **kw):
            root = T.build(tmp / name, machine, **kw)
            if edit:
                edit(root)
            found = gpus.find(root, cache="", smi_path=T.smi_path(root))
            if any(s.get("dump") for s in steps) and not edit and not any(s.get("write") for s in steps):
                twin = T.build(tmp / (name + "-py"), machine, **kw)    # its own tree: sample() runs the fake smi
                cls.expected[name] = gpus.sample(gpus.find(twin, cache="", smi_path=T.smi_path(twin)))
            plan.append({"name": name, "root": str(root), "found": found, "steps": steps})
            return root, found

        settle = [{"wait": 450, "dump": True}]
        for m in T.MACHINES:
            case(m, m, settle)
        case("laptop-asleep", "laptop", settle, nvidia_asleep=True)
        case("two-nvidia-asleep", "two-nvidia", settle, nvidia_asleep=True)

        def idle(root):                 # the RTX idling: 0 % at 210 MHz
            (root / "smi/0000:01:00.0.csv").write_text(
                "00000000:01:00.0, NVIDIA GeForce RTX 4060 Laptop GPU, 0, 2048, 8188, 45, 3.10, 210, 3000\n")
        _, found = case("idle", "laptop", [{"wait": 900}, {"mark": "eager", "eager": True, "wait": 600},
                                           {"mark": "calm", "eager": False, "wait": 400, "dump": True}], edit=idle)
        found["idleGap"] = 2
        case("busy", "laptop", [{"wait": 700, "dump": True}])
        root = tmp / "wake/laptop/sys/bus/pci/devices/0000:01:00.0/power/runtime_status"
        case("wake", "laptop", [{"wait": 450, "dump": True},
                                {"write": {"path": str(root), "text": "active\n"}, "mark": "woke", "wait": 450, "dump": True}],
             nvidia_asleep=True)
        (tmp / "plan.json").write_text(json.dumps(plan))
        env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_FORCE_STDERR_LOGGING="1",
                   QML_XHR_ALLOW_FILE_READ="1", QML_XHR_ALLOW_FILE_WRITE="1")
        shutil.copy(ROOT / "qml/Atom/Gpus.qml", tmp)            # (alone: beside the rest of the shell it would bring that along)
        shutil.copy(ROOT / "tests/qml/gpus.qml", tmp)
        out = subprocess.run(["qml6", str(tmp / "gpus.qml"), "--", str(tmp / "plan.json")], env=env,
                             capture_output=True, text=True, timeout=60)
        cls.log = out.stderr
        cls.lines = [l[len("qml: "):] for l in out.stderr.splitlines() if l.startswith("qml: ")]

    @classmethod
    def tearDownClass(cls):
        cls._tmp.cleanup()

    def events(self, name):
        """This case's smi asks, marks and dumps, in order."""
        out = []
        for l in self.lines:
            kind, _, rest = l.partition(" ")
            case, _, data = rest.partition(" ")
            if case == name:
                out.append((kind, json.loads(data) if kind == "dump" else data))
        return out

    def dumps(self, name):
        return [d for k, d in self.events(name) if k == "dump"]

    def smis(self, name):
        return [d for k, d in self.events(name) if k == "smi"]

    def test_ran(self):
        self.assertIn("done", self.lines, self.log)
        self.assertNotIn("TypeError", self.log)
        self.assertNotIn("ReferenceError", self.log)
        self.assertFalse([l for l in self.lines if l.startswith("lost")], self.log)

    def test_reads_what_python_reads(self):
        for name, rows in self.expected.items():
            with self.subTest(name):
                got = {e["id"]: e for e in self.dumps(name)[-1]["list"]}
                self.assertEqual(set(got), {r["id"] for r in rows})
                for r in rows:
                    e = got[r["id"]]
                    self.assertEqual(e["asleep"], r["asleep"], r["id"])
                    for k in ("load", "mem", "memTotal", "temp", "power"):
                        if r[k] is None:
                            self.assertIsNone(e[k], (r["id"], k))
                        else:
                            self.assertAlmostEqual(e[k], r[k], places=3, msg=(r["id"], k))

    def test_bar_ring(self):
        d = self.dumps("laptop")[-1]
        self.assertEqual((d["busiest"], round(d["load"]), d["readable"]), ("0000:01:00.0", 50, True))
        self.assertEqual(d["summary"], "RTX 4060 50%  ·  Radeon 680M 7%")
        d = self.dumps("laptop-asleep")[-1]
        self.assertEqual((d["busiest"], round(d["load"])), ("0000:36:00.0", 7))
        self.assertEqual(d["summary"], "RTX 4060 asleep  ·  Radeon 680M 7%")
        self.assertEqual(self.dumps("amd-desktop")[-1]["summary"], "GPU 63%")
        d = self.dumps("no-gpu")[-1]
        self.assertEqual((d["list"], d["busiest"], d["load"], d["readable"]), ([], None, 0, False))

    def test_details(self):
        self.assertEqual(self.dumps("laptop")[-1]["details"],
                         ["discrete  ·  VRAM 2.0 / 8.0 GB  ·  45°C  ·  19 W",
                          "integrated  ·  memory 1.0 / 8.0 GB  ·  58°C  ·  no power reading"])
        self.assertEqual(self.dumps("laptop-asleep")[-1]["details"][0], "discrete  ·  asleep, not woken to read it")
        self.assertEqual(self.dumps("intel-laptop")[-1]["details"],
                         ["integrated  ·  load from its clock  ·  no temperature or power reading"])
        # below a gigabyte in MB: an idle GPU's few MB would read "0.0"
        self.assertEqual(self.dumps("laptop")[-1]["mem"], ["49 MB / 7.9 GB", "2.0 / 8.0 GB", "49 MB"])

    def test_never_asks_a_sleeping_gpu(self):
        self.assertEqual(self.smis("laptop-asleep"), [])
        self.assertEqual(set(self.smis("two-nvidia-asleep")), {"0000:01:00.0"})
        self.assertEqual(self.smis("amd-desktop"), [])
        self.assertEqual(self.smis("intel-laptop"), [])

    def test_idle_gap(self):
        """Idle: one ask, then quiet for the gap (it may fall asleep); the open popup asks every tick."""
        ev = self.events("idle")
        eager = ev.index(("mark", "eager"))
        calm = ev.index(("mark", "calm"))
        self.assertEqual(len([e for e in ev[:eager] if e[0] == "smi"]), 1, ev)
        self.assertGreaterEqual(len([e for e in ev[eager:calm] if e[0] == "smi"]), 3, ev)
        self.assertLessEqual(len([e for e in ev[calm:] if e[0] == "smi"]), 1, ev)
        self.assertEqual(round(self.dumps("idle")[-1]["list"][0]["load"]), 0)

    def test_busy_reads_every_tick(self):
        self.assertGreaterEqual(len(self.smis("busy")), 3)

    def test_wake(self):
        ev = self.events("wake")
        woke = ev.index(("mark", "woke"))
        self.assertFalse([e for e in ev[:woke] if e[0] == "smi"])
        self.assertTrue(ev[woke - 1][1]["list"][0]["asleep"])
        self.assertTrue([e for e in ev[woke:] if e[0] == "smi"])
        after = self.dumps("wake")[-1]["list"][0]
        self.assertFalse(after["asleep"])
        self.assertAlmostEqual(after["load"], 50)


if __name__ == "__main__":
    unittest.main()
