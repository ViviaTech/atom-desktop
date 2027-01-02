"""The add-ons somebody added: a copy of each, and what was said yes to.

    ~/.config/atom-plasma/addons.json            {"format": 1, "addons": {id: {"version", "hash", "from", "at", ...}}}
    ~/.config/atom-plasma/addons/<id>/<hash>/    the copy, named by what's in it: a new version is another folder, so the shell
                                                 loads it without starting again (the old one goes at the next login: tidy())
    ~/.config/atom-plasma/addons/<id>/now        a link to it, for what has to stay in one place: units, widgets

An entry's `held` keeps it from being used whatever its switch says: "changed" (its files aren't the ones that were agreed to) or
"crashed" (guard.py). `linked`: a folder somebody is working on, used where it is and never checked for changes.

fetch.py gets one from wherever it is, check.py looks at it, commands.py asks and does the rest; atom/modules.py links what's on
where systemd and the desktop find it."""
import os
import time
from pathlib import Path

from .. import util
from .format import FILE, Bad, read
from .kinds import KINDS

HERE = util.CONFIG / "addons"
REGISTRY = util.CONFIG / "addons.json"
FORMAT = 1
PARTS = "AtomParts"             # the link to what Atom's faces are made of, in the copy of an add-on that has one
HELD = {"changed": "its files changed since you added it", "crashed": "the desktop crashed with it"}
_read, _registry = {}, (None, {})


# ---------------------------------------------------------------- which there are
def entries():
    """{id: its entry}."""
    global _registry
    try:
        st = REGISTRY.stat()
    except OSError:
        return {}
    key = (REGISTRY, st.st_mtime_ns, st.st_size, st.st_ino)
    if _registry[0] != key:
        d = util.load_json(REGISTRY)
        some = d.get("addons") if isinstance(d, dict) and d.get("format") == FORMAT else None
        _registry = (key, {i: e for i, e in some.items() if isinstance(e, dict)} if isinstance(some, dict) else {})
    return _registry[1]


def note(aid, **what):
    """Writes that down in the entry of `aid` (None: that isn't so any more); note(aid) alone forgets the add-on."""
    with util.locked("addons"):
        d = util.load_json(REGISTRY) or {"format": FORMAT, "addons": {}}
        old = d.setdefault("addons", {}).pop(aid, {})
        if what:
            d["addons"][aid] = {k: v for k, v in (old | what).items() if v is not None}
        util.save_choices(REGISTRY, d)


def folder(aid, entry=None):
    """Where its files are."""
    e = entries().get(aid, {}) if entry is None else entry
    return Path(e["linked"]) if e.get("linked") else HERE / aid / str(e.get("hash", ""))[:12]


def _all():
    """([every one that can be read], [(id, Bad) of the others])."""
    out, wrong = [], []
    for aid, e in entries().items():
        d = folder(aid, e)
        try:
            st = (d / FILE).stat()
            key = (d, st.st_mtime_ns, st.st_size)
        except OSError:
            key = (d,)
        if _read.get(aid, ("",))[0] != key:
            try:
                a = read(d, plain="." not in aid)
                if a.id != aid:
                    raise Bad([f"it calls itself {a.id!r} now"])
                a.at = HERE / aid / "now"
                _read[aid] = (key, a, None)
            except Bad as bad:
                _read[aid] = (key, None, bad)
        _, a, bad = _read[aid]
        if a:
            a.held = str(e.get("held") or "")
            out.append(a)
        else:
            wrong.append((aid, bad))
    return sorted(out, key=lambda a: a.name.lower()), wrong


def added():
    """All that can be read, on or off."""
    return _all()[0]


def unread():
    """The ids of the ones that can't be read."""
    return [aid for aid, _ in _all()[1]]


def on():
    """The ones that are on."""
    some = added()
    if not some:
        return []
    from .. import modules
    cfg = util.settings()
    return [a for a in some if modules.is_enabled(a, cfg)]


def things(cfg=None, kind=None):
    """What of theirs can be used now: all that the ones that are on bring, and of the others what switches them on."""
    some = [a for a in added() if not a.held and (kind is None or a.of(kind))]
    if not some:
        return []
    from .. import modules
    cfg = util.settings() if cfg is None else cfg
    return [t for a in some for on_ in [modules.is_enabled(a, cfg)] for t in (a.things if kind is None else a.of(kind))
            if (on_ or KINDS[t.kind].stays(t)) and KINDS[t.kind].made(t) is not None]


def problems():
    """[(what's wrong, what to do)]."""
    from .. import material_kit
    out = [(f"the add-ons you added can't be read: {REGISTRY.name}: {why}", f"put {REGISTRY} right, or delete it and add them again")] if (why := util.unreadable(REGISTRY, dict)) else []
    out += [(f"the add-on {aid} can't be used: {'; '.join(bad.wrong)}", f"atom addon update {aid}, or atom addon remove {aid}") for aid, bad in _all()[1]]
    for a in added():
        if a.held:
            out.append((f"{a.name} is off: {HELD.get(a.held, a.held)}", f"atom addon on {a.id} (it asks first), or atom addon remove {a.id}"))
        else:
            out += [(f"{t.name} is left out: {why.splitlines()[0]}", f"atom addon check {folder(a.id)}") for t in a.of("material") if t.file and (why := material_kit.wrong(t))]
    return out


# ---------------------------------------------------------------- its files
def files(d):
    """Every file of the add-on in `d`, in order. (What a program leaves there, and what starts with a dot, isn't its.)"""
    out = []
    for top, dirs, names in os.walk(d):
        dirs[:] = sorted(x for x in dirs if x[0] != "." and x not in ("__pycache__", PARTS))
        out += [Path(top) / n for n in sorted(names) if n[0] != "." and not n.endswith((".pyc", ".qmlc", ".jsc")) and n != PARTS]
    return out


def digest(d):
    """What's in it, as one number: every file's name, whether it can be run, and its bytes."""
    import hashlib
    h = hashlib.sha256()
    for f in files(d):
        data = f.read_bytes()
        h.update(f"{f.relative_to(d)}\0{int(os.access(f, os.X_OK))}\0{len(data)}\0".encode() + data)
    return h.hexdigest()


def keep(a, where, came_from="", linked=False):
    """The add-on `a`, read from the folder `where`, is one of yours from now on (its files copied; `linked`: used where they are).
    Whatever was held of it isn't any more."""
    home, linked_to = HERE / a.id, Path(where).resolve()
    if linked and linked_to.is_relative_to(HERE.resolve()):
        raise Bad(["that's Atom's own copy of it: copy it somewhere else to work on it"])
    if linked and not (linked_to / FILE).is_file():
        raise Bad([f"it has no {FILE} (one from before there was that file: atom addon add takes it)"])
    home.mkdir(parents=True, exist_ok=True)
    now = digest(where)
    if linked:
        to = linked_to
    else:
        import shutil
        to = home / now[:12]
        if not to.is_dir() or digest(to) != now:
            new = home / f".{now[:12]}"
            shutil.rmtree(new, ignore_errors=True)
            for f in files(where):
                at = new / f.relative_to(where)
                at.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(f, at)
            if a.of("face"):        # (the lock screen's greeter knows none of Atom's modules: a face finds Atom's parts beside it)
                for d in {(new / t.file.relative_to(a.folder)).parent for t in a.of("face") if t.file}:
                    (d / PARTS).symlink_to(util.HOME / ".config/plasma-rice/qml/AtomLock/parts")
            shutil.rmtree(to, ignore_errors=True)
            new.rename(to)
    _now(home, to)
    note(a.id, version=a.version, hash=now, **{"from": str(came_from) or None}, linked=str(to) if linked else None, at=int(time.time()), held=None)
    return next(x for x in added() if x.id == a.id)


def _now(home, to):
    """The link that says which copy is used."""
    want = Path(to.name) if to.parent == home else to
    at, new = home / "now", home / ".now"
    if at.is_symlink() and at.readlink() == want:
        return
    new.unlink(missing_ok=True)
    new.symlink_to(want)
    os.replace(new, at)


def drop(aid):
    """It's none of yours any more: its entry and its copies go (a linked folder stays as it is)."""
    import shutil
    note(aid)
    shutil.rmtree(HERE / aid, ignore_errors=True)


def tidy():
    """The copies nothing uses any more, of versions before; and the link to the one in use as it should be (a change that was cut
    short leaves another)."""
    import shutil
    known = entries()
    for home in HERE.iterdir() if HERE.is_dir() else ():
        e = known.get(home.name)
        if e is None or not (used := folder(home.name, e)).is_dir():
            continue            # (its entry can't be read, or its copy isn't there: problems() says so)
        _now(home, used)
        for d in home.iterdir():
            if d.is_symlink():
                if d.name != "now":
                    d.unlink()
            elif d != used:
                shutil.rmtree(d, ignore_errors=True)


def changed():
    """The ids of the ones whose files aren't what was agreed to (or aren't there), that nobody knew of."""
    def is_it(aid, e):
        try:
            return digest(folder(aid, e)) != e.get("hash")
        except OSError:
            return True
    return [aid for aid, e in entries().items() if not e.get("linked") and not e.get("held") and is_it(aid, e)]
