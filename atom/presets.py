"""Themes (presets, "saved looks"), under a short name: every setting that is part of the look (atom/options/table.py: part
LOOK) as it was used, everybody's (`set`) and what each screen had (its entry's `set`: hand-picked colours, materials, sizes),
every screen's wallpaper and how its taskbar looks (`bar`: style, options, edge and length, never which widgets are on it), and
the screen that drives the theme. Beside that each screen's `colours` as they were, for its card only (the Customize page draws a
look from what it holds: LookCard.qml).

Everything here is keyed by display id (atom/displays.py: the monitor's EDID identity), not by connector, so
a monitor keeps its colours and its place in a theme when it moves to another port.

A theme remembers the screens it was saved on (`layout`: id, name, label, place and size, main, image, set). Loaded on another
set of screens, plan() maps it:
  1. same monitor            -> its own wallpaper (and colours)
  2. by role                 -> the theme's main screen to the main screen now, then the theme's other
                                screens to the remaining ones, left to right
  3. screens still left over -> the main screen's wallpaper (a new screen mirrors the main one; the user
                                changes it from there)
A screen's settings and taskbar style go with its wallpaper; its own size only to the same monitor (a size fits a monitor, not
a role). A setting a look doesn't have (it was saved before there was one) or can't have any more (a material removed since)
stays as it is when it's loaded. Of the materials' parameters a look keeps those of the ones it wears.
"""
import sys
from pathlib import Path

from . import options, util
from .options import format as names
from .options.table import ADDS, PLACES as SURFACES
from .util import STATE
from .walls import CURRENT

PRESETS = STATE / "presets.json"
OVERRIDES = STATE / "overrides.json"    # {display id: {mood, primary, secondary, tertiary, intensity}}
LEAD = STATE / "theme-screen"           # the display id whose wallpaper drives the global theme

PRESET_LEN = 24     # the longest name: one line under its card
LIGHTS = STATE / "rgb.json"             # the keyboards' lighting (bin/rgb.py)
# The looks that come with Atom: the taskbar's style and shape, and what every surface is made of. They leave the wallpaper and
# its colours alone, so they're worn over any (`rice.py look wear ID`).
_every = lambda m, **other: {f"{p}.material": other.get(p, m) for p, (_, _, own) in SURFACES.items() if own}
READY = (
    {"id": "solid-ground", "name": "Solid ground", "desc": "Islands at the screen's edge. Nothing shows through anything.",
     "bar": {"style": "islands", "options": {"corner": "soft", "gap": "normal"}}, "set": _every("solid")},
    {"id": "clear-water", "name": "Clear water", "desc": "Drops of glass that bend what's behind them, far apart.",
     "bar": {"style": "bubbles", "options": {"corner": "pill", "gap": "wide"}}, "set": _every("liquid")},
    {"id": "frosted-glass", "name": "Frosted glass", "desc": "One bar from side to side; everything is blurred under fine grain.",
     "bar": {"style": "full", "options": {"gap": "normal"}}, "set": _every("matte")},
    {"id": "northern-light", "name": "Northern light", "desc": "Round islands washed with the wallpaper's three colours.",
     "bar": {"style": "islands", "options": {"corner": "round", "gap": "wide"}}, "set": _every("aurora")},
    {"id": "soft-silk", "name": "Soft silk", "desc": "Floating groups with a sheen, close together.",
     "bar": {"style": "bubbles", "options": {"corner": "soft", "gap": "tight"}}, "set": _every("satin")},
    {"id": "bare-desk", "name": "Bare desk", "desc": "The taskbar steps aside for your windows; what's left is clear.",
     "bar": {"style": "drawer", "options": {"corner": "round", "gap": "tight"}},
     "set": _every("none", windows="clear", keyboard="clear")},
)
CARD_COLOURS = ("primary", "secondary", "tertiary", "surfaceLowest", "fg")


def presets():
    ps = util.load_json(PRESETS, []) or []
    if any(p.get("format", 1) < names.LOOKS for p in ps):
        _, base, _ = names.machine()
        ps = [names.look(p, base) for p in ps]
    return ps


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


def colours(connector):
    """The colours screen `connector` wears now, as much of them as a look's card shows."""
    p = util.load_json(util.STATE / f"palette-{connector}.json")
    return {k: p[k] for k in CARD_COLOURS if k in p} if isinstance(p, dict) else {}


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
    return [b["id"] for b in bar.firsts(bar.bars()) if b["screen"] in wanted and bar.wear(b, wanted[b["screen"]])]


def lights():
    """The keyboards' lighting as rgb.py keeps it ({} = its defaults)."""
    v = util.load_json(LIGHTS)
    return v if isinstance(v, dict) else {}


def ready(name):
    """The look of Atom's called `name` (its id or its name), or None."""
    return next((r for r in READY if str(name).lower() in (r["id"], r["name"].lower())), None)


def wear_ready(r, ids, ss):
    """Atom's look `r` on the screens `ids` (display ids): each surface as its material comes, the taskbar in its style."""
    from . import bar
    from .options import effects
    d = options.Draft()
    asit = {f"{p}.{k}": options.find(f"{p}.{k}").default for p in SURFACES for k in ADDS[p]}
    d.want(r["set"] | asit, None if set(ids) >= {s["id"] for s in ss} else ids)
    failed = effects.run(d.write())
    on = {s["screen"] for s in ss if s["id"] in ids}
    bars = [b["id"] for b in bar.firsts(bar.bars()) if b["screen"] in on]
    if bars:
        bar.set_style(bars, r["bar"]["style"], r["bar"]["options"])
    return failed


def copy_screen(src, targets, ss, every=False):
    """Copy screen `src`'s whole look (wallpaper, per-screen LOOK settings including colours, materials and desktop widgets,
    and taskbar look; how big things are stays each screen's own) onto `targets` in one step (caller keeps the undo step). Returns what couldn't be applied."""
    from . import bar, screens, walls
    from .options import effects
    dst_ids = [t["id"] for t in targets]
    if not dst_ids:
        return []
    wall_changed = False
    img = Path(src["image"]) if src.get("image") else None
    if img and not walls.unusable(img):
        need = [t for t in targets if t.get("image") != str(img)]
        if need:
            screens.set_images(need, img)
            for t in need:
                t["image"] = str(img)
            wall_changed = True
    each_vals, own_vals = {}, {}
    for o in options.every():
        if o.part == options.LOOK and o.whose != options.ALL and o.path != "ui.size":
            (own_vals if o.whose == options.OWN else each_vals)[o.path] = options.get(o.path, src["id"])
    to_all = every and ({src["id"], *dst_ids} >= {s["id"] for s in ss})
    with util.locked():
        d = options.Draft()
        if each_vals:
            d.want(each_vals, None if to_all else dst_ids)
        if own_vals:
            d.want(own_vals, dst_ids)
        changed = d.write()
    failed = []
    try:
        by_screen = {b["screen"]: b for b in bar.firsts(bar.bars())}
        if (sb := by_screen.get(src["screen"])) is not None:
            want = bar.look(sb)
            for t in targets:
                if (tb := by_screen.get(t["screen"])) is not None:
                    bar.wear(tb, want)
    except Exception as e:
        util.warn("copying the look's taskbars: %s: %s", type(e).__name__, e)
        failed.append("the taskbars")
    return effects.run(changed, themed=wall_changed) + failed


def look_now(name, ss):
    """The desk as it is, as a look called `name`. None when no screen shows a wallpaper."""
    shown = [s for s in ss if s["image"]]
    if not shown:
        return None
    lead, bars = lead_screen(ss), bar_looks(shown)
    shared, own = options.worn([s["id"] for s in shown])
    in_use = {v for w in own.values() for p, v in w.items() if p.endswith(".material")}
    shared = {p: v for p, v in shared.items() if not p.startswith("materials.") or p.removeprefix("materials.").rpartition(".")[0] in in_use}
    layout = []
    for s in shown:
        e = {k: s.get(k) for k in ("id", "name", "label", "x", "y", "w", "h", "main", "image")}
        e["name"] = s.get("display", {}).get("name") or s["name"]      # the monitor's name, not the connector
        e["set"] = own[s["id"]]
        if s["id"] in bars:
            e["bar"] = bars[s["id"]]
        e["colours"] = colours(s["name"])
        layout.append(e)
    theme = current_wallpaper()
    lead_entry = next((e for e in layout if e["id"] == lead), None)
    entry = {"name": name, "format": names.LOOKS, "layout": layout,
             "theme": theme if any(e["image"] == theme for e in layout) else layout[0]["image"], "set": shared}
    entry["lead"] = lead if lead_entry and lead_entry["image"] == entry["theme"] else \
        next(e["id"] for e in layout if e["image"] == entry["theme"])
    return entry


def preset_save(name, ss):
    """The desk as it is (look_now) among the saved looks; one with the same name (any case) is replaced in place,
    keeping its entries for monitors that aren't plugged in now."""
    name = preset_name(name)
    entry = look_now(name, ss)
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


def preset_rename(name, to):
    """The look `name` is called `to` from now on (the settings that name it too). Returns its new name."""
    ps, to = presets(), preset_name(to)
    old = find_preset(ps, name)
    if not old:
        sys.exit(f"there's no saved look called “{name}”")
    if (other := find_preset(ps, to)) and other is not old:
        sys.exit(f"there's a look called “{other['name']}” already")
    was, old["name"] = old["name"], to
    save_presets(ps)
    if days := {p: to for p in ("day.light", "day.dark") if options.get(p) == was}:
        options.put(days)
    return to


def plan(p, ss):
    """Where a theme's wallpapers go on the screens now: {screen id: {image, set, from (theme screen id), how ("same" | "role" |
    "mirror")}}, plus `bar` (how the taskbar looks) when the look has it. See the module docstring for the rules."""
    layout = [e for e in p.get("layout", []) if e.get("image")]
    if not layout or not ss:
        return {}

    def take(e, how):
        its = {k: v for k, v in (e.get("set") or {}).items() if how == "same" or k != "ui.size"}
        return dict(image=e["image"], set=its, how=how, **{"from": e["id"]}, **({"bar": e["bar"]} if isinstance(e.get("bar"), dict) else {}))
    out, used = {}, set()
    for s in ss:                                                # 1. the same monitor
        e = next((e for e in layout if e["id"] == s["id"]), None)
        if e:
            out[s["id"]] = take(e, "same")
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
            out[s["id"]] = dict(src, how="mirror", set={k: v for k, v in src["set"].items() if k != "ui.size"})
    return out


def apply_look(p, want):
    """A look's settings from now on, for the screens in `want` (plan()). Returns the Changes; nothing is applied."""
    with util.locked():
        d = options.Draft()
        shared = dict(p.get("set") or {})
        size = {k: shared.pop(k) for k in ("ui.size",) if k in shared}         # (one that fits a monitor: another's stays as it is)
        d.want(shared, None, strict=False)
        d.want(size, None, strict=False, keep=True)
        for i, w in want.items():
            d.want(w["set"], [i], strict=False)
        return d.write()


def look_matches(p, want, ss, worn):
    """The look's settings are the ones in use (`worn`: options.worn()), those it has and that can still be."""
    shared, own = worn

    def holds(path, v, now):
        opt = now.get(path) != v and options.find(path)
        return not opt or opt.kind.near(v) is None
    for i, w in want.items():
        its = (p.get("set") or {}) | w["set"]
        now = shared | own.get(i, {})
        if "ui.size" in its and "ui.size" not in w["set"]:
            its.pop("ui.size")              # (a size on another monitor: everybody's)
        if not all(holds(path, v, now) for path, v in its.items()):
            return False
    wanted = {i: w["bar"] for i, w in want.items() if w.get("bar")}
    if wanted:                      # (asked last: it's a question to plasmashell)
        from . import bar
        now = bar_looks(ss)
        return all(bar.same_look(v, now[i]) for i, v in wanted.items() if i in now)
    return True


def current_theme(ss):
    """The saved theme the screens show right now (what plan() would put on them, the same wallpaper driving the theme, its
    settings), or ""."""
    cur, worn = current_wallpaper(), None
    for p in presets():
        want = plan(p, ss) if p.get("theme") == cur else {}
        if want and all(s["image"] == want[s["id"]]["image"] for s in ss if s["id"] in want):
            worn = worn or options.worn([s["id"] for s in ss])
            if look_matches(p, want, ss, worn):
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
