"""What's on an Atom bar, moved about: `atom bar arrange`, `add` and `remove` (atom/bar.py has the bar itself: its templates, its look,
its place on the screen). A widget taken off waits in the bar's stash with all its settings, out of sight, until it's wanted again;
only `remove` takes one off for good. The way back is kept before any of it (atom/undo.py change())."""
import json

from . import bar, modules, util, widgets

ZONE = "center"             # where a widget gets an island of its own when nobody says


def layout_of(b):
    """Bar `b`'s (from bar.bars()) own layout, with its widgets' ids; ValueError when it has none it can say."""
    try:
        layout = json.loads(b.get("layout") or "")
        return {"zones": {z: list(layout["zones"].get(z) or []) for z in bar.ZONES}, "stash": list(layout.get("stash") or [])}
    except (ValueError, KeyError, TypeError, AttributeError):
        raise ValueError(f"bar {b['id']} has no layout yet") from None


def checked(raw, b):
    """Layout `raw` (text or data) made right for bar `b`: every widget of the bar once, those it doesn't name in the stash.
    ValueError says what can't be."""
    try:
        d = json.loads(raw) if isinstance(raw, str) else raw
        zones = {z: [(str(i["id"]), [int(a) for a in i["items"]], dict(i.get("props") or {})) for i in d["zones"].get(z) or []] for z in bar.ZONES}
        stash = [int(a) for a in d.get("stash") or []]
    except (ValueError, KeyError, TypeError, AttributeError) as e:
        raise ValueError(f"that isn't a layout ({type(e).__name__}: {e}): " + '{"zones": {"start": [{"id": "clock", "items": [12], "props": {}}], "center": [], "end": []}, "stash": []}') from None
    there = {w["id"] for w in b["widgets"]}
    named = [a for z in bar.ZONES for _, items, _ in zones[z] for a in items] + stash
    if strangers := sorted(set(named) - there):
        raise ValueError(f"bar {b['id']} has no widget {', '.join(map(str, strangers))}")
    if twice := sorted({a for a in named if named.count(a) > 1}):
        raise ValueError(f"{', '.join(map(str, twice))} can only be in one place")
    ids = [i for z in bar.ZONES for i, _, _ in zones[z]]
    if same := sorted({i for i in ids if ids.count(i) > 1}):
        raise ValueError(f"two islands are called {', '.join(same)}")
    return {"version": 1, "zones": {z: [{"id": i, "items": items, "props": props} for i, items, props in zones[z] if items] for z in bar.ZONES},
            "stash": stash + sorted(there - set(named))}


def arrange(b, raw, others=()):
    """Bar `b` laid out as `raw` says; the bars `others` get the same islands from widgets of their own."""
    layout = checked(raw, b)
    order = [a for z in bar.ZONES for i in layout["zones"][z] for a in i["items"]] + layout["stash"]
    bar.set_config([b["id"]], {"Layout": json.dumps(layout), "AppletOrder": ";".join(map(str, order))})
    _same_on(dict(b, layout=json.dumps(layout)), others)
    return layout


def _same_on(b, others):
    t = bar.template_of(b)
    t["stash"] = []                 # (what a bar keeps in reserve is its own)
    for o in others:
        if "error" in (r := bar.apply(o["id"], t)):
            util.warn("bar %s: %s", o["id"], r["error"])


def _spot(text):
    """"clock:0", "clock" -> ("clock", 0), ("clock", None: at the end)."""
    name, _, n = str(text).rpartition(":") if ":" in str(text) else (str(text), "", "")
    if n and not n.isdigit():
        raise ValueError(f"{text!r}: a name, or a name and a number (clock:0)")
    return name, int(n) if n else None


def with_widget(t, name, island="", zone=""):
    """Template `t` with widget `name` (one that waits in the stash comes out of it) in island `island` ("clock:0": before its first
    widget), or in one of its own in `zone` ("end:1": after the first island there); at the end where no number says. ValueError when
    there's no such island or zone."""
    t = json.loads(json.dumps(t))
    if name in t["stash"]:
        t["stash"].remove(name)
    if island:
        which, n = _spot(island)
        i = next((i for z in bar.ZONES for i in t["zones"][z] if i["id"] == which), None)
        if i is None:
            raise ValueError(f"no island {which!r} (islands: {', '.join(i['id'] for z in bar.ZONES for i in t['zones'][z])})")
        i["widgets"].insert(len(i["widgets"]) if n is None else n, name)
        return t
    where, at = _spot(zone or ZONE)
    if where not in bar.ZONES:
        raise ValueError(f"no zone {where!r} (zones: {', '.join(bar.ZONES)})")
    used, n = {i["id"] for z in bar.ZONES for i in t["zones"][z]}, 1
    while f"i{n}" in used:
        n += 1
    t["zones"][where].insert(len(t["zones"][where]) if at is None else at, {"id": f"i{n}", "widgets": [name], "props": {}})
    return t


def with_other(t, name, b, old):
    """Template `t` of bar `b` with widget `name` where its widget `old` (an id) is, which goes to the stash."""
    layout = layout_of(b)
    z, i, n = next(((z, i, isl["items"].index(old)) for z in bar.ZONES for i, isl in enumerate(layout["zones"][z]) if old in isl["items"]), (None, 0, 0))
    if z is None:
        raise ValueError(f"no widget {old} on bar {b['id']}")
    isl = t["zones"][z][i]
    t = with_widget(t, name, f"{isl['id']}:{n}")
    t["stash"].append(t["zones"][z][i]["widgets"].pop(n + 1))
    return t


def add(listed, name, island="", zone="", instead=0):
    """Widget `name` (as the shelf has it: a plugin, "com.viviatech.button#module/id") onto the bars `listed`: as with_widget(), but
    where a bar has no island `island`, one of its own; `instead` of the widget with that id, which is put away. A module's that is
    off comes on with it."""
    if instead:
        listed = [b for b in listed if any(w["id"] == instead for w in b["widgets"])]
        if not listed:
            raise ValueError(f"no widget {instead} there")
    there, module = widgets.find(name)
    if not there:
        raise ValueError(f"no widget {name!r} (atom bar catalog lists them)")
    if module and not modules.is_enabled(module):
        modules.switch(module.id, "on")
    done = []
    for n, b in enumerate(listed):
        t = bar.template_of(b)
        if t is None:
            raise ValueError(f"bar {b['id']} has no layout yet")
        has = any(i["id"] == _spot(island)[0] for z in bar.ZONES for i in t["zones"][z])
        r = bar.apply(b["id"], with_other(t, name, b, instead) if instead else with_widget(t, name, island if has or n == 0 else "", zone))
        if "error" in r:
            raise ValueError(r["error"])
        done.append(b["id"])
    return done


def remove(ids):
    """The widgets with these ids off their bars for good, their settings with them. Those that went."""
    return json.loads(bar._shell(util.script("atombar-remove", container=bar.CONTAINER, ids=[int(i) for i in ids])) or "[]")

