"""Themes (presets, "saved looks"): everything the Theme page sets but Modules, under a short name: every
screen's wallpaper, hand-picked colours, materials (and what each place adds to its own), taskbar style (with its
options, edge and length: how it looks, never which widgets are on it) and own taskbar size, the screen that drives
the theme, the launcher's style and size, the selector, the top bar's and taskbar's sizes, the lock screen, the icons and the
keyboards' lighting; and the hand-picked colours themselves (overrides), per display. Beside that each screen's `colours` as
they were, for its card only (the Theme page draws a look from what it holds: LookCard.qml).

Everything here is keyed by display id (atom/displays.py: the monitor's EDID identity), not by connector, so
a monitor keeps its colours and its place in a theme when it moves to another port.

A theme remembers the screens it was saved on (`layout`: id, name, label, place and size, main, image,
hand-picked colours). Loaded on another set of screens, plan() maps it:
  1. same monitor            -> its own wallpaper (and colours)
  2. by role                 -> the theme's main screen to the main screen now, then the theme's other
                                screens to the remaining ones, left to right
  3. screens still left over -> the main screen's wallpaper (a new screen mirrors the main one; the user
                                changes it from there)
A screen's materials and taskbar style go with its wallpaper; its own taskbar size only to the same monitor (a size fits a
monitor, not a role). Looks saved before a part was stored leave that part as it is when loaded. A look keeps the
parameters of the materials it wears (`material_params`); a material of yours removed since leaves the parts that
wore it as they are.
"""
import json
import sys
from pathlib import Path

from . import displays, materials, util
from .util import STATE
from .walls import CURRENT

PRESETS = STATE / "presets.json"
OVERRIDES = STATE / "overrides.json"    # {display id: {mood, primary, secondary, tertiary, intensity}}
LEAD = STATE / "theme-screen"           # the display id whose wallpaper drives the global theme
FORMAT = 2                              # presets.json entries: 1 = {screens: {connector: image}}, 2 = layout

PRESET_LEN = 24     # the longest name: one line under its card
LIGHTS = STATE / "rgb.json"             # the keyboards' lighting (bin/rgb.py)
# the settings a look keeps (settings.json section -> keys): the Theme page's Launcher, Desktop and Lock screen; and those that
# are no section (a look's `values`)
LOOK_SETTINGS = {"launcher": ("style", "size"), "selector": ("style",), "top": ("size",), "ui": ("size", "auto"),
                 "desk": ("clock", "backing", "date", "music"), "bar": ("gpus",), "lock": ("face", "depth")}
LOOK_VALUES = ("icon_theme",)
# The looks that come with Atom: the taskbar's style and shape, and what every surface is made of. They leave the wallpaper and
# its colours alone, so they're worn over any (`rice.py look wear ID`).
_every = lambda m, **other: {**{p: m for p in materials.PARTS}, **other}
READY = (
    {"id": "solid-ground", "name": "Solid ground", "desc": "Islands at the screen's edge. Nothing shows through anything.",
     "bar": {"style": "islands", "options": {"corner": "soft", "gap": "normal"}}, "materials": _every("solid")},
    {"id": "clear-water", "name": "Clear water", "desc": "Drops of glass that bend what's behind them, far apart.",
     "bar": {"style": "bubbles", "options": {"corner": "pill", "gap": "wide"}}, "materials": _every("liquid")},
    {"id": "frosted-glass", "name": "Frosted glass", "desc": "One bar from side to side; everything is blurred under fine grain.",
     "bar": {"style": "full", "options": {"gap": "normal"}}, "materials": _every("matte")},
    {"id": "northern-light", "name": "Northern light", "desc": "Round islands washed with the wallpaper's three colours.",
     "bar": {"style": "islands", "options": {"corner": "round", "gap": "wide"}}, "materials": _every("aurora")},
    {"id": "soft-silk", "name": "Soft silk", "desc": "Floating groups with a sheen, close together.",
     "bar": {"style": "bubbles", "options": {"corner": "soft", "gap": "tight"}}, "materials": _every("satin")},
    {"id": "bare-desk", "name": "Bare desk", "desc": "The taskbar steps aside for your windows; what's left is clear.",
     "bar": {"style": "drawer", "options": {"corner": "round", "gap": "tight"}},
     "materials": _every("none", windows="clear", keyboard="clear")},
)
CARD_COLOURS = ("primary", "secondary", "tertiary", "surfaceLowest", "fg")


def presets():
    return util.load_json(PRESETS, []) or []


def save_presets(ps):
    util.save_choices(PRESETS, ps)


def preset_name(name):
    whole = " ".join(str(name).split())
    name = whole[:PRESET_LEN].rstrip()
    if name != whole:
        print(f"(a name is {PRESET_LEN} letters at most: “{name}”)", file=sys.stderr)
    if not name:
        sys.exit("a look needs a name")
    return name


def find_preset(ps, name):
    return next((p for p in ps if p["name"].lower() == name.lower()), None)


def current_wallpaper():
    try:
        return str(CURRENT.resolve(strict=True))
    except OSError:
        return ""


def look_settings(cfg):
    """The settings a look keeps, as they are now (defaults included: loading it brings them back exactly)."""
    return {sec: {k: (cfg.get(sec) or {})[k] for k in keys if k in (cfg.get(sec) or {})}
            for sec, keys in LOOK_SETTINGS.items()}


def colours(connector):
    """The colours screen `connector` wears now, as much of them as a look's card shows."""
    p = util.load_json(util.STATE / f"palette-{connector}.json")
    return {k: p[k] for k in CARD_COLOURS if k in p} if isinstance(p, dict) else {}


def look_params(worn, cfg=None):
    """{material id: {param: value}} of the materials in `worn` (dicts of part -> id) that have parameters, as
    they are now (defaults included: loading the look brings them back exactly)."""
    from . import material_kit
    ids = {m for w in worn for m in (w or {}).values()}
    out = {}
    for mid in sorted(ids):
        vals = material_kit.params(mid, cfg)
        if vals:
            out[mid] = vals
    return out


def _look_materials(w):
    """A look entry's materials that are still there: {part: id} (one of yours removed since: left out)."""
    return materials.entry(w.get("materials") or {})


def bar_looks(ss):
    """{display id: how its taskbar looks} (atom/bar.py look()); {} when plasmashell doesn't answer."""
    from . import bar
    try:
        return bar.looks(ss)
    except Exception as e:
        util.log("saved looks: the taskbars: %s: %s", type(e).__name__, e)
        return {}


def wear_bars(want, ss):
    """The taskbars of a look being loaded (`want`: plan()): each present screen's Atom bar takes its style. Returns the
    bars changed."""
    from . import bar
    wanted = {s["screen"]: want[s["id"]]["bar"] for s in ss if want.get(s["id"], {}).get("bar")}
    if not wanted:
        return []
    seen, done = set(), []
    for b in bar.bars():
        if b["kind"] == "atom" and b["screen"] in wanted and b["screen"] not in seen:
            seen.add(b["screen"])
            if bar.wear(b, wanted[b["screen"]]):
                done.append(b["id"])
    return done


def lights():
    """The keyboards' lighting as rgb.py keeps it ({} = its defaults)."""
    v = util.load_json(LIGHTS)
    return v if isinstance(v, dict) else {}


# what `rice.py look edit` opens on (qml/Atom/look)
PLACES = ("whole", "taskbar", "strip", "launcher", "panels", "windows", "keyboard")


def ready(name):
    """The look of Atom's called `name` (its id or its name), or None."""
    return next((r for r in READY if str(name).lower() in (r["id"], r["name"].lower())), None)


def wear_ready(r, ids, ss):
    """Atom's look `r` on the screens `ids` (display ids): each surface as its material comes, the taskbar in its style."""
    from . import bar
    materials.wear(r["materials"], ids, ss)
    with util.edit_settings() as cfg:
        for i in ids:
            materials.wear_chosen(cfg, i, {})
    on = {s["screen"] for s in ss if s["id"] in ids}
    bars = [b["id"] for b in bar.bars() if b["kind"] == "atom" and b["screen"] in on]
    if bars:
        bar.set_style(bars, r["bar"]["style"], r["bar"]["options"])


def look_now(name, ss, cfg):
    """The desk as it is, as a look called `name`: every screen (wallpaper, place, hand-picked colours, materials,
    taskbar, own size), the one driving the global theme, the look's settings and the keyboards' lighting. None when no
    screen shows a wallpaper."""
    shown = [s for s in ss if s["image"]]
    if not shown:
        return None
    ovs, lead = overrides(), lead_screen(ss)
    mats = materials.of_screens(ss, cfg)
    own = cfg.get("displays") or {}
    bars = bar_looks(shown)
    layout = []
    for s in shown:
        e = {k: s.get(k) for k in ("id", "name", "label", "x", "y", "w", "h", "main", "image")}
        e["name"] = s.get("display", {}).get("name") or s["name"]      # the monitor's name, not the connector
        if ovs.get(s["id"]):
            e["overrides"] = ovs[s["id"]]
        e["materials"] = mats.get(s["id"]) or dict(materials.DEFAULTS)
        e["places"] = materials.chosen(s["id"], cfg)
        e["size"] = (own.get(s["id"]) or {}).get("size")                # None: it follows the taskbar size
        if s["id"] in bars:
            e["bar"] = bars[s["id"]]
        e["colours"] = colours(s["name"])
        layout.append(e)
    theme = current_wallpaper()
    lead_entry = next((e for e in layout if e["id"] == lead), None)
    entry = {"name": name, "format": FORMAT, "layout": layout,
             "theme": theme if any(e["image"] == theme for e in layout) else layout[0]["image"],
             "settings": look_settings(cfg), "values": {k: cfg[k] for k in LOOK_VALUES if k in cfg}, "lights": lights(),
             "material_params": look_params((e["materials"] for e in layout), cfg)}
    entry["lead"] = lead if lead_entry and lead_entry["image"] == entry["theme"] else \
        next(e["id"] for e in layout if e["image"] == entry["theme"])
    return entry


def preset_save(name, ss, cfg=None):
    """The desk as it is (look_now) among the saved looks; one with the same name (any case) is replaced in place,
    keeping its entries for monitors that aren't plugged in now."""
    name = preset_name(name)
    entry = look_now(name, ss, util.settings() if cfg is None else cfg)
    if not entry:
        sys.exit("no wallpapers to save")
    ps = presets()
    old = find_preset(ps, name)
    if old:
        # saved again on fewer screens: the monitors that aren't plugged in keep what the theme had for them
        here = {e["id"] for e in entry["layout"]}
        entry["layout"] += [e for e in old.get("layout", []) if e.get("id") not in here]
        ps[ps.index(old)] = entry
    else:
        ps.append(entry)
    save_presets(ps)
    print(name)


def preset_delete(name):
    ps = presets()
    old = find_preset(ps, name)
    if old:
        ps.remove(old)
        save_presets(ps)


def plan(p, ss):
    """Where a theme's wallpapers go on the screens now: {screen id: {image, overrides, materials ({} = not
    saved), from (theme screen id), how ("same" | "role" | "mirror")}}, plus `places` (what each adds to its material)
    and `bar` (how the taskbar looks) when the look has them, and `size` (the own taskbar size, None = none) on the same
    monitor. See the module docstring for the rules."""
    layout = [e for e in p.get("layout", []) if e.get("image")]
    if not layout or not ss:
        return {}

    def take(e, how):
        return dict(image=e["image"], overrides=e.get("overrides") or {}, materials=e.get("materials") or {},
                    how=how, **{"from": e["id"]}, **{k: e[k] for k in ("places", "bar") if isinstance(e.get(k), dict)})
    out, used = {}, set()
    for s in ss:                                                # 1. the same monitor
        e = next((e for e in layout if e["id"] == s["id"]), None)
        if e:
            out[s["id"]] = take(e, "same")
            if "size" in e:
                out[s["id"]]["size"] = e["size"]
            used.add(e["id"])
    left = [s for s in ss if s["id"] not in out]                # 2. by role: main first, then left to right
    spare = sorted((e for e in layout if e["id"] not in used), key=lambda e: (not e.get("main"), e.get("x", 0)))
    for s in sorted(left, key=lambda s: (not s.get("main"), s.get("x", 0))):
        if not spare:
            break
        out[s["id"]] = take(spare.pop(0), "role")
    main = next((s for s in ss if s.get("main")), ss[0])        # 3. the rest mirror the main screen
    src = out.get(main["id"]) or next(iter(out.values()), None) or take(layout[0], "")
    for s in ss:
        if s["id"] not in out:
            out[s["id"]] = dict({k: v for k, v in src.items() if k != "size"}, how="mirror")
    return out


def apply_look(p, want, cfg):
    """Puts a look's settings, materials and own taskbar sizes into `cfg` (the user's settings.json, saved by
    the caller) for the screens in `want` (plan()), and its keyboards' lighting into rgb.json. Parts a look
    doesn't have stay as they are. Returns whether a size of the taskbar changed (its bars need refitting)."""
    sized = False
    for sec, vals in (p.get("settings") or {}).items():
        for k, v in (vals or {}).items():
            if k in LOOK_SETTINGS.get(sec, ()) and (cfg.get(sec) or {}).get(k) != v:
                cfg.setdefault(sec, {})[k] = v
                sized = sized or sec == "ui"
    cfg.update({k: v for k, v in (p.get("values") or {}).items() if k in LOOK_VALUES})
    mats = cfg.setdefault("materials", {})
    for i, w in want.items():
        m = _look_materials(w)
        if m:
            mats[i] = dict(materials.of(i, cfg), **m)
        if "places" in w:
            materials.wear_chosen(cfg, i, w["places"])
        if "size" in w:
            own = cfg.setdefault("displays", {}).setdefault(i, {})
            if own.get("size") != w["size"]:
                sized = True
                if w["size"] is None:
                    own.pop("size", None)
                else:
                    own["size"] = w["size"]
    if not mats:
        cfg.pop("materials", None)
    if "displays" in cfg:
        cfg["displays"] = {k: v for k, v in cfg["displays"].items() if v}
    own = {mid: vals for mid, vals in (p.get("material_params") or {}).items()
           if isinstance(vals, dict) and materials.valid(mid) == mid}
    if own:
        table = cfg.setdefault("material_params", {})
        for mid, vals in own.items():
            table[mid] = dict(table.get(mid) or {}, **vals)
    if "lights" in p and isinstance(p["lights"], dict) and p["lights"] != lights():
        with util.locked("rgb"):        # (rgb.py's own lock: its watcher and the tab write the same file)
            util.save_choices(LIGHTS, p["lights"])
    return sized


def look_matches(p, want, ss, cfg):
    """The look's settings and the screens' materials are the ones in use (the parts the look has)."""
    now = look_settings(cfg)
    for sec, vals in (p.get("settings") or {}).items():
        if any(k in LOOK_SETTINGS.get(sec, ()) and now.get(sec, {}).get(k) != v for k, v in (vals or {}).items()):
            return False
    if any(k in LOOK_VALUES and cfg.get(k) != v for k, v in (p.get("values") or {}).items()):
        return False
    worn = materials.of_screens(ss, cfg)
    if not all(worn.get(i, {}).get(part) == v for i, w in want.items() for part, v in _look_materials(w).items()):
        return False
    if any("places" in w and materials.chosen(i, cfg) != w["places"] for i, w in want.items()):
        return False
    from . import material_kit
    for mid, vals in (p.get("material_params") or {}).items():
        if isinstance(vals, dict) and materials.valid(mid) == mid:
            now = material_kit.params(mid, cfg)
            if any(k in now and now[k] != v for k, v in vals.items()):
                return False
    wanted = {i: w["bar"] for i, w in want.items() if w.get("bar")}
    if wanted:                      # (asked last: it's a question to plasmashell)
        from . import bar
        now = bar_looks(ss)
        return all(bar.same_look(v, now[i]) for i, v in wanted.items() if i in now)
    return True


def current_theme(ss, ovs, cfg=None):
    """The saved theme the screens show right now (what plan() would put on them, the same hand-picked colours,
    the same wallpaper driving the theme, its settings and materials), or ""."""
    cur = current_wallpaper()
    cfg = util.settings() if cfg is None else cfg
    for p in presets():
        want = plan(p, ss)
        if want and p.get("theme") == cur and all(
                s["image"] == want[s["id"]]["image"] and (ovs.get(s["id"]) or {}) == want[s["id"]]["overrides"]
                for s in ss if s["id"] in want) and look_matches(p, want, ss, cfg):
            return p["name"]
    return ""


def overrides():
    return util.load_json(OVERRIDES, {}) or {}


def save_overrides(ovs):
    util.save_choices(OVERRIDES, {o: v for o, v in ovs.items() if v})


def set_lead(display_id):
    util.write_if_changed(LEAD, display_id + "\n")


def lead_screen(ss):
    """The display id whose wallpaper drives the global theme: the last one picked on; if that monitor isn't
    plugged in, the screen showing the theme's wallpaper, else the main screen."""
    ids = [s["id"] for s in ss]
    try:
        lead = LEAD.read_text().strip()
    except OSError:
        lead = ""
    if lead in ids:
        return lead
    cur = current_wallpaper()
    showing = next((s["id"] for s in ss if s["image"] and str(Path(s["image"]).resolve()) == cur), "")
    return showing or next((s["id"] for s in ss if s.get("main")), ids[0] if ids else "")
