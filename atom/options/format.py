"""What Atom of before wrote, in today's names: settings.json (its format 6) and the saved looks (theirs too). Only
translates; atom/util.py and atom/presets.py read and save. What has a name of today's stays as it is.

5 had empty/auto values under taskbar.docked as its own defaults instead of "auto" ("as the bar"); 4 had everything by
today's names but what a new screen starts with; 3 (3.0's first days) the desktop's clock too, which wasn't a widget yet;
2 and before nothing."""
import copy
import functools

from .kinds import Choice
from .stores import read, write
from .table import BY_PATH, PLACES

VERSION = 6
# before -> today's name, where nothing but the name changed
MOVED = {
    "depth": "colours.dark", "soft_tint": "colours.blue", "light_ui": "colours.light", "icon_theme": "icons.set", "ui.auto": "ui.fit",
    "top.size": "strip.size", "selector.style": "motion.ring", "bar.follow": "taskbar.follow", "bar.new_screens": "displays.new",
    "bar.gpus": "taskbar.gpus", "desk_media": "desk.media", "wallpaper_dir": "wallpaper.folder", "wallhaven_queries": "wallhaven.queries",
    "wallhaven_categories": "wallhaven.categories", "wallhaven_exclude": "wallhaven.exclude",
}
PLACED = {"taskbar_docked": "taskbar.docked", "sheets": "panels", "keys": "keyboard.keys"}      # a surface's name (the rest kept theirs)
PARTS = {"taskbar": "", "launcher": "", "sheets": "taskbar", "windows": "", "keyboard": "windows"}      # ... with a material; without: that one's
MATERIAL = {"noise": "none"}
SAYS = {"lock.depth": {True: "on", False: "off"}, "displays.new": {True: "main", False: "none"}}
BACKING = {"off": "none", "always": "shade"}
SWITCHES = {"saver": "battery_saver", "tv": "tv_focus"}         # the Control Center's, by the names of what they switch


def _switch(i):
    return SWITCHES.get(i, i.removeprefix("module:")) if isinstance(i, str) else i


def _dict(v):
    return v if isinstance(v, dict) else {}


def _say(path, v):
    v = SAYS.get(path, {}).get(v, v) if isinstance(v, (str, bool)) else v
    o = BY_PATH.get(path)
    return v.strip().lower() if isinstance(v, str) and o and isinstance(o.kind, Choice) and o.kind.near(v) is None else v     # ("Long" counted)


def _worn(e):
    """{today's place: material} of what one screen wore."""
    e = {p: MATERIAL.get(v, v) for p, v in _dict(e).items() if p in PARTS and isinstance(v, str)}
    e |= {p: e[of] for p, of in PARTS.items() if of in e and p not in e}
    return {PLACED.get(p, p): v for p, v in e.items()}


def _adds(e):
    """{key: value} of what a place added to its material; None there was "nothing chosen"."""
    return {k: "auto" if v is None and k in ("amount", "frost", "outline") else v for k, v in _dict(e).items()}


def _widget(path, v):
    """{today's name: value} of a setting the desktop's clock had before it was a widget (atom/desk)."""
    word = v.strip().lower() if isinstance(v, str) else v
    if path == "desk.music":
        return {"desk.widgets": ["clock"] if word in (False, "off") else ["clock", "music"]}
    return {f"desk.clock.{path[5:].replace('backing', 'back').replace('clock', 'face')}": BACKING.get(word, word) if path == "desk.backing" else word}


CLOCK = ("desk.clock", "desk.date", "desk.backing", "desk.music")


def _docked(out):
    """Format < 6: empty/auto/default values under taskbar.docked become "auto" ("as the bar"); real choices stay."""
    def clean(prefix, base=None):
        d = read(out, [*prefix, "taskbar", "docked"])
        if not isinstance(d, dict):
            return
        if d.get("tint") == "":
            write(out, [*prefix, "taskbar", "docked", "tint"], "auto" if base and base.get("tint") not in (None, "auto") else None)
        for k in ("amount", "frost"):
            if d.get(k) == "auto" and (not base or base.get(k) in (None, "auto")):
                write(out, [*prefix, "taskbar", "docked", k], None)
        if d.get("readable") is True and (not base or base.get("readable") is not False):
            write(out, [*prefix, "taskbar", "docked", "readable"], None)
    clean([])
    base = _dict(read(out, ["taskbar", "docked"]))
    for sid in list(_dict(out.get("screens"))):
        if isinstance(out["screens"][sid], dict):
            clean(["screens", sid], base)


def settings(cfg, main=lambda: "", base=lambda screen, fit: None, module=lambda name: None):
    """settings.json as an Atom of before wrote it, with today's names (_named() has the arguments)."""
    was = cfg.get("version", 1)
    out = copy.deepcopy(cfg) if was >= 3 else _named(cfg, main, base, module)
    desk = out.get("desk")
    if isinstance(desk, dict):
        was_clock = {p: desk.pop(p[5:]) for p in CLOCK if p[5:] in desk and not isinstance(desk[p[5:]], dict)}
        for path, v in was_clock.items():
            for now, value in _widget(path, v).items() if v is not None else ():
                write(out, now.split("."), value)
        if not desk:
            del out["desk"]
    if isinstance(v := read(out, ["taskbar", "new"]), bool):            # (it was only whether it got a taskbar)
        write(out, ["taskbar", "new"], None)
        if not v:
            write(out, ["displays", "new"], "none")
    for path in ("control.order", "control.hidden"):
        if isinstance(v := read(out, path.split(".")), list):
            write(out, path.split("."), [_switch(i) for i in v])
    if was < 6:
        _docked(out)
    return {"version": VERSION} | {k: v for k, v in out.items() if k != "version"}


def _named(cfg, main, base, module):
    """settings.json as an Atom before 3.0 wrote it. `main()`: the main screen's display id ("": unknown);
    `base(id, fit)`: the size a screen starts from, fitted to it or not (None: unknown); `module(name)`: the id of the module called that (None: none is)."""
    old, out = copy.deepcopy(cfg), {"version": VERSION}
    fit = read(old, "ui.auto".split(".")) is not False
    put = lambda path, v, screen=None: write(out, (["screens", screen] if screen else []) + path.split("."), v)

    _surfaces(old, put, main)
    _modules(old, put, module)
    for was, path in MOVED.items():
        if (v := read(old, was.split("."))) is not None:
            put(path, _say(path, v))
            write(old, was.split("."), None)

    ui, size = _dict(old.get("ui")), read(old, "ui.size".split("."))
    if isinstance(ui.get("top"), (int, float)):                 # (the top strip's size was a share of the taskbar's)
        put("strip.size", round(ui["top"] * (size if isinstance(size, (int, float)) else 1), 4))
    ui.pop("top", None)
    ui.pop("clock_pt", None)
    for i, e in _dict(old.pop("displays", None)).items():
        if isinstance(_dict(e).get("size"), (int, float)) and (b := base(i, fit)):       # (it was the size itself: now a share of what fits there)
            put("ui.size", round(e["size"] / b, 4), i)
        put("colours.keep", _dict(e).get("keep_colours") or None, i)
    for i, e in _dict(old.pop("osk", None)).items():
        for k in ("size", "x", "y"):
            put(f"keyboard.{k}", _dict(e).get(k), i)

    def rest(data, way=()):                 # (the names that stayed)
        for k, v in data.items():
            if isinstance(v, dict) and ".".join((*way, k)) not in BY_PATH:
                rest(v, (*way, k))
            elif v is not None:
                write(out, [*way, k], _say(".".join((*way, k)), v))
    old.pop("version", None)
    rest(old)
    return out


def _surfaces(old, put, main):
    """What each surface is made of and what lies over it. A screen that said nothing wore the main one's."""
    table = _dict(old.get("materials"))
    screens = {i: e for i, e in table.items() if any(isinstance(_dict(e).get(p), str) for p in PARTS)}
    if screens:
        old["materials"] = {i: e for i, e in table.items() if i not in screens}
    first = {}                              # (one style for all the bars, another for the launcher: the oldest)
    if isinstance(v := read(old, "bar.style".split(".")), str):
        first |= _worn({"taskbar": v})
    if isinstance(v := read(old, "backdrop.style".split(".")) or read(old, "blur.style".split(".")), str):
        first |= _worn({"launcher": v})
    for k in ("bar.style", "backdrop", "blur"):
        write(old, k.split("."), None)
    here = main() if len(screens) > 1 or first else next(iter(screens), "")
    if here in screens:
        everybody = first | _worn(screens[here])
    else:
        worn = [_worn(e) for e in screens.values()]
        everybody = first | ({p: v for p, v in worn[0].items() if all(w.get(p) == v for w in worn)} if worn else {})
    for p, v in everybody.items():
        put(f"{p}.material", v)
    for i, e in screens.items():
        for p, v in _worn(e).items():
            if v != everybody.get(p, PLACES[p][2]):
                put(f"{p}.material", v, i)

    places = old.pop("material_places", None)
    before = _dict(old.pop("surface_modifiers", None))
    if not isinstance(places, dict):        # (one for every screen; a 0 or "" in it was nothing chosen)
        places = {}
        for area, e in before.items():
            e = _dict(e)
            places[area] = ({"readable": False} if e.get("adaptive") is False else {}) | ({"frost": e["frost"]} if e.get("frost") else {}) \
                | ({"tint": e["tint"], "amount": e["tintAlpha"]} if e.get("tint") and e.get("tintAlpha") else {})
    areas = {PLACED.get(a, a): a for a in ("taskbar", "taskbar_docked", "launcher", "sheets", "windows", "keyboard", "keys")}
    for place, area in areas.items():
        shared = {k: v for k, v in _adds(places.get(area)).items() if v != "auto"}
        for k, v in shared.items():
            put(f"{place}.{k}", v)
        for i, e in places.items():
            if i not in areas.values():
                for k, v in _adds(_dict(e).get(area)).items():
                    o = BY_PATH.get(f"{place}.{k}")
                    if o and v != shared.get(k, o.default):
                        put(o.path, v, i)
    for mid, e in _dict(old.pop("material_params", None)).items():
        for k, v in _dict(e).items():
            put(f"materials.{mid}.{k}", v)
    if mixes := _dict(old.pop("material_mixes", None)):
        put("mixes", {i: m | {"adds": {k: v for k, v in _dict(m.get("adds")).items() if v is not None}} for i, m in mixes.items() if isinstance(m, dict)})


def _mode(v):
    return {True: "on", False: "off"}.get(v) if isinstance(v, bool) else v if v in ("auto", "on", "off") else None


def _modules(old, put, module):
    """A module was on by `features`, or by its own `enabled` or `mode`; one had its options at the top."""
    mine, features = _dict(old.pop("modules", None)), _dict(old.pop("features", None))
    modes = {}
    by_id = lambda table: sorted(table.items(), key=lambda e: module(e[0]) == e[0])       # (its own id has the last word, after a former name's)
    for name, v in by_id(features):
        if mid := module(name):
            modes[mid] = _mode(v)
    for name, e in by_id(mine):
        mid = module(name) or name
        if isinstance(e, dict):
            modes[mid] = _mode(e.get("mode")) or _mode(e.get("enabled")) or modes.get(mid)
            for k, v in _dict(e.get("config")).items():
                put(f"modules.{mid}.config.{k}", v)
    for mid, m in modes.items():
        if m in ("on", "off"):
            put(f"modules.{mid}.mode", m)
    ours = {p.partition(".")[0] for p in BY_PATH}
    for k in [k for k, v in old.items() if isinstance(v, dict) and k not in ours and k not in ("screens", "materials", "displays", "osk") and module(k)]:
        for key, v in old.pop(k).items():
            put(f"modules.{module(k)}.config.{key}", v)


# ---------------------------------------------------------------- the saved looks
LOOKS = 5
_CARD = ("id", "name", "label", "x", "y", "w", "h", "main", "image", "bar", "colours")      # what an entry has beside its settings


def _docked_look(some, shared=None):
    """Format < 5 saved look: empty/default taskbar.docked values become "auto" ("as the bar"); real choices stay."""
    out = copy.deepcopy(_dict(some))
    if out.get("taskbar.docked.tint") == "":
        out["taskbar.docked.tint"] = "auto"
    if out.get("taskbar.docked.readable") is True and (shared is None or shared.get("taskbar.docked.readable") is not False):
        out["taskbar.docked.readable"] = "auto"
    return out


def look(p, base=lambda screen, fit: None):
    """A saved look with today's names: {name, format, layout: [{..., set: {setting: value}}], theme, lead, set}. A look
    from before a part was kept doesn't have it."""
    if not isinstance(p, dict) or p.get("format", 1) >= LOOKS:
        return p
    if p.get("format") in (3, 4):
        now = (lambda some: {k: v for path, was in _dict(some).items() for k, v in (_widget(path, was) if path in CLOCK else {path: was}).items()}) \
            if p.get("format") == 3 else lambda some: _dict(some)
        shared = _docked_look(now(p.get("set")))
        return copy.deepcopy(p) | {"format": LOOKS} | ({"set": shared} if "set" in p else {}) \
            | {"layout": [_dict(e) | ({"set": _docked_look(now(e["set"]), shared)} if "set" in _dict(e) else {}) for e in p.get("layout") or []]}
    out = {k: copy.deepcopy(p[k]) for k in ("name", "theme", "lead") if k in p} | {"format": LOOKS, "layout": []}
    whole = {k: _dict(v) for k, v in _dict(p.get("settings")).items()} | _dict(p.get("values"))
    given = {k: v for k, v in _flat({k: v for k, v in settings(whole).items() if k != "version"}) if k in BY_PATH or k.startswith("desk.")}
    given |= {k: v for k, v in _flat({"lights": _dict(p.get("lights")), "materials": _dict(p.get("material_params"))})}
    out["set"] = _docked_look(given)
    for e in p.get("layout") or []:
        e = _dict(e)
        now = {k: copy.deepcopy(e[k]) for k in _CARD if k in e}
        worn = {f"{place}.material": v for place, v in _worn(e.get("materials")).items()}
        # (the colours were always all of them, and so were the places' choices: what isn't said is as it comes)
        picked = _dict(e.get("overrides"))
        worn |= {o.path: picked.get(o.key, o.default) for o in BY_PATH.values() if o.store == "colours"}
        if isinstance(e.get("places"), dict):
            adds = {f"{PLACED.get(a, a)}.{k}": v for a, m in e["places"].items() for k, v in _adds(m).items()}
            worn |= {f"{pl}.{k}": adds.get(f"{pl}.{k}", BY_PATH[f"{pl}.{k}"].default) for pl in PLACES for k in
                     ("tint", "amount", "frost", "readable", "outline") + (("material",) if PLACES[pl][2] is None and pl != "taskbar.docked" else ())
                     if f"{pl}.{k}" in BY_PATH}
        if "size" in e:
            b = 1 if e["size"] is None else base(e.get("id"), given.get("ui.fit", True))
            size = given.get("ui.size") if e["size"] is None else round(e["size"] / b, 4) if b else None
            worn |= {"ui.size": size} if size else {}
        now["set"] = _docked_look(worn, out["set"])
        out["layout"].append(now)
    return out


def _flat(data, at=""):
    for k, v in data.items():
        path = f"{at}.{k}" if at else str(k)
        if isinstance(v, dict) and path not in BY_PATH:
            yield from _flat(v, path)
        else:
            yield path, v


# ---------------------------------------------------------------- what this computer has to say for it
FORMER = {"gamepad": "gamekeeper"}       # what a module was called then


def machine():
    """(main, base, module) for settings() and look(), asked for only where they matter."""
    from .. import displays, modules, util
    probe = functools.cache(displays.probe)

    def base(screen, fit):
        if not fit:
            return displays.text_scale()
        for f in util.STATE.glob("palette-*.json"):         # (a screen that isn't plugged in left its own)
            p = _dict(util.load_json(f))
            if _dict(p.get("_display")).get("id") == screen and p.get("_standard"):
                return p["_standard"]
        return next((displays.standard(d) for d in probe() if d.id == screen), None)
    return (lambda: next((d.id for d in probe() if d.primary), ""), base,
            lambda name: getattr(modules.get(FORMER.get(name, name)), "id", None))
