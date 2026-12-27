"""`atom desk`: what stands on the desktop, from a terminal. (What a widget has to set beside its place and size is a setting like any
other: `atom set desk.weather.span week`.)"""
from .. import options, told, util
from ..options import commands as one
from . import another, change, kde, listed, lists, named, on, split, without

USAGE = "atom desk [add NAME [at SPOT] | remove NAME | move NAME SPOT | catalog | size NAME X | clock [FACE] | date [HOW] | backing [HOW] | music [on|off]] [--screen NAME|all]"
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
    called, theirs = _theirs(ids)
    rows += [[str(w["id"]), called.get(w["plugin"], {}).get("name", w["plugin"]), "{x}, {y}".format(**w["box"]), "KDE's"] for w in theirs]
    said = {"screen": s, "widgets": [{"id": w.id, "kind": w.thing.key, "name": w.thing.name, "options": w.options} for w in some],
            "kde": [{"id": w["id"], "plugin": w["plugin"], "name": called.get(w["plugin"], {}).get("name", w["plugin"]), "box": w["box"]} for w in theirs],
            "others": [{"id": k, "name": t.name, "line": t.line} for k, t in there.items()]}
    told.answer(said, lambda _: ["On the desktop:"] + (told.table([["  " + r[0], *r[1:]] for r in rows]) or ["  nothing"])
                + (["", "More: atom desk add NAME"] + told.table([["  " + r[0], *r[1:]] for r in more]) if more else []) + (["", "KDE's widgets too: atom desk catalog"]))
    return 0


def _ss(ids):
    """The screens with the display ids `ids` (None: all of them)."""
    from .. import screens
    return [s for s in screens.screens() if not ids or s["id"] in ids]


def _theirs(ids):
    """(what KDE's widgets are called, those on the screens `ids`): nothing when there's no Plasma to ask."""
    try:
        return kde.names(), kde.there(_ss(ids))
    except Exception as e:
        util.log("desk: KDE's widgets: %s: %s", type(e).__name__, e)
        return {}, []


def _one_of_theirs(word, ids):
    called, theirs = _theirs(ids)
    return kde.find(word, theirs, called)


def _px(text):
    """"300 200" or "300 200 400 300" (px from the screen's top left corner): KDE's widgets stand anywhere."""
    try:
        n = [int(float(x)) for x in text.replace(",", " ").split()]
    except ValueError:
        n = []
    if len(n) not in (2, 4):
        raise options.Wrong("a place for one of KDE's: X Y, or X Y WIDTH HEIGHT, in px from the top left corner")
    return dict(zip("xywh", n))


def catalog():
    """What can stand on a desktop: Atom's and add-ons' widgets, then KDE's."""
    some = [{"id": t.key, "name": t.name, "line": t.line, "kde": False} for t in _there()]
    some += [{"id": w["id"], "name": w["name"], "line": w["description"], "icon": w["icon"], "kde": True} for w in kde.names().values()]
    told.answer({"widgets": some}, lambda _: told.table([[w["id"], w["name"], w["line"]] for w in some]))
    return 0


def _done(failed, said):
    print(said)
    return f"atom: not applied: {', '.join(failed)}" if failed else 0


def add(word, screen, at=""):
    """One more, by itself on a calm spot, or `at` one ("bottom right 48 90")."""
    try:
        key, by = find(word, [t.key for t in _there()]), {}
    except options.Wrong:
        if not (p := kde.plugin(word, kde.names())):
            raise
        print(" ".join(map(str, kde.add(p, _ss(_screens(screen)), _px(at) if at else None))))
        return 0
    for s, there in lists(_screens(screen)).items():
        wid = another(key, there)
        by[s] = {"desk.widgets": [*there, wid]} | ({f"desk.{wid}.place": options.named(f"desk.{wid}.place").kind.parse(at)} if at else {})
    name = named(key).name
    return _done(change(by, (f"{name} on the desktop", f"{name} is on the desktop")), " ".join(dict.fromkeys(v["desk.widgets"][-1] for v in by.values())))


def remove(word, screen):
    ids = _screens(screen)
    if w := _one_of_theirs(word, ids):
        kde.remove(w)
        print(f"{word} is off")
        return 0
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
            if w := _one_of_theirs(rest[0], _screens(screen)):
                kde.place(w, _ss(None), _px(" ".join(rest[1:])))
                return 0
            return put(rest[0], "place", " ".join(rest[1:]), screen)
        if verb == "catalog":
            return catalog()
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
