"""The way back from a change of the look. Before one, the desk is kept as it is; `atom undo` wears it again, all of it: every
screen's wallpaper, the taskbars, and every setting that is part of the look or of how the desk behaves (atom/options/table.py
says which). `atom redo` takes an undo back. Two ways in: options.change() keeps a step for any setting (before_change()), and the
commands that change something else (a wallpaper, a saved look, a taskbar's style, the keyboards' own) say what in change().

~/.local/state/rice/undo.json: {"format", "steps": [oldest .. newest], "redo": [...]}, the last KEEP of them. A step:
  id, key            merging key: only a continuous adjustment (a numeric slider, a taskbar pixel measure, or stepping
                     through wallpapers with next/prev/random) merges into the newest step within SAME seconds — and
                     never when it returns to where that step began. Every discrete choice (choices, switches, colours,
                     styles, looks, edges, lists, picked pictures) has key "" and is always its own step.
  what, did, at, last   "the new wallpaper" ("Before the new wallpaper, 14:32"), "New wallpaper", when it began and was last
                     added to (seconds)
  on                 the screen it was made on (its id or its connector) or "all"; none: it holds everywhere, or nothing said
  desk               the desk before it (desk_now()), None when the change was to the saved looks or a widget's settings alone
  widget             instead of a desk: the settings of a KDE widget that changed, {id, was: {its name for it: value}, now}
  kde                instead of a desk: a KDE widget on the desktop that came, went or moved, {id, screen, was: {plugin, box, set}, now} (atom/desk/kde.py)
  looks              the saved looks it changed, as they were: [{name, was (None: there was none), at (its place)}]
One `atom undo` takes back only the newest step (or down to a named step) and never silently skips an unchanged step to
undo an earlier one. A desk is a look as the saved ones are (`look`, atom/presets.py: its card draws it, and it brings the wallpapers back) and,
beside it, what the settings said word for word (`set`: options.snapshot()) and every taskbar (`bars`: atom/barkeep.py kept(),
with what's on them where the change was to that), so nothing comes back a little different. Steps are Atom's own: they never show among the user's looks."""
import copy
import json
import os
import subprocess
import sys
import time
from pathlib import Path

from . import options, presets, screens, util, walls

FORMAT = 4
KEEP = 20
SAME = 8            # seconds (continuous sliders and wallpaper stepping only; discrete choices never merge)
OFFER = 120         # seconds a notification's Undo waits for
_BAR_SLIDERS = frozenset(("offset", "length", "minimumLength", "maximumLength", "thickness"))


# ---------------------------------------------------------------- the steps
def _file():
    # (a nested test session, tools/nested/run.sh, has a history of its own even where it reads this desktop's settings)
    nested = os.environ.get("ATOM_NESTED")
    return (Path(nested) if nested and not util.STATE.is_relative_to(nested) else util.STATE) / "undo.json"


def load():
    h = util.load_own(_file(), {})
    h = h if h.get("format") == FORMAT else {}          # (an older Atom's: its steps say other things)
    return {k: [s for s in h.get(k) or [] if isinstance(s, dict)] for k in ("steps", "redo")}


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


_BAR_WORDS = {
    "location": ("the taskbar's edge", {"bottom": "bottom", "top": "top", "left": "left", "right": "right"}),
    "lengthMode": ("the taskbar's length", {"fill": "whole edge", "fit": "as needed", "custom": "custom length"}),
    "alignment": ("the taskbar's alignment", {"left": "start", "center": "centre", "right": "end"}),
    "hiding": ("how the taskbar hides", {"none": "it stays", "dodgewindows": "it gives way", "autohide": "it hides", "windowsgobelow": "it goes over"}),
    "opacity": ("when the taskbar docks", {"adaptive": "under a window", "opaque": "always one plate", "translucent": "never one plate"}),
}


def _bar_set_words(rest):
    """Plain words for `atom bar set KEY=VALUE...`, with no raw keys or code names."""
    pairs = dict(r.split("=", 1) for r in rest if "=" in r)
    ks = set(pairs)
    if len(pairs) == 1:
        k, v = next(iter(pairs.items()))
        if k in _BAR_WORDS:
            what, names = _BAR_WORDS[k]
            return _one(what, f"Taskbar: {names.get(v, v)}")
        if k == "thickness":
            return _one("the taskbar's thickness", f"Taskbar: {v} px thick")
        if k in ("minimumLength", "maximumLength", "length"):
            return _one("the taskbar's length", "Taskbar: custom length")
        if k == "offset":
            return _one("the taskbar's position", "Taskbar: moved along its edge")
        if k == "focusShortcut":
            return _one("the taskbar's shortcut", f"Taskbar shortcut: {v}" if v else "Taskbar shortcut cleared")
        if k == "screen":
            return _one("the taskbar's screen", "Taskbar moved to another screen")
    if ks <= {"floating", "floatingApplets"} and ks:
        yes = lambda k: pairs.get(k, "").lower() in ("true", "on", "yes", "1")
        did = "Taskbar: floating" if yes("floating") else "Taskbar: islands float" if yes("floatingApplets") else "Taskbar: on the edge"
        return _one("whether the taskbar floats", did)
    if ks <= {"minimumLength", "maximumLength", "length"} and ks:
        return _one("the taskbar's length", "Taskbar: custom length")
    return _one("the taskbar's new place")


def _bars_back(last, pairs, bar_id=None):
    """Do numeric `bar set` KEY=VALUE `pairs` return the targeted bar(s) to where `last` began?"""
    bars = (last.get("desk") or {}).get("bars") or ()
    if bar_id is not None:
        bars = [b for b in bars if b.get("id") == bar_id]
    if not bars:
        return False
    try:
        from . import bar
        vals = bar.parse_values(pairs)
    except ValueError:
        return False
    return all(all((b.get("height") if k == "thickness" else (b.get("window") or {}).get(k)) == v for k, v in vals.items())
               for b in bars)


def _settings_back(last, changed):
    """Does applying `changed` return every changed setting to its effective value before `last` began?"""
    if not last.get("desk"):
        return False
    then = {(p, s): v for p, s, v in last["desk"].get("set") or ()}

    def val(opt, screen, raw):
        if raw is not None:
            return raw
        if screen and opt.whose == options.EACH and (opt.path, None) in then:
            return then[(opt.path, None)]
        return opt.default
    return all(options._same(val(c.option, c.screen, c.after), val(c.option, c.screen, then.get((c.option.path, c.screen))))
               for c in changed)


def change(args, target="focused"):
    """What `rice.py ARGS` (its --screen taken out: `target`) changes of the look: keep()'s arguments, or None when it
    changes none of it (or asks for something else)."""
    args = [a for a in args if a != "--id"]             # (a material by its id: the Customize page's way of saying the same)
    arg, sub, n = (args + ["", ""])[0], (args + ["", ""])[1], len(args)
    key = lambda *w: " ".join(w + (target,))
    if arg == "look" and sub == "wear" and n > 2:
        r = presets.ready(args[2])
        return {"key": ""} | _one(f"“{r['name']}”", f"“{r['name']}” is on") if r else None
    if arg == "look" and sub in ("load", "save", "delete") and n > 2:
        name = f"“{presets.preset_name(args[2])}”"
        if sub == "load":
            return {"key": ""} | _one(name, name + " is on")
        if sub in ("save", "delete"):
            there = presets.find_preset(presets.presets(), presets.preset_name(args[2]))
            did = "Deleted " if sub == "delete" else "Replaced " if there else "Saved "
            return {"key": "", "looks": [presets.preset_name(args[2])]} | _one(name, did + name) if there or sub == "save" else None
    if arg == "look" and sub == "rename" and n > 3:
        was, to = (presets.preset_name(a) for a in args[2:4])
        return {"key": "", "looks": [was, to]} | _one(f"“{was}”'s new name", f"“{was}” is “{to}” now")
    if arg == "look" and sub == "take" and n > 2:
        from . import lookfile
        return {"key": "", "looks": [lookfile.name(args[2])]} | _one("the look you were given", "A look of somebody else's")
    if arg == "look" and sub == "kde" and n > 2:
        from . import kdelooks
        name = next((f"“{t['name']}”" for t in kdelooks.there() if t["id"] == args[2]), "")
        return {"key": ""} | _one(name, name + " is on") if name else None
    if arg == "look" and sub == "lead" and n > 2:
        return {"key": ""} | _one("the screen that leads", "Another screen leads")
    if arg == "look" and sub == "copy":
        to = "--to" in args[2:]
        return {"key": ""} | _one("the screen's look", "Copied look to another screen" if to else "Copied look to every screen")
    if arg == "bar":
        rest = [a for a in _names(args[2:], "--bar", "--screen", "--to", "--island", "--zone", "--as") if a not in ("--list", "--too")]
        if sub == "copy":
            return {"key": "", "bars": True} | _one("the taskbar's copies", "Copied to the other screens")
        if sub in ("new", "delete"):
            return {"key": "", "bars": True} | (_one("the taskbar you added", "Taskbar added") if sub == "new" else _one("the taskbar you took away", "Taskbar gone"))
        if sub == "style" and rest:
            from . import addons
            t = addons.thing("style", rest[0])
            return {"key": ""} | _one("the taskbar's new style", f"Taskbar style: {t.name}" if t else "")
        if sub == "set" and rest:
            ks = [r.split("=")[0] for r in rest if "=" in r]
            which = next((args[i + 1] for i, a in enumerate(args[:-1]) if a == "--bar"), None)
            bar_id = int(which) if which and which.isdigit() else None
            words = _bar_set_words(rest)
            if ks and all(k in _BAR_SLIDERS for k in ks):
                return {"key": key("bar", sub, str(which or ""), *sorted(ks)),
                        "back": lambda last, ps=rest, bid=bar_id: _bars_back(last, ps, bid)} | words
            return {"key": ""} | words
        if sub in ("add", "arrange", "remove", "layout") and rest:
            words = next((args[i + 1] for i, a in enumerate(args[:-1]) if a == "--as"), "")
            return {"key": "", "bars": True} | _one(words or {"add": "the taskbar's new widget", "remove": "the taskbar's removed widget"}.get(sub, "the taskbar's new arrangement"))
        if sub == "option" and rest:
            return {"key": ""} | _one("the taskbar's new options")
    if arg == "keyboard":
        return {"key": ""} | _one("the new lighting")
    if arg in ("next", "prev", "random"):
        return {"key": key("wallpaper")} | _one("the new wallpaper")
    if arg and walls.is_image(arg):
        return {"key": ""} | _one("the new wallpaper")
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
    on = target if args and args[0] in ("bar", "desk", "next", "prev", "random") or args and walls.is_image(args[0]) else ""
    _try(" ".join(args), lambda: (c := change(list(args), target)) and c | {"on": "" if on == "focused" else on})


def before_change(draft, words=None):
    """Keep the desk before the settings become `draft` (options.change()). `words`: (what, did), where the settings' own names
    don't say it."""
    from .options.kinds import Number
    changed = draft.changes
    # only continuous numeric sliders merge; every discrete choice is a step of its own
    slider = all(isinstance(c.option.kind, Number) for c in changed)
    key = " ".join(sorted({f"{c.option.path}@{c.screen or ''}" for c in changed})) if slider else ""
    where = {c.screen or "" for c in changed}
    on = where.pop() if len(where) == 1 else "" if "" in where else "all"
    back = (lambda last: _settings_back(last, changed)) if slider else None
    _try(", ".join(c.option.path for c in changed), lambda: {"key": key, "on": on, "back": back} | (_one(*words) if words else _said(changed)))


def _said(changed):
    """The settings changed, in words: "the change to the clock's date", "The clock's date: Short"."""
    c, more = changed[0], len({c.option.path for c in changed}) - 1
    v = c.after if c.after is not None else options.get(c.option.path) if c.screen else c.option.default
    name = c.option.said + (f" and {more} more" if more else "")
    return {"what": f"the change to {name}", "did": name[:1].upper() + name[1:] + ("" if more or isinstance(v, (list, dict)) else f": {c.option.kind.say(v)}")}


def keep(key, what, did, looks=(), bars=False, widget=None, on="", back=None, kde=None):
    """The desk as it is, as the newest step (or, the same `key` as the newest within SAME seconds, unless `back(last)`
    says it returns to where that step began: that one goes on). `widget`: what changed is a widget's settings, as they were and are;
    `kde`: one of KDE's on the desktop itself."""
    global _kept
    with util.locked():
        h, now = load(), round(time.time(), 1)
        was = copy.deepcopy(h)
        last = h["steps"][-1] if h["steps"] else None
        h["redo"] = []
        same = bool(key and last and last.get("key") == key and 0 <= now - last.get("last", 0) < SAME)
        if same and back and back(last):
            same = False
        if same and widget and last.get("widget") and all(last["widget"]["was"].get(k) == v for k, v in widget["now"].items() if k in last["widget"]["was"]):
            same = False
        if same:
            last.update(what=what, did=did, last=now)
            if widget:
                last["widget"] = {"id": widget["id"], "was": widget["was"] | last["widget"]["was"], "now": last["widget"]["now"] | widget["now"]}
        else:
            h["steps"].append({"id": time.time_ns() // 1_000_000, "key": key, "what": what, "did": did, "at": now, "last": now,
                               "desk": None if looks or widget or kde else desk_now(bars), "looks": [_look_now(n) for n in looks]}
                              | ({"widget": widget} if widget else {}) | ({"kde": kde} if kde else {}) | ({"on": on} if on else {}))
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
        if s and all(_look_now(e["name"]) == e for e in s["looks"]) and (not s["desk"] or not _differs(desk_now(s["desk"]["whole"]), s["desk"])):
            _save(_kept[1])


# ---------------------------------------------------------------- the desk
def desk_now(bars=False):
    """The desk as it is (the module docstring says what it holds). `bars`: which taskbars there are and what's on them can come back
    too (`whole`)."""
    from . import barkeep
    ss = screens.screens()
    look = presets.look_now("", ss)
    for e in (look or {}).get("layout", ()):
        e["thumb"] = str(walls.thumb_file(Path(e["image"])))
    try:
        there = barkeep.kept(ss, bars)
    except Exception as e:              # (no plasmashell to ask)
        util.log("undo: the taskbars: %s: %s", type(e).__name__, e)
        there, bars = [], False
    return {"look": look, "set": options.snapshot(), "lead": util.text(presets.LEAD).strip(), "theme": presets.current_wallpaper(), "bars": there, "whole": bars}


def _differs(now, desk):
    """What's another in the two desks: "set", "lead", "theme", "bars", "images"."""
    from . import barkeep
    said = lambda d: {(p, s): v for p, s, v in d["set"]}
    out = {"set"} if said(now) != said(desk) else set()
    out |= {k for k in ("lead", "theme") if now.get(k) != desk[k]}
    if barkeep.differ(now["bars"], desk["bars"]):
        out.add("bars")
    if any(a["image"] != b["image"] for a, b in _pairs(now, desk)):
        out.add("images")
    return out


def _pairs(now, desk):
    """Each screen's part of the two desks' looks."""
    a, b = ({e["id"]: e for e in (d["look"] or {}).get("layout", ())} for d in (now, desk))
    return [(a[i], b[i]) for i in b if i in a]


def _wear(desk, now):
    """The desk of a step back on the screens there are now (`now`: desk_now(), before). Returns what couldn't be done."""
    from . import barkeep, kde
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
    bar_failed = []
    try:
        if "bars" in other:
            barkeep.back(desk["bars"], ss, desk["whole"])
    except Exception as e:              # (no plasmashell, or it refused: the rest goes on)
        util.warn("undo: the taskbars: %s: %s", type(e).__name__, e)
        bar_failed.append("the taskbars")
    return effects.run(changed, themed=bool(other & {"images", "lead", "theme"})) + bar_failed


def _before(steps):
    """The desk before all of `steps` (oldest first). What was on the taskbars is in those that changed that alone: the first of them has it."""
    desks = [s["desk"] for s in steps if s["desk"]]
    if not desks:
        return None
    desk = copy.deepcopy(desks[0])
    if not desk["whole"] and (first := next((d for d in desks if d["whole"]), None)):
        on = {b["id"]: b for b in first["bars"]}
        desk["bars"] = [b | {k: v for k, v in on.get(b["id"], {}).items() if k in ("template", "settings")} for b in desk["bars"]]
        desk["whole"] = True
    return desk


# ---------------------------------------------------------------- the widgets' settings a step changed
def _tell_widgets(steps, which):
    """The settings of KDE's widgets as `steps` have them (`which`: "was", "now"), through the bar each is on, which alone can
    change them while it runs. Returns what couldn't be told."""
    from . import bar
    try:
        for s in steps:
            if w := s.get("widget"):
                bar.post({"bar": "all", "op": "widget", "id": w["id"], "values": w[which]})
    except Exception as e:              # (no plasmashell)
        util.warn("undo: a widget's settings: %s: %s", type(e).__name__, e)
        return ["a widget's settings"]
    return []


# ---------------------------------------------------------------- KDE's widgets on the desktop a step brought, moved or took away
def _desk_kde(steps, which, h, more=()):
    from .desk import kde
    return kde.tell(steps, which, [*h["steps"], *(s for r in h["redo"] for s in r.get("steps") or ()), *steps, *more])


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
    """Back to before the newest step, or before step `step` (an id) and all that came after it. Never skips an unchanged
    step to undo an earlier one. Returns (what it says, what couldn't be applied); (None, []) when there's nothing to go back to."""
    util.hold_lock()
    h = load()
    i = next((i for i, s in enumerate(h["steps"]) if s["id"] == step), None) if step else len(h["steps"]) - 1
    if i is None or i < 0:
        return None, []
    gone = h["steps"][i:]
    desk = _before(gone)
    now = desk_now(desk["whole"]) if desk else None
    if not step and desk and not gone[0]["looks"] and not gone[0].get("widget") and not _differs(now, desk):
        _save({"steps": h["steps"][:i], "redo": h["redo"]})
        return "That's as it was already", []
    failed = _wear(desk, now) if desk else []
    failed += _desk_kde(gone[::-1], "was", h) + _tell_widgets(reversed(gone), "was")
    looks = _put_looks([e for s in gone for e in s["looks"]])
    h["redo"].append({"id": gone[0]["id"], "what": gone[0]["what"], "did": gone[-1]["did"], "desk": now, "looks": looks, "steps": gone})
    _save({"steps": h["steps"][:i], "redo": h["redo"]})
    if desk or not looks:
        return ("Undone: " if len(gone) == 1 else "Back to before ") + gone[0]["what"], failed
    e, now = gone[0]["looks"][0], looks[-1]["was"]
    return f"“{e['name']}” " + ("isn't saved any more" if not e["was"] else "is as it was" if now else "is back"), failed


def only(step):
    """What step `step` (an id) changed, as it was before it; all that came later stays. It's a step like any other. Returns as undo()."""
    util.hold_lock()
    steps = load()["steps"]
    i = next((i for i, s in enumerate(steps) if s["id"] == step), None)
    if i is None:
        return None, []
    s = steps[i]
    said = {"key": "", "what": "taking back " + s["what"], "did": "Taken back: " + s["what"]}
    if w := s.get("widget"):
        since = {k: v for x in steps[i:] if (o := x.get("widget")) and o["id"] == w["id"] for k, v in o["now"].items() if k in w["was"]}
        back = {"widget": {"id": w["id"], "was": since, "now": w["was"]}}
        keep(**said, widget=back["widget"])
        return said["did"], _tell_widgets([back], "now")
    if c := s.get("kde"):
        keep(**said, kde=(back := {"id": c["id"], "screen": c["screen"], "was": c["now"], "now": c["was"]}), on=s.get("on", ""))
        h = load()
        failed = _desk_kde([{"kde": back}], "now", h)
        _save(h)
        return said["did"], failed
    if s["looks"]:
        keep(**said, looks=[e["name"] for e in s["looks"]])
        _put_looks(s["looks"])
        return said["did"], []
    now = desk_now(s["desk"]["whole"])
    want = _but(now, s["desk"], _before(steps[i + 1:] + [{"desk": now}]))
    if not _differs(now, want):
        return "That's as it was already", []
    keep(**said, bars=s["desk"]["whole"])
    return said["did"], _wear(want, now)


def _but(now, before, after):
    """The desk `now` with what changed from `before` to `after` as `before` has it."""
    def parts(d):
        bars = {b["id"]: {k: v for k, v in b.items() if before["whole"] or k not in ("template", "settings")} for b in d["bars"]}
        return {"set": {(p, s): v for p, s, v in d["set"]}, "lead": d["lead"], "theme": d["theme"], "bars": bars,
                "images": {e["id"]: e["image"] for e in (d["look"] or {}).get("layout", ())}}
    p, out = _mixed(parts(now), parts(before), parts(after)), copy.deepcopy(now)
    out |= {"set": [[path, s, v] for (path, s), v in p["set"].items()], "lead": p["lead"], "theme": p["theme"], "bars": list(p["bars"].values())}
    for e in (out["look"] or {}).get("layout", ()):
        e["image"] = p["images"].get(e["id"], e["image"])
    return out


def _mixed(now, before, after, whole=("template", "settings")):
    """`now`, but what isn't the same in `before` and `after` as `before` has it, part by part."""
    if not all(isinstance(x, dict) for x in (now, before, after)):
        return now if before == after else before
    out = {}
    for k in now | before:
        if k in before and k in after:
            if k in now:                    # (else a later change took it away)
                out[k] = _mixed(now[k], before[k], after[k]) if k not in whole else now[k] if before[k] == after[k] else before[k]
        elif k in before:
            out[k] = before[k]
        elif k not in after:                # (a later change brought it; what this one brought goes)
            out[k] = now[k]
    return out


def redo():
    """An undo taken back. Returns as undo()."""
    util.hold_lock()
    h = load()
    if not h["redo"]:
        return None, []
    r = h["redo"].pop()
    failed = _wear(r["desk"], desk_now(r["desk"]["whole"])) if r["desk"] else []
    failed += _desk_kde(r["steps"], "now", h, r["steps"]) + _tell_widgets(r["steps"], "now")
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
    if args[1:2] == ["--widget"] and len(args) == 6:            # (Customize changed one's settings: qml/Atom/customize/WidgetBook.qml)
        was, now = json.loads(args[3]), json.loads(args[4])
        num = lambda v: isinstance(v, (int, float)) and not isinstance(v, bool)
        key = f"widget {args[2]} {' '.join(sorted(now))}" if now and all(num(v) for v in now.values()) else ""
        title = args[5][4:] if args[5].lower().startswith("the ") else args[5]
        keep(key, **_one(f"the change to {args[5]}", f"{title[:1].upper() + title[1:]} changed"), widget={"id": int(args[2]), "was": was, "now": now})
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
    elif args[1:2] == ["--only"] and len(args) == 3 and args[2].isdigit():
        said, failed = only(int(args[2]))
    elif len(args) == 1 or len(args) == 2 and args[1].isdigit():
        said, failed = undo(int(args[1]) if len(args) == 2 else None)
    else:
        return "atom undo [ID | --only ID | --list]   (what it goes back to: --list; --only: that change alone, what came after it stays)\natom redo"
    if said is None:
        return f"nothing to {args[0]}"
    print(said)
    return f"atom: not applied: {', '.join(failed)} (see {util.LOG_FILE})" if failed else 0

