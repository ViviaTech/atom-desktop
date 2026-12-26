#!/usr/bin/env python3
"""Desktops drawn whole and offscreen by their real QML: the wallpaper and every widget on it, as atom/desk/show.py wrote them.

    tests/desktop_sheet.py OUT.png [--home DIR] [--screens DP-1,...] [--px 1100] [--plain]

One picture per screen of the desktops there are (~/.local/state/rice/desktop-*.json, of this home or another), with their palettes, a
song playing and an evening's weather; `draw()` is what tests/test_desktop.py uses."""
import argparse
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
# (the scenes read their inputs over file:// XHR: plasmashell has it allowed, a bare qml6 like CI's doesn't)
ENV = dict(QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="rhi", QSG_RHI_BACKEND="opengl", QT_FORCE_STDERR_LOGGING="1", QML_XHR_ALLOW_FILE_READ="1",
           QML_IMPORT_PATH=f"{ROOT / 'qml'}:{ROOT / 'pkg/atom-native/build/qml'}:{Path.home() / '.local/lib/qt6/qml'}")
AT = 1797535200         # 2026-12-17 19:00 UTC: a little before the scene's time
WEATHER = {"place": "Lisbon", "updated": AT, "now": {"temp": 14, "feels": 12, "code": 3, "day": 0}, "hi": 17, "lo": 9,
           "hours": [{"h": h, "temp": t, "code": c, "day": 0, "pop": 10} for h, t, c in (("20", 13, 3), ("21", 12, 61), ("22", 12, 61), ("23", 11, 2), ("00", 11, 1), ("01", 10, 0))],
           "days": [{"date": f"2026-12-{17 + i}", "code": c, "hi": hi, "lo": lo} for i, (c, hi, lo) in enumerate(((3, 17, 9), (61, 15, 10), (80, 14, 8), (2, 15, 7), (0, 16, 6), (1, 17, 8), (45, 13, 9)))]}


def draw(job, home, out, timeout=60):
    """Runs tests/qml/desktop.qml on `job` in the home `home`; the pictures go to <out>0.png and on. ([what it said each time], stderr)"""
    with tempfile.TemporaryDirectory() as d:
        f = Path(d) / "job.json"
        f.write_text(json.dumps({"weather": WEATHER, "shots": [{}]} | job | {"out": str(out)}))
        run = subprocess.run(["qml6", str(ROOT / "tests/qml/desktop.qml"), "--", str(f)], env=dict(os.environ, HOME=str(home), XDG_RUNTIME_DIR=d, TZ="UTC", LC_ALL="en_GB.UTF-8", **ENV),
                             capture_output=True, text=True, timeout=timeout)
    return [json.loads(ln.split("desktop ", 1)[1]) for ln in run.stderr.splitlines() if "qml: desktop " in ln], run.stderr


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out")
    ap.add_argument("--home", default=str(Path.home()))
    ap.add_argument("--screens", default="")
    ap.add_argument("--px", type=int, default=1100)
    ap.add_argument("--plain", action="store_true", help="nothing plays")
    a = ap.parse_args()
    from PIL import Image
    state, pics = Path(a.home) / ".local/state/rice", []
    for f in sorted(state.glob("desktop-*.json")):
        d = json.loads(f.read_text())
        name, img = d["screen"]["name"], d["screen"]["image"]
        if a.screens and name not in a.screens.split(","):
            continue
        pal = next((json.loads(p.read_text()) for p in (state / f"palette-{name}.json", Path.home() / f".local/state/rice/palette-{name}.json") if p.is_file()), {})
        with tempfile.TemporaryDirectory() as t:
            wall = Path(t) / "wall.png"
            w, h = d["screen"]["w"], d["screen"]["h"]
            with Image.open(img) as im:
                im = im.convert("RGB")
                k = max(w / im.width, h / im.height)
                im = im.resize((max(w, round(im.width * k)), max(h, round(im.height * k))))
                x, y = (im.width - w) // 2, (im.height - h) // 2
                im.crop((x, y, x + w, y + h)).save(wall)
            said, err = draw({"desktop": d, "palette": pal, "picture": str(wall),
                              "shots": [{"player": None if a.plain else {"track": "Sparkle", "artist": "RADWIMPS"}, "wait": 3200}]}, a.home, f"{t}/shot")
            print(name, json.dumps(said, indent=None)[:3000])
            print("\n".join(ln for ln in err.splitlines() if "qml: desktop " not in ln)[:3000], file=sys.stderr)
            if (shot := Path(t) / "shot0.png").is_file():
                with Image.open(shot) as im:
                    pics.append(im.convert("RGB").resize((a.px, round(a.px * im.height / im.width)), Image.LANCZOS))
    if not pics:
        return "no desktops there"
    sheet = Image.new("RGB", (a.px, sum(p.height + 6 for p in pics)), "#111")
    y = 0
    for p in pics:
        sheet.paste(p, (0, y))
        y += p.height + 6
    sheet.save(a.out)
    print(a.out)


if __name__ == "__main__":
    sys.exit(main())
