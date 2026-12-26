"""Atom's QML and its JS libraries, run without a desktop by Qt's own test runner."""
import json
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RUNNER = next((c for c in ("/usr/lib/qt6/bin/qmltestrunner", "/usr/lib64/qt6/bin/qmltestrunner", shutil.which("qmltestrunner6"),
                           shutil.which("qmltestrunner-qt6")) if c and Path(c).exists()), None)


def run(qml):
    """One of tests/qml, or a file anywhere."""
    env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_FORCE_STDERR_LOGGING="1")
    # Atom.Native: this checkout's build, else the installed one
    where = [ROOT / "qml", ROOT / "pkg/atom-native/build/qml", Path.home() / ".local/lib/qt6/qml"]
    return subprocess.run([RUNNER, "-input", str(ROOT / "tests" / "qml" / qml), *(a for d in where if d.is_dir() for a in ("-import", str(d)))],
                          cwd=ROOT, env=env, capture_output=True, text=True, timeout=180)


def passes(case, qml):
    """...and what it holds is so. Returns what it wrote."""
    out = run(qml)
    text = out.stdout + out.stderr
    case.assertIn("Totals:", text, text[-3000:])
    case.assertEqual(out.returncode, 0, "\n".join(x for x in text.splitlines() if x.startswith(("FAIL", "   ", "Totals")))[-3000:])
    return text


def value(library, js):
    """What `js` comes to, `Lib` in it being that JS library (its path in the repo)."""
    with tempfile.TemporaryDirectory() as d:
        f = Path(d) / "tst_value.qml"
        f.write_text(f'''import QtTest
import "file://{ROOT / library}" as Lib
TestCase {{ function test_it() {{ console.log("VALUE " + JSON.stringify({js})) }} }}''')
        out = run(f)
    text = out.stdout + out.stderr
    said = [line.split("VALUE ", 1)[1] for line in text.splitlines() if "VALUE " in line]
    if not said:
        raise AssertionError(text[-2000:])
    return json.loads(said[0])
