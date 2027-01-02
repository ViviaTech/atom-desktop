"""Surface materials: what each screen's taskbar, launcher (and power page), panels, windows and on-screen keyboard
are made of. Panels are the taskbar's sheets (the Control Center, the calendar, an app's menu); windows are apps,
notifications, the game menu and Atom Settings.

Seven of Atom's own, in four kinds (their `ground`), and the ones people add (`atom addon add`, atom/addons):
  opaque       solid (Solid), satin (Satin), aurora (Aurora): nothing behind shows through
  wallpaper    the wallpaper shows, blurred or not, never the windows behind
  live         clear (Blur: KWin's blur of whatever is behind), matte (Sanded glass: that, with grain), liquid (Liquid glass)
  transparent  none (Clear): whatever is behind, as it is
Each is a field as big as the screen, and every surface shows its own cut of it, so one material looks the same on
every surface of a screen. All but Liquid glass (LiquidGlass) are one GLSL function in Atom's frame, which an add-on brings
(qml/Atom/materials/README.md; atom/material_kit.py checks and builds them).

A screen's surfaces are settings like any other (atom/options): taskbar.material, launcher.material, panels.material,
windows.material and keyboard.material, and what each place adds to its own (taskbar.tint, panels.frost ...). What a screen
has of its own is its own; else it wears what every screen does; else what Atom starts with.

The shell reads the settings themselves (Prefs.material(), Prefs.adds). KWin gets the windows' part (WINDOWS,
window-materials.json): pkg/atom-glass draws it under each app window on that screen.

A material's own options (settings materials.<its name>.<option>) are the same wherever it's worn.

A mix is a material with a place's choices under a name (settings mixes.<id> = {name, material, adds}), to wear on any
place. Wearing one writes the same plain settings as picking them one by one: changing or deleting it later changes
nothing that wears it.
"""
import json
import os
import re

from . import addons, kde, material_kit, options, palette, tokens, util
from .options import stores
from .options.table import ADDS, PLACES
from .util import STATE

# what KWin's effect calls some of Atom's own in its contract (`mode`)
MODES = {"solid": 0, "satin": 1, "aurora": 2, "matte": 3, "none": 4, "clear": 5}
PARTS = tuple(p for p, (_, _, material) in PLACES.items() if material)      # the places with a material of their own
TINT_AMOUNT = 0.25      # how much of a place's colour, where nobody chose (Liquid glass: its own)

# Liquid glass's own tint and frost on a surface that carries text ("card": the reference's GlassCard), light and dark:
# (colour, how much, frost). qml/Atom/LiquidGlass.qml and pkg/atom-glass/src/card.h have the same (tests hold them to it).
CARD = {True: ("#ffffff", 0.85, 3.0), False: ("#282828", 0.62, 3.0)}
# ...and KWin draws that one under app windows
WINDOW_LIQUID = {"glass": "card"}
# The least an app's own fill covers of what's behind it where Atom sets that fill (atom/apps.py GLASS_FILLS)
APP_FILL = 0.3
WINDOWS = STATE / "window-materials.json"
WINDOWS_FORMAT = 1


def there():
    """Every material there is, {its name: the thing}: Atom's own in their order, then the added ones."""
    return {t.key: t for t in addons.things("material")}


def valid(name):
    """The name of a material there is; else None."""
    return name if name in there() else None


def _bare(name):
    return re.sub(r"[^a-z0-9]", "", str(name).lower())


def find(name):
    """What a person types, as a material's name in the settings: what it's called (Blur, Sanded glass, Clear; the case and the
    spaces don't matter) goes before that, as Blur's is `clear`. None: no such material."""
    have = there()
    return next((k for k, t in have.items() if _bare(t.name) == _bare(name)), None) or next((k for k in (str(name).lower(), name) if k in have), None)


def name_of(mid):
    t = there().get(mid)
    return t.name if t else mid


def ids():
    return list(there())


def catalog(cfg=None):
    """Every material for `atom material list`: what the index says of each, `yours`, and its options with their values."""
    from .addons import index
    cfg = util.settings() if cfg is None else cfg
    return [index.of_thing(t) | {"yours": not t.addon.own, "options": [index.of_option(o) | {"value": options.used(o, cfg)} for o in t.options]}
            for t in there().values()]


def param_vector(t, cfg=None):
    """A material's options as its shader is handed them: four numbers."""
    cfg = util.settings() if cfg is None else cfg
    vals = [round(float(options.used(o, cfg)), 6) for o in t.options]
    return vals + [0.0] * (material_kit.MAX_OPTIONS - len(vals))


def worn(ss=None, cfg=None):
    """{material id: [(connector, part)]} for every material a screen wears now."""
    from . import screens
    cfg = util.settings() if cfg is None else cfg
    ss = screens.screens(cfg) if ss is None else ss
    out = {}
    for s in ss:
        for part, mid in of(s["id"], cfg).items():
            out.setdefault(mid, []).append((s["name"], part))
    return out


def forget(mid):
    """What the settings say of material `mid` goes (it's being removed): every place that wore it is as if it had never been
    picked there. Returns whether they said anything."""
    with util.edit_settings() as cfg:
        table = cfg.get("screens")
        said = stores.read(cfg, ["materials", mid]) is not None
        stores.write(cfg, ["materials", mid], None)
        for e in [cfg, *(e for e in (table.values() if isinstance(table, dict) else ()) if isinstance(e, dict))]:
            for place in PLACES:
                at = [*place.split("."), "material"]
                if stores.read(e, at) == mid:
                    stores.write(e, at, None)
                    said = True
    return said


def of(display, cfg=None):
    """What screen `display`'s surfaces are made of, {part: id}."""
    cfg = util.settings() if cfg is None else cfg
    return {p: options.get(f"{p}.material", display, cfg) for p in PARTS}


def adds(place, display=None, cfg=None):
    """What `place` adds to its material on screen `display` (None: what holds on every screen): {tint, amount, frost, readable}
    (the keys: their material and outline too)."""
    cfg = util.settings() if cfg is None else cfg
    return {k: options.get(f"{place}.{k}", display, cfg) for k in ADDS[place]}


def worn_adds(place, display=None, cfg=None):
    """What `place` actually wears: for `taskbar.docked`, anything left as "auto" ("as the bar") follows `taskbar`."""
    a = adds(place, display, cfg)
    if place != "taskbar.docked":
        return a
    b = adds("taskbar", display, cfg)
    return {k: b[k] if v == "auto" else v for k, v in a.items()}


def main_id(ss):
    return next((s["id"] for s in ss if s.get("main")), ss[0]["id"] if ss else None)


def under_apps(ss, cfg=None, theme=None):
    """Do the apps' windows wear a glass that shows what's behind (Liquid glass, Clear)? The main screen's say: an app's
    own colours are the same on every screen. No in a light theme: there the glass is light, and the apps that keep their
    dark colours need their own fill."""
    theme = util.load_json(STATE / "palette.json", {}) if theme is None else theme
    return bool(ss) and options.get("windows.material", main_id(ss), cfg) in ("liquid", "none") and theme.get("_scheme") != "light"


# ------------------------------------------------------------------------------------------- mixes
MIX_NAME = 20           # characters
MIXABLE = ("tint", "amount", "frost", "readable")


def _part(place):
    """The part whose material `place` shows; the keyboard's keys aren't one: they lie over its."""
    part = "taskbar" if place == "taskbar.docked" else place
    if part not in PARTS:
        raise ValueError("a mix is for " + ", ".join(p for p in PLACES if p != "keyboard.keys"))
    return part


def _own(place, chosen):
    """{setting: value} of just `chosen` ({key: value}) on `place`: the rest as its material comes."""
    return {f"{place}.{k}": chosen.get(k, options.find(f"{place}.{k}").default) for k in MIXABLE}


def mixes(cfg=None):
    """[{id, name, material, adds}], in the order they were saved; one whose material is gone is left out."""
    out = []
    for i, m in options.get("mixes", cfg=cfg).items():
        if isinstance(m, dict) and (mat := valid(m.get("material"))):
            adds = m.get("adds") if isinstance(m.get("adds"), dict) else {}
            kinds = {k: options.find(f"taskbar.{k}") for k in MIXABLE if k in adds}
            adds = {k: v for k, o in kinds.items() if (v := o.kind.near(adds[k])) is not None and v != o.default}
            out.append({"id": i, "name": str(m.get("name") or i), "material": mat, "adds": adds})
    return out


def save_mix(name, place, display):
    """What `place` wears on screen `display`, under `name` (one of that name is saved over). Returns the mix."""
    name = " ".join(str(name).split())[:MIX_NAME].strip()
    if not name:
        raise ValueError("a mix needs a name")
    part, now = _part(place), worn_adds(place, display)
    mix = {"name": name, "material": options.get(f"{part}.material", display),
           "adds": {k: now[k] for k in MIXABLE if now[k] != options.find(f"taskbar.{k}").default}}
    table = options.get("mixes")
    mid = next((i for i, m in table.items() if isinstance(m, dict) and str(m.get("name")).lower() == name.lower()), None)
    if not mid:
        base = re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-") or "mix"
        mid = next(i for i in [base] + [f"{base}-{n}" for n in range(2, len(table) + 3)] if i not in table)
    options.change({"mixes": table | {mid: mix}}, words=(f"the mix “{name}”", f"Saved the mix “{name}”"))
    return dict(mix, id=mid)


def wear_mix(mid, place, displays=None):
    """Mix `mid` on `place` of the screens `displays` (ids; None: of every one): its material, and only its choices."""
    mix = next((m for m in mixes() if m["id"] == mid), None)
    if not mix:
        raise ValueError(f"no mix {mid!r}")
    options.change({f"{_part(place)}.material": mix["material"]} | _own(place, mix["adds"]), displays,
                   (f"the mix “{mix['name']}”", f"The mix “{mix['name']}” is on"))
    return mix


def remove_mix(mid):
    table = options.get("mixes")
    gone = table.pop(mid, None)
    if gone:
        options.change({"mixes": table or None}, words=(f"the mix “{gone.get('name') or mid}”", f"Deleted the mix “{gone.get('name') or mid}”"))
    return bool(gone)


# ------------------------------------------------------------------------------------------- what's readable
def tint_color(tint, p):
    """A tint's colour in palette `p` (a name of the table's TINTS or #rrggbb; "" for none)."""
    c = lambda k: p.get(k) or tokens.FALLBACK.get(k, "#000000")
    if tint == "accent":
        return palette.mix_srgb(c("surface_lowest"), c("primary"), 0.25)
    return {"surface": c("surface_lowest"), "primary": c("primary"), "tertiary": c("tertiary")}.get(tint, tint)


def cover(under, over, a):
    """`over` at opacity `a` on `under`, as it's drawn (colours blend in sRGB)."""
    return palette.mix_srgb(under, over, max(0.0, min(1.0, a)))


def readable(p, behind, fill=0.0):
    """How much of the palette's darkest surface (`surface_lowest`; the lightest, in a light one) must lie over `behind`
    (#rrggbb: the worst that can show there) for the text on it to reach 4.5:1, and the dim text 3:1. `fill`: what
    the surface already covers with that colour itself. The shell's own: Prefs.readable (tests hold the two together)."""
    c = lambda k: p.get(k) or tokens.FALLBACK.get(k, "#000000")
    base = c("surface_lowest")
    def reads(a):
        bg = cover(cover(behind, base, a), base, fill)
        return palette.contrast(c("on_surface"), bg) >= 4.5 and palette.contrast(c("on_surface_variant"), bg) >= 3.0
    if reads(0.0):
        return 0.0
    lo, hi = 0.0, 0.94
    for _ in range(12):
        mid = (lo + hi) / 2
        lo, hi = (lo, mid) if reads(mid) else (mid, hi)
    return round(hi, 4)


# ------------------------------------------------------------------------------------------- the windows
def window_contract(ss, pals, cfg=None):
    """What KWin's atom_glass effect draws under app windows, per output (connector): the windows' material on
    that screen, how it lies there (veil, grain), what the place adds (`tint`, `tintAlpha`: its colour, and what keeps
    text readable), the palette's colours and the pictures it reads (`frost`, `wallpaper`), its options, and for one
    somebody added its KWin build (`shader`: the effect compiles it). The effect reads it again whenever the file changes.
    pals: {connector: palette}.
      - Blur (`clear`): `mode` -1 and no shader, KWin's blur stays (its shader only when there's a tint to draw).
      - Clear (`none`, `kind: "transparent"`): `transparent: true`, `mode` -1: atom_glass captures the sharp
        background before KWin's blur and puts it back, so Clear windows have no blur at all.
      - Sanded glass (`matte`, `kind: "live"`, `grain: 0.05`): its grain over KWin's live blur.
      - Liquid glass (`liquid`): `mode` -1 + `liquid: {glass: "card"}`, with the place's own colour, amount and frost
        (`color`, `amount`, `frost`) where it has them, and the tint (`tint`, `tintAlpha`) over the glass's.
    `opaque`: the field hides what's behind it (`opaque` and `wallpaper` kinds; false for `live` and `transparent`)."""
    cfg = util.settings() if cfg is None else cfg
    have = there()
    out = {}
    for s in ss:
        p = pals.get(s["name"]) or {}
        light = p.get("_scheme") == "light"
        mat, mod = options.get("windows.material", s["id"], cfg), adds("windows", s["id"], cfg)
        t = have[mat]
        kind, reads = t["ground"], t["inputs"]
        look = t["windows"] if t.file else None
        tint, alpha = window_tint(mat, kind, mod, p, light)
        # (a live material draws nothing of its own under windows: its shader only when there's a tint to draw)
        shaded = look or (kind == "live" and mat != "liquid" and alpha > 0.001)
        frost = (p.get("_glassFull") or "") if look and "frost" in reads else ""
        wall = (p.get("_wallFit") or "") if look and "wallpaper" in reads else ""
        mode = MODES.get(mat, -1) if shaded else -1
        o = out[s["name"]] = {
            "material": mat, "mode": mode, "light": light,
            "opaque": kind in ("opaque", "wallpaper"),
            "transparent": kind == "transparent",
            "veil": look["veil"] if look else 0.0, "grain": look["grain"] if look else 0.0,
            "picture": frost if mode == 3 else wall if mode == 4 else "",
            **{k: p.get(k, tokens.FALLBACK.get(k, "#000000"))
               for k in ("surface_lowest", "surface_high", "primary", "secondary", "tertiary")},
        }
        if alpha > 0.001:
            o["tint"], o["tintAlpha"] = tint, alpha
        if shaded:
            if look and "frost" in reads:
                o["frost"] = frost
            if look and "wallpaper" in reads:
                o["wallpaper"] = wall
            if t.options:
                o["params"] = param_vector(t, cfg)
            if kwin := material_kit.ready(t).get("kwin"):
                o["shader"] = str(kwin)
        if mat == "liquid":
            o["liquid"] = dict(WINDOW_LIQUID)
            for k, v in (("color", tint_color(mod["tint"], p)), ("amount", mod["amount"]), ("frost", mod["frost"])):
                if v not in ("", "auto"):
                    o["liquid"][k] = v
            if alpha > 0.001:
                o["liquid"].update(tint=tint, tintAlpha=alpha)
    return {"format": WINDOWS_FORMAT, "radius": options.get("windows.corners") or -1, "fade": kde.wallpaper_fade(),
            "exclude": ["atom-settings", "systemsettings", "org.kde.plasmashell", "plasmashell"], "outputs": out}


def window_tint(mat, kind, mod, p, light):
    """(colour, alpha) of what lies over the windows' material: the place's tint (Liquid glass takes that as its own:
    not here), then what keeps text readable over a bright window behind, under an app's own fill (APP_FILL). Blur
    and Sanded glass keep none: the apps' own fills are heavy there (atom/apps.py)."""
    behind = "#000000" if light else "#ffffff"
    base = p.get("surface_lowest") or tokens.FALLBACK["surface_lowest"]
    amount = TINT_AMOUNT if mod["amount"] == "auto" else mod["amount"]
    tint, alpha = (tint_color(mod["tint"], p), amount) if mod["tint"] and mat != "liquid" else (base, 0.0)
    if mat == "liquid":
        colour, amount, _ = CARD[light]
        behind = cover(behind, tint_color(mod["tint"], p) or colour, amount if mod["amount"] == "auto" else mod["amount"])
    elif kind != "transparent":
        return tint, alpha
    need = readable(p, cover(behind, tint, alpha), APP_FILL) if mod["readable"] else 0.0
    if need <= 0.001:
        return tint, alpha
    total = need + alpha * (1 - need)
    return palette.mix_srgb(tint, base, need / total), round(total, 4)


def write_windows(ss, pals, cfg=None):
    """The windows' file for KWin."""
    path = os.environ.get("ATOM_WINDOW_MATERIALS") or str(WINDOWS)
    return util.write_if_changed(path, json.dumps(window_contract(ss, pals, cfg), indent=2) + "\n")


def windows_again(cfg=None):
    """The windows' file for KWin, from the palettes as they are."""
    from . import screens
    cfg = util.settings() if cfg is None else cfg
    ss = screens.screens(cfg)
    write_windows(ss, {s["name"]: util.load_json(STATE / f"palette-{s['name']}.json") or {} for s in ss}, cfg)


def apply(ss=None, cfg=None):
    """What a change of the windows' material (or of a parameter, or of a build of yours) takes, from the palettes as they are:
    their file for KWin, and the apps' own fills. The shell reads the rest by itself."""
    from . import apps, screens
    cfg = util.settings() if cfg is None else cfg
    ss = screens.screens(cfg) if ss is None else ss
    pals = {s["name"]: util.load_json(STATE / f"palette-{s['name']}.json") or {} for s in ss}
    write_windows(ss, pals, cfg)
    try:
        apps.windows_changed(under_apps(ss, cfg))
    except Exception as e:      # (no Zen, no theme yet: the pick stands)
        util.warn("materials: the apps' fills: %s", e)
