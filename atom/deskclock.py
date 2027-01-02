"""The Customize page's cards of the desktop's clock: how every face would stand on each screen. What the desktop shows is
atom/desk's."""
from pathlib import Path

from . import options, util


def last():
    """Every screen's places for all the faces."""
    return util.STATE / "desk-clock.json"


def current(cfg=None):
    return options.get("desk.clock.face", cfg=cfg)


def data(img, s, primary, cfg=None):
    """What the faces need on screen s's desktop."""
    from . import depth, faces
    from .desk import show
    deep = depth.enabled(cfg)
    where = faces.everywhere(img, s, "desktop", deep, faces.How(True, show.icons(), depth="auto" if deep else "front"))
    masks = {k: f.resolve().as_uri() for k, p in where.items() if p.get("plane") is not None and (f := depth.near(img, s, p["plane"])).is_file()}
    return {"w": s["w"], "h": s["h"], "primary": primary, "places": where, "masks": masks}


def publish(ss, pals, cfg=None):
    """(`pals`: the palettes, by connector)"""
    from . import spots
    cfg = util.settings() if cfg is None else cfg
    out = {}
    for s in ss:
        p, img = pals.get(s["name"]), s.get("image")
        if not p or not img or not s.get("w") or not s.get("h") or not Path(img).is_file():
            continue
        try:
            d = data(str(img), s, p["primary"], cfg)
            quiet = d["places"]["quiet"]
            out[s["name"]] = d | {"original": str(img), "scale": spots.scale(s), "picture": Path(p.get("_wallFit") or img).resolve().as_uri(),
                                  "quiet": {"clock": quiet["box"]} | {k: quiet[k] for k in ("ink", "align", "stacked")}}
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
            d.update(data(d["original"], {"name": n, "w": d["w"], "h": d["h"], "display": {"scale": d["scale"]}}, d["primary"], cfg))
    util.save_json(last(), old)


def info(cfg=None):
    """For the Customize page: the one in use, and the file its cards draw from (made here the first time)."""
    if not last().exists():
        from . import screens
        cfg = util.settings() if cfg is None else cfg
        ss = screens.screens(cfg)
        pals = {s["name"]: util.load_json(util.STATE / f"palette-{s['name']}.json") for s in ss}
        publish(ss, {n: p for n, p in pals.items() if isinstance(p, dict) and "primary" in p}, cfg)
    return {"current": current(cfg), "last": str(last())}
