"""What Gemini's signs cost while it works (modules/gemini): the clock behind them and the questions to T3 Code, offscreen with qmltestrunner
in a home of its own; and that its shader is built from its source."""
import os
import re
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from tests.qmljs import ROOT, RUNNER, passes

UI = ROOT / "modules/gemini/plasmoid/contents/ui"


class GeminiRest(unittest.TestCase):
    @unittest.skipUnless(RUNNER, "needs qmltestrunner (qt6-declarative)")
    def test_clock_and_questions(self):
        with tempfile.TemporaryDirectory() as home:
            Path(home, ".t3/userdata").mkdir(parents=True)
            Path(home, ".t3/userdata/statev2.sqlite-wal").write_text("")
            Path(home, "asked").write_text("")
            probe = Path(home, ".config/plasma-rice/modules/gemini/bin/t3-activity.py")
            probe.parent.mkdir(parents=True)
            probe.write_text("import os, pathlib\nwith open(pathlib.Path.home() / 'asked', 'a') as f: f.write('x')\nprint('{\"running\": 0}')\n")
            where = f"{ROOT / 'modules/gemini/qml'}:{Path.home() / '.local/lib/qt6/qml'}"
            with mock.patch.dict(os.environ, {"HOME": home, "QML_XHR_ALLOW_FILE_READ": "1", "QML_XHR_ALLOW_FILE_WRITE": "1", "QML_IMPORT_PATH": where}):
                said = passes(self, "tst_gemini_rest.qml")
        self.assertNotIn("TypeError", said)

    def test_nothing_runs_at_the_screens_rate(self):
        """(AGENTS.md: no looping animations in panel widgets)"""
        for f in UI.glob("*.qml"):
            code = re.sub(r"//[^\n]*", "", f.read_text())
            self.assertNotIn("Animation.Infinite", code, f.name)
            self.assertNotIn("FrameAnimation", code, f.name)

    def test_shader_is_built_from_its_source(self):
        frag, built = UI / "gravity_wave.frag", UI / "gravity_wave.frag.qsb"
        self.assertIn("-o gravity_wave.frag.qsb gravity_wave.frag", frag.read_text())
        self.assertGreater(built.stat().st_size, 1000)
        import shutil
        import subprocess
        qsb = next((q for q in ("/usr/lib/qt6/bin/qsb", shutil.which("qsb") or "") if q and Path(q).exists()), None)
        if qsb:
            with tempfile.TemporaryDirectory() as d:
                subprocess.run([qsb, "--glsl", "300 es,150,330", "--hlsl", "50", "--msl", "12", "-o", f"{d}/x.qsb", str(frag)], check=True, capture_output=True)
                self.assertEqual(Path(d, "x.qsb").read_bytes(), built.read_bytes(), "run the command in gravity_wave.frag's header")


if __name__ == "__main__":
    unittest.main()
