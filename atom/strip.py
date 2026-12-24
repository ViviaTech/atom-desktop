"""The strip at the top of every screen (Glimpse's: a pill for each open window; pushed against, the shelf of windows): what
can be chosen about it, the same on every screen. The bars share it in ~/.local/state/rice/glimpse.json and take it live.
Its size is the top bar's (settings top.size, `rice.py top size`)."""
from . import util

# what it's called here -> (its key in the file, its default, what it can be: values by name, True for on or off, (least, most))
CHOICES = {
    "show": ("showStrip", True, True),
    "look": ("glimpseStyle", "pills", {"pills": "pills", "line": "hairline"}),
    "height": ("stripHeight", 8, (3, 16)),
    "names": ("showNames", False, True),
    "pictures": ("thumbnails", True, True),
    "music": ("showMedia", True, True),
    "order": ("order", "alpha", {"name": "alpha", "screen": "screen", "recent": "recent"}),
    "hold": ("dwellDelay", 700, (100, 3000)),
}


def _path():
    return util.STATE / "glimpse.json"


def _file():
    v = util.load_json(_path(), {})
    return v if isinstance(v, dict) else {}


def now():
    """{choice: value} as the strip is."""
    have = _file()
    return {k: have.get(key, default) for k, (key, default, _) in CHOICES.items()}


def say(k, v):
    """A choice's value in the command's words."""
    kind = CHOICES[k][2]
    if kind is True:
        return "on" if v else "off"
    return next((w for w, x in kind.items() if x == v), str(v)) if isinstance(kind, dict) else str(v)


def parse(pairs):
    """KEY=VALUE words as {choice: value}; ValueError says what's wrong."""
    out = {}
    for p in pairs:
        k, eq, v = p.partition("=")
        if not eq or k not in CHOICES:
            raise ValueError(f"{p!r}: KEY=VALUE, KEY one of {', '.join(CHOICES)}")
        kind = CHOICES[k][2]
        if kind is True:
            if v not in ("on", "off"):
                raise ValueError(f"{k} is on or off")
            out[k] = v == "on"
        elif isinstance(kind, dict):
            if v not in kind:
                raise ValueError(f"{k} is one of {', '.join(kind)}")
            out[k] = kind[v]
        else:
            try:
                out[k] = max(kind[0], min(kind[1], int(v)))
            except ValueError:
                raise ValueError(f"{k} is a number from {kind[0]} to {kind[1]}") from None
    return out


def choose(values):
    """`values` ({choice: value}) from now on; the rest of the file (the app icons' own) stays."""
    util.save_json(_path(), {**_file(), **{CHOICES[k][0]: v for k, v in values.items() if k in CHOICES}}, indent=1)
