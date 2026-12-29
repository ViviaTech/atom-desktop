"""KDE's own configuration: reading and writing its config files, the colour scheme the theme generates
(RiceA/RiceB), the Plasma Style variant and the lock screen's wallpaper, and how Plasma's image wallpaper fades
from one picture to the next (wallpaper_fade)."""
import json
import os
import re
import subprocess
from pathlib import Path

from . import changes, palette, util
from .util import HOME


def raw(v):
    """A value as KConfig writes it (what kwriteconfig6 would leave in the file)."""
    v = str(v).lower() if isinstance(v, bool) else str(v)
    v = v.replace("\\", "\\\\").replace("\n", "\\n").replace("\t", "\\t")
    return "\\s" + v[1:] if v.startswith(" ") else v


def edit_text(text, groups):
    """A KDE config file's text with keys as they should be, raw: {(group, ...): {key: raw value, or None for no such
    key}}. The other lines stay as they are; a group left with nothing in it goes."""
    out, cur, left = [], None, {g: dict(ks) for g, ks in groups.items()}

    def close():
        """The group's new keys, before the blank line that ends it."""
        new = [f"{k}={v}" for k, v in left.pop(cur, {}).items() if v is not None]
        at = len(out)
        while at and not out[at - 1].strip():
            at -= 1
        out[at:at] = new
        if at and not new and cur in groups and out[at - 1].strip().startswith("[") and out[at - 1].strip().endswith("]"):
            del out[at - 1:]
    for line in text.splitlines():
        s = line.strip()
        if s.startswith("[") and s.endswith("]"):
            close()
            cur = tuple(s[1:-1].split("]["))
        elif cur in left and "=" in s and not s.startswith("#") and (k := s.split("=", 1)[0].strip()) in left[cur]:
            v = left[cur].pop(k)
            if v is None:
                continue
            line = f"{k}={v}"
        out.append(line)
    close()
    for g, ks in left.items():
        new = [f"{k}={v}" for k, v in ks.items() if v is not None]
        if new:
            out += [""] * bool(out and out[-1].strip()) + ["[" + "][".join(g) + "]", *new]
    return "\n".join(out).strip("\n") + "\n" if any(x.strip() for x in out) else ""


def kde_read(path):
    """{(group, ...): {key: raw value}} of a KDE config file (raw = still escaped)."""
    out, cur = {}, None
    try:
        lines = Path(path).read_text().splitlines()
    except OSError:
        return out
    for line in lines:
        s = line.strip()
        if s.startswith("[") and s.endswith("]"):
            cur = out.setdefault(tuple(s[1:-1].split("][")), {})
        elif cur is not None and "=" in s and not s.startswith("#"):
            k, v = s.split("=", 1)
            cur[k.strip()] = v
    return out


def kde_dump(groups):
    """kde_read()'s shape back to a config file's text: [group][subgroup] headers, one blank line between."""
    return "\n".join("".join(f"[{g}]" for g in (name if isinstance(name, tuple) else (name,))) + "\n"
                     + "".join(f"{k}={v}\n" for k, v in keys.items()) for name, keys in groups.items())


# Minimum changed keys before spawning atom-settings --kconfig-batch beats per-key kwriteconfig6
# (atom-settings links Qt6Quick/KF6 ~22 ms startup vs ~5 ms per kwriteconfig6 invocation).
BATCH_MIN_KEYS = 5


def _kconfig_batch(path, todo, notify):
    """Write all pending keys for `path` in one process via atom-settings --kconfig-batch. Returns True on success."""
    helper = HOME / ".local/bin/atom-settings"
    if not helper.is_file():
        return False
    payload = json.dumps({
        "file": str(path),
        "notify": bool(notify),
        "groups": [
            [list(g), {k: (None if v is None else (str(v).lower() if isinstance(v, bool) else str(v)))
                       for k, v in ks.items()}]
            for g, ks in todo.items()
        ],
    })
    try:
        r = subprocess.run([str(helper), "--kconfig-batch"], input=payload,
                           check=False, capture_output=True, text=True, timeout=60)
    except (OSError, subprocess.SubprocessError) as e:
        util.warn("atom-settings --kconfig-batch: %s", e)
        return False
    if r.returncode != 0:
        util.warn("atom-settings --kconfig-batch exited %s: %s",
                  r.returncode, (r.stderr or r.stdout).strip()[-400:])
        return False
    return True


def kde_set(name, groups, notify=False):
    """Set keys in a KDE config file, batching multi-key updates through atom-settings --kconfig-batch (or falling
    back to kwriteconfig6, both using KConfig's file locking) only for the keys that differ. groups: {group or
    (group, subgroup): {key: value}}; None deletes a key. name: a file in ~/.config or an absolute path. What it
    changes is recorded first (atom/changes.py). `notify`: the programs that listen are told. Returns True if
    anything changed."""
    path = Path(name) if Path(name).is_absolute() else HOME / ".config" / name
    have = kde_read(path)
    todo = {}
    for g, keys in groups.items():
        g = g if isinstance(g, tuple) else (g,)
        cur = have.get(g, {})
        for k, v in keys.items():
            if (v is None and k not in cur) or (v is not None and cur.get(k) == raw(v)):
                continue
            todo.setdefault(g, {})[k] = v
    changes.keys(path, {g: {k: (have.get(g, {}).get(k), None if v is None else raw(v)) for k, v in ks.items()}
                        for g, ks in todo.items()})
    if not todo:
        return False
    if sum(len(ks) for ks in todo.values()) >= BATCH_MIN_KEYS and _kconfig_batch(path, todo, notify):
        return True
    for g, keys in todo.items():
        for k, v in keys.items():
            cmd = ["kwriteconfig6", *(["--notify"] if notify else []), "--file", str(path)]
            for part in g:
                cmd += ["--group", part]
            cmd += ["--key", k] + (["--delete"] if v is None else
                                   [str(v).lower() if isinstance(v, bool) else str(v)])
            util.run(*cmd)
    return True


def tell(*signals):
    """What KDE's programs listen for, said to all of them: [(path, interface, member, *arguments)]."""
    import dbus
    from dbus.lowlevel import SignalMessage
    bus = dbus.SessionBus()
    for path, iface, member, *args in signals:
        m = SignalMessage(path, iface, member)
        m.append(*args, signature="i" * len(args))
        bus.send_message(m)
    bus.flush()


# what changed of a program's look, as KDE numbers it: they read it again
FONTS, STYLE_OF_APPS, POINTER = 1, 2, 5


def changed(*kinds):
    tell(*(("/KGlobalSettings", "org.kde.KGlobalSettings", "notifyChange", k, 0) for k in kinds),
         *([("/KDEPlatformTheme", "org.kde.KDEPlatformTheme", "refreshFonts")] if FONTS in kinds else []))


STYLE = {"dark": "Rice", "light": "Rice-Light"}    # Plasma Style variants (plasma-style/build.py)


def apply_style(p):
    """The Plasma Style matching the theme-driving screen: dark glass, or white frost when it is light.
    Stock popups (tray, clock, notifications) follow it; our own popups paint their own screen's surface."""
    name = STYLE.get(p.get("_scheme"), "Rice")
    current = util.run("kreadconfig6", "--file", "plasmarc", "--group", "Theme", "--key", "name").stdout.strip()
    if current != name:
        with changes.tracked("plasmarc"):
            util.run("plasma-apply-desktoptheme", name)


def apply_scheme(p):
    schemes = HOME / ".local/share/color-schemes"
    current = util.run("kreadconfig6", "--file", "kdeglobals", "--group", "General", "--key", "ColorScheme").stdout.strip()
    try:        # unchanged (a colour edit on another screen): leave the apps alone, no repaint
        if current in ("RiceA", "RiceB") and (schemes / f"{current}.colors").read_text() == kde_scheme(p, current):
            return
    except OSError:
        pass
    name = "RiceB" if current == "RiceA" else "RiceA"
    util.write_if_changed(schemes / f"{name}.colors", kde_scheme(p, name))
    with changes.tracked("kdeglobals"):
        util.run("plasma-apply-colorscheme", name)


def kde_scheme(p, name):
    c = palette.rgb_csv
    if p.get("_scheme") == "light":
        # the status/link hues are made for dark backgrounds (terminals): deepen them for light windows
        def ink(col):
            L, C, H = palette.to_oklch(col)
            return palette.oklch(min(L, 0.52), max(C, 0.10), H)
    else:
        def ink(col):
            return col
    fg = dict(
        ForegroundNormal=p["on_surface"], ForegroundInactive=p["on_surface_variant"],
        ForegroundActive=p["primary"], ForegroundLink=ink(p["blue"]), ForegroundVisited=ink(p["magenta"]),
        ForegroundNegative=ink(p["red"]), ForegroundNeutral=ink(p["yellow"]), ForegroundPositive=ink(p["green"]),
        DecorationFocus=p["primary"], DecorationHover=p["primary"],
    )
    groups = {
        "Window": (p["surface"], p["surface_low"]),
        "View": (p["background"], p["surface"]),
        "Button": (p["surface_high"], p["surface_container"]),
        "Header": (p["background"], p["surface"]),
        "Header][Inactive": (p["background"], p["surface"]),
        "Tooltip": (p["surface_container"], p["surface_high"]),
        "Complementary": (p["surface_lowest"], p["background"]),
    }
    out = [f"# Generated by ~/.config/plasma-rice/rice.py from {p.get('_wallpaper', '')}. Do not edit.",
           "[ColorEffects:Disabled]", "Color=56,56,56", "ColorAmount=0", "ColorEffect=0",
           "ContrastAmount=0.65", "ContrastEffect=1", "IntensityAmount=0.1", "IntensityEffect=2", "",
           "[ColorEffects:Inactive]", "ChangeSelectionColor=true", "Color=112,111,110", "ColorAmount=0.025",
           "ColorEffect=2", "ContrastAmount=0.1", "ContrastEffect=2", "Enable=false",
           "IntensityAmount=0", "IntensityEffect=0", ""]
    for g, (bg, alt) in groups.items():
        out.append(f"[Colors:{g}]")
        out += [f"BackgroundNormal={c(bg)}", f"BackgroundAlternate={c(alt)}"]
        out += [f"{k}={c(v)}" for k, v in fg.items()]
        out.append("")
    sel = dict(fg, ForegroundNormal=p["on_primary"], ForegroundInactive=p["on_primary"],
               ForegroundActive=p["on_primary"], ForegroundLink=p["on_primary"])
    # the second selected row carries the same text: the dim accent, as far as that text still reads on it
    text_dark = palette.luminance(p["on_primary"]) < palette.luminance(p["primary"])
    alt = palette.reach(p["primary_dim"], [p["on_primary"]], up=text_dark) or p["primary"]
    out.append("[Colors:Selection]")
    out += [f"BackgroundNormal={c(p['primary'])}", f"BackgroundAlternate={c(alt)}"]
    out += [f"{k}={c(v)}" for k, v in sel.items()]
    out += ["", "[General]", f"ColorScheme={name}", f"Name=Atom Desktop ({name[-1]})", "accentActiveTitlebar=false",
            "accentInactiveTitlebar=false", "shadeSortColumn=true", "TitlebarIsAccentColored=false", "",
            "[KDE]", "contrast=4", "",
            "[WM]",
            f"activeBackground={c(p['background'])}", f"activeBlend={c(p['primary'])}",
            f"activeForeground={c(p['on_surface'])}",
            f"inactiveBackground={c(p['background'])}", f"inactiveBlend={c(p['outline_variant'])}",
            f"inactiveForeground={c(p['muted'])}", ""]
    return "\n".join(out)


def set_lockscreen(img):
    kde_set("kscreenlockerrc", {("Greeter", "Wallpaper", "org.kde.image", "General"): {
        "Image": f"file://{img}", "PreviewImage": f"file://{img}"}})


# ------------------------------------------------------------------------------------------- the wallpaper's fade
# Plasma's image wallpaper fades a new picture in over the old one (the old one stays until it's covered). Atom's
# materials fade with it, as long and along the same curve: the glass under app windows (KWin's atom_glass, from
# window-materials.json's `fade`) and Atom's own surfaces (Atom Material, from the palette's `_wallFade`). Read
# from Plasma's own package, so a release that changes it is followed; the fallback is what Plasma 6 does.
WALLPAPER_QML = "plasma/wallpapers/org.kde.image/contents/ui/ImageStackView.qml"
WALLPAPER_FADE = {"ms": 1000, "curve": "Linear"}
# Kirigami's durations before the animation speed (kdeglobals AnimationDurationFactor) scales them
KIRIGAMI_MS = {"veryShortDuration": 50, "shortDuration": 100, "longDuration": 200, "veryLongDuration": 400}


def _data_dirs():
    home = os.environ.get("XDG_DATA_HOME") or str(HOME / ".local/share")
    rest = os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"
    return [Path(d) for d in [home, *rest.split(":")] if d]


def _block(text, start):
    """The text inside the braces opening at or after `start`, or ""."""
    i = text.find("{", start)
    if i < 0:
        return ""
    depth = 0
    for j in range(i, len(text)):
        depth += {"{": 1, "}": -1}.get(text[j], 0)
        if depth == 0:
            return text[i + 1:j]
    return ""


def parse_wallpaper_fade(qml):
    """{ms, curve} of the picture fading in (the `replaceEnter` transition's opacity animation) in Plasma's
    ImageStackView.qml, or None when it can't be read. ms: before the animation speed scales it (atom_glass:
    KWin's animationTime; QML: Tokens.ms). curve: a QML Easing name (the same names as QEasingCurve's types)."""
    at = re.search(r"\breplaceEnter\s*:\s*Transition\b", qml)
    if not at:
        return None
    trans = _block(qml, at.end())
    for an in re.finditer(r"\b(?:Number|Opacity)Animat(?:ion|or)\s*(?=\{)", trans):
        body = _block(trans, an.end())
        if "OpacityAnimator" not in an.group(0) and not re.search(r"""property\s*:\s*["']opacity["']""", body):
            continue
        d = re.search(r"(?<![\w.])duration\s*:\s*([^\n;}]+)", body)
        if not d:
            return None
        expr = re.sub(r"\s+", "", d.group(1))
        expr = re.sub(r"^Math\.round\((.*)\)$", r"\1", expr)
        unit = re.fullmatch(r"(?:([\d.]+)\*)?(?:Kirigami\.)?Units\.(\w+)(?:\*([\d.]+))?", expr)
        if re.fullmatch(r"\d+", expr):
            ms = int(expr)
        elif unit and unit.group(2) in KIRIGAMI_MS:
            ms = round(KIRIGAMI_MS[unit.group(2)] * float(unit.group(1) or 1) * float(unit.group(3) or 1))
        else:
            return None
        e = re.search(r"easing\.type\s*:\s*Easing\.(\w+)", body)
        return {"ms": max(0, min(ms, 5000)), "curve": e.group(1) if e else "Linear"}
    return None


def wallpaper_fade():
    """How Plasma's image wallpaper fades to a new picture: {ms (before the animation speed), curve (Easing name)}."""
    for d in _data_dirs():
        f = d / WALLPAPER_QML
        try:
            text = f.read_text()
        except OSError:
            continue
        return parse_wallpaper_fade(text) or dict(WALLPAPER_FADE)
    return dict(WALLPAPER_FADE)
