#!/usr/bin/env python3
"""Lifecycle hook for the optional `gemini` module (enable | disable | install [--dry] | uninstall [--dry] [--purge] | doctor)."""
import json
import sys
from pathlib import Path

MOD_DIR = Path(__file__).resolve().parent
ROOT = MOD_DIR.parent.parent
for p in (str(MOD_DIR), str(ROOT)):
    if p not in sys.path:
        sys.path.insert(0, p)

import gemini_hooks  # noqa: E402
from atom import util  # noqa: E402


CACHES = [Path.home() / ".cache" / n for n in ("gemini-usage.json", "gemini/activity.json")]


def _apply(enabled=True, dry=False):
    done, blocked = [], []
    for path in gemini_hooks.hook_files():
        try:
            new, what = gemini_hooks.plan(path.read_text() if path.exists() else "", enabled=enabled)
        except (OSError, ValueError):
            blocked.append(f"{path} isn't a JSON object: Gemini hooks weren't updated")
            continue
        if not new:
            continue
        done += [f"Antigravity ({path}): {w}" for w in what]
        if not dry:
            util.write_if_changed(path, new)
    return {"done": done, "blocked": blocked, "notes": []}


def _uninstall(dry=False, purge=False):
    said = _apply(enabled=False, dry=dry)
    for c in [c for c in CACHES if purge and c.exists()]:
        said["done"].append(f"deleted {c}")
        if not dry:
            c.unlink()
    return said


def _doctor():
    todo = gemini_hooks.missing()
    return [{
        "ok": not todo,
        "what": "Antigravity tells Gemini when it's active (hooks in ~/.gemini/config/hooks.json)"
                + (f": {'; '.join(todo)}" if todo else ""),
        "fix": "rice.py install",
    }]


def main(argv):
    cmd = argv[0] if argv else "enable"
    dry = "--dry" in argv[1:]
    if cmd == "enable":
        print(json.dumps(_apply(enabled=True, dry=False)))
    elif cmd == "disable":
        print(json.dumps(_apply(enabled=False, dry=False)))
    elif cmd == "install":
        print(json.dumps(_apply(enabled=True, dry=dry)))
    elif cmd == "uninstall":
        print(json.dumps(_uninstall(dry, "--purge" in argv)))
    elif cmd == "doctor":
        print(json.dumps(_doctor()))
    else:
        raise SystemExit(f"usage: {Path(__file__).name} enable|disable|install [--dry]|uninstall [--dry] [--purge]|doctor")


if __name__ == "__main__":
    main(sys.argv[1:])
