"""The screens: which output each Plasma desktop is on, their wallpapers, and everything drawn per screen
from its own palette (palette-<output>.json: the glass band and rim for Glimpse, each bar's islands and clock size). What
stands on their desktops is atom/desk."""
import json
import os
import re
import subprocess
from pathlib import Path

from . import displays, kde, options, panel, util, walls
from .util import CACHE, HOME, STATE
from .walls import palette_for, with_meta

_LAZY = frozenset(("bar", "deskclock", "layout", "lock", "migrate", "palette", "presets", "spots"))


def __getattr__(name):
    if name in _LAZY:
        import importlib
        mod = importlib.import_module(f"{__package__}.{name}")
        globals()[name] = mod
        return mod
    raise AttributeError(f"module {__name__!r} has no attribute {name!r}")



def outputs():
    """The enabled displays (atom/displays.py), left to right."""
    return displays.probe()


MATCH = 3      # px: kscreen-doctor and plasmashell can round a fractional-scale position differently


def screens(cfg=None):
    """Screens left to right: display id, connector (`name`), label, Plasma screen index (0 = main bar),
    logical place and size, desktop containment ids, the current wallpaper (path, "" if not an image file),
    the rice's UI size there (`ui`) and the display's details (`display`)."""
    cfg = util.settings() if cfg is None else cfg
    ds = outputs()
    try:
        desks = json.loads(panel.shell(util.script("desktops", conns=[o.connector for o in ds])))
    except (subprocess.CalledProcessError, ValueError):
        return []
    active = [o for o in ds if not o.mirror]
    by_conn = {o.connector: o for o in active}
    ox0 = min((o.x for o in active), default=0.0)
    oy0 = min((o.y for o in active), default=0.0)
    dx0 = min((d["x"] for d in desks), default=0.0)
    dy0 = min((d["y"] for d in desks), default=0.0)
    found = {}
    for d in desks:
        # 1. Exact connector match from plasmashell's screenForConnector() (immune to coordinate shifts/overlaps)
        o = by_conn.get(d.get("connector") or "")
        if o is None:
            # 2. Raw or origin-normalized coordinate match (Plasma normalizes desktop coords to 0,0)
            near = [x for x in active if abs(x.x - d["x"]) <= MATCH and abs(x.y - d["y"]) <= MATCH]
            if not near:
                near = [x for x in active
                        if abs((x.x - ox0) - (d["x"] - dx0)) <= MATCH
                        and abs((x.y - oy0) - (d["y"] - dy0)) <= MATCH]
            if not near:
                util.warn("desktop %s on Plasma screen %s at %s,%s matches no output (%s)", d["id"], d["screen"],
                          d["x"], d["y"], ", ".join(f"{x.connector}@{x.x:g},{x.y:g}" for x in ds))
                continue
            dw, dh = d.get("w") or 0, d.get("h") or 0
            o = min(near, key=lambda x: (
                min(abs(x.x - d["x"]) + abs(x.y - d["y"]),
                    abs((x.x - ox0) - (d["x"] - dx0)) + abs((x.y - oy0) - (d["y"] - dy0))),
                abs(round(x.w) - dw) + abs(round(x.h) - dh) if dw and dh else 0))
        s = found.setdefault(o.connector, dict(
            id=o.id, name=o.connector, label=o.label, screen=d["screen"], x=d["x"], y=d["y"],
            w=round(o.w), h=round(o.h), main=d["screen"] == 0, desktops=[], image="",
            ui=displays.ui_scale(o, cfg), comfort=displays.standard(o),
            display=dict(o.to_json(), sharedEdges=sorted(displays.shared_edges(o, ds)))))
        s["desktops"].append(d["id"])
        if not s["image"] and (d["image"] or d.get("wallpaper") == "org.kde.image"):
            s["image"] = picture(d["image"], s["w"], s["h"])
    out = sorted(found.values(), key=lambda s: (s["x"], s["y"]))
    if ds and util.has_lock():      # (a command that only reads saves nothing)
        from . import migrate
        for i, conn in displays.remember(ds).items():
            util.log("display %s moved from %s to %s", i, conn, next(d.connector for d in ds if d.id == i))
        migrate.upgrade()
    return out


def _data_file(rel):
    for d in (HOME / ".local/share", *map(Path, (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":"))):
        if (d / rel).exists():
            return d / rel
    return None


def default_wallpaper(look=None):
    """The wallpaper package (a folder) Plasma shows where none was picked: the one the look-and-feel package names
    (`look`: another one than today's), Plasma's own when it names none."""
    look = look or kde.kde_read(HOME / ".config/kdeglobals").get(("KDE",), {}).get("LookAndFeelPackage")
    for name in (look, "org.kde.breeze.desktop"):
        f = name and _data_file(f"plasma/look-and-feel/{name}/contents/defaults")
        image = f and kde.kde_read(f).get(("Wallpaper",), {}).get("Image")
        if image and (d := _data_file(f"wallpapers/{image}")):
            return d
    return _data_file("wallpapers/Next")


def _dark_scheme():
    """Are KDE's colours dark now? (Plasma shows a wallpaper package's dark pictures then, where it has them.)"""
    rgb = re.findall(r"\d+", kde.kde_read(HOME / ".config/kdeglobals").get(("Colors:Window",), {}).get("BackgroundNormal", ""))
    return len(rgb) >= 3 and sum(map(int, rgb[:3])) < 384


def picture(value, w=0, h=0, dark=None):
    """The picture file behind a desktop's wallpaper setting: a file, or a wallpaper package (a folder; "" = Plasma's
    default), whose picture for a screen of w x h it is, its dark one with `dark` colours (None: as KDE's are now).
    "" when there's none Atom can read."""
    where = Path(value.removeprefix("file://")) if value else default_wallpaper()
    if where is None or not where.is_dir():
        return str(where) if where and where.is_file() else ""

    def off(f):
        m = re.fullmatch(r"(\d+)x(\d+)", f.stem)
        fw, fh = (int(m[1]), int(m[2])) if m else (1, 1)
        return abs(fw / fh - (w or 16) / (h or 9)), abs(fw - w)
    for d in ("images_dark", "images") if (_dark_scheme() if dark is None else dark) else ("images",):
        if found := [f for f in (where / "contents" / d).glob("*") if f.suffix.lower() in walls.EXTS]:
            return str(min(found, key=off))
    return ""


def set_images(targets, img):
    panel.shell(util.script("set-wallpapers", want={str(d): f"file://{img}" for s in targets for d in s["desktops"]}))


GLASS_BAND = 160   # logical px of the screen top that Glimpse's glass bar can cover
FULL_DIV = 4      # the launcher's backdrop is made at a quarter of the screen: the blur hides the scaling
CACHE_KEEP = 32   # bounded LRU cache size per picture directory (glass, glass-full, wall-fit)


def _glass_ops(w, h):
    return ("-resize", f"{w}x{h}^", "-gravity", "center", "-extent", f"{w}x{h}",
            "-gravity", "north", "-crop", f"{w}x{GLASS_BAND}+0+0", "+repage",
            "-blur", "0x14", "-modulate", "104,150", "-quality", "90")


def _glass_full_ops(w, h):
    sw, sh = max(1, round(w / FULL_DIV)), max(1, round(h / FULL_DIV))
    return ("-resize", f"{sw}x{sh}^", "-gravity", "center", "-extent", f"{sw}x{sh}",
            "+repage", "-blur", "0x9", "-modulate", "100,135", "-quality", "92")


def _wall_fit_ops(pw, ph):
    return ("-resize", f"{pw}x{ph}^", "-gravity", "center", "-extent", f"{pw}x{ph}",
            "+repage", "-strip", "-quality", "92")


def _pic_targets(img, s):
    """((glass_dir, glass_out, ops), (glass_full_dir, glass_full_out, ops), (wall_fit_dir, wall_fit_out, ops)), or None."""
    import hashlib
    w, h = s.get("w"), s.get("h")
    if not img or not w or not h:
        return None
    mtime = img.stat().st_mtime
    name = s["name"]
    key_wh = hashlib.sha1(f"{img}:{mtime}:{w}x{h}".encode()).hexdigest()[:10]
    scale = float((s.get("display") or {}).get("scale", 1.0) or 1.0)
    pw, ph = max(1, round(w * scale)), max(1, round(h * scale))
    key_px = hashlib.sha1(f"{img}:{mtime}:{pw}x{ph}".encode()).hexdigest()[:10]
    dg, dgf, dwf = CACHE / "glass", CACHE / "glass-full", CACHE / "wall-fit"
    return ((dg, dg / f"{name}-{key_wh}.jpg", _glass_ops(w, h)),
            (dgf, dgf / f"{name}-{key_wh}.jpg", _glass_full_ops(w, h)),
            (dwf, dwf / f"{name}-{key_px}.jpg", _wall_fit_ops(pw, ph)))


def screen_pictures(img, s):
    """Ensure glass, glass_full and wall_fit exist for screen `s` with a single image decode when multiple are missing.
    Returns (glass_path, glass_full_path, wall_fit_path)."""
    specs = _pic_targets(img, s)
    if not specs:
        return "", "", ""
    missing = []
    for d, out, ops in specs:
        if out.exists():
            util.touch_lru(out)
        else:
            missing.append((d, out, ops))
    if len(missing) == 1:
        d, out, ops = missing[0]
        if util.make(out, "magick", f"{img}[0]", *ops):
            util.prune_lru(d, keep=CACHE_KEEP, pattern="*.jpg")
    elif len(missing) > 1:
        import threading
        tag = f"{os.getpid()}-{threading.get_ident()}"
        jobs = []
        cmd = ["magick", f"{img}[0]", "-write", "mpr:orig", "+delete"]
        for d, out, ops in missing:
            d.mkdir(parents=True, exist_ok=True)
            tmp = out.with_name(f".{tag}-{out.name}")
            jobs.append((d, out, tmp))
            cmd += ["(", "mpr:orig", *ops, "-write", str(tmp), "+delete", ")"]
        cmd.append("null:")
        try:
            if util.run(*cmd, timeout=60).returncode == 0:
                for d, out, tmp in jobs:
                    if tmp.exists():
                        tmp.replace(out)
                        util.prune_lru(d, keep=CACHE_KEEP, pattern="*.jpg")
        finally:
            for _, _, tmp in jobs:
                tmp.unlink(missing_ok=True)
    return tuple(str(out) if out.exists() else "" for _, out, _ in specs)


def glass(img, s):
    """The top band of a screen's wallpaper as Plasma shows it (scaled and cropped to the screen),
    blurred and saturated: Glimpse's glass bar shows it aligned with the real desktop (fake backdrop
    blur, so nothing runs on the GPU while the bar sits idle)."""
    import hashlib
    w, h = s.get("w"), s.get("h")
    if not img or not w or not h:
        return ""
    d = CACHE / "glass"
    key = hashlib.sha1(f"{img}:{img.stat().st_mtime}:{w}x{h}".encode()).hexdigest()[:10]
    out = d / f"{s['name']}-{key}.jpg"
    if out.exists():
        util.touch_lru(out)
    elif util.make(out, "magick", str(img) + "[0]", *_glass_ops(w, h)):
        util.prune_lru(d, keep=CACHE_KEEP, pattern="*.jpg")
    return str(out) if out.exists() else ""


def glass_full(img, s):
    """The whole screen's wallpaper as Plasma shows it, blurred and a little saturated: the fullscreen
    launcher's backdrop (a static picture, so opening it costs no blur passes). Made small (FULL_DIV) and
    drawn stretched; the blur hides that."""
    import hashlib
    w, h = s.get("w"), s.get("h")
    if not img or not w or not h:
        return ""
    d = CACHE / "glass-full"
    key = hashlib.sha1(f"{img}:{img.stat().st_mtime}:{w}x{h}".encode()).hexdigest()[:10]
    out = d / f"{s['name']}-{key}.jpg"
    if out.exists():
        util.touch_lru(out)
    elif util.make(out, "magick", str(img) + "[0]", *_glass_full_ops(w, h)):
        util.prune_lru(d, keep=CACHE_KEEP, pattern="*.jpg")
    return str(out) if out.exists() else ""


def wall_fit(img, s):
    """The screen's wallpaper scaled and cropped to exact device pixels (matching Plasma's desktop fit),
    stripped and saved as a fast-decoding JPEG: sharp backdrops (noise, none) decode this in milliseconds
    instead of resizing a 10+ MB original every time."""
    import hashlib
    w, h = s.get("w"), s.get("h")
    if not img or not w or not h:
        return ""
    scale = float((s.get("display") or {}).get("scale", 1.0) or 1.0)
    pw, ph = max(1, round(w * scale)), max(1, round(h * scale))
    d = CACHE / "wall-fit"
    key = hashlib.sha1(f"{img}:{img.stat().st_mtime}:{pw}x{ph}".encode()).hexdigest()[:10]
    out = d / f"{s['name']}-{key}.jpg"
    if out.exists():
        util.touch_lru(out)
    elif util.make(out, "magick", str(img) + "[0]", *_wall_fit_ops(pw, ph)):
        util.prune_lru(d, keep=CACHE_KEEP, pattern="*.jpg")
    return str(out) if out.exists() else ""


RIM_STOPS = 12


def rim(glass_img, p, edge=""):
    """The app drawer's glow line, from one end to the other: the colour of the wallpaper under each stretch of
    its edge (the picture is what's there: the top's own band, or `edge` of the whole screen's), lit up to read as light
    (bright, saturated) and pulled a little toward the primary so it stays one family. Greys take
    the primary's hue. Glimpse draws it as gradient stops along its rim."""
    if not glass_img:
        return []
    from PIL import Image
    from . import palette
    try:
        im = Image.open(glass_img).convert("RGB")
    except OSError:
        return []
    if edge:
        w, h = im.size
        d = max(1, round((w if edge in ("left", "right") else h) * 0.1))
        im = im.crop({"top": (0, 0, w, d), "bottom": (0, h - d, w, h), "left": (0, 0, d, h), "right": (w - d, 0, w, h)}[edge])
        if edge in ("left", "right"):
            im = im.transpose(Image.Transpose.TRANSPOSE)            # (top to bottom becomes left to right)
    cols = im.resize((RIM_STOPS, 1), Image.BOX)
    _, _, ph = palette.to_oklch(p["primary"])
    mood = p.get("_mood", "soft")
    out = []
    for i in range(RIM_STOPS):
        L, C, H = palette.to_oklch("#%02x%02x%02x" % cols.getpixel((i, 0)))
        if mood == "light":     # graphite, which reads on the black strip and on the white frost
            out.append(palette.oklch(0.60, 0.006, 255) if C < 0.03 else
                       palette.oklch(0.62, min(0.14, max(0.08, C * 1.6)), palette.hue_toward(H, ph, 0.25)))
            continue
        if mood in ("void", "graphite"):
            out.append(palette.oklch(min(0.92, max(0.80, L + 0.3)), 0.008, 255))   # starlight / silver
            continue
        H = palette.hue_toward(ph if C < 0.03 else H, ph, 0.25)
        lo, hi = (0.16, 0.26) if mood == "neon" else (0.1, 0.19)
        out.append(palette.oklch(min(0.86, max(0.70, L + 0.25)), min(hi, max(lo, C * 2.0)), H))
    return out


def under_bars(img, s):
    """What of the wallpaper lies along each edge of the screen, for a taskbar that's docked there (layout.bar_strips)."""
    if not img or not s.get("w") or not s.get("h"):
        return {}
    from . import layout, spots
    return spots.kept(img, s, "bars", lambda grid: layout.bar_strips(grid.scene))


def top_scale(s, cfg):
    """The app drawer's scale on screen s (palette _topScale: Glimpse's strip and the shelf it opens): its own size times the
    screen's standard size (`comfort`), apart from the taskbar's."""
    return round(s.get("comfort", 1.0) * options.get("strip.size", cfg=cfg), 2)


def retop(cfg=None):
    """Only the app drawer's size in every screen's palette (`rice.py top size`): Glimpse and the desk read their
    palette live, so nothing else has to run. Each palette carries its screen's standard size (_standard)."""
    cfg = util.settings() if cfg is None else cfg
    changed = 0
    for f in sorted(STATE.glob("palette-*.json")):
        p = util.load_json(f)
        if not isinstance(p, dict) or "_standard" not in p:
            continue
        t = top_scale({"comfort": p["_standard"]}, cfg)
        if p.get("_topScale") != t:
            changed += util.write_if_changed(f, json.dumps(dict(p, _topScale=t), indent=2) + "\n")
    return changed


CLOCK_PT = 11      # the bar clock's points at size 1


def size_clocks(bars, by_screen):
    """KDE's clock, on Atom's bars that have it, in its screen's size: a bar moves to another screen when screens are
    unplugged (the main bar always sits on screen 0)."""
    want = {str(b["id"]): round(CLOCK_PT * by_screen[b["screen"]]["ui"]) for b in bars if b["kind"] == "atom" and b["screen"] in by_screen}
    if want:
        try:
            panel.shell(util.script("clock-sizes", want=want))
        except subprocess.CalledProcessError:
            pass


def screen_palette(s, img, cfg, overrides=None, fallback=None, pics=None):
    """Screen s's palette with its wallpaper `img` (a Path, or None: `fallback`): the theme engine's colours
    plus what its widgets read (the glass and frost, the text zones' measures, its sizes, the docked bar's floor)."""
    from . import bar, palette
    p = with_meta(palette_for(img, cfg, overrides), img) if img else fallback
    g, gf, wf = pics if pics is not None else screen_pictures(img, s)
    sharp = palette.zone_light(wf) if wf else (palette.zone_light(img, aspect=s["w"] / s["h"]) if img and s.get("w") and s.get("h") else {})
    return dict(p, _glass=g, _glassBand=GLASS_BAND, _rim=rim(g, p), _rims={e: rim(gf, p, e) for e in ("bottom", "left", "right")}, _glassFull=gf, _wallFit=wf,
                _wallFade=kde.wallpaper_fade(),                              # the materials fade to a new wallpaper as Plasma's does
                _backdrop=palette.zone_light(gf) if gf else {},             # how bright the launcher's backdrop gets under its text
                _backdropSharp=sharp,                                       # (no blur: sharp wall_fit, already cropped to screen aspect)
                _scale=s["ui"],                                             # size of that bar's widgets
                _standard=s.get("comfort", 1.0),                            # the screen's standard size (the launcher's base)
                _topScale=top_scale(s, cfg),                                # size of the top bar (Glimpse's band)
                _display={k: s["display"][k] for k in ("id", "name", "label", "portrait", "sharedEdges", "scale")},
                _barStrip=under_bars(img, s),                               # per-edge wallpaper busyness/luminance for docked bars
                _floor=panel.floor(p),                                      # the docked bar's floor (Atom FloorWindow)
                _bar=bar.colors(p))                                         # the Atom Bar's styles' colours (qml/AtomBar)


def apply_screens(ss, cfg, fallback):
    """Each screen's palette (with its overrides), for the widgets on its bar, and its bar's island colours."""
    from concurrent.futures import ThreadPoolExecutor
    from . import bar, deskclock, lock, materials, presets
    from .addons import index
    from .desk import show
    pals, by_name = {}, {}
    ovs = presets.overrides()
    index.write()                                       # (what this machine has may have changed)
    pics = {}
    if ss:
        with ThreadPoolExecutor(max_workers=min(6, len(ss))) as ex:
            jobs = {ex.submit(screen_pictures, Path(s["image"]) if s["image"] else None, s): i for i, s in enumerate(ss)}
            for fut, i in jobs.items():
                pics[i] = fut.result()
    built = [(s, screen_palette(s, Path(s["image"]) if s["image"] else None, cfg, ovs.get(s["id"]), fallback, pics=pics.get(i)))
             for i, s in enumerate(ss)]
    for s, p in built:
        util.write_if_changed(STATE / f"palette-{s['name']}.json", json.dumps(p, indent=2) + "\n")
        pals[s["screen"]] = by_name[s["name"]] = p
    materials.write_windows(ss, by_name, cfg)          # the windows' material, for KWin (pkg/atom-glass)
    show.publish(ss, cfg)                              # what stands on the desktops
    deskclock.publish(ss, by_name, cfg)                # (the Customize page's cards of the desktop's clock)
    lock.start(cfg)                                    # the lock screen follows by itself
    try:
        bars = bar.bars()
    except (subprocess.CalledProcessError, ValueError):
        return
    size_clocks(bars, {s["screen"]: s for s in ss})


def refresh(cfg):
    """Everything drawn per screen, from the settings as they are now."""
    p = util.load_json(STATE / "palette.json")
    if p and (ss := screens(cfg)):
        apply_screens(ss, cfg, p)
