"""Where the widgets of a screen stand on its wallpaper.

What somebody put somewhere comes first. Then the clock, which asks for the most (atom/faces.py), and the others in the order of their
list: right under the one before, flush with it, where that's calm; else in the calmest free corner, at the margins, or in line with
one that stands there; else on the calmest spot there is, smaller where there's little room. By themselves they keep off the upper left quadrant (that's for icons and
work), the taskbar's edge and each other."""
from dataclasses import dataclass

from .. import addons, depth, faces, layout, spots

VERSION = 1             # bump when the same widgets would stand elsewhere
CALM = 0.35             # how busy it may be under the one before, to stand there
BETTER = 0.2            # how much calmer another spot has to be than the best corner
BESIDE = 0.04           # what a free corner has over a spot beside something
GAP = 0.02              # the room between two of them, of the height of a 16:9 screen that wide
LINE = (560, 34)        # a line of a clock's, where there's no clock
PLATE = 16              # what a plate of glass is larger than what's on it, all round


@dataclass(frozen=True)
class Asked:
    """A widget, as far as its place goes by it."""
    id: str
    face: object = None         # a clock's (atom/addons Thing); None: it's no clock
    size: tuple = ()            # in design pixels
    smallest: float = 1.0       # what of that still reads
    k: float = 1.0              # the setting "size"
    place: object = "auto"
    depth: str = "front"        # faces.How's
    plated: bool = False        # it's on a plate of glass (which is in `size`, but for a clock's)

    @property
    def hand(self):
        return self.place != "auto"

    def says(self):
        return [self.id, [self.face.key, *faces.says(self.face)] if self.face else None, self.size, self.smallest, self.k, self.place, self.depth, self.plated]


@dataclass(frozen=True)
class Above:
    """What the next one goes under: a widget's rectangle, the side its words go by, how far in from there they are, and the room to
    leave below it."""
    rect: tuple
    align: str
    inset: float
    gap: float


def face_of(w):
    """The face the clock `w` wears: the one that's set, the quiet one where that isn't there or isn't for the desktop."""
    some = [t for t in addons.things("face") if "desktop" in t["where"]]
    return next((t for t in some if t.key == w["face"]), some[0])


def asked(w, line=False, cfg=None):
    """What the widget `w` (a desk.Widget) asks for its place. Its depth by itself is the depth effect's: on or off (atom/depth.py)."""
    d = w["depth"] or "front"
    if d == "auto" and not depth.enabled(cfg):
        d = "front"
    plated = w["back"] == "glass"
    if w.thing["clock"]:
        return Asked(w.id, face_of(w), k=w["size"], place=_hashed(w["place"]), depth=d, plated=plated)
    size = tuple(n + 2 * PLATE * plated for n in (LINE if line else w.size))
    return Asked(w.id, None, size, 0.6 if line else w.thing["smallest"], w["size"], _hashed(w["place"]), "front" if d == "auto" else d, plated)


def _hashed(place):
    return place if place == "auto" else {k: place[k] for k in ("at", "x", "y")}


def places(grid, w, h, some, icons=False):
    """{id: its place} of the widgets `some` (Asked) on a `w` x `h` screen (`grid`: spots.Grid): `box`, `align` (the side its words go
    by), `ink`, `contrast`, `busy`, `plane` (what's nearer than it covers it; None: nothing does), `u` (its design pixel, in the
    screen's), and all that a face draws by."""
    out, taken, lines, before = {}, [], [], None
    gap = GAP * spots.eq_height(w, h)
    for a in [a for a in some if a.hand] + [a for a in some if not a.hand and a.face] + [a for a in some if not a.hand and not a.face]:
        if a.face:
            there = tuple((x - gap, y - gap, ww + 2 * gap, hh + 2 * gap) for x, y, ww, hh in taken)
            p = faces.stand(a.face, grid, w, h, faces.How(True, icons, a.k, a.place, a.depth, there))
            rects, u = faces.taken(p), spots.unit(w, h) * a.k
            if len(rects) == 1 and "r" not in p:            # (nothing stands under a time as wide as the screen, or under a ring)
                before = Above(rects[0], p["align"], p.get("inset", 0), gap + PLATE * u if a.plated else layout.CELL if "inset" in p else gap)    # (the quiet one has room under its words)
            elif "date" in p:
                lines.append((rects[-1], p["date"]["align"]))
            p = p | {"u": round(u, 4)}
        else:
            p = _stand(grid, w, h, a, taken, lines, before)
            rects = [_rect(p["box"])]
            lines.append((rects[0], p["align"]))
            if not a.hand:
                before = Above(rects[0], p["align"], PLATE * p["u"] * a.plated, gap)
        out[a.id] = p
        taken += rects
    return {a.id: out[a.id] for a in some}


def _rect(b):
    return b["x"], b["y"], b["w"], b["h"]


def _stand(grid, w, h, a, taken, lines, before):
    u = spots.unit(w, h) * a.k
    big = (min(a.size[0] * u, w * (1 - 2 * spots.SIDE)), min(a.size[1] * u, h * 0.8))
    k0 = min(big[0] / a.size[0], big[1] / a.size[1])            # (in its shape: what's left of it on a small screen)
    for k in (1.0,) if a.hand else (1.0, (1 + a.smallest) / 2, a.smallest):
        bw, bh = a.size[0] * k0 * k, a.size[1] * k0 * k
        found = spots.by_hand(a.place, w, h, bw, bh) if a.hand else _calm(grid, w, h, bw, bh, taken, lines, before, PLATE * k0 * k * a.plated)
        if found:
            break
    else:                                                       # (nowhere left: the corner by the clock, over what's there)
        found = (w - w * spots.SIDE - bw, h - h * spots.EDGE - bh, "right")
    x, y, align = found
    r = (x, y, bw, bh)
    ink, contrast = spots.ink(grid.scene, grid.cells(r))
    return {"box": {"x": round(x), "y": round(y), "w": round(bw), "h": round(bh)}, "align": align, "ink": ink, "contrast": round(contrast, 2),
            "busy": round(grid.busy(r), 3), "plane": grid.behind(r, a.depth) if a.depth not in ("auto", "front") else None, "u": round(k0 * k, 4)}


def _calm(grid, w, h, bw, bh, taken, lines, before, inset=0.0):
    """(x, y, side) for something of that size that nobody put anywhere; None: there's no room for it. `lines`: what it can stand in
    line with, [(rectangle, side)]. `inset`: how far in its words are: they go in line with those over them."""
    gap, mx, my = GAP * spots.eq_height(w, h), w * spots.SIDE, h * spots.EDGE
    clear = lambda x, y, of: not any(spots.hit((x, y, bw, bh), t, gap * 0.98) for t in of)
    inside = lambda x, y: x >= mx * 0.5 and x + bw <= w - mx * 0.5 and y >= my * 0.98 and y + bh <= h - my * 0.98
    if before:
        (x, y, ww, hh), side, by = before.rect, before.align, before.inset - inset
        ux, uy = x + by if side == "left" else x + ww - by - bw if side == "right" else x + (ww - bw) / 2, y + hh + before.gap
        if inside(ux, uy) and clear(ux, uy, [t for t in taken if t != before.rect]) and grid.busy((ux, uy, bw, bh)) < CALM:
            return ux, uy, side
    some = [(0, w - mx - bw, h - my - bh, "right"), (0, mx, h - my - bh, "left"), (0, w - mx - bw, my, "right")]
    for (x, y, ww, hh), side in lines:
        flush = x if side == "left" else x + ww - bw
        some += [(BESIDE, x - gap - bw, y + hh - bh, side), (BESIDE, x + ww + gap, y + hh - bh, side),
                 (BESIDE, flush, y - gap - bh, side), (BESIDE, flush, y + hh + gap, side)]
    best = min(((over + grid.busy((x, y, bw, bh)), x, y, side) for over, x, y, side in some
                if inside(x, y) and (x >= w / 2 or y >= h / 2) and clear(x, y, taken)), default=None, key=lambda c: c[0])
    if best and best[0] < CALM:
        return best[1:]
    C = grid.C
    cw, ch = max(1, -int(-bw // C)), max(1, -int(-bh // C))
    if cw < grid.W and ch < grid.H:
        round_ = [faces.grid_box(grid, (x - gap, y - gap, ww + 2 * gap, hh + 2 * gap)) for x, y, ww, hh in taken]
        cx, cy = layout.best_box(grid.scene.cost, cw, ch, round_)
        x, y = float(cx * C), float(cy * C)
        if clear(x, y, taken) and (not best or grid.busy((x, y, bw, bh)) < best[0] - BETTER):
            return x, y, "right" if x + bw / 2 > w / 2 else "left"
    return best[1:] if best else None


def resolved(back, p):
    """What stands behind a widget at the place `p`: "auto" is a shade where its words wouldn't read."""
    return back if back != "auto" else "shade" if layout.needs_backing(p.get("busy", 0), p.get("contrast", 21)) else "none"


def stand(s, some, icons=False):
    """places() on screen `s` with the picture it shows, worked out once. A screen without a picture that can be read is an even dark."""
    img, w, h = s.get("image"), s["w"], s["h"]
    make = lambda grid: places(grid, w, h, some, icons)
    if img:
        try:
            return spots.kept(img, s, ["desk", VERSION, faces.VERSION, icons, [a.says() for a in some]], make, any(a.depth != "front" for a in some))
        except OSError as e:
            from .. import util
            util.warn("desk: %s on %s can't be read: %s", img, s["name"], e)
    return make(spots.Grid(spots.plain(w, h)))
