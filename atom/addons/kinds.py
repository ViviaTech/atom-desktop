"""The kinds of thing an add-on can bring. A new one = an entry in KINDS and what shows it; everything else (the check, the
options, the index the shell reads, adding and removing) goes by this table.

`reads(r)`: what a thing of this kind says beyond what they all do (format.py: id, name, line, icon, words, options, file),
asked for on its Reader `r`; what it gives back is the thing's `more`."""
import re
from dataclasses import dataclass
from typing import Callable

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
    after: Callable = lambda r, t: None     # a last look at the whole of it, its options too
    made: Callable = lambda t: {}           # what Atom made of it that the shell needs too; None: that isn't there, and nothing can wear it
    stays: Callable = lambda t: False       # is it there while its add-on is off, to switch that on?
    own: bool = False           # only Atom's, for now: what it's handed isn't settled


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
def _face(r):
    """A clock face. `depth`: what's near in the picture may stand in front of it; `where`: for the desktop, the lock screen or
    both."""
    return {"depth": r.flag("depth"), "where": r.some_of("where", ("desktop", "lock"), ("desktop", "lock"))}


def _figure(r):
    """What sits on the desktop's clock or has something to say there. `when`: the add-on's option that has it there."""
    return {"when": r.text("when")}


def _panel(r):
    """What a widget of the taskbar opens on Atom's sheet (its content is the widget's: Rice PortalHost). `keys`: what opens it
    from anywhere, if nobody has them."""
    return {"keys": r.text("keys", like=r"Meta\+[A-Z]", takes="Meta and a letter: \"Meta+U\"")}


def _switch(r):
    """A switch of the Control Center that turns the add-on on and off."""
    says = r.obj("says")
    out = {"off_icon": r.text("off_icon"), "says": {"on": says.words("on", "On") if says else "On", "off": says.words("off", "Off") if says else "Off"}}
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
    "face": Kind("Clock face", "schedule", CODE, _face, "Face.qml", "faces", "look", "faces"),
    "figure": Kind("On the desktop's clock", "smart_toy", CODE, _figure, "Figure.qml"),
    "panel": Kind("Panel", "dashboard", CODE, _panel),
    "switch": Kind("Control Center switch", "toggle_on", DATA, _switch, stays=lambda t: True),
    "strip": Kind("Piece of the top strip", "border_top", CODE, file="Strip.qml"),
    "ring": Kind("Focus ring", "select_all", CODE, file="Motion.qml", keeps="rings", part="look"),
    "launcher": Kind("Launcher style", "blur_on", CODE, file="Stage.qml", own=True),
    "material": Kind("Material", "texture", SHADER, _material, "material.glsl", "materials", "look", "materials", _shaded, _built),
    "service": Kind("Works in the background", "manufacturing", CODE, _service),
}
