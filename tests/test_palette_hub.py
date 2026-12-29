"""A screen's colours, shared by everything on it (qml/Rice/PaletteHub.qml, PaletteScreen.qml, RicePalette.qml): offscreen with
qmltestrunner, in a home of its own whose palettes it writes."""
import json
import os
import re
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from tests.qmljs import ROOT, RUNNER, passes


class PaletteHub(unittest.TestCase):
    @unittest.skipUnless(RUNNER, "needs qmltestrunner (qt6-declarative)")
    def test_one_fade_a_screen(self):
        with tempfile.TemporaryDirectory() as home:
            state = Path(home, ".local/state/rice")
            state.mkdir(parents=True)
            for output, primary in (("A", "#ff0000"), ("B", "#0000ff"), ("C", "#00ffff"), ("F", "#ff0000")):
                (state / f"palette-{output}.json").write_text(json.dumps({"primary": primary, "muted": "#808080", "on_surface": "#ffffff"}))
            native = Path.home() / ".local/lib/qt6/qml"         # (the installed Atom.Native, from the real home)
            with mock.patch.dict(os.environ, {"HOME": home, "QML_XHR_ALLOW_FILE_READ": "1", "QML_XHR_ALLOW_FILE_WRITE": "1",
                                              "QML_IMPORT_PATH": str(native)}):
                said = passes(self, "tst_palette_hub.qml")
        for bad in ("TypeError", "ReferenceError", "Binding loop", "Cyclic", "graphics scene"):
            self.assertNotIn(bad, said)

    def test_only_the_screen_reads_the_file(self):
        """Every widget's palette once read it again at each step of its bar's fading accent."""
        code = re.sub(r"//.*", "", (ROOT / "qml/Rice/RicePalette.qml").read_text())
        for word in ("WatchedJson", "XMLHttpRequest", "Kirigami", "RiceShell"):
            self.assertNotIn(word, code)
        self.assertNotIn("file.read()", (ROOT / "qml/Rice/PaletteScreen.qml").read_text())


if __name__ == "__main__":
    unittest.main()
