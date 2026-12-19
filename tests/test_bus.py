"""Atom.Native's Bus (pkg/atom-native/src/bus.cpp): what QML sets is kept as plain values, so Peek (other processes'
way in over D-Bus: KWin's rice_islands asks for "cover", pad.py for "padShell", the doctor for each Atom bar's
health) writes it as JSON. Before 2026-12-19 a JS object set from QML stayed a QJSValue and every Peek of it read
"" (rice_islands never knew which screens the launcher covered). Runs tests/qml/bus.qml offscreen against the
build tree (pkg/atom-native/build.sh) or ATOM_NATIVE_QML=<a qml folder holding Atom/Native>."""
import json
import os
import shutil
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCES = [ROOT / "pkg/atom-native/src" / f for f in ("bus.cpp", "bus.h")]
BUILT = ROOT / "pkg/atom-native/build/qml"


def native():
    if os.environ.get("ATOM_NATIVE_QML"):
        return Path(os.environ["ATOM_NATIVE_QML"]), None
    lib = BUILT / "Atom/Native/libatomnative.so"
    if not lib.exists():
        return None, "needs Atom.Native built from this checkout: pkg/atom-native/build.sh (or ATOM_NATIVE_QML=<qml folder>)"
    if any(s.stat().st_mtime > lib.stat().st_mtime for s in SOURCES):
        return None, "Atom.Native's build is older than bus.cpp: run pkg/atom-native/build.sh"
    return BUILT, None


def why_not():
    return "needs qml6 (qt6-declarative)" if not shutil.which("qml6") else native()[1]


@unittest.skipIf(why_not(), why_not())
class Bus(unittest.TestCase):
    def test_values_set_from_qml_peek_as_json(self):
        qml_dir, _ = native()
        env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_FORCE_STDERR_LOGGING="1", QML_IMPORT_PATH=str(qml_dir))
        env.pop("DBUS_SESSION_BUS_ADDRESS", None)        # (no bus: never the user's plasmashell's /Atom)
        r = subprocess.run(["qml6", str(ROOT / "tests/qml/bus.qml")], env=env, capture_output=True, text=True, timeout=60)
        line = next((l for l in (r.stdout + r.stderr).splitlines() if "BUS " in l), None)
        self.assertIsNotNone(line, (r.stdout + r.stderr)[-1500:])
        out = json.loads(line.split("BUS ", 1)[1])
        self.assertEqual(json.loads(out["object"]), {"a": [1, "x"], "b": {"c": True}})
        self.assertEqual(out["changes"], 1)                  # (the same value again is no change)
        self.assertEqual(out["back"], "xtrue")               # (QML reads it back as an object)
        self.assertEqual((out["string"], out["number"], out["list"], out["none"]), ('"word"', "2.5", '["p",3]', "null"))
        self.assertEqual(json.loads(out["posted"]), {"k": [2]})
        self.assertEqual(out["cleared"], "null")
