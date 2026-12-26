"""`atom desk`: what stands on the desktop, from a terminal. (What a widget has to set beside its place and size is a setting like any
other: `atom set desk.weather.span week`.)"""
from .. import options, told
from ..options import commands as one
from . import another, change, listed, lists, named, on, split, without

USAGE = "atom desk [add NAME [at SPOT] | remove NAME | move NAME SPOT | size NAME X | clock [FACE] | date [HOW] | backing [HOW] | music [on|off]] [--screen NAME|all]"
BACKING = {"off": "none", "always": "shade"}        # (their words before)


def _there():
    from .. import addons
    return addons.things("widget")


def find(word, some):
    """The one of the ids `some` that `word` means: the id, or the widget's name ("System rings", "rings", "clock 2")."""
    plain = lambda s: str(s).strip().lower().replace(" ", "-").replace("_", "-")
    name = lambda i: named(i).name + (f"-{n}" if (n := split(i)[1]) else "") if named(i) else i
    want = plain(word)
    hits = [i for i in some if plain(i) == want] or [i for i in some if plain(name(i)) == want] or [i for i in some if plain(i).rpartition(".")[2] == want]
    if len(hits) != 1:
        raise options.Wrong(f"there's no widget {word!r}" + (f" here: {', '.join(some)}" if some else " here: there are none"))
    return hits[0]


def _screens(given):
    """The display ids a command is about: the screen you're on, unless --screen says which. None: every one's."""
    return one.screens_asked(given or "focused")


def show(screen):
    ids = _screens(screen)
    s = ids[0] if ids else None
    some, there = on(s), {t.key: t for t in _there()}
    rows = [[w.id, w.thing.name, options.find(f"desk.{w.id}.place").kind.text(w["place"]), f"{w['size']:g}×"] for w in some]
    more = [[k, t.name, t.line] for k, t in there.items() if k not in {split(w.id)[0] for w in some}]
    said = {"screen": s, "widgets": [{"id": w.id, "kind": w.thing.key, "name": w.thing.name, "options": w.options} for w in some],
            "others": [{"id": k, "name": t.name, "line": t.line} for k, t in there.items()]}
    told.answer(said, lambda _: ["On the desktop:"] + (told.table([["  " + r[0], *r[1:]] for r in rows]) or ["  nothing"])
                + (["", "More: atom desk add NAME"] + told.table([["  " + r[0], *r[1:]] for r in more]) if more else []))
    return 0


def _done(failed, said):
    print(said)
    return f"atom: not applied: {', '.join(failed)}" if failed else 0


def add(word, screen, at=""):
    """One more, by itself on a calm spot, or `at` one ("bottom right 48 90")."""
    key, by = find(word, [t.key for t in _there()]), {}
    for s, there in lists(_screens(screen)).items():
        wid = another(key, there)
        by[s] = {"desk.widgets": [*there, wid]} | ({f"desk.{wid}.place": options.named(f"desk.{wid}.place").kind.parse(at)} if at else {})
    name = named(key).name
    return _done(change(by, (f"{name} on the desktop", f"{name} is on the desktop")), " ".join(dict.fromkeys(v["desk.widgets"][-1] for v in by.values())))


def remove(word, screen):
    ids = _screens(screen)
    wid = find(word, listed((ids or [None])[0]))
    name = named(wid).name if named(wid) else wid
    return _done(change(without([wid], ids), (f"{name} off the desktop", f"{name} is off the desktop")), f"{wid} is off")


def put(word, option, text, screen):
    """One of the settings every widget has."""
    ids = _screens(screen)
    wid = find(word, listed((ids or [None])[0]))
    path = f"desk.{wid}.{option}"
    v = None if text.strip().lower() in one.CLEAR else options.named(path).kind.parse(text)
    _, failed = options.change({path: v}, ids)
    return _done(failed, options.find(path).kind.text(options.get(path, (ids or [None])[0])))


def music(args, screen):
    """On every screen, unless one is said: the card where the company is, a line under the others' clocks."""
    ids = one.screens_asked(screen)
    now = lists(ids)
    if not args:
        print("on" if any("music" in v for v in now.values()) else "off")
        return 0
    if args not in (["on"], ["off"]):
        return "atom desk music [on|off]"
    by = {s: {"desk.widgets": v if "music" in v else [*v, "music"]} for s, v in now.items()} if args == ["on"] else without(["music"], ids)
    return _done(change(by, ("music on the desktop", f"music on the desktop: {args[0]}")), args[0])


def main(args, screen=None):
    """`atom desk ARGS`: its exit status, or what to say."""
    verb, rest = (args[0], args[1:]) if args else ("", [])
    try:
        if not verb:
            return show(screen)
        if verb == "add" and rest:
            name, _, at = " ".join(rest).partition(" at ")
            return add(name, screen, at)
        if verb == "remove" and rest:
            return remove(" ".join(rest), screen)
        if verb == "move" and len(rest) > 1:
            return put(rest[0], "place", " ".join(rest[1:]), screen)
        if verb == "size" and len(rest) == 2:
            return put(rest[0], "size", rest[1], screen)
        if verb == "music":
            return music(rest, screen)
        if verb == "backing":
            if rest:
                return one.set_one("desk.clock.back", BACKING.get(rest[0], rest[0]), screen)
            print(one.show_one("desk.clock.back", screen))
            return 0
    except (options.Unknown, options.Wrong) as e:
        return str(e)
    return USAGE
