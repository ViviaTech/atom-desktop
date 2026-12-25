"""The way back from a change of the look. Before a command changes it (rice.py's verbs and `rgb.py set`: the ones
`change()` knows), the desk is kept as it is; `rice.py undo` wears it again, all of it: every screen's wallpaper and
hand-picked colours, the materials, the taskbars, the top strip, the sizes, the launcher, the selector, the lock screen, the
icons and the keyboards' lighting. `rice.py redo` takes an undo back.

~/.local/state/rice/undo.json: {"steps": [oldest .. newest], "redo": [...]}, the last KEEP of them. A step:
  id, key            what kind of change: the same kind again within SAME seconds is the same step (a slider dragged, a
                     list walked, `next` five times)
  what, did, at, last   "the new wallpaper" ("Before the new wallpaper, 14:32"), "New wallpaper", when it began and was last
                     added to (seconds)
  desk               the desk before it (desk_now()), None when the change was to the saved looks alone
  looks              the saved looks it changed, as they were: [{name, was (None: there was none), at (its place)}]
A desk is a look as the saved ones are (`look`, atom/presets.py's format 2: its card draws it, and it brings the wallpapers
and the taskbars back) and, beside it, what the files said word for word, so nothing comes back a little different.
Steps are Atom's own: they never show among the user's looks."""
import copy
import subprocess
import sys
import time
from pathlib import Path

from . import presets, screens, strip, util, walls

KEEP = 6
SAME = 20           # seconds
OFFER = 120         # seconds a notification's Undo waits for
# the settings that make the look, as they're written (displays.<id>.size apart: that table has other things too)
SETTINGS = ("launcher.style", "launcher.size", "selector.style", "top.size", "ui.auto", "ui.size", "ui.top", "desk.clock", "desk.backing",
            "desk.date", "desk.music", "bar.gpus", "bar.follow", "bar.new_screens", "bar.style", "backdrop.style", "lock.face", "lock.depth",
            "materials", "material_places", "surface_modifiers", "material_params", "material_mixes", "icon_theme", "desk_media")
MATERIALS = ("materials", "material_places", "surface_modifiers", "material_params", "material_mixes", "bar.style", "backdrop.style")
THEMED = ("icon_theme", "desk_media", "desk.clock", "desk.music", "ui.auto", "ui.size", "ui.top")       # a change of these is a whole re-theme


# ---------------------------------------------------------------- the steps
def _file():
    return util.STATE / "undo.json"


def load():
    h = util.load_own(_file(), {})
    return {k: [s for s in h.get(k) or [] if isinstance(s, dict)] for k in ("steps", "redo")}


def desks():
    """The desks the steps go back to, as looks."""
    return [s["desk"]["look"] for s in load()["steps"] if s.get("desk") and s["desk"].get("look")]


def _save(h):
    util.save_json(_file(), {k: h[k][-KEEP:] for k in ("steps", "redo")}, indent=1, sync=True)


# ---------------------------------------------------------------- what a command changes
def _one(what, did=""):
    """A change by its name: "the new wallpaper" did "New wallpaper", "the clock's new date" did "The clock's new date"."""
    name = what.replace("the new ", "new ", 1)
    return {"what": what, "did": did or name[:1].upper() + name[1:]}


def _names(args, *flags):
    """`args` without `flags` and their values."""
    return [a for i, a in enumerate(args) if a not in flags and (i == 0 or args[i - 1] not in flags)]


def change(args, target="focused"):
    """What `rice.py ARGS` (its --screen taken out: `target`) changes of the look: keep()'s arguments, or None when it
    changes none of it (or asks for something else)."""
    args = [a for a in args if a != "--id"]             # (a material by its id: the Theme page's way of saying the same)
    arg, sub, n = (args + ["", ""])[0], (args + ["", ""])[1], len(args)
    key = lambda *w: " ".join(w + (target,))
    if arg == "look" and sub == "wear" and n > 2:
        r = presets.ready(args[2])
        return {"key": key("look wear")} | _one(f"“{r['name']}”", f"“{r['name']}” is on") if r else None
    if arg == "look" and sub in ("load", "save", "delete") and n > 2:
        name = f"“{presets.preset_name(args[2])}”"
        if sub == "load":
            return {"key": "look load"} | _one(name, name + " is on")
        if sub in ("save", "delete"):
            there = presets.find_preset(presets.presets(), presets.preset_name(args[2]))
            did = "Deleted " if sub == "delete" else "Replaced " if there else "Saved "
            return {"key": "", "looks": [presets.preset_name(args[2])]} | _one(name, did + name) if there or sub == "save" else None
    if arg == "theme" and sub in ("set", "reset"):
        if "--mood" in args[:-1]:
            mood = args[args.index("--mood") + 1]
            return {"key": key("theme mood")} | _one("the new mood", ("Automatic" if mood in ("", "auto") else mood.capitalize()) + " colours")
        if "--intensity" in args:
            return {"key": key("theme intensity")} | _one("the new intensity")
        return {"key": key("theme", sub)} | _one("the new accents" if sub == "set" else "the wallpaper's own colours")
    if arg == "material":
        if sub in ("set", "modifier") and n > 3:
            return {"key": key("material", *args[1:4])} | _one("the material's new options")
        if sub == "mix" and n > 3:
            return ({"key": key("material")} | _one("the new material") if args[2] == "wear" else
                    {"key": ""} | _one("the mix", "Saved the mix" if args[2] == "save" else "Deleted the mix"))
        if sub not in ("add", "check", "list", "remove", "set", "sync", "modifier", "mix") and _names(args[1:], "--part"):
            return {"key": key("material")} | _one("the new material")
    if arg in ("backdrop", "blur") and n > 1:
        return {"key": key("material")} | _one("the new material")
    if arg == "selector" and n > 1:
        return {"key": "selector"} | _one("the new selector")
    if arg == "lockscreen" and n > 1 and sub != "sync":
        return {"key": "lockscreen depth"} | _one("the lock screen's depth effect") if sub == "depth" else {"key": "lockscreen"} | _one("the new lock screen")
    if arg == "top" and sub == "size" and n > 2:
        return {"key": "top size"} | _one("the top strip's new size")
    if arg == "top" and sub == "strip" and n > 2:
        return {"key": " ".join(["top strip", *(a.split("=")[0] for a in args[2:])])} | _one("the change to the top strip", "The top strip is changed")
    if arg == "icons" and n == 2 and sub != "--json":
        return {"key": "icons"} | _one("the new icons")
    if arg == "desk" and sub == "music" and n > 2:
        return {"key": "desk music"} | _one("the change to music on the desk", "Music on the desk is " + args[2])
    if arg == "desk" and sub == "clock" and n > 2:
        return {"key": "desk clock"} | _one("the desktop's new clock")
    if arg == "desk" and n > 2:
        return {"key": "desk " + sub} | _one(f"the clock's new {sub}")
    if arg == "launcher" and n > 2:
        return {"key": "launcher " + sub} | _one("the launcher's new size" if sub == "size" else "the new launcher")
    if arg == "ui" and sub == "set":
        return {"key": key("ui set")} | _one("the taskbar's new size")
    if arg == "bar":
        rest = _names(args[2:], "--bar", "--screen", "--to")
        if sub == "copy":
            return {"key": "", "bars": True} | _one("the taskbar's copies", "Copied to the other screens")
        if sub == "style" and rest:
            return {"key": key("bar style")} | _one("the new taskbar")
        if sub in ("option", "gpus", "follow", "new-screens") and rest:
            return {"key": key("bar", sub, *(r.split("=")[0] for r in rest if "=" in r))} | _one("the taskbar's new options")
    if arg == "modules" and sub in ("enable", "disable", "toggle", "mode", "set") and n > 2:
        from . import modules
        m = modules.get(args[2])
        if m and (m["plasmoid"] or m["desk"] or any(o.get("look") for o in m["schema"])):     # (one there is something of to see)
            did = {"enable": " is on", "disable": " is off"}.get(sub, ": new options")
            return {"key": " ".join(args[:4]) if sub == "set" else "modules " + m["id"], "modules": [m["id"]],
                    } | _one("the change to " + m["name"], m["name"] + did)
    if arg == "keyboard":
        return {"key": " ".join(["keyboard", *args[1:]][:3])} | _one("the new lighting")
    if arg in ("next", "prev", "random") or arg and walls.is_image(arg):
        return {"key": key("wallpaper")} | _one("the new wallpaper")
    return None


_kept = None            # (the step this process kept, the file's history as it was before)


def before(args, target="focused"):
    """Keep the desk before `rice.py ARGS` changes it. Never in the way: a desk that can't be read is logged, and the
    change goes on without a way back."""
    try:
        c = change(list(args), target)
        if c:
            keep(**c)
    except (Exception, SystemExit) as e:
        util.log("undo: %s isn't kept: %s: %s", " ".join(args)[:80], type(e).__name__, e)


def keep(key, what, did, modules=(), looks=(), bars=False):
    """The desk as it is, as the newest step (or, the same `key` as the newest a moment ago: that one goes on)."""
    global _kept
    with util.locked():
        h, now = load(), round(time.time(), 1)
        was = copy.deepcopy(h)
        last = h["steps"][-1] if h["steps"] else None
        h["redo"] = []
        if key and last and last.get("key") == key and 0 <= now - last.get("last", 0) < SAME:
            last.update(what=what, did=did, last=now)
        else:
            h["steps"].append({"id": time.time_ns() // 1_000_000, "key": key, "what": what, "did": did, "at": now, "last": now,
                               "desk": None if looks else desk_now(modules, bars), "looks": [_look_now(n) for n in looks]})
        _save(h)
        _kept = (h["steps"][-1]["id"], was)


def say(did):
    """What the step this process kept came to, in better words than before it was done."""
    if not _kept:
        return
    with util.locked():
        h = load()
        for s in h["steps"]:
            if s["id"] == _kept[0]:
                s["did"] = did
        _save(h)


def settle():
    """The command failed: the step it kept goes again unless something did change."""
    if not _kept:
        return
    with util.locked():
        h = load()
        s = next((s for s in h["steps"] if s["id"] == _kept[0]), None)
        if s and all(_look_now(e["name"]) == e for e in s["looks"]) and (not s["desk"] or _same(_now_for(s["desk"]), s["desk"])):
            _save(_kept[1])


# ---------------------------------------------------------------- the desk
def _get(cfg, path):
    sec, _, k = path.partition(".")
    v = cfg.get(sec)
    return copy.deepcopy(v if not k else v.get(k) if isinstance(v, dict) else None)


def _put(cfg, path, v):
    """`v` at `path`; None takes it out, and its section with it when that leaves nothing."""
    sec, _, k = path.partition(".")
    if not k:
        new = v
    else:
        new = dict(cfg[sec]) if isinstance(cfg.get(sec), dict) else {}
        new.update({k: v})
        if v is None:
            del new[k]
        new = new or None
    if new is None:
        cfg.pop(sec, None)
    else:
        cfg[sec] = copy.deepcopy(new)


def _sizes(cfg):
    """{display id: its own size}, as the settings have it."""
    table = cfg.get("displays")
    return {i: d["size"] for i, d in (table.items() if isinstance(table, dict) else ()) if isinstance(d, dict) and "size" in d}


def _put_sizes(cfg, sizes):
    table = {i: {k: v for k, v in d.items() if k != "size"} for i, d in (cfg.get("displays") or {}).items() if isinstance(d, dict)}
    for i, v in sizes.items():
        table.setdefault(i, {})["size"] = v
    _put(cfg, "displays", {i: d for i, d in table.items() if d} or None)


def _module(cfg, mid):
    return {sec: _get(cfg, f"{sec}.{mid}") for sec in ("modules", "features")}


def desk_now(modules=(), bars=False):
    """The desk as it is (the module docstring says what it holds). `modules`: ids whose settings go along; `bars`: what's on
    the taskbars too."""
    with util.edit_settings() as own:
        own = copy.deepcopy(own)
    cfg = util.settings()
    ss = screens.screens(cfg)
    look = presets.look_now("", ss, cfg)
    for e in (look or {}).get("layout", ()):
        e["thumb"] = str(walls.thumb_file(Path(e["image"])))
    desk = {"look": look, "settings": {p: _get(own, p) for p in SETTINGS}, "sizes": _sizes(own), "overrides": presets.overrides(),
            "lead": util.text(presets.LEAD).strip(), "theme": presets.current_wallpaper(), "lights": presets.lights(),
            "strip": strip.now(), "modules": {i: _module(own, i) for i in modules}}
    if bars:
        from . import bar
        by_screen = {s["screen"]: s["id"] for s in ss}
        desk["bars"] = {by_screen[b["screen"]]: bar.template_of(b) for b in reversed(bar.bars())
                        if b["kind"] == "atom" and b["screen"] in by_screen}
    return desk


def _now_for(desk):
    """The desk now, with all that `desk` holds."""
    return desk_now(tuple(desk.get("modules") or ()), bool(desk.get("bars")))


def _differs(now, desk):
    """What's another in the two desks: names of their parts, the settings' own paths, "images" and "taskbars"."""
    from . import bar
    out = {p for p, v in desk["settings"].items() if now["settings"].get(p) != v}
    out |= {k for k in ("sizes", "overrides", "lead", "theme", "lights", "strip", "modules", "bars") if k in desk and now.get(k) != desk[k]}
    a, b = ({e["id"]: e for e in (d["look"] or {}).get("layout", ())} for d in (now, desk))
    both = [i for i in b if i in a]
    if any(a[i]["image"] != b[i]["image"] for i in both):
        out.add("images")
    if any("bar" in a[i] and "bar" in b[i] and not bar.same_look(a[i]["bar"], b[i]["bar"]) for i in both):
        out.add("taskbars")
    return out


def _same(now, desk):
    return not _differs(now, desk)


def _wear(desk, now):
    """The desk of a step back on the screens there are now (`now`: desk_now(), before)."""
    from . import bar, kde, lock, materials, modules, theme
    other = _differs(now, desk)
    if "modules" in other:
        with util.edit_settings() as own:
            target = dict(copy.deepcopy(own))
        for i, saved in desk["modules"].items():
            for sec, v in saved.items():
                _put(target, f"{sec}.{i}", v)
            try:
                modules.set_mode(i, modules.mode(i, target))        # (its units, its widget; the settings as they were, below)
            except modules.Incomplete as e:
                util.warn("undo: %s: %s", i, "; ".join(e.failed))
    with util.edit_settings() as own:
        for p, v in desk["settings"].items():
            _put(own, p, v)
        _put_sizes(own, desk["sizes"])
        for i, saved in desk["modules"].items():
            for sec, v in saved.items():
                _put(own, f"{sec}.{i}", v)
    presets.save_overrides(desk["overrides"])
    if desk["lead"]:
        presets.set_lead(desk["lead"])
    else:
        presets.LEAD.unlink(missing_ok=True)
    if "lights" in other:
        with util.locked("rgb"):
            util.save_choices(presets.LIGHTS, desk["lights"])
    if "strip" in other:
        strip.choose(desk["strip"])
    ss, cfg = screens.screens(), util.settings()
    saved = {e["id"]: e for e in (desk["look"] or {}).get("layout", ())}
    for s in ss:
        img = saved.get(s["id"], {}).get("image")
        if img and img != s["image"] and not walls.unusable(Path(img)):
            screens.set_images([s], Path(img))
            s["image"] = img
    img = Path(desk["theme"]) if desk["theme"] else None
    if img and "theme" in other and not walls.unusable(img):
        walls.set_current(img)
        kde.set_lockscreen(img)
    try:
        if "bars" in other:
            for b in bar.bars():
                t = desk["bars"].get(next((s["id"] for s in ss if s["screen"] == b["screen"]), None))
                if b["kind"] == "atom" and t and t != bar.template_of(b):
                    bar.apply(b["id"], t)
        if "taskbars" in other:
            presets.wear_bars(saved, [s for s in ss if s["id"] in saved])
    except Exception as e:              # (no plasmashell, or it refused: the rest goes on)
        util.warn("undo: the taskbars: %s: %s", type(e).__name__, e)
    if other & {"sizes", "ui.auto", "ui.size", "ui.top"}:
        theme.refit(ss)
    failed = []
    if other & {"images", "overrides", "lead", "theme", "sizes", *THEMED}:
        failed = theme.retheme(ss, Path(walls.pick("restore")), cfg)
    else:
        if other & {*MATERIALS}:
            materials.apply(ss, cfg)
        if "top.size" in other:
            screens.retop(cfg)
        if "lights" in other:
            theme.apply_rgb()
    if other & {"lock.face", "lock.depth"}:
        lock.start(cfg) if lock.on(cfg) else lock.sync(cfg)
    return failed


# ---------------------------------------------------------------- the saved looks a step changed
def _look_now(name):
    ps = presets.presets()
    p = presets.find_preset(ps, name)
    return {"name": name, "was": copy.deepcopy(p), "at": ps.index(p) if p else len(ps)}


def _put_look(e):
    ps = presets.presets()
    now = presets.find_preset(ps, e["name"])
    i = ps.index(now) if now else min(e["at"], len(ps))
    ps[i:i + bool(now)] = [e["was"]] if e["was"] else []
    presets.save_presets(ps)


def _put_looks(changes):
    """The saved looks as `changes` has them, the last one first; returns what takes that back."""
    back = []
    for e in reversed(changes):
        back.append(_look_now(e["name"]))
        _put_look(e)
    return back


# ---------------------------------------------------------------- back and forth
def undo(step=None):
    """Back to before the newest step, or before step `step` (an id) and all that came after it. Returns (what it says, what
    couldn't be applied); (None, []) when there's nothing to go back to."""
    util.hold_lock()
    while True:
        h = load()
        i = next((i for i, s in enumerate(h["steps"]) if s["id"] == step), None) if step else len(h["steps"]) - 1
        if i is None or i < 0:
            return None, []
        gone = h["steps"][i:]
        desk = copy.deepcopy(next((s["desk"] for s in gone if s["desk"]), None))
        for s in reversed(gone):            # (a module's settings and the bars' widgets: only in the steps that changed them)
            for k in ("modules", "bars"):
                if desk and (s["desk"] or {}).get(k):
                    desk[k] = {**desk.get(k, {}), **s["desk"][k]}
        now = _now_for(desk) if desk else None
        if step or gone[0]["looks"] or not _same(now, desk):
            break
        _save({"steps": h["steps"][:i], "redo": h["redo"]})        # (it changed nothing in the end: the one before it)
    failed = _wear(desk, now) if desk else []
    looks = _put_looks([e for s in gone for e in s["looks"]])
    h["redo"].append({"id": gone[0]["id"], "what": gone[0]["what"], "did": gone[-1]["did"], "desk": now, "looks": looks, "steps": gone})
    _save({"steps": h["steps"][:i], "redo": h["redo"]})
    if desk or not looks:
        return ("Undone: " if len(gone) == 1 else "Back to before ") + gone[0]["what"], failed
    e, now = gone[0]["looks"][0], looks[-1]["was"]
    return f"“{e['name']}” " + ("isn't saved any more" if not e["was"] else "is as it was" if now else "is back"), failed


def redo():
    """An undo taken back. Returns as undo()."""
    util.hold_lock()
    h = load()
    if not h["redo"]:
        return None, []
    r = h["redo"].pop()
    failed = _wear(r["desk"], _now_for(r["desk"])) if r["desk"] else []
    _put_looks(r["looks"])
    _save({"steps": h["steps"] + r["steps"], "redo": h["redo"]})
    return r["did"] + " again", failed


# ---------------------------------------------------------------- `rice.py undo`, `rice.py redo`
def offer(title, body, icon):
    """A notification about the change just made with a button to take it back. It waits for the answer in the background,
    for as long as somebody could still mean this change."""
    if _kept:
        subprocess.Popen([sys.executable, str(util.ROOT / "rice.py"), "undo", "--offer", str(_kept[0]), title, body, str(icon)],
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    else:
        util.notify(title, body, icon=icon)


def main(args):
    if args[1:2] == ["--list"]:
        for s in reversed(load()["steps"]):
            print(s["id"], time.strftime("%H:%M", time.localtime(s["at"])), "before " + s["what"] if s["desk"] else s["did"])
        return 0
    if args[1:2] == ["--offer"] and len(args) == 6:
        step = int(args[2])
        if util.ask("Theme", args[3], args[4], {"undo": "Undo"}, icon=args[5], tag="wallpaper", wait=OFFER) != "undo":
            return 0
        steps = load()["steps"]
        if not steps or steps[-1]["id"] != step:        # (something else was changed since, or it's undone already)
            return 0
        said, failed = undo()
    elif args[0] == "redo" and len(args) == 1:
        said, failed = redo()
    elif len(args) == 1 or len(args) == 2 and args[1].isdigit():
        said, failed = undo(int(args[1]) if len(args) == 2 else None)
    else:
        return "atom undo [ID | --list]   (what it goes back to: --list)\natom redo"
    if said is None:
        return f"nothing to {args[0]}"
    print(said)
    return f"atom: not applied: {', '.join(failed)} (see {util.LOG_FILE})" if failed else 0

