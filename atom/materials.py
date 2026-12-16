"""Surface materials: what each screen's taskbar islands, launcher (and power page) and windows are made of.
Windows means apps, the on-screen keyboard, notifications, the game menu and Atom Settings.

Seven materials, in three kinds:
  opaque     solid (Solid), satin (Satin), aurora (Aurora): nothing behind shows through
  wallpaper  matte (Sanded glass: the wallpaper blurred), none (Clear: the wallpaper itself): the wallpaper
             shows, never the windows behind
  live       clear (Blur: KWin's live blur of whatever is behind), liquid (Liquid glass): windows behind show
Each is a field as big as the screen, and every surface shows its own cut of it (qml/Atom/material.frag), so
one material looks the same on every surface of a screen.

Each screen (display id) keeps three plain values, one per part (settings materials.<display id> =
{taskbar, launcher, windows}). Nothing links or overrides them. The Theme page's "All screens" and its
"Wear it on" chips only choose what one pick writes. A screen with no entry wears the main screen's, so a new
screen mirrors the main one. With no entries at all, the old settings apply: bar.style, backdrop.style, and
Blur for the windows (how they looked before). The first pick writes an entry for every screen plugged in,
so a later pick never changes a screen it wasn't made on.

Every palette carries its screen's three (`_materials`) for the shell (Prefs.material(), Atom Material). The
windows' part also goes to KWin (WINDOWS, window-materials.json): pkg/atom-glass draws it under each app window
on that screen.
"""
import json
import os

from . import tokens, util
from .util import STATE

# id -> (Theme page name, kind, material.frag mode; None: not a field of material.frag)
MATERIALS = {
    "solid": ("Solid", "opaque", 0),
    "satin": ("Satin", "opaque", 1),
    "aurora": ("Aurora", "opaque", 2),
    "matte": ("Sanded glass", "wallpaper", 3),
    "clear": ("Blur", "live", 5),
    "liquid": ("Liquid glass", "live", None),
    "none": ("Clear", "wallpaper", 4),
}
PARTS = ("taskbar", "launcher", "windows")
DEFAULTS = {"taskbar": "solid", "launcher": "matte", "windows": "clear"}
LEGACY = {"noise": "none"}          # backdrop.style's sharp wallpaper with grain (before 1.2): now Clear

# How the windows wear each material under an app (the KWin underlay; the app's own translucency lies over it):
# the veil of the screen's darkest surface over the field and the grain. Live materials have no underlay.
WINDOW_LOOK = {
    "solid": {"veil": 0.0, "grain": 0.0},
    "satin": {"veil": 0.0, "grain": 0.075},
    "aurora": {"veil": 0.08, "grain": 0.0},
    "matte": {"veil": 0.34, "grain": 0.05},
    "none": {"veil": 0.2, "grain": 0.0},
}
# Liquid glass under an app: KWin draws LiquidGlass's card (pkg/atom-glass/src/card.h) the size of the window's
# frame, over what really lies behind it, bent towards the centre at the rim. The app's own translucency lies
# over it, so it tints less than a sheet's card (0.62 dark / 0.85 light), and its frost (logical px) clears
# towards the rim (x frost_edge) so the bend there reads sharp while the middle stays calm behind the app's text.
# KWin reads these live (no rebuild): tune them here.
WINDOW_LIQUID = {"frost": 8.0, "frost_edge": 0.1, "tint": 0.3}
WINDOWS = STATE / "window-materials.json"
WINDOWS_FORMAT = 1


def valid(name):
    """A material id (legacy names mapped), or None."""
    name = LEGACY.get(name, name)
    return name if name in MATERIALS else None


def legacy(cfg):
    """The parts as the settings before per-screen materials had them (bar.style, backdrop.style)."""
    out = dict(DEFAULTS)
    bar = valid(((cfg.get("bar") or {}).get("style")) or "")
    bd = valid(((cfg.get("backdrop") or cfg.get("blur") or {}).get("style")) or "")
    if bar:
        out["taskbar"] = bar
    if bd:
        out["launcher"] = bd
    return out


def of(display_id, cfg=None, main_id=None):
    """Screen `display_id`'s three materials {taskbar, launcher, windows}: its own, else the main screen's,
    else the old settings (see the module docstring)."""
    cfg = util.settings() if cfg is None else cfg
    table = cfg.get("materials") if isinstance(cfg.get("materials"), dict) else {}
    base = legacy(cfg)
    main = table.get(main_id) if main_id else None
    if isinstance(main, dict):
        base.update({p: valid(main.get(p) or "") or base[p] for p in PARTS})
    own = table.get(display_id)
    if isinstance(own, dict):
        base.update({p: valid(own.get(p) or "") or base[p] for p in PARTS})
    return base


def main_id(ss):
    return next((s["id"] for s in ss if s.get("main")), ss[0]["id"] if ss else None)


def of_screens(ss, cfg=None):
    """{display id: {taskbar, launcher, windows}} for the screens `ss` (screens.screens())."""
    cfg = util.settings() if cfg is None else cfg
    m = main_id(ss)
    return {s["id"]: of(s["id"], cfg, m) for s in ss}


def choose(name, parts, ids, ss):
    """Wear `name` on `parts` of the screens `ids` (display ids). Every screen plugged in gets an entry of its
    own first (what it wears now), so this pick changes only what it names. Returns the new table."""
    name = valid(name)
    if not name:
        raise ValueError("no such material")
    parts = [p for p in parts if p in PARTS] or list(PARTS)
    cfg = util.user_settings()
    eff = util.settings()
    table = dict(cfg.get("materials") or {}) if isinstance(cfg.get("materials"), dict) else {}
    for i, now in of_screens(ss, eff).items():
        table[i] = dict(now, **{k: v for k, v in (table.get(i) or {}).items() if k in PARTS and valid(v)})
    for i in ids:
        table[i] = dict(table.get(i) or of(i, eff, main_id(ss)), **{p: name for p in parts})
    cfg["materials"] = table
    util.save_settings(cfg)
    return table


# ------------------------------------------------------------------------------------------- the windows
def window_contract(ss, pals, cfg=None):
    """What KWin's atom_glass effect draws under app windows, per output (connector): the windows' material on
    that screen, material.frag's numbers for it, the palette's colours and the screen's picture (the frost for
    Sanded glass, the wallpaper for Clear). The effect reads it again whenever the file changes.
    pals: {connector: palette}. Blur draws nothing (`mode` -1: KWin's blur stays); Liquid glass has no underlay
    either (`mode` -1) but a `liquid` entry: the effect draws a liquid glass card under each translucent window."""
    cfg = util.settings() if cfg is None else cfg
    m = main_id(ss)
    out = {}
    for s in ss:
        p = pals.get(s["name"]) or {}
        mat = of(s["id"], cfg, m)["windows"]
        mode = MATERIALS[mat][2] if mat in WINDOW_LOOK else -1
        look = WINDOW_LOOK.get(mat, {"veil": 0.0, "grain": 0.0})
        pic = p.get("_glassFull") if mat == "matte" else p.get("_wallFit") if mat == "none" else ""
        out[s["name"]] = {
            "material": mat, "mode": mode, "light": p.get("_scheme") == "light",
            "veil": look["veil"], "grain": look["grain"], "picture": pic or "",
            **{k: p.get(k, tokens.FALLBACK.get(k, "#000000"))
               for k in ("surface_lowest", "surface_high", "primary", "secondary", "tertiary")},
        }
        if mat == "liquid":
            out[s["name"]]["liquid"] = dict(WINDOW_LIQUID)
    return {"format": WINDOWS_FORMAT, "radius": tokens.TOKENS["radius"]["md"],
            "exclude": ["atom-settings", "systemsettings", "org.kde.plasmashell", "plasmashell"], "outputs": out}


def write_windows(ss, pals, cfg=None):
    path = os.environ.get("ATOM_WINDOW_MATERIALS") or str(WINDOWS)
    return util.write_if_changed(path, json.dumps(window_contract(ss, pals, cfg), indent=2) + "\n")


# ------------------------------------------------------------------------------------------- applying
def apply(ss=None, cfg=None):
    """After a pick: each palette's `_materials` (the shell reads them live), the windows' file for KWin, and the
    bars whose islands changed (Colorizer: blur only under Blur islands). Returns how many palettes changed."""
    from . import screens
    cfg = util.settings() if cfg is None else cfg
    ss = screens.screens(cfg) if ss is None else ss
    mats = of_screens(ss, cfg)
    pals, changed = {}, 0
    for s in ss:
        f = STATE / f"palette-{s['name']}.json"
        p = util.load_json(f)
        if not isinstance(p, dict):
            continue
        if p.get("_materials") != mats[s["id"]]:
            p = dict(p, _materials=mats[s["id"]])
            changed += util.write_if_changed(f, json.dumps(p, indent=2) + "\n")
        pals[s["name"]] = p
    write_windows(ss, pals, cfg)
    screens.restyle_bars()
    return changed
