"""Everything Atom is made of that somebody could make too: taskbar styles, clock faces, focus rings, materials, widgets, buttons,
panels, what works in the background. Each is a folder with an addon.json (format.py), read here and nowhere else.

    every()                    every add-on there is: Atom's own (they come with this copy), then the ones added (store.py)
    get("tiling")              one of them, by its id
    things("face")             all the clock faces, whoever's add-on they come with
    thing("face", "orbit")     one of them, by its name
    problems()                 what is left out, and why

kinds.py has the kinds of thing, store.py adds and takes away, index.py is what the shell reads, commands.py is `atom addon`.
Whether an add-on is on, and what goes with that (its units, its hooks), is atom/modules.py."""
from ..util import ROOT
from .format import FILE, Addon, Bad, Need, Thing, named, read         # noqa: F401
from .kinds import KINDS, RUNS                                         # noqa: F401

# Where Atom's own are. What isn't in modules/ is part of it: it can't be turned off
OWN = {"modules": False, "qml/AtomBar/styles": True, "qml/AtomLock/faces": True, "qml/Rice/selectors": True, "qml/Atom/materials": True,
       "qml/Atom/panels": True, "qml/Atom/switches": True,
       "plasmoids/com.viviatech.launcher/contents/ui/styles": True, "plasmoids/com.viviatech.desk/contents/ui/widgets": True}
_OWN_KIND = {
    "style": "qml/AtomBar/styles", "face": "qml/AtomLock/faces", "ring": "qml/Rice/selectors",
    "material": "qml/Atom/materials", "panel": "qml/Atom/panels", "switch": "qml/Atom/switches",
    "launcher": "plasmoids/com.viviatech.launcher/contents/ui/styles",
    "widget": "plasmoids/com.viviatech.desk/contents/ui/widgets",
}
_read = {}


def _own(tops=None):
    out, wrong = [], []
    for top in OWN if tops is None else tops:
        always = OWN[top]
        for f in sorted((ROOT / top).glob(f"*/{FILE}")):
            st = f.stat()
            key = (st.st_mtime_ns, st.st_size)
            if _read.get(f, ("",))[0] != key:
                try:
                    _read[f] = (key, read(f.parent, own=True, always=always), None)
                except Bad as e:
                    _read[f] = (key, None, e)
            _, a, bad = _read[f]
            (out.append(a) if a else wrong.append((f.parent, bad)))
    return sorted(out, key=lambda a: (not a.always, not a.core, a.order, a.id)), wrong


def own():
    """Atom's own, in its order."""
    return _own()[0]


def every():
    from . import store
    return own() + store.added()


def get(aid):
    """The add-on called `aid` (- and _ are the same); None: there's none."""
    want = str(aid).replace("_", "-")
    return next((a for a in every() if a.id.replace("_", "-") == want), None)


def find(word):
    """The one a person means: its id, the end of it ("tides" for "marta.tides") or its name. None: there's none, or several."""
    plain = lambda s: str(s).strip().lower().replace("_", "-").replace(" ", "-")
    want, some = plain(word), every()
    for of in (lambda a: a.id, lambda a: a.id.rpartition(".")[2], lambda a: a.name):
        if len(hits := [a for a in some if plain(of(a)) == want]) == 1:
            return hits[0]
    return None


def things(kind):
    """Every thing of a kind that can be used: Atom's own in its order, then by name what the added ones bring."""
    from . import store
    mine = _own(("modules", _OWN_KIND[kind]))[0] if kind in _OWN_KIND else own()
    return [t for a in mine for t in a.of(kind)] + sorted(store.things(kind=kind), key=lambda t: t.name.lower())


def thing(kind, key):
    return next((t for t in things(kind) if t.key == key), None)


def problems():
    """What is left out, as [(what's wrong, what to do)]."""
    from . import store
    return [(f"{d.relative_to(ROOT)}: {w}", f"put {d.name}/{FILE} right") for d, bad in _own()[1] for w in bad.wrong] + store.problems()


def taken(but=""):
    """What an add-on can't call itself and its things, since Atom's or another's are called so: {what: names} (the ids with - for
    _: get() takes either). `but`: its own id."""
    from ..options.format import FORMER
    ids, widgets, qml, units = {"atom", *FORMER}, set(), set(), set()
    for a in every():
        if a.id == but:
            continue
        ids.add(a.id.replace("_", "-"))
        widgets.update(t["widget"] for t in a.of("bar"))
        qml.update(d.name for d in a.extras)
        units.update(u for t in a.of("service") for u in t["units"] + t["starts"])
    folder = lambda d: {x.name for x in (ROOT / d).iterdir()}
    return {"id": ids, "widget": widgets | folder("plasmoids"), "QML module": qml | folder("qml"), "unit": units | folder("systemd")}
