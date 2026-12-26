"""Add-ons somebody made, for the tests: a home of their own, and the smallest of each kind.

    self.home = added.home(self)                    nothing of this machine's is read or written, no systemctl runs
    d = added.make(self.home / "tides", "marta.tides", [added.BUTTON], options=[...])
    a = added.add(d)                                as `atom addon add` keeps one, without the looking"""
import json
import shutil
import tempfile
from pathlib import Path
from unittest import mock

from atom import lock, material_kit, modules, util
from atom.addons import format as addon_format
from atom.addons import guard, index, store

ROOT = Path(__file__).resolve().parent.parent
BUTTON = {"kind": "button", "toggle": True}
FILES = {"face": ("Face.qml", 'import QtQuick\nimport "AtomParts"\nLockFace {}\n'), "ring": ("Motion.qml", "import Rice\nSelectorFade {}\n"),
         "style": ("Style.qml", "import QtQuick\nItem {}\n"), "strip": ("Strip.qml", "import QtQuick\nItem {}\n"),
         "figure": ("Figure.qml", "import QtQuick\nItem {}\n"),
         "material": ("material.glsl", "vec4 atomMaterial(AtomMaterial m) { return vec4(m.primary, 1.0); }\n")}


def home(case):
    """A home for `case`, a TestCase, that goes with it. `case.ran`: the systemctl calls there would have been; `case.said`: the
    notifications."""
    t = Path(tempfile.mkdtemp())
    case.addCleanup(shutil.rmtree, t, True)
    config, state = t / ".config/atom-plasma", t / ".local/state/rice"
    config.mkdir(parents=True)
    state.mkdir(parents=True)
    case.ran, case.said, run = [], [], util.run

    def systemctl(*cmd, **how):
        if cmd[0] != "systemctl":
            return run(*cmd, **how)
        case.ran.append(" ".join(cmd[1:]).removeprefix("--user "))
        return mock.Mock(returncode=0, stdout="", stderr="")
    for obj, name, value in ((util, "HOME", t), (util, "CONFIG", config), (util, "STATE", state), (util, "SETTINGS", config / "settings.json"),
                             (util, "run", systemctl), (util, "notify", lambda *a, **k: case.said.append(a)), (util, "hold_lock", lambda *a, **k: None),
                             (modules, "UNITS", t / ".config/systemd/user"), (modules, "PLASMOIDS", t / ".local/share/plasma/plasmoids"),
                             (modules, "QML", t / ".local/lib/qt6/qml"), (lock, "OUT", state / "lock"), (lock, "DATA", state / "lock/Data.qml"),
                             (lock, "WEATHER", state / "lock/Weather.qml"), (lock, "LAST", state / "lock/data.json"), (lock, "WORKS", state / "lock/works.json")):
        case.enterContext(mock.patch.object(obj, name, value))
    kept(case, config, state)
    return t


def kept(case, config, state):
    """Only what's kept of the add-ons is in those folders (for a case whose home is its own already)."""
    for obj, name, value in ((store, "HERE", config / "addons"), (store, "REGISTRY", config / "addons.json"), (index, "FILE", state / "addons.json"),
                             (material_kit, "BUILD_DIR", state / "materials")):
        case.enterContext(mock.patch.object(obj, name, value))


def write(folder, files):
    """{path in `folder`: text (None: empty)}."""
    for name, text in files.items():
        f = Path(folder) / name
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_text(text or "")
    return Path(folder)


def make(folder, aid, brings=(BUTTON,), files=None, **more):
    """An add-on in `folder`, with the file each thing it brings is made of."""
    said = {"format": 1, "id": aid, "name": aid.rpartition(".")[2].capitalize(), "version": "1.0", "atom": "2.0", "brings": list(brings)} | more
    own = {t.get("file") or FILES[t["kind"]][0]: FILES[t["kind"]][1] for t in brings if t["kind"] in FILES}
    return write(folder, own | {"addon.json": json.dumps(said, indent=1)} | (files or {}))


def add(folder, linked=False):
    """It's one of the person's from now on, as one of before where its id has no maker."""
    a = addon_format.read(folder, plain="." not in json.loads((Path(folder) / "addon.json").read_text())["id"])
    return store.keep(a, folder, folder, linked)


def crashed(case, times=1):
    """displayd's Guard, after the shell died that often just after it started."""
    state, clock = [0, "success"], [0.0]
    g = guard.Guard(lambda: tuple(state), lambda: clock[0])
    for _ in range(times):
        g.starts()
        clock[0] += 5
        life = g.gone()
        state[:] = [state[0] + 1, "core-dump"]
        case.last = g.ended(life)
    return g
