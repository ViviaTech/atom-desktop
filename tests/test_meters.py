"""The meters' own logic: the storage meter's reading of df (plasmoids/com.viviatech.storage/contents/ui/disks.js,
tests/qml/tst_disks.qml). Their panels run nested in tools/nested/test-meters.sh, the system rings' GPUs in
tests/test_gpus.py."""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_control_levels import RUNNER, run  # noqa: E402


@unittest.skipUnless(RUNNER, "qmltestrunner (qt6-declarative) isn't here")
class Storage(unittest.TestCase):
    def test_disks(self):
        out = run("tst_disks.qml")
        text = out.stdout + out.stderr
        self.assertIn("Totals:", text, text[-3000:])
        self.assertEqual(out.returncode, 0, "\n".join(l for l in text.splitlines() if l.startswith(("FAIL", "   ", "Totals")))[-3000:])


if __name__ == "__main__":
    unittest.main()
