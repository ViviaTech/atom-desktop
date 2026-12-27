"""The Atom Bar (docs/taskbar/README.md): Atom's own panel container (plasmoids/com.viviatech.bar, qml/AtomBar),
which replaces KDE's org.kde.panel container on Atom's bars. Its Python side:

- templates: a bar's islands with widget PLUGIN names (a button's says which: atom/buttons.py named()) ({"zones": {"start": [{"id", "widgets": [plugin...],
  "props"}], "center": [...], "end": [...]}, "stash": [plugin...]}); `default_template()` is today's bar
  (launcher | pins ... meters | status | clock, the shell's host in the stash);
- bars: `bars()` lists every panel on a present screen (Atom's and KDE's), `create()` makes an Atom bar from a
  template, `apply()` re-lays one (widgets it has are reused, missing ones added, unnamed ones stashed, never
  removed), `set_style()` picks its style, `window()` changes Plasma's window settings through the bar's
  PanelBridge (Bus topic `atombar`, op "set");
- screens: `ensure()` (reconcile, on every screen change) gives a new screen a bar like the main screen's, once
  Atom's bars are in charge (the main screen's bar is one); `layout_template()` is Plasma's "Add Panel" entry
  "Atom Taskbar" (`rice.py install` writes it); `checks()` are the doctor's;
- the colours the bar styles need that QML can't work out itself (they need OKLCh): each screen palette's `_bar`.

Plasma owns the window settings and Atom writes them only through Plasma's scripting API (the bar's bridge does);
the container config (Layout, AppletOrder, Style, StyleOptions) is written by scripting too: the running container
takes it live (docs/taskbar/PLASMA.md). Nothing here runs plasmashell scripts at import."""
import json
import os
import time
from pathlib import Path

from . import addons, buttons, changes, options, palette, util
mix = palette.mix_srgb       # (the bar's colours have always blended in sRGB)

CONTAINER = "com.viviatech.bar"
TOPIC = "atombar"                       # the bars' Bus topic (qml/AtomBar/Bar.qml command())
HEALTH = "atombar:"                     # + containment id: each running bar's own Bus state (Bar.qml postHealth())
REGISTRY = util.STATE / "bars.json"     # what Atom did to the bars (_registry())
TEMPLATE_ID = "com.viviatech.bar.taskbar"
TEMPLATES = Path.home() / ".local/share/plasma/layout-templates"
ZONES = ("start", "center", "end")
REHOME_AFTER = 1.0                      # s after convert() removes the old panel: Bar.qml op "rehome"
EDGES = ("bottom", "top", "left", "right")


def deep(c, top):
    """An accent as a jewel tone: no lighter than `top`, with enough colour to glow (greys stay grey)."""
    L, C, H = palette.to_oklch(c)
    return palette.oklch(min(L, top), max(C, 0.11) if C >= 0.03 else C, H)


def colors(p):
    """A screen palette's `_bar`: the launcher jewel's gradient (primary to tertiary as jewel tones) and its edge
    (the values Atom gave Panel Colorizer's launcher island before 2.0)."""
    pri = p["primary"]
    ter = p.get("tertiary", pri)
    return {"jewelA": deep(pri, 0.56), "jewelB": deep(ter, 0.48), "jewelEdge": mix(pri, "#ffffff", 0.25)}


# ---- styles ----

def style_ids():
    return [t.key for t in addons.things("style")]


def _style_options(sid):
    """What a style has to set, {name: Option}: each bar keeps its own."""
    t = addons.thing("style", sid)
    return {o.path: o for o in t.options} if t else {}


# Plasma's own values for the window settings a style may bring
WINDOW_PLAIN = {"floating": False, "floatingApplets": False, "lengthMode": "fill", "alignment": "center",
                "hiding": "none", "opacity": "adaptive"}


def style_panel(sid):
    """The Plasma window settings a style brings when it's picked (its `window`)."""
    t = addons.thing("style", sid)
    return t["window"] if t else {}


def style_window(old, new):
    """What a change of style sets on the bar's window: the new one's settings, and Plasma's own back for those only
    the old one had set."""
    return {**{k: WINDOW_PLAIN[k] for k in style_panel(old) if k in WINDOW_PLAIN}, **style_panel(new)}


# ---- templates ----

def default_template(cfg=None):
    """Today's bar as a template: the launcher (the jewel) and Glimpse's pins at the start; the meters (the modules'
    that have one, then the system rings), the status island (status, tiling when on, power) and the clock at the end.
    A module of Atom's that's off hides its meter itself, live; an added one that's off has none, nor has one left on auto on a
    machine without what it needs (its widget can't tell), until it's turned on (add_meters()).
    (No shell's host: an Atom bar asks for the shell's surfaces itself.)"""
    from . import caps, modules, panel
    cfg = util.settings() if cfg is None else cfg
    status = [panel.STATUS] + ([panel.TILING] if caps.feature("tiling", cfg) else []) + ["com.viviatech.session"]
    lacking = {m.widget for m in modules.discover() if not modules.is_enabled(m, cfg) and (not m.own or modules.mode(m, cfg) == "auto")}
    meters = [x for x in panel.meter_plasmoids(cfg, include_disabled=True) if x not in lacking] + ["com.viviatech.sysstats"]
    return {"version": 1, "zones": {
        "start": [{"id": "launcher", "widgets": [panel.LAUNCHER], "props": {"role": "jewel"}},
                  {"id": "pins", "widgets": [panel.TASKS], "props": {}}],
        "center": [],
        "end": [{"id": "meters", "widgets": meters, "props": {}},
                {"id": "status", "widgets": status, "props": {}},
                {"id": "clock", "widgets": [panel.CLOCK], "props": {}}]},
        "stash": []}


def arrangements(cfg=None):
    """Ways to lay a bar's widgets out, for the Customize page and `rice.py bar layout`: [{id, name, line, template,
    style}]. Atom's own, then what the bar styles bring (their `layouts`; id "<style>/<id>", style set)."""
    from . import panel
    t = default_template(cfg)
    launcher, pins = t["zones"]["start"]
    meters, status, clock = t["zones"]["end"]
    quick = {"id": "status", "widgets": [panel.QUICK] + status["widgets"][1:], "props": {}}
    def of(start, center, end):
        return {"version": 1, "zones": {"start": start, "center": center, "end": end}, "stash": []}
    out = [{"id": "atom", "name": "Atom's", "line": "The launcher and your apps, then the meters, the status and the clock",
            "template": t},
           {"id": "centred", "name": "Centred", "line": "Your apps in the middle, everything else at the ends",
            "template": of([launcher], [pins], [meters, status, clock])},
           {"id": "quiet", "name": "Quiet", "line": "No meters and no app icons: the launcher, your apps, quick settings and the clock",
            "template": of([launcher, pins], [], [quick, clock])}]
    for a in out:
        a["style"] = ""
    for t in addons.things("style"):
        for d in t["layouts"]:
            own = {"version": 1, "zones": {z: d["zones"].get(z, []) for z in ZONES}, "stash": []}
            out.append({"id": f"{t.key}/{d['id']}", "name": d["name"], "line": d["line"], "template": own, "style": t.key})
    return out


def check_template(t):
    """A template's problems as sentences ([] = fine)."""
    bad = []
    if not isinstance(t, dict) or not isinstance(t.get("zones"), dict):
        return ["a template is {\"zones\": {\"start\": [...], \"center\": [...], \"end\": [...]}, \"stash\": [...]}"]
    ids = set()
    for z, islands in t["zones"].items():
        if z not in ZONES:
            bad.append(f"no zone {z!r} (zones: {', '.join(ZONES)})")
            continue
        if not isinstance(islands, list):
            bad.append(f"zone {z} isn't a list of islands")
            continue
        for isl in islands:
            if not isinstance(isl, dict) or not isl.get("id") or not isinstance(isl.get("widgets"), list) \
                    or not all(isinstance(w, str) and w for w in isl["widgets"]):
                bad.append(f"an island in {z} needs an id and a list of widget plugin names: {isl!r}")
                continue
            if isl["id"] in ids:
                bad.append(f"two islands are called {isl['id']!r}")
            ids.add(isl["id"])
            if not isinstance(isl.get("props", {}), dict):
                bad.append(f"island {isl['id']}'s props aren't an object")
    if not isinstance(t.get("stash", []), list) or not all(isinstance(w, str) and w for w in t.get("stash", [])):
        bad.append("the stash is a list of widget plugin names")
    return bad


def template_of(bar):
    """A bar from bars() as a template (its layout with plugin names); None when it has no layout yet."""
    try:
        layout = json.loads(bar.get("layout") or "")
    except ValueError:
        return None
    if not isinstance(layout, dict) or not isinstance(layout.get("zones"), dict):
        return None
    types = {w["id"]: buttons.named(w["type"], w.get("button")) for w in bar.get("widgets", [])}
    name = lambda i: types.get(i, f"?{i}")
    return {"version": layout.get("version", 1),
            "zones": {z: [{"id": isl.get("id"), "widgets": [name(i) for i in isl.get("items", [])],
                           "props": isl.get("props") or {}} for isl in layout["zones"].get(z, [])] for z in ZONES},
            "stash": [name(i) for i in layout.get("stash", [])]}


# ---- bars (plasmashell scripting; tests run the scripts' text, not plasmashell) ----

def _shell(js):
    from .panel import shell
    return shell(js)


def layout_script(template, *, create=None, bar_id=None, style=None, window=None, config=None):
    """The plasmashell script laying out a bar (atom/js/atombar-layout.js): a new Glimpse copies the main screen's
    pins, as bars-configure.js gives KDE's bars; `config` = {plugin: {"Group/Sub": {key: value}}} for new widgets (or a list of
    those, one for each of that kind)."""
    from .panel import TASKS
    return util.script("atombar-layout", container=CONTAINER, template=template, create=create, id=bar_id,
                       style=style, window=(style_panel(style) if create is not None and style else {}) | (window or {}),
                       config=config or {}, tasks=TASKS, button=buttons.WIDGET)


def bars():
    """Every panel on a present screen: [{id, kind "atom"|"kde", type, screen, geometry, location, height,
    widgets: [{id, type, button?}], order, and for Atom bars layout, style, styleOptions (their config, as text) and
    window (Plasma's settings of it)}]."""
    return sorted(json.loads(_shell(util.script("atombar-list", container=CONTAINER, button=buttons.WIDGET)) or "[]"), key=lambda b: b["id"])


def firsts(listed):
    """The taskbar of each screen: its first Atom bar (atom/barkeep.py)."""
    from . import barkeep
    return barkeep.firsts(listed)


def create(screen, location="bottom", height=None, template=None, style="islands", cfg=None, window=None, config=None):
    """A new Atom bar on Plasma screen number `screen` at `location`, laid out from `template` (default: today's
    bar), with `window`, Plasma's settings of it beside what the style brings, and `config`, its widgets' own. Returns {id, widgets, stashed}
    or {error}."""
    if location not in EDGES:
        raise ValueError(f"an edge is one of {', '.join(EDGES)}")
    t = template if template is not None else default_template(cfg)
    if bad := check_template(t):
        raise ValueError("; ".join(bad))
    js = layout_script(t, create={"screen": int(screen), "location": location, "height": height}, style=style, window=window, config=config)
    r = json.loads(_shell(js) or "{}")
    if "error" not in r:
        settle_screen(r["id"], r.pop("born", None), int(screen))
    return r


def apply(bar_id, template, style=None, config=None):
    """Re-lays Atom bar `bar_id` from `template` (its own widgets reused, missing ones added, with their settings in `config`; widgets
    the template doesn't name stashed). Returns {id, widgets, stashed} or {error}."""
    if bad := check_template(template):
        raise ValueError("; ".join(bad))
    return json.loads(_shell(layout_script(template, bar_id=int(bar_id), style=style, config=config)) or "{}")


# ---- how a bar looks: what a saved look keeps of it, and one bar's look on another ----

# Plasma's settings that belong to a bar's looks (its size stays with its screen)
LOOK_WINDOW = ("location", "alignment", "lengthMode", "hiding", "opacity", "floating", "floatingApplets", "focusShortcut")


def _along(b):
    """The screen's length along bar `b`'s edge (px), or 0 when the screen's geometry isn't known."""
    g = b.get("geometry")
    if not g or len(g) < 4:
        return 0
    loc = b.get("location") or (b.get("window") or {}).get("location")
    return max(0, int(g[3] if loc in ("left", "right") else g[2]))


def look(b):
    """How Atom bar `b` (from bars()) looks: {"style", "options", "window"}, and for a bar with a length of its own
    "share", its shortest and longest as parts of the screen's edge (screens differ)."""
    win = {k: v for k, v in (b.get("window") or {}).items() if k in LOOK_WINDOW}
    try:
        opts = json.loads(b.get("styleOptions") or "{}")
    except ValueError:
        opts = {}
    out = {"style": b.get("style") or "islands", "options": opts if isinstance(opts, dict) else {}, "window": win}
    w, n = b.get("window") or {}, _along(b)
    if win.get("lengthMode") == "custom" and n > 0 and (w.get("minimumLength") or w.get("maximumLength")):
        out["share"] = [round(int(w.get(k) or 0) / n, 3) for k in ("minimumLength", "maximumLength")]
    return out


def looks(ss, listed=None):
    """{display id: look()} of the taskbars on screens `ss`."""
    atom = firsts(bars() if listed is None else listed)
    by = {b["screen"]: b for b in atom}
    out = {}
    for s in ss:
        b = by.get(s.get("screen"))
        if b is None and s.get("screen") is None and s.get("x") is not None and s.get("y") is not None:
            b = next((x for x in atom if x.get("geometry") and len(x["geometry"]) >= 2
                      and abs(x["geometry"][0] - s["x"]) <= 3 and abs(x["geometry"][1] - s["y"]) <= 3), None)
        if b is not None:
            out[s["id"]] = look(b)
    return out


def _same_window(a, b):
    """Compare two look window dicts; a look saved before focusShortcut existed leaves it alone."""
    aw, bw = dict(a or {}), dict(b or {})
    if "focusShortcut" not in aw and "focusShortcut" in bw:
        bw.pop("focusShortcut")
    elif "focusShortcut" not in bw and aw.get("focusShortcut") == "":
        aw.pop("focusShortcut")
    return aw == bw


def same_look(a, b):
    """Do two look()s say the same? (Options at their default count as left out.)"""
    defaults = {k: o.default for k, o in _style_options(a.get("style")).items()}
    full = lambda x: {**defaults, **{k: v for k, v in (x.get("options") or {}).items() if k in defaults}}
    return (a.get("style") == b.get("style") and full(a) == full(b) and _same_window(a.get("window"), b.get("window"))
            and all(abs(x - y) < 0.01 for x, y in zip(a.get("share") or [], b.get("share") or [])))


def wear(b, want, extra=None):
    """Look `want` (look()) on Atom bar `b` (from bars()); its widgets and its size stay (unless `extra` names more
    window settings to send in the same call). Returns whether anything changed. A style that isn't there any more:
    nothing of the look does."""
    win, changed = {}, False
    if want.get("style") in style_ids() and not same_look(want, look(b)):
        set_config([b["id"]], {"Style": want["style"], "StyleOptions": json.dumps(want.get("options") or {})})
        cur_win = b.get("window") or {}
        win = {k: v for k, v in (want.get("window") or {}).items()
               if k in LOOK_WINDOW and ((cur_win.get(k) or "") if k == "focusShortcut" else cur_win.get(k)) != v}
        if want.get("share") and not (extra and "maximumLength" in extra):
            loc = win.get("location", b.get("location") or (b.get("window") or {}).get("location"))
            if (n := _along(dict(b, location=loc))) > 0:
                lo, hi = (round(x * n) for x in want["share"])
                if hi > 0:
                    win.update(minimumLength=max(0, lo), maximumLength=hi, length=hi)
        changed = True
    if extra:
        win.update(extra)
    if win:
        window(b["id"], win)
        changed = True
    return changed


def _copy_settings(source, copied_bars, every=False):
    """Copy the source screen's per-screen `taskbar.*` settings (material, modifiers, docked, widgets) to the copied
    bars' screens, inside the caller's undo step (no second step)."""
    from . import screens
    from .options import effects
    ss = screens.screens()
    by = {s["screen"]: s["id"] for s in ss}
    src = by.get(source["screen"])
    dst = list(dict.fromkeys(by[b["screen"]] for b in copied_bars if b["screen"] in by and by[b["screen"]] != src))
    if not src or not dst:
        return []
    vals = {o.path: options.get(o.path, src) for o in options.every() if o.whose != options.ALL and o.path.startswith("taskbar.")}
    to_all = every and ({src, *dst} >= {s["id"] for s in ss})
    with util.locked():
        d = options.Draft()
        d.want(vals, None if to_all else dst)
        changed = d.write()
    return effects.run(changed)


def copy(source, targets, every=False):
    """Atom bar `source` on the Atom bars `targets` (all from bars()): its islands, its look, its style's options, and
    the source screen's taskbar material and taskbar settings; each keeps its own size, and the widgets it had that the
    source hasn't go to its stash. A backup first. Returns {"copied": [ids], "backup": folder, "errors": [...]}"""
    t = template_of(source)
    if t is None:
        raise ValueError(f"bar {source['id']} has no layout yet")
    t["stash"] = []                     # (what a bar keeps in reserve is its own)
    where, done, copied, errors = str(backup()), [], [], []
    for b in targets:
        r = apply(b["id"], t)
        if "error" in r:
            errors.append(f"bar {b['id']}: {r['error']}")
            continue
        wear(b, look(source))
        done.append(b["id"])
        copied.append(b)
    if copied:
        errors += _copy_settings(source, copied, every=every and not errors)
    util.log("bar %s copied to %s (backup %s)", source["id"], done, where)
    return {"copied": done, "backup": where, "errors": errors}


def page():
    """What a page shows of the taskbars: {screens: {name: {bar, bars, widgets, ...look()}}, more: {a second one's id: the same, `on` its
    screen's name}, kde: [{bar, on}] KDE's own panels}. No plasmashell to ask: no screens."""
    from . import screens
    try:
        listed = bars()
    except Exception as e:
        util.log("the Customize page's taskbars: %s: %s", type(e).__name__, e)
        listed = []
    out, more, kde = {}, {}, []
    for s in screens.screens() if listed else []:
        mine = [b for b in listed if b["kind"] == "atom" and b["screen"] == s["screen"]]
        for b in mine:
            t = template_of(b) or {"zones": {}}
            said = dict(look(b), bar=b["id"], bars=len(mine), widgets=[w for z in ZONES for isl in t["zones"].get(z, []) for w in isl["widgets"]])
            if b is mine[0]:
                out[s["name"]] = said
            else:
                more[str(b["id"])] = dict(said, on=s["name"])
        kde += [{"bar": b["id"], "on": s["name"]} for b in listed if b["kind"] == "kde" and b["screen"] == s["screen"]]
    return {"screens": out, "more": more, "kde": kde}


def add_meters(plugins):
    """Meter widgets `plugins` (a module turned on) onto every screen's taskbar lacking them: into the island holding the
    system rings, ahead of them, else a new "meters" island at the start of the end zone. A widget the user put in
    the stash counts as there. Returns the ids of the bars changed."""
    changed = []
    for b in firsts(bars()):
        t = template_of(b)
        if not t or any(w.startswith("?") for z in ZONES for isl in t["zones"][z] for w in isl["widgets"]):
            continue
        have = {w for z in ZONES for isl in t["zones"][z] for w in isl["widgets"]} | set(t["stash"])
        need = [p for p in plugins if p not in have]
        if not need:
            continue
        isl = next((i for z in ZONES for i in t["zones"][z] if "com.viviatech.sysstats" in i["widgets"]), None)
        if isl:
            at = isl["widgets"].index("com.viviatech.sysstats")
            isl["widgets"][at:at] = need
        else:
            t["zones"]["end"].insert(0, {"id": "meters", "widgets": need, "props": {}})
        if "error" not in apply(b["id"], t):
            changed.append(b["id"])
    return changed


def drop(names):
    """The widgets `names` (as templates have them) are on no panel any more. The ids of the panels that had one."""
    return json.loads(_shell(util.script("atombar-drop", names=list(names), button=buttons.WIDGET)) or "[]")


def set_config(ids, values):
    """Writes container config keys (Layout, Style, StyleOptions as text) on Atom bars `ids` ([] = all); returns
    the ids written."""
    return json.loads(_shell(util.script("atombar-config", container=CONTAINER, ids=[int(i) for i in ids],
                                         values=values)) or "[]")


def _clean_options(style, raw):
    """Style options `raw` (JSON text) trimmed to the keys and values valid for `style`, or None when nothing needed cleaning."""
    if not raw:
        return None
    try:
        old = json.loads(raw)
    except ValueError:
        return {}
    if not isinstance(old, dict) or not old:
        return None
    allowed = _style_options(style)
    kept = {k: v for k, v in old.items() if k in allowed and allowed[k].kind.near(v) is not None}
    return kept if kept != old else None


def set_style(ids, style, options=None):
    """Bar style `style` (and its options, an object) on Atom bars `ids` ([] = all), with the window settings it brings
    where it's a change; returns the ids written."""
    if style not in style_ids():
        from . import materials
        raise ValueError(f"no bar style or material {style!r} (bar styles: {', '.join(style_ids())}; "
                         f"taskbar materials: {', '.join(materials.ids())})")
    values = {"Style": style}
    if options is not None:
        values["StyleOptions"] = json.dumps(options)
    atom = {b["id"]: b for b in bars() if b["kind"] == "atom"}
    was = {i: b.get("style") or "islands" for i, b in atom.items()}
    target_ids = ids or list(atom)
    stale = {} if options is not None else {i: clean for i in target_ids if i in atom and (clean := _clean_options(style, atom[i].get("styleOptions"))) is not None}
    if stale:
        done = []
        for i in target_ids:
            v = values | ({"StyleOptions": json.dumps(stale[i])} if i in stale else {})
            done += set_config([i], v)
    else:
        done = set_config(ids, values)
    for i in done:
        if was.get(i, style) != style and (win := style_window(was[i], style)):
            window(i, win)
    return done


def post(command, topic=TOPIC):
    """Sends one command to the bars over the Bus (topic `atombar`, qml/AtomBar/Bar.qml command(); or another `topic`):
    {bar: id | "all", op, ...}. Fire and forget: the bars log what they did under Shell.debug."""
    import dbus
    bus = dbus.Interface(dbus.SessionBus().get_object("org.kde.plasmashell", "/Atom", introspect=False),
                         "org.viviatech.Atom")
    bus.Post(topic, json.dumps(command), timeout=10)


def window(bar, values):
    """Plasma's window settings of bar `bar` (an id or "all") through its PanelBridge (qml/AtomBar/bridge.js
    names the values: location, alignment, lengthMode, offset, length, minimumLength, maximumLength, thickness,
    hiding, opacity, floating, floatingApplets, screen (a name), focusShortcut)."""
    post({"bar": bar if bar == "all" else int(bar), "op": "set", "values": values})


# ---- screens: a bar for each, the "Add Panel" template, the doctor's checks ----

def _registry():
    """made: {display id: the bar Atom made for it}; declined: the displays whose bar the user deleted; sizes:
    {bar: the thickness Atom gave it last} (a bar with another one was resized by hand); chosen: the displays a size was
    chosen for since the last look (take_size()); seen: every panel's id at the last look."""
    r = util.load_own(REGISTRY, {})
    return {"made": dict(r.get("made") or {}), "declined": list(r.get("declined") or []),
            "sizes": dict(r.get("sizes") or {}), "chosen": list(r.get("chosen") or []), "seen": list(r.get("seen") or [])}


def _save_registry(reg):
    util.save_json(REGISTRY, reg)


def take_size(ids):
    """A size was chosen for the displays `ids` ("*": every one that has none of its own): at the next look their bars
    take it, one resized by hand too."""
    reg = _registry()
    reg["chosen"] = sorted({*reg["chosen"], *ids})
    _save_registry(reg)


def _replaced(ids, seen):
    """Was Plasma's layout swapped for another one (reset, or put back from a backup) since the panels `seen`? Plasma
    numbers new panels upwards, so a panel nobody saw with a lower id than one they did comes from another layout."""
    return bool(seen) and any(i not in seen and i < max(seen) for i in ids)


def ensure(ss, cfg=None):
    """Bars for screens `ss` (screens.screens()). Every Atom bar on a present screen takes its screen's thickness,
    unless it was resized by hand (it follows again back at its screen's own size, or once a size is chosen for the
    screen: take_size()). One of Atom's bars from before
    2.0 (KDE's panel with Panel Colorizer) on a present screen is converted (convert(), the main screen's first, the
    others in its style). A screen with no bar gets one like the main screen's (its islands, style and style options;
    today's bar when the main screen has none), unless the setting displays.new says nothing or that display's bar was
    deleted (a bar Atom made whose containment is gone: the user removed it, Plasma keeps unplugged screens' panels).
    A deletion counts until the display has an Atom bar again, and not at all when the whole layout was replaced.
    KDE's other panels are the user's own: left alone. Returns the new bars' ids (converted ones too)."""
    from .panel import bar_thickness
    cfg = util.settings() if cfg is None else cfg
    heights = {str(s["screen"]): bar_thickness(s) for s in ss}
    reg = _registry()
    before = json.dumps(reg)
    ask = lambda: json.loads(_shell(util.script("atombar-ensure", container=CONTAINER, heights=heights,
                                                sizes=reg["sizes"], colorizer=COLORIZER)) or "{}")
    found = ask()
    shared = options.get("ui.size", cfg=cfg)
    chosen = {s["screen"] for s in ss if s["id"] in reg["chosen"] or "*" in reg["chosen"] and options.get("ui.size", s["id"], cfg) == shared}
    if byhand := [p["id"] for p in found.get("panels", []) if p["screen"] in chosen and p["type"] == CONTAINER and "follows" not in p]:
        reg["sizes"] = {k: v for k, v in reg["sizes"].items() if int(k) not in byhand}
        found = ask()
    reg["chosen"] = []
    made, main = [], None
    # Atom's bars from before (KDE's panel + Panel Colorizer, which Atom no longer drives): they switch, the main
    # screen's first (a backup first, as for every conversion)
    old = sorted([p for p in found.get("panels", []) if p.get("colorizer")], key=lambda p: p["screen"] != 0)
    for p in old:
        main = next((b for b in bars() if b["kind"] == "atom" and b["screen"] == 0), {})
        r = convert(p["id"], style=main.get("style") or "islands")
        if "error" in r:
            util.warn("bar %s stays KDE's panel: %s", p["id"], r["error"])
            continue
        if main.get("styleOptions"):
            set_config([r["id"]], {"StyleOptions": main["styleOptions"]})
        util.log("bar: panel %s on screen %s switched to Atom bar %s", p["id"], p["screen"], r["id"])
        made.append(r["id"])
    if made:
        found = ask()            # (the converted bars, at their screens' thickness)
    panels = found.get("panels", [])
    ids = {p["id"] for p in panels}
    taken = {p["screen"] for p in panels}
    if panels and _replaced(ids, reg["seen"]):
        reg = {"made": {}, "declined": [], "sizes": {}, "chosen": [], "seen": []}
    for did, cid in list(reg["made"].items()):         # (bars Atom made that are gone: the user deleted them)
        if cid not in ids:
            del reg["made"][did]
            if did not in reg["declined"]:
                reg["declined"].append(did)
    atom_on = {p["screen"]: p["id"] for p in panels if p["type"] == CONTAINER}
    for s in ss:                                       # (a deleted bar's display with an Atom bar again)
        if s["id"] in reg["declined"] and s["screen"] in atom_on:
            reg["declined"].remove(s["id"])
            reg["made"][s["id"]] = atom_on[s["screen"]]
    reg["sizes"] = {k: v for k, v in reg["sizes"].items() if int(k) in ids}
    reg["sizes"].update({str(p["id"]): p["follows"] for p in panels if "follows" in p})
    want = [s for s in ss if s["screen"] not in taken and s["id"] not in reg["declined"]]
    if want and options.get("displays.new", cfg=cfg) != "none":
        main = next((b for b in bars() if b["kind"] == "atom" and b["screen"] == 0), None)
        t = (template_of(main) if main else None) or default_template(cfg)
        style = (main or {}).get("style") or "islands"
        for s in want:
            r = json.loads(_shell(layout_script(t, create={"screen": s["screen"], "location": "bottom",
                                                           "height": bar_thickness(s)}, style=style)) or "{}")
            if "error" in r:
                util.warn("bar for %s: %s", s["name"], r["error"])
                continue
            if main and main.get("styleOptions"):
                set_config([r["id"]], {"StyleOptions": main["styleOptions"]})
            settle_screen(r["id"], r.get("born"), s["screen"])
            reg["made"][s["id"]] = r["id"]
            reg["sizes"][str(r["id"])] = bar_thickness(s)
            ids.add(r["id"])
            made.append(r["id"])
    if ids:                             # (none at all: plasmashell is still loading, or the user wants none)
        reg["seen"] = sorted(ids)
    if json.dumps(reg) != before:
        _save_registry(reg)
    return made


# ---- a new install: Atom's bar in the place of KDE's panel (atom/first.py) ----

LAYOUT = "contents/layouts/org.kde.plasma.desktop-layout.js"      # in a look-and-feel package
# what Plasma's own widgets write into their settings without being asked
INTERNAL = ["PreloadWeight", "popupHeight", "popupWidth", "fontWeight", "SystrayContainmentId", "favoritesPortedToKAstats", "ConfigDialog",
            "CurrentPreset", "UserBackgroundHints", "Shortcuts",
            # (the system tray is a containment of its own)
            "activityId", "formfactor", "immutability", "lastScreen", "location", "plugin", "wallpaperplugin", "Applets",
            "extraItems", "knownItems"]
# the panel settings a layout script may set, and what a new panel has (null: any)
USUAL = {"location": "bottom", "height": None, "hiding": "none", "floating": True, "lengthMode": "fill", "alignment": None,
         "offset": None, "minimumLength": None, "maximumLength": None}


def _data_dirs():
    return [Path.home() / ".local/share", *(Path(p) for p in (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":") if p)]


def kde_panels():
    """KDE's panels on present screens: [{id, screen, location, asLaidOut, differs, launchers}]. asLaidOut: exactly as one of the
    installed look-and-feel packages (Plasma's, the distribution's) lays its panel out, so nobody changed it."""
    layouts = {f.parent.parent.parent.name: util.text(f) for d in reversed(_data_dirs()) for f in d.glob(f"plasma/look-and-feel/*/{LAYOUT}")}
    layouts.pop("com.viviatech.rice", None)     # (Atom's own lays out Atom's bar)
    templates = {f.parent.parent.name: util.text(f) for d in reversed(_data_dirs())
                 for f in d.glob("plasma/layout-templates/*/contents/layout.js")}
    return json.loads(_shell(util.script("panels-as-laid-out", layouts=sorted(set(layouts.values())), templates=templates,
                                         internal=INTERNAL, usual=USUAL)) or "[]")


def _panel_settings(panel_id, where):
    """KDE's panel in Plasma's files as backup() copied them to `where`: {groups, view} (atom/changes.py panel())."""
    from . import kde
    under = ("Containments", str(panel_id))
    groups = kde.kde_read(where / "plasma-org.kde.plasma.desktop-appletsrc")
    view = kde.kde_read(where / "plasmashellrc")
    return {"id": int(panel_id), "groups": {"][".join(g): ks for g, ks in groups.items() if g[:2] == under},
            "view": {"][".join(g): ks for g, ks in view.items() if g[:2] == ("PlasmaViews", f"Panel {panel_id}")}}


def take_over(panel, s, cfg=None):
    """Atom's bar in the place of KDE's panel `panel` (from kde_panels(); callers ask when it isn't as laid out) on
    screen `s`: a backup, the panel's settings on record (what an uninstall puts back), a new bar from today's
    template with the panel's pinned apps, then the panel goes. Returns the new bar's id; ValueError says why not."""
    from .panel import TASKS, bar_thickness
    where = backup()
    changes.panel(s["screen"], _panel_settings(panel["id"], where))
    pins = {TASKS: {"General": {"launchers": panel["launchers"].split(",")}}} if panel.get("launchers") else {}
    r = json.loads(_shell(layout_script(default_template(cfg), create={"screen": s["screen"], "location": "bottom",
                                                                       "height": bar_thickness(s)}, style="islands", config=pins)) or "{}")
    if "error" in r:
        raise ValueError(r["error"])
    if not _wait(lambda: health(r["id"]) is not None, SETTLE_WAIT):
        _shell(f"var p = panelById({int(r['id'])}); if (p) p.remove(); print('ok')")
        raise ValueError("Atom's taskbar didn't start (journalctl --user -u plasma-plasmashell says why)")
    reg = _registry()
    reg["made"][s["id"]] = r["id"]
    reg["sizes"][str(r["id"])] = bar_thickness(s)
    _save_registry(reg)
    remove_panel(panel["id"], r["id"])
    settle_screen(r["id"], r.get("born"), s["screen"])
    return r["id"]


def remove_panel(old, new):
    """KDE's panel `old` goes, and Atom's bar `new` gets the room it kept free: Plasma lets only the thickest normal
    panel on a screen edge reserve its space; the two tied and the old one had it, and nothing looks again once it's
    gone (shellcorona.cpp shouldPanelReserveSpace, PLASMA.md): a change of visibility makes the new bar look."""
    _shell(f"var p = panelById({int(old)}); if (p) p.remove(); print('ok')")
    gone = _wait(lambda: _shell(f"print(panelById({int(old)}) ? 'here' : 'gone')").strip() == "gone", 20)
    _shell(f"var p = panelById({int(new)}); if (p && p.hiding == 'none') {{ p.hiding = 'windowsgobelow'; "
           f"p.hiding = 'none' }} print('ok')")
    return gone


def layout_template(cfg=None):
    """Plasma's "Add Panel" entry for an Atom bar: {relative path: text} of a layout template package (its
    layout.js = atom/js/atombar-layout.js with today's template; Plasma picks the screen and a free edge)."""
    meta = {"KPackageStructure": "Plasma/LayoutTemplate",
            "KPlugin": {"Authors": [{"Name": "ViVia Technologies"}], "Category": "",
                        "Description": "Atom's taskbar: the launcher, pinned apps, meters, status and clock as islands",
                        "EnabledByDefault": True, "Id": TEMPLATE_ID, "License": "GPL-3.0-or-later",
                        "Name": "Atom Taskbar", "Website": "https://viviatechnologies.com/atom/"},
            "X-Plasma-ContainmentCategories": ["panel"], "X-Plasma-Shell": "plasmashell"}
    js = ("// Atom Taskbar (written by `atom install` from atom/bar.py: edits here are replaced)\n"
          + layout_script(default_template(cfg), create={}, style="islands"))
    return {"metadata.json": json.dumps(meta, indent=4) + "\n", "contents/layout.js": js}


def health(bar_id):
    """A running bar's own report on the Bus ({style, wanted, failed, gone, islands}), None when it isn't running."""
    r = util.run("qdbus6", "org.kde.plasmashell", "/Atom", "org.viviatech.Atom.Peek", HEALTH + str(bar_id), quiet=True)
    try:
        return json.loads(r.stdout) if r is not None and r.stdout.strip() else None
    except ValueError:
        return None


def checks(ss=None):
    """The doctor's: [(ok, what, fix)]. Every present screen has a bar (unless new screens get none, or its bar was
    deleted on purpose); every Atom bar runs, in the style it asks for. KDE's panels are fine (kept on purpose,
    or not converted yet)."""
    from . import displays, screens
    from .addons import store
    try:
        listed = bars()
    except Exception as e:                   # (no plasmashell: the doctor says so elsewhere)
        return [(False, f"bars: can't list them ({type(e).__name__})", "is plasmashell running?")]
    ss = screens.screens() if ss is None else ss
    out = []
    atom = [b for b in listed if b["kind"] == "atom"]
    kinds = f"{len(atom)} Atom, {len(listed) - len(atom)} KDE's"
    if any(b["screen"] == 0 for b in listed) and not any(b["screen"] == 0 for b in atom):
        kinds += " (the main screen's is KDE's: `atom bar convert --yes`, then `atom bar layout default`, makes it Atom's)"
    out.append((True, f"bars: {kinds}", ""))
    reg, cfg = _registry(), util.settings()
    on = {b["screen"] for b in listed}
    for s in ss:
        if s["screen"] in on:
            continue
        meant = s["id"] in reg["declined"] or options.get("displays.new", cfg=cfg) == "none"
        out.append((meant, f"screen {s['name']} has no bar"
                    + (f" (on purpose; `atom bar new --screen {s['name']}` makes one)" if meant else ""),
                    "atom screens-changed (or Add Panel > Atom Taskbar)"))
    for b in atom:
        h = health(b["id"])
        if h is None and displays.asleep():
            out.append((True, f"Atom bar {b['id']}: not loaded yet, every screen is asleep (it loads when one wakes)", ""))
        elif h is None:
            out.append((False, f"Atom bar {b['id']} isn't running (its QML failed to load?)",
                        "journalctl --user -u plasma-plasmashell | grep -i atombar"))
        elif h.get("gone") and any(t.key == h.get("wanted") for a in store.added() for t in a.of("style")):
            out.append((True, f"Atom bar {b['id']}: the style {h['wanted']!r} is an add-on's that is off (islands till it's on)", ""))
        elif h.get("gone"):
            out.append((False, f"Atom bar {b['id']}: there's no style {h.get('wanted')!r} (using {h.get('style')})", f"atom bar style --bar {b['id']} islands"))
        elif h.get("failed"):
            out.append((False, f"Atom bar {b['id']}: the style {h.get('wanted')!r} didn't load (using {h.get('style')})",
                        f"atom bar style --bar {b['id']} islands"))
    return out


# ---- converting a KDE panel (atom/js/atombar-read.js, atombar-create.js) ----

SPACER = "org.kde.plasma.panelspacer"
# Dropped on conversion: Panel Colorizer (Atom's styles draw the islands now) and the shell's host (an Atom bar asks
# for the shell's surfaces itself: Shell.host())
COLORIZER = "luisbocanegra.panel.colorizer"
DROPPED = {COLORIZER, "com.viviatech.shell"}
STASHED = set()                                      # widgets kept on the bar but shown nowhere
WINDOW_ORDER = ["screen", "location", "lengthMode", "alignment", "offset", "minimumLength", "maximumLength", "length",
                "height", "hiding", "floating", "floatingApplets", "opacity"]
BACKUPS = util.STATE / "backups"
CONFIG = Path.home() / ".config"
ISLAND_NAMES = [("com.viviatech.launcher", "launcher"), ("com.viviatech.glimpse", "pins"),
                ("com.viviatech.status", "status"), ("com.viviatech.quick", "status"), ("com.viviatech.clock", "clock"),
                ("com.viviatech.sysstats", "meters"), ("com.viviatech.network", "meters"),
                ("com.viviatech.storage", "meters"), ("com.viviatech.tiling", "status"),
                ("com.viviatech.session", "status")]                                         # (a module's: its bar_slot)


def _truthy(v, default):
    if v in (None, ""):
        return default
    return v is True or str(v).lower() in ("true", "1")


def plan_convert(panel):
    """A panel read by atombar-read.js as an Atom bar: {"layout": islands of its widget ids, "widgets": the ones that
    move over [{old, type, shortcut}] (ids stay), "window": its window settings, "dropped": [{id, type}]}. Its islands
    are the widget groups between spacers (as Panel Colorizer drew them); expanding spacers part the zones (one: start
    | end; two or more: start | center | end, middle groups in the center). Spacers, Colorizer and the shell's host
    are dropped (they go with the old panel); the launcher's island is the jewel. Island ids name what's in them (launcher, pins, meters,
    status, clock), else their first widget's."""
    segments, isl = [[]], []
    dropped, widgets, stash = [], [], []
    for w in panel["widgets"]:
        t = w["type"]
        if t == SPACER:
            if isl:
                segments[-1].append(isl)
                isl = []
            if _truthy((w["config"].get("General") or {}).get("expanding"), True):
                segments.append([])
            dropped.append({"id": w["id"], "type": t})
            continue
        if t in DROPPED:
            dropped.append({"id": w["id"], "type": t})
            continue
        widgets.append({"old": w["id"], "type": t, "shortcut": w.get("shortcut") or ""})
        (stash if t in STASHED else isl).append(w)
    if isl:
        segments[-1].append(isl)
    segments = [g for g in segments if g] or [[]]
    if len(segments) == 1:
        zones = {"start": segments[0], "center": [], "end": []}
    elif len(segments) == 2:
        zones = {"start": segments[0], "center": [], "end": segments[1]}
    else:
        zones = {"start": segments[0], "center": [i for g in segments[1:-1] for i in g], "end": segments[-1]}
    from . import modules
    names = ISLAND_NAMES + [(m.widget, m.slot) for m in modules.discover() if m.widget and m.slot]
    used, layout = set(), {"version": 1, "zones": {}, "stash": [w["id"] for w in stash]}
    for z in ZONES:
        layout["zones"][z] = []
        for group in zones[z]:
            types = [w["type"] for w in group]
            name = next((n for plugin, n in names if plugin in types), types[0].split(".")[-1])
            base, k = name, 2
            while name in used:
                name, k = f"{base}-{k}", k + 1
            used.add(name)
            props = {"role": "jewel"} if types == ["com.viviatech.launcher"] else {}
            layout["zones"][z].append({"id": name, "items": [w["id"] for w in group], "props": props})
    window = dict(panel.get("window") or {})
    if window.get("lengthMode") != "custom":         # (lengths left over from a custom length mean nothing)
        for k in ("minimumLength", "maximumLength", "length"):
            window.pop(k, None)
    return {"layout": layout, "widgets": widgets, "window": window, "dropped": dropped}


SETTLE_WAIT = 20.0      # seconds a new bar has to start before settle_screen() gives up (tests: 0)


def settle_screen(bar_id, born, wanted):
    """A new bar's window onto the screen Plasma counts it on. Plasma makes a new panel on the active screen (KWin's
    activeOutputName, shellcorona.cpp addPanel); its window can map on another output all the same and stay there
    (layer surfaces never change outputs: Plasma hides and shows the window only when the panel MOVES), while Plasma
    counts it on the wanted screen (seen nested on three screens: PLASMA.md "A new panel's window"). So once the bar
    runs it moves to another screen and back, which maps it where it belongs. One screen: nothing to do."""
    if wanted is None or not _wait(lambda: health(bar_id) is not None, SETTLE_WAIT):
        return
    w = int(wanted)
    away = int(born) if born is not None and int(born) != w else None
    r = _shell(f"var p = panelById({int(bar_id)}), away = {'null' if away is None else away};"
               f" if (away === null) away = ({w} + 1) % screenCount;"
               f" if (p && screenCount > 1 && away !== {w}) {{ p.screen = away; p.screen = {w}; print('moved ' + away) }}"
               f" else print('stays')")
    if r.startswith("moved"):
        util.log("bar %s: through screen %s back to %s (its window onto its output)", bar_id, r.split()[-1], w)


def read_panel(panel_id):
    return json.loads(_shell(util.script("atombar-read", id=int(panel_id), spacer=SPACER)) or "{}")


def _wait(ok, seconds, step=0.5):
    end = time.monotonic() + seconds
    while True:
        if ok():
            return True
        if time.monotonic() >= end:
            return False
        time.sleep(step)


def backup():
    """Copies the files a conversion changes (Plasma's applets and panel views) to a new folder under BACKUPS;
    returns it. `undo()` puts them back."""
    import shutil
    d = BACKUPS / time.strftime("bars-%Y%m%d-%H%M%S")
    d.mkdir(parents=True, exist_ok=True)
    for name in ("plasma-org.kde.plasma.desktop-appletsrc", "plasmashellrc"):
        f = CONFIG / name
        if f.exists():
            shutil.copy2(f, d / name)
    return d


def last_backup():
    found = sorted(BACKUPS.glob("bars-*")) if BACKUPS.is_dir() else []
    return found[-1] if found else None


def undo(d=None):
    """Puts a backup (default: the newest) back: plasmashell stops, the files go back, it starts again. What Atom
    remembers about the bars goes (_registry()): they're other bars now."""
    import shutil
    import subprocess
    d = Path(d) if d else last_backup()
    if d is None or not d.is_dir():
        raise ValueError("no backup of the bars to go back to" + (f" ({d})" if d else ""))
    subprocess.run(["systemctl", "--user", "stop", "plasma-plasmashell.service"], check=True)
    time.sleep(1)
    for f in d.iterdir():
        shutil.copy2(f, CONFIG / f.name)
    REGISTRY.unlink(missing_ok=True)
    subprocess.run(["systemctl", "--user", "start", "plasma-plasmashell.service"], check=True)
    return d


def convert(panel_id, dry=False, style="islands", wait=20.0):
    """KDE's panel `panel_id` as an Atom bar (asks nothing: callers ask). Dry: the plan only (plan_convert(), plus the
    panel's id and type). Else: a backup; a new Atom bar with the panel's window settings (atombar-create.js); once it
    runs (its health on the Bus), it takes the widgets over itself (Bus op "adopt": Plasma's panel-to-panel move, so
    each keeps its id, config and shortcut); then its layout is written and the old panel (spacers and Colorizer
    left) removed. Returns the plan, or {id, widgets, removed, backup} or {error, backup[, id]}."""
    panel = read_panel(panel_id)
    if "error" in panel:
        return panel
    if panel["type"] == CONTAINER:
        return {"error": f"panel {panel_id} is an Atom bar already"}
    plan = plan_convert(panel)
    if dry:
        return dict(plan, id=panel["id"], type=panel["type"])
    where = str(backup())
    made = json.loads(_shell(util.script("atombar-create", container=CONTAINER, window=plan["window"],
                                         order=WINDOW_ORDER, style=style)) or "{}")
    if "error" in made:
        return dict(made, backup=where)
    new, moving = made["id"], [w["old"] for w in plan["widgets"]]
    if not _wait(lambda: health(new) is not None, wait):
        return {"error": f"the new Atom bar {new} didn't start", "id": new, "backup": where}
    settle_screen(new, made.get("born"), plan["window"].get("screen"))
    post({"bar": new, "op": "adopt", "from": panel["id"], "applets": moving})

    def arrived():
        b = next((b for b in bars() if b["id"] == new), None)
        return b is not None and set(moving) <= {w["id"] for w in b["widgets"]}
    if not _wait(arrived, wait):
        return {"error": "not every widget moved to the new bar (the old panel stays)", "id": new, "backup": where}
    order = [i for z in ZONES for isl in plan["layout"]["zones"][z] for i in isl["items"]] + plan["layout"]["stash"]
    set_config([new], {"Layout": json.dumps(plan["layout"]), "AppletOrder": ";".join(str(i) for i in order),
                       "Style": style})
    gone = remove_panel(panel["id"], new)
    # moved widgets lose their window with the old panel's: each slot puts its own back (AppletSlot.rehome()); this
    # catches any the signal missed, once that window is gone
    time.sleep(REHOME_AFTER)
    post({"bar": new, "op": "rehome"})
    r = {"id": new, "widgets": moving, "removed": gone, "backup": where}
    util.log("bar: panel %s converted to Atom bar %s (backup %s)", panel_id, new, where)
    return r


def describe_plan(plan):
    """A conversion plan in words (`rice.py bar convert` without --yes)."""
    types = {w["old"]: w["type"].split(".")[-1] for w in plan["widgets"]}
    lines = [f"panel {plan['id']} ({plan['type']}) would become an Atom bar:"]
    for z in ZONES:
        for isl in plan["layout"]["zones"][z]:
            props = f"  {json.dumps(isl['props'])}" if isl["props"] else ""
            lines.append(f"  {z:<6} {isl['id']:<10} " + ", ".join(types[i] for i in isl["items"]) + props)
    if plan["layout"]["stash"]:
        lines.append("  stash  " + ", ".join(types[i] for i in plan["layout"]["stash"]))
    if plan["dropped"]:
        counts = {}
        for d in plan["dropped"]:
            counts[d["type"]] = counts.get(d["type"], 0) + 1
        lines.append("  gone   " + ", ".join(f"{t.split('.')[-1]} x{n}" if n > 1 else t.split(".")[-1]
                                             for t, n in counts.items()))
    w = plan["window"]
    lines.append("  window " + ", ".join(f"{k} {w[k]}" for k in WINDOW_ORDER if k in w))
    sc = [f"{types[x['old']]} {x['shortcut']}" for x in plan["widgets"] if x["shortcut"]]
    if sc:
        lines.append("  keys   " + ", ".join(sc))
    return "\n".join(lines)


# ---- `rice.py bar ...` ----

WINDOW_KEYS = {"location": str, "alignment": str, "lengthMode": str, "offset": int, "length": int,
               "minimumLength": int, "maximumLength": int, "thickness": int, "hiding": str, "opacity": str,
               "floating": "bool", "floatingApplets": "bool", "screen": str, "focusShortcut": str}
WINDOW_ENUMS = {
    "location": ("top", "bottom", "left", "right"),
    "alignment": ("left", "center", "right"),
    "lengthMode": ("fill", "fit", "custom"),
    "hiding": ("none", "autohide", "dodgewindows", "windowsgobelow"),
    "opacity": ("adaptive", "opaque", "translucent"),
}
WINDOW_MIN = {"offset": 0, "length": 0, "minimumLength": 0, "maximumLength": 0, "thickness": 1}

USAGE = """atom bar                                  every bar: id, screen, edge, kind, style, islands
atom bar style [--bar ID|all] [--screen NAME] [NAME]
                                             the bar style (NAME a bar style) or the taskbar material (a material)
                                             (all: every screen's; a second one on a screen has to be named)
atom bar option [--bar ID|all] [--screen NAME] [KEY=VALUE...]
                                             its style's options (none named: what they are)
atom bar copy [--bar ID | --screen NAME] [--to NAME]
                                             that bar on every other screen, or on one: islands, style, material, settings
atom bar follow [on|off]                      the islands on the pointer's screen alone, or on every screen
atom bar new-screens [on|off]                 whether a new screen gets a taskbar
atom bar layout [--bar ID]                    a bar's islands as a template (JSON, widget plugin names)
atom bar layout --list                        the arrangements there are (Atom's, Centred, Quiet, a style's own)
atom bar layout [--bar ID|all] [--screen NAME] NAME|FILE
                                             lays it out again: an arrangement, or a template file. Widgets it
                                             doesn't name wait out of sight on the bar, for the next one
atom bar add [--bar ID|all | --screen NAME] [--island ID[:N] | --zone start|center|end[:N] | --instead ID] WIDGET
                                             a widget (as `atom bar catalog` has it) onto it: one of its kind that waits out
                                             of sight comes back as it was; into an island (before its Nth widget), or
                                             into one of its own
atom bar arrange [--bar ID | --screen NAME] [--too] [--as WORDS] LAYOUT
                                             its widgets where LAYOUT says (JSON, with their ids; the ones it doesn't name
                                             wait out of sight). --too: the same islands on every other bar
atom bar remove ID...                         widgets off it for good, their settings with them
atom bar set [--bar ID|all | --screen NAME] KEY=VALUE...
                                             Plasma's window settings ({keys})
atom bar new [--screen NAME] [--edge EDGE] [--thickness PX] [--style NAME]
                                             a taskbar like the main screen's; on a screen that has one, a small second one
atom bar delete ID                            it goes, with all that's on it (atom undo brings it back)
atom bar convert [--bar ID] [--yes]             KDE's panel as an Atom bar: the plan, or with --yes done (a
                                             backup first; the widgets move over with their settings)
atom bar convert --undo [DIR]                 back to the newest (or DIR's) backup (restarts plasmashell)
atom bar edit [--bar ID | --screen NAME]      the Customize page at that bar (else where the islands are)
atom bar catalog [--json]                     what a bar can hold and wear: widgets, bar styles, materials
atom bar gpus [busiest|each]                  the GPU rings""".format(keys=", ".join(WINDOW_KEYS))


def parse_values(pairs):
    """KEY=VALUE words as window values; raises ValueError naming what's wrong."""
    out = {}
    for p in pairs:
        k, eq, v = p.partition("=")
        if not eq or k not in WINDOW_KEYS:
            raise ValueError(f"{p!r}: settings are KEY=VALUE with KEY one of {', '.join(WINDOW_KEYS)}")
        kind = WINDOW_KEYS[k]
        if kind == "bool":
            if v.lower() not in ("true", "false", "on", "off", "yes", "no", "1", "0"):
                raise ValueError(f"{k} is true or false")
            out[k] = v.lower() in ("true", "on", "yes", "1")
        elif kind is int:
            try:
                n = int(v)
            except ValueError:
                raise ValueError(f"{k} is a whole number of pixels") from None
            if n < WINDOW_MIN[k]:
                raise ValueError(f"{k} is at least {WINDOW_MIN[k]} px")
            out[k] = n
        elif k in WINDOW_ENUMS and v not in WINDOW_ENUMS[k]:
            raise ValueError(f"{k} is one of {', '.join(WINDOW_ENUMS[k])}")
        else:
            out[k] = v
    return out


def _take(args, flag):
    if flag in args:
        i = args.index(flag)
        if i + 1 < len(args):
            v = args[i + 1]
            del args[i:i + 2]
            return v
        raise ValueError(f"{flag} needs a value")
    return None


def _on_screen(name, all_bars):
    """The Atom bars on the screen called `name` (its connector or display id)."""
    from . import screens
    s = next((x for x in screens.screens() if name in (x["name"], x["id"])), None)
    if s is None:
        raise ValueError(f"no screen {name}")
    return [b for b in all_bars if b["kind"] == "atom" and b["screen"] == s["screen"]]


def option_values(style, pairs):
    """KEY=VALUE words as options of bar style `style`; ValueError says what's wrong."""
    known = _style_options(style)
    out = {}
    for p in pairs:
        k, eq, v = p.partition("=")
        o = known.get(k)
        if not eq or o is None:
            raise ValueError(f"{p!r}: {style}'s options are {', '.join(known) or 'none'} (KEY=VALUE)")
        try:
            out[k] = o.kind.parse(v)
        except options.Wrong as e:
            raise ValueError(f"{k} is {e}") from None
    return out


def _atom_ids(which, all_bars, screen=None):
    atom = [b for b in all_bars if b["kind"] == "atom"]
    if screen is not None and which is None:
        ids = [b["id"] for b in firsts(_on_screen(screen, all_bars))]
        if not ids:
            raise ValueError(f"no Atom bar on {screen}")
        return ids
    if which in (None, "all"):
        return [b["id"] for b in firsts(atom)]
    ids = [b["id"] for b in atom if str(b["id"]) == str(which)]
    if not ids:
        raise ValueError(f"no Atom bar {which} (Atom bars: {', '.join(str(b['id']) for b in atom) or 'none'})")
    return ids


def describe(b):
    t = template_of(b) if b["kind"] == "atom" else None
    islands = " | ".join(",".join(w.split(".")[-1] for w in isl["widgets"]) for z in ZONES
                         for isl in (t["zones"][z] if t else [])) if t else f"{len(b['widgets'])} widgets"
    style = (b.get("style") or "islands") if b["kind"] == "atom" else "KDE's panel"
    return f"{b['id']:>4}  screen {b['screen']}  {b['location']:<6}  {style:<12} {islands}"


def _widgets(verb, args, out):
    """`atom bar add|arrange|remove` (atom/barwidgets.py)."""
    from . import barwidgets as W
    which, name, island, zone, instead, _words = (_take(args, f) for f in ("--bar", "--screen", "--island", "--zone", "--instead", "--as"))
    too = "--too" in args and not args.remove("--too")
    listed = bars()
    atom = [b for b in listed if b["kind"] == "atom"]
    if verb == "remove":
        ids = [int(a) for a in args if a.isdigit()]
        if not ids or len(ids) != len(args):
            raise ValueError("atom bar remove ID... (the widgets' ids: atom bar list)")
        out(json.dumps(gone := W.remove(ids)))
        return 0 if len(gone) == len(ids) else 1
    if len(args) != 1:
        raise ValueError(USAGE)
    ids = _atom_ids(which, listed, name)
    mine = [b for b in atom if b["id"] in ids]
    if not mine:
        raise ValueError("no Atom bar")
    if verb == "add":
        out(json.dumps(W.add(mine, args[0], island or "", zone or "", int(instead or 0))))
    else:
        out(json.dumps(W.arrange(mine[0], args[0], [b for b in firsts(atom) if b["screen"] != mine[0]["screen"]] if too else ())))
    return 0


def command(args, out=print):
    """`rice.py bar ARGS` (all but `bar gpus` and material names, which rice.py hands elsewhere). Returns an exit
    code; raises ValueError with a message for the user."""
    args = list(args)
    verb = args.pop(0) if args else "list"
    if verb == "list":
        for b in bars():
            out(describe(b))
        return 0
    if verb == "style":
        which, name = _take(args, "--bar"), _take(args, "--screen")
        if not args:
            for b in bars():
                if b["kind"] == "atom":
                    out(f"{b['id']:>4}  {b.get('style') or 'islands'}")
            out("styles: " + ", ".join(style_ids()))
            return 0
        done = set_style(_atom_ids(which, bars(), name), args[0])
        out(" ".join(str(i) for i in done) or "no Atom bar")
        return 0 if done else 1
    if verb == "option":
        which, name = _take(args, "--bar"), _take(args, "--screen")
        listed = bars()
        chosen = [b for b in listed if b["id"] in _atom_ids(which, listed, name)]
        for b in chosen:
            now = look(b)
            if args:
                now["options"].update(option_values(now["style"], args))
                set_config([b["id"]], {"StyleOptions": json.dumps(now["options"])})
            out(f"{b['id']:>4}  {now['style']}  " + (" ".join(f"{k}={v}" for k, v in now["options"].items()) or "as it comes"))
        return 0 if chosen else 1
    if verb == "copy":
        which, name, to = _take(args, "--bar"), _take(args, "--screen"), _take(args, "--to")
        listed = bars()
        atom = [b for b in listed if b["kind"] == "atom"]
        source = ([b for b in atom if str(b["id"]) == str(which)] if which is not None
                  else _on_screen(name, listed) if name is not None else [b for b in atom if b["screen"] == 0])
        if not source:
            raise ValueError("no Atom bar to copy" + (f" on {name}" if name else ""))
        source = source[0]
        targets = [b for b in firsts(atom if to is None else _on_screen(to, listed)) if b["screen"] != source["screen"]]
        if not targets:
            raise ValueError("no other Atom bar to copy it to")
        r = copy(source, targets, every=(to is None))
        out(json.dumps(r))
        return 1 if r["errors"] else 0
    if verb == "layout":
        if "--list" in args:
            for a in arrangements():
                out(f"{a['id']:<16} {a['name']}: {a['line']}")
            return 0
        which, name = _take(args, "--bar"), _take(args, "--screen")
        all_bars = bars()
        if not args:
            which = _atom_ids(None, all_bars, name)[0] if name and which is None else which
            atom = [b for b in all_bars if b["kind"] == "atom" and (which is None or str(b["id"]) == str(which))]
            if not atom:
                raise ValueError("no Atom bar" + (f" {which}" if which else ""))
            out(json.dumps(template_of(atom[0]), indent=1))
            return 0
        src = args[0]
        known = {a["id"]: a["template"] for a in arrangements()}
        known["default"] = known["atom"]
        if src in known:
            t = known[src]
        elif Path(src).expanduser().is_file():
            t = json.loads(Path(src).expanduser().read_text())
        else:
            raise ValueError(f"no arrangement or template file {src!r} (arrangements: {', '.join(k for k in known if k != 'default')})")
        code = 0
        for i in _atom_ids(which, all_bars, name):
            r = apply(i, t)
            out(json.dumps(r))
            code |= 1 if "error" in r else 0
        return code
    if verb in ("add", "arrange", "remove"):
        return _widgets(verb, args, out)
    if verb == "set":
        which, name = _take(args, "--bar") or "all", _take(args, "--screen")
        values = parse_values(args)
        if not values:
            raise ValueError("atom bar set [--bar ID|all] KEY=VALUE...")
        for i in _atom_ids(None if which == "all" else which, bars(), name):
            window(i, values)
        out(json.dumps(values))
        return 0
    if verb == "convert":
        if "--undo" in args:
            args.remove("--undo")
            out(f"back to {undo(args[0] if args else None)}")
            return 0
        which, yes = _take(args, "--bar"), "--yes" in args
        kde = [b for b in bars() if b["kind"] == "kde"]
        if which is None:
            if len(kde) != 1:
                raise ValueError("which panel? --bar " + "|".join(str(b["id"]) for b in kde) if kde else "no KDE panel to convert")
            which = kde[0]["id"]
        if not yes:
            plan = convert(which, dry=True)
            if "error" in plan:
                raise ValueError(plan["error"])
            out(describe_plan(plan))
            out("(atom bar convert --bar %s --yes does it; a backup of the panels goes first)" % plan["id"])
            return 0
        r = convert(which)
        out(json.dumps(r))
        return 1 if "error" in r else 0
    if verb == "catalog":         # what a bar can hold and wear (atom/widgets.py)
        from . import widgets
        return widgets.main(args)
    if verb == "edit":            # the Customize page at a bar (qml/AtomBar/Bar.qml customize()): --bar ID, else a screen's
        which, name = _take(args, "--bar"), _take(args, "--screen")
        atom = [b for b in bars() if b["kind"] == "atom"]
        if which is not None:
            atom = [b for b in atom if str(b["id"]) == str(which)]
        elif name is not None:
            atom = _on_screen(name, atom)
        if not atom:
            raise ValueError("no Atom bar" + (f" {which}" if which is not None else f" on {name}" if name else "")
                             + " (atom bar convert makes one of KDE's panel)")
        # (no bar named: it opens where the islands are, else on the main screen's bar)
        post({"bar": atom[0]["id"] if (which is not None or name is not None) else "here", "op": "edit"})
        return 0
    if verb == "new":
        from . import barkeep, screens
        name, edge = _take(args, "--screen"), _take(args, "--edge") or ""
        thick, style = _take(args, "--thickness"), _take(args, "--style") or ""
        if style and style not in style_ids():
            raise ValueError(f"no bar style {style!r} (styles: {', '.join(style_ids())})")
        ss = screens.screens()
        s = next((x for x in ss if name in (x["name"], x["id"])), None) if name else next((x for x in ss if x["main"]), None)
        if s is None:
            raise ValueError(f"no screen {name} (screens: {', '.join(x['name'] for x in ss)})")
        out(json.dumps(r := barkeep.new(s, edge, int(thick) if thick else None, style)))
        return 1 if "error" in r else 0
    if verb == "delete":
        from . import barkeep
        if len(args) != 1 or not args[0].isdigit():
            raise ValueError("atom bar delete ID   (the bar's: atom bar list)")
        if not barkeep.delete(args[0]):
            raise ValueError(f"no Atom bar {args[0]}")
        return 0
    raise ValueError(USAGE)
