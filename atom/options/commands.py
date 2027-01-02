"""`atom set` and `atom get`, for every setting there is, and the commands that are one setting under a shorter name (SHORT)."""
from .. import told, util
from . import Unknown, Wrong, change, every, get, named, nearest
from .kinds import Choice, Missing
from .table import ALL, BY_PATH

SHORT = {
    ("selector",): "motion.ring", ("icons",): "icons.set", ("lockscreen",): "lock.face", ("lockscreen", "depth"): "lock.depth",
    ("launcher", "style"): "launcher.style", ("launcher", "size"): "launcher.size", ("drawer", "size"): "strip.size", ("top", "size"): "strip.size",
    ("desk", "clock"): "desk.clock.face", ("desk", "date"): "desk.clock.date",
    ("bar", "gpus"): "taskbar.gpus", ("bar", "follow"): "taskbar.follow", ("bar", "new-screens"): "displays.new",
}
CLEAR = ("default", "reset")


def short(args):
    """(the setting `args` is the short name of, what's left of `args`), or None."""
    for n in (2, 1):
        if path := SHORT.get(tuple(args[:n])):
            return path, args[n:]
    return None


def screens_asked(given, ss=None):
    """The display ids `--screen given` means; None: every screen."""
    if given in (None, "all"):
        return None
    from .. import screens, theme
    where = theme.focused_output() if given == "focused" else given
    ss = screens.screens() if ss is None else ss
    ids = [s["id"] for s in ss if where in (s["name"], s["id"])]
    if not ids:
        raise Wrong(f"no screen {where!r}: " + ", ".join(f"{s['name']} ({s['label']})" for s in ss))
    return ids


def set_one(path, text, screen=None):
    """The setting `path` from what a person typed. Returns what it says."""
    opt = named(path)
    try:
        v = None if text.strip().lower() in CLEAR else opt.kind.parse(text)
    except Missing:
        raise
    except Wrong as e:
        raise Wrong(f"{path} is {e}, not {text!r}") from None
    ids = screens_asked(screen) if opt.whose != ALL or screen not in (None, "all", "focused") else None
    _, failed = change({path: v}, ids)
    print(opt.kind.text(get(path, ids[0] if ids else None)))
    return f"atom: not applied: {', '.join(failed)} (see {util.LOG_FILE})" if failed else 0


def _show(opt, now):
    if not isinstance(opt.kind, Choice):
        return opt.kind.text(now)
    of = opt.kind.of
    wide = max(len(v) for v in of) + 2
    return "\n".join(("* " if v == now else "  ") + (v.ljust(wide) + name).rstrip() for v, name in of.items())


def show_one(path, screen=None):
    """What `path` is; where it's one of some, all of them."""
    opt = named(path)
    return _show(opt, get(path, (screens_asked(screen) or [None])[0]))


def listed(prefix="", screen=None):
    """[(path, its value, what it does)] of the settings whose names start with `prefix`."""
    ids = screens_asked(screen) or [None]
    if prefix and (opt := BY_PATH.get(prefix)):
        return [(opt, get(opt.path, ids[0]))]
    return [(o, get(o.path, ids[0])) for o in every() if not prefix or o.path == prefix or o.path.startswith(prefix.rstrip(".") + ".")]


def main(args, screen=None):
    """`atom set PATH VALUE|default`, `atom get [PATH] [--json]`"""
    verb, rest = args[0], args[1:]
    if verb == "set" and len(rest) >= 2:
        return set_one(rest[0], " ".join(rest[1:]), screen)
    if verb == "get":
        as_json, rest = "--json" in rest, [a for a in rest if a != "--json"]
        if len(rest) > 1:
            return "atom get [PATH] [--json]"
        found = listed(rest[0] if rest else "", screen)
        if not found:
            near = nearest(rest[0])
            raise Unknown(f"there's no setting {rest[0]!r}" + (f": did you mean {near}?" if near else ""))
        if as_json:
            import json
            print(json.dumps({o.path: v for o, v in found}, indent=2, ensure_ascii=False))
        elif rest and found[0][0].path == rest[0]:
            print(_show(found[0][0], found[0][1]))
        else:
            print("\n".join(told.table([[o.path, o.kind.text(v), o.name] for o, v in found])))
        return 0
    return "atom set PATH VALUE|default [--screen X]\natom get [PATH] [--screen X] [--json]"


def run(args, screen=None):
    """main(), or a command of SHORT: its exit status, or what to say."""
    try:
        if found := short(args):
            path, rest = found
            if not rest:
                print(show_one(path, screen))
                return 0
            return set_one(path, " ".join(rest), screen)
        return main(args, screen)
    except (Unknown, Wrong) as e:
        return str(e)


