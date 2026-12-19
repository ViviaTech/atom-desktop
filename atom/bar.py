"""The Atom Bar (docs/taskbar/README.md): Atom's own panel container (plasmoids/com.viviatech.bar, qml/AtomBar),
which replaces KDE's org.kde.panel container on Atom's bars. Its Python side:

- templates: a bar's islands with widget PLUGIN names ({"zones": {"start": [{"id", "widgets": [plugin...],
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
import re
from pathlib import Path

from . import palette, util
from .panel import mix

CONTAINER = "com.viviatech.bar"
TOPIC = "atombar"                       # the bars' Bus topic (qml/AtomBar/Bar.qml command())
HEALTH = "atombar:"                     # + containment id: each running bar's own Bus state (Bar.qml postHealth())
REGISTRY = util.STATE / "bars.json"     # {"made": {display id: containment id}, "declined": [display id]}
TEMPLATE_ID = "com.viviatech.bar.taskbar"
TEMPLATES = Path.home() / ".local/share/plasma/layout-templates"
STYLES = util.ROOT / "qml" / "AtomBar" / "styles"
USER_STYLES = Path.home() / ".config" / "atom-plasma" / "bar-styles"
ZONES = ("start", "center", "end")
EDGES = ("bottom", "top", "left", "right")


def deep(c, top):
    """An accent as a jewel tone: no lighter than `top`, with enough colour to glow (greys stay grey)."""
    L, C, H = palette.to_oklch(c)
    return palette.oklch(min(L, top), max(C, 0.11) if C >= 0.03 else C, H)


def colors(p):
    """A screen palette's `_bar`: the launcher jewel's gradient (primary to tertiary as jewel tones) and its edge
    (the same values atom/panel.py launcher_style gives Panel Colorizer)."""
    pri = p["primary"]
    ter = p.get("tertiary", pri)
    return {"jewelA": deep(pri, 0.56), "jewelB": deep(ter, 0.48), "jewelEdge": mix(pri, "#ffffff", 0.25)}


# ---- styles ----

def styles():
    """Bar styles, built-in first: [{id, builtin, path}] (a folder with a Style.qml; user ones may not shadow a
    built-in)."""
    out, seen = [], set()
    for base, builtin in ((STYLES, True), (USER_STYLES, False)):
        for d in sorted(base.glob("*/Style.qml")) if base.is_dir() else []:
            sid = d.parent.name
            if sid in seen or not re.match(r"^[a-z0-9-]+$", sid):
                continue
            seen.add(sid)
            out.append({"id": sid, "builtin": builtin, "path": str(d.parent)})
    return out


def style_ids():
    return [s["id"] for s in styles()]


# ---- templates ----

def default_template(cfg=None):
    """Today's bar as a template: the launcher (the jewel) and Glimpse's pins at the start; the meters (Claude,
    Gemini and other meter modules, then the system rings), the status island (status, tiling when on, power) and
    the clock at the end; the shell's host in the stash."""
    from . import caps, panel
    cfg = util.settings() if cfg is None else cfg
    status = [panel.STATUS] + ([panel.TILING] if caps.feature("tiling", cfg) else []) + ["com.viviatech.session"]
    meters = panel.meter_plasmoids(cfg, include_disabled=True) + ["com.viviatech.sysstats"]
    return {"version": 1, "zones": {
        "start": [{"id": "launcher", "widgets": [panel.LAUNCHER], "props": {"role": "jewel"}},
                  {"id": "pins", "widgets": [panel.TASKS], "props": {}}],
        "center": [],
        "end": [{"id": "meters", "widgets": meters, "props": {}},
                {"id": "status", "widgets": status, "props": {}},
                {"id": "clock", "widgets": [panel.CLOCK], "props": {}}]},
        "stash": [panel.SHELL]}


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
    types = {w["id"]: w["type"] for w in bar.get("widgets", [])}
    name = lambda i: types.get(i, f"?{i}")
    return {"version": layout.get("version", 1),
            "zones": {z: [{"id": isl.get("id"), "widgets": [name(i) for i in isl.get("items", [])],
                           "props": isl.get("props") or {}} for isl in layout["zones"].get(z, [])] for z in ZONES},
            "stash": [name(i) for i in layout.get("stash", [])]}


# ---- bars (plasmashell scripting; tests run the scripts' text, not plasmashell) ----

def _shell(js):
    from .panel import shell
    return shell(js)


def layout_script(template, *, create=None, bar_id=None, style=None, config=None):
    """The plasmashell script laying out a bar (atom/js/atombar-layout.js): a new Glimpse copies the main screen's
    pins, as bars-configure.js gives KDE's bars; `config` = {plugin: {"Group/Sub": {key: value}}} for new widgets."""
    from .panel import TASKS
    return util.script("atombar-layout", container=CONTAINER, template=template, create=create, id=bar_id,
                       style=style, config=config or {}, tasks=TASKS)


def bars():
    """Every panel on a present screen: [{id, kind "atom"|"kde", type, screen, geometry, location, height,
    widgets: [{id, type}], order, and for Atom bars layout, style, styleOptions (their config, as text)}]."""
    return json.loads(_shell(util.script("atombar-list", container=CONTAINER)) or "[]")


def create(screen, location="bottom", height=None, template=None, style="islands", cfg=None):
    """A new Atom bar on Plasma screen number `screen` at `location`, laid out from `template` (default: today's
    bar). Returns {id, widgets, stashed} or {error}."""
    if location not in EDGES:
        raise ValueError(f"an edge is one of {', '.join(EDGES)}")
    t = template if template is not None else default_template(cfg)
    if bad := check_template(t):
        raise ValueError("; ".join(bad))
    js = layout_script(t, create={"screen": int(screen), "location": location, "height": height}, style=style)
    return json.loads(_shell(js) or "{}")


def apply(bar_id, template, style=None):
    """Re-lays Atom bar `bar_id` from `template` (its own widgets reused, missing ones added, widgets the template
    doesn't name stashed). Returns {id, widgets, stashed} or {error}."""
    if bad := check_template(template):
        raise ValueError("; ".join(bad))
    return json.loads(_shell(layout_script(template, bar_id=int(bar_id), style=style)) or "{}")


def set_config(ids, values):
    """Writes container config keys (Layout, Style, StyleOptions as text) on Atom bars `ids` ([] = all); returns
    the ids written."""
    return json.loads(_shell(util.script("atombar-config", container=CONTAINER, ids=[int(i) for i in ids],
                                         values=values)) or "[]")


def set_style(ids, style, options=None):
    """Bar style `style` (and its options, an object) on Atom bars `ids` ([] = all); returns the ids written."""
    if style not in style_ids():
        from . import materials
        raise ValueError(f"no bar style or material {style!r} (bar styles: {', '.join(style_ids())}; "
                         f"taskbar materials: {', '.join(materials.ids())})")
    values = {"Style": style}
    if options is not None:
        values["StyleOptions"] = json.dumps(options)
    return set_config(ids, values)


def post(command):
    """Sends one command to the bars over the Bus (topic `atombar`, qml/AtomBar/Bar.qml command()):
    {bar: id | "all", op, ...}. Fire and forget: the bars log what they did under Shell.debug."""
    import dbus
    bus = dbus.Interface(dbus.SessionBus().get_object("org.kde.plasmashell", "/Atom", introspect=False),
                         "org.viviatech.Atom")
    bus.Post(TOPIC, json.dumps(command), timeout=10)


def window(bar, values):
    """Plasma's window settings of bar `bar` (an id or "all") through its PanelBridge (qml/AtomBar/bridge.js
    names the values: location, alignment, lengthMode, offset, length, minimumLength, maximumLength, thickness,
    hiding, opacity, floating, floatingApplets, screen (a name), focusShortcut)."""
    post({"bar": bar if bar == "all" else int(bar), "op": "set", "values": values})


# ---- screens: a bar for each, the "Add Panel" template, the doctor's checks ----

def _registry():
    r = util.load_json(REGISTRY, {}) or {}
    return {"made": dict(r.get("made") or {}), "declined": list(r.get("declined") or [])}


def ensure(ss, cfg=None):
    """Bars for screens `ss` (screens.screens()), when Atom's bars are in charge: every bar on a present screen
    takes its screen's thickness, and a screen with no bar gets one like the main screen's (its islands, style
    and style options; today's bar when the main screen has none), unless settings `bar.new_screens` is false or
    that display's bar was deleted (a bar Atom made whose containment is gone: the user removed it, Plasma keeps
    unplugged screens' panels). Returns the new bars' ids, or None while KDE's panel is the main bar (atom/panel.py
    goes on as before)."""
    from .panel import bar_thickness
    cfg = util.settings() if cfg is None else cfg
    heights = {str(s["screen"]): bar_thickness(s) for s in ss}
    found = json.loads(_shell(util.script("atombar-ensure", container=CONTAINER, heights=heights)) or "{}")
    if not found.get("atom"):
        return None
    ids = {p["id"] for p in found["panels"]}
    taken = {p["screen"] for p in found["panels"]}
    reg = _registry()
    changed = False
    for did, cid in list(reg["made"].items()):         # (bars Atom made that are gone: the user deleted them)
        if cid not in ids:
            del reg["made"][did]
            if did not in reg["declined"]:
                reg["declined"].append(did)
            changed = True
    made = []
    want = [s for s in ss if s["screen"] not in taken and s["id"] not in reg["declined"]]
    if want and (cfg.get("bar") or {}).get("new_screens", True):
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
            reg["made"][s["id"]] = r["id"]
            made.append(r["id"])
            changed = True
    if changed:
        util.write_if_changed(REGISTRY, json.dumps(reg, indent=1) + "\n")
    return made


def layout_template(cfg=None):
    """Plasma's "Add Panel" entry for an Atom bar: {relative path: text} of a layout template package (its
    layout.js = atom/js/atombar-layout.js with today's template; Plasma picks the screen and a free edge)."""
    meta = {"KPackageStructure": "Plasma/LayoutTemplate",
            "KPlugin": {"Authors": [{"Name": "ViVia Technologies"}], "Category": "",
                        "Description": "Atom's taskbar: the launcher, pinned apps, meters, status and clock as islands",
                        "EnabledByDefault": True, "Id": TEMPLATE_ID, "License": "GPL-3.0-or-later",
                        "Name": "Atom Taskbar", "Website": "https://viviatechnologies.com/atom/"},
            "X-Plasma-ContainmentCategories": ["panel"], "X-Plasma-Shell": "plasmashell"}
    js = ("// Atom Taskbar (written by `rice.py install` from atom/bar.py: edits here are replaced)\n"
          + layout_script(default_template(cfg), create={}, style="islands"))
    return {"metadata.json": json.dumps(meta, indent=4) + "\n", "contents/layout.js": js}


def health(bar_id):
    """A running bar's own report on the Bus ({style, wanted, failed, islands}), None when it isn't running."""
    r = util.run("qdbus6", "org.kde.plasmashell", "/Atom", "org.viviatech.Atom.Peek", HEALTH + str(bar_id), quiet=True)
    try:
        return json.loads(r.stdout) if r is not None and r.stdout.strip() else None
    except ValueError:
        return None


def checks(ss=None):
    """The doctor's: [(ok, what, fix)]. Every present screen has a bar (unless new screens get none, or its bar was
    deleted on purpose); every Atom bar runs, in the style it asks for. KDE's panels are fine (kept on purpose,
    or not converted yet)."""
    from . import screens
    try:
        listed = bars()
    except Exception as e:                   # (no plasmashell: the doctor says so elsewhere)
        return [(False, f"bars: can't list them ({type(e).__name__})", "is plasmashell running?")]
    ss = screens.screens() if ss is None else ss
    out = []
    atom = [b for b in listed if b["kind"] == "atom"]
    kinds = f"{len(atom)} Atom, {len(listed) - len(atom)} KDE's"
    out.append((True, f"bars: {kinds}", ""))
    reg, cfg = _registry(), util.settings()
    on = {b["screen"] for b in listed}
    for s in ss:
        if s["screen"] in on:
            continue
        meant = s["id"] in reg["declined"] or not (cfg.get("bar") or {}).get("new_screens", True)
        out.append((meant, f"screen {s['name']} has no bar" + (" (on purpose)" if meant else ""),
                    "rice.py screens-changed (or Add Panel > Atom Taskbar)"))
    for b in atom:
        h = health(b["id"])
        if h is None:
            out.append((False, f"Atom bar {b['id']} isn't running (its QML failed to load?)",
                        "journalctl --user -u plasma-plasmashell | grep -i atombar"))
        elif h.get("failed"):
            out.append((False, f"Atom bar {b['id']}: the style {h.get('wanted')!r} didn't load (using {h.get('style')})",
                        f"rice.py bar style --bar {b['id']} islands"))
    return out


# ---- `rice.py bar ...` ----

WINDOW_KEYS = {"location": str, "alignment": str, "lengthMode": str, "offset": int, "length": int,
               "minimumLength": int, "maximumLength": int, "thickness": int, "hiding": str, "opacity": str,
               "floating": "bool", "floatingApplets": "bool", "screen": str, "focusShortcut": str}

USAGE = """rice.py bar                                  every bar: id, screen, edge, kind, style, islands
rice.py bar style [--bar ID|all] [NAME]       the bar style (NAME a bar style) or the taskbar material (a material)
rice.py bar layout [--bar ID]                 a bar's islands as a template (JSON, widget plugin names)
rice.py bar layout [--bar ID|all] default|FILE  lays it out again from today's template or a template file
rice.py bar set [--bar ID|all] KEY=VALUE...   Plasma's window settings ({keys})
rice.py bar new [--screen NAME] [--edge EDGE] [--thickness PX] [--style NAME]
                                             a new Atom bar from today's template
rice.py bar gpus [busiest|each]               the GPU rings""".format(keys=", ".join(WINDOW_KEYS))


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
                out[k] = int(v)
            except ValueError:
                raise ValueError(f"{k} is a whole number of pixels") from None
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


def _atom_ids(which, all_bars):
    atom = [b for b in all_bars if b["kind"] == "atom"]
    if which in (None, "all"):
        return [b["id"] for b in atom]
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
        which = _take(args, "--bar")
        if not args:
            for b in bars():
                if b["kind"] == "atom":
                    out(f"{b['id']:>4}  {b.get('style') or 'islands'}")
            out("styles: " + ", ".join(style_ids()))
            return 0
        done = set_style(_atom_ids(which, bars()), args[0])
        out(" ".join(str(i) for i in done) or "no Atom bar")
        return 0 if done else 1
    if verb == "layout":
        which = _take(args, "--bar")
        all_bars = bars()
        if not args:
            atom = [b for b in all_bars if b["kind"] == "atom" and (which is None or str(b["id"]) == str(which))]
            if not atom:
                raise ValueError("no Atom bar" + (f" {which}" if which else ""))
            out(json.dumps(template_of(atom[0]), indent=1))
            return 0
        src = args[0]
        t = default_template() if src == "default" else json.loads(Path(src).expanduser().read_text())
        code = 0
        for i in _atom_ids(which, all_bars):
            r = apply(i, t)
            out(json.dumps(r))
            code |= 1 if "error" in r else 0
        return code
    if verb == "set":
        which = _take(args, "--bar") or "all"
        values = parse_values(args)
        if not values:
            raise ValueError("rice.py bar set [--bar ID|all] KEY=VALUE...")
        if which != "all":
            _atom_ids(which, bars())
        window(which, values)
        out(json.dumps(values))
        return 0
    if verb == "new":
        from . import screens
        name, edge = _take(args, "--screen"), _take(args, "--edge") or "bottom"
        thick, style = _take(args, "--thickness"), _take(args, "--style") or "islands"
        if style not in style_ids():
            raise ValueError(f"no bar style {style!r} (styles: {', '.join(style_ids())})")
        ss = screens.screens()
        s = next((x for x in ss if name in (x["name"], x["id"])), None) if name else next((x for x in ss if x["main"]), None)
        if s is None:
            raise ValueError(f"no screen {name} (screens: {', '.join(x['name'] for x in ss)})")
        from .panel import bar_thickness
        r = create(s["screen"], edge, int(thick) if thick else bar_thickness(s), style=style)
        out(json.dumps(r))
        return 1 if "error" in r else 0
    raise ValueError(USAGE)
