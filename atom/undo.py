"""The way back from a change of the look. Before one, the desk is kept as it is; `atom undo` wears it again, all of it: every
screen's wallpaper, the taskbars, and every setting that is part of the look or of how the desk behaves (atom/options/table.py
says which). `atom redo` takes an undo back. Two ways in: options.change() keeps a step for any setting (before_change()), and the
commands that change something else (a wallpaper, a saved look, a taskbar's style, the keyboards' own) say what in change().

~/.local/state/rice/undo.json: {"format", "steps": [oldest .. newest], "redo": [...]}, the last KEEP of them. A step:
  id, key            what kind of change: the same kind again within SAME seconds is the same step (a slider dragged, a
                     list walked, `next` five times); "": always one of its own
  what, did, at, last   "the new wallpaper" ("Before the new wallpaper, 14:32"), "New wallpaper", when it began and was last
                     added to (seconds)
  desk               the desk before it (desk_now()), None when the change was to the saved looks alone
  looks              the saved looks it changed, as they were: [{name, was (None: there was none), at (its place)}]
A desk is a look as the saved ones are (`look`, atom/presets.py: its card draws it, and it brings the wallpapers and the
taskbars back) and, beside it, what the settings said word for word (`set`: options.snapshot()), so nothing comes back a little
different. Steps are Atom's own: they never show among the user's looks."""
import copy
import subprocess
import sys
import time
from pathlib import Path

from . import options, presets, screens, util, walls

FORMAT = 3
KEEP = 20
SAME = 20           # seconds
OFFER = 120         # seconds a notification's Undo waits for


# ---------------------------------------------------------------- the steps
def _file():
    return util.STATE / "undo.json"


def load():
    h = util.load_own(_file(), {})
    h = h if h.get("format") == FORMAT else {}          # (an older Atom's: its steps say other things)
    return {k: [s for s in h.get(k) or [] if isinstance(s, dict)] for k in ("steps", "redo")}


def desks():
    """The desks the steps go back to, as looks."""
    return [s["desk"]["look"] for s in load()["steps"] if s.get("desk") and s["desk"].get("look")]


def _save(h):
    util.save_json(_file(), {"format": FORMAT} | {k: h[k][-KEEP:] for k in ("steps", "redo")}, indent=1, sync=True)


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
    if arg == "bar":
        rest = _names(args[2:], "--bar", "--screen", "--to")
        if sub == "copy":
            return {"key": "", "bars": True} | _one("the taskbar's copies", "Copied to the other screens")
        if sub == "style" and rest:
            return {"key": key("bar style")} | _one("the new taskbar")
        if sub == "option" and rest:
            return {"key": key("bar", sub, *(r.split("=")[0] for r in rest if "=" in r))} | _one("the taskbar's new options")
    if arg == "keyboard":
        return {"key": " ".join(["keyboard", *args[1:]][:3])} | _one("the new lighting")
    if arg in ("next", "prev", "random") or arg and walls.is_image(arg):
        return {"key": key("wallpaper")} | _one("the new wallpaper")
    return None


_kept = None            # (the step this process kept, the file's history as it was before)


def _try(what, step):
    """Keep `step()`'s step. Never in the way: a desk that can't be read is logged, and the change goes on without a way back."""
    try:
        if c := step():
            keep(**c)
    except (Exception, SystemExit) as e:
        util.log("undo: %s isn't kept: %s: %s", what[:80], type(e).__name__, e)


def before(args, target="focused"):
    """Keep the desk before `rice.py ARGS` changes it."""
    _try(" ".join(args), lambda: change(list(args), target))


def before_change(draft, words=None):
    """Keep the desk before the settings become `draft` (options.change()). `words`: (what, did), where the settings' own names
    don't say it."""
    changed = draft.changes
    # (something put on a list or taken off it is a step by itself, however soon the next one comes)
    key = "" if any(isinstance(c.option.default, list) for c in changed) else " ".join(sorted({f"{c.option.path}@{c.screen or ''}" for c in changed}))
    _try(", ".join(c.option.path for c in changed), lambda: {"key": key} | (_one(*words) if words else _said(changed)))


def _said(changed):
    """The settings changed, in words: "the change to the clock's date", "The clock's date: Short"."""
    c, more = changed[0], len({c.option.path for c in changed}) - 1
    v = c.after if c.after is not None else options.get(c.option.path) if c.screen else c.option.default
    name = c.option.said + (f" and {more} more" if more else "")
    return {"what": f"the change to {name}", "did": name[:1].upper() + name[1:] + ("" if more else f": {c.option.kind.say(v)}")}


def keep(key, what, did, looks=(), bars=False):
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
                               "desk": None if looks else desk_now(bars), "looks": [_look_now(n) for n in looks]})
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
        if s and all(_look_now(e["name"]) == e for e in s["looks"]) and (not s["desk"] or not _differs(desk_now("bars" in s["desk"]), s["desk"])):
            _save(_kept[1])


# ---------------------------------------------------------------- the desk
def desk_now(bars=False):
    """The desk as it is (the module docstring says what it holds). `bars`: what's on the taskbars too."""
    ss = screens.screens()
    look = presets.look_now("", ss)
    for e in (look or {}).get("layout", ()):
        e["thumb"] = str(walls.thumb_file(Path(e["image"])))
    desk = {"look": look, "set": options.snapshot(), "lead": util.text(presets.LEAD).strip(), "theme": presets.current_wallpaper()}
    if bars:
        from . import bar
        by_screen = {s["screen"]: s["id"] for s in ss}
        desk["bars"] = {by_screen[b["screen"]]: bar.template_of(b) for b in reversed(bar.bars())
                        if b["kind"] == "atom" and b["screen"] in by_screen}
    return desk


def _differs(now, desk):
    """What's another in the two desks: "set", "lead", "theme", "bars", "images", "taskbars"."""
    from . import bar
    said = lambda d: {(p, s): v for p, s, v in d["set"]}
    out = {"set"} if said(now) != said(desk) else set()
    out |= {k for k in ("lead", "theme", "bars") if k in desk and now.get(k) != desk[k]}
    a, b = ({e["id"]: e for e in (d["look"] or {}).get("layout", ())} for d in (now, desk))
    both = [i for i in b if i in a]
    if any(a[i]["image"] != b[i]["image"] for i in both):
        out.add("images")
    if any("bar" in a[i] and "bar" in b[i] and not bar.same_look(a[i]["bar"], b[i]["bar"]) for i in both):
        out.add("taskbars")
    return out


def _wear(desk, now):
    """The desk of a step back on the screens there are now (`now`: desk_now(), before). Returns what couldn't be done."""
    from . import bar, kde
    from .options import effects
    other = _differs(now, desk)
    changed = options.back_to(desk["set"]).write()
    if desk["lead"]:
        presets.set_lead(desk["lead"])
    else:
        presets.LEAD.unlink(missing_ok=True)
    ss = screens.screens()
    saved = {e["id"]: e for e in (desk["look"] or {}).get("layout", ())}
    for s in ss:
        img = saved.get(s["id"], {}).get("image")
        if img and img != s["image"] and not walls.unusable(Path(img)):
            screens.set_images([s], Path(img))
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
    return effects.run(changed, themed=bool(other & {"images", "lead", "theme"}))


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
        for s in reversed(gone):            # (the bars' widgets: only in the steps that changed them)
            if desk and (s["desk"] or {}).get("bars"):
                desk["bars"] = desk.get("bars", {}) | s["desk"]["bars"]
        now = desk_now("bars" in desk) if desk else None
        if step or gone[0]["looks"] or _differs(now, desk):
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
    failed = _wear(r["desk"], desk_now("bars" in r["desk"])) if r["desk"] else []
    _put_looks(r["looks"])
    _save({"steps": h["steps"] + r["steps"], "redo": h["redo"]})
    return r["did"] + " again", failed


# ---------------------------------------------------------------- `atom undo`, `atom redo`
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

