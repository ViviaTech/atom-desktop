#!/usr/bin/env python3
"""Lifecycle hook for the optional `claude` module (enable | disable | install [--dry] | uninstall [--dry] [--purge] | doctor)."""
import json
import shutil
import sys
from pathlib import Path

MOD_DIR = Path(__file__).resolve().parent
ROOT = MOD_DIR.parent.parent
for p in (str(MOD_DIR), str(ROOT)):
    if p not in sys.path:
        sys.path.insert(0, p)

import claude_hooks  # noqa: E402
from atom import util  # noqa: E402


CACHES = [Path.home() / ".cache" / n for n in ("clawd", "claude-usage.json", "claude-usage-poll.json")]


def _apply(dry=False, plan=claude_hooks.plan):
    path = claude_hooks.SETTINGS.resolve()
    done, blocked, notes = [], [], []
    try:
        new, what = plan(path.read_text() if path.exists() else "")
    except (OSError, ValueError):
        blocked.append(f"{claude_hooks.SETTINGS} isn't a JSON object: Clawd's hooks in it stay as they are")
        return {"done": done, "blocked": blocked, "notes": notes, "rewritten": [str(claude_hooks.SETTINGS)]}
    if new:
        done = [f"Claude Code: {w}" for w in what]
        if not dry:
            mode = path.stat().st_mode & 0o777 if path.exists() else 0o644
            util.write_if_changed(path, new)
            path.chmod(mode)
        notes.append("Claude Code reads its hooks when a session starts: restart open sessions (or review them in /hooks)")
    return {"done": done, "blocked": blocked, "notes": notes, "rewritten": [str(claude_hooks.SETTINGS)]}


def _uninstall(dry=False, purge=False):
    said = _apply(dry, claude_hooks.without)
    for c in [c for c in CACHES if purge and c.exists()]:
        said["done"].append(f"deleted {c}")
        if not dry:
            shutil.rmtree(c) if c.is_dir() else c.unlink()
    return said


def _doctor():
    todo = claude_hooks.missing()
    return [{
        "ok": not todo,
        "what": "Claude Code tells Clawd what it's doing (hooks in ~/.claude/settings.json)"
                + (f": {'; '.join(todo)}" if todo else ""),
        "fix": "rice.py install, then restart Claude Code",
    }]


def main(argv):
    cmd = argv[0] if argv else "enable"
    dry = "--dry" in argv[1:]
    if cmd == "enable":
        print(json.dumps(_apply(dry=False)))
    elif cmd == "disable":
        print(json.dumps({"done": [], "blocked": [], "notes": []}))
    elif cmd == "install":
        print(json.dumps(_apply(dry=dry)))
    elif cmd == "uninstall":
        print(json.dumps(_uninstall(dry, "--purge" in argv)))
    elif cmd == "doctor":
        print(json.dumps(_doctor()))
    else:
        raise SystemExit(f"usage: {Path(__file__).name} enable|disable|install [--dry]|uninstall [--dry] [--purge]|doctor")


if __name__ == "__main__":
    main(sys.argv[1:])
