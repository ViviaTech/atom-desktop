"""Which Atom taskbars there are: one more on a screen, one taken away, one brought back as it was (atom/bar.py has what a bar is).

A screen has one taskbar as a rule: its first (the oldest). That's the one "every screen's taskbar" means, a look dresses and a new
screen copies. A second one, on another edge, is its own: only what names it (`--bar ID`) changes it.

    new(s)               a taskbar on screen `s`: like the main screen's where it has none, else a small second one on a free edge
    delete(id)           it goes, with its widgets
    kept(ss)             all of them as they are, and
    back(kept, ss)       ... as they were: the ones that went come back, the ones made since go (atom/undo.py)"""
import json

from . import bar, util
from .panel import CLOCK, TASKS, bar_thickness

def firsts(listed):
    """The first Atom bar of each screen, of bar.bars()."""
    out = {}
    for b in sorted((b for b in listed if b["kind"] == "atom"), key=lambda b: b["id"]):
        out.setdefault(b["screen"], b)
    return list(out.values())


def small(style):
    """A second taskbar's widgets: your apps and the time."""
    return {"version": 1, "zones": {"start": [], "center": [{"id": "pins", "widgets": [TASKS], "props": {}}, {"id": "clock", "widgets": [CLOCK], "props": {}}],
                                    "end": []}, "stash": []}


def free_edge(s, listed):
    """An edge of screen `s` with nothing on it: the one across from its taskbar first. ValueError when all four are taken."""
    taken = [b["location"] for b in listed if b["screen"] == s["screen"]]
    across = {"bottom": "top", "top": "bottom", "left": "right", "right": "left"}
    order = ([across.get(taken[0])] if taken else []) + list(bar.EDGES)
    edge = next((e for e in order if e in bar.EDGES and e not in taken), None)
    if edge is None:
        raise ValueError(f"every edge of {s['label']} has a taskbar already")
    return edge


def new(s, edge="", thickness=None, style=""):
    """A new Atom bar on screen `s` (from screens.screens()). Returns bar.create()'s answer."""
    listed = bar.bars()
    atom = firsts(listed)
    mine = next((b for b in atom if b["screen"] == s["screen"]), None)
    like = mine or next((b for b in atom if b["screen"] == 0), None) or next(iter(atom), None)
    edge = edge or free_edge(s, listed)
    look = bar.look(like) if like and style in ("", like.get("style")) else {"options": {}}
    style = style or (like or {}).get("style") or "islands"
    template = small(style) if mine else bar.template_of(like) if like else None
    r = bar.create(s["screen"], edge, thickness or bar_thickness(s), template, style, window={"lengthMode": "fit", "alignment": "center"} if mine else None)
    if "error" not in r:
        if look["options"]:
            bar.set_config([r["id"]], {"StyleOptions": json.dumps(look["options"])})
        if thickness:                       # (a size of its own: ensure() leaves it alone)
            reg = bar._registry()
            reg["sizes"][str(r["id"])] = bar_thickness(s)
            bar._save_registry(reg)
    return r


def delete(bar_id):
    """Atom bar `bar_id` goes for good. False: there was none."""
    return bar._shell(util.script("atombar-delete", container=bar.CONTAINER, id=int(bar_id))).strip() == "gone"


# ---------------------------------------------------------------- as they are, and again
def settings(ids):
    """{bar: {widget: [what each of that kind has set]}} of the bars `ids`."""
    return json.loads(bar._shell(util.script("atombar-settings", ids=ids, button=bar.buttons.WIDGET, internal=bar.INTERNAL)) or "{}")


def kept(ss, whole=False):
    """The Atom taskbars on the screens `ss`: [{id, on (its display), height, geometry, look, window}]. `whole`: with what's on each and what
    that has set (`template`, `settings`), so that one that goes can come back."""
    on = {s["screen"]: s["id"] for s in ss}
    listed = [b for b in bar.bars() if b["kind"] == "atom" and b["screen"] in on]
    out = [{"id": b["id"], "on": on[b["screen"]], "height": b.get("height"), "geometry": b.get("geometry"), "look": bar.look(b), "window": b.get("window") or {}} for b in listed]
    if whole:
        said = settings([b["id"] for b in listed])
        for k, b in zip(out, listed):
            k.update(template=bar.template_of(b), settings=said.get(str(b["id"])) or {})
    return out


def _place(k):
    """What of a kept taskbar's place isn't in its look."""
    w, mode = k["window"], k["look"]["window"].get("lengthMode")
    out = {"thickness": k["height"], "focusShortcut": w.get("focusShortcut")} | ({"offset": w.get("offset")} if mode != "fill" else {})
    return out | ({"minimumLength": w.get("minimumLength"), "maximumLength": w.get("maximumLength"), "length": w.get("maximumLength")} if mode == "custom" else {})


def differ(a, b):
    """Aren't they the same taskbars, on the same screens?"""
    said = lambda ks: sorted(json.dumps([k["on"], k["look"], _place(k), k.get("template")], sort_keys=True) for k in ks)
    return said(a) != said(b)


def _dress(k, now):
    """The taskbar `now` (kept() of it as it is) as `k` has it."""
    i = now["id"]
    if (t := k.get("template")) and t != now.get("template"):
        bar.apply(i, t, config=k.get("settings"))
    was, want_place = _place(now), _place(k)
    place = {n: v for n, v in want_place.items() if v is not None and was.get(n) != v}
    # exact pixel lengths live in _place(k), so wear() doesn't round them through `share`
    look = {x: v for x, v in k["look"].items() if x != "share"} if want_place.get("maximumLength") else k["look"]
    bar.wear({"id": i, "style": now["look"]["style"], "styleOptions": json.dumps(now["look"]["options"]), "window": now["window"], "geometry": now.get("geometry"),
              "location": now["window"].get("location")}, look, extra=place)


def back(want, ss, whole=False):
    """The Atom taskbars on the screens `ss` as `want` (kept()) has them. `whole`: which ones there are too: one that's gone is made again,
    one made since goes."""
    number = {s["id"]: s["screen"] for s in ss}
    want, there = [k for k in want if k["on"] in number], {k["id"]: k for k in kept(ss, whole)}
    pairs = [(k, there.pop(k["id"])) for k in want if k["id"] in there]
    left = [k for k in want if all(k is not p for p, _ in pairs)]
    for k in list(left):                            # (one that was made again has another number)
        if now := next((n for n in there.values() if n["on"] == k["on"]), None):
            pairs.append((k, there.pop(now["id"])))
            left.remove(k)
    for i in there if whole else ():
        delete(i)
    for k, now in pairs:
        _dress(k, now)
    for k in left:
        if whole and k.get("template"):
            r = bar.create(number[k["on"]], k["look"]["window"].get("location") or "bottom", k["height"], k["template"], k["look"]["style"], config=k["settings"])
            if "error" in r:
                raise ValueError(r["error"])
            if now := next((n for n in kept(ss, True) if n["id"] == r["id"]), None):
                _dress(k, now)
