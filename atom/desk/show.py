"""What the shell draws on each desktop: ~/.local/state/rice/desktop-<output>.json, read by plasmoids/com.viviatech.desk.

    {"format": 1, "screen": {"name", "id", "image", "w", "h", ...}, "company": bool, "theme": the look's name,
     "widgets": [{"id", "kind", "name", "url", "options", "box": {"x", "y", "w", "h"}, "align", "ink", "back": "none|shade|glass",
                  "u": its design pixel, "mask": what's near it, cut out of it ("": nothing), "figures": [{"key", "addon", "url", "when", "stands", "options"}],
                  "face": {"key", "url", "d"}      (a clock's)
                  "plate": what of its box is the glass round it,
                  "plane": the depth it stands at in the picture (what's nearer covers it; null: nothing does)
                  "line": true, "in": "clock"}],                       (it's a line of that one: no box of its own)
     "moves": the video that plays over the picture ("": it's a picture),
     "apart": [{"url", "t"}]}                   (the picture in its pieces, far to near, once somebody looked at it from the side: atom/depth.py apart)

It's written whenever a screen, its wallpaper or a setting of a widget changes. Two thirds of it are about where things stand
(place.py), which goes by the picture and is on file; the depth effect's part comes when its job has read the picture
(atom/depth.py, bin/depth.py), which then has this written again."""
from pathlib import Path

from .. import addons, depth, moving, options, spots, util
from . import company, on, place, split

FORMAT = 1
KEPT = ("name", "id", "label", "screen", "image", "x", "y", "w", "h", "main")


def file(name):
    return util.STATE / f"desktop-{name}.json"


def files():
    """{connector: what was written for it}, of the screens there were last."""
    out = {}
    for f in sorted(util.STATE.glob("desktop-*.json")):
        d = util.load_json(f)
        if isinstance(d, dict) and d.get("format") == FORMAT and isinstance(d.get("screen"), dict):
            out[d["screen"]["name"]] = d
    return out


def _uri(p):
    return Path(p).resolve().as_uri()


def _screen(s):
    return {k: s.get(k) for k in KEPT} | {"image": str(s.get("image") or ""), "display": {"scale": spots.scale(s)}}


def there(s, mine, cfg=None):
    """[(widget, is it a line of a clock's?, what it asks for its place)] of screen `s`. `mine`: it's the one with the company: the
    others have a line under their clock where that one has a card."""
    out = []
    for w in on(s.get("id"), cfg):
        line = w.thing["brief"] and (w["shows"] == "line" or w["shows"] == "auto" and not mine)
        out.append((w, line, place.asked(w, line, cfg)))
    return out


def stood(s, some):
    """{id: its place} of what there() says."""
    clock = any(w.thing["clock"] for w, _, _ in some)
    return place.stand(s, [a for w, line, a in some if not (line and clock)], icons())


def planes(s, mine, cfg=None):
    """The depths something on screen `s` stands at: what the job makes masks of (bin/depth.py)."""
    return sorted({p["plane"] for p in stood(s, there(s, mine, cfg)).values() if p.get("plane") is not None})


def icons():
    """Are there icons on the desktop? (Its folder, with something in it that isn't hidden.)"""
    import os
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


def _face(w, a, p, s, near, cfg):
    """How the clock `w` looks: its face, and all that goes by (qml/AtomLock/README.md)."""
    d = {"w": s["w"], "h": s["h"], "size": w["size"], "place": p, "near": near, "options": options.of_thing(a.face, cfg)}
    return {"key": a.face.key, "url": a.face.file.as_uri() if a.face.file else "", "d": d}


def _widgets(s, mine, cfg):
    some = there(s, mine, cfg)
    at, out = stood(s, some), []
    clock = next((w.id for w, _, _ in some if w.thing["clock"]), None)
    for w, line, a in some:
        e = {"id": w.id, "kind": w.thing.key, "name": w.thing.name, "url": w.thing.file.as_uri(), "options": w.options}
        if line:
            e["line"] = True
        if w.id not in at:
            out.append(e | {"in": clock})
            continue
        p, mask = at[w.id], ""
        if p.get("plane") is not None and not moving.moves(s["image"]) and (f := depth.near(s["image"], s, p["plane"])).is_file():
            mask = _uri(f)
        e |= {k: p[k] for k in ("box", "ink", "u")} | {"align": p.get("align", "center"), "hand": a.hand, "figures": []}
        back = place.resolved(w["back"] or "none", p)
        if a.face:
            itself = a.face.file and a.face["depth"]            # (it draws what's near in front of it, by the mask; from the others that's cut out)
            e["face"] = _face(w, a, p, s, mask if itself else "", cfg)
            mask = "" if itself else mask
            if a.face.file and w["back"] == "auto":             # (the big ones bring their own shade)
                back = "none"
        out.append(e | {"back": back, "mask": mask, "plane": p.get("plane")} | ({"plate": round(place.PLATE * p["u"])} if back == "glass" and not a.face else {}))
    return out


def _moves(s):
    """The video over the picture of screen `s`, or ""."""
    video = moving.moves(s["image"])
    return video.as_uri() if video else ""


def _apart(s):
    try:
        return depth.apart(s["image"], s) if s["image"] else []
    except OSError:                         # (the picture is gone)
        return []


def _figures(all_, mine, cfg):
    """Every figure sits on one widget of one screen: where it was put, else on a clock of the screen with the company. One that only
    says something needs a clock, which shows it."""
    order = sorted(all_, key=lambda n: n != mine)
    seats = [(split(e["id"])[0], e) for n in order for e in all_[n]["widgets"] if "box" in e]
    can = {t.key for t in addons.things("widget") if t["perch"]}
    seats = [(k, e) for k, e in seats if k in can]
    for f in addons.things("figure"):
        opts = options.of_thing(f, cfg)
        want = opts.get("at", "auto")
        seat = next((e for k, e in seats if k == want), None) if want != "auto" else \
            next((e for k, e in seats if "face" in e), next((e for _, e in seats), None) if f["stands"] else None)
        if seat:
            seat["figures"].append({"key": f.key, "addon": f.addon.id, "url": f.file.as_uri(), "when": f["when"], "stands": f["stands"], "options": opts})


def made(ss, cfg=None):
    """{connector: what it shows} of the screens `ss` (screens.screens()), from the settings as they are."""
    from .. import presets
    cfg = util.settings() if cfg is None else cfg
    ss = [_screen(s) for s in ss if s.get("w") and s.get("h")]
    mine = company(ss, cfg)
    try:
        theme = presets.current_theme(ss)
    except Exception as e:                  # (without a session there's no asking what the taskbars look like)
        util.warn("desk: which look it is can't be told: %s: %s", type(e).__name__, e)
        theme = ""
    all_ = {s["name"]: {"format": FORMAT, "screen": s, "company": s["name"] == mine, "theme": theme, "moves": _moves(s), "widgets": _widgets(s, s["name"] == mine, cfg),
                       "apart": [{"url": _uri(p["file"]), "t": p["t"]} for p in _apart(s)]} for s in ss}
    _figures(all_, mine, cfg)
    return all_


def publish(ss, cfg=None):
    """Has every screen of `ss` show it. Returns whether anything changed."""
    cfg = util.settings() if cfg is None else cfg
    with util.locked("desktop"):
        all_ = made(ss, cfg)
        changed = [n for n, d in all_.items() if util.save_json(file(n), d)]
    ask(all_, cfg)
    return bool(changed)


def again(cfg=None):
    """publish() for the screens there were last, without asking the session for them: a setting changed, an add-on did, or the depth
    job is done. False: there were none."""
    was = files()
    if was:
        publish([d["screen"] for d in was.values()], cfg)
    return bool(was)


def wants_depth(cfg=None):
    """Does anything on a desktop stand behind what's near in the picture, if it can?"""
    return depth.enabled(cfg) or any(a.depth not in ("auto", "front") for d in files().values() for _, _, a in there(d["screen"], d["company"], cfg))


def ask(all_, cfg=None):
    """Has the depth job read the pictures it hasn't yet, and make what's missing of them."""
    lack = []
    for d in all_.values():
        s, some = d["screen"], there(d["screen"], d["company"], cfg)
        if s["image"] and Path(s["image"]).is_file() and any(a.depth != "front" for _, _, a in some) \
                and depth.lacks(s["image"], s, [p["plane"] for p in stood(s, some).values() if p.get("plane") is not None]):
            lack.append(s)
    return depth.request(lack)


def apart(name):
    """Has the job take the picture of the screen `name` apart (its pieces are in the screen's file then). False: there's no such screen, or
    it shows none."""
    d = files().get(name)
    if not d or not d["screen"]["image"] or not Path(d["screen"]["image"]).is_file():
        return False
    return depth.request([d["screen"]], apart=True)


def tidy(here):
    """The files of screens that aren't there any more (`here`: the connectors that are) go."""
    for f in util.STATE.glob("desktop-*.json"):
        if f.stem.removeprefix("desktop-") not in here:
            f.unlink(missing_ok=True)
