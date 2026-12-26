"""Atom's settings: one declaration each (table.py), one way to read and change them.

    get("strip.look")                        as it's used: checked, the default where nothing (or nonsense) is written
    get("taskbar.material", "AUS-27fa")      on that screen: its own, else everybody's, else the default
    change({"strip.look": "line"})           on every screen: kept, undoable, and what it takes to show it is done
    change({"taskbar.tint": "primary"}, ["AUS-27fa"])     on that one alone; None: nothing of its own any more
    Draft                                    several of those in one go

table.py says what there is, kinds.py what a value can be, stores.py where it's kept, effects.py what a change runs, and
format.py brings files of before to today's names. `atom set` and `atom get` are commands.py; the shell reads options.js,
which write_js() makes."""
import copy
import difflib
import json
from typing import NamedTuple

from .. import util
from . import kdekeys                                                       # noqa: F401  (its stores)
from .kinds import Choice, Wrong                                            # noqa: F401
from .stores import STORES                                                 # noqa: F401
from .table import ALL, DESK, EACH, LOOK, OWN, TABLE, Option, every, find, of_addon    # noqa: F401


class Unknown(ValueError):
    """There's no setting of that name; the message has the nearest one."""


class Change(NamedTuple):
    option: Option
    screen: str | None      # a display id; None: every screen's
    before: object          # what was written (None: nothing)
    after: object


def named(path):
    """The setting called `path`; Unknown when there's none."""
    opt = find(path)
    if not opt:
        raise Unknown(f"there's no setting {path!r}" + (f": did you mean {near}?" if (near := nearest(path)) else ""))
    return opt


def nearest(path):
    return next(iter(difflib.get_close_matches(path, [o.path for o in every()], 1, 0.6)), "")


# ---------------------------------------------------------------- reading
def used(opt, data, screen=None):
    """What `opt` comes to on `screen` (None: what holds for every screen), in its store's `data`."""
    where = ([screen] if screen and opt.whose != ALL else []) + ([None] if opt.whose != OWN else [])
    for s in where:
        v = STORES[opt.store].get(data, opt, s)
        if v is not None and (v := opt.kind.near(v)) is not None:
            return v
    return copy.copy(opt.default)


def get(path, screen=None, cfg=None):
    """The setting `path` as it's used on `screen` (a display id). `cfg`: settings read before (util.settings())."""
    opt = named(path)
    return used(opt, cfg if cfg is not None and opt.store == "settings" else STORES[opt.store].load(), screen)


def own(path, screen, cfg=None):
    """What `screen` has of its own for the setting `path`, as it's written; None: nothing, it's as everybody's."""
    opt = named(path)
    store = STORES[opt.store]
    return store.get(cfg if cfg is not None and opt.store == "settings" else store.load(), opt, screen)


def of_thing(t, cfg=None):
    """{name: value} of what a thing an add-on brings has to set (atom/addons)."""
    cfg = util.settings() if cfg is None else cfg
    return {o.path.rpartition(".")[2]: used(o, cfg) for o in t.options}


def section(prefix, screen=None, cfg=None):
    """{key: value} of the settings right under `prefix`: section("pad")["speed"]."""
    cfg = util.settings() if cfg is None else cfg
    n = len(prefix) + 1
    return {o.path[n:]: used(o, cfg, screen) for o in TABLE if o.path.startswith(prefix + ".") and "." not in o.path[n:] and o.store == "settings"}


# ---------------------------------------------------------------- changing
def _same(a, b):
    return a == b and isinstance(a, bool) == isinstance(b, bool)


class Draft:
    """The settings as they would be: want() says what should hold, `changes` is what that comes to, write() makes it so."""

    def __init__(self):
        self._data, self._was = {}, {}

    def data(self, opt):
        """All of the file `opt` is in, as it would be."""
        if opt.store not in self._data:
            self._data[opt.store] = copy.deepcopy(STORES[opt.store].load())
        return self._data[opt.store]

    def set(self, opt, screen, v):
        """Exactly `v` there (None: nothing)."""
        data = self.data(opt)
        self._was.setdefault((opt.path, screen), (opt, copy.deepcopy(STORES[opt.store].get(data, opt, screen))))
        STORES[opt.store].set(data, opt, screen, v)

    def want(self, values, screens=None, strict=True, keep=False):
        """`values` ({path: value, None: as if never chosen}) hold on `screens` (display ids; None: on every one). `keep`: what a
        screen has of its own stays its own: everybody's doesn't take its place, and being the same as everybody's doesn't end it.
        `strict`: one that can't be is Unknown or Wrong; else it stays as it is."""
        for path, v in values.items():
            opt = named(path) if strict else find(path)
            given = v
            if opt and v is not None:
                v = opt.kind.near(v)
            if not opt or v is None and given is not None:
                if strict:
                    raise Wrong(f"{path} is {opt.kind.takes()}, not {given!r}")
                continue
            if opt.whose == ALL:
                if screens and strict:
                    raise Wrong(f"{path} is the same on every screen")
                self.set(opt, None, v)
            elif opt.whose == OWN:
                for s in _here() if screens is None else screens:
                    self.set(opt, s, None if v is None or _same(v, opt.default) else v)
            elif screens is None:
                self.set(opt, None, v)
                store, data = STORES[opt.store], self.data(opt)
                if own := [] if keep else [s for s in store.screens(data) if store.get(data, opt, s) is not None]:
                    here = _here()              # (none of these has another any more; one that isn't plugged in keeps its own)
                    for s in own:
                        if s in here or not here:
                            self.set(opt, s, None)
            else:
                shared = used(opt, self.data(opt))
                for s in screens:
                    self.set(opt, s, None if v is None or not keep and _same(v, shared) else v)

    @property
    def changes(self):
        now = lambda opt, s: STORES[opt.store].get(self._data[opt.store], opt, s)
        return [Change(opt, s, was, now(opt, s)) for (_, s), (opt, was) in self._was.items() if not _same(was, now(opt, s))]

    def write(self):
        """Into the files; nothing else happens. Returns the Changes."""
        by = {}
        for c in (changes := self.changes):
            by.setdefault(c.option.store, []).append(c)
        for name, some in by.items():
            STORES[name].put(some)
        return changes


def _here():
    from .. import screens
    return [s["id"] for s in screens.screens()]


def put(values, screens=None):
    """`values` ({path: value}) from now on, on `screens` (display ids; None: every one). Returns the Changes; nothing is
    applied and there's no way back (change() does both)."""
    with util.locked():
        d = Draft()
        d.want(values, screens)
        return d.write()


def change(values, screens=None, words=None, keep=False):
    """put(), with a step to come back to (atom/undo.py) and what it takes to show it (effects.py). `words`: (what it's a change
    of, what it did), where a setting's own don't say it. `keep`: want()'s. Returns (the Changes, what couldn't be applied)."""
    return change_all([(values, screens)], words, keep)


def patch(obj):
    """change() from a JSON object like settings.json, with only what changes in it (null: as if never chosen)."""
    if wrong := problems(obj):
        raise Wrong(wrong[0][0])
    own = obj.get("screens") or {}
    leaves = lambda e: {path: v for path, v, _ in _leaves(e)}
    return change_all([(leaves({k: v for k, v in obj.items() if k not in ("version", "screens")}), None)]
                   + [(leaves(e), [s]) for s, e in own.items()])


def change_all(wants, words=None, keep=False):
    """change() of several at once: `wants` is [(values, screens)]."""
    from .. import undo
    from . import effects
    with util.locked():
        d = Draft()
        for values, screens in wants:
            d.want(values, screens, keep=keep)
        if not d.changes:
            return [], []
        if any(c.option.part for c in d.changes):
            undo.before_change(d, words)
        changes = d.write()
    return changes, effects.run(changes)


def like(model, others):
    """The screens `others`, new ones, start with what `model` has of its own (but its size: that fits a monitor)."""
    d = Draft()
    for o in every():
        if o.whose == EACH and o.part == LOOK and o.path != "ui.size":
            store, data = STORES[o.store], d.data(o)
            if (v := store.get(data, o, model)) is not None:
                for s in others:
                    if store.get(data, o, s) is None:
                        d.set(o, s, v)
    with util.locked():
        return d.write()


# ---------------------------------------------------------------- as a whole: the steps back, the saved looks
def snapshot(parts=(LOOK, DESK)):
    """All that's written of the settings that are part of `parts`: [[path, screen, value]]."""
    out, data = [], {}
    for o in every():
        if o.part not in parts:
            continue
        store = STORES[o.store]
        if o.store not in data:
            data[o.store] = store.load()
        for s in ([None] if o.whose != OWN else []) + (store.screens(data[o.store]) if o.whose != ALL else []):
            if (v := store.get(data[o.store], o, s)) is not None:
                out.append([o.path, s, copy.deepcopy(v)])
    return out


def back_to(saved):
    """A Draft with everything as in `saved` (snapshot()), and nothing else. What's no setting any more is left out."""
    d, then = Draft(), {(p, s): v for p, s, v in saved}
    for p, s, _ in snapshot():
        if (p, s) not in then and not STORES[find(p).store].whole:
            d.set(find(p), s, None)
    for (p, s), v in then.items():
        if opt := find(p):
            d.set(opt, s, v)
    return d


def worn(screens=(), parts=(LOOK,)):
    """({path: value} of what is the same on every screen or holds where a screen has none of its own, {screen: {path: value}}
    of what each of `screens` can have of its own), as it's used, of the settings that are part of `parts`."""
    data, shared, own = {}, {}, {s: {} for s in screens}
    for o in every():
        if o.part not in parts:
            continue
        if o.store not in data:
            data[o.store] = STORES[o.store].load()
        if o.whose != OWN:
            shared[o.path] = used(o, data[o.store])
        if o.whose != ALL:
            for s in screens:
                own[s][o.path] = used(o, data[o.store], s)
    return shared, own


# ---------------------------------------------------------------- what's wrong in the file
def _leaves(data, at=""):
    for k, v in data.items():
        path = f"{at}.{k}" if at else str(k)
        if (opt := find(path)) or not isinstance(v, dict):
            yield path, v, opt
        else:
            yield from _leaves(v, path)


def problems(cfg=None):
    """What settings.json says that Atom can't use: [(what's wrong, what to do)]."""
    cfg = util.settings() if cfg is None else cfg
    out = []
    of = cfg.get("screens")
    here = [(None, {k: v for k, v in cfg.items() if k not in ("version", "screens")})]
    for screen, data in here + [(i, e) for i, e in (of.items() if isinstance(of, dict) else ()) if isinstance(e, dict)]:
        on = f" on {screen}" if screen else ""
        for path, v, opt in _leaves(data):
            fix = f"take it out of {util.SETTINGS}"
            if not opt:
                near = nearest(path)
                out.append((f"the settings have {path!r}{on}, which is none" + (f" (did you mean {near}?)" if near else ""), fix))
            elif v is not None and opt.kind.near(v) is None:
                out.append((f"{path}{on} is {opt.kind.takes()}, not {v!r}: {opt.kind.say(opt.default)} is used", f"atom set {path} VALUE, or {fix}"))
            elif screen and opt.whose == ALL:
                out.append((f"{path} is the same on every screen: what {screen} has of its own does nothing", fix))
    return out


# ---------------------------------------------------------------- for the shell and the pages
def values(cfg=None):
    """{setting: its value for every screen} of all that settings.json has, the installed things' included (Atom Settings)."""
    cfg = util.settings() if cfg is None else cfg
    return {o.path: used(o, cfg) for o in every() if o.store == "settings"}


JS = util.ROOT / "qml/Atom/options.js"


def js():
    """qml/Atom/options.js: what the shell needs to read settings.json as atom/options does."""
    rows = [json.dumps(o.path) + ": " + json.dumps(o.kind.js() | {"default": o.default} | ({"each": True} if o.whose == EACH else {}))
            for o in TABLE if o.store == "settings"]
    return ("// Made by atom/options from atom/options/table.py (write_js(), at every change of the look): a change here is lost.\n.pragma library\n"
            "var OPTIONS = {\n    " + ",\n    ".join(rows) + "\n}\n")


WORDS = util.ROOT / "qml/Atom/customize/words.js"


def words_js():
    """qml/Atom/customize/words.js: every setting as the Customize page shows it, with what it's called and where it's kept."""
    rows = []
    for o in TABLE:
        if o.hidden:
            continue
        e = {"path": o.path, "name": o.name, "line": o.line} | {k: v for k, v in (("words", o.words), ("group", o.group), ("hint", o.hint)) if v}
        e |= o.kind.js() | {"default": o.default}
        if isinstance(o.kind, Choice):
            e |= {"names": o.kind.of} if o.kind.fixed else {}
            e |= {k: v for k, v in (("dots", o.kind.dots), ("thing", o.kind.things)) if v}
        if unit := getattr(o.kind, "unit", ""):
            e["unit"] = unit
        if o.shown:
            e["shown"] = list(o.shown)
        if o.whose != ALL:
            e[o.whose] = True
        if o.store != "settings":
            e |= {"store": o.store, "key": o.key or o.path} | ({"says": says} if (says := STORES[o.store].SAYS.get(o.path)) else {})
        rows.append(json.dumps(o.path) + ": " + json.dumps(e, ensure_ascii=False))
    return ("// Made by atom/options from atom/options/table.py (write_js()): a change here is lost.\n.pragma library\n"
            "var SETTINGS = {\n    " + ",\n    ".join(rows) + "\n}\n")


def write_js():
    return [util.write_if_changed(JS, js()), util.write_if_changed(WORDS, words_js())]
