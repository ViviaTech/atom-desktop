"""What stands on the desktop: a list of widgets for each screen (the setting desk.widgets). Each is an add-on's thing of the kind
"widget" (atom/addons), Atom's own ones too: the clock, the music card. What one has to set is desk.<its id>.<option>, for every
screen or for one; a second clock on the same screen is "clock-2", with settings of its own.

    on(screen)              the widgets of a screen, as they're set there
    company(ss)             the screen that has what needn't be on every one: the music card, the figures
    show.publish(ss)        where all of them stand and what they wear, for the shell (show.py; place.py finds the places)
    commands.py             `atom desk`

Whatever is drawn is QML: plasmoids/com.viviatech.desk shows what show.py writes."""
import re
from dataclasses import dataclass

from .. import options, util
from ..options.table import of_another

SEVERAL = re.compile(r"(.+)-(\d+)")


@dataclass(frozen=True)
class Widget:
    id: str             # as the list has it: "clock", "clock-2"
    thing: object       # the add-on's (atom/addons format.Thing)
    options: dict       # {name: value}, as they're used on its screen

    def __getitem__(self, name):
        return self.options.get(name)

    @property
    def size(self):
        """(width, height) in design pixels at its size 1; (): its face says (a clock)."""
        return () if self.thing["clock"] else self.thing["sizes"][str(self[self.thing["by"]]) if self.thing["by"] else ""]


def split(wid):
    """("clock", 2) of "clock-2"; ("clock", 0) of "clock"."""
    hit = SEVERAL.fullmatch(wid)
    return (hit[1], int(hit[2])) if hit else (wid, 0)


def named(wid):
    """The widget there is under that id (an add-on's thing), or None."""
    from .. import addons
    return addons.thing("widget", split(wid)[0])


def listed(screen=None, cfg=None):
    """The ids on a screen's list, each once (what isn't there any more too: its add-on may come back)."""
    return list(dict.fromkeys(w for w in options.get("desk.widgets", screen, cfg) if isinstance(w, str) and w))


def set_to(wid, screen=None, cfg=None):
    """The widget `wid` as it's set on `screen`, None when there's no such widget."""
    t, n = named(wid), split(wid)[1]
    cfg = util.settings() if cfg is None else cfg
    return t and Widget(wid, t, {o.path.rpartition(".")[2]: options.used(of_another(o, n) if n else o, cfg, screen) for o in t.options})


def on(screen=None, cfg=None):
    """The widgets of a screen, in the order of its list."""
    return [w for i in listed(screen, cfg) if (w := set_to(i, screen, cfg))]


def others():
    """[(widget, n)] of every second one there is on a screen: "clock-2" is ("clock", 2)."""
    cfg, out = util.settings(), {}
    each = cfg.get("screens")
    for data in (cfg, *(each.values() if isinstance(each, dict) else ())):
        some = (data.get("desk") or {}).get("widgets") if isinstance(data, dict) and isinstance(data.get("desk"), dict) else None
        out |= {split(w): 1 for w in (some if isinstance(some, list) else ()) if isinstance(w, str) and SEVERAL.fullmatch(w)}
    return list(out)


def perches():
    """{id: name} of the widgets a figure can sit on."""
    from .. import addons
    return {t.key: t.name for t in addons.things("widget") if t["perch"]}


def another(wid, there):
    """What a new `wid` is called on a list that has `there`: "clock-2" where there's a clock already."""
    key, n = split(wid)[0], 2
    if key not in there:
        return key
    while f"{key}-{n}" in there:
        n += 1
    return f"{key}-{n}"


def company(ss, cfg=None):
    """The screen (its connector) with the music card and the figures: the setting desk.media (a display id, or a connector) while
    it's plugged in; else the only screen; else one beside the main bar's screen (with two, the other one; with more, the biggest of
    those touching it)."""
    want = options.get("desk.media", cfg=cfg)
    if chosen := next((s for s in ss if want and want in (s.get("id"), s["name"])), None):
        return chosen["name"]
    if not ss:
        return ""
    area = lambda s: (s.get("w") or 0) * (s.get("h") or 0)
    main = next((s for s in ss if s["main"]), None)
    rest = [s for s in ss if s is not main]
    if not main or not rest:
        return max(ss, key=area)["name"]

    def gap(s):
        dx = max(s["x"] - (main["x"] + main["w"]), main["x"] - (s["x"] + s["w"]), 0)
        dy = max(s["y"] - (main["y"] + main["h"]), main["y"] - (s["y"] + s["h"]), 0)
        return max(dx, dy)
    near = [s for s in rest if gap(s) <= 2] or [min(rest, key=gap)]     # positions are rounded
    return max(near, key=area)["name"]


# ---------------------------------------------------------------- changing it
def lists(screens=None):
    """{screen: its list} of the screens (display ids) that are asked for; of None: everybody's, under None, and those of the screens
    that have one of their own."""
    if screens is None:
        cfg = util.settings()
        return {None: listed(None, cfg)} | {s: listed(s, cfg) for s in options.STORES["settings"].screens(cfg) if options.own("desk.widgets", s, cfg) is not None}
    return {s: listed(s) for s in screens}


def without(wids, screens=None, keys=False):
    """{screen: {setting: value}} that takes the widgets `wids` off lists(screens), for change(). What a second one on a screen was set
    to goes with it; the first one's stays, for when it's there again. `keys`: every one of that kind."""
    gone, out = lambda w: (split(w)[0] if keys else w) in wids, {}
    for s, there in lists(screens).items():
        if any(map(gone, there)):
            out[s] = {"desk.widgets": [w for w in there if not gone(w)]} | {
                of_another(o, n).path: None for w in there if gone(w) for t, n in [(named(w), split(w)[1])] if t and n for o in t.options}
    return out


def change(by_screen, words=None):
    """options.change() of {screen (None: every one): {setting: value}}, as one step to come back from. Returns what couldn't be done."""
    return options.change_all([(values, None if s is None else [s]) for s, values in by_screen.items()], words, keep=True)[1]


def forget(cfg, key):
    """Nothing in the settings `cfg` is about the widget `key` any more, on any screen (its add-on is gone)."""
    each = cfg.get("screens")
    for data in (cfg, *(each.values() if isinstance(each, dict) else ())):
        way, at = [], data if isinstance(data, dict) else {}
        *names, leaf = ["desk", *key.split(".")]
        for k in names:
            way.append((at, k))
            at = at.get(k) if isinstance(at.get(k), dict) else {}
        for k in [k for k in at if split(k)[0] == leaf]:
            del at[k]
        for over, k in reversed(way):                       # (what that leaves empty goes too)
            if over.get(k) == {}:
                del over[k]
