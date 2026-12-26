"""What wears the things of an add-on: the settings that name one, and showing those again when it changed, went or came back."""

DESK = ("widget", "figure", "face")         # (what can stand on the desktop: atom/desk)


def wearing(a):
    """{setting: the screens that have what `a` brings there (None: every one's)}."""
    from .. import desk, options
    mine, widgets = {(t.kind, t.key) for t in a.things}, {t.key for t in a.of("widget")}
    out = {o.path: at for o in options.every() if (of := getattr(o.kind, "things", "")) if (at := [s for v, s in _written(o) if (of, v) in mine])}
    if at := [s for v, s in _written(options.find("desk.widgets")) if any(desk.split(str(w))[0] in widgets for w in v)]:
        out["desk.widgets"] = at
    return out


def _written(o):
    """[(what's written of the setting, the screen; None: everybody's)]."""
    from .. import options
    kept = options.STORES[o.store]
    data = kept.load()
    return [(v, s) for s in ([None] if o.whose != options.OWN else []) + (kept.screens(data) if o.whose != options.ALL else [])
            if (v := kept.get(data, o, s)) is not None]


def again(a, cfg=None):
    """Whatever wears a thing of `a` shows it as it is now: another version of it, or what's worn without it while it's off (the
    settings keep its name). Returns what didn't work, in words."""
    from .. import lock, options
    from ..desk import show
    from ..options import effects
    if any(t.kind in DESK for t in a.things):       # (from what's on file: when it's the desktop that died with it, there are no screens to ask for)
        show.again(cfg)
        if a.of("face"):
            lock.refresh(cfg)
    some = [options.Change(options.find(path), s, None, None) for path, at in wearing(a).items() for s in at]
    return effects.run([c for c in some if c.option.applies != "desk"])
