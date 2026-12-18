"""Themes (presets, "saved looks"): everything the Theme page sets but Misc Modules, under a short name: every
screen's wallpaper, hand-picked colours, materials and own taskbar size, the screen that drives the theme, the
launcher's style and size, the selector, the top bar's and taskbar's sizes and the keyboards' lighting; and the
hand-picked colours themselves (overrides), per display.

Everything here is keyed by display id (atom/displays.py: the monitor's EDID identity), not by connector, so
a monitor keeps its colours and its place in a theme when it moves to another port.

A theme remembers the screens it was saved on (`layout`: id, name, label, place and size, main, image,
hand-picked colours). Loaded on another set of screens, plan() maps it:
  1. same monitor            -> its own wallpaper (and colours)
  2. by role                 -> the theme's main screen to the main screen now, then the theme's other
                                screens to the remaining ones, left to right
  3. screens still left over -> the main screen's wallpaper (a new screen mirrors the main one; the user
                                changes it from there)
A screen's materials go with its wallpaper; its own taskbar size only to the same monitor (a size fits a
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

PRESET_LEN = 10     # names stay short: they're chips in the picker
LIGHTS = STATE / "rgb.json"             # the keyboards' lighting (bin/rgb.py)
# the settings a look keeps (settings.json section -> keys): the Theme page's Launcher and Desktop
LOOK_SETTINGS = {"launcher": ("style", "size"), "selector": ("style",), "top": ("size",), "ui": ("size", "auto"),
                 "desk": ("backing", "date"), "bar": ("gpus",)}


def presets():
    try:
        return json.loads(PRESETS.read_text())
    except (OSError, ValueError):
        return []


def save_presets(ps):
    util.write_if_changed(PRESETS, json.dumps(ps, indent=2) + "\n")


def preset_name(name):
    name = " ".join(str(name).split())[:PRESET_LEN]
    if not name:
        sys.exit("a preset needs a name")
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
    m = {part: materials.valid(v) for part, v in (w.get("materials") or {}).items() if part in materials.PARTS}
    return {part: v for part, v in m.items() if v}


def lights():
    """The keyboards' lighting as rgb.py keeps it ({} = its defaults)."""
    v = util.load_json(LIGHTS)
    return v if isinstance(v, dict) else {}


def preset_save(name, ss, cfg=None):
    """Every screen as it is now (wallpaper, place, hand-picked colours, materials, own taskbar size), the one
    driving the global theme, the look's settings and the keyboards' lighting; a preset with the same name
    (any case) is replaced in place, keeping its entries for monitors that aren't plugged in now."""
    name = preset_name(name)
    cfg = util.settings() if cfg is None else cfg
    shown = [s for s in ss if s["image"]]
    if not shown:
        sys.exit("no wallpapers to save")
    ovs, lead = overrides(), lead_screen(ss)
    mats = materials.of_screens(ss, cfg)
    own = cfg.get("displays") or {}
    layout = []
    for s in shown:
        e = {k: s.get(k) for k in ("id", "name", "label", "x", "y", "w", "h", "main", "image")}
        e["name"] = s.get("display", {}).get("name") or s["name"]      # the monitor's name, not the connector
        if ovs.get(s["id"]):
            e["overrides"] = ovs[s["id"]]
        e["materials"] = mats.get(s["id"]) or dict(materials.DEFAULTS)
        e["size"] = (own.get(s["id"]) or {}).get("size")                # None: it follows the taskbar size
        layout.append(e)
    theme = current_wallpaper()
    lead_entry = next((e for e in layout if e["id"] == lead), None)
    entry = {"name": name, "format": FORMAT, "layout": layout,
             "theme": theme if any(e["image"] == theme for e in layout) else layout[0]["image"],
             "settings": look_settings(cfg), "lights": lights(),
             "material_params": look_params((e["materials"] for e in layout), cfg)}
    entry["lead"] = lead if lead_entry and lead_entry["image"] == entry["theme"] else \
        next(e["id"] for e in layout if e["image"] == entry["theme"])
    ps = presets()
    old = find_preset(ps, name)
    if old:
        # saved again on fewer screens: the monitors that aren't plugged in keep what the theme had for them
        here = {e["id"] for e in layout}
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
    saved), from (theme screen id), how ("same" | "role" | "mirror")}}, plus `size` (the own taskbar size,
    None = none) on the same monitor when the look has it. See the module docstring for the rules."""
    layout = [e for e in p.get("layout", []) if e.get("image")]
    if not layout or not ss:
        return {}

    def take(e, how):
        return dict(image=e["image"], overrides=e.get("overrides") or {}, materials=e.get("materials") or {},
                    how=how, **{"from": e["id"]})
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
            out[s["id"]] = dict(image=src["image"], overrides=src["overrides"], materials=src["materials"],
                                how="mirror", **{"from": src["from"]})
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
    mats = cfg.setdefault("materials", {})
    for i, w in want.items():
        m = _look_materials(w)
        if m:
            mats[i] = dict(materials.of(i, cfg), **m)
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
        util.save_json(LIGHTS, p["lights"])
    return sized


def look_matches(p, want, ss, cfg):
    """The look's settings and the screens' materials are the ones in use (the parts the look has)."""
    now = look_settings(cfg)
    for sec, vals in (p.get("settings") or {}).items():
        if any(k in LOOK_SETTINGS.get(sec, ()) and now.get(sec, {}).get(k) != v for k, v in (vals or {}).items()):
            return False
    worn = materials.of_screens(ss, cfg)
    if not all(worn.get(i, {}).get(part) == v for i, w in want.items() for part, v in _look_materials(w).items()):
        return False
    from . import material_kit
    for mid, vals in (p.get("material_params") or {}).items():
        if isinstance(vals, dict) and materials.valid(mid) == mid:
            now = material_kit.params(mid, cfg)
            if any(k in now and now[k] != v for k, v in vals.items()):
                return False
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
    try:
        return json.loads(OVERRIDES.read_text())
    except (OSError, ValueError):
        return {}


def save_overrides(ovs):
    util.write_if_changed(OVERRIDES, json.dumps({o: v for o, v in ovs.items() if v}, indent=2) + "\n")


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


# ---------------------------------------------------------------------------------------------- migration
def migrate(ss, ds, reg=None):
    """Connector-keyed state from before display ids (2026-10-28) -> display ids: overrides, the lead screen,
    presets (format 1 -> 2). A connector nothing knows any more becomes "conn:<name>". Safe to re-run."""
    reg = displays.registry() if reg is None else reg
    ids = {s["id"] for s in ss} | set(reg)

    def to_id(key):
        if key in ids or key.startswith("conn:"):
            return key
        return displays.id_for(key, ds, reg) or "conn:" + key

    ovs = overrides()
    new = {to_id(k): v for k, v in ovs.items()}
    if new != ovs:
        save_overrides(new)
    try:
        lead = LEAD.read_text().strip()
    except OSError:
        lead = ""
    if lead and to_id(lead) != lead:
        set_lead(to_id(lead))

    ps, changed = presets(), False
    here = {s["id"]: s for s in ss}
    for n, p in enumerate(ps):
        if p.get("format", 1) >= FORMAT:
            continue
        layout = []
        for conn, img in (p.get("screens") or {}).items():
            i = to_id(conn)
            s, r = here.get(i, {}), reg.get(i) or {}
            e = {"id": i, "name": r.get("name") or s.get("display", {}).get("name") or conn,
                 "label": r.get("label") or s.get("label") or conn,
                 "x": s.get("x", len(layout) * 2000), "y": s.get("y", 0), "w": s.get("w", 1920), "h": s.get("h", 1080),
                 "main": bool(s.get("main")), "image": img}
            if (p.get("overrides") or {}).get(conn):
                e["overrides"] = p["overrides"][conn]
            layout.append(e)
        if not layout:
            continue
        if not any(e["main"] for e in layout):
            layout[0]["main"] = True
        lead = to_id(p["lead"]) if p.get("lead") else next((e["id"] for e in layout if e["image"] == p.get("theme")), "")
        theme = next((e["image"] for e in layout if e["id"] == lead), layout[0]["image"])
        ps[n] = {"name": p["name"], "format": FORMAT, "layout": layout, "lead": lead or layout[0]["id"], "theme": theme}
        changed = True
    if changed:
        save_presets(ps)
