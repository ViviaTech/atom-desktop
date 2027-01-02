"""The icon theme. The setting icons.set is made active: any that's installed (installed(), which the Customize page's Icons
shows), or Atom's coloured set, Papirus-Rice, which is built here: Papirus-Dark with folder icons in
the Papirus colour closest to the wallpaper accent, in ~/.local/share/icons, so no root is needed
(papirus-folders would rewrite /usr/share/icons instead)."""
import functools
import json
import os
import re
from collections import Counter
from pathlib import Path

from . import util

CHANGE_ICONS = Path("/usr/lib/plasma-changeicons")    # Plasma's own tool: switches the theme and tells running apps

SRC = Path("/usr/share/icons/Papirus")
DST = Path.home() / ".local/share/icons/Papirus-Rice"
STATE = Path.home() / ".local/state/rice/papirus-colors.json"
CACHE_VERSION = 1
SKIP = {"black", "white", "grey", "yaru"}   # neutral; only used for grey wallpapers
PLAIN = "blue"                              # Papirus' own folders
ATOMS = "Papirus-Rice"                      # Atom's coloured set
# what a theme's card shows, each by the names themes know it by
SAMPLES = (("folder",), ("internet-web-browser", "web-browser", "firefox"), ("utilities-terminal", "org.kde.konsole"),
           ("preferences-system", "systemsettings"))


def current(cfg=None):
    from . import options
    return options.get("icons.set", cfg=cfg)


def folders():
    """Where icon themes are (the icon theme specification's places, in its order)."""
    env = os.environ
    return [Path.home() / ".icons", Path(env.get("XDG_DATA_HOME") or Path.home() / ".local/share") / "icons",
            *(Path(d) / "icons" for d in (env.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":") if d)]


@functools.cache
def _theme(tid):
    """Theme `tid` as its index.theme has it: {name, bases (where it is), dirs [(folder, size in px)], inherits}, or None when
    there's none, or nothing in it but cursors."""
    import configparser
    bases = list(dict.fromkeys(b.resolve() for f in folders() if (b := f / tid).is_dir()))
    index = next((b / "index.theme" for b in bases if (b / "index.theme").is_file()), None)
    ini = configparser.RawConfigParser(strict=False)
    try:
        ini.read_string(index.read_text(errors="replace") if index else "")
        head = ini["Icon Theme"]
    except (configparser.Error, OSError, KeyError):
        return None
    dirs = [d for k in ("directories", "scaleddirectories") for d in head.get(k, "").split(",") if d and ini.has_section(d)]
    if not dirs:
        return None

    def px(d):
        try:
            return ini.getfloat(d, "size", fallback=0) * ini.getfloat(d, "scale", fallback=1)
        except ValueError:
            return 0
    return {"name": head.get("name", tid), "bases": bases, "hidden": head.get("hidden", "").lower() == "true",
            "dirs": [(d, px(d)) for d in dirs], "inherits": [i.strip() for i in head.get("inherits", "").split(",") if i.strip()]}


def picture(tid, names, px=64, seen=None):
    """The file of theme `tid`'s icon called one of `names`, the nearest to `px` it has, else one of the themes it inherits
    from; "" when there's none."""
    seen = set() if seen is None else seen
    seen.add(tid)
    t = _theme(tid)
    if not t:
        return ""
    near = sorted(t["dirs"], key=lambda d: abs(d[1] - px))
    for n in names:
        for d, _ in near:
            for b in t["bases"]:
                for ext in ("svg", "png"):
                    if (f := b / d / f"{n}.{ext}").is_file():
                        return str(f)
    return next((f for i in [*t["inherits"], "hicolor"] if i not in seen and (f := picture(i, names, px, seen))), "")


def worn():
    """The icon theme Plasma has on now."""
    return util.run("kreadconfig6", "--file", "kdeglobals", "--group", "Icons", "--key", "Theme").stdout.strip()


def names(tid=None):
    """Every icon's name in theme `tid` (the one that's worn) and those it inherits from, apps' own icons first."""
    out, seen, todo = {"apps": set(), "": set()}, set(), [tid or worn() or "breeze", "hicolor"]
    while todo:
        if (i := todo.pop(0)) in seen or not seen.add(i) and not (t := _theme(i)):
            continue
        todo += t["inherits"]
        for b in t["bases"]:
            for d, _ in t["dirs"]:
                if (b / d).is_dir():
                    out["apps" if "apps" in d.split("/") else ""] |= {f.name.rsplit(".", 1)[0] for f in os.scandir(b / d) if f.name.endswith((".svg", ".png"))}
    plain = lambda s: sorted(n for n in s if not n.endswith("-symbolic"))
    return plain(out["apps"]) + plain(out[""] - out["apps"])


def _stat_meta(path):
    try:
        st = os.stat(path)
        return [st.st_mtime_ns, st.st_ctime_ns, st.st_size, st.st_ino]
    except OSError:
        return None


def _installed_fp(dirs):
    """Snapshot of icon folders, each theme dir + index.theme, and SRC/index.theme, so the disk cache invalidates
    whenever a theme is added, removed, or updated."""
    entries, seen = [], set()
    for f in dirs:
        sf = str(f)
        if sf in seen:
            continue
        seen.add(sf)
        try:
            with os.scandir(f) as it:
                items = []
                for e in sorted(it, key=lambda x: x.name):
                    try:
                        if e.is_dir():
                            st = e.stat()
                            items.append([e.name, st.st_mtime_ns, st.st_ino, _stat_meta(os.path.join(e.path, "index.theme"))])
                    except OSError:
                        continue
            entries.append([sf, items])
        except OSError:
            entries.append([sf, None])
    return {"v": CACHE_VERSION, "src": str(SRC), "src_idx": _stat_meta(SRC / "index.theme"), "dirs": entries}


def _with_accent(base, accent):
    if not accent or not base or base[0].get("missing"):
        return base
    coloured = SRC / f"64x64/places/folder-{nearest(accent)}.svg"
    if not coloured.is_file():
        return base
    return [dict(base[0], samples=[str(coloured), *base[0]["samples"][1:]]), *base[1:]]


def installed(accent=""):
    """The icon themes there are to choose from, Atom's coloured set first (`missing` when the Papirus it's made of isn't
    there): [{id, name, atoms, missing, samples: icon files}]. `accent`: what its folders would be coloured by.
    Cached on disk under util.CACHE / 'icons.json'; invalidates on theme add/remove/update and applies `accent` live."""
    dirs = folders()
    fp = _installed_fp(dirs)
    cache_file = util.CACHE / "icons.json"
    try:
        cached = json.loads(cache_file.read_text())
        themes = cached.get("themes") if isinstance(cached, dict) and cached.get("fp") == fp else None
        if isinstance(themes, list) and themes and all(
            isinstance(t, dict) and isinstance(t.get("samples"), list) and all(os.path.isfile(s) for s in t["samples"])
            for t in themes
        ):
            return _with_accent(themes, accent)
    except (OSError, ValueError, TypeError, AttributeError):
        pass

    _theme.cache_clear()
    out = []
    for tid in sorted({d.name for f in dirs if f.is_dir() for d in f.iterdir()} - {ATOMS, "hicolor", "default", "locolor"}):
        t = _theme(tid)
        if t and not t["hidden"] and (samples := [f for s in SAMPLES if (f := picture(tid, s))]):
            out.append({"id": tid, "name": t["name"], "atoms": False, "missing": False, "samples": samples})
    names = Counter(t["name"] for t in out)
    for t in out:
        if names[t["name"]] > 1:            # (a family of one name: its folder says which)
            t["name"] = t["id"]
    out.sort(key=lambda t: t["name"].lower())
    there = (SRC / "index.theme").is_file()
    mine = [f for s in SAMPLES if (f := picture("Papirus-Dark", s))]
    base = [{"id": ATOMS, "name": "Atom's coloured set", "atoms": True, "missing": not there, "samples": mine if there else []}] + out
    try:
        util.write_if_changed(cache_file, json.dumps({"fp": fp, "themes": base}))
    except OSError:
        pass
    return _with_accent(base, accent)


def papirus_colors():
    """name -> dominant fill colour of its 64px folder icon (cached)."""
    try:
        return json.loads(STATE.read_text())
    except (OSError, ValueError):
        pass
    out = {}
    for f in (SRC / "64x64/places").glob("folder-*.svg"):
        m = re.fullmatch(r"folder-([a-z]+)\.svg", f.name)
        if not m or f.is_symlink():
            continue
        fills = re.findall(r"fill:\s*(#[0-9a-fA-F]{6})|fill=\"(#[0-9a-fA-F]{6})\"", f.read_text())
        fills = [a or b for a, b in fills]
        if fills:
            out[m.group(1)] = Counter(c.lower() for c in fills).most_common(1)[0][0]
    STATE.parent.mkdir(parents=True, exist_ok=True)
    STATE.write_text(json.dumps(out, indent=1))
    return out


def nearest(accent):
    from . import palette
    L, C, H = palette.to_oklch(accent)
    best, bestd = "blue", 1e9
    for name, hexc in papirus_colors().items():
        l2, c2, h2 = palette.to_oklch(hexc)
        if (name in SKIP) != (C < 0.03):
            continue
        dh = min(abs(H - h2), 360 - abs(H - h2)) / 180
        d = dh * 2 + abs(C - c2) * 3 + abs(L - l2) * 0.5
        if d < bestd:
            best, bestd = name, d
    return best


def index_theme():
    src = (SRC / "index.theme").read_text()
    sections = {}
    for block in re.split(r"\n(?=\[)", src):
        head = re.match(r"\[([^\]]+)\]", block)
        if head:
            sections[head.group(1)] = block
    dirs = [d for d in sections if d.endswith("/places") and d.count("/") == 1]
    body = ["[Icon Theme]", "Name=Atom's coloured set", "Comment=Papirus-Dark with wallpaper-coloured folders",
            "Inherits=Papirus-Dark,breeze-dark,hicolor", "Directories=" + ",".join(dirs), ""]
    body += [sections[d].strip() + "\n" for d in dirs]
    return "\n".join(body)


def use_theme(theme):
    """Make `theme` the active icon theme (plasma-changeicons also tells running apps)."""
    now = worn()
    if now == theme:
        return
    from . import changes
    with changes.tracked("kdeglobals"):
        if CHANGE_ICONS.exists():
            util.run(str(CHANGE_ICONS), theme)
        else:       # moved by a Plasma update: set it in kdeglobals (apps pick it up when they restart)
            util.warn("%s is gone: setting the icon theme in kdeglobals only", CHANGE_ICONS)
            util.run("kwriteconfig6", "--file", "kdeglobals", "--group", "Icons", "--key", "Theme", theme)


def apply(accent, theme=ATOMS):
    """Point the folder icons at the colour nearest `accent`. Returns (colour, changed).
    Any other theme has fixed folder colours, so it is only made active."""
    if theme != ATOMS:
        use_theme(theme)
        return None, False
    if not (SRC / "index.theme").exists():
        util.log("icons: %s isn't installed (papirus-icon-theme): the icon theme stays as it is", SRC.name)
        return None, False
    use_theme(theme)
    from . import options
    color = nearest(accent) if options.get("icons.follow") else PLAIN
    marker = DST / ".color"
    if marker.exists() and marker.read_text() == color:
        return color, False
    DST.mkdir(parents=True, exist_ok=True)
    (DST / "index.theme").write_text(index_theme())
    pat = re.compile(rf"^((?:folder|user)(?:-[a-z]+)*?)-{color}((?:-[a-z0-9-]+)?\.svg)$")
    for places in SRC.glob("*/places"):
        out = DST / places.parent.name / "places"
        out.mkdir(parents=True, exist_ok=True)
        for old in out.iterdir():
            if old.is_symlink():
                old.unlink()
        for f in places.iterdir():
            m = pat.match(f.name)
            if m:
                (out / (m.group(1) + m.group(2))).symlink_to(f)
    marker.write_text(color)
    # drop the icon cache and tell running apps to reload icons
    for cache in Path.home().joinpath(".cache").glob("icon-cache.kcache"):
        cache.unlink(missing_ok=True)
    util.run("dbus-send", "--session", "--type=signal", "/KIconLoader", "org.kde.KIconLoader.iconChanged", "int32:0")
    return color, True
