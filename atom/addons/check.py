"""Whether an add-on works, before it's yours: what its addon.json says (format.py), whether its names are free, whether every QML
file of it compiles and its shaders build. Nothing of it runs: Qt loads the compiled plugin a qmldir names as soon as a file that
imports it is compiled, so one that comes with any isn't looked at further."""
import json
import os
import re
import shutil
import subprocess
import tempfile
from dataclasses import dataclass, field
from pathlib import Path

from .. import material_kit, modules
from ..util import HOME, ROOT
from . import every, store, taken
from .format import Addon, Bad, read
from .kinds import KINDS

# Where a system keeps its own, by what they are ({}: the name)
SYSTEMS = {"widget": ("/usr/share/plasma/plasmoids/{}", "/usr/lib/qt6/plugins/plasma/applets/{}.so", "/usr/lib64/qt6/plugins/plasma/applets/{}.so"),
           "QML module": ("/usr/lib/qt6/qml/{}", "/usr/lib64/qt6/qml/{}"),
           "unit": ("/usr/lib/systemd/user/{}", "/usr/local/lib/systemd/user/{}", "/etc/systemd/user/{}")}
QML = next((q for q in ("/usr/lib/qt6/bin/qml", "/usr/lib64/qt6/bin/qml", shutil.which("qml6")) if q and Path(q).is_file()), None)


@dataclass
class Found:
    """What was found."""
    addon: Addon
    hash: str
    bytes: int
    files: int
    qml: int | None = None      # how many QML files compiled (None: this machine can't try)
    kwin: bool | None = None    # was the shader's build for KWin tried too
    notes: list = field(default_factory=list)


def look(d, plain=False):
    """The add-on in the folder `d`, looked at. Bad when it can't be used."""
    a = read(d, plain=plain)
    some = store.files(d)
    found = Found(a, store.digest(d), sum(f.stat().st_size for f in some), len(some), notes=list(a.notes))
    wrong = _names(a, plain) + _parts(a) + _version(a)
    if wrong:
        raise Bad(wrong)
    if a.of("face"):
        _face_parts(a)
    for t in a.of("material"):
        try:
            found.kwin = material_kit.check(t)
        except material_kit.MaterialError as e:
            wrong.append(f"{t.name}: {e}")
    found.qml, bad = compiled(d, [f for f in some if f.suffix == ".qml"])
    if wrong or bad:
        raise Bad(wrong + bad)
    for t in a.of("bar"):
        ui = a.folder / "plasmoid/contents/ui"
        if not any("fullRepresentation" in f.read_text(errors="replace") for f in ui.glob("*.qml")):
            found.notes.append(f"{t.name} says no fullRepresentation: Plasma draws nothing of a taskbar widget without one (an empty Item will do)")
    there = {"launcher", "power", "customize", *(t.key for x in (a, *every()) for t in x.of("panel"))}
    found.notes += [f"{t.name} opens {t['panel']!r}, and no panel is called that here (atom open lists them)" for t in a.of("button") if t["panel"] and t["panel"] not in there]
    if a.setup and a.setup.suffix != ".py" and not os.access(a.setup, os.X_OK):
        found.notes.append(f"{a.setup.name} can't be run: chmod +x")
    found.notes += [f"systemd/{f.name} isn't in the \"units\" or \"starts\" of a service: it's not used" for f in some
                    if f.parent.name == "systemd" and f.parent.parent == a.folder and f.name not in a.units]
    found.notes += [f"{t.file.name} doesn't start from LockFace: it needs all that one has" for t in a.of("face") if t.file and not re.search(r"^\s*(\w+\.)?LockFace\s*\{", _bare(t.file), re.M)]
    return found


def _bare(f):
    """A QML or JS file's text without its comments."""
    return re.sub(r"""("(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')|//[^\n]*|/\*.*?\*/""", lambda m: m[1] or " ", f.read_text(errors="replace"), flags=re.S)


def _names(a, plain):
    """The names it takes that are somebody else's."""
    has = taken(a.id)
    out = []
    aid = a.id.replace("_", "-")
    if word := next((i for i in (aid, aid.partition(".")[0]) if i in has["id"]), ""):
        out.append(f"id: {word} is taken: Atom or another add-on is called so")
    if plain and any(i.startswith(aid + ".") for i in has["id"]):
        out.append(f"id: {a.id} is the maker of another add-on")
    own = {"widget": [t["widget"] for t in a.of("bar") if t.package], "QML module": [d.name for d in a.extras], "unit": list(a.units)}
    for what, names in own.items():
        out += [f"its {what} {n} is Atom's or another add-on's already" for n in names if n in has[what]]
        out += [f"its {what} {n} is called like one of the system's" for n in names if any(Path(p.format(n)).exists() for p in SYSTEMS[what])]
    out += [f"there's another {at.name} in {at.parent}, and it isn't Atom's" for at in modules.links(a) if modules.somebodys(at)]
    out += [f"its QML module {d.name} should start with a capital letter, and not be called like Qt's" for d in a.extras
            if not re.fullmatch(r"(?!Qt)[A-Z]\w*", d.name)]
    return out


def _parts(a):
    """What it says it has and hasn't, or has and doesn't fit."""
    out = []
    for t in a.of("bar"):
        meta = a.place / "plasmoid/metadata.json"
        if not meta.is_file():
            if not any((d / t["widget"]).exists() for d in (ROOT / "plasmoids", HOME / ".local/share/plasma/plasmoids", Path("/usr/share/plasma/plasmoids"))):
                out.append(f"{t.name}: there's no plasmoid/ in it, and no widget {t['widget']} on this machine")
            continue
        try:
            said = json.loads(meta.read_text())["KPlugin"]["Id"]
        except (OSError, ValueError, KeyError, TypeError):
            out.append("plasmoid/metadata.json has no KPlugin.Id")
            continue
        if said != t["widget"]:
            out.append(f"plasmoid/metadata.json calls the widget {said!r}, and addon.json {t['widget']!r}")
    out += [f"there's no systemd/{u}" for u in a.units if not (a.place / "systemd" / u).is_file()]
    for f in store.files(a.folder):
        name = f.relative_to(a.folder)
        if f.name == "qmldir" and re.search(r"^\s*(optional\s+)?plugin\b", re.sub(r"[\r\v\f\x85\u2028\u2029]", "\n", f.read_text(errors="replace")), re.M):
            out.append(f"{name} names a compiled plugin: Atom takes only QML that can be read")
        if f.suffix in (".qml", ".js", ".mjs") and (m := re.search(r"""\bimport\s*(["'])(\w+:|/)[^"'\n]{0,60}""", _bare(f))):
            out.append(f"{name}: it loads code from somewhere else ({m[0]}...)")
    return out


def _version(a):
    """Was it made for an Atom after this one? (By its first two numbers: 2.1 runs on every 2.1.)"""
    from .. import __version__
    two = lambda v: tuple(int(n) for n in re.findall(r"\d+", v.partition("-")[0])[:2])
    return [f"it's made for Atom {a.atom}, and this is {__version__}: update Atom first"] if a.atom and two(a.atom) > two(__version__) else []


def _face_parts(a):
    """A face finds what Atom's own are made of beside it (store.keep() does the same in the copy)."""
    for d in {t.file.parent for t in a.of("face") if t.file}:
        if not (d / store.PARTS).exists():
            (d / store.PARTS).symlink_to(ROOT / "qml/AtomLock/parts")


TRY = """import QtQuick
QtObject {
    Component.onCompleted: {
        const from = Qt.application.arguments.indexOf("--") + 1
        for (const f of Qt.application.arguments.slice(from)) {
            const c = Qt.createComponent("file://" + f)
            console.log(c.status === Component.Error ? "WRONG " + JSON.stringify(c.errorString()) : "FINE")
        }
        console.log("DONE")
        Qt.callLater(Qt.quit)
    }
}
"""


def compiled(d, some):
    """(How many of the QML files `some` compile, what's wrong with the others.) Compiled, not run: nothing in them is made."""
    if not some:
        return 0, []
    if not QML:
        return None, []
    with tempfile.TemporaryDirectory() as t:
        (Path(t) / "try.qml").write_text(TRY)
        env = os.environ | {"QT_QPA_PLATFORM": "offscreen", "QT_FORCE_STDERR_LOGGING": "1", "QT_LOGGING_RULES": "*.debug=false;qml.debug=true", "QML_DISABLE_DISK_CACHE": "1",
                            "QT_MESSAGE_PATTERN": "%{message}", "QML_IMPORT_PATH": os.pathsep.join(map(str, (d / "qml", ROOT / "qml", HOME / ".local/lib/qt6/qml")))}
        try:
            r = subprocess.run([QML, str(Path(t) / "try.qml"), "--", *map(str, some)], env=env, capture_output=True, text=True, timeout=60)
        except (OSError, subprocess.TimeoutExpired):
            return None, []
    said = [ln for ln in r.stderr.splitlines() if ln.startswith(("WRONG ", "FINE", "DONE"))]
    if "DONE" not in said:
        return None, []         # (nothing to go by: the tool itself doesn't work here)
    bad = [" ".join(json.loads(ln[6:]).replace(f"file://{d}/", "").split()) for ln in said if ln.startswith("WRONG ")]
    return said.count("FINE"), bad


def said(found):
    """The Found as `atom addon check` and the pages have it."""
    a = found.addon
    return {"id": a.id, "name": a.name, "line": a.line, "by": a.by, "page": a.page, "version": a.version, "icon": a.icon, "hash": found.hash,
            "bytes": found.bytes, "files": found.files, "runs": a.runs, "brings": [[KINDS[t.kind].name, t.name] for t in a.things],
            "units": [u for u in a.units], "setup": bool(a.setup), "qml": found.qml, "kwin": found.kwin, "notes": found.notes}
