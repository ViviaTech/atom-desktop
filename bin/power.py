#!/usr/bin/env python3
"""Atom: shut down, restart, log out and sleep, so that they really happen (atom/power.py has the whole story).

    power.py shutdown|reboot|logout|sleep|hibernate
                                             what the power page runs; names what's in the way (a system update, what
                                             keeps the PC awake) and offers to go on all the same
    power.py switch                          lock this session and bring up the login screen, for somebody else
    power.py can                             what this PC can do besides, and who else is logged in (JSON, for the page)
    power.py blocks                          who blocks a shutdown or sleep now
    power.py arm | later | finish            the session's start and end (atom-plasma-power.service)
"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))   # (bin/..: the atom package)
from atom import power, util  # noqa: E402


def main(argv):
    cmd = argv[0] if len(argv) == 1 else ""
    if cmd in (*power.ASK, *power.SLEEP):
        return 0 if power.go(cmd) else 1        # (the power page asks KDE itself then)
    if cmd == "switch":
        return 0 if power.switch() else 1
    if cmd == "can":
        print(json.dumps(power.can()))
        return 0
    if cmd == "blocks":
        for what in ("shutdown", "sleep"):
            print(f"{what}: " + ("; ".join(map(power.says, power.blocks(what))) or "nothing blocks it"))
        return 0
    if cmd == "arm":
        power.arm()
        return 0
    if cmd == "later":
        return 0 if power.later() else 1
    if cmd == "finish":
        util.log("power: %s", power.finish())
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
