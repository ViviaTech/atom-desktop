"""Which add-ons are on, and what goes with that: their units, their hooks, their widgets where the desktop finds them.

A module is an add-on (atom/addons, docs/ADDONS.md) that can be on or off. Three tiers of them:
  native    Atom's features: tiling, the battery saver, Game Keeper ... on where this machine has what they need
  optional  what comes with Atom and stands on its own (modules/): the same
  user      the ones somebody added (atom/addons/store.py): on since they said yes to it, and only so
The core never names one that isn't its own: whatever it needs to know of it is in its addon.json.

Each has a mode, a setting like any other: modules.<id>.mode is "auto", "on" or "off"; its options are modules.<id>.config.<option>.
Everywhere here `mod` is an id or the add-on itself."""
import json
import sys
from pathlib import Path

from . import addons, caps, options, told, util
from .addons import store
from .addons.format import Addon
from .options.format import FORMER
from .util import HOME

TIERS = ("native", "optional", "user")
EXTERNAL_TIERS = ("optional", "user")
UNITS = HOME / ".config/systemd/user"
PLASMOIDS = HOME / ".local/share/plasma/plasmoids"
QML = HOME / ".local/lib/qt6/qml"


# ---------------------------------------------------------------- which there are
def discover(tiers=None):
    """The modules of `tiers` (None: all): Atom's features first, each in its own order."""
    want = TIERS if tiers is None else (tiers,) if isinstance(tiers, str) else tuple(tiers)
    return sorted((a for a in addons.every() if not a.always and a.tier in want), key=lambda a: (TIERS.index(a.tier), a.order, a.id))


def get(mod):
    """One of them, by its id (- or _, both do); None: there's none."""
    if isinstance(mod, Addon) or not mod:
        return mod or None
    word = str(mod).strip().lower()
    a = addons.get(FORMER.get(word, word))
    return a if a and not a.always else None


def missing(mod):
    """What this machine doesn't have of what it needs, in words."""
    return [caps.named(n) for n in get(mod).needs if not caps.has(n)]


def detected(mod):
    return not missing(mod)


def has(mod, need):
    """Is one of the things it needs here, by its id?"""
    return any(n.id == need and caps.has(n) for x in get(mod).needs for n in (x if type(x) is tuple else (x,)))


def found_text(mod):
    """What of it is here, for a page."""
    bare = lambda s: (s := s.removeprefix("an ").removeprefix("a "))[:1].upper() + s[1:]
    if lacks := missing(mod):
        return "Needs " + " and ".join(lacks)
    needs = [n for need in get(mod).needs for n in (need if type(need) is tuple else (need,))]
    return " · ".join(bare(caps.named(n)) for n in needs if caps.has(n)) or "Available"


# ---------------------------------------------------------------- on or off
def mode(mod, cfg=None):
    """What was chosen: "auto", "on" or "off"."""
    a = get(mod)
    return options.used(options.of_addon(a)[0], util.settings() if cfg is None else cfg) if a else "auto"


def auto_on(mod):
    """What "auto" comes to: as it says itself, else on where this machine has what it needs. One somebody added: on, since adding
    it was saying yes (what isn't agreed to isn't there at all: store.py)."""
    a = get(mod)
    return a.starts if a.starts is not None else detected(a)


def is_enabled(mod, cfg=None):
    a = get(mod)
    if not a or a.held:
        return False
    chosen = mode(a, cfg)
    return auto_on(a) if chosen == "auto" else chosen == "on"


def in_place(cfg=None):
    """The ones whose widgets, QML and units are linked where the desktop finds them: Atom's, and the added ones that are on."""
    cfg = util.settings() if cfg is None else cfg
    return [a for a in discover() if a.own or is_enabled(a, cfg)]


def links(a):
    """{where the desktop looks: what's there} of all that an add-on has to be linked for (Atom's own widgets aside: install.py)."""
    out = {PLASMOIDS / t["widget"]: d for t in a.of("bar") if (d := t.package) and d.is_relative_to(a.place)}
    out |= {QML / d.name: d for d in a.extras}
    return out | ({UNITS / f.name: f for f in a.unit_files} if a.tier != "native" else {})


def module_config(mod, cfg=None):
    """A module's options as they are, {name: value}."""
    a, cfg = get(mod), util.settings() if cfg is None else cfg
    return {o.path.rpartition(".")[2]: options.used(o, cfg) for o in a.options} if a else {}


def colours():
    """The colours modules bring, {name: "#rrggbb"}, for the palettes (walls.with_meta), whether the module is on or not:
    switching one on needs no new theme run."""
    return {name: c for a in discover() for name, c in a.colours.items()}


def state_list(cfg=None, tiers=None):
    """The modules as they are now, for the pages and `atom modules`: what the index says of each (addons/index.py), whether it's
    on, what's missing of what it needs and its options' values."""
    from .addons import index, store
    cfg = util.settings() if cfg is None else cfg
    return [index.of_addon(a) | {"tier": a.tier, "mode": mode(a, cfg), "on": is_enabled(a, cfg), "auto": auto_on(a), "here": detected(a),
                                 "needs": found_text(a), "missing": missing(a), "held": store.HELD.get(a.held, a.held), "values": module_config(a, cfg), "widget": a.widget,
                                 "options": [index.of_option(o) for o in a.options if not o.hidden]}
            for a in discover(tiers)]


# ---------------------------------------------------------------- its units
def unit_wanted(mod, unit):
    """Is it one that's on with its module, and does this machine have what it needs?"""
    a = get(mod)
    needs = a.units.get(unit)
    own = {n.id: n for need in a.needs for n in (need if type(need) is tuple else (need,))}
    return needs is not None and all(caps.has(own.get(n, n)) for n in needs)


def module_units(cfg=None):
    """The units that belong to the modules that are on, and that this machine has the needs of."""
    cfg = util.settings() if cfg is None else cfg
    return list(dict.fromkeys(u for a in discover() if is_enabled(a, cfg) for u in a.units if unit_wanted(a, u)))


def all_module_units():
    """{unit: the id of the module that has it}."""
    return {u: a.id for a in discover() for u in a.units}


def inactive_units():
    """The units that others start (a timer's service): they aren't kept running."""
    return {u for a in discover() for u, needs in a.units.items() if needs is None}


# ---------------------------------------------------------------- what goes with being on
class Incomplete(Exception):
    """A module's new mode is saved, but part of it didn't follow: `on` (is it on now) and `failed` (in words)."""

    def __init__(self, on, failed):
        super().__init__("; ".join(failed))
        self.on, self.failed = on, failed


def why(res):
    """The line of a failed command's output that says what went wrong (a compiler's first error, else its last word)."""
    lines = [x.strip() for x in f"{res.stderr or ''}\n{res.stdout or ''}".splitlines() if x.strip()]
    return next((x for x in lines if "error" in x.lower()), lines[-1] if lines else f"exit status {res.returncode}")[:200]


def hook(mod, name, *args, timeout=20):
    """Runs a module's hook. (Its result, what it said as JSON or None); (None, None) when it has none of that name."""
    a = get(mod)
    if not a.setup or name not in a.hooks:
        return None, None
    cmd = (*((sys.executable,) if a.setup.suffix == ".py" else ()), str(a.setup), name, *args)
    if a.setup.is_file():
        r = util.run(*cmd, quiet=True, timeout=timeout)
    else:
        import subprocess
        r = subprocess.CompletedProcess(cmd, 127, "", f"{a.setup} is missing")
    try:
        return r, json.loads(r.stdout) if r.returncode == 0 and (r.stdout or "").strip() else None
    except ValueError:
        return r, None


def somebodys(at):
    """Is there something at `at` that Atom didn't put there (a file, a link to elsewhere)?"""
    if not at.is_symlink():
        return at.exists()
    return at.exists() and not any(d in at.readlink().parents for d in (util.ROOT, HOME / ".config/plasma-rice", store.HERE.parent))


def _link(a, links_):
    """Makes the links `a` needs that aren't there: what's in their place is said, or, when it was Atom's (another version's, a
    folder from before), replaced. Returns what didn't work."""
    reload, failed = False, []
    for at, to in links_.items():
        if at.exists() and (a.own or at.is_symlink() and at.readlink() == to):
            continue
        if somebodys(at):
            failed.append(f"{at.name} isn't used: there's another in {at.parent} that isn't Atom's")
            continue
        try:
            at.parent.mkdir(parents=True, exist_ok=True)
            at.unlink(missing_ok=True)
            at.symlink_to(to)
            reload = reload or at.parent == UNITS
        except OSError as e:
            failed.append(f"{at.name} isn't linked: {e}")
    if reload:
        util.run("systemctl", "--user", "daemon-reload", quiet=True, timeout=15)
    return failed


def put_away(aid, keep=()):
    """Nothing of the added add-on `aid` is left where systemd and the desktop find it (but the links in `keep`): its units stop, its
    links go. It needn't be one that can be read. (What was linked, what didn't work.)"""
    mine = [f for d in (UNITS, *UNITS.glob("*.wants"), PLASMOIDS, QML) for f in (list(d.iterdir()) if d.is_dir() else ())
            if f.is_symlink() and f not in keep and store.HERE / aid in f.readlink().parents]
    units, failed = [f.name for f in mine if f.parent == UNITS and "@." not in f.name], []
    for u in units:                 # (`disable` takes the link of a linked unit away itself)
        r = util.run("systemctl", "--user", "disable", "--now", u, quiet=True, timeout=30)
        if r.returncode:
            failed.append(f"{u} didn't stop: {why(r)}")
    for f in mine:
        f.unlink(missing_ok=True)
    if units:
        util.run("systemctl", "--user", "daemon-reload", quiet=True, timeout=15)
    return sorted({f.name for f in mine}), failed


def _sync_units(a, on):
    """Starts or stops a module's units. Returns what didn't work, in words (one this machine lacks the needs of isn't wanted, so
    it's no failure)."""
    failed = _link(a, {UNITS / f.name: f for f in a.unit_files}) if on else []
    for u, needs in a.units.items():
        want = on and unit_wanted(a, u)
        if needs is None or not want and not (UNITS / u).exists():
            continue
        r = util.run("systemctl", "--user", "enable" if want else "disable", "--now", u, quiet=True, timeout=15)
        if r.returncode:
            failed.append(f"{u} didn't {'start' if want else 'stop'}: {why(r)}")
    return failed


def _sync_hooks(a, on):
    r, _ = hook(a, name := "enable" if on else "disable")
    return [f"its {name} hook failed: {why(r)}"] if r and r.returncode else []


def _sync_widget(a, cfg):
    """A module's QML and widget where the desktop finds them and, for a meter, on every bar. Returns what didn't work."""
    failed = _link(a, {at: to for at, to in links(a).items() if at.parent != UNITS})
    if a.slot == "meters":
        try:
            from . import panel
            if a.widget in panel.sync_meter_modules(cfg):
                failed.append("its widget isn't on every bar")
        except Exception as e:
            failed.append(f"its widget isn't on the bar: {e}")
    return failed


def follow(mod):
    """What a module brings starts or stops, as the settings have it now: its units, its hooks, its widgets, and with an added one
    whatever wears a thing of it. Incomplete when a part of it didn't."""
    a, cfg = get(mod), util.settings()
    on = is_enabled(a, cfg)
    if on or a.own:
        failed = _sync_units(a, on) + _sync_hooks(a, on) + (_sync_widget(a, cfg) if on else [])
    else:           # (nothing of it is there for the desktop's next start; files nobody agreed to don't run once more)
        failed = (_sync_hooks(a, on) if a.held != "changed" else []) + put_away(a.id)[1]
    if a.desk:
        from . import screens
        try:
            screens.refresh(cfg)
        except Exception as e:      # (no session: they're right the next time anything changes)
            util.warn("modules: the desktop isn't drawn again: %s: %s", type(e).__name__, e)
    if not a.own:
        from .addons import index
        index.write()           # (what an added one brings is offered while it's on)
    from .addons import wear
    failed += wear.again(a, cfg)
    if failed:
        raise Incomplete(on, failed)


def run_install_hooks(plan, cfg=None):
    """The `install` hooks of the modules that are on; one that fails is a failed step of `plan`. Returns (notes, the files they
    wrote)."""
    cfg = util.settings() if cfg is None else cfg
    notes, rewritten = [], set()
    for a in discover():
        r, said = hook(a, "install", *["--dry"] * bool(plan.dry)) if is_enabled(a, cfg) else (None, None)
        if not r:
            continue
        if not isinstance(said, dict):
            plan.fail(f"the install hook of {a.id}", why(r) if r.returncode else "it doesn't answer with a JSON object", ours=a.own)
            continue
        plan.done += [str(x) for x in said.get("done") or []]
        plan.blocked += [str(x) for x in said.get("blocked") or []]
        notes += [str(x) for x in said.get("notes") or []]
        rewritten |= {Path(p) for p in said.get("rewritten") or [] if isinstance(p, str) and p}
    return notes, rewritten


def doctor_checks(cfg=None):
    """What of the add-ons can't be used, then the `doctor` hooks of the modules that are on: [(is it all right, what, the fix)]."""
    cfg = util.settings() if cfg is None else cfg
    out = [(False, what, fix) for what, fix in addons.problems()] or [(True, "every add-on can be read", "")]
    for a in discover():
        r, said = hook(a, "doctor") if is_enabled(a, cfg) else (None, None)
        if r and not isinstance(said, list):
            out.append((False, f"{a.name} can't check itself: " + (why(r) if r.returncode else "its doctor hook doesn't answer with a JSON list"), f"look at {a.setup}"))
        out += [(bool(x["ok"]), str(x["what"]), str(x.get("fix") or "")) for x in said or [] if isinstance(x, dict) and "ok" in x and "what" in x]
    return out


# ---------------------------------------------------------------- changing it
def _there(mod):
    if not (a := get(mod)):
        raise SystemExit(f"there's no module {mod!r}: atom modules list")
    return a


def set_mode(mod, raw, apply_live=True):
    """`mod` on "auto", "on" or "off" from now on, and what it brings with it. Returns whether it's on; Incomplete when a part of it
    didn't follow (the setting stays as asked)."""
    a = _there(mod)
    path = f"modules.{a.id}.mode"
    try:
        want = {path: options.named(path).kind.parse(raw)}
    except options.Wrong as e:
        raise SystemExit(f"mode is {e} (got {raw!r})") from None
    failed = []
    if apply_live:
        changed, failed = options.change(want)
        failed = [f.removeprefix(f"{a.name}: ") for f in failed]
        if not changed:         # (it was already: what isn't there of it, now)
            follow(a)
    else:
        options.put(want)
    on = is_enabled(a)
    if failed:
        raise Incomplete(on, failed)
    return on


def set_options(mod, raw, apply_live=True):
    """Options of a module from what a person typed, {name: value} (one that isn't right: none is set). Returns them as saved."""
    a, vals = _there(mod), {}
    for k, v in raw.items():
        if not (o := a.option(k)):
            raise SystemExit(f"{a.name} has no option {k!r}")
        try:
            vals[k] = o.kind.parse(v)
        except options.Wrong as e:
            raise SystemExit(f"{k} is {e}") from None
    (options.change if apply_live else options.put)({a.option(k).path: v for k, v in vals.items()})
    return vals


def switch(mod, raw):
    """`atom modules enable|disable|mode`: what it came to (told.py). A part that didn't follow is named there, on stderr (the
    Customize page shows its last line) and by the exit status."""
    a, failed = _there(mod), []
    try:
        on = set_mode(a, raw)
    except Incomplete as e:
        on, failed = e.on, e.failed
    if on:
        try:
            from . import keys
            keys.wake()             # (a key it brought works at once, not from the next login)
        except Exception as e:
            util.warn("modules, %s's key: %s: %s", a.id, type(e).__name__, e)
    if not (failed and told.in_words()):        # (in words the line below says both)
        told.answer({"id": a.id, "on": on, "mode": mode(a)} | ({"failed": failed} if failed else {}), told.module(a.name))
    if failed:
        raise SystemExit(f"{a.name} is {'on' if on else 'off'}, but " + "; ".join(failed))


def main(args):
    sub = args[0] if args else "list"
    if sub == "list":
        tiers = args[2].strip().lower() if len(args) > 2 and args[1] == "--tier" else "all"
        told.answer({"modules": state_list(tiers=None if tiers == "all" else [t.strip() for t in tiers.split(",")])}, told.modules)
    elif sub in ("enable", "disable", "toggle") and len(args) > 1:
        switch(args[1], "on" if sub == "enable" or sub == "toggle" and not is_enabled(args[1]) else "off")
    elif sub == "mode" and len(args) > 2:
        switch(args[1], args[2])
    elif sub == "set" and len(args) > 3 and not len(args) % 2:
        vals = set_options(args[1], dict(zip(args[2::2], args[3::2])))
        told.answer({"id": args[1], "values": vals}, told.options(_there(args[1]).name))
    else:
        raise SystemExit("atom modules [list [--tier native|optional|user|all]] | enable|disable|toggle ID | mode ID auto|on|off | set ID OPTION VALUE ...")
