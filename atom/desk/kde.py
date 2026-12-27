"""KDE's own widgets on the desktop, and other people's Plasma widgets (sticky notes, a calculator, a picture frame ...), beside Atom's.
Plasma keeps them, in its desktop: they come and go through its scripting (atom/js/desk-kde.js), and each has the settings KDE gave it. Where
one stands only that desktop can change while it runs, so our applet on it does (com.viviatech.desk KdeWidgets.qml, asked on the Bus, topic
"desk"). Each change is a step for `atom undo` of its own (atom/undo.py: "kde"), as Atom's lists know nothing of them."""
import json

from .. import options, util, widgets

EDGE, STEP = 32, 48         # (how far one put there by itself stays off the edges; how finely a place is looked for)
SIZE = (448, 336)           # ... and what it's taken to need: its own size is known once it's there


def _shell(**args):
    from .. import bar, panel
    return json.loads(panel.shell(util.script("desk-kde", **{"internal": bar.INTERNAL, "desks": [], **args})) or "null")


def names():
    """{plugin: its entry} of what can stand on a desktop: Plasma's widgets but Atom's own."""
    return {w["id"]: w for w in widgets.widgets() if w["group"] == "kde"}


def there(ss):
    """KDE's widgets on the screens `ss` (screens.screens()): [{id, screen (a display's id), plugin, box, set}]."""
    on = {d: s["id"] for s in ss for d in s["desktops"]}
    return [{"id": w["id"], "screen": on[w["desk"]], "plugin": w["plugin"], "box": w["box"], "set": w["set"]} for w in _shell(op="list", desks=list(on))]


def find(word, some, named):
    """The one of `some` (what there() says) that `word` means: its id, or its name; None when none is."""
    plain = lambda s: str(s).strip().lower().replace(" ", "-").replace("_", "-")
    hits = [w for w in some if str(w["id"]) == str(word)] or [w for w in some if plain(word) in (plain(named.get(w["plugin"], {}).get("name", "")), w["plugin"])]
    if len(hits) > 1:
        raise options.Wrong(f"there are {len(hits)} called {word!r}: say which by its number ({', '.join(str(w['id']) for w in hits)})")
    return hits[0] if hits else None


def plugin(word, named):
    """The widget there could be that `word` means (a plugin's id, or its name), or None."""
    want = str(word).strip().lower()
    return next((p for p, w in named.items() if want in (p.lower(), w["name"].lower())), None)


def _free(s, taken):
    """A calm place for one on screen `s`, clear of the boxes `taken`: from the right, the top first, and never in the upper left, where
    the shortcuts are."""
    w, h = SIZE
    for x in range(int(s["w"]) - w - EDGE, EDGE - 1, -STEP):
        for y in range(EDGE, int(s["h"]) - h - 2 * EDGE, STEP):
            if x + w / 2 < s["w"] / 2 and y + h / 2 < s["h"] / 2:
                continue
            if not any(x < b["x"] + b["w"] and b["x"] < x + w and y < b["y"] + b["h"] and b["y"] < y + h for b in taken):
                return {"x": x, "y": y}
    return {"x": int(s["w"]) - w - EDGE, "y": int(s["h"]) - h - 2 * EDGE}


def _atoms(s):
    """Where Atom's own widgets stand on screen `s` (atom/desk/show.py)."""
    d = util.load_json(util.STATE / f"desktop-{s['name']}.json", {}) or {}
    return [w["box"] for w in d.get("widgets") or [] if w.get("box")]


def _put(plugin_, s, box, had=None):
    r = _shell(op="add", desk=s["desktops"][0], plugin=plugin_, box={"x": 0, "y": 0, "w": 0, "h": 0} | box, set=had or {})
    if "error" in r:
        raise options.Wrong(r["error"])
    if box.get("w"):                    # (made that big, Plasma takes the frame off it: our applet puts it right)
        _move(s, r["id"], box)
    return r["id"]


def _move(s, wid, box):
    from .. import bar
    bar.post({"op": "place", "screen": s["name"], "id": wid, "box": box}, "desk")


def _keep(name, what, did, change):
    from .. import undo
    undo.keep("", what.format(name), did.format(name), kde=change, on=change["screen"])


# ---------------------------------------------------------------- what a command does
def add(plugin_, ss, box=None):
    """Plasma's widget `plugin_` on each of the screens `ss`: at `box` ({x, y[, w, h]}, px from the screen's corner), or on a calm place. The ids."""
    name, ids = names().get(plugin_, {}).get("name", plugin_), []
    for s in ss:
        at = box or _free(s, _atoms(s) + [w["box"] for w in there([s])])
        ids.append(_put(plugin_, s, at))
        _keep(name, "{} on the desktop", "{} is on the desktop", {"id": ids[-1], "screen": s["id"], "was": None, "now": {"plugin": plugin_, "box": at, "set": {}}})
    return ids


def remove(w):
    """The one `w` (as there() has it) off its desktop, with its settings: the step keeps them."""
    name = names().get(w["plugin"], {}).get("name", w["plugin"])
    _keep(name, "{} off the desktop", "{} is off the desktop", {"id": w["id"], "screen": w["screen"], "was": {k: w[k] for k in ("plugin", "box", "set")}, "now": None})
    return _shell(op="remove", id=w["id"])


def place(w, ss, box):
    """The one `w` moved to `box` ({x, y[, w, h]}); Plasma has it on its grid."""
    name, was = names().get(w["plugin"], {}).get("name", w["plugin"]), {k: w[k] for k in ("plugin", "box", "set")}
    to = w["box"] | box
    _keep(name, "{}'s place", "{} moved", {"id": w["id"], "screen": w["screen"], "was": was, "now": was | {"box": to}})
    _move(next(s for s in ss if s["id"] == w["screen"]), w["id"], to)


# ---------------------------------------------------------------- back and forth
def tell(steps, which, history):
    """The widgets as the steps `steps` have them (`which`: "was", "now"). One that comes back has a new number: the steps in `history` that
    speak of it get it. Returns what couldn't be done."""
    from .. import screens
    todo = [s["kde"] for s in steps if s.get("kde")]
    if not todo:
        return []
    ss, failed = screens.screens(), []
    for c in todo:
        s, want = next((s for s in ss if s["id"] == c["screen"]), None), c[which]
        try:
            now = next((w for w in there([s]) if w["id"] == c["id"]), None) if s else None
            if not s:
                failed.append("a widget on a screen that isn't there")
            elif want is None:
                if now:
                    _shell(op="remove", id=c["id"])
            elif now:
                _move(s, c["id"], want["box"])
            else:
                old, new = c["id"], _put(want["plugin"], s, want["box"], want["set"])
                for x in history:
                    for part in ("kde", "widget"):
                        if x.get(part) and x[part]["id"] == old:
                            x[part]["id"] = new
        except Exception as e:                  # (no plasmashell, a widget that's been uninstalled)
            util.warn("undo: a widget on the desktop: %s: %s", type(e).__name__, e)
            failed.append("a widget on the desktop")
    return failed
