"""Where things stand on a wallpaper: the picture as a screen shows it, read once (atom/layout.py's maps, atom/depth.py's depth), and
what the faces of the clock (atom/faces.py) and the desktop's widgets (atom/desk) ask of it. Reading a picture takes a second or
more, standing something on it a few hundredths: so the maps are kept on file, and what stood where too (`kept()`).

numpy is imported where it's used: rice.py imports this for every command, and most find everything on file."""
import hashlib
import json
import os
import time
from pathlib import Path

from . import util

VERSION = 1             # bump when the same things would stand elsewhere
SIDE, EDGE = 0.051, 0.083               # the margins, as shares of the screen: at the sides, at the top and bottom
MAPS = ("Y", "Yhi", "Ylo", "L", "subject", "cost")      # what of a layout.Scene the placing goes by
OLD = 14 * 86400        # a file nobody has asked for in so long goes


def eq_height(w, h):
    """The height of the 16:9 screen that fits in this one: what sizes go by."""
    return min(h, w * 0.5625) if w >= h else w * 0.5625 * 1.35


def unit(w, h):
    """A design pixel, in a screen's own: 1 on a 2226x1252 one. All that's drawn on the desktop is measured in them, so it takes as
    much of a TV as of a laptop."""
    return max(0.6, eq_height(w, h) / 1252)


def scale(s):
    return float((s.get("display") or {}).get("scale", 1.0) or 1.0)


# ---------------------------------------------------------------------------------------------- on file

def _dir():
    return util.CACHE / "spots"


def _key(img, s):
    from . import layout
    return f"{img}:{Path(img).stat().st_mtime}:{s['w']}x{s['h']}:{layout.VERSION}"


def _name(raw):
    return hashlib.sha1(raw.encode()).hexdigest()[:16]


def _used(f):
    """(what's still asked for stays: tidy())"""
    try:
        if time.time() - f.stat().st_mtime > 86400:
            os.utime(f)
    except OSError:
        pass
    return f


def tidy():
    """What was read of pictures nobody has looked at for two weeks goes."""
    for f in _dir().glob("*") if _dir().is_dir() else ():
        if time.time() - f.stat().st_mtime > OLD:
            f.unlink(missing_ok=True)


def scene(img, s):
    """The picture as screen `s` shows it: a layout.Scene, read once."""
    import numpy as np
    from . import layout
    f = _dir() / f"{_name(_key(img, s))}.npz"
    out = layout.Scene.__new__(layout.Scene)
    try:
        with np.load(_used(f)) as z:
            maps = {k: z[k] for k in MAPS}
    except (OSError, ValueError, KeyError, EOFError):
        read = layout.analyse(img, s["w"], s["h"])
        maps = {k: getattr(read, k).astype(np.float32) for k in MAPS}
        f.parent.mkdir(parents=True, exist_ok=True)
        tmp = f.with_name(f".{f.stem}.{os.getpid()}.npz")
        np.savez(tmp, **maps)
        tmp.replace(f)
    vars(out).update(maps, w=s["w"], h=s["h"], H=maps["cost"].shape[0], W=maps["cost"].shape[1])
    return out


def plain(w, h):
    """The scene of a screen without a picture: an even dark, everywhere as calm."""
    import numpy as np
    from . import layout
    out = layout.Scene.__new__(layout.Scene)
    shape, y = (max(1, h // layout.CELL), max(1, w // layout.CELL)), 0.02
    of = {"Y": y, "Yhi": y ** layout.HI, "Ylo": (y + 0.05) ** -layout.LO, "L": 0.15, "subject": 0, "cost": 0}
    vars(out).update({k: np.full(shape, v, np.float32) for k, v in of.items()}, w=w, h=h, H=shape[0], W=shape[1])
    return out


def kept(img, s, what, make, deep=False):
    """What `make(grid)` comes to on screen `s` showing `img`, as JSON, worked out once for each `what` (everything else it goes by).
    `deep`: with the picture's depth, where that has been read (atom/depth.py)."""
    from . import depth
    deep = bool(deep and depth.there(img, s))
    raw = json.dumps([_key(img, s), depth.map_of(img, s).name if deep else "", what, VERSION], sort_keys=True, default=str)
    f = _dir() / f"{_name(raw)}.json"
    if (got := util.load_json(f)) is not None:
        _used(f)
        return got
    got = make(Grid(scene(img, s), depth.load_depth(depth.map_of(img, s)) if deep else None))
    util.save_json(f, got)
    return got


# ---------------------------------------------------------------------------------------------- how it reads there

def ink(sc, cells, big=False):
    """(the ink that reads on `cells`, its contrast there). `big`: letters large enough to go by the light on the whole, not by its
    brightest and darkest bits; light ink carries further there."""
    from . import layout
    hi = float(sc.Yhi[cells].mean()) ** (1 / layout.HI)
    lo = float(sc.Ylo[cells].mean()) ** (-1 / layout.LO) - 0.05
    cl, cd = layout.contrast(hi, lo, "light"), layout.contrast(hi, lo, "dark")
    if big:
        y = float(sc.Y[cells].mean())
        dark = layout.contrast(y, y, "dark") > layout.contrast(y, y, "light") * 2.3
    else:
        dark = cd > cl * 1.35                               # (light unless dark clearly reads better)
    return ("dark", cd) if dark else ("light", cl)


def weak(contrast):
    """What too little contrast costs a spot (nothing from 4.5:1 on)."""
    return max(0.0, (4.5 - contrast) / 3)


def hit(a, b, gap=0):
    """Do two rectangles (x, y, w, h) touch, or come closer than `gap`?"""
    return a[0] < b[0] + b[2] + gap and b[0] < a[0] + a[2] + gap and a[1] < b[1] + b[3] + gap and b[1] < a[1] + a[3] + gap


def by_hand(place, w, h, bw, bh):
    """(x, y, the side its words go by) of a box of `bw` x `bh` put at `place` (options.kinds.Spot): never off the screen."""
    u, at = unit(w, h), place["at"]
    dx, dy = place["x"] * u, place["y"] * u
    x = dx if "left" in at else w - bw - dx if "right" in at else (w - bw) / 2 + dx
    y = dy if "top" in at else h - bh - dy if "bottom" in at else (h - bh) / 2 + dy
    return max(0.0, min(w - bw, x)), max(0.0, min(h - bh, y)), "left" if "left" in at else "right" if "right" in at else "center"


class Grid:
    """The wallpaper on the layout's grid (`scene`), and with a depth map what's nearer than a plane, and where that
    edge is an object's (a real step in depth) and not a slope's."""

    def __init__(self, scene, d=None):
        import numpy as np
        from PIL import Image
        from . import layout
        self.scene, self.C, (self.H, self.W) = scene, layout.CELL, scene.cost.shape
        self.full = d                                       # the depth as it was read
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

    def busy(self, r):
        """How busy it is under a rectangle, 0 to 1."""
        return float(self.scene.cost[self.cells(r)].mean())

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

    def planes(self, y0=0.0, y1=1.0):
        """Depths to stand at: the picture's natural splits, and those of the rows y0..y1 (shares of the height) alone:
        on the whole picture's scale far things lie close together (a gate in the mist against its sky)."""
        if self.d is None:
            return []
        from . import depth
        ts = [p["t"] for p in depth.planes(self.d)]
        area = self.d[int(self.H * y0):max(int(self.H * y0) + 1, int(self.H * y1))]
        top = float(area.max()) if area.size else 0
        if top > 0.02:
            ts += [t * top for n in (2, 3) for t in depth.otsu(area / top, n)] + [0.07, 0.12]
        out = []
        for t in sorted(ts):
            if t >= 0.05 and all(abs(t - o) > 0.03 for o in out):
                out.append(round(float(t), 3))
        return out

    def behind(self, r):
        """The plane a thing on rectangle `r` stands at when it's asked to stand behind something, whatever is there: some of it
        covered, never most, and by a thing's own edge if there's one. None: nothing's near enough there."""
        c, best = self.cells(r), None
        for t in self.planes(max(0.0, r[1] / (self.H * self.C) - 0.1), min(1.0, (r[1] + r[3]) / (self.H * self.C) + 0.1)):
            fg, edge, sharp = self.near(t)
            share = float(fg[c].mean())
            if 0.02 <= share <= 0.55:
                score = abs(share - 0.2) + 0.5 * (1 - float(sharp[c].sum()) / max(1.0, float(edge[c].sum())))
                if best is None or score < best[0]:
                    best = (score, t)
        return best[1] if best else None
