"""What wears the things of an add-on: the settings that name one, and showing those again when it changed, went or came back."""


def wearing(a):
    """{setting: the screens that have what `a` brings there (None: every one's)}."""
    from .. import options
    mine = {(t.kind, t.key) for t in a.things}
    return {o.path: at for o in options.TABLE if (of := getattr(o.kind, "things", ""))
            if (at := [s for v, s in _written(o) if (of, v) in mine])}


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
    from .. import deskclock, lock, options
    from ..options import effects
    if not (worn := wearing(a)):
        return []
    if a.of("face"):            # (in the files too: when it's the desktop that died with it, there are no screens to ask for)
        deskclock.mend(cfg)
        lock.refresh(cfg)
    return effects.run([options.Change(options.find(path), s, None, None) for path, at in worn.items() for s in at])
