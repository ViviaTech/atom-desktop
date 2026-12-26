#!/usr/bin/env python3
"""The lock screen's faces on any wallpapers, drawn by their real QML, as one picture (offscreen).

    tools/lock/sheet.py OUT.png [--size 2226x1252] [--faces monument,still,orbit] [--time 14:26] [--px 560] [--cols N]
                        [--no-depth] [--come MS] [--touched] IMG ...

One row per wallpaper, one column per face (--cols lays a single face out in N columns). With the depth model here
(the desk clock's depth effect or the lock screen's) the time stands behind the pictures' foreground: this runs itself
again in its venv for that."""
import argparse
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from atom import depth, lock, palette, util, walls  # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out")
    ap.add_argument("images", nargs="+")
    ap.add_argument("--size", default="2226x1252")
    ap.add_argument("--faces", default=",".join(lock.ORDER))
    ap.add_argument("--time", default="14:26")
    ap.add_argument("--px", type=int, default=560)
    ap.add_argument("--cols", type=int, default=0)
    ap.add_argument("--come", type=int, default=0, help="ms into the way in, instead of everything in its place")
    ap.add_argument("--no-depth", action="store_true")
    ap.add_argument("--touched", action="store_true")
    a = ap.parse_args()
    if not a.no_depth and depth.model_path().is_file() and not os.environ.get("ATOM_IN_VENV"):
        py = depth.VENV / "bin/python"
        if py.exists():
            os.execve(py, [str(py), *sys.argv], {**os.environ, "ATOM_IN_VENV": "1"})
    from PIL import Image, ImageDraw
    w, h = map(int, a.size.split("x"))
    faces, (hh, mm) = a.faces.split(","), map(int, a.time.split(":"))
    urls = {f["id"]: Path(f["path"]).as_uri() for f in lock.faces()}
    sess = None
    pw, ph = a.px, round(a.px * h / w)
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        lock.CACHE = tmp                                     # (places and masks of its own)
        jobs = []
        for i, img in enumerate(a.images):
            s = {"name": "sheet", "image": img, "w": w, "h": h, "display": {"scale": 1.0}}
            if os.environ.get("ATOM_IN_VENV"):
                sess = sess or depth.session(depth.model_path())
                lock.compute(img, s, depth.depth_of(img, s, sess))
                r = lock.found(img, s)
            else:
                r = {"places": lock.place(img, w, h), "masks": {}}
            d = {"w": w, "h": h, "picture": Path(img).resolve().as_uri(), "places": r["places"], "primary": palette_of(img),
                 "masks": {k: Path(m).as_uri() for k, m in r["masks"].items()}}
            for f in faces:
                jobs.append({"url": urls[f], "d": d, "weather": {"temp": 12, "sky": "Clear", "at": 4e9}, "hh": hh, "mm": mm,
                             "come": a.come, "away": not a.touched, "out": str(tmp / f"{i}-{f}.png"), "pw": pw, "ph": ph})
        util.write_if_changed(tmp / "jobs.json", json.dumps(jobs))
        env = {**os.environ, "QT_QPA_PLATFORM": "offscreen", "QT_QUICK_BACKEND": "rhi", "QSG_RHI_BACKEND": "opengl",
               "QML_XHR_ALLOW_FILE_READ": "1", "QT_FORCE_STDERR_LOGGING": "1"}
        r = subprocess.run(["qml6", str(ROOT / "tools/lock/sheet.qml"), "--", str(tmp / "jobs.json")], env=env, timeout=600,
                           capture_output=True, text=True)
        noise = [x for x in r.stderr.splitlines() if "SHEET done" not in x]
        if noise:
            print("\n".join(noise[:20]), file=sys.stderr)
        cols = a.cols or len(faces)
        rows = -(-len(jobs) // cols)
        sheet = Image.new("RGB", (cols * (pw + 6), rows * (ph + 6)), "#111")
        draw = ImageDraw.Draw(sheet)
        for i, j in enumerate(jobs):
            at = (i % cols * (pw + 6) + 3, i // cols * (ph + 6) + 3)
            if Path(j["out"]).is_file():
                sheet.paste(Image.open(j["out"]).convert("RGB"), at)
            face = Path(j["url"]).parent.name
            p = j["d"]["places"].get(face, {})
            draw.text((at[0] + 5, at[1] + 4), f"{Path(j['d']['picture']).stem[-12:]} {p.get('plane')} {p.get('contrast')}", fill="#f40")
        sheet.save(a.out)
        print(a.out)
    return r.returncode


def palette_of(img):
    """The wallpaper's accent (its palette's), or a plain blue when it can't be worked out here."""
    try:
        return palette.build_v2(palette.analyse(img), walls.shade({}) | {"light": False})["primary"]
    except Exception:
        return "#8ab4f8"


if __name__ == "__main__":
    sys.exit(main())
