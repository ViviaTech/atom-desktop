"""The desk clock's depth effect: the wallpaper's foreground in front of the clock's time, as on the iPhone's
and the Pixel's lock screens (native module `depth`, off by default; Theme page > Desktop > Depth effect).

    1. Depth. A monocular depth model (Depth Anything V2 Small, int8 ONNX, Apache-2.0, ~27 MB, downloaded only
       when the effect is turned on) reads the wallpaper as each screen shows it (covered and cropped the way
       Plasma's image wallpaper does, `fit`) -> relative depth, 0 far .. 1 near. Anime scenery rarely has one
       subject; depth sees its layers (a figure, a tree, a skyline, a railing) where subject segmenters see
       nothing (docs/research/depth-clock.md has the comparison).
    2. Planes. The depth's natural splits (Otsu, two and three classes) are the planes the clock can stand on:
       everything nearer than the plane is in front of the clock.
    3. Placement. With the effect on, the clock may sit BEHIND the top of a nearer layer instead of in an empty
       spot, the way Apple does it: the date and status line go above the time (ClockWindow's depth
       arrangement), the foreground rises into the lower part of the digits, and only when
         - it covers COVER of the digits (a sensible amount: some, never most),
         - the top of the digits stays clear and no digit loses more than SLOT of itself (the time stays
           readable),
         - the date and status line stay clear of it (they are drawn in front of everything),
         - its outline there is a real step in depth (an object), not a slope (the ground, a sea),
         - and the spot is not much busier than the plain clock's (SLACK).
       Otherwise the plain clock, in its own spot (layout.place).
    4. The mask. In front of the chosen plane, at the screen's device pixels for the clock's box, with soft
       edges snapped to the picture's own edges by a guided filter: ClockWindow cuts the time out where the
       foreground is, so the wallpaper Plasma draws shows through (the same picture as drawing the foreground
       over the clock, without a second copy of the wallpaper that would have to match it to the pixel).

Nothing here runs while theming: screens.py reads finished results (`lookup`) and queues the rest
(`request`), and a background job (bin/depth.py, its own venv with onnxruntime; nice, a few threads) computes
them, then rewrites only `_layout` and `_depth` in the screens' palettes. Results are cached per wallpaper,
screen size and VERSION under ~/.cache/rice/depth/.

    depth.py status                         the job's state (setup, download progress, results), as JSON
    depth.py preview OUT.png IMG:WxH[@S] .. a sheet: the depth, the plane, the mask and a mock clock (venv)
"""
import hashlib
import json
import os
from pathlib import Path

from . import util
from .util import CACHE, HOME, ROOT

ID = "depth"
VERSION = 2                     # bump when depth maps, planes, placement or masks change (cache keys)
INPUT = 518                     # the model's input: shorter side, in multiples of 14 (its patch)
MODEL = {
    "name": "Depth Anything V2 Small",
    "file": "depth-anything-v2-small-int8.onnx",
    "url": "https://huggingface.co/onnx-community/depth-anything-v2-small/resolve/"
           "4472b7362082ad9968fee890ca0f1e5aca36b93d/onnx/model_quantized.onnx",
    "sha256": "fcf51f1b230362b28690bb9d1809bf0431f29cad20534e3f589bd7285547f20d",
    "size": 27258801,
    "license": "Apache-2.0",
    "credit": "Depth Anything V2 (Lihe Yang et al., 2024; github.com/DepthAnything/Depth-Anything-V2), "
              "ONNX export by onnx-community",
}
RUNTIME_MB = 51                 # the venv's pinned wheels (onnxruntime, numpy, Pillow, ...): download size
DATA = HOME / ".local/share/atom-plasma/depth"
VENV = DATA / "venv"
MODELS = DATA / "models"
REQUIREMENTS = ROOT / "atom/data/depth-requirements.txt"
DIR = Path(os.environ.get("ATOM_DEPTH_CACHE") or CACHE / "depth")   # (tests and previews use their own)
STATUS = DIR / "status.json"    # the job's state, watched by the Theme page
QUEUE = DIR / "queue.json"      # screens waiting for a result

# The clock in its depth arrangement (ClockWindow.qml, `depthMode`), as shares of the clock box's height: the
# date and status line above, the time below. Keep in step with the QML.
TIME_TOP = 0.55                 # the time row's top
TIME_SIZE = 0.36                # its font size (as ClockWindow's timeSize)
DIGITS = (0.23, 0.98)           # Inter Display's digits inside the row, shares of the font size
TIME_W = 2.35                   # the time's width, in font sizes (HH:mm, Bold / Light / ExtraLight)
INFO = (0.12, 0.46)             # the date and status line
PAD = 0.07                      # the box's inner margin (ClockWindow's pad: max(bh x PAD, 30 px))

COVER = (0.08, 0.30)            # how much of the digits the foreground may cover (under 8 %: a beam or
                                # a branch tip clipping the time, which reads as a glitch, not depth)
TOP_CLEAR = 0.30                # the digits' top share that stays (nearly) free of it
SLOT = 0.55                     # at most this much of any one digit
INFO_CLEAR = 0.03               # at most this much of the date and status line
SHARP = 0.6                     # share of its outline in the digits that must be a real step in depth
SLACK = 0.12                    # how much busier than the plain clock's spot a depth spot may be
IDEAL = 0.16                    # the cover it likes best
AGAINST = 0.03                  # a text side against the layout's rule for that spot (toward the screen's edge)


# ---------------------------------------------------------------------------------------------- the picture

def device_size(w, h, scale):
    """A screen's size in device pixels (as screens.wall_fit and Plasma's wallpaper size it)."""
    return max(1, round(w * scale)), max(1, round(h * scale))


def fit(iw, ih, pw, ph):
    """How Plasma's image wallpaper (Scaled and Cropped; plasma-workspace's TransientImage) puts an iw x ih
    picture on a pw x ph screen: it decodes it to cover the screen (never upscaled: a smaller picture stays
    as it is and the GPU stretches it), then shows a centred crop of that. Returns (tw, th, (x, y, w, h)):
    the decoded size and the crop shown, in decoded pixels."""
    if iw < pw or ih < ph:
        tw, th = iw, ih
    else:
        s = max(pw / iw, ph / ih)
        tw, th = round(iw * s), round(ih * s)
    cw = pw * th / ph                       # scaleAndCrop: the screen's shape, as big as fits
    ch = th
    if cw > tw:
        cw, ch = tw, ph * tw / pw
    cw, ch = round(cw), round(ch)
    return tw, th, ((tw - cw) // 2, (th - ch) // 2, cw, ch)


def picture(img, pw, ph, size=None):
    """The wallpaper as a pw x ph screen shows it (`fit`), at `size` (default: the screen's own pixels)."""
    from PIL import Image
    im = Image.open(img)
    iw, ih = im.size
    tw, th, (cx, cy, cw, ch) = fit(iw, ih, pw, ph)
    out = size or (pw, ph)
    im.draft("RGB", (max(out[0], 1) * 2, max(out[1], 1) * 2))   # JPEG: decode at a fraction when it can
    k = im.size[0] / iw                                       # (draft may have scaled it)
    im = im.convert("RGB")
    sx, sy = k * iw / tw, k * ih / th                          # decoded px -> this image's px
    box = (cx * sx, cy * sy, min((cx + cw) * sx, im.size[0]), min((cy + ch) * sy, im.size[1]))    # (rounding: never past it)
    return im.resize(out, Image.LANCZOS, box=box)


# ---------------------------------------------------------------------------------------------- depth

def session(path, threads=None):
    import onnxruntime as ort
    o = ort.SessionOptions()
    o.intra_op_num_threads = threads or max(1, min(4, (os.cpu_count() or 2) // 2))
    o.inter_op_num_threads = 1
    o.log_severity_level = 3
    return ort.InferenceSession(str(path), o, providers=["CPUExecutionProvider"])


def input_size(pw, ph):
    """The model's input for a pw x ph screen: the shorter side INPUT, both sides multiples of 14."""
    if pw >= ph:
        return max(14, round(pw * INPUT / ph / 14) * 14), INPUT
    return INPUT, max(14, round(ph * INPUT / pw / 14) * 14)


def estimate(sess, pic):
    """Relative depth of a screen picture (PIL RGB at the model's input size): float32, 0 far .. 1 near."""
    import numpy as np
    a = np.asarray(pic, np.float32) / 255
    a = (a - np.array([0.485, 0.456, 0.406], np.float32)) / np.array([0.229, 0.224, 0.225], np.float32)
    x = np.ascontiguousarray(a.transpose(2, 0, 1)[None])
    d = sess.run(None, {sess.get_inputs()[0].name: x})[0][0]
    lo, hi = np.percentile(d, 1), np.percentile(d, 99.5)
    return np.clip((d - lo) / max(hi - lo, 1e-6), 0, 1).astype(np.float32)


def save_depth(d, path):
    import numpy as np
    from PIL import Image
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp.png")
    Image.fromarray((np.clip(d, 0, 1) * 65535).astype(np.uint16)).save(tmp)
    tmp.replace(path)


def load_depth(path):
    import numpy as np
    from PIL import Image
    return np.asarray(Image.open(path), np.float32) / 65535


# ---------------------------------------------------------------------------------------------- planes

def otsu(d, classes=2, bins=64):
    """Thresholds splitting depth `d` into `classes` (2 or 3) with the least variance inside each."""
    import numpy as np
    h, _ = np.histogram(d, bins=bins, range=(0, 1))
    p = h / max(h.sum(), 1)
    c = (np.arange(bins) + 0.5) / bins
    w0, m0 = np.cumsum(p), np.cumsum(p * c)

    def between(i, j):         # weight x mean^2 of bins i..j-1
        w = w0[j - 1] - (w0[i - 1] if i else 0)
        m = m0[j - 1] - (m0[i - 1] if i else 0)
        return m * m / w if w > 1e-9 else 0.0
    if classes == 2:
        best = max(range(1, bins), key=lambda t: between(0, t) + between(t, bins))
        return [best / bins]
    best, where = -1, (1, 2)
    for i in range(1, bins - 1):
        for j in range(i + 1, bins):
            v = between(0, i) + between(i, j) + between(j, bins)
            if v > best:
                best, where = v, (i, j)
    return [where[0] / bins, where[1] / bins]


def planes(d):
    """The planes the clock can stand on: depth thresholds, each with how far its two sides lie apart."""
    out = []
    for t in sorted(set(otsu(d, 2) + otsu(d, 3))):
        near, far = d[d > t], d[d <= t]
        if near.size < d.size * 0.01 or far.size < d.size * 0.05:
            continue
        sep = float(near.mean() - far.mean())
        if sep >= 0.12 and all(abs(t - o["t"]) > 0.04 for o in out):
            out.append({"t": float(t), "sep": sep})
    return out


# ---------------------------------------------------------------------------------------------- placement

def _ii(a):
    import numpy as np
    return np.pad(a.cumsum(0).cumsum(1), ((1, 0), (1, 0)))


def _sums(ii, ys, xs, y0, y1, x0, x1):
    """Sums of the rectangle rows y0..y1, columns x0..x1 (offsets from each position) for every position
    (ys x xs grids), from an integral image."""
    Y, X = ys[:, None], xs[None, :]
    return ii[Y + y1, X + x1] - ii[Y + y0, X + x1] - ii[Y + y1, X + x0] + ii[Y + y0, X + x0]


def footprint(cw, ch, align):
    """The depth arrangement's parts inside a cw x ch cell box (offsets in cells): the digits (rows, cols)
    and the date and status line above them."""
    pad = max(round(ch * PAD), 4)
    tw = min(cw - 2 * pad, max(4, round(ch * TIME_SIZE * TIME_W)))
    d0 = round(ch * (TIME_TOP + TIME_SIZE * DIGITS[0]))
    d1 = max(d0 + 3, min(ch, round(ch * (TIME_TOP + TIME_SIZE * DIGITS[1]))))
    x0 = pad if align == "left" else cw - pad - tw
    return {"digits": (d0, d1, x0, x0 + tw),
            "info": (round(ch * INFO[0]), round(ch * INFO[1]), pad, cw - pad)}


def choose(depth, cost, box, allowed, pull=0.08):
    """The best spot for a cw x ch clock box behind a foreground layer, or None.

    depth: float (H', W') at any resolution over the screen; cost: the layout's cost per cell (H x W);
    box: (cw, ch) cells; allowed(x, y) -> bool grid mask (H-ch+1 x W-cw+1) of positions the layout allows.
    Returns {"x", "y", "t", "sep", "cover", "score", "align"} (cells) for the best feasible spot."""
    import numpy as np
    from PIL import Image
    H, W = cost.shape
    cw, ch = box
    if cw >= W or ch >= H:
        return None
    dimg = Image.fromarray(depth.astype(np.float32), "F")
    dc = np.asarray(dimg.resize((W, H), Image.BOX), np.float32)
    fine = np.asarray(dimg.resize((W * 4, H * 4), Image.BILINEAR), np.float32).reshape(H, 4, W, 4)
    rng = fine.max(axis=(1, 3)) - fine.min(axis=(1, 3))         # how much the depth steps inside each cell,
    dx, dy = np.abs(np.diff(dc, axis=1)), np.abs(np.diff(dc, axis=0))  # or to a neighbour (an edge on the grid)
    rng[:, 1:] = np.maximum(rng[:, 1:], dx)
    rng[:, :-1] = np.maximum(rng[:, :-1], dx)
    rng[1:] = np.maximum(rng[1:], dy)
    rng[:-1] = np.maximum(rng[:-1], dy)
    ys, xs = np.arange(H - ch + 1), np.arange(W - cw + 1)
    ok = allowed(ys, xs)
    right = (xs + cw / 2 > W * 0.62)[None, :]                    # the layout's own rule for the side
    pullv = pull * (ys + ch / 2)[:, None] / H
    best = None
    for p in planes(depth):
        fg = (dc > p["t"]).astype(np.float64)
        edge = np.zeros_like(fg, bool)
        edge[:, 1:] |= fg[:, 1:] != fg[:, :-1]
        edge[:, :-1] |= fg[:, 1:] != fg[:, :-1]
        edge[1:] |= fg[1:] != fg[:-1]
        edge[:-1] |= fg[1:] != fg[:-1]
        sharp = edge & (rng >= max(0.05, 0.35 * p["sep"]))
        ii_fg, ii_e, ii_s = _ii(fg), _ii(edge.astype(float)), _ii(sharp.astype(float))
        ii_c, ii_bg, ii_cbg = _ii(cost), _ii(1 - fg), _ii(cost * (1 - fg))
        for align in ("left", "right"):
            f = footprint(cw, ch, align)
            d0, d1, x0, x1 = f["digits"]
            n = (d1 - d0) * (x1 - x0)
            cover = _sums(ii_fg, ys, xs, d0, d1, x0, x1) / n
            t1 = d0 + max(1, round((d1 - d0) * TOP_CLEAR))
            top = _sums(ii_fg, ys, xs, d0, t1, x0, x1) / ((t1 - d0) * (x1 - x0))
            slot = np.zeros_like(cover)
            for k in range(4):                                   # HH:mm, about a quarter each
                a, b = x0 + (x1 - x0) * k // 4, x0 + (x1 - x0) * (k + 1) // 4
                slot = np.maximum(slot, _sums(ii_fg, ys, xs, d0, d1, a, b) / max(1, (d1 - d0) * (b - a)))
            i0, i1, ix0, ix1 = f["info"]
            ni = max(1, (i1 - i0) * (ix1 - ix0))
            info = _sums(ii_fg, ys, xs, i0, i1, ix0, ix1) / ni
            edges = _sums(ii_e, ys, xs, d0, d1, x0, x1)
            sharpn = _sums(ii_s, ys, xs, d0, d1, x0, x1)
            feas = ((cover >= COVER[0]) & (cover <= COVER[1]) & (top <= 0.05) & (slot <= SLOT)
                    & (info <= INFO_CLEAR) & (edges >= 2) & (sharpn >= SHARP * edges))
            # how busy it is where the text sits: the date and status line, and the digits past the foreground
            busy = ((_sums(ii_c, ys, xs, i0, i1, ix0, ix1) + _sums(ii_cbg, ys, xs, d0, d1, x0, x1))
                    / np.maximum(ni + _sums(ii_bg, ys, xs, d0, d1, x0, x1), 1))
            # the side the layout would give this spot, or the other one for a little more
            other = right if align == "left" else ~right
            score = busy + pullv + 1.5 * (cover - IDEAL) ** 2 + np.where(other, AGAINST, 0)
            score = np.where(feas & ok, score, np.inf)
            i = np.unravel_index(np.argmin(score), score.shape)
            if np.isfinite(score[i]) and (best is None or score[i] < best["score"]):
                best = {"x": int(xs[i[1]]), "y": int(ys[i[0]]), "t": p["t"], "sep": p["sep"],
                        "cover": float(cover[i]), "score": float(score[i]), "align": align}
    return best


def plain_score(cost, x, y, cw, ch, align, pull=0.08):
    """The plain clock's spot scored like `choose` scores its own: how busy it is under the time and the date
    and status line below it (ClockWindow's usual arrangement), plus the pull upward."""
    H = cost.shape[0]
    f = footprint(cw, ch, align)
    _, _, x0, x1 = f["digits"]
    _, _, ix0, ix1 = f["info"]
    d0, d1 = round(ch * (0.2 + TIME_SIZE * DIGITS[0])), round(ch * (0.2 + TIME_SIZE * DIGITS[1]))
    i0, i1 = d1, round(ch * 0.86)
    a = cost[y + d0:y + d1, x + x0:x + x1]
    b = cost[y + i0:y + i1, x + ix0:x + ix1]
    return float((a.sum() + b.sum()) / max(1, a.size + b.size)) + pull * (y + ch / 2) / H


# ---------------------------------------------------------------------------------------------- the mask

def guided(I, p, r, eps):
    """He et al.'s guided filter: `p` smoothed so its edges follow the guide `I` (2-D floats)."""
    from . import layout
    box = getattr(layout, "_box1", None) or _box1

    def mean(a):
        return box(box(a, r, 0), r, 1)
    mI, mp = mean(I), mean(p)
    a = (mean(I * p) - mI * mp) / (mean(I * I) - mI * mI + eps)
    b = mp - a * mI
    return mean(a) * I + mean(b)


def _box1(a, r, axis):
    """Mean over 2r+1 samples along one axis (edges extended)."""
    import numpy as np
    if r < 1:
        return a
    a = np.moveaxis(a, axis, 0)
    n = a.shape[0]
    p = np.concatenate([np.repeat(a[:1], r + 1, 0), a, np.repeat(a[-1:], r, 0)])
    c = np.cumsum(p, axis=0)
    return np.moveaxis((c[2 * r + 1:2 * r + 1 + n] - c[:n]) / (2 * r + 1), 0, axis)


def region(box, scale):
    """A logical box {x, y, w, h} in device pixels: (x0, y0, x1, y1), whole pixels covering it."""
    import math
    return (math.floor(box["x"] * scale), math.floor(box["y"] * scale),
            math.ceil((box["x"] + box["w"]) * scale), math.ceil((box["y"] + box["h"]) * scale))


def mask(img, depth, pw, ph, rect, t, sep):
    """The foreground in front of plane `t` inside device rect (x0, y0, x1, y1) of a pw x ph screen, 0..1,
    with soft edges that follow the picture's (uint8 array, rect's size)."""
    import numpy as np
    from PIL import Image
    x0, y0, x1, y1 = rect
    dh, dw = depth.shape
    sx, sy = dw / pw, dh / ph
    D = np.asarray(Image.fromarray(depth.astype(np.float32), "F").resize(
        (x1 - x0, y1 - y0), Image.BILINEAR, box=(x0 * sx, y0 * sy, x1 * sx, y1 * sy)), np.float64)
    soft = max(0.02, min(0.08, 0.25 * sep))
    p = np.clip((D - (t - soft)) / (2 * soft), 0, 1)
    p = p * p * (3 - 2 * p)
    pic = picture(img, pw, ph).crop((x0, y0, x1, y1))
    I = np.asarray(pic.convert("L"), np.float64) / 255
    r = max(2, round(ph * 0.004))
    q = np.clip(guided(I, p, r, 1e-3), 0, 1)
    q = np.clip((q - 0.2) / 0.6, 0, 1)                           # firm, with a pixel or two of soft edge
    return (q * q * (3 - 2 * q) * 255 + 0.5).astype(np.uint8)


# ---------------------------------------------------------------------------------------------- results

def depth_key(img, pw, ph):
    st = Path(img).stat()
    return hashlib.sha1(f"{img}:{st.st_mtime}:{pw}x{ph}:{MODEL['sha256']}:{INPUT}".encode()).hexdigest()[:16]


def result_key(img, s):
    from . import layout
    st = Path(img).stat()
    scale = float((s.get("display") or {}).get("scale", 1.0) or 1.0)
    raw = f"{img}:{st.st_mtime}:{s['w']}x{s['h']}@{scale}:{VERSION}:{layout.VERSION}"
    return hashlib.sha1(raw.encode()).hexdigest()[:16]


def model_path():
    return MODELS / MODEL["file"]


def enabled(cfg=None):
    from . import modules
    return modules.is_enabled(ID, cfg)


def lookup(img, s, cfg=None, force=False):
    """The finished result for screen s showing `img` ({"layout", "depth"}: depth None = the plain clock stays
    there), or None while there is none (the effect is off, or the job hasn't got to it). `force`: even off."""
    if not img or not s.get("w") or not s.get("h") or not (force or enabled(cfg)):
        return None
    try:
        r = util.load_json(DIR / f"{result_key(img, s)}.json")
    except OSError:
        return None
    if not isinstance(r, dict) or "layout" not in r:
        return None
    if r.get("depth") and not Path(r["depth"].get("mask", "")).is_file():
        return None
    return r


def palette_entries(r):
    """What a result puts in its screen's palette: `_layout` (the clock's spot) and `_depth` (the mask), or
    the plain clock's layout and no `_depth`."""
    return {"_layout": r["layout"], "_depth": r.get("depth") or None}


def apply(results):
    """Put finished results in the palettes of the screens that still show their wallpaper (the desk reads
    its palette live; turned off meanwhile: nothing). results: [(screen, result)]."""
    from . import deskclock
    if not results or not enabled():
        return 0
    util.hold_lock()
    changed = 0
    for s, r in results:
        f = util.STATE / f"palette-{s['name']}.json"
        p = util.load_json(f)
        if not isinstance(p, dict) or str(p.get("_wallpaper") or "") != str(r.get("image")):
            continue
        q = dict(p, **palette_entries(r))
        if q.get("_depth") is None:
            q.pop("_depth", None)
        q = deskclock.dress(q, s, r["image"])
        if q != p:
            changed += util.write_if_changed(f, json.dumps(q, indent=2) + "\n")
    deskclock.refresh()
    return changed


def info(cfg=None):
    """For the Theme page: on or off, what turning it on downloads (MB) and whether that is here already."""
    return {"on": enabled(cfg), "modelMB": round(MODEL["size"] / 1e6), "runtimeMB": RUNTIME_MB,
            "installed": model_path().is_file() and (VENV / ".atom-depth").is_file()}


def request(ss, cfg=None):
    """Queue the screens that have no result yet, the desk clock's (`desk`), its faces' (`faces`) or the lock screen's
    (`lock`), and start the background job (never waits for it)."""
    from . import deskclock, lock
    desk, locked = enabled(cfg), lock.depth_on(cfg)
    if not (desk or locked):
        return False
    want = []
    for s in ss:
        img = s.get("image")
        if not img or not s.get("w") or not s.get("h") or not Path(img).is_file():
            continue
        need = {"desk": desk and lookup(img, s, cfg) is None, "faces": desk and deskclock.found(img, s) is None,
                "lock": locked and lock.found(img, s) is None}
        if any(need.values()):
            want.append({"name": s["name"], "image": str(img), "w": s["w"], "h": s["h"], **need,
                         "display": {"scale": float((s.get("display") or {}).get("scale", 1.0) or 1.0)}})
    if not want:
        return False
    with util.locked("depth-queue"):
        names = {s["name"] for s in want}
        old = (util.load_json(QUEUE, {}) or {}).get("screens") or []
        util.save_json(QUEUE, {"screens": want + [s for s in old if s.get("name") not in names]})
    start()
    return True


def start():
    """Start the job (bin/depth.py), detached and gentle; it does nothing if one already runs."""
    import subprocess
    try:
        subprocess.Popen(["nice", "-n", "15", str(ROOT / "bin/depth.py"), "job"], stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    except OSError as e:
        util.warn("depth: can't start the job: %s", e)


def status():
    return util.load_json(STATUS, {}) or {}


def set_status(**kv):
    s = dict(status(), **kv)
    util.save_json(STATUS, s)
    return s


def depth_of(img, s, sess):
    """The depth map of `img` as screen s shows it, from the cache or from the model (`sess`: a session, or a function
    that opens one, called only when the model has to run)."""
    pw, ph = device_size(s["w"], s["h"], float((s.get("display") or {}).get("scale", 1.0) or 1.0))
    path = DIR / f"{depth_key(img, pw, ph)}-depth.png"
    if path.exists():
        return load_depth(path)
    d = estimate(sess() if callable(sess) else sess, picture(img, pw, ph, input_size(pw, ph)))
    save_depth(d, path)
    return d


def compute(img, s, sess, cfg=None):
    """Screen s's result for `img` (runs the model if its depth isn't cached): {"layout", "depth"} or
    {"layout", "depth": None} when the plain clock stays. Saves it under DIR."""
    from PIL import Image
    from . import layout
    w, h = s["w"], s["h"]
    scale = float((s.get("display") or {}).get("scale", 1.0) or 1.0)
    pw, ph = device_size(w, h, scale)
    d = depth_of(img, s, sess)
    placed = layout.place(img, w, h)
    cost, scene = placed["_cost"], placed["_scene"]
    plain = {k: v for k, v in placed.items() if not k.startswith("_")}     # (as screens.desk_layout keeps it)
    H, W = cost.shape
    c = plain["clock"]
    cw, ch, C = c["w"] // layout.CELL, c["h"] // layout.CELL, layout.CELL
    out = {"version": VERSION, "image": str(img), "screen": s["name"], "layout": plain, "depth": None}
    if h > w:                       # (portrait screens keep their own arrangement)
        return _save(img, s, out)
    ok = layout.allowed(W, H, cw, ch)          # (the layout's own rules: the clear area, never the upper left)
    pick = choose(d, cost, (cw, ch), lambda ys, xs: ok)
    if not pick or pick["score"] > plain_score(cost, c["x"] // C, c["y"] // C, cw, ch, plain["align"]) + SLACK:
        return _save(img, s, out)
    lay = place_at(scene, pick["x"], pick["y"], pick["align"], plain)
    rect = region(lay["clock"], scale)
    m = mask(img, d, pw, ph, rect, pick["t"], pick["sep"])
    mpath = DIR / f"{result_key(img, s)}-mask.png"
    tmp = mpath.with_name(mpath.name + ".tmp.png")
    Image.merge("LA", (Image.new("L", (m.shape[1], m.shape[0]), 255), Image.fromarray(m))).save(tmp)
    tmp.replace(mpath)
    out["layout"] = lay
    out["depth"] = {"mask": str(mpath), "box": lay["clock"], "region": list(rect), "scale": scale,
                    "plane": round(pick["t"], 3), "cover": round(pick["cover"], 3), "align": pick["align"]}
    return _save(img, s, out)


def place_at(scene, x, y, align, plain):
    """The layout with the clock at cell (x, y) in the depth arrangement: the music card moves only if the clock
    now covers it; the ink, the measures and the backing are the new spot's (`measure`)."""
    from . import layout
    C = layout.CELL
    c, m = plain["clock"], plain["media"]
    cw, ch, mw, mh = c["w"] // C, c["h"] // C, m["w"] // C, m["h"] // C
    lay = dict(plain, clock=dict(c, x=x * C, y=y * C), align=align, arrangement="depth")
    mx, my = m["x"] // C, m["y"] // C
    if mx < x + cw and x < mx + mw and my < y + ch and y < my + mh:
        mx, my = layout.best_box(scene.cost, mw, mh, taken=[(x, y, cw, ch)])
        lay["media"] = dict(m, x=mx * C, y=my * C)
    lay.update(measure(scene, x, y, cw, ch, align))
    lay["backing"] = layout.needs_backing(lay["busy"], lay["contrast"])
    return lay


def measure(scene, x, y, cw, ch, align):
    """layout.measure for the depth arrangement: what's under the date and status line and the digits."""
    import numpy as np
    from . import layout
    sub = layout.Scene.__new__(layout.Scene)        # (the same maps, cut to the box)
    for k in ("cost", "L", "Yhi", "Ylo"):
        setattr(sub, k, getattr(scene, k)[y:y + ch, x:x + cw])
    f = footprint(cw, ch, align)
    d0, d1, x0, x1 = f["digits"]
    i0, i1, ix0, ix1 = f["info"]
    text = [(x0, d0, x1, d1, 1.0), (ix0, i0, ix1, i1, 1.0)]
    busy = float(layout._rect_means(layout._sums(sub.cost), text + [(0, 0, cw, ch, 0.12)], 1, 1)[0, 0])
    yhi, ylo = (float(v[0, 0]) for v in layout.light_range(sub, text))
    cl, cd = layout.contrast(yhi, ylo, "light"), layout.contrast(yhi, ylo, "dark")
    ink = "dark" if cd > cl * 1.35 else "light"
    return {"ink": ink, "busy": round(busy, 3), "contrast": round(float(np.where(ink == "dark", cd, cl)), 2)}


def _save(img, s, out):
    util.save_json(DIR / f"{result_key(img, s)}.json", out)
    return out


# ---------------------------------------------------------------------------------------------- preview

def preview(out, specs, sess, width=960):
    """A sheet: per IMG:WxH[@scale], the screen with the clock where the depth effect puts it (the time cut
    out where the foreground is) or the plain clock, and the depth with the chosen plane beside it."""
    import numpy as np
    from PIL import Image, ImageDraw, ImageFont
    rows = []
    for spec in specs:
        img, size = spec.rsplit(":", 1)
        size, _, sc = size.partition("@")
        w, h = map(int, size.split("x"))
        scale = float(sc or 1)
        s = {"name": "preview", "w": w, "h": h, "display": {"scale": scale}}
        r = compute(img, s, sess)
        pw, ph = device_size(w, h, scale)
        k = width / pw
        shot = picture(img, pw, ph, (width, round(ph * k)))
        lay, dep = r["layout"], r["depth"]
        c = lay["clock"]
        bx, by, bw, bh = (round(v * scale * k) for v in (c["x"], c["y"], c["w"], c["h"]))
        ink = (245, 245, 250) if lay["ink"] == "light" else (20, 22, 28)
        text = Image.new("L", shot.size, 0)
        info = Image.new("L", shot.size, 0)
        dr, di = ImageDraw.Draw(text), ImageDraw.Draw(info)
        def f(st, px):
            face, index = _face(st)
            return ImageFont.truetype(face, max(6, round(px)), index=index)
        ts = bh * TIME_SIZE
        pad = max(bh * PAD, 30 * scale * k)
        right = lay["align"] == "right"
        hh, mm = "19", "36"
        parts = [(hh, f("Bold", ts)), (":", f("Light", ts)), (mm, f("ExtraLight", ts))]
        tw = sum(fn.getlength(t) for t, fn in parts)
        tx = bx + bw - pad - tw if right else bx + pad
        ty = by + bh * (TIME_TOP if dep else 0.2)
        for t, fn in parts:
            dr.text((tx, ty), t, fill=255, font=fn)
            tx += fn.getlength(t)
        fd = f("DemiBold", bh * 0.062)
        date = "WEDNESDAY  ·  17 DECEMBER"
        dw = fd.getlength(date)
        dy = by + bh * (0.13 if dep else 0.2 + TIME_SIZE * 1.12)
        di.text((bx + bw - pad - dw if right else bx + pad, dy), date, fill=200, font=fd)
        if dep:
            m = Image.open(dep["mask"]).getchannel("A")
            x0, y0, x1, y1 = dep["region"]
            full = Image.new("L", (pw, ph), 0)
            full.paste(m, (x0, y0))
            full = full.resize(shot.size, Image.BILINEAR)
            zone = Image.new("L", shot.size, 0)
            ImageDraw.Draw(zone).rectangle((0, round(by + bh * TIME_TOP), shot.width, shot.height), fill=255)
            cut = Image.fromarray((np.asarray(full, float) * np.asarray(zone, float) / 255).astype(np.uint8))
            text = Image.fromarray((np.asarray(text, float) * (1 - np.asarray(cut, float) / 255)).astype(np.uint8))
        shot.paste(Image.new("RGB", shot.size, ink), (0, 0), text)
        shot.paste(Image.new("RGB", shot.size, ink), (0, 0), info)
        d = ImageDraw.Draw(shot)
        d.rectangle((bx, by, bx + bw, by + bh), outline=(80, 255, 160) if dep else (255, 200, 80))
        dpath = DIR / f"{depth_key(img, pw, ph)}-depth.png"
        dm = load_depth(dpath)
        side = Image.fromarray((dm * 255).astype(np.uint8)).convert("RGB").resize((width // 2, round(ph * k / 2)))
        if dep:
            near = Image.fromarray(((dm > dep["plane"]) * 255).astype(np.uint8)).resize(side.size)
            side.paste(Image.new("RGB", side.size, (255, 60, 90)), (0, 0), near.point(lambda v: v // 3))
        label = (Path(img).name + "  " + (f"plane {dep['plane']} cover {dep['cover']}" if dep else "plain clock"))
        row = Image.new("RGB", (width + side.width + 8, max(shot.height, side.height) + 18), (12, 12, 14))
        row.paste(shot, (0, 18))
        row.paste(side, (width + 8, 18))
        ImageDraw.Draw(row).text((4, 2), label, fill=(255, 255, 255))
        rows.append(row)
    sheet = Image.new("RGB", (max(r.width for r in rows), sum(r.height + 6 for r in rows)), (0, 0, 0))
    y = 0
    for r in rows:
        sheet.paste(r, (0, y))
        y += r.height + 6
    sheet.save(out)
    return out


def _face(style):
    return util.font("Inter Display:style=" + style)
