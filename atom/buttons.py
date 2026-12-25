"""Bar buttons: one widget (`plasmoids/com.viviatech.button`), many buttons, and none needs a widget of its own.

A button is a few words: what it's called, its icon and what a click does. Atom's own are in CORE; a module declares
its own in its manifest (`ui.bar_buttons`, contract in modules/README.md):

    {"id": "light", "label": "Room lights", "icon": "lightbulb", "desc": "...",
     "panel": "room"                 a panel of the shell (Atom Shell's kinds, a module's portal kind), or
     "run": ["bin/thing", "on"]      a command (a path in it is the module's folder's), or
     "toggle": true                  turns the module on and off,
     "qml": "qml/Mine/Light.qml"}    what it shows live (qml/Atom/BarButton.qml: lit, hidden, its tooltip, the wheel)

On a bar it's the widget with `button` = "<module>/<id>" in its config; a bar template and the editor's shelf name it
`com.viviatech.button#<module>/<id>`. Every screen's palette carries the list (`_buttons`), as it does the modules'
Control Center tiles: the widget finds its own there, live."""
import re
from pathlib import Path

from . import modules, util

WIDGET = "com.viviatech.button"
CORE = "atom"           # the module Atom's own buttons belong to: "atom/clipboard"
_ID = re.compile(r"^[a-z0-9][a-z0-9_-]*$")

ATOM = [
    {"id": "clipboard", "label": "Clipboard", "icon": "content_paste", "panel": "clipboard",
     "desc": "What you copied, as Meta+V shows it"},
    {"id": "theme", "label": "Theme & look", "icon": "palette", "run": ["bin/wallpapers.sh"],
     "desc": "The launcher's Theme page"},
    {"id": "settings", "label": "Settings", "icon": "settings", "run": ["bin/systemsettings"],
     "desc": "Atom Settings"},
    {"id": "overview", "label": "Overview", "icon": "select_window",
     "run": ["qdbus6", "org.kde.kglobalaccel", "/component/kwin", "org.kde.kglobalaccel.Component.invokeShortcut", "Overview"],
     "desc": "Every window and desktop at once"},
]


def key(widget_id):
    """The button's key in a widget's id on the shelf or in a template ("" when it isn't a button's)."""
    name, _, k = str(widget_id).partition("#")
    return k if name == WIDGET else ""


def named(plugin, button=""):
    """A widget's name in a template: its plugin, and for a button which one it is."""
    return f"{plugin}#{button}" if plugin == WIDGET and button else plugin


def _button(raw, module, folder):
    """One declared button, whole; raises ValueError saying what's wrong with it."""
    if not isinstance(raw, dict):
        raise ValueError("a button is an object")
    bid = str(raw.get("id") or "")
    if not _ID.match(bid):
        raise ValueError(f"a button needs an \"id\" of small letters, digits, - and _ (not {bid!r})")
    does = [k for k in ("panel", "run", "toggle") if raw.get(k)]
    if len(does) > 1:
        raise ValueError(f"the button {bid!r} does one thing: {' or '.join(does)}")
    run = raw.get("run") or []
    if not isinstance(run, list) or not all(isinstance(a, str) for a in run):
        raise ValueError(f"\"run\" of the button {bid!r} should be a list of words")
    if run and "/" in run[0] and not run[0].startswith("/"):
        run = [str(modules.within(folder, run[0], f"\"run\" of the button {bid!r}"))] + run[1:]
    qml = str(raw.get("qml") or "")
    if qml and not modules.within(folder, qml, f"\"qml\" of the button {bid!r}").is_file():
        raise ValueError(f"the button {bid!r} has no file {qml}")
    if not does and not qml:
        raise ValueError(f"the button {bid!r} does nothing (\"panel\", \"run\", \"toggle\" or \"qml\")")
    return {"key": f"{module}/{bid}", "module": "" if module == CORE else module, "label": str(raw.get("label") or bid),
            "icon": str(raw.get("icon") or "extension"), "desc": str(raw.get("desc") or ""),
            "panel": str(raw.get("panel") or ""), "run": run, "toggle": bool(raw.get("toggle")),
            "qml": (folder / qml).as_uri() if qml else ""}


def of(mod):
    """A module's buttons, and what's wrong with the ones left out (`rice.py doctor` says it): ([button], [sentence])."""
    out, bad = [], []
    decl = (mod.get("ui") or {}).get("bar_buttons") or []
    if not isinstance(decl, list):
        return out, ["\"bar_buttons\" should be a list"]
    for raw in decl:
        try:
            b = _button(raw, mod["id"], Path(mod["dir"]))
        except ValueError as e:
            bad.append(str(e))
            continue
        if any(o["key"] == b["key"] for o in out):
            bad.append(f"two buttons are called {b['key'].partition('/')[2]!r}")
        else:
            out.append({**b, "default": modules.auto_on(mod)})
    return out, bad


def every():
    """Every button there is: Atom's own, then the modules' (whether they're on or not)."""
    out = [{**_button(b, CORE, util.ROOT), "default": True} for b in ATOM]
    for m in modules.discover():
        out += of(m)[0]
    return out
