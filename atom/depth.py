"""The depth effect: the wallpaper's foreground in front of what stands on it, as on the iPhone's and the Pixel's lock screens
(native module `depth`, off by default; `atom customize desktop`).

    1. Depth. A monocular depth model (Depth Anything V2 Small, int8 ONNX, Apache-2.0, ~27 MB, downloaded only
       when the effect is turned on) reads the wallpaper as each screen shows it (covered and cropped the way
       Plasma's image wallpaper does, `fit`) -> relative depth, 0 far .. 1 near. Anime scenery rarely has one
       subject; depth sees its layers (a figure, a tree, a skyline, a railing) where subject segmenters see
       nothing (docs/research/depth-clock.md has the comparison).
    2. Planes. The depth's natural splits (Otsu, two and three classes) are the planes a thing can stand at:
       everything nearer than the plane is in front of it.
    3. Placement (atom/faces.py, atom/desk/place.py). The quiet clock may sit BEHIND the top of a nearer layer instead of in an
       empty spot, the way Apple does it (`choose`): the date and status line go above the time, the foreground rises into the
       lower part of the digits, and only when
         - it covers COVER of the digits (a sensible amount: some, never most),
         - the top of the digits stays clear and no digit loses more than SLOT of itself (the time stays
           readable),
         - the date and status line stay clear of it (they are drawn in front of everything),
         - its outline there is a real step in depth (an object), not a slope (the ground, a sea),
         - and the spot is not much busier than the plain clock's (SLACK).
       Otherwise the plain clock, in its own spot (layout.py). One that's told to stand behind what's near needs less.
    4. The mask (`near`). In front of a plane, over the whole screen at its own pixels, with soft edges snapped to the picture's own
       edges by a guided filter: whatever stands at that plane is cut out where the foreground is, so the wallpaper Plasma draws
       shows through (the same picture as drawing the foreground over it, without a second copy of the wallpaper that would have to
       match it to the pixel).

    5. The picture apart (`apart`), for the Customize page: cut at its natural splits into a back and up to three pieces, each filled in
       where something nearer hid it, to be seen from the side with what stands between them.

Nothing here runs while theming: who places something reads what's on file (`there`, `near`) and queues the rest (`request`), and a
background job (bin/depth.py, its own venv with onnxruntime; nice, a few threads) reads and makes it, then has the desktop and the
lock screen placed again. Kept per wallpaper and screen size under ~/.cache/rice/depth/.

    depth.py status                         the job's state (setup, download progress), as JSON
"""
import hashlib
import os
import time
from pathlib import Path

from . import spots, util
from .util import CACHE, HOME, ROOT

ID = "depth"
VERSION = 3                     # bump when the masks change (cache keys)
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
DIR = Path(os.environ.get("ATOM_DEPTH_CACHE") or CACHE / "depth")   # (tests use their own)
STATUS = DIR / "status.json"    # the job's state, watched by the Customize page
QUEUE = DIR / "queue.json"      # screens waiting for a result
WIDE = 1600                     # how wide the pieces of a picture are made (they're only ever looked at small)
HERO_WIDE = 774                 # width of a game hero's depth map (greyscale PNG, hero's own proportions)

# The quiet clock in its depth arrangement (Quiet.qml, `depthMode`), as shares of the clock box's height: the
# date and status line above, the time below. Keep in step with the QML.
TIME_TOP = 0.55                 # the time row's top
TIME_SIZE = 0.36                # its font size (as Quiet.qml's timeSize)
DIGITS = (0.23, 0.98)           # Inter Display's digits inside the row, shares of the font size
TIME_W = 2.35                   # the time's width, in font sizes (HH:mm, Bold / Light / ExtraLight)
INFO = (0.12, 0.46)             # the date and status line
PAD = 0.07                      # the box's inner margin (Quiet.qml's pad: max(bh x PAD, 30 px))

COVER = (0.08, 0.30)            # how much of the digits the foreground may cover (under 8 %: a beam or
                                # a branch tip clipping the time, which reads as a glitch, not depth)
TOP_CLEAR = 0.30                # the digits' top share that stays (nearly) free of it
SLOT = 0.55                     # at most this much of any one digit
INFO_CLEAR = 0.03               # at most this much of the date and status line
SHARP = 0.6                     # share of its outline in the digits that must be a real step in depth
SLACK = 0.12                    # how much busier than the plain clock's spot a depth spot may be
IDEAL = 0.16                    # the cover it likes best
SEP = 0.12                      # how far apart what's near and what isn't are taken to be, for the masks' soft edge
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


def _raw(sess, pic):
    """Raw relative depth from `sess` for PIL RGB `pic` at the model's input size (float32, 2-D)."""
    import numpy as np
    a = np.asarray(pic, np.float32) / 255
    a = (a - np.array([0.485, 0.456, 0.406], np.float32)) / np.array([0.229, 0.224, 0.225], np.float32)
    x = np.ascontiguousarray(a.transpose(2, 0, 1)[None])
    return np.asarray(sess.run(None, {sess.get_inputs()[0].name: x})[0][0], np.float32)


def estimate(sess, pic):
    """Relative depth of a screen picture (PIL RGB at the model's input size): float32, 0 far .. 1 near."""
    import numpy as np
    d = _raw(sess, pic)
    lo, hi = np.percentile(d, 1), np.percentile(d, 99.5)
    return np.clip((d - lo) / max(hi - lo, 1e-6), 0, 1).astype(np.float32)


def _hero_input_size(iw, ih):
    w, h = input_size(iw, ih)
    cap = 2044                  # 146 * 14: full INPUT=518 up to ~4:1 banners; bounds extreme strips
    if max(w, h) > cap:
        s = cap / max(w, h)
        w = max(14, round(w * s / 14) * 14)
        h = max(14, round(h * s / 14) * 14)
    return w, h


def hero_near(img, sess):
    """Depth map of a game's hero picture: greyscale PIL Image, HERO_WIDE px wide in the hero's own
    proportions. Scales raw depth so percentiles 2 and 98 map to 0 and 255, then MaxFilter(19), then
    GaussianBlur(6.5). `sess` may be a session or a callable opening one (called only after `img` decodes)."""
    import numpy as np
    from PIL import Image, ImageFilter
    with Image.open(img) as im:
        pic = im.convert("RGB")
        iw, ih = pic.size
    if iw <= 0 or ih <= 0:
        raise ValueError(f"empty image: {img}")
    resized = pic.resize(_hero_input_size(iw, ih), Image.LANCZOS)
    d = _raw(sess() if callable(sess) else sess, resized)
    if not np.isfinite(d).all():
        raise ValueError(f"non-finite depth for {img}")
    lo, hi = np.percentile(d, (2, 98))
    norm = np.clip((d - lo) / max(float(hi - lo), 1e-6), 0.0, 1.0).astype(np.float32)
    out_h = max(1, round(ih * HERO_WIDE / iw))
    scaled = Image.fromarray(norm, "F").resize((HERO_WIDE, out_h), Image.BILINEAR)
    u8 = (np.clip(np.asarray(scaled, np.float32), 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)
    return Image.fromarray(u8, "L").filter(ImageFilter.MaxFilter(19)).filter(ImageFilter.GaussianBlur(6.5))


def make_hero_near(img, dest, sess):
    """Write `hero_near(img, sess)` atomically to `dest` if it does not already exist."""
    dest = Path(dest)
    if not dest.is_file():
        out = hero_near(img, sess)
        dest.parent.mkdir(parents=True, exist_ok=True)
        tmp = dest.with_name(f".{dest.stem}.{os.getpid()}.tmp.png")
        try:
            out.save(tmp, format="PNG", compress_level=1)
            tmp.replace(dest)
        except BaseException:
            tmp.unlink(missing_ok=True)
            raise
    return dest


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


def cut(d, told):
    """The plane something stands at when it's told what of the picture is in front of it, one of the picture's splits: "nearest" the last,
    "far" (all but that) the first, "behind" (what's near) the one in the middle. [plane], or [] where the picture has none."""
    ts = planes(d)
    i = {"nearest": len(ts) - 1, "far": 0, "behind": len(ts) // 2}[told]
    return ts[i:i + 1] if ts else []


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
    x0 = pad if align == "left" else cw - pad - tw if align == "right" else (cw - tw) // 2
    return {"digits": (d0, d1, x0, x0 + tw),
            "info": (round(ch * INFO[0]), round(ch * INFO[1]), pad, cw - pad)}


def choose(depth, cost, box, allowed, pull=0.08, anyhow=False, sides=("left", "right"), at=None):
    """The best spot for a cw x ch clock box behind a foreground layer, or None.

    depth: float (H', W') at any resolution over the screen; cost: the layout's cost per cell (H x W);
    box: (cw, ch) cells; allowed(x, y) -> bool grid mask (H-ch+1 x W-cw+1) of positions the layout allows; `sides`: which its
    words may go by. `anyhow`: it was told to stand behind what's there, so less will do.
    `at`: the planes it may stand at (planes(), all of them by itself).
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
    for p in planes(depth) if at is None else at:
        fg = (dc > p["t"]).astype(np.float64)
        edge = np.zeros_like(fg, bool)
        edge[:, 1:] |= fg[:, 1:] != fg[:, :-1]
        edge[:, :-1] |= fg[:, 1:] != fg[:, :-1]
        edge[1:] |= fg[1:] != fg[:-1]
        edge[:-1] |= fg[1:] != fg[:-1]
        sharp = edge & (rng >= max(0.05, 0.35 * p["sep"]))
        ii_fg, ii_e, ii_s = _ii(fg), _ii(edge.astype(float)), _ii(sharp.astype(float))
        ii_c, ii_bg, ii_cbg = _ii(cost), _ii(1 - fg), _ii(cost * (1 - fg))
        for align in sides:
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
            feas = ((cover >= 0.02) & (cover <= 0.55) & (top <= 0.4) & (slot <= 0.8) & (edges >= 2)) if anyhow else \
                   ((cover >= COVER[0]) & (cover <= COVER[1]) & (top <= 0.05) & (slot <= SLOT)
                    & (info <= INFO_CLEAR) & (edges >= 2) & (sharpn >= SHARP * edges))
            # how busy it is where the text sits: the date and status line, and the digits past the foreground
            busy = ((_sums(ii_c, ys, xs, i0, i1, ix0, ix1) + _sums(ii_cbg, ys, xs, d0, d1, x0, x1))
                    / np.maximum(ni + _sums(ii_bg, ys, xs, d0, d1, x0, x1), 1))
            # the side the layout would give this spot, or the other one for a little more
            other = right if align == "left" else ~right if align == "right" else np.zeros_like(right)
            score = busy + pullv + 1.5 * (cover - IDEAL) ** 2 + np.where(other, AGAINST, 0)
            score = np.where(feas & ok, score, np.inf)
            i = np.unravel_index(np.argmin(score), score.shape)
            if np.isfinite(score[i]) and (best is None or score[i] < best["score"]):
                best = {"x": int(xs[i[1]]), "y": int(ys[i[0]]), "t": p["t"], "sep": p["sep"],
                        "cover": float(cover[i]), "score": float(score[i]), "align": align}
    return best


def plain_score(cost, x, y, cw, ch, align, pull=0.08):
    """The plain clock's spot scored like `choose` scores its own: how busy it is under the time and the date
    and status line below it (Quiet.qml's usual arrangement), plus the pull upward."""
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


# ---------------------------------------------------------------------------------------------- on file

def model_path():
    return MODELS / MODEL["file"]


def enabled(cfg=None):
    from . import modules
    return modules.is_enabled(ID, cfg)


def installed():
    """Are the depth runtime (venv) and model already on disk? Never downloads anything."""
    return model_path().is_file() and (VENV / ".atom-depth").is_file() and (VENV / "bin/python").is_file()


def info(cfg=None):
    """For the Customize page: on or off, what turning it on downloads (MB) and whether that is here already."""
    return {"on": enabled(cfg), "modelMB": round(MODEL["size"] / 1e6), "runtimeMB": RUNTIME_MB,
            "installed": installed()}


def _screen_size(s):
    return device_size(s["w"], s["h"], spots.scale(s))


def map_of(img, s):
    """Where the depth of `img` as screen `s` shows it is kept, once it has been read."""
    st, (pw, ph) = Path(img).stat(), _screen_size(s)
    key = hashlib.sha1(f"{img}:{st.st_mtime}:{pw}x{ph}:{MODEL['sha256']}:{INPUT}".encode()).hexdigest()[:16]
    return DIR / f"{key}-depth.png"


def there(img, s):
    return map_of(img, s).is_file()


def depth_of(img, s, sess):
    """The depth map of `img` as screen s shows it, from the cache or from the model (`sess`: a session, or a function
    that opens one, called only when the model has to run)."""
    (pw, ph), path = _screen_size(s), map_of(img, s)
    if path.exists():
        return load_depth(path)
    d = estimate(sess() if callable(sess) else sess, picture(img, pw, ph, input_size(pw, ph)))
    save_depth(d, path)
    return d


def near(img, s, plane):
    """Where the picture of what's nearer than `plane` is kept: the whole screen in its own pixels, its alpha what stands in front.
    Everything at that depth on that picture shares it, the lock screen's clock too."""
    f = map_of(img, s)
    return f.with_name(f"{f.name.removesuffix('-depth.png')}-{VERSION}-{round(plane * 1000)}.png")


def make_near(img, s, plane, d):
    """near(), made where it isn't (`d`: the picture's depth). A second or two."""
    from PIL import Image
    f = near(img, s, plane)
    if not f.is_file():
        pw, ph = _screen_size(s)
        m = mask(img, d, pw, ph, (0, 0, pw, ph), plane, SEP)
        tmp = f.with_name(f".{f.stem}.{os.getpid()}.png")
        Image.merge("LA", (Image.new("L", (pw, ph), 255), Image.fromarray(m))).save(tmp, compress_level=1)
        tmp.replace(f)
    return f


def apart(img, s):
    """The picture in its pieces, far to near: [{"file", "t"}] (the first is all that's far, whole; then what's nearer than `t`, cut out).
    []: they haven't been made (make_apart)."""
    f = map_of(img, s)
    stem = f"{f.name.removesuffix('-depth.png')}-{VERSION}-part"
    back = f.with_name(stem + "0.png")
    if not back.is_file():
        return []
    some = sorted((int(p.stem.rsplit("-", 1)[1]) / 1000, p) for p in f.parent.glob(stem + "-*.png"))
    return [{"file": back, "t": 0.0}, *({"file": p, "t": t} for t, p in some)]


def make_apart(img, s, d):
    """apart(), made where it isn't (`d`: the picture's depth). A few seconds."""
    import numpy as np
    from PIL import Image, ImageFilter
    if done := apart(img, s):
        return done
    pw, ph = _screen_size(s)
    w, h = (WIDE, round(ph * WIDE / pw)) if pw > WIDE else (pw, ph)
    pic, ts = picture(img, w, h).convert("RGB"), [p["t"] for p in planes(d)]
    cuts = [mask(img, d, w, h, (0, 0, w, h), t, SEP) for t in ts]
    for i in range(len(cuts) - 2, -1, -1):                      # (what's nearer than one is nearer than those before it)
        cuts[i] = np.maximum(cuts[i], cuts[i + 1])
    f, a, rim = map_of(img, s), np.asarray(pic, np.float32), max(2, round(h * 0.006))
    stem = f"{f.name.removesuffix('-depth.png')}-{VERSION}-part"

    def keep(name, im):
        tmp = f.with_name(f".{name}.{os.getpid()}.tmp.png")
        im.save(tmp, compress_level=1)
        tmp.replace(f.with_name(name + ".png"))
    for i in range(len(cuts), -1, -1):                          # (the back last: with it they're all there)
        own = np.full((h, w), 255, np.uint8) if i == 0 else cuts[i - 1]
        # (an edge has the colours of both its sides: a little more than what's nearer goes, and its own rim is painted from further in)
        gone = np.asarray(Image.fromarray(cuts[i]).filter(ImageFilter.MaxFilter(2 * rim + 1)), np.float32) / 255 if i < len(cuts) else np.zeros((h, w), np.float32)
        if i:
            gone = np.maximum(gone, 1 - np.asarray(Image.fromarray(own).filter(ImageFilter.MinFilter(2 * (rim // 2) + 1)), np.float32) / 255)
        shown = a + (filled(a, 1 - gone) - a) * gone[..., None] if gone.any() else a
        im = Image.fromarray((np.clip(shown, 0, 255) + 0.5).astype(np.uint8))
        if i:
            im.putalpha(Image.fromarray(own))
        keep(f"{stem}-{round(ts[i - 1] * 1000)}" if i else stem + "0", im)
    return apart(img, s)


def filled(a, known):
    """The picture `a` (h x w x 3 floats) with what isn't `known` (h x w, 0..1) painted in from what's round it: each hole takes the colours
    at its edge, the softer the further in (halved till there's no hole, then back up)."""
    import numpy as np
    from PIL import Image

    def to(m, size, how):
        return np.stack([np.asarray(Image.fromarray(m[..., i].astype(np.float32), "F").resize(size, how)) for i in range(m.shape[2])], 2)
    m = np.concatenate([a * known[..., None], known[..., None]], 2).astype(np.float32)
    levels = [m]
    while min(m.shape[:2]) > 2 and m[..., 3].min() < 0.99:
        m = to(m, (max(1, m.shape[1] // 2), max(1, m.shape[0] // 2)), Image.BOX)
        m = m * np.minimum(1, 4 * m[..., 3:]) / np.maximum(m[..., 3:], 1e-6)          # (one known of four is enough to go by)
        levels.append(m)
    out = levels[-1][..., :3] / np.maximum(levels[-1][..., 3:], 1e-6)
    for m in reversed(levels[:-1]):
        out = m[..., :3] + to(out, (m.shape[1], m.shape[0]), Image.BILINEAR) * (1 - np.minimum(1, m[..., 3:]))
    return out


def lacks(img, s, planes):
    """Is there something for the job to do: the picture's depth, or what's nearer than one of `planes`?"""
    return not there(img, s) or any(not near(img, s, t).is_file() for t in planes)


def request(ss, apart=False):
    """Queue the pictures of screens `ss` for the background job, and start it (never waits for it). `apart`: in their pieces too."""
    want = [{"name": s["name"], "image": str(s["image"]), "w": s["w"], "h": s["h"], "display": {"scale": spots.scale(s)}} | ({"apart": True} if apart else {}) for s in ss]
    if not want:
        return False
    with util.locked("depth-queue"):
        names = {s["name"] for s in want}
        old = (util.load_json(QUEUE, {}) or {}).get("screens") or []
        for s in want:
            if any(o.get("apart") and (o.get("name"), o.get("image")) == (s["name"], s["image"]) for o in old):
                s["apart"] = True
        util.save_json(QUEUE, {"screens": want + [s for s in old if s.get("name") not in names]})
    start()
    return True


def tidy():
    """What was made of pictures nobody has looked at for two weeks goes."""
    for f in DIR.glob("*.png") if DIR.is_dir() else ():
        if time.time() - f.stat().st_mtime > spots.OLD:
            f.unlink(missing_ok=True)


def start():
    """Start the job (bin/depth.py), detached and gentle; it does nothing if one already runs."""
    import subprocess
    try:
        subprocess.Popen(["nice", "-n", "15", str(ROOT / "bin/depth.py"), "job"], stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    except OSError as e:
        util.warn("depth: can't start the job: %s", e)


def start_games():
    """Start the game-art depth job (bin/depth.py games), detached and gentle; it does nothing if one already runs."""
    import subprocess
    try:
        subprocess.Popen(["nice", "-n", "15", str(ROOT / "bin/depth.py"), "games"], stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    except OSError as e:
        util.warn("depth: can't start the game-art job: %s", e)


def status():
    return util.load_json(STATUS, {}) or {}


def set_status(**kv):
    s = dict(status(), **kv)
    util.save_json(STATUS, s)
    return s
