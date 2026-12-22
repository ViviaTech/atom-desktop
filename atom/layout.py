"""Composition-aware placement of the desktop widgets: where on a wallpaper, as a screen shows it,
the clock block (and the music card under it) sit, in which ink, and whether the clock needs a backing.

The wallpaper is covered and cropped to the screen like Plasma does, then read the way text sees it
(`analyse`, maps per 8 px cell, from samples every 2 px):
  fine      texture finer than the small type (foliage, grain, glitter, hatching): how much of a cell
            moves at all, so a few stars count less than a whole hedge
  mid       structure at the scale of the glyphs (branches, windows, outlines, a face's features)
  subject   what stands out from the frame's background: colour distinct from the calm colour that
            reaches the frame's edges, behind a barrier of change on every path there (minimum
            barrier distance: a face inside its hair, a figure against the sky)
  lum       relative luminance (and its soft maximum and minimum), for the ink's contrast
A candidate box is judged on the parts of it the text covers (`footprint`: the time, the date and the
status line weigh more than the room around them), plus:
  spread    how much the light changes under the text (a horizon, a sunset's edge: half the time on
            sky, half on sea)
  contrast  the contrast left for the ink at the brightest (light ink) or darkest (dark ink) of it:
            under 4.5:1 costs, under 3:1 costs a lot
  halo      how calm the space around the box is (negative space: a clock wants room, not a gap)
and a little pull toward the upper part of the screen. The box goes where that is lowest, clear of the
top band, the bar and the upper-left quadrant (the user keeps that for shortcuts and work: nothing may
sit there). Ink: light text unless dark text reads clearly better there.

The measures under the chosen box decide whether the clock gets a backing (ClockWindow's soft frost,
settings desk.backing "auto"): `busy` (0 calm .. 1 busy) over BUSY, or `contrast` under CONTRAST.

Portrait screens get a stacked clock (the hours over the minutes; `stacked`) in a tall box; tiny screens
keep a readable minimum and the clock trims what doesn't fit (ClockWindow).

    layout.place(img, w, h) -> {"clock": {"x", "y", "w", "h"}, "media": {...}, "ink": "light"|"dark",
                                "align": "left"|"right", "stacked": bool,
                                "busy": 0..1, "contrast": ratio, "backing": bool}   (logical px of that screen)
    layout.py preview OUT.png IMG:WxH [IMG:WxH ...]          overlay sheet (cost heat, boxes, a mock clock)

Another mode (the depth effect, say) reuses the pieces: `analyse` (the maps), `cost_map`, `footprint`,
`box_scores` (a score per position for any footprint), `measure`, and `place(..., scorer=fn)` with its
own scoring of the same scene.

numpy and Pillow are imported where they're used: rice.py imports this module for every command.
"""
from . import util

VERSION = 8                 # bump when the placement changes (rice.py caches layouts by it)
CELL = 8                    # logical px per cell
SUB = 2                     # logical px per analysis sample (fine texture lives under a cell)
# Sizes are shares of the screen's 16:9 equivalent (as wide as the screen, at most 16:9 of its height): on a
# 16:9 screen that's the screen itself; an ultrawide one gets the block of the 16:9 screen inside it (no
# stretched clock). A portrait screen stacks the clock (STACK: shares of its width) instead.
CLOCK = (0.25, 0.20)        # the clock block (a module's figure's room, time, date, status, hourly strip)
STACK = (0.30, 0.40)        # the stacked clock on a portrait screen (hours over minutes), shares of its width
MEDIA = (0.20, 0.085)       # the music card
MIN_H = 112                 # logical px: the clock block never gets shorter (tiny screens trim instead)
TOP, BOTTOM, SIDE = 0.07, 0.13, 0.035    # kept clear: the top band, the bar, the edges
BUSY, CONTRAST = 0.32, 4.0  # past these (busy over, contrast under) the clock asks for its backing, and
NEAR = (0.24, 5.0)          # ... past both of these together
BACKINGS = ("off", "auto", "always")      # settings desk.backing: never, when the spot needs it (default), always
DATES = ("auto", "short", "long", "off")   # settings desk.date: full on a wide clock and short on a stacked one
                                          # (default), always short, full wherever it fits, none
INK_LIGHT, INK_DARK = 0.91, 0.012        # Tokens.neutral light / dark as relative luminance
HI, LO = 6, 3               # the powers of the soft maximum and minimum of the light under the text


# ---------------------------------------------------------------------------------------------- the picture

def cover(img, w, h, step=CELL):
    """The wallpaper as the screen shows it (scaled to cover, centred), one pixel per `step` logical px
    (the cell grid: w // CELL x h // CELL cells, at CELL // step pixels per cell side)."""
    from PIL import Image
    k = CELL // step
    cw, ch = max(1, w // CELL) * k, max(1, h // CELL) * k
    im = Image.open(img)
    im.draft("RGB", (cw, ch))               # (JPEG: decode at a fraction of the size, much faster)
    im = im.convert("RGB")
    s = max(cw / im.width, ch / im.height)
    im = im.resize((max(cw, round(im.width * s)), max(ch, round(im.height * s))), Image.LANCZOS)
    x, y = (im.width - cw) // 2, (im.height - ch) // 2
    return im.crop((x, y, x + cw, y + ch))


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


def blur(a, sigma):
    """About a Gaussian blur of `sigma` samples (three box passes per axis) of a 2-D (or H x W x C) array."""
    import math
    r = max(0, round((math.sqrt(4 * sigma * sigma + 1) - 1) / 2))
    for axis in (0, 1):
        for _ in range(3):
            a = _box1(a, r, axis)
    return a


def pool(a, k):
    """Mean over k x k blocks (samples -> cells)."""
    H, W = a.shape[0] // k, a.shape[1] // k
    return a[:H * k, :W * k].reshape(H, k, W, k, *a.shape[2:]).mean(axis=(1, 3))


def linear(rgb):
    """sRGB 0..255 -> linear 0..1."""
    import numpy as np
    c = rgb / 255.0
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def oklab(lin):
    """Linear sRGB (.. x 3) -> OKLab (.. x 3)."""
    import numpy as np
    m1 = np.array([[0.4122214708, 0.5363325363, 0.0514459929],
                   [0.2119034982, 0.6806995451, 0.1073969566],
                   [0.0883024619, 0.2817188376, 0.6299787005]])
    m2 = np.array([[0.2104542553, 0.7936177850, -0.0040720468],
                   [1.9779984951, -2.4285922050, 0.4505937099],
                   [0.0259040371, 0.7827717662, -0.8086757660]])
    return np.cbrt(np.clip(lin @ m1.T, 0, None)) @ m2.T


def mbd(chan, passes=3):
    """Minimum barrier distance of every cell to the frame's edge (H x W x C, summed over channels): the
    least rise-and-fall of the values met on any path out of the picture. The background, reaching the
    edges smoothly, scores low; what's walled in by change (a figure, a face) scores high."""
    import numpy as np
    out = 0
    for c in range(chan.shape[2]):
        I = chan[:, :, c]
        H, W = I.shape
        D = np.full((H, W), np.inf)
        U, Lo = I.copy(), I.copy()
        for edge in (np.s_[0, :], np.s_[-1, :], np.s_[:, 0], np.s_[:, -1]):
            D[edge] = 0
        for _ in range(passes):
            for axis, order in ((0, range(1, H)), (0, range(H - 2, -1, -1)), (1, range(1, W)), (1, range(W - 2, -1, -1))):
                step = 1 if order.step > 0 else -1
                for i in order:
                    cur = np.s_[i, :] if axis == 0 else np.s_[:, i]
                    prv = np.s_[i - step, :] if axis == 0 else np.s_[:, i - step]
                    u, lo = np.maximum(U[prv], I[cur]), np.minimum(Lo[prv], I[cur])
                    better = u - lo < D[cur]
                    D[cur] = np.where(better, u - lo, D[cur])
                    U[cur] = np.where(better, u, U[cur])
                    Lo[cur] = np.where(better, lo, Lo[cur])
        out = out + D * D
    return np.sqrt(out)


class Scene:
    """A wallpaper read on a screen: per-cell maps (H x W cells of CELL logical px)."""

    def __init__(self, img, w, h):
        import numpy as np
        k = CELL // SUB
        fine_im = cover(img, w, h, SUB)
        rgb = np.asarray(fine_im, np.float32)
        lin = linear(rgb)
        Y = lin @ np.array([0.2126, 0.7152, 0.0722])
        L = np.cbrt(Y)                                        # lightness as the eye spaces it (OKLab's L)
        self.W, self.H = w // CELL, h // CELL
        self.w, self.h = w, h
        # texture finer than the small type: how much of each cell moves at all (a capped measure, so a
        # few bright stars count for little and a hedge for a lot)
        hp = np.abs(L - blur(L, 1.5))
        self.fine = blur(pool(np.clip(hp / 0.045, 0, 1), k), 0.8)
        # structure at the glyphs' scale (a difference of blurs, 4 to 16 px)
        band = np.abs(blur(L, 2) - blur(L, 8))
        self.mid = blur(pool(np.clip(band / 0.06, 0, 1), k), 1.0)
        # light, per cell: mean, soft maximum and soft minimum (for the ink's contrast), lightness for spread
        self.Y = pool(Y, k)
        self.Yhi = pool(Y ** HI, k)                          # (power means: a soft maximum and minimum)
        self.Ylo = pool((Y + 0.05) ** -LO, k)
        self.L = pool(blur(L, 3), k)
        lab = oklab(pool(lin, k))
        self.lab = lab
        # what stands out from the frame's background
        small = blur(lab, 1.0) * np.array([1.0, 2.0, 2.0])   # (chroma counts double: a red coat on grey)
        barrier = mbd(small)
        barrier = blur(barrier, 1.5)
        barrier = np.clip(barrier / max(0.12, np.percentile(barrier, 99)), 0, 1)
        # ... and what stands out from its surroundings at the size of a hand, a face, a figure (centre minus
        # surround of the colour, at two sizes: the screen's width / 80 and / 40)
        cs = 0
        for r in (self.W / 80, self.W / 40):
            d = blur(small, r) - blur(small, 4 * r)
            cs = np.maximum(cs, np.sqrt((d ** 2).sum(axis=2)))
        self.surround = np.clip(cs / max(0.08, np.percentile(cs, 98)), 0, 1) ** 2
        self.barrier = barrier
        self.subject = np.maximum(barrier, self.surround)
        self.cost = cost_map(self)


def analyse(img, w, h):
    """The wallpaper `img` as screen w x h (logical px) shows it: a Scene of per-cell maps."""
    return Scene(img, w, h)


def cost_map(scene):
    """How busy each cell is for text (0 calm .. 1 busy)."""
    import numpy as np
    c = 0.40 * scene.fine + 0.35 * scene.mid + 0.25 * scene.subject
    return np.clip(c / 0.6, 0, 1)


# ---------------------------------------------------------------------------------------------- the boxes

def equivalent(W, H):
    """The 16:9 equivalent of a W x H screen (any unit): (width, height)."""
    eq = min(W, H * 16 / 9)
    return eq, eq * 9 / 16


def clear(W, H):
    """Cells kept clear at the sides, top and bottom of a W x H cell grid."""
    ew, eh = equivalent(W, H)
    return round(ew * SIDE), round(eh * TOP), round(eh * BOTTOM)


def stacked(w, h):
    """Does a w x h screen get the stacked clock (portrait)?"""
    return h > w


def clock_size(W, H):
    """The clock block on a W x H cell grid: (w, h) in cells."""
    if stacked(W, H):
        bw, bh = W * STACK[0], W * STACK[1]
    else:
        ew, eh = equivalent(W, H)
        bw, bh = ew * CLOCK[0], eh * CLOCK[1]
    k = max(1.0, MIN_H / CELL / bh)                   # a tiny screen keeps a readable clock
    bw, bh = bw * k, bh * k
    k = min(1.0, (W * 0.9) / bw, (H * 0.6) / bh)      # ... that still fits
    return max(4, min(W, round(bw * k))), max(4, min(H, round(bh * k)))


def footprint(bw, bh, align, stack=False):
    """Where the clock's text lies in a bw x bh box (cells), as ClockWindow draws it: [(x0, y0, x1, y1,
    weight)] in cells, from the box's top-left. The time, the date and the status line weigh most; the
    rest of the box (the room over the time, the hourly strip on hover, the backing's spread) a little."""
    def rect(x, y, w, h, wt):
        if align == "right":
            x = 1 - x - w
        x0, y0 = int(round(x * bw)), int(round(y * bh))
        return (x0, y0, max(x0 + 1, int(round((x + w) * bw))), max(y0 + 1, int(round((y + h) * bh))), wt)
    pad = max(0.07 * min(bw, bh), 30 / CELL) / bw     # ClockWindow's pad, as a share of the width
    if stack:      # (ClockWindow: hours, minutes, the short date, status)
        tw = min(1 - 2 * pad, 0.47 * bh / bw)
        return [rect(pad, 0.20, tw, 0.21, 1.0), rect(pad, 0.45, tw, 0.21, 1.0),
                rect(pad, 0.70, min(1 - 2 * pad, 0.55 * bh / bw), 0.07, 1.0),
                rect(pad, 0.78, 1 - 2 * pad, 0.09, 0.8), rect(0, 0, 1, 1, 0.12)]
    tw = min(1 - 2 * pad, 1.0 * bh / bw)
    dw = min(1 - 2 * pad, 1.5 * bh / bw)
    return [rect(pad, 0.29, tw, 0.27, 1.0), rect(pad, 0.60, dw, 0.08, 1.0),
            rect(pad, 0.71, min(1 - 2 * pad, 1.4 * bh / bw), 0.10, 0.8), rect(0, 0, 1, 1, 0.12)]


def _sums(a):
    import numpy as np
    return np.pad(a.cumsum(0).cumsum(1), ((1, 0), (1, 0)))


def _rect_means(ii, rects, ny, nx):
    """For every top-left (y < ny, x < nx): the weighted mean of a map (its integral image ii) over rects."""
    tot, wsum = 0, 0
    for x0, y0, x1, y1, wt in rects:
        s = ii[y1:y1 + ny, x1:x1 + nx] - ii[y0:y0 + ny, x1:x1 + nx] - ii[y1:y1 + ny, x0:x0 + nx] + ii[y0:y0 + ny, x0:x0 + nx]
        tot = tot + wt * s / ((x1 - x0) * (y1 - y0))
        wsum += wt
    return tot / wsum


def light_range(scene, rects, ny=1, nx=1):
    """The brightest and the darkest light (soft: power means) under the worst of `rects`, for every top-left:
    (yhi, ylo) arrays [ny, nx]. Per rect, then the worst: a bright patch under the status line counts."""
    import numpy as np
    hi, lo = _sums(scene.Yhi), _sums(scene.Ylo)
    yhi = np.max([np.clip(_rect_means(hi, [r], ny, nx), 0, 1) ** (1 / HI) for r in rects], axis=0)
    ylo = np.min([np.clip(_rect_means(lo, [r], ny, nx), 1, 20 ** LO) ** (-1 / LO) - 0.05 for r in rects], axis=0)
    return yhi, ylo


def contrast(yhi, ylo, ink):
    """The ink's contrast ratio (WCAG) against the brightest (light ink) or darkest (dark ink) of what's under it."""
    return (INK_LIGHT + 0.05) / (yhi + 0.05) if ink == "light" else (ylo + 0.05) / (INK_DARK + 0.05)


def box_scores(scene, bw, bh, align, stack=False, fp=None):
    """The cost of a bw x bh box at every top-left cell (an array [H - bh + 1, W - bw + 1]) and the ink each
    would want ("dark" where True). `fp`: where its text lies (the desk clock's footprint without one)."""
    import numpy as np
    H, W = scene.cost.shape
    ny, nx = H - bh + 1, W - bw + 1
    fp = fp or footprint(bw, bh, align, stack)
    text = [r for r in fp if r[4] >= 0.5]
    busy = _rect_means(_sums(scene.cost), fp, ny, nx)
    # the light under the text: its spread (a horizon through the time) and the contrast left for the ink
    m = _rect_means(_sums(scene.L), text, ny, nx)
    m2 = _rect_means(_sums(scene.L ** 2), text, ny, nx)
    spread = np.sqrt(np.clip(m2 - m * m, 0, None))
    yhi, ylo = light_range(scene, text, ny, nx)
    cl, cd = contrast(yhi, ylo, "light"), contrast(yhi, ylo, "dark")
    dark = cd > cl * 1.35                       # light ink unless dark reads clearly better
    c = np.where(dark, cd, cl)
    weak = np.clip((4.5 - c) / 3.0, 0, 1) ** 1.5      # 4.5:1 costs nothing, 1.5:1 the most
    # the room around: the box grown by half its size, minus the box
    gx, gy = max(1, bw // 2), max(1, bh // 2)
    ii = _sums(np.pad(scene.cost, ((gy, gy), (gx, gx)), mode="edge"))
    outer = (ii[2 * gy + bh:2 * gy + bh + ny, 2 * gx + bw:2 * gx + bw + nx] - ii[:ny, 2 * gx + bw:2 * gx + bw + nx]
             - ii[2 * gy + bh:2 * gy + bh + ny, :nx] + ii[:ny, :nx])
    inner = _rect_means(_sums(scene.cost), [(0, 0, bw, bh, 1)], ny, nx) * bw * bh
    halo = (outer - inner) / ((bw + 2 * gx) * (bh + 2 * gy) - bw * bh)
    score = busy + 0.9 * spread + 0.35 * weak + 0.25 * halo
    return score, dark


def calm_scores(scene, bw, bh, stack=False):
    """The default scoring: a score per top-left cell (lower is better), the align and ink each implies."""
    import numpy as np
    H, W = scene.cost.shape
    sr, dr = box_scores(scene, bw, bh, "right", stack)
    sl, dl = box_scores(scene, bw, bh, "left", stack)
    xs = np.arange(sr.shape[1])[None, :]
    right = np.broadcast_to(xs + bw / 2 > W * 0.62, sr.shape)
    ys = np.arange(sr.shape[0])[:, None]
    score = np.where(right, sr, sl) + 0.06 * (ys + bh / 2) / H      # a little higher reads better
    return score, right, np.where(right, dr, dl)


def allowed(W, H, bw, bh, taken=()):
    """Top-left cells a bw x bh box may take: inside the clear area, off the upper-left quadrant and off
    `taken` boxes. A boolean array [H - bh + 1, W - bw + 1]."""
    import numpy as np
    ny, nx = max(1, H - bh + 1), max(1, W - bw + 1)
    ok = np.zeros((ny, nx), bool)
    side, top, bottom = clear(W, H)
    x0, x1 = min(side, nx - 1), max(min(side, nx - 1), W - side - bw)
    y0, y1 = min(top, ny - 1), max(min(top, ny - 1), H - bottom - bh)
    ok[y0:y1 + 1, x0:x1 + 1] = True
    ys, xs = np.mgrid[0:ny, 0:nx]
    ok &= ~((xs < W / 2) & (ys < H / 2))            # the upper-left quadrant stays clear
    for tx, ty, tw, th in taken:
        ok &= ~((xs < tx + tw) & (tx < xs + bw) & (ys < ty + th) & (ty < ys + bh))
    if not ok.any():                                 # (nowhere left: the bottom-right corner)
        ok[min(y1, ny - 1), min(x1, nx - 1)] = True
    return ok


def best_box(cost, bw, bh, taken=()):
    """Top-left cell of the bw x bh box with the lowest mean cost (plus a pull upward), inside the
    clear area and off `taken` boxes (the music card's search)."""
    import numpy as np
    H, W = cost.shape
    ny, nx = H - bh + 1, W - bw + 1
    s = _rect_means(_sums(cost), [(0, 0, bw, bh, 1)], ny, nx) + 0.08 * (np.arange(ny)[:, None] + bh / 2) / H
    s = np.where(allowed(W, H, bw, bh, taken), s, np.inf)
    y, x = np.unravel_index(np.argmin(s), s.shape)
    return int(x), int(y)


def measure(scene, x, y, bw, bh, align, stack=False, fp=None):
    """What's under a clock at cell (x, y): {"busy": 0..1, "contrast": for the better ink, "ink"}. `fp`: as box_scores."""
    sub = Scene.__new__(Scene)                       # (the same maps, cut to the box)
    for k in ("cost", "L", "Yhi", "Ylo"):
        setattr(sub, k, getattr(scene, k)[y:y + bh, x:x + bw])
    import numpy as np
    fp = fp or footprint(bw, bh, align, stack)
    busy = float(_rect_means(_sums(sub.cost), fp, 1, 1)[0, 0])
    text = [r for r in fp if r[4] >= 0.5]
    yhi, ylo = (float(v[0, 0]) for v in light_range(sub, text))
    cl, cd = contrast(yhi, ylo, "light"), contrast(yhi, ylo, "dark")
    ink = "dark" if cd > cl * 1.35 else "light"
    return {"busy": round(busy, 3), "contrast": round(float(np.where(ink == "dark", cd, cl)), 2), "ink": ink}


def backing_mode(cfg):
    """settings desk.backing: "off", "auto" (the clock's backing shows where the spot needs it) or "always"."""
    v = str(((cfg or {}).get("desk") or {}).get("backing", "auto")).lower()
    return v if v in BACKINGS else "auto"


def date_mode(cfg):
    """settings desk.date: "auto" (the full date, the short one on a stacked clock or where the full one doesn't
    fit), "short", "long" (wherever it fits) or "off"."""
    v = str(((cfg or {}).get("desk") or {}).get("date", "auto")).lower()
    return v if v in DATES else "auto"


def needs_backing(busy, contrast):
    """Does a clock on a spot this busy, with this contrast for its ink, need its backing to read?"""
    return busy > BUSY or contrast < CONTRAST or (busy > NEAR[0] and contrast < NEAR[1])


def bar_strips(scene, band_px=56):
    """Per-edge wallpaper strip metrics for the taskbar's adaptive docked readability layer:
    {bottom, top, left, right: {busy, lum (mean luminance), hi, lo (its 95th and 5th percentiles), spread}}, 0..1."""
    import numpy as np
    H, W = scene.cost.shape
    nh = max(2, min(H // 4, round(band_px / CELL)))
    nw = max(2, min(W // 4, round(band_px / CELL)))
    bands = {
        "bottom": (slice(H - nh, H), slice(None)),
        "top": (slice(0, nh), slice(None)),
        "left": (slice(None), slice(0, nw)),
        "right": (slice(None), slice(W - nw, W)),
    }
    out = {}
    for edge, sl in bands.items():
        c = scene.cost[sl]
        y = scene.Y[sl]
        l = scene.L[sl]
        mean_c = float(c.mean())
        peak_c = float(np.percentile(c, 85))
        spread = float(l.std())
        eff_busy = min(1.0, max(mean_c, 0.7 * peak_c + 0.6 * spread))
        out[edge] = {
            "busy": round(eff_busy, 3),
            "lum": round(float(y.mean()), 3),
            "spread": round(spread, 3),
            "hi": round(float(np.percentile(y, 95)), 3),            # (what light text, and dark text, has to read over)
            "lo": round(float(np.percentile(y, 5)), 3),
        }
    return out


def place(img, w, h, scorer=None):
    """Where the clock and the music card go on wallpaper `img` on a w x h (logical px) screen. `scorer`
    (scene, bw, bh, stack) -> (score, right, dark) replaces the calm-spot scoring (calm_scores)."""
    import numpy as np
    scene = analyse(img, w, h)
    cost = scene.cost
    H, W = cost.shape
    stack = stacked(w, h)
    cw, ch = clock_size(W, H)
    ew, eh = equivalent(W, H)
    mw, mh = min(W, round(ew * MEDIA[0])), min(H, max(8, round(eh * MEDIA[1])))
    score, right, _ = (scorer or calm_scores)(scene, cw, ch, stack)
    score = np.where(allowed(W, H, cw, ch), score, np.inf)
    cy, cx = (int(v) for v in np.unravel_index(np.argmin(score), score.shape))
    align = "right" if right[cy, cx] else "left"
    # the music card stacks under the clock when that spot is quiet, else finds its own
    ux = cx if align == "left" else cx + cw - mw                  # flush with the clock's own side
    uy = cy + ch + 1
    if uy + mh <= H - clear(W, H)[2] and cost[uy:uy + mh, ux:ux + mw].mean() < 0.35:
        mx, my = ux, uy
    else:
        mx, my = best_box(cost, mw, mh, taken=[(cx, cy, cw, ch)])
    m = measure(scene, cx, cy, cw, ch, align, stack)
    box = lambda x, y, bw, bh: {"x": x * CELL, "y": y * CELL, "w": bw * CELL, "h": bh * CELL}
    return {"clock": box(cx, cy, cw, ch), "media": box(mx, my, mw, mh), "ink": m["ink"], "align": align,
            "stacked": stack, "busy": m["busy"], "contrast": m["contrast"],
            "backing": needs_backing(m["busy"], m["contrast"]), "barStrips": bar_strips(scene),
            "_cost": cost, "_scene": scene}


# ---------------------------------------------------------------------------------------------- the sheet

def mock(im, L, k=1.0):
    """Draw a stand-in of ClockWindow (time, date, status; its shadow; the backing when it shows) on `im`
    (the screen's picture, scaled by k), so a sheet shows how the clock reads there."""
    from PIL import Image, ImageDraw, ImageFilter, ImageFont
    c = L["clock"]
    x, y, w, h = (round(v * k) for v in (c["x"], c["y"], c["w"], c["h"]))
    dark = L["ink"] == "dark"
    ink = (18, 19, 26) if dark else (244, 245, 248)
    accent = (120, 160, 255)
    stack = L.get("stacked", False)
    right = L["align"] == "right"
    pad = round(max(0.07 * min(w, h), 30 * k))
    face = lambda style: util.font("Inter Display:style=" + style) if "Display" in style or style in ("Bold", "ExtraLight", "Light") else util.font("Inter:style=" + style)
    F = lambda style, px: ImageFont.truetype(face(style)[0], max(6, round(px)), index=face(style)[1])
    layer = Image.new("RGBA", im.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    rows = []                                   # (text, font, colour, top)
    if stack:
        ts = 0.27 * h
        top = y + 0.14 * h
        rows += [("19", F("Bold", ts), ink, top), ("36", F("ExtraLight", ts), ink, top + 0.91 * ts)]
        top += 0.91 * ts + 1.21 * ts
        rows += [("WED  ·  17 DEC", F("SemiBold", max(10 * k, 0.045 * h)), ink + (194,), top)]
        top += 0.075 * h + 0.03 * h
        rows += [("☁  14°  Overcast   ·   dusk", F("Medium", max(10 * k, 0.042 * h)), ink, top)]
    else:
        ts = 0.36 * h
        top = y + 0.2 * h
        rows += [("19:36", F("Bold", ts), ink, top)]
        top += 1.21 * ts - 0.1 * ts
        rows += [("WEDNESDAY  ·  17 DECEMBER", F("SemiBold", max(10 * k, 0.062 * h)), ink + (194,), top)]
        top += 1.21 * max(10 * k, 0.062 * h) + 0.035 * h
        rows += [("☁  14°  Overcast   ·   dusk", F("Medium", max(10 * k, 0.058 * h)), ink, top)]
    boxes = []
    for text, f, col, ty in rows:
        tw = d.textlength(text, font=f)
        tx = x + w - pad - tw if right else x + pad
        boxes.append((tx, ty, tx + tw, ty + f.size * 1.21))
    if L.get("backing"):
        x0, y0 = min(b[0] for b in boxes), min(b[1] for b in boxes)
        x1, y1 = max(b[2] for b in boxes), max(b[3] for b in boxes)
        m = Image.new("L", im.size, 0)
        g = 0.35 * pad
        ImageDraw.Draw(m).rounded_rectangle((x0 - g, y0 - g * 0.5, x1 + g, y1 + g * 0.5), radius=g * 2, fill=255)
        m = m.filter(ImageFilter.GaussianBlur(pad * 0.45))
        frost = im.filter(ImageFilter.GaussianBlur(9 * k * 4)).convert("RGB")
        tint = Image.new("RGB", im.size, (230, 232, 238) if dark else (14, 15, 22))
        frost = Image.blend(frost, tint, 0.45)
        im.paste(frost, (0, 0), m)
    sh = Image.new("RGBA", im.size, (0, 0, 0, 0))
    sd = ImageDraw.Draw(sh)
    for (text, f, col, ty), b in zip(rows, boxes):
        sd.text((b[0], ty + (0 if dark else 2 * k)), text, font=f, fill=(255, 255, 255, 128) if dark else (0, 0, 0, 140))
    sh = sh.filter(ImageFilter.GaussianBlur(max(1, 4 * k)))
    for (text, f, col, ty), b in zip(rows, boxes):
        if text == "19:36":         # the colon in the accent, the minutes light
            hh, colon = "19", ":"
            d.text((b[0], ty), hh, font=f, fill=col)
            cx = b[0] + d.textlength(hh, font=f)
            d.text((cx, ty), colon, font=F("Light", f.size), fill=accent)
            cx += d.textlength(colon, font=F("Light", f.size))
            d.text((cx, ty), "36", font=F("ExtraLight", f.size), fill=col)
        else:
            d.text((b[0], ty), text, font=f, fill=col)
    im.paste(Image.alpha_composite(sh, layer), (0, 0), Image.alpha_composite(sh, layer))
    return im


def preview(out, specs, heat=True):
    import numpy as np
    from PIL import Image, ImageDraw, ImageFont
    face, index = util.font("Inter:style=Regular")
    rows = []
    for spec in specs:
        img, size = spec.rsplit(":", 1)
        w, h = map(int, size.split("x"))
        L = place(img, w, h)
        k = 900 / max(w, h)
        im = Image.open(img).convert("RGB")
        s = max(w / im.width, h / im.height)
        im = im.resize((round(im.width * s), round(im.height * s)), Image.LANCZOS)
        im = im.crop(((im.width - w) // 2, (im.height - h) // 2, (im.width - w) // 2 + w, (im.height - h) // 2 + h))
        im = im.resize((round(w * k), round(h * k)), Image.LANCZOS)
        if heat:
            hm = Image.fromarray((np.clip(L["_cost"], 0, 1) * 255).astype("uint8")).resize(im.size, Image.BILINEAR)
            red = Image.new("RGB", im.size, (255, 40, 60))
            im = Image.composite(red, im, hm.point(lambda v: int(v * 0.35)))
        im = mock(im, L, k)
        d = ImageDraw.Draw(im)
        H, W = im.size[1], im.size[0]
        ew, eh = equivalent(W, H)
        d.rectangle((0, 0, W - 1, int(eh * TOP)), outline=(255, 255, 255))
        d.rectangle((0, H - int(eh * BOTTOM), W - 1, H - 1), outline=(255, 255, 255))
        c, m = L["clock"], L["media"]
        bx = lambda b: tuple(round(v * k) for v in (b["x"], b["y"], b["x"] + b["w"], b["y"] + b["h"]))
        d.rectangle(bx(c), outline=(80, 255, 160), width=1)
        d.rectangle(bx(m), outline=(80, 200, 255), width=1)
        d.text((6, H - int(eh * BOTTOM) - 16), f"{img.rsplit('/', 1)[-1]}  {w}x{h}  ink={L['ink']}  align={L['align']}  "
               f"busy={L['busy']}  contrast={L['contrast']}  backing={L['backing']}", fill=(255, 255, 255),
               font=ImageFont.truetype(face, 12, index=index))
        rows.append(im)
    sheet = Image.new("RGB", (max(r.width for r in rows), sum(r.height + 8 for r in rows)), (0, 0, 0))
    y = 0
    for r in rows:
        sheet.paste(r, (0, y)); y += r.height + 8
    sheet.save(out)
    print(out)
