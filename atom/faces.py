"""Where a face of the clock stands on a wallpaper, on the lock screen (atom/lock.py) and on the desktop (atom/desk). Each of Atom's
faces is measured here in shares of the screen or of its own font size, and drawn exactly so by its QML (qml/AtomLock/faces, and the
quiet one's: com.viviatech.desk). One somebody made stands where one of these would (its addon.json's `like`), or on a calm spot of
its own `size`.

    stand(thing, grid, w, h, how)       where that face goes: always `box` (x, y, w, h in the screen's pixels), `ink`, `contrast` and
                                        `plane` (the depth past which the picture covers it; None: nothing does), and what it draws by
    taken(place)                        the rectangles it fills, for what stands beside it"""
from dataclasses import dataclass

from . import addons, spots
from .spots import EDGE, SIDE, eq_height

VERSION = 1             # bump when places change (what's on file goes by it)
CAP = 0.727                             # Inter Display's digits, of the font size
MONUMENT = (0.373, 0.663)               # the font size: of the width, at most this much of the height
WIDE = (0.655, 0.555)                   # one digit of the hours (heavy), of the minutes (thin), of the font size
GAP = 0.04                              # between them
TOWER = (0.70, 0.36)                    # the hours over the minutes, on a portrait screen
TOWER_WIDE = 0.51                       # ... and on a wide one, of the height
LINE = 0.11                             # between those two
STILL = 0.2                             # the quiet clock grown: its font size, of the height of a 16:9 screen that wide
STILL_TALL = 0.36                       # ... on a portrait screen, of the width (the hours over the minutes)
STILL_ROWS = {"w": 2.62, "h": 1.42, "date": (1.03, 0.12, 2.0), "info": (1.28, 0.11, 1.4)}       # in F: y, height, width
STILL_TALL_ROWS = {"w": 1.9, "h": 2.28, "minutes": 0.86, "date": (1.86, 0.09, 1.7), "info": (2.07, 0.08, 1.2)}
ORBIT = 0.36                            # the ring's radius, of the height of a 16:9 screen that wide
DATE = (0.20, 0.062)                    # monument's date and weather, in a corner
COVER = (0.02, 0.34)                    # how much of the time what's near may cover (less: a glitch, more: unreadable)
IDEAL = 0.13
SLOT = 0.46                             # at most this much of any one digit
TOP_CLEAR = 0.34                        # at most this much of any digit's upper third
SHARP = 0.4                             # share of the outline across the time that must be an object's
ANYHOW = {"cover": (0.02, 0.6), "slot": 0.8, "top": 0.6, "sharp": 0.0}      # ... of a face that was told to stand behind it


@dataclass(frozen=True)
class How:
    """How one is to stand: the settings of the clock it's on, and what's there already."""
    desk: bool = False          # on the desktop: the upper left is left to the icons and the work ...
    icons: bool = False         # ... and there are icons
    size: float = 1.0
    place: object = "auto"      # or where somebody put it (options.kinds.Spot)
    depth: str = "auto"         # behind what's near: "auto" where that looks meant, "front" never; told what's in front: "nearest", "behind", "far"
    taken: tuple = ()           # what stands there already: (x, y, w, h)

    @property
    def hand(self):
        return self.place != "auto"

    @property
    def told(self):
        """It was told to stand behind something: less will do."""
        return self.depth not in ("auto", "front")


LOCK = How()


def planes(grid, how, y0=0.0, y1=1.0):
    return [] if how.depth == "front" else grid.cut(how.depth) if how.told else grid.planes(y0, y1)


def _clear(how, xs, ys, wide, high):
    """1 where a thing of that size at (xs, ys) would lie on what's there already, 0 where it wouldn't (arrays of the screen's px)."""
    import numpy as np
    out = np.zeros(np.broadcast(xs, ys).shape)
    for x, y, w, h in how.taken:
        out = np.maximum(out, (xs < x + w) & (x < xs + wide) & (ys < y + h) & (y < ys + high))
    return out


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


def _behind(grid, t, rects, ys, xs, anyhow=False):
    """How plane t's foreground covers these digits, moved to every top-left cell (ys x xs): a score (lower is better,
    inf where it isn't readable or doesn't look meant), and how much of what stays under the ink stands out itself."""
    import numpy as np
    fg, edge, sharp, thick, out = (grid.total(k, t) for k in ("near", "edge", "sharp", "thick", "out"))
    cells = [grid.cells(r) for r in rects]
    n = [(c[0].stop - c[0].start) * (c[1].stop - c[1].start) for c in cells]

    def at(total, c, part=1.0):
        h = max(1, round((c[0].stop - c[0].start) * part))
        y0, x0, x1 = ys[:, None] + c[0].start, xs[None, :] + c[1].start, xs[None, :] + c[1].stop
        y0, y1, x0, x1 = np.minimum(y0, grid.H), np.minimum(y0 + h, grid.H), np.minimum(x0, grid.W), np.minimum(x1, grid.W)
        return total[y1, x1] - total[y0, x1] - total[y1, x0] + total[y0, x0]
    cover = np.stack([at(fg, c) / k for c, k in zip(cells, n)])
    top = np.max([at(fg, c, 1 / 3) / max(1, round((c[0].stop - c[0].start) / 3)) / (c[1].stop - c[1].start) for c in cells], axis=0)
    e, s = sum(at(edge, c) for c in cells), sum(at(sharp, c) for c in cells)
    m, worst = cover.mean(axis=0), cover.max(axis=0)
    lim = ANYHOW if anyhow else {"cover": COVER, "slot": SLOT, "top": TOP_CLEAR, "sharp": SHARP}
    ok = (m >= lim["cover"][0]) & (m <= lim["cover"][1]) & (worst <= lim["slot"]) & (top <= lim["top"]) & (e >= 4) & (s >= lim["sharp"] * e)
    score = (3 * (m - IDEAL) ** 2 + 0.2 * worst + 0.3 * top + 0.2 * (1 - s / np.maximum(e, 1))
             + 1.0 * sum(at(thick, c) for c in cells) / sum(n) - 0.3)
    return np.where(ok, score, np.inf), sum(at(out, c) for c in cells) / sum(n)


def _corner(grid, w, h, block, how):
    """The corner for the date and the weather: the calmest one whose ink reads, off the time (`block`) and what's there; never the
    desktop's upper left."""
    bw, bh = (w * DATE[0], h * DATE[1]) if w >= h else (w * 0.5, h * 0.05)
    bw, bh = max(200, bw), max(60, bh)
    mx, my = w * SIDE, h * EDGE
    best = None
    for bottom in (True, False):
        for right in (True, False):
            if how.desk and not bottom and not right:
                continue
            x, y = w - mx - bw if right else mx, h - my - bh if bottom else my
            c = grid.cells((x, y, bw, bh))
            ink, contrast = spots.ink(grid.scene, c)
            on = any(spots.hit((x, y, bw, bh), r) for r in (block, *how.taken))
            score = float(grid.scene.cost[c].mean()) + 0.5 * spots.weak(contrast) + (0 if bottom else 0.05) + 2 * on
            if best is None or score < best[0]:
                best = (score, {"x": round(x), "y": round(y), "w": round(bw), "h": round(bh),
                                "align": "right" if right else "left", "bottom": bottom, "ink": ink})
    return best[1]


def monument(grid, w, h, how=LOCK):
    """The digits as wide as the screen, or, off somebody who'd be under them, smaller or two over two beside them; clear of the
    upper-left quadrant where the desktop's icons are (on a screen with room for that)."""
    import numpy as np
    full = digits(w, h, 0)[1]
    size = min(how.size, 1.06)                              # (past that it's wider than the screen)
    ts, best, free = planes(grid, how, 0.08, 0.78), None, how.icons and not how.hand
    if how.size != 1 or how.hand:                           # (somebody said how big)
        ways = [(True, size)] if h > w else [(False, size), (True, size)] if not how.hand else [(False, size)]
    else:
        ways = [(True, 1), (True, 0.86)] if h > w else [(False, 1), (False, 0.88), (False, 0.76), (False, 0.64), (True, 1), (True, 0.88)]
    for tower, k in ways:
        rects, f = digits(w, h, 0, tower, k)
        x0, block = min(r[0] for r in rects), rects[-1][1] + rects[-1][3]
        rects = [(r[0] - x0, *r[1:]) for r in rects]
        wide = max(r[0] + r[2] for r in rects)
        if how.hand:
            hx, hy, _ = spots.by_hand(how.place, w, h, wide, block)
            xs, ys = np.array([round(hx / grid.C)]), np.array([round(hy / grid.C)])
            rest = hy
        else:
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
        base = (0.7 * (1 - f / (full * size)) + 0.35 * np.abs(ys[:, None] * grid.C - rest) / h
                + 0.12 * np.abs(xs[None, :] * grid.C + wide / 2 - w / 2) / w + 2 * _clear(how, xs[None, :] * grid.C, ys[:, None] * grid.C, wide, block))
        for t in [None, *ts]:
            score, out = _behind(grid, t, rects, ys, xs, how.told)
            if t is None:                                   # (asked to be behind something: in front only where nothing is)
                score = np.full_like(out, 5.0 if how.told else 0.0)
            score = score + base + 1.05 * out
            if free:
                score = np.where(off, score, np.inf)
            i = np.unravel_index(np.argmin(score), score.shape)
            if np.isfinite(score[i]) and (best is None or score[i] < best[0]):
                x, y = (hx, hy) if how.hand else (float(xs[i[1]] * grid.C), float(ys[i[0]] * grid.C))
                best = (float(score[i]), t, f, [(r[0] + x, r[1] + y, r[2], r[3]) for r in rects], (x, y, wide, block))
    if best is None:                                        # (a tall screen: nowhere beside the icons)
        return monument(grid, w, h, How(how.desk, False, how.size, how.place, how.depth, how.taken))
    score, t, f, rects, area = best
    light = float(np.mean([grid.scene.Y[grid.cells(r)].mean() for r in rects]))
    ink, contrast = spots.ink(grid.scene, grid.cells((*area[:3], area[3] * 0.7)), True)     # (it thins out below)
    return {"box": _box(*area), "size": round(f, 1), "digits": [[round(v, 1) for v in r] for r in rects], "ink": ink, "light": round(light, 3),
            "contrast": round(contrast, 2), "plane": t, "score": round(score, 3), "date": _corner(grid, w, h, area, how)}


def _box(x, y, w, h):
    return {"x": round(x), "y": round(y), "w": round(w), "h": round(h)}


def _calm(grid, w, h, bw, bh, how, rows, tall=False):
    """The calmest spot for a box of `bw` x `bh` cells whose words lie in `rows(side)` (layout.footprint's way), or the one it was
    put on: (x, y in the screen's px, its side, what's under it)."""
    import numpy as np
    from . import layout
    C = grid.C
    if how.hand:
        x, y, align = spots.by_hand(how.place, w, h, bw * C, bh * C)
        cx, cy = min(grid.W - bw, round(x / C)), min(grid.H - bh, round(y / C))
        return x, y, align, layout.measure(grid.scene, cx, cy, bw, bh, align, tall, rows(align))
    (sr, _), (sl, _) = (layout.box_scores(grid.scene, bw, bh, a, tall, rows(a)) for a in ("right", "left"))
    ny, nx = sr.shape
    xs, ys = np.arange(nx)[None, :], np.arange(ny)[:, None]
    right = np.broadcast_to(xs + bw / 2 > grid.W * 0.5, sr.shape)
    score = np.where(right, sr, sl) + 0.06 * (ys + bh / 2) / grid.H + 2 * _clear(how, xs * C, ys * C, bw * C, bh * C)
    mx, my = min(round(w * SIDE / C), (nx - 1) // 2), min(round(h * EDGE / C), (ny - 1) // 2)
    ok = np.zeros(sr.shape, bool)
    ok[my:ny - my, mx:nx - mx] = True
    if how.desk and (off := ok & ((xs >= grid.W / 2) | (ys >= grid.H / 2))).any():      # (the upper left is the icons')
        ok = off
    y, x = (int(v) for v in np.unravel_index(np.argmin(np.where(ok, score, np.inf)), score.shape))
    align = "right" if right[y, x] else "left"
    return x * C, y * C, align, layout.measure(grid.scene, x, y, bw, bh, align, tall, rows(align))


def _stood(grid, how, x, y, w, h, align, m):
    c = grid.cells((x, y, w, h))
    return {"box": _box(x, y, w, h), "align": align, "ink": m["ink"], "contrast": m["contrast"], "busy": m["busy"],
            "light": round(float(grid.scene.Y[c].mean()), 3), "plane": grid.behind((x, y, w, h), how.depth) if how.told else None}


def still(grid, w, h, how=LOCK):
    """The quiet clock grown, on the calmest spot."""
    tall, C = h > w, grid.C
    f = (w * STILL_TALL if tall else eq_height(w, h) * STILL) * how.size
    k = STILL_TALL_ROWS if tall else STILL_ROWS
    f = min(f, (w * (1 - 2 * SIDE)) / k["w"], h * 0.6 / k["h"])
    bw, bh = round(k["w"] * f / C), round(k["h"] * f / C)

    def rows(align):
        def row(y, hh, ww, weight):
            x = k["w"] - ww if align == "right" else (k["w"] - ww) / 2 if align == "center" else 0
            x0, y0 = round(x * f / C), round(y * f / C)
            return x0, y0, max(x0 + 1, round((x + ww) * f / C)), max(y0 + 1, round((y + hh) * f / C)), weight
        time_ = [row(0, CAP, 1.25, 1.0), row(k["minutes"], CAP, 1.25, 1.0)] if tall else [row(0, CAP, 2.5, 1.0)]
        return [*time_, row(*k["date"], 1.0), row(*k["info"], 0.8), (0, 0, bw, bh, 0.12)]
    x, y, align, m = _calm(grid, w, h, bw, bh, how, rows, tall)
    return _stood(grid, how, x, y, bw * C, bh * C, align, m) | {"size": round(f, 1), "stacked": tall}


def sized(grid, w, h, room, how=LOCK):
    """One that says how much room it takes (`room`, in design pixels)."""
    u, C = spots.unit(w, h), grid.C
    k = min(how.size, w * (1 - 2 * SIDE) / room[0] / u, h * 0.8 / room[1] / u)
    bw, bh = max(1, round(room[0] * u * k / C)), max(1, round(room[1] * u * k / C))
    x, y, align, m = _calm(grid, w, h, bw, bh, how, lambda _: [(0, 0, bw, bh, 1.0)])
    return _stood(grid, how, x, y, bw * C, bh * C, align, m) | {"size": round(k, 3)}


def orbit(grid, w, h, how=LOCK):
    """A ring with the time in its middle."""
    R = min(ORBIT * eq_height(w, h) * how.size, w * 0.465, h * 0.445)
    mx, my = R + w * 0.035, R + h * 0.055
    ts = planes(grid, how, 0.1, 0.9)
    x0, y0 = mx, my
    if how.desk and w / 2 + R <= w - mx:                   # (the upper left is the icons': the right half, or the lower)
        x0 = w / 2 + R
    elif how.desk and h / 2 + R <= h - my:
        y0 = h / 2 + R
    if how.hand:
        x, y, _ = spots.by_hand(how.place, w, h, 2 * R, 2 * R)
        middles = [(x + R, y + R)]
    else:
        middles = [(x0 + (w - mx - x0) * i / 12 if w > 2 * mx else w / 2, y0 + (h - my - y0) * j / 4 if h > 2 * my else h / 2)
                   for i in range(13) for j in range(5)]
    found = []
    for cx, cy in middles:
        on = any(spots.hit((cx - R, cy - R, 2 * R, 2 * R), r) for r in how.taken)
        for off in (0.0, -0.2, -0.38):                     # (the text may stand higher in the ring, off what's near)
            ty = cy + off * R
            text = grid.cells((cx - 0.70 * R, ty - 0.30 * R, 1.40 * R, 0.66 * R))
            ink, contrast = spots.ink(grid.scene, text)
            base = (float(grid.scene.cost[text].mean()) + 0.3 * spots.weak(contrast) + 0.12 * abs(cx - w / 2) / w
                    + 0.1 * abs(cy - h / 2) / h + 0.08 * abs(off) + 2 * on)
            found.append((base, cx, cy, ty, ink, None, contrast))
            ring = grid.cells((cx - R, cy - R, 2 * R, 2 * R))
            for t in ts:
                fg, edge, sharp = grid.near(t)
                anyhow = how.told
                if float(fg[text].mean()) <= (0.3 if anyhow else 0.02) and 0.04 <= float(fg[ring].mean()) <= (0.7 if anyhow else 0.5) \
                        and int(sharp[ring].sum()) >= (0 if anyhow else SHARP * max(1, int(edge[ring].sum()))):
                    found.append((base - (3 if anyhow else 0.12), cx, cy, ty, ink, t, contrast))
    _, cx, cy, ty, ink, t, contrast = min(found, key=lambda s: s[0])
    return {"box": _box(cx - R, cy - R, 2 * R, 2 * R), "x": round(cx, 1), "y": round(cy, 1), "r": round(R, 1), "textY": round(ty, 1),
            "ink": ink, "contrast": round(contrast, 2), "plane": t}


def quiet(grid, w, h, how=LOCK):
    """The small one, on a calm corner (atom/layout.py), or with its date above it behind the top of something near (atom/depth.py):
    `arrangement` "depth" then. `inset`: how far in from its box its words lie."""
    import numpy as np
    from . import depth, layout
    sc, C = grid.scene, grid.C
    stack = layout.stacked(w, h)
    cw, ch = layout.clock_size(grid.W, grid.H, how.size)
    if how.hand:
        px, py, align = spots.by_hand(how.place, w, h, cw * C, ch * C)
        x, y = min(grid.W - cw, round(px / C)), min(grid.H - ch, round(py / C))
        ok = np.zeros((grid.H - ch + 1, grid.W - cw + 1), bool)
        ok[y, x] = True
    else:
        score, right, _ = layout.calm_scores(sc, cw, ch, stack)
        ok = layout.allowed(grid.W, grid.H, cw, ch, [grid_box(grid, r) for r in how.taken])
        y, x = (int(v) for v in np.unravel_index(np.argmin(np.where(ok, score, np.inf)), score.shape))
        px, py, align = x * C, y * C, "right" if right[y, x] else "left"
    m, plane, arrangement = layout.measure(sc, x, y, cw, ch, align, stack), None, ""
    if grid.full is not None and how.depth != "front" and not stack:         # (portrait screens keep their own arrangement)
        anyhow, at = how.told, depth.cut(grid.full, how.depth) if how.told else None
        pick = depth.choose(grid.full, sc.cost, (cw, ch), lambda ys, xs: ok, anyhow=anyhow, sides=(align,) if how.hand else ("left", "right"), at=at)
        if pick and (anyhow or how.hand or pick["score"] <= depth.plain_score(sc.cost, x, y, cw, ch, align) + depth.SLACK):
            plane, arrangement = round(pick["t"], 3), "depth"
            if not how.hand:
                px, py, align = pick["x"] * C, pick["y"] * C, pick["align"]
            m = depth.measure(sc, pick["x"], pick["y"], cw, ch, align)
    return {"box": _box(px, py, cw * C, ch * C), "align": align, "stacked": stack, "ink": m["ink"], "busy": m["busy"], "contrast": m["contrast"],
            "plane": plane, "arrangement": arrangement, "inset": round(max(min(cw * C, ch * C) * 0.07, 30))}


def grid_box(grid, r):
    """A rectangle in cells, all it touches: (x, y, w, h)."""
    c = grid.cells(r)
    return c[1].start, c[0].start, c[1].stop - c[1].start, c[0].stop - c[0].start


OURS = {"quiet": quiet, "monument": monument, "still": still, "orbit": orbit}


def stand(thing, grid, w, h, how=LOCK):
    """Where the face `thing` goes on a `w` x `h` screen."""
    if thing["size"]:
        return sized(grid, w, h, thing["size"], how)
    return OURS.get(thing.key if thing.addon.own else thing["like"], still)(grid, w, h, how)


def says(thing):
    """What of a face its place goes by (for what's kept on file)."""
    return [thing.key if thing.addon.own else thing["like"], thing["size"]]


def taken(place):
    """The rectangles a face fills."""
    rect = lambda b: (b["x"], b["y"], b["w"], b["h"])
    return [*map(tuple, place["digits"]), rect(place["date"])] if "digits" in place else [rect(place["box"])]


def everywhere(img, s, where, deep=False, how=LOCK):
    """{face: its place} of every face there is for `where` ("desktop", "lock") on screen `s` showing `img`; with the picture's depth
    where it has been read (`deep`)."""
    some = [t for t in addons.things("face") if where in t["where"]]
    make = lambda grid: {t.key: stand(t, grid, s["w"], s["h"], how) for t in some}
    return spots.kept(img, s, ["faces", VERSION, [[t.key, *says(t)] for t in some], repr(how)], make, deep)
