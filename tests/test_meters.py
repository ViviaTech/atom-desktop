"""The meters' own logic: the storage meter's reading of df (plasmoids/com.viviatech.storage/contents/ui/disks.js,
tests/qml/tst_disks.qml). Their panels run nested in tools/nested/test-meters.sh, the system rings' GPUs in
tests/test_gpus.py."""
import unittest

from tests.qmljs import RUNNER, passes


@unittest.skipUnless(RUNNER, "qmltestrunner (qt6-declarative) isn't here")
class Storage(unittest.TestCase):
    def test_disks(self):
        passes(self, "tst_disks.qml")


if __name__ == "__main__":
    unittest.main()
