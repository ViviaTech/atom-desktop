#!/usr/bin/env python3
"""Has the screen of a palette file wear these settings, whatever is chosen (`_set`: qml/Atom/Prefs.qml, get()).
    wear.py PALETTE [--bare] [--now] MATERIAL[,MATERIAL...] | '{"setting": value}' ...
One material is every place's; a list is the taskbar's, the launcher's, the panels', the windows' and the keyboard's. --bare: nothing
that's chosen lies over them. --now: with no fade between wallpapers. The file is replaced: a running shell takes it over."""
import json
import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from atom.options.table import BY_PATH, PLACES  # noqa: E402

ORDER = ("taskbar", "launcher", "panels", "windows", "keyboard")
ADDS = ("tint", "amount", "frost", "readable", "outline")


def wear(pal, *asked, bare=False):
    """The palette `pal` with those settings on, over what it wore."""
    now = dict(pal.get("_set") or {})
    if bare:
        now |= {f"{p}.{k}": BY_PATH[f"{p}.{k}"].default for p in PLACES for k in ADDS if f"{p}.{k}" in BY_PATH}
    for a in asked:
        if not a.startswith("{"):
            ms = a.split(",")
            a = {f"{p}.material": m for p, m in zip(ORDER, ms * len(ORDER) if len(ms) == 1 else ms)}
        now |= json.loads(a) if isinstance(a, str) else a
    if unknown := [k for k in now if k not in BY_PATH]:
        sys.exit(f"wear.py: Atom has no setting called {', '.join(unknown)}")
    return pal | {"_set": now}


if __name__ == "__main__":
    args = sys.argv[1:]
    flags = [args.pop(args.index(f)) for f in ("--bare", "--now") if f in args]
    f = Path(args[0])
    p = wear(json.loads(f.read_text()), *args[1:], bare="--bare" in flags)
    if "--now" in flags:
        p["_wallFade"] = {"ms": 0, "curve": "Linear"}
    new = f.with_name(f.name + ".new")
    new.write_text(json.dumps(p, indent=2) + "\n")
    os.replace(new, f)
