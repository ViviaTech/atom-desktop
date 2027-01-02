"""What changes by itself with the hours: the next wallpaper (settings wallpaper.every, from, order, each) and the look of the day and
that of the night (settings day.*). atom-displayd runs tick() when something is due (`atom turns`, which says in how many seconds the
next thing is), at the start of the session (`atom turns login`), when the computer wakes up and when the settings change.

~/.local/state/rice/turns.json: when the wallpaper last turned, and which of the two looks was put on last ("light" | "dark"). A look
is put on when that changes, never again before: what a person changes in between stays."""
import math
import random
from datetime import datetime, timedelta
from pathlib import Path

from . import options, presets, util

LONGEST = 1800          # seconds: something looks again at least this often (a clock set, another time zone)
NOWHERE = (7 * 60, 19 * 60)     # minutes: the day, where nobody knows where this is


def _file():
    return util.STATE / "turns.json"


def state():
    v = util.load_json(_file(), {})
    return v if isinstance(v, dict) else {}


def _keep(**new):
    util.save_json(_file(), state() | new)


# ---------------------------------------------------------------- the sun
def sun(day, lat, lon):
    """When the sun rises and sets on `day` (a date) at a place, in minutes of the day in UTC; None where it doesn't (the poles)."""
    n = day.timetuple().tm_yday
    g = 2 * math.pi / 365 * (n - 1)
    drift = 229.18 * (0.000075 + 0.001868 * math.cos(g) - 0.032077 * math.sin(g) - 0.014615 * math.cos(2 * g) - 0.040849 * math.sin(2 * g))
    tilt = 0.006918 - 0.399912 * math.cos(g) + 0.070257 * math.sin(g) - 0.006758 * math.cos(2 * g) + 0.000907 * math.sin(2 * g)
    up = (math.cos(math.radians(90.833)) - math.sin(math.radians(lat)) * math.sin(tilt)) / (math.cos(math.radians(lat)) * math.cos(tilt))
    if not -1 <= up <= 1:
        return None
    half = math.degrees(math.acos(up)) * 4
    noon = 720 - 4 * lon - drift
    return noon - half, noon + half


def _here():
    """(latitude, longitude) of the weather's place, else of the time zone's city; None: nobody knows."""
    from . import place
    p = util.load_json(util.CACHE / "weather-place.json", {}) if options.get("weather.city") else {}
    p = p if isinstance(p, dict) and p.get("lat") is not None else place.here()
    return (p["lat"], p["lon"]) if p.get("lat") is not None and p.get("lon") is not None else None


def _minutes(text):
    h, m = text.split(":")
    return int(h) * 60 + int(m)


def day(at, cfg=None):
    """(from, until): the minutes of the day it's light between, on the day `at` is in, as the settings have it."""
    if options.get("day.when", cfg=cfg) == "times":
        return _minutes(options.get("day.from", cfg=cfg)), _minutes(options.get("day.to", cfg=cfg))
    where = _here()
    if not where:
        return NOWHERE
    if not (s := sun(at.date(), *where)):
        north = where[0] > 0
        return (0, 1440) if (4 <= at.month <= 9) == north else (0, 0)
    off = at.astimezone().utcoffset().total_seconds() / 60
    return tuple(int(m + off) % 1440 for m in s)


def side(at, cfg=None):
    """Which look `at` calls for: "light" or "dark"."""
    a, b = day(at, cfg)
    m = at.hour * 60 + at.minute
    return "light" if (a <= m < b if a <= b else m >= a or m < b) else "dark"


# ---------------------------------------------------------------- the two looks
def looks():
    """{what the settings call it: its name} of every look that can be one of the two: a person's, then Atom's."""
    return {p["name"]: p["name"] for p in presets.presets()} | {f"atom:{r['id']}": r["name"] for r in presets.READY}


def wear(which):
    """Puts on the look of the "light" or the "dark" side of the day. Returns its name; None when there's none chosen, or it's gone."""
    from . import screens, theme
    what = options.get(f"day.{which}")
    _keep(worn=which)
    if what.startswith("atom:"):
        if not (r := presets.ready(what[5:])):
            return None
        ss = screens.screens()
        util.hold_lock()
        presets.wear_ready(r, [s["id"] for s in ss], ss)
        return r["name"]
    if not what or not presets.find_preset(presets.presets(), what):
        util.log("the look for the %s side of the day (%s) isn't there", which, what or "none chosen")
        return None
    theme.pick("", "all", preset=what, quiet=True)
    return what


# ---------------------------------------------------------------- the next wallpaper
def _due(every, last, now):
    if every == "hour":
        return (now.date(), now.hour) != (last.date(), last.hour)
    return every == "day" and now.date() != last.date()


def moods():
    """{a wallpaper's file name: its mood} (atom/wallindex.py)."""
    from . import wallindex
    return {n: e.get("mood") for n, e in (util.load_json(wallindex.OUT, {}) or {}).get("walls", {}).items()}


def choose(ws, cur, order="mix", taken=(), pick=random.choice):
    """The one after `cur` among `ws` (files, by name): the next by name, or any, one no other screen has (`taken`) where it can be.
    None when there's no other."""
    others = [w for w in ws if w != cur]
    if not others:
        return None
    if order == "row":
        return next((w for w in others if cur and w.name > cur.name), others[0])
    return pick([w for w in others if w not in taken] or others)


def candidates(cur, source):
    from . import walls
    ws = walls.walls()
    if source == "some":
        stars = set(options.get("wallpaper.starred"))
        return [w for w in ws if w.name in stars] or ws
    if source == "mood" and cur:
        has = moods()
        return [w for w in ws if has.get(w.name) == has.get(cur.name)] or ws
    return ws


def turn():
    """Another wallpaper, by itself: on every screen the same, or each its own."""
    from . import screens, theme, walls
    _keep(turned=datetime.now().isoformat(timespec="seconds"))
    ss = screens.screens()
    source, order = options.get("wallpaper.from"), options.get("wallpaper.order")
    lead = presets.lead_screen(ss)
    each = options.get("wallpaper.each") and len(ss) > 1
    # (the one that colours everything comes last: it's what everything is made from again)
    for s in sorted(ss, key=lambda s: s["id"] == lead) if each else [next((s for s in ss if s["id"] == lead), None)]:
        if s is None:
            return
        cur = Path(s["image"]).resolve() if s["image"] else None
        ws = candidates(cur, source)
        fit = [w for w in ws if walls.portrait(w) == s["display"].get("portrait", False)] if each else ws
        if w := choose(fit or ws, cur, order, {Path(o["image"]).resolve() for o in ss if o["image"]}):
            theme.pick(str(w), s["name"] if each else "all", quiet=True)
            s["image"] = str(w)


# ---------------------------------------------------------------- when
def wants(cfg=None):
    """Is there anything that changes by itself?"""
    return options.get("wallpaper.every", cfg=cfg) not in ("off",) or options.get("day.on", cfg=cfg)


def tick(login=False, now=None):
    """Does what's due. Returns the seconds until something can be again, 0 when nothing ever is."""
    now = now or datetime.now()
    if not wants():
        return 0
    has = state()
    if options.get("day.on") and options.get("day.when") != "hand" and has.get("worn") != (which := side(now)):
        wear(which)
        has = state()
    every = options.get("wallpaper.every")
    try:
        last = datetime.fromisoformat(has["turned"])
    except (KeyError, ValueError, TypeError):
        last = None
        if every != "off":              # (just switched on: the one that's there has its hour)
            _keep(turned=now.isoformat(timespec="seconds"))
    if every == "login" and login or last and _due(every, last, now):
        turn()
    return until(now)


def until(now):
    """Seconds from `now` to the next thing that's due, LONGEST at most."""
    then = [LONGEST]
    midnight = now.replace(hour=0, minute=0, second=0, microsecond=0)
    if options.get("day.on") and options.get("day.when") != "hand":
        then += [(midnight + timedelta(minutes=m + d * 1440) - now).total_seconds() for m in day(now) for d in (0, 1)]
    if options.get("wallpaper.every") == "hour":
        then.append(3600 - now.minute * 60 - now.second)
    if options.get("wallpaper.every") == "day":
        then.append((midnight + timedelta(days=1) - now).total_seconds())
    return max(5, math.ceil(min(t for t in then if t > 0)) + 1)


def main(args):
    """`atom turns [login]`, `atom day [light|dark|toggle]`."""
    if args[:1] == ["day"]:
        want = (args[1:] or [""])[0]
        now = state().get("worn") or side(datetime.now())
        if want in ("light", "dark", "toggle"):
            name = wear(want if want != "toggle" else "dark" if now == "light" else "light")
            print(name or "there's no look for it: Customize › Whole look")
        elif want:
            raise SystemExit("atom day [light|dark|toggle]")
        else:
            print(now)
        return
    print(tick(login=args[1:] == ["login"]))


