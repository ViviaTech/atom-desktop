"""The kinds of thing an add-on can bring. A new one = an entry in KINDS and what shows it; everything else (the check, the
options, the index the shell reads, adding and removing) goes by this table.

`reads(r)`: what a thing of this kind says beyond what they all do (format.py: id, name, line, icon, words, options, file),
asked for on its Reader `r`; what it gives back is the thing's `more`."""
import re
from dataclasses import dataclass
from typing import Callable

from ..options.kinds import Choice, Number, Spot
from ..options.table import ALL, EACH, Option

CODE, SHADER, DATA = "code", "shader", "data"
RUNS = {        # what having one means, as `atom addon` and the page say it before one is added
    CODE: ("Runs code", "It can do anything your own programs can. Add it only if you trust who made it."),
    SHADER: ("Only a shader", "It can't reach your files or the network. A bad one can slow the screen down."),
    DATA: ("Only data", "Shapes, pictures, words and numbers: nothing in it runs."),
}


@dataclass(frozen=True)
class Kind:
    name: str
    icon: str
    runs: str
    reads: Callable = lambda r: {}
    file: str = ""              # the file it's made of, where it doesn't say another ("": it needs none)
    keeps: str = ""             # where settings.json has its options: <keeps>.<its name>.<option> ("": it has none, or keeps them itself)
    part: str = ""              # what they're part of (options/table.py)
    applies: str = ""           # what a change of one runs (options/effects.py)
    whose: str = ALL            # can a screen have its own of them (options/table.py)?
    gives: Callable = lambda t: ()          # the options every one of these has, beside its own (Options, by their short names)
    after: Callable = lambda r, t: None     # a last look at the whole of it, its options too
    made: Callable = lambda t: {}           # what Atom made of it that the shell needs too; None: that isn't there, and nothing can wear it
    stays: Callable = lambda t: False       # is it there while its add-on is off, to switch that on?
    own: bool = False           # only Atom's, for now: what it's handed isn't settled
    with_file: str = ""         # what one can do that has a file, where the kind needs none ("": as much)


# ---------------------------------------------------------------- on the taskbar
HONOURS = ("position", "alignment", "length", "size", "visibility", "opacity", "floating")
WINDOW = {"location": ("top", "bottom", "left", "right"), "alignment": ("left", "center", "right"), "lengthMode": ("fill", "fit", "custom"),
          "hiding": ("none", "autohide", "dodgewindows", "windowsgobelow"), "opacity": ("adaptive", "opaque", "translucent")}


def _style(r):
    out = {"honours": r.some_of("honours", HONOURS), "layout": r.text("layout"), "window": {}, "preview": {}, "layouts": []}
    if w := r.obj("window"):
        out["window"] = {k: v for k, of in WINDOW.items() if (v := w.one_of(k, of)) is not None} | {k: w.flag(k) for k in ("floating", "floatingApplets") if w.has(k)}
        w.done()
    if p := r.obj("preview"):
        out["preview"] = {k: p.number(k, 0, 0, 99) for k in ("island", "lift", "corner") if p.has(k)} | {k: p.flag(k) for k in ("plate", "packed") if p.has(k)}
        p.done()
    for one in r.each("layouts"):
        from ..bar import check_template
        lid, zones = one.text("id", like=r"[a-z0-9][a-z0-9-]*", takes="a word of small letters", need=True), one.any("zones", {})
        for wrong in check_template({"zones": zones}):
            one.bad("zones", wrong)
        out["layouts"].append({"id": lid, "name": one.words("name", lid), "line": one.words("line"), "zones": zones})
        one.done()
    from .format import options
    out["each"] = options(r, "each", part="", said="")      # (what one island of it can be set to)
    return out


def _bar(r):
    """A widget of the taskbar: a Plasma widget (`widget`: its id; its folder is plasmoid/ in the add-on's)."""
    return {"widget": r.text("widget", like=r"\w[\w.-]*", takes="a widget's id: com.you.thing", need=True),
            "slot": r.one_of("slot", ("meters", "status"), "")}


def _button(r):
    """One press: `panel` opens a panel, `run` starts a program, `toggle` turns the add-on on and off. `file`: what it shows
    live (qml/Atom/BarButton.qml)."""
    out = {"panel": r.text("panel"), "run": list(r.texts("run")), "toggle": r.flag("toggle")}
    does = [k for k, v in out.items() if v]
    if len(does) > 1:
        r.bad(does[1], f"a button does one thing, and this one has {' and '.join(does)}")
    elif not does and not r.has("file"):
        r.bad("run", "is missing: a button needs a \"panel\", \"run\", \"toggle\" or a \"file\" of its own")
    if out["run"] and "/" in out["run"][0] and not out["run"][0].startswith("/"):
        out["run"][0] = str(r.path("run", out["run"][0]) or "")
    return out


# ---------------------------------------------------------------- elsewhere
def _size(r, key="size", need=False):
    """[width, height] in design pixels (atom/spots.py unit()); (): it doesn't say."""
    v = r.any(key)
    if v is None and not need:
        return ()
    if not isinstance(v, list) or len(v) != 2 or not all(isinstance(n, (int, float)) and not isinstance(n, bool) and 8 <= n <= 4000 for n in v):
        r.bad(key, "is missing: its [width, height]" if v is None else f"should be its [width, height], from 8 to 4000, not {v!r}")
        return (100, 100)
    return tuple(v)


def _face(r):
    """A clock face. `depth`: it stands behind what's near in the picture by itself; `where`: for the desktop, the lock screen or
    both. How it's placed: as one of Atom's (`like`), or on a calm spot of its own `size`."""
    return {"depth": r.flag("depth"), "where": r.some_of("where", ("desktop", "lock"), ("desktop", "lock")),
            "like": r.one_of("like", ("monument", "still", "orbit"), "still"), "size": _size(r)}


def _widget(r):
    """Something that stands on the desktop. `size`: [width, height] as it comes, or by one of its options: {"by": "span", "day":
    [330, 150], "week": [460, 150]}; `smallest`: the share of it that still reads, where there's little room; `depth`: it can stand
    behind what's near in the picture; `back` false: it draws its own background; `perch`: a figure can sit on it; `brief`: it can be a
    line of the clock's instead. (`clock`: its place and size are its face's.)"""
    out = {"depth": r.flag("depth"), "back": r.flag("back", True), "perch": r.flag("perch"), "brief": r.flag("brief"),
           "smallest": float(r.number("smallest", 0.75, 0.3, 1)), "clock": r.own and r.flag("clock"), "by": "", "sizes": {}}
    if out["clock"]:
        return out
    if isinstance(r.any("size"), dict):
        by = r.obj("size")
        out["by"] = by.text("by", need=True)
        out["sizes"] = {k: _size(by, k, True) for k in r.any("size") if k != "by"}
        by.done()
    else:
        out["sizes"] = {"": _size(r, need=True)}
    return out


def _sized(r, t):
    """(a widget whose size goes by an option says one for each thing that can be)"""
    if not t["by"]:
        return
    of = next((o.kind for o in t.options if o.path.endswith("." + t["by"])), None)
    if not isinstance(of, Choice) or of.things:
        r.bad("size", f"goes by {t['by']!r}, and that's no choice of its options")
    elif lacks := [v for v in of.of if v not in t["sizes"]]:
        r.bad("size", f"is missing where {t['by']} is {lacks[0]!r}")


BACKS = {"auto": "When needed", "none": "Nothing", "shade": "Soft shade", "glass": "Glass"}
DEPTHS = {"auto": "Automatic", "front": "Nothing", "nearest": "The nearest", "behind": "What's near", "far": "All but the far"}
SHOWS = {"auto": "Automatic", "card": "By itself", "line": "A line of the clock's"}


def _stands(t):
    """What every widget of the desktop can be set to."""
    yield Option("place", Spot(), "auto", "Place", "By itself it finds a calm spot in each picture.", words="position move corner")
    yield Option("size", Number(0.5, 1.8, 0.05), 1.0, "Size", "As much of the screen on every screen.", words="zoom scale bigger smaller")
    if t["back"]:
        yield Option("back", Choice(BACKS), "auto", "Behind it", "By itself: a shade, only where the picture is too busy to read on.", words="background backing transparent")
    if t["depth"]:
        yield Option("depth", Choice(DEPTHS), "auto", "What stands in front of it", "Found in each picture by itself.", words="depth effect behind foreground 3d")
    if t["brief"]:
        yield Option("shows", Choice(SHOWS), "auto", "It shows", "By itself: a card on one screen, a line under the others' clocks.", words="card line")


def _figure(r):
    """What sits on a widget of the desktop, or has something to say there. `when`: the add-on's option that has it there; `stands`
    false: it only says something (under the clock)."""
    return {"when": r.text("when"), "stands": r.flag("stands", True)}


def _perches():
    from .. import desk
    return {"auto": "Where it likes"} | desk.perches()


def _sits(t):
    if t["stands"]:
        yield Option("at", Choice(_perches), "auto", "It's on", "What it stands on.", words="sits stands")


def _panel(r):
    """Something that opens on Atom's sheet: its `file` (qml/Atom/SheetPanel.qml), or what a taskbar widget of the same add-on draws
    there (Rice PortalHost). `keys`: what opens it from anywhere, if nobody has them; `alone`: the pointer resting on another's
    island doesn't change it for that one's. (`inner`: only what it belongs to opens it: an app's menu, the first steps;
    `action`: what KDE's shortcuts call it, where that isn't its name.)"""
    return {"action": r.text("action") if r.own else "", "keys": r.text("keys", like=r"Meta\+[A-Z]", takes="Meta and a letter: \"Meta+U\""), "alone": r.flag("alone"), "inner": r.own and r.flag("inner")}


def _switch(r):
    """A switch of the Control Center: its `file` says what it is and does (qml/Atom/ControlSwitch.qml); with none it turns the
    add-on on and off, and shows `off_icon` while that's off. (`wide`: one of the big ones, at the top; `order`: where it is until
    somebody arranges them.)"""
    if r.has("file"):
        return {"wide": r.own and r.flag("wide"), "order": int(r.number("order", 100)) if r.own else 100}
    says = r.obj("says")
    out = {"off_icon": r.text("off_icon"), "says": {"on": says.words("on", "On") if says else "On", "off": says.words("off", "Off") if says else "Off"}, "order": 100}
    if says:
        says.done()
    return out


def _service(r):
    """What works in the background: systemd units of the person's (the files are in systemd/ in the add-on's folder). `units`
    are on while it is, `starts` are the ones those start; `needs`: what this machine has to have for it."""
    unit = r"[\w@.-]+\.(service|timer|path|socket)"
    out = {k: r.texts(k) for k in ("units", "starts")}
    for k, names in out.items():
        for bad in [n for n in names if not re.fullmatch(unit, n)]:
            r.bad(k, f"{bad!r} isn't a unit's name (thing.service, thing.timer)")
    if not out["units"] and not out["starts"]:
        r.bad("units", "is missing: the units it has")
    return out | {"needs": r.texts("needs")}


GROUNDS = ("opaque", "wallpaper", "live", "transparent")
INPUTS = ("palette", "frost", "wallpaper", "time")


def _material(r):
    """`ground`: what its field is laid on; `inputs`: what its shader is handed (qml/Atom/materials/README.md)."""
    share = lambda q, k: float(q.number(k, 0.0, 0, 1))
    windows = r.any("windows", {})
    if windows is not False and not isinstance(windows, dict):
        r.bad("windows", "is {\"veil\", \"grain\"}, or false where it isn't for windows")
    under = r.obj("windows") if isinstance(windows, dict) and r.has("windows") else None
    over = r.obj("surfaces")
    inputs = r.some_of("inputs", INPUTS, ("palette",))
    out = {"ground": r.one_of("ground", GROUNDS, "opaque"), "inputs": tuple(i for i in INPUTS if i in inputs), "grain": share(r, "grain"),
           "veilScale": float(r.number("veilScale", 1.0, 0, 1)), "surfaces": {"veil": share(over, "veil") if over else 0.0},
           "windows": None if windows is False else {k: share(under, k) if under else 0.0 for k in ("veil", "grain")}}
    for q in (under, over):
        if q:
            q.done()
    return out


def _shaded(r, t):
    from ..material_kit import options_wrong
    for where, why in options_wrong(t):
        r.bad(where, why)


def _built(t):
    from ..material_kit import ready
    return ready(t)


KINDS = {
    "bar": Kind("Taskbar widget", "bottom_navigation", CODE, _bar),
    "button": Kind("Taskbar button", "smart_button", CODE, _button, stays=lambda t: t["toggle"]),
    "style": Kind("Taskbar style", "dock_to_bottom", CODE, _style, "Style.qml"),
    "widget": Kind("Desktop widget", "widgets", CODE, _widget, "Widget.qml", "desk", "look", "desk", EACH, _stands, _sized),
    "face": Kind("Clock face", "schedule", CODE, _face, "Face.qml", "faces", "look", "faces"),
    "figure": Kind("Figure on the desktop", "smart_toy", CODE, _figure, "Figure.qml", "figures", "look", "desk", gives=_sits),
    "panel": Kind("Panel", "dashboard", CODE, _panel, keeps="panels"),
    "switch": Kind("Control Center switch", "toggle_on", DATA, _switch, stays=lambda t: not t.file, with_file=CODE),
    "strip": Kind("Piece of the app drawer", "border_top", CODE, file="Strip.qml"),
    "ring": Kind("Focus ring", "select_all", CODE, file="Motion.qml", keeps="rings", part="look"),
    "launcher": Kind("Launcher style", "blur_on", CODE, file="Stage.qml", own=True),
    "material": Kind("Material", "texture", SHADER, _material, "material.glsl", "materials", "look", "materials", after=_shaded, made=_built),
    "service": Kind("Works in the background", "manufacturing", CODE, _service),
}
