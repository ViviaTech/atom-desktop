"""KDE's global themes, worn as a look of Atom's: what one would change, part by part, in Atom's own settings, so nothing of it lies
outside them and Undo brings all of it back. What it would do to the panels and the desktop's widgets is left out: Atom's are there.

    there()             [{id, name, by, picture, parts: [{id, name, line}]}]: those installed (and not Atom's own)
    values(id, parts)   ({setting: value}, the wallpaper's file or None) of the parts of one"""
import json
from pathlib import Path

from . import kde, palette, util, walls

OURS = "com.viviatech.rice"
PARTS = (("wallpaper", "Wallpaper"), ("colours", "Colours"), ("icons", "Icons"), ("pointer", "Pointer"), ("style", "Buttons and lists"),
         ("frame", "Window frames"), ("sounds", "Sounds"))


def _data():
    return [util.HOME / ".local/share", Path("/usr/share")]


def _folders():
    out = {}
    for base in _data():
        d = base / "plasma/look-and-feel"
        for f in sorted(d.iterdir()) if d.is_dir() else ():
            if f.name not in out and f.name != OURS and (f / "contents/defaults").is_file():
                out[f.name] = f
    return out


def _says(folder):
    """{(file, group, key): value} of the settings a theme brings."""
    has = kde.kde_read(folder / "contents/defaults")
    return {(g[0], g[1] if len(g) > 1 else "", k): v for g, ks in has.items() for k, v in ks.items() if len(g) <= 2}


def _scheme(folder, name):
    """(its window colour, its accent) of a colour scheme, as #rrggbb; None when it isn't there."""
    for f in (folder / "contents/colors", *(b / "color-schemes" / f"{name}.colors" for b in _data())):
        has = kde.kde_read(f) if f.is_file() else {}
        try:
            code = lambda g: "#" + "".join(f"{int(n):02x}" for n in has[(g,)]["BackgroundNormal"].split(",")[:3])
            return code("Colors:Window"), code("Colors:Selection")
        except (KeyError, ValueError):
            continue
    return None


def _wallpaper(name):
    """The biggest picture of a wallpaper of KDE's ("Next", or a file)."""
    if not name:
        return None
    if name.startswith("/"):
        return Path(name) if Path(name).is_file() else None
    for b in _data():
        shapes = [f for d in ("images_dark", "images") if (at := b / "wallpapers" / name / "contents" / d).is_dir() for f in at.iterdir() if f.suffix.lower() in walls.EXTS]
        if shapes:
            size = lambda f: [int(n) if n.isdigit() else 0 for n in f.stem.split("x")] + [0, 0]
            wide = [f for f in shapes if size(f)[0] >= size(f)[1]] or shapes
            return max(wide, key=lambda f: size(f)[0] * size(f)[1])
    return None


def _changes(folder, installed=None):
    """{part: (its values, what it would be in words)} of what this theme says and this machine has."""
    from . import options
    says, out = _says(folder), {}
    get = lambda *k: says.get(k, "")
    if img := _wallpaper(get("Wallpaper", "", "Image")):
        out["wallpaper"] = ({"image": str(img)}, get("Wallpaper", "", "Image").rpartition("/")[2])
    if two := _scheme(folder, get("kdeglobals", "General", "ColorScheme")):
        light = palette.to_oklch(two[0])[0] > 0.6
        out["colours"] = ({"colours.mood": "light" if light else "graphite", "colours.primary": two[1]}, "Light, with its accent" if light else "Dark, with its accent")
    cache = {} if installed is None else installed

    def named(path, v):
        if path not in cache:
            cache[path] = options.find(path).kind.of
        return cache[path].get(v, "")

    for part, path, v in (("icons", "icons.set", get("kdeglobals", "Icons", "Theme")), ("pointer", "pointer.theme", get("kcminputrc", "Mouse", "cursorTheme")),
                          ("style", "apps.style", get("kdeglobals", "KDE", "widgetStyle").capitalize()), ("frame", "windows.frame", get("kwinrc", "org.kde.kdecoration2", "library")),
                          ("sounds", "sounds.set", get("kdeglobals", "Sounds", "Theme"))):
        if v and (name := named(path, v)):
            out[part] = ({path: v}, name)
    return out


def there():
    out, installed = [], {}
    for i, folder in _folders().items():
        meta = (util.load_json(folder / "metadata.json", {}) or {}).get("KPlugin", {})
        has = _changes(folder, installed=installed)
        picture = next((f for n in ("preview.png", "preview.jpg", "fullscreenpreview.jpg") if (f := folder / "contents/previews" / n).is_file()), None)
        if has:
            out.append({"id": i, "name": meta.get("Name", i), "by": ", ".join(a.get("Name", "") for a in meta.get("Authors", []) if isinstance(a, dict)),
                        "picture": str(picture or ""), "parts": [{"id": p, "name": n, "line": has[p][1]} for p, n in PARTS if p in has]})
    return sorted(out, key=lambda t: t["name"].lower())


def values(i, parts=None):
    folder = _folders().get(i)
    if not folder:
        raise util.Refused(f"there's no global theme {i!r}: " + ", ".join(_folders()))
    out = {}
    for p, (v, _) in _changes(folder).items():
        if parts is None or p in parts:
            out |= v
    image = out.pop("image", None)
    return out, Path(image) if image else None


def wear(i, parts=None):
    """Puts those parts of it on every screen (the step to come back to was kept by whoever asked). Returns its name."""
    from . import options, theme
    from .options import effects
    said, image = values(i, parts)
    util.hold_lock()
    if image:
        theme.pick(str(image), "all", quiet=True)
    failed = effects.run(options.put(said))
    if failed:
        raise util.Refused(theme.not_applied(failed))
    return next((t["name"] for t in there() if t["id"] == i), i)


def main(args):
    """`atom look kde [ID [PART,PART]]`"""
    if not args:
        print(json.dumps(there(), ensure_ascii=False))
        return
    print(wear(args[0], args[1].split(",") if len(args) > 1 else None))
