"""Atom's lock screen: the wallpaper with the time on it, behind what's near in the picture; Plasma's own prompt comes
over it at a touch.

Plasma's lock screen (kscreenlocker_greet) has one public way in: a wallpaper plugin of its own (kscreenlockerrc
[Greeter] WallpaperPlugin). Atom's is `wallpapers/com.viviatech.lock`: the greeter shows it, blurs it and puts its own
password prompt over it when somebody touches the keyboard or the mouse. Nothing of Atom's looks at that. A face somebody
added runs in the same window and could, so adding one says that it draws there (atom/addons/commands.py about()).

    What must never happen is a lock screen that can't be opened. kscreenlocker 6.8.4 crashes on a plugin whose
    main.qml doesn't load, tries three more times without the graphics card and then gives up. So main.qml is a
    picture and a few Loaders, imports nothing of Atom's, and everything else (the data, the face) is loaded inside
    those: what fails to load isn't there, and the picture and the prompt are. And it's switched on only after
    Plasma's greeter opened it on the side (`works()`), once per version of the greeter: a Plasma update puts Plasma's
    own back until that went well again (`ensure()`, at login and on every theming). A face somebody added is tried the same
    way, with graphics, before the lock screen wears it (`fits()`): one that doesn't load, crashes the greeter or keeps it
    from answering never gets there, and Atom's first face shows instead.

A face is how the time stands on the picture: an add-on's thing of the kind "face" (qml/AtomLock/faces: monument, still, orbit;
the contract is in qml/AtomLock/README.md). settings lock.face names
one ("plasma": Plasma's own picture and clock); lock.depth puts the time behind the wallpaper's foreground (true, false
or "auto": as the desk clock's own depth effect; the model is that one's, atom/depth.py, fetched the first time).

`place()` finds where each face's time goes on a wallpaper: big enough to be the picture's subject, on its calm part,
in the ink that reads there and, with a depth map, behind an object that covers a little of it. The greeter's QML can't
read files, so all of it goes into generated QML (~/.local/state/rice/lock/Data.qml and Weather.qml), which main.qml
loads: every theming, a finished depth job and new weather write their part again.
"""
import hashlib
import json
import os
import subprocess
import tempfile
import time
from pathlib import Path

from . import addons, changes, options, util
from .util import CACHE, HOME, ROOT, STATE

PLUGIN = "com.viviatech.lock"
PACKAGE = ROOT / "wallpapers" / PLUGIN
PLASMA = "plasma"                       # Plasma's own lock screen picture and clock
OUT = STATE / "lock"
DATA, WEATHER = OUT / "Data.qml", OUT / "Weather.qml"
LAST = OUT / "data.json"                # the same for Atom itself: to redo it, and for the Theme page's cards
WORKS = OUT / "works.json"              # the greeter it was tried with, and how that went
VERSION = 1                             # bump when places change (caches go by it)
GREETERS = ("/usr/lib/kscreenlocker_greet", "/usr/libexec/kscreenlocker_greet", "/usr/lib64/libexec/kscreenlocker_greet",
            "/usr/lib/x86_64-linux-gnu/libexec/kscreenlocker_greet", "/usr/lib/aarch64-linux-gnu/libexec/kscreenlocker_greet")


# ---------------------------------------------------------------------------------------------- the faces

def faces():
    """Every face it can wear (atom/addons): Atom's, then the added ones."""
    return [t for t in addons.things("face") if "lock" in t["where"]]


def current(cfg=None):
    """The face in use, or PLASMA."""
    return options.get("lock.face", cfg=cfg)


def on(cfg=None):
    return current(cfg) != PLASMA


def depth_on(cfg=None):
    """Does the time stand behind the wallpaper's foreground?"""
    from . import depth
    v = options.get("lock.depth", cfg=cfg)
    return on(cfg) and (depth.enabled(cfg) if v == "auto" else v == "on")


# ---------------------------------------------------------------------------------------------- places
# In shares of the screen, or of the time's font size F; the faces draw exactly what's measured here (logical px).

SIDE, EDGE = 0.051, 0.083               # the margins: at the sides, at the top and bottom
CAP = 0.727                             # Inter Display's digits, of the font size
MONUMENT = (0.373, 0.663)               # the font size: of the width, at most this much of the height
WIDE = (0.655, 0.555)                   # one digit of the hours (heavy), of the minutes (thin), of the font size
GAP = 0.04                              # between them
TOWER = (0.70, 0.36)                    # the hours over the minutes, on a portrait screen
TOWER_WIDE = 0.51                       # ... and on a wide one, of the height
LINE = 0.11                             # between those two
STILL = 0.2                             # the desk clock grown: its font size, of the height of a 16:9 screen that wide
STILL_TALL = 0.36                       # ... on a portrait screen, of the width (the hours over the minutes)
STILL_ROWS = {"w": 2.62, "h": 1.42, "date": (1.03, 0.12, 2.0), "info": (1.28, 0.11, 1.4)}       # in F: y, height, width
STILL_TALL_ROWS = {"w": 1.9, "h": 2.28, "minutes": 0.86, "date": (1.86, 0.09, 1.7), "info": (2.07, 0.08, 1.2)}
ORBIT = 0.36                            # the ring's radius, of the height of a 16:9 screen that wide
DATE = (0.20, 0.062)                    # monument's date and weather, in a corner


def eq_height(w, h):
    """The height of the 16:9 screen that fits in this one: what sizes go by."""
    return min(h, w * 0.5625) if w >= h else w * 0.5625 * 1.35


def _ink(scene, c, big=False):
    """(the ink that reads on cells `c`, its contrast there). `big`: letters large enough to go by the light on the
    whole, not by its brightest and darkest bits; light ink carries further there."""
    from . import layout
    hi = float(scene.Yhi[c].mean()) ** (1 / layout.HI)
    lo = float(scene.Ylo[c].mean()) ** (-1 / layout.LO) - 0.05
    cl, cd = layout.contrast(hi, lo, "light"), layout.contrast(hi, lo, "dark")
    if big:
        y = float(scene.Y[c].mean())
        dark = layout.contrast(y, y, "dark") > layout.contrast(y, y, "light") * 2.3
    else:
        dark = cd > cl * 1.35                               # (as the desk's clock: light unless dark clearly reads better)
    ink = "dark" if dark else "light"
    return ink, cd if ink == "dark" else cl


def _weak(contrast):
    """What too little contrast costs a spot (nothing from 4.5:1 on)."""
    return max(0.0, (4.5 - contrast) / 3)


def digits(w, h, top, tower=None, k=1.0):
    """Monument's four digits [(x, y, w, h)] and its font size, with the digits' top at `top`: in a row, or the hours over
    the minutes (`tower`; a portrait screen's), `k` of their full size."""
    if h > w if tower is None else tower:
        f = min(w * TOWER[0], h * (TOWER[1] if h > w else TOWER_WIDE)) * k
        out = []
        for row, wide in enumerate(WIDE):
            y = top + row * f * (CAP + LINE)
            out += [(w / 2 - wide * f, y, wide * f, CAP * f), (w / 2, y, wide * f, CAP * f)]
        return out, f
    f = min(w * MONUMENT[0], h * MONUMENT[1]) * k
    x, out = (w - f * (2 * sum(WIDE) + GAP)) / 2, []
    for i in range(4):
        wide = WIDE[i // 2] * f
        out.append((x, top, wide, CAP * f))
        x += wide + (GAP * f if i == 1 else 0)
    return out, f


class _Grid:
    """The wallpaper on the layout's grid (`scene`), and with a depth map what's nearer than a plane, and where that
    edge is an object's (a real step in depth) and not a slope's."""

    def __init__(self, scene, d):
        import numpy as np
        from PIL import Image
        from . import layout
        self.scene, self.C, (self.H, self.W) = scene, layout.CELL, scene.cost.shape
        self.d, self._at, self._total = None, {}, {}
        self.object = np.clip((scene.subject - 0.35) / 0.65, 0, 1) * 0.5       # what the ink had better not lie on
        if d is None:
            return
        H, W = self.H, self.W
        im = Image.fromarray(d.astype(np.float32), "F")
        self.d = np.asarray(im.resize((W, H), Image.BOX), np.float32)
        fine = np.asarray(im.resize((W * 4, H * 4), Image.BILINEAR), np.float32).reshape(H, 4, W, 4)
        self.step = fine.max(axis=(1, 3)) - fine.min(axis=(1, 3))
        for a, b in (((slice(1, None),), (slice(None, -1),)),
                     ((slice(None), slice(1, None)), (slice(None), slice(None, -1)))):
            dd = np.abs(self.d[a] - self.d[b])
            self.step[a] = np.maximum(self.step[a], dd)
            self.step[b] = np.maximum(self.step[b], dd)
        round_ = layout.blur(self.d, W / 9)                 # (somebody stands out from what's round them in depth too)
        self.object = np.maximum(self.object, np.clip((self.d - round_ - 0.04) / 0.2, 0, 1))

    def cells(self, r):
        """The cells a rectangle (logical px) covers."""
        C, x0, y0 = self.C, max(0, int(r[0] / self.C)), max(0, int(r[1] / self.C))
        return (slice(y0, max(y0 + 1, min(self.H, round((r[1] + r[3]) / C)))),
                slice(x0, max(x0 + 1, min(self.W, round((r[0] + r[2]) / C)))))

    def near(self, t):
        """(nearer than t: 0/1 per cell, its outline, the part of that outline that's an object's)"""
        import numpy as np
        if t not in self._at:
            fg = self.d > t
            edge = np.zeros_like(fg)
            v, u = fg[1:] != fg[:-1], fg[:, 1:] != fg[:, :-1]
            edge[1:] |= v
            edge[:-1] |= v
            edge[:, 1:] |= u
            edge[:, :-1] |= u
            self._at[t] = (fg.astype(np.float32), edge, edge & (self.step >= 0.05))
        return self._at[t]

    def total(self, what, t):
        """The integral image of a map at plane t (None: nothing's in front): near, edge, sharp (near()), thick (what lies
        at the plane itself: a cut through a thing instead of between two), out (what stands out and isn't in front)."""
        import numpy as np
        from . import layout
        if (what, t) not in self._total:
            fg, edge, sharp = self.near(t) if t is not None else (np.zeros((self.H, self.W), np.float32),) * 3
            a = {"near": lambda: fg, "edge": lambda: edge, "sharp": lambda: sharp, "out": lambda: self.object * (1 - fg),
                 "thick": lambda: (np.abs(self.d - t) < 0.04) if t is not None else fg}[what]()
            self._total[what, t] = layout._sums(a.astype(np.float64))
        return self._total[what, t]

    def planes(self, y0, y1):
        """Depths to stand at: the picture's natural splits, and those of the rows y0..y1 (shares of the height) alone:
        on the whole picture's scale far things lie close together (a gate in the mist against its sky)."""
        if self.d is None:
            return []
        from . import depth
        ts = [p["t"] for p in depth.planes(self.d)]
        area = self.d[int(self.H * y0):int(self.H * y1)]
        top = float(area.max()) if area.size else 0
        if top > 0.02:
            ts += [t * top for n in (2, 3) for t in depth.otsu(area / top, n)] + [0.07, 0.12]
        out = []
        for t in sorted(ts):
            if t >= 0.05 and all(abs(t - o) > 0.03 for o in out):
                out.append(round(float(t), 3))
        return out


COVER = (0.02, 0.34)                    # how much of the time what's near may cover (less: a glitch, more: unreadable)
IDEAL = 0.13
SLOT = 0.46                             # at most this much of any one digit
TOP_CLEAR = 0.34                        # at most this much of any digit's upper third
SHARP = 0.4                             # share of the outline across the time that must be an object's


def _behind(grid, t, rects, ys, xs):
    """How plane t's foreground covers these digits, moved to every top-left cell (ys x xs): a score (lower is better,
    inf where it isn't readable or doesn't look meant), and how much of what stays under the ink stands out itself."""
    import numpy as np
    fg, edge, sharp, thick, out = (grid.total(k, t) for k in ("near", "edge", "sharp", "thick", "out"))
    cells = [grid.cells(r) for r in rects]
    n = [(c[0].stop - c[0].start) * (c[1].stop - c[1].start) for c in cells]

    def at(total, c, part=1.0):
        h = max(1, round((c[0].stop - c[0].start) * part))
        y0, x0, x1 = ys[:, None] + c[0].start, xs[None, :] + c[1].start, xs[None, :] + c[1].stop
        return total[y0 + h, x1] - total[y0, x1] - total[y0 + h, x0] + total[y0, x0]
    cover = np.stack([at(fg, c) / k for c, k in zip(cells, n)])
    top = np.max([at(fg, c, 1 / 3) / max(1, round((c[0].stop - c[0].start) / 3)) / (c[1].stop - c[1].start) for c in cells], axis=0)
    e, s = sum(at(edge, c) for c in cells), sum(at(sharp, c) for c in cells)
    m, worst = cover.mean(axis=0), cover.max(axis=0)
    ok = (m >= COVER[0]) & (m <= COVER[1]) & (worst <= SLOT) & (top <= TOP_CLEAR) & (e >= 4) & (s >= SHARP * e)
    score = (3 * (m - IDEAL) ** 2 + 0.2 * worst + 0.3 * top + 0.2 * (1 - s / np.maximum(e, 1))
             + 1.0 * sum(at(thick, c) for c in cells) / sum(n) - 0.3)
    return np.where(ok, score, np.inf), sum(at(out, c) for c in cells) / sum(n)


def _corner(grid, w, h, taken, desk=False):
    """The corner for the date and the weather: the calmest one whose ink reads, off the time (`taken`); never the
    desktop's upper left."""
    bw, bh = (w * DATE[0], h * DATE[1]) if w >= h else (w * 0.5, h * 0.05)
    bw, bh = max(200, bw), max(60, bh)
    mx, my = w * SIDE, h * EDGE
    best = None
    for bottom in (True, False):
        for right in (True, False):
            if desk and not bottom and not right:
                continue
            x, y = w - mx - bw if right else mx, h - my - bh if bottom else my
            c = grid.cells((x, y, bw, bh))
            ink, contrast = _ink(grid.scene, c)
            tx, ty, tw, th = taken
            hit = x < tx + tw and tx < x + bw and y < ty + th and ty < y + bh
            score = float(grid.scene.cost[c].mean()) + 0.5 * _weak(contrast) + (0 if bottom else 0.05) + 2 * hit
            if best is None or score < best[0]:
                best = (score, {"x": round(x), "y": round(y), "w": round(bw), "h": round(bh),
                                "align": "right" if right else "left", "bottom": bottom, "ink": ink})
    return best[1]


def _monument(grid, w, h, desk=False, free=False):
    """The digits as wide as the screen, or, off somebody who'd be under them, smaller or two over two beside them.
    `free`: clear of the upper-left quadrant, where the desktop's icons are (on a screen with room for that)."""
    import numpy as np
    full = digits(w, h, 0)[1]
    ts, best = grid.planes(0.08, 0.78), None
    for tower, k in [(True, 1), (True, 0.86)] if h > w else [(False, 1), (False, 0.88), (False, 0.76), (False, 0.64),
                                                             (True, 1), (True, 0.88)]:
        rects, f = digits(w, h, 0, tower, k)
        x0, block = min(r[0] for r in rects), rects[-1][1] + rects[-1][3]
        rects = [(r[0] - x0, *r[1:]) for r in rects]
        wide = max(r[0] + r[2] for r in rects)
        lo, hi = h * 0.09, max(h * 0.09, h * 0.90 - block)
        rest = min(hi, max(lo, (h - block) * 0.42))
        ys = np.unique(np.round(np.append(np.linspace(lo, hi, 25), rest) / grid.C).astype(int))
        gap = max(0.0, min(w * 0.045, (w - wide) / 2))
        xs = np.unique(np.round(np.linspace(gap, w - wide - gap, 1 if w - wide - 2 * gap < w * 0.02 else 17) / grid.C).astype(int))
        ys, xs = (np.clip(v, 0, n - round(q / grid.C) - 2) for v, n, q in ((ys, grid.H, block), (xs, grid.W, wide)))
        if free:
            off = (xs[None, :] * grid.C >= w / 2) | (ys[:, None] * grid.C >= h / 2)
            if not off.any():
                continue
        base = (0.7 * (1 - f / full) + 0.35 * np.abs(ys[:, None] * grid.C - rest) / h
                + 0.12 * np.abs(xs[None, :] * grid.C + wide / 2 - w / 2) / w)
        for t in [None, *ts]:
            score, out = _behind(grid, t, rects, ys, xs)
            if t is None:
                score = np.zeros_like(out)
            score = score + base + 1.05 * out
            if free:
                score = np.where(off, score, np.inf)
            i = np.unravel_index(np.argmin(score), score.shape)
            if np.isfinite(score[i]) and (best is None or score[i] < best[0]):
                x, y = float(xs[i[1]] * grid.C), float(ys[i[0]] * grid.C)
                best = (float(score[i]), t, f, [(r[0] + x, r[1] + y, r[2], r[3]) for r in rects], (x, y, wide, block))
    if best is None:                                        # (a tall screen: nowhere beside the icons)
        return _monument(grid, w, h, desk)
    score, t, f, rects, area = best
    light = float(np.mean([grid.scene.Y[grid.cells(r)].mean() for r in rects]))
    ink, contrast = _ink(grid.scene, grid.cells((*area[:3], area[3] * 0.7)), True)  # (it thins out below)
    return {"size": round(f, 1), "digits": [[round(v, 1) for v in r] for r in rects], "ink": ink, "light": round(light, 3),
            "contrast": round(contrast, 2), "plane": t, "score": round(score, 3), "date": _corner(grid, w, h, area, desk)}


def _still(grid, w, h, desk=False):
    import numpy as np
    from . import layout
    tall, C = h > w, grid.C
    f = w * STILL_TALL if tall else eq_height(w, h) * STILL
    k = STILL_TALL_ROWS if tall else STILL_ROWS
    f = min(f, (w * (1 - 2 * SIDE)) / k["w"], h * 0.6 / k["h"])
    bw, bh = round(k["w"] * f / C), round(k["h"] * f / C)

    def rows(align):
        def row(y, hh, ww, weight):
            x = k["w"] - ww if align == "right" else 0
            x0, y0 = round(x * f / C), round(y * f / C)
            return x0, y0, max(x0 + 1, round((x + ww) * f / C)), max(y0 + 1, round((y + hh) * f / C)), weight
        time_ = [row(0, CAP, 1.25, 1.0), row(k["minutes"], CAP, 1.25, 1.0)] if tall else [row(0, CAP, 2.5, 1.0)]
        return [*time_, row(*k["date"], 1.0), row(*k["info"], 0.8), (0, 0, bw, bh, 0.12)]
    (sr, _), (sl, _) = (layout.box_scores(grid.scene, bw, bh, a, tall, rows(a)) for a in ("right", "left"))
    ny, nx = sr.shape
    xs, ys = np.arange(nx)[None, :], np.arange(ny)[:, None]
    right = np.broadcast_to(xs + bw / 2 > grid.W * 0.5, sr.shape)
    score = np.where(right, sr, sl) + 0.06 * (ys + bh / 2) / grid.H
    mx, my = min(round(w * SIDE / C), (nx - 1) // 2), min(round(h * EDGE / C), (ny - 1) // 2)
    ok = np.zeros(sr.shape, bool)
    ok[my:ny - my, mx:nx - mx] = True
    if desk and (off := ok & ((xs >= grid.W / 2) | (ys >= grid.H / 2))).any():      # (the upper left is the icons')
        ok = off
    y, x = (int(v) for v in np.unravel_index(np.argmin(np.where(ok, score, np.inf)), score.shape))
    align = "right" if right[y, x] else "left"
    m = layout.measure(grid.scene, x, y, bw, bh, align, tall, rows(align))
    return {"box": {"x": x * C, "y": y * C, "w": bw * C, "h": bh * C}, "size": round(f, 1), "align": align, "stacked": tall,
            "ink": m["ink"], "contrast": m["contrast"], "busy": m["busy"], "light": round(float(grid.scene.Y[y:y + bh, x:x + bw].mean()), 3), "plane": None}


def _orbit(grid, w, h, desk=False):
    R = ORBIT * eq_height(w, h)
    mx, my = R + w * 0.035, R + h * 0.055
    ts = grid.planes(0.1, 0.9)
    spots = []
    x0, y0 = mx, my
    if desk and w / 2 + R <= w - mx:                       # (the upper left is the icons': the right half, or the lower)
        x0 = w / 2 + R
    elif desk and h / 2 + R <= h - my:
        y0 = h / 2 + R
    for i in range(13):
        cx = x0 + (w - mx - x0) * i / 12 if w > 2 * mx else w / 2
        for j in range(5):
            cy = y0 + (h - my - y0) * j / 4 if h > 2 * my else h / 2
            for off in (0.0, -0.2, -0.38):                     # (the text may stand higher in the ring, off what's near)
                ty = cy + off * R
                text = grid.cells((cx - 0.70 * R, ty - 0.30 * R, 1.40 * R, 0.66 * R))
                ink, contrast = _ink(grid.scene, text)
                base = (float(grid.scene.cost[text].mean()) + 0.3 * _weak(contrast) + 0.12 * abs(cx - w / 2) / w
                        + 0.1 * abs(cy - h / 2) / h + 0.08 * abs(off))
                spots.append((base, cx, cy, ty, ink, None, contrast))
                ring = grid.cells((cx - R, cy - R, 2 * R, 2 * R))
                for t in ts:
                    fg, edge, sharp = grid.near(t)
                    if float(fg[text].mean()) <= 0.02 and 0.04 <= float(fg[ring].mean()) <= 0.5 \
                            and int(sharp[ring].sum()) >= SHARP * max(1, int(edge[ring].sum())):
                        spots.append((base - 0.12, cx, cy, ty, ink, t, contrast))
    _, cx, cy, ty, ink, t, contrast = min(spots, key=lambda s: s[0])
    return {"x": round(cx, 1), "y": round(cy, 1), "r": round(R, 1), "textY": round(ty, 1), "ink": ink,
            "contrast": round(contrast, 2), "plane": t}


def place(img, w, h, d=None, desk="", scene=None):
    """Where each built-in face's time goes on wallpaper `img` on a w x h (logical px) screen; `d`: its depth map (0 far
    .. 1 near), else nothing stands in front of anything. `plane`: the depth past which the picture covers the face.
    `desk`: on the desktop (DESK), where the upper left is left to the icons and the work: by Still and Orbit always, by
    Monument, which takes the whole width, when there are icons ("icons"); with a place for the music card (`media`).
    `scene`: the picture as layout.analyse() read it, when that's done already."""
    from . import layout
    grid = _Grid(scene or layout.analyse(img, w, h), d)
    out = {"monument": _monument(grid, w, h, bool(desk), desk == "icons"), "still": _still(grid, w, h, bool(desk)),
           "orbit": _orbit(grid, w, h, bool(desk))}
    if desk:
        o, s = out["orbit"], out["still"]["box"]
        for face, taken in (("monument", [*out["monument"]["digits"], _rect(out["monument"]["date"])]), ("still", [_rect(s)]),
                            ("orbit", [(o["x"] - o["r"], o["y"] - o["r"], 2 * o["r"], 2 * o["r"])])):
            out[face]["media"] = _media(grid, w, h, taken)
    return out


DESK = ("desk", "icons")                # place()'s `desk`: a desktop without icons, with some


def _rect(b):
    return b["x"], b["y"], b["w"], b["h"]


def _media(grid, w, h, taken):
    """Where the music card goes beside a face on the desktop: in the calmest corner the time leaves, at the date's
    margins; without one, on the calmest spot off it (`taken`: rectangles, logical px)."""
    from . import layout
    eh = eq_height(w, h)
    mw, mh = round(eh * 16 / 9 * layout.MEDIA[0]), max(8 * grid.C, round(eh * layout.MEDIA[1]))
    mx, my, gap = w * SIDE, h * EDGE, 0.02 * eh
    best = None
    for x, y, right in ((w - mx - mw, h - my - mh, True), (mx, h - my - mh, False), (w - mx - mw, my, True)):
        if any(x < tx + tw + gap and tx < x + mw + gap and y < ty + th + gap and ty < y + mh + gap for tx, ty, tw, th in taken):
            continue
        score = float(grid.scene.cost[grid.cells((x, y, mw, mh))].mean())
        if best is None or score < best[0]:
            best = (score, x, y, right)
    if best is None:
        C = grid.C
        cells = [(int(x // C), int(y // C), int(-(-tw // C)) + 1, int(-(-th // C)) + 1) for x, y, tw, th in taken]
        cx, cy = layout.best_box(grid.scene.cost, round(mw / C), round(mh / C), cells)
        best = (0, cx * C, cy * C, cx * C + mw / 2 > w / 2)
    return {"x": round(best[1]), "y": round(best[2]), "w": mw, "h": mh, "align": "right" if best[3] else "left"}


# ---------------------------------------------------------------------------------------------- what's on file

def _scale(s):
    return float((s.get("display") or {}).get("scale", 1.0) or 1.0)


def key(img, s):
    from . import layout
    raw = f"{img}:{Path(img).stat().st_mtime}:{s['w']}x{s['h']}@{_scale(s)}:{VERSION}:{layout.VERSION}"
    return hashlib.sha1(raw.encode()).hexdigest()[:16]


def _file(img, s, kind, desk=""):
    """(`desk`, here and below: the places on the desktop, as place() has it; atom/deskclock.py)"""
    return CACHE / "lock" / f"{key(img, s)}-{desk + '-' if desk else ''}{kind}.json"


def found(img, s, desk=""):
    """What the depth job found for screen s with this wallpaper ({"places", "masks"}), None before it ran."""
    r = util.load_json(_file(img, s, "depth", desk))
    ok = isinstance(r, dict) and "places" in r and all(Path(m).is_file() for m in (r.get("masks") or {}).values())
    return r if ok else None


def places(img, s, cfg=None):
    """(places, masks) for screen s: the depth job's when it's wanted and done, else the plain ones (cached)."""
    if depth_on(cfg) and (r := found(img, s)):
        return r["places"], r["masks"]
    return plain(img, s), {}


def plain(img, s, desk="", scene=None):
    """The places with nothing in front of the time, worked out once."""
    f = _file(img, s, "plain", desk)
    p = util.load_json(f)
    if not isinstance(p, dict):
        p = place(img, s["w"], s["h"], desk=desk, scene=scene)
        util.save_json(f, p)
    return p


def compute(img, s, d, desk=""):
    """(the depth job) The places with depth map `d`, and at each one's plane the foreground's mask at the screen's
    device pixels: {"places", "masks": {face: PNG}}, kept on file."""
    from PIL import Image
    from . import depth
    pw, ph = depth.device_size(s["w"], s["h"], _scale(s))
    got, masks, made = place(img, s["w"], s["h"], d, desk), {}, {}
    for face, p in got.items():
        t = p.get("plane")
        if t is None:
            continue
        if t not in made:
            m = depth.mask(img, d, pw, ph, (0, 0, pw, ph), t, 0.12)
            f = CACHE / "lock" / f"{key(img, s)}-{desk + '-' if desk else ''}{len(made)}.png"
            f.parent.mkdir(parents=True, exist_ok=True)
            tmp = f.with_name(f.name + ".tmp.png")
            Image.merge("LA", (Image.new("L", (pw, ph), 255), Image.fromarray(m))).save(tmp)
            tmp.replace(f)
            made[t] = str(f)
        masks[face] = made[t]
    r = {"image": str(img), "places": got, "masks": masks}
    util.save_json(_file(img, s, "depth", desk), r)
    return r


def tidy(keep):
    """Places and masks of wallpapers no screen shows (`keep`: the keys in use) go after two weeks."""
    d = CACHE / "lock"
    for f in d.glob("*") if d.is_dir() else ():
        if f.name[:16] not in keep and time.time() - f.stat().st_mtime > 14 * 86400:
            f.unlink(missing_ok=True)


# ---------------------------------------------------------------------------------------------- what the greeter loads

# WMO weather codes -> words (the desk clock's: plasmoids/com.viviatech.desk/contents/ui/Weather.js)
SKY = {0: "Clear", 1: "Mostly clear", 2: "Partly cloudy", 3: "Overcast", 45: "Fog", 48: "Fog", 51: "Drizzle", 53: "Drizzle",
       55: "Drizzle", 56: "Drizzle", 57: "Drizzle", 61: "Rain", 63: "Rain", 66: "Rain", 80: "Rain", 81: "Rain", 65: "Heavy rain",
       67: "Heavy rain", 82: "Heavy rain", 71: "Snow", 73: "Snow", 75: "Snow", 77: "Snow", 85: "Snow", 86: "Snow",
       95: "Thunderstorm", 96: "Thunderstorm", 99: "Thunderstorm"}


def _qml(d):
    # (JSON is a JavaScript literal; ASCII only, so no line separator inside a string ends it)
    return ("// Written by atom/lock.py for the lock screen, whose QML can't read files: edits here are replaced\n"
            "import QtQml\nQtObject {\n    readonly property var values: (" + json.dumps(d, ensure_ascii=True) + ")\n}\n")


def write_weather(w=None):
    """The weather for the lock screen, from the desk's (bin/weather.py calls this when it's new)."""
    w = util.load_json(CACHE / "weather.json", {}) if w is None else w
    now = w.get("now") if isinstance(w, dict) else None
    d = {"temp": now["temp"], "sky": SKY.get(now.get("code"), ""), "at": w.get("updated", 0)} if now and "temp" in now else {}
    return util.write_if_changed(WEATHER, _qml(d))


def screen_data(s, p, cfg=None):
    """Everything a face needs on screen s, whose palette is `p`: the picture, the colours, the places and the masks."""
    img = s.get("image")
    if not img or not s.get("w") or not s.get("h") or not Path(img).is_file():
        return None
    d = {"w": s["w"], "h": s["h"], "scale": _scale(s), "picture": _uri(p.get("_wallFit") or img), "original": str(img),
         "fallback": _uri(img), "primary": p["primary"]}
    return _placed(d, cfg)


def _uri(path):
    return Path(path).resolve().as_uri()


def _placed(d, cfg=None):
    """A screen's data with its places and masks as they are on file now."""
    where, masks = places(d["original"], _screen(d), cfg)
    f = addons.thing("face", current(cfg))
    return dict(d, places=where, masks={k: _uri(m) for k, m in masks.items()}, options=options.of_thing(f, cfg) if f else {})


def _screen(d, name=""):
    """Such data as a screen again (what key(), places() and the depth job take)."""
    return {"name": name, "image": d["original"], "w": d["w"], "h": d["h"], "display": {"scale": d["scale"]}}


def write_data(screens, main="", cfg=None):
    f = next((t for t in faces() if t.key == current(cfg)), None)
    if not f or not screens:
        return False
    if not fits(f, screens):
        f = faces()[0]
        screens = {n: dict(x, options=options.of_thing(f, cfg)) for n, x in screens.items()}
    d = {"face": f.key, "url": f.file.as_uri(), "main": main, "screens": screens}
    util.save_json(LAST, d)
    return util.write_if_changed(DATA, _qml(d))


def _last():
    """What the lock screen was last given ({}: nothing yet)."""
    d = util.load_json(LAST, {})
    return d if isinstance(d, dict) else {}


def publish(ss, pals, cfg=None):
    """The greeter's data from the screens (screens.screens()) and their palettes (by connector)."""
    cfg = util.settings() if cfg is None else cfg
    if not on(cfg):
        return False
    out = {s["name"]: d for s in ss if s["name"] in pals and (d := screen_data(s, pals[s["name"]], cfg))}
    tidy({key(d["original"], _screen(d)) for d in out.values()})
    write_weather()
    return write_data(out, next((s["name"] for s in ss if s["main"]), ""), cfg)


def refresh(cfg=None):
    """The same from what's on file, with the places the depth job just found."""
    cfg = util.settings() if cfg is None else cfg
    with util.locked("lockscreen"):
        old = _last()
        if not on(cfg) or not old.get("screens"):
            return False
        now = {n: _placed(d, cfg) if Path(d["original"]).is_file() else d for n, d in old["screens"].items()}
        return write_data(now, old.get("main", ""), cfg)


# ---------------------------------------------------------------------------------------------- Plasma's side

def _before(group, name):
    """What kscreenlockerrc had for a key before Atom (None: nothing)."""
    was = (changes.load()["keys"].get("~/.config/kscreenlockerrc") or {}).get(group, {}).get(name)
    return was[0] if was and was[0] != PLUGIN else None


def plasma_keys(atom):
    """kscreenlockerrc with Atom's picture on the lock screen and Plasma's clock left to its prompt; or as it was."""
    return {("Greeter",): {"WallpaperPlugin": PLUGIN if atom else _before("Greeter", "WallpaperPlugin")},
            ("Greeter", "Wallpaper", PLUGIN, "General"): {"Folder": OUT.as_uri() + "/" if atom else None},
            ("Greeter", "LnF", "General"): {"hideClockWhenIdle": "true" if atom else _before("Greeter][LnF][General", "hideClockWhenIdle")}}


def greeter():
    return next((g for g in GREETERS if os.access(g, os.X_OK)), None)


def _stamp(exe):
    """What the check's answer holds for: this greeter, its screen, our part of it."""
    h = hashlib.sha1()
    for f in (Path(exe), Path("/usr/share/plasma/shells/org.kde.plasma.desktop/contents/lockscreen/LockScreenUi.qml")):
        if f.exists():
            st = f.stat()
            h.update(f"{f}:{st.st_size}:{st.st_mtime_ns}".encode())
    for f in sorted(PACKAGE.rglob("*")):
        if f.is_file():
            h.update(f.read_bytes())
    return h.hexdigest()[:16]


READY = "ATOM lock picture"             # what main.qml says once it's there


def _testing(exe, env, seconds, answer, given=None):
    """Plasma's greeter in its testing mode (it locks nothing), off screen, with a config of its own and Atom's plugin, which
    gets `given` (the data; None: the real one). What `answer(what it said so far)` makes of it once that isn't None and the
    greeter still runs; else False."""
    from . import kde
    with tempfile.TemporaryDirectory(prefix="atom-lock-") as d:
        conf = Path(d) / "config"
        conf.mkdir()
        data = Path(d) / "data/plasma/wallpapers"
        data.mkdir(parents=True)
        (data / PLUGIN).symlink_to(PACKAGE)
        keys = plasma_keys(True)
        if given:
            (Path(d) / DATA.name).write_text(_qml(given))
            keys["Greeter", "Wallpaper", PLUGIN, "General"] = {"Folder": Path(d).as_uri() + "/"}
        (conf / "kscreenlockerrc").write_text(kde.kde_dump({g: {k: v for k, v in ks.items() if v is not None} for g, ks in keys.items()}))
        env = {**os.environ, "XDG_CONFIG_HOME": str(conf), "XDG_DATA_HOME": str(Path(d) / "data"),
               "QT_QPA_PLATFORM": "offscreen", "QT_FORCE_STDERR_LOGGING": "1", **env}
        env.pop("WAYLAND_DISPLAY", None)
        log = Path(d) / "log"
        with open(log, "wb") as f:
            p = subprocess.Popen([exe, "--testing"], env=env, stdin=subprocess.DEVNULL, stdout=f, stderr=f)
            end, said = time.monotonic() + seconds, None
            while said is None and time.monotonic() < end and p.poll() is None:
                time.sleep(0.1)
                said = answer(log.read_text(errors="replace"))
            time.sleep(0.5 if said else 0)                   # (past its first frame)
            ok = said if p.poll() is None else False
            if p.poll() is None:
                p.kill()
            p.wait()
        if ok or ok == "":
            return ok
        util.warn("lock screen: Plasma's greeter didn't open %s: %s", given["url"] if given else "Atom's",
                  " | ".join(log.read_text(errors="replace").strip().splitlines()[-4:]) or f"exit {p.returncode}")
        return False


def try_out(exe, seconds=8):
    """Does Plasma's greeter open Atom's plugin?"""
    return _testing(exe, {"QT_QUICK_BACKEND": "software"}, seconds, lambda said: True if READY in said else None)


BEAT = "ATOM lock beat "                # and what it says every second of a trial: does it draw, the face's Loader, is it no face
BEATS = 2                               # that many with the face there, one after the other: it loaded, and goes on answering
BLIND = "false 0 false"                 # nothing is drawn: no graphics off screen here


def try_face(exe, given, seconds=12):
    """Does the greeter show the face of `given` (the lock screen's data) and go on? "": there's no telling here."""
    def answer(said):
        beats = [ln.partition(BEAT)[2].strip() for ln in said.splitlines() if BEAT in ln]
        if len(beats) > 4 and set(beats) == {BLIND}:
            return ""
        now = [b for b in beats if b != BLIND]
        return None if len(now) < BEATS else set(now) == {"true 1 false"}
    return _testing(exe, {"QT_QUICK_BACKEND": "rhi", "QSG_RHI_BACKEND": "opengl"}, seconds, answer, given)


def fits(f, screens):
    """Can the lock screen wear the face `f`? Atom's own can; somebody else's is tried first, once per version of it and of the
    greeter (the answer's on file). A few seconds."""
    if f.addon.own or not (exe := greeter()):
        return True
    was, of = util.load_json(WORKS, {}) or {}, addons.store.digest(f.addon.folder) + _stamp(exe)
    if (tried := was.get("face") or {}).get("of") != of or tried.get("key") != f.key:
        one = dict(next(iter(screens.values())), trial=True)
        trial = lambda x: try_face(exe, {"face": x.key, "url": x.file.as_uri(), "main": "", "screens": {"": one}})
        said = trial(f)
        if said == "" or not said and not trial(faces()[0]):        # (Atom's own doesn't draw here either: it's not the face)
            return True
        util.save_json(WORKS, was | {"face": (tried := {"of": of, "key": f.key, "name": f.name, "ok": said})})
    return tried["ok"]


def refused(cfg=None):
    """Why the lock screen doesn't wear the face it should, in words; "": it does."""
    tried = (util.load_json(WORKS, {}) or {}).get("face") or {}
    return f"{tried['name']} didn't open there on a try, or didn't answer any more: {faces()[0].name} shows instead" if tried.get("key") == current(cfg) and tried.get("ok") is False else ""


def works():
    """try_out(), once per greeter and version of ours (the answer's on file)."""
    exe = greeter()
    if not exe:
        return False
    stamp, was = _stamp(exe), util.load_json(WORKS, {}) or {}
    if was.get("stamp") != stamp:
        was |= {"stamp": stamp, "ok": try_out(exe)}
        util.save_json(WORKS, was)
    return bool(was.get("ok"))


def ensure(cfg=None):
    """Plasma's lock screen as the settings want it. With a greeter Atom's plugin wasn't tried with yet, Plasma's own
    picture goes back first. Returns whether Atom's is on."""
    from . import kde
    want = on(cfg) and DATA.is_file()
    exe = greeter() if want else None
    if want and (not exe or (util.load_json(WORKS, {}) or {}).get("stamp") != _stamp(exe)):
        kde.kde_set("kscreenlockerrc", plasma_keys(False))
    want = want and works()
    kde.kde_set("kscreenlockerrc", plasma_keys(want))
    return want


# ---------------------------------------------------------------------------------------------- choosing

def sync(cfg=None):
    """The whole of it, from the settings, the screens and their palettes as they are now: the data, the depth job where
    a picture has no depth yet, and Plasma's side. (Seconds for a new wallpaper: theming leaves it to `start()`.)"""
    from . import screens
    cfg = util.settings() if cfg is None else cfg
    with util.locked("lockscreen"):
        if on(cfg):
            ss = screens.screens(cfg)
            pals = {s["name"]: util.load_json(STATE / f"palette-{s['name']}.json") for s in ss}
            publish(ss, {n: p for n, p in pals.items() if isinstance(p, dict) and "primary" in p}, cfg)
            ask_depth(cfg)
        return ensure(cfg)


def start(cfg=None):
    """sync() in the background, gently: after a theming, a change of screens, an update of Plasma."""
    if not on(cfg):
        return
    try:
        subprocess.Popen(["nice", "-n", "10", str(ROOT / "rice.py"), "lockscreen", "sync"], stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    except OSError as e:
        util.warn("lock screen: %s", e)


def ask_depth(cfg=None):
    """Start the depth job for the lock screen's pictures that have none yet."""
    from . import depth
    return depth.request([_screen(d, n) for n, d in (_last().get("screens") or {}).items()], cfg)


def info(cfg=None):
    """For the Theme page: the face in use, what the depth effect costs (its cards draw what's in LAST)."""
    from . import depth
    cfg = util.settings() if cfg is None else cfg
    was = util.load_json(WORKS, {}) or {}
    return {"current": current(cfg), "depth": depth_on(cfg), "installed": depth.info(cfg)["installed"],
            "refused": "This version of Plasma didn't open Atom's lock screen when Atom tried it, so Plasma's own is up. Atom tries again after the next "
                       "update of either." if on(cfg) and was.get("ok") is False else f"{why}." if (why := refused(cfg)) else "",
            "last": str(LAST)}


def doctor():
    """[(ok, what, fix)] for rice.py doctor."""
    from . import kde
    if not on():
        return []
    have = kde.kde_read(HOME / ".config/kscreenlockerrc").get(("Greeter",), {}).get("WallpaperPlugin")
    was = util.load_json(WORKS, {}) or {}
    exe = greeter()
    out = [(have == PLUGIN, "the lock screen is Atom's", "atom lockscreen " + current())]
    if exe and was.get("stamp") == _stamp(exe):
        out.append((bool(was.get("ok")), "Plasma's lock screen opens Atom's part of it", "see ~/.local/state/rice/rice.log"))
    if why := refused():
        out.append((False, f"the lock screen's face: {why}", "atom lockscreen NAME for another; ~/.local/state/rice/rice.log says more"))
    return out


def main(args):
    """`atom lockscreen sync` (the face and its depth are settings: `atom lockscreen [NAME | depth on|off|auto]`)."""
    if args == ["sync"]:
        sync()
        return 0
    return "atom lockscreen [" + "|".join([*(t.key for t in faces()), PLASMA]) + "] | depth on|off|auto"
