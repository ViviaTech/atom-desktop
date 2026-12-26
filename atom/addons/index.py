"""What the shell and the pages read of the add-ons (qml/Rice/Things.qml):

    qml/Rice/things.js                  Atom's own, made from their addon.json (write_js(), with the other generated files); the
                                        files in it are named from the repo's root
    ~/.local/state/rice/addons.json     this machine's part: what "auto" comes to for each, the added ones, what of
                                        theirs can be used now, and what is left out and why

Both are {"addons": [of_addon()], "things": {kind: [of_thing()]}}."""
import json
from pathlib import Path

from .. import util
from ..options.table import EACH
from ..util import ROOT, STATE
from .kinds import KINDS, RUNS

JS = ROOT / "qml/Rice/things.js"
FILE = STATE / "addons.json"


def _said(d):
    return {k: v for k, v in d.items() if v not in (None, "", [], (), {}, False)}


def of_option(o):
    """An option as a page shows it and as the shell reads it (Prefs.near)."""
    k = o.kind
    names = k.of if getattr(k, "fixed", False) else None        # (what's installed is in here itself)
    return {"id": o.path.rpartition(".")[2], "path": o.path, "name": o.name} | k.js() | {"default": o.default} | _said(
        {"line": o.line, "words": o.words, "group": o.group, "hint": o.hint, "look": o.look, "hidden": o.hidden, "names": names, "dots": getattr(k, "dots", None), "thing": getattr(k, "things", ""),
         "unit": getattr(k, "unit", ""), "each": o.whose == EACH})


def _file(p):
    return str(p.relative_to(ROOT)) if p.is_relative_to(ROOT) else str(p)


def of_thing(t):
    """`file` (and what was made of it): from the repo's root, or a whole path."""
    made = {k: _file(v) if hasattr(v, "is_relative_to") else v for k, v in (KINDS[t.kind].made(t) or {}).items() if v}
    return made | {"key": t.key, "id": t.id, "addon": t.addon.id, "name": t.name} | _said(
        {"line": t.line, "icon": t.icon, "words": t.words, "file": _file(t.file) if t.file else "", "options": [of_option(o) for o in t.options]}) \
        | {k: _more(v) for k, v in t.more.items() if v not in ("", None, (), [], {}) or k == "windows"}


def _more(v):
    if isinstance(v, tuple) and v and hasattr(v[0], "kind"):        # (a style's `each`: options)
        return [of_option(o) for o in v]
    if isinstance(v, list) and v and str(v[0]).startswith("/"):     # (a button's `run`)
        return [_file(Path(v[0])), *v[1:]]
    return v


def of_addon(a):
    return {"id": a.id, "name": a.name, "own": a.own} | _said(
        {"line": a.line, "words": a.words, "icon": a.icon, "accent": a.accent, "by": "" if a.own else a.by, "version": a.version, "page": a.page,
         "picture": str(a.picture or ""), "core": a.core, "always": a.always, "settings": a.settings_page, "options": [of_option(o) for o in a.options],
         "brings": [[t.kind, t.key] for t in a.things], "widgets": [] if a.own else [t["widget"] for t in a.of("bar")], "runs": "" if a.own else RUNS[a.runs][0]}) | ({"starts": a.starts} if a.starts is not None else {})


def _whole(some, things):
    return {"addons": [of_addon(a) for a in some], "things": {k: got for k in KINDS if (got := [of_thing(t) for t in things if t.kind == k])}}


def js():
    from .. import material_kit
    from . import own
    row = lambda x: json.dumps(x, ensure_ascii=False)
    d = _whole(own(), [t for a in own() for t in a.things])
    return ("// Made by atom/addons/index.py from the addon.json of Atom's own things (at every change of the look): a change here is lost.\n.pragma library\n"
            f"var FRAME = {row(material_kit.frame_hash())}      // (qml/Atom/materials/frame.frag's)\n"
            "var ADDONS = [\n    " + ",\n    ".join(map(row, d["addons"])) + "\n]\nvar THINGS = {\n    "
            + ",\n    ".join(f"{row(k)}: [\n        " + ",\n        ".join(map(row, v)) + "\n    ]" for k, v in d["things"].items()) + "\n}\n")


def write_js():
    return util.write_if_changed(JS, js())


def here(cfg=None):
    """This machine's part."""
    from .. import modules
    from . import problems, store
    cfg = util.settings() if cfg is None else cfg
    d = _whole(store.added(), store.things(cfg))
    return {"auto": {a.id: modules.auto_on(a) for a in modules.discover()}} | d | {"left_out": [w for w, _ in problems()]}


def write(cfg=None):
    """What's here is written down, with the added materials built where they aren't (another frame than theirs, since an update)."""
    from .. import material_kit
    try:
        material_kit.sync()
    except Exception as e:      # (one of those must never stop a re-theme)
        util.warn("materials not built: %s", e)
    return util.write_if_changed(FILE, json.dumps(here(cfg), ensure_ascii=False, indent=1) + "\n")
