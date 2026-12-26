#!/usr/bin/env python3
"""The lock screen's data for a nested session's screens (Virtual-0, Virtual-1), as atom/lock.py makes the real one:
OUT/<face>/{Data,Weather}.qml for each face named (all of them by default), from the palette in MAIN.json.

    lock-data.py OUT MAIN.json [face...]
"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from atom import lock  # noqa: E402

out, pal = Path(sys.argv[1]), json.load(open(sys.argv[2]))
lock.CACHE = out / "cache"
for face in sys.argv[3:] or [t.key for t in lock.faces()]:
    lock.DATA, lock.WEATHER = out / face / "Data.qml", out / face / "Weather.qml"
    screens = {}
    for n in ("Virtual-0", "Virtual-1"):
        s = {"name": n, "image": pal["_wallpaper"], "w": 1600, "h": 900, "display": {"scale": 1.0}}
        screens[n] = dict(lock.screen_data(s, dict(pal, _wallFit=None), {"lock": {"face": face, "depth": False}}), debug=True)
    lock.write_data(screens, "Virtual-0", {"lock": {"face": face, "depth": False}})
    lock.write_weather({"now": {"temp": 16, "code": 2}, "updated": 4e9})
