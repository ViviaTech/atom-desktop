"""How the desktop's clock looks (settings desk.clock; Theme page > Desktop, `rice.py desk clock NAME`).

"quiet" is the small clock on a calm corner of the wallpaper (plasmoids/com.viviatech.desk ClockWindow, placed by
atom/layout.py). The others are the lock screen's faces, the built-in ones and yours (atom/lock.py, qml/AtomLock), drawn
on the desktop by the same QML (FaceWindow): the time as they have it, nothing dimmed, and every click goes through to the
desktop.

A screen that wears a face has it in its palette, next to the quiet clock's `_layout`:

    _clock = {"face": id, "url": its QML, "d": {"w", "h", "primary", "places", "masks"}}        (qml/AtomLock/README.md)

with the music card's place beside that face in `_layout.media`. The places are lock.place()'s for a desktop: off the upper
left, which is the icons'. The depth effect is the desk clock's own (module `depth`): its job finds these places and masks
too (`found()`), and then puts them in the palettes (`dress()`).
"""
import os
from pathlib import Path

from . import addons, lock, options, util

QUIET = "quiet"


def last():
    """Every screen's places for all the faces, for the Theme page's cards."""
    return util.STATE / "desk-clock.json"


def styles():
    """Every look there is (atom/addons): the quiet clock, which has no file of its own, then the faces."""
    return [t for t in addons.things("face") if "desktop" in t["where"]]


def current(cfg=None):
    return options.get("desk.clock", cfg=cfg)


def face(cfg=None):
    """The face the desktop's clock wears; None: it's the quiet one."""
    return next((t for t in styles() if t.key == current(cfg) and t.file), None)


def icons():
    """Are there icons on the desktop? (Its folder, with something in it that isn't hidden.)"""
    home, d = Path(util.HOME), None
    f = Path(os.environ.get("XDG_CONFIG_HOME") or home / ".config") / "user-dirs.dirs"
    try:
        line = next(x for x in f.read_text().splitlines() if x.strip().startswith("XDG_DESKTOP_DIR="))
        d = Path(line.split("=", 1)[1].strip().strip('"').replace("$HOME", str(home)))
    except (OSError, StopIteration, UnicodeDecodeError):
        d = home / "Desktop"
    try:
        return d != home and any(not x.name.startswith(".") for x in d.iterdir())
    except OSError:
        return False


def variant():
    """lock.place()'s `desk` for this desktop."""
    return "icons" if icons() else "desk"


def found(img, s):
    """What the depth job found for the faces on this desktop, None before it ran."""
    return lock.found(img, s, variant())


def places(img, s, cfg=None):
    """(places, masks) on screen s's desktop: the depth job's when the effect is on and it's done, else the plain ones."""
    from . import depth
    if depth.enabled(cfg) and (r := found(img, s)):
        return r["places"], r["masks"]
    return lock.plain(img, s, variant()), {}


def prime(img, s, scene):
    """Work the plain places out while the picture is read anyway (screens.desk_layout), so a new face is there at once."""
    try:
        lock.plain(img, s, variant(), scene)
    except Exception as e:
        util.warn("desk clock: no places for %s on %s: %s: %s", Path(img).name, s.get("name"), type(e).__name__, e)


def data(img, s, primary, cfg=None):
    """What a face needs on screen s's desktop."""
    where, masks = places(img, s, cfg)
    return {"w": s["w"], "h": s["h"], "primary": primary, "places": where, "masks": {k: Path(m).resolve().as_uri() for k, m in masks.items()}}


def dress(p, s, img, cfg=None):
    """Screen s's palette `p` (which has the quiet clock's `_layout` and `_depth`) with the face its clock wears."""
    p = {k: v for k, v in p.items() if k != "_clock"}
    f = face(cfg)
    if not f or not img or not s.get("w") or not s.get("h") or not p.get("_layout"):
        return p
    try:
        d = data(img, s, p["primary"], cfg)
    except Exception as e:                      # (a picture that can't be read: the quiet clock stays)
        util.warn("desk clock: %s on %s: %s: %s", f.key, s.get("name"), type(e).__name__, e)
        return p
    at = d["places"].get(f.key) or d["places"]["still"]       # (one of yours says itself whose place it takes: often Still's)
    p.pop("_depth", None)
    return dict(p, _layout=dict(p["_layout"], media={k: at["media"][k] for k in "xywh"}, mediaAlign=at["media"]["align"]),
                _clock={"face": f.key, "url": f.file.as_uri(), "d": dict(d, options=options.of_thing(f, cfg))})


def publish(ss, pals, cfg=None):
    """Every screen's places, for the Theme page's cards (`pals`: the palettes, by connector)."""
    cfg = util.settings() if cfg is None else cfg
    out = {}
    for s in ss:
        p, img = pals.get(s["name"]), s.get("image")
        if not p or not img or not s.get("w") or not s.get("h") or not Path(img).is_file():
            continue
        try:
            lay = p.get("_layout") or {}
            out[s["name"]] = dict(data(str(img), s, p["primary"], cfg), original=str(img), scale=lock._scale(s),
                                  picture=lock._uri(p.get("_wallFit") or img),
                                  quiet={k: lay.get(k) for k in ("clock", "ink", "align", "stacked")})
        except Exception as e:
            util.warn("desk clock: no card for %s: %s: %s", s["name"], type(e).__name__, e)
    return util.save_json(last(), {"main": next((s["name"] for s in ss if s.get("main")), ""), "screens": out})


def refresh(cfg=None):
    """The same from what's on file, with what the depth job just found."""
    cfg = util.settings() if cfg is None else cfg
    old = util.load_json(last(), {})
    if not isinstance(old, dict) or not isinstance(old.get("screens"), dict):
        return
    for n, d in old["screens"].items():
        if Path(d["original"]).is_file():
            d.update(data(d["original"], lock._screen(d, n), d["primary"], cfg))
    util.save_json(last(), old)


def mend(cfg=None):
    """The screens' palettes with the face as it is now: the file of its newest version, or none where it can't be worn any more."""
    f = face(cfg)
    for path in util.STATE.glob("palette-*.json"):
        p = util.load_json(path)
        c = p.get("_clock") if isinstance(p, dict) else None
        if not isinstance(c, dict) or f and (c.get("face"), c.get("url")) == (f.key, f.file.as_uri()):
            continue
        del p["_clock"]
        util.save_json(path, p | ({"_clock": c | {"url": f.file.as_uri()}} if f and c.get("face") == f.key else {}))


def info(cfg=None):
    """For the Theme page: the one in use, and the file its cards draw from (made here the first time)."""
    if not last().exists():
        from . import screens
        cfg = util.settings() if cfg is None else cfg
        ss = screens.screens(cfg)
        pals = {s["name"]: util.load_json(util.STATE / f"palette-{s['name']}.json") for s in ss}
        publish(ss, {n: p for n, p in pals.items() if isinstance(p, dict) and "primary" in p}, cfg)
    return {"current": current(cfg), "last": str(last())}
