"""The nested bar tests' driver (run inside the nested session): every KDE panel there (tools/nested/bar-applets.sh
writes them as Atom's bars were before 2.0: KDE's panel, spacers, Panel Colorizer) becomes an Atom bar, as
atom/bar.py ensure() converts them on a real desktop; backups and config writes go to the nested folder.
    python3 tools/nested/atom_bars.py REPO N
Prints "converted [...]" and "applied True" once every bar took its widgets over."""
import json
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from atom import bar  # noqa: E402

bar.BACKUPS, bar.CONFIG = Path(sys.argv[2]) / "backups", Path(sys.argv[2]) / "config"
kde = sorted([b for b in bar.bars() if b["kind"] == "kde"], key=lambda b: b["screen"])
r = [bar.convert(b["id"]) for b in kde]
print("converted " + json.dumps(r))
print("applied", bool(r) and all(x.get("removed") for x in r))
