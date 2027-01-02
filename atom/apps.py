"""App themes that follow the wallpaper palette (rice.py runs apply() on every change), and one-shot app
settings (setup()). VS Code lives in vscode.py, the terminals in terminals.py.

    btop      ~/.config/btop/themes/rice.theme
    MangoHud  ~/.config/MangoHud/MangoHud.conf (MangoHud reloads it live)
    Zen       userChrome.css / userContent.css / user.js in each Zen profile (applied on Zen's next start)
    Darkly    how solid Qt apps are, while the windows wear a material that shows what's behind (darkly_fills)
    fastfetch ~/.config/fastfetch/config.jsonc from templates/fastfetch.jsonc

    apps.py install-vscode    build the VS Code theme extension and install it
    apps.py setup             one-shot, not palette-driven: Dolphin's toolbar and view, Darkly's glass
    apps.py dolphin-refresh   take Dolphin's own toolbar file again (after a Dolphin update) into atom/data
    apps.py konsole-chrome    Konsole without menu bar or toolbars, tabs as pills (cheap; for login)
"""
import json
import re
import sys
from pathlib import Path

from . import util
from .util import HOME, ROOT


# What an app's own window colour covers of the material behind it. Over a glass that shows what's behind (`glass`: Liquid
# glass or Clear, materials.under_apps()) they're thinner, or it would never be seen; no thinner than materials.APP_FILL,
# which is what the glass is made readable for. Zen: its gradient's three stops. Darkly: percents, its own settings
ZEN_FILL = {False: (0.72, 0.84, 0.68), True: (0.42, 0.55, 0.42)}
DARKLY_FILL = {"DolphinViewOpacity": 72, "DolphinSidebarOpacity": 55}
DARKLY_GLASS_FILL = {"DolphinViewOpacity": 45, "DolphinSidebarOpacity": 30, "ToolBarOpacity": 45, "TabBarOpacity": 45}
DARKLY_BEFORE = util.STATE / "darkly-fills.json"       # {key: what it was before the glass, or null}, while the thin ones are on


OWN = util.STATE / "app-colours.json"       # {app: the palette it had when it was told not to follow the wallpaper}


def _styles_dirs():
    return (Path("/usr/lib/qt6/plugins/styles"), Path("/usr/lib64/qt6/plugins/styles"), *Path("/usr/lib").glob("*-linux-gnu/qt6/plugins/styles"))


def styles():
    """The ways of drawing buttons and lists there are for KDE's apps, {the name Qt knows it by: what it's called}: Atom's first."""
    found = {re.sub(r"^lib|(Widgets)?Style$|\d+$", "", f.stem) for d in _styles_dirs() if d.is_dir() for f in d.glob("*.so")}
    there = {n[:1].upper() + n[1:]: n[:1].upper() + n[1:] for n in sorted(found) if n}
    return ({"Darkly": "Atom's"} if "Darkly" in there else {}) | {n: t for n, t in there.items() if n != "Darkly"} | {"Fusion": "Fusion"}


def worn_by(app, p):
    """The palette `app` (a setting apps.<app>) wears: `p`, or, where it doesn't follow the wallpaper, the one it had when that was said."""
    from . import options
    if options.get(f"apps.{app}"):
        return p
    own = util.load_json(OWN, {})
    if app not in own:
        own[app] = p
        util.save_json(OWN, own)
    return own[app]


def follow(on):
    """The apps `on` take the wallpaper's colours again; those that don't any more keep today's."""
    own = util.load_json(OWN, {})
    if on & set(own):
        util.save_json(OWN, {a: p for a, p in own.items() if a not in on})
    p = palette_now()
    dress_terminals(p)
    from . import materials, screens
    apply(p, materials.under_apps(screens.screens()))


def dress_terminals(p=None):
    """Konsole and Alacritty in their colours and their font."""
    from . import terminals
    p = worn_by("terminal", p or palette_now())
    util.write_if_changed(HOME / ".config/alacritty/plasma-rice.toml", terminals.alacritty(p))
    terminals.apply_konsole(p)


def rgba(h, a):
    from . import palette
    return f"rgba({palette.rgb_csv(h)}, {a})"


def btop(p):
    t = {
        "main_bg": p["background"], "main_fg": p["on_surface"], "title": p["on_surface"], "hi_fg": p["primary"],
        "selected_bg": p["surface_high"], "selected_fg": p["primary"], "inactive_fg": p["outline"],
        "graph_text": p["on_surface_variant"], "meter_bg": p["surface_high"], "proc_misc": p["tertiary"],
        "cpu_box": p["primary_dim"], "mem_box": p["tertiary_dim"], "net_box": p["magenta_dim"],
        "proc_box": p["blue_dim"], "div_line": p["outline_variant"],
        "temp_start": p["green"], "temp_mid": p["yellow"], "temp_end": p["red"],
        "cpu_start": p["teal"], "cpu_mid": p["blue"], "cpu_end": p["magenta"],
        "free_start": p["green_dim"], "free_mid": p["green"], "free_end": p["green_bright"],
        "cached_start": p["blue_dim"], "cached_mid": p["blue"], "cached_end": p["blue_bright"],
        "available_start": p["yellow_dim"], "available_mid": p["yellow"], "available_end": p["yellow_bright"],
        "used_start": p["red_dim"], "used_mid": p["red"], "used_end": p["red_bright"],
        "download_start": p["cyan_dim"], "download_mid": p["cyan"], "download_end": p["cyan_bright"],
        "upload_start": p["magenta_dim"], "upload_mid": p["magenta"], "upload_end": p["magenta_bright"],
        "process_start": p["primary_dim"], "process_mid": p["primary"], "process_end": p["tertiary"],
    }
    return "# Generated by ~/.config/plasma-rice/bin/apps.py. Do not edit.\n" + \
        "".join(f'theme[{k}]="{v}"\n' for k, v in t.items())


BTOP_CONF = """color_theme = "rice"
theme_background = false
truecolor = true
rounded_corners = true
graph_symbol = "braille"
"""


def apply_btop(p):
    from . import changes
    d = HOME / ".config/btop"
    util.write_if_changed(d / "themes/rice.theme", btop(p))
    if not (d / "btop.conf").exists():
        changes.write(d / "btop.conf", BTOP_CONF)


def mangohud(p, font_file=None):
    h = {k: v.lstrip("#") for k, v in p.items() if isinstance(v, str) and v.startswith("#")}
    font_file = font_file or util.font("JetBrainsMono Nerd Font:style=SemiBold")[0] or ""
    return f"""# Generated by ~/.config/plasma-rice/bin/apps.py from the wallpaper palette. Do not edit.
# Show it in a game with MANGOHUD=1 %command% (or mangohud %command%); Shift_R+F12 toggles it.
legacy_layout=false
horizontal
hud_compact
position=top-left
offset_x=14
offset_y=14
round_corners=10
background_alpha=0.6
background_color={h['surface_lowest']}
font_file={font_file}
font_size=17
text_color={h['on_surface_variant']}
text_outline=0

fps
fps_color_change
fps_value=30,60
fps_color={h['red']},{h['yellow']},{h['green']}
frametime
frame_timing=1
frametime_color={h['primary']}
gpu_stats
gpu_temp
gpu_load_change
gpu_load_value=60,90
gpu_load_color={h['on_surface_variant']},{h['yellow']},{h['red']}
gpu_color={h['teal']}
cpu_stats
cpu_temp
cpu_load_change
cpu_load_value=60,90
cpu_load_color={h['on_surface_variant']},{h['yellow']},{h['red']}
cpu_color={h['blue']}
vram
vram_color={h['magenta']}
ram
ram_color={h['magenta_bright']}
engine_color={h['tertiary']}
wine_color={h['tertiary']}
media_player_color={h['on_surface_variant']}
toggle_hud=Shift_R+F12
"""


def apply_mangohud(p):
    from . import changes
    changes.write(HOME / ".config/MangoHud/MangoHud.conf", mangohud(p), ours=(changes.OURS,))


def zen_chrome(p, glass=False):
    """userChrome.css: Zen's own colour variables from the palette, over a translucent gradient
    (zen.widget.linux.transparency + the windows' material make the sidebar glass)."""
    pr, ov = p["primary"], p["outline_variant"]
    a, b, c = ZEN_FILL[bool(glass)]
    glass = (f"linear-gradient(135deg, {rgba(p['primary_container'], a)} 0%, "
             f"{rgba(p['surface_lowest'], b)} 52%, {rgba(p['tertiary_container'], c)} 100%)")
    return f"""/* Rice for Zen: generated by ~/.config/plasma-rice/bin/apps.py from the wallpaper palette. Do not edit. */
:root, :host(:is(.anonymous-content-host, notification-message)) {{
  --zen-primary-color: {pr} !important;
  --zen-branding-dark: {p['background']} !important;
  --zen-colors-primary: color-mix(in srgb, {pr} 22%, {p['surface']}) !important;
  --zen-colors-secondary: color-mix(in srgb, {pr} 32%, {p['surface']}) !important;
  --zen-colors-tertiary: {p['surface_lowest']} !important;
  --zen-colors-hover-bg: color-mix(in srgb, {pr} 14%, {p['surface_low']}) !important;
  --zen-colors-primary-foreground: {p['on_surface']} !important;
  --zen-colors-border: {rgba(ov, 0.55)} !important;
  --zen-colors-border-contrast: {rgba(ov, 0.3)} !important;
  --zen-colors-input-bg: {p['surface_low']} !important;
  --zen-input-border-color: {ov} !important;
  --zen-dialog-background: {p['surface']} !important;
  --zen-urlbar-background: {p['surface_low']} !important;
  --zen-main-browser-background: {glass} !important;
  --zen-main-browser-background-toolbar: {glass} !important;
  --toolbox-textcolor: {p['on_surface']} !important;
  --toolbar-field-color: {p['on_surface']} !important;
  --arrowpanel-background: {p['surface_low']} !important;
  --arrowpanel-color: {p['on_surface']} !important;
  --arrowpanel-border-color: {rgba(ov, 0.6)} !important;
  --panel-separator-color: {rgba(ov, 0.6)} !important;
  --focus-outline-color: {pr} !important;
  --zen-sidebar-themed-icon-fill: {p['on_surface_variant']} !important;
}}

/* Zen paints the workspace gradient on these layers and sets its variables inline on them,
   so override the layers themselves (::before is the cross-fade target while switching spaces) */
.zen-browser-generic-background::after,
.zen-browser-generic-background::before {{
  background: {glass} !important;
}}

/* selected tab: a soft accent wash with a hairline, instead of plain white */
.tabbrowser-tab:is([selected], [multiselected]) .tab-background {{
  background-color: {rgba(pr, 0.16)} !important;
  box-shadow: inset 0 0 0 1px {rgba(pr, 0.32)} !important;
}}
.tabbrowser-tab:not([selected]):hover .tab-background {{
  background-color: {rgba(p['on_surface'], 0.07)} !important;
}}

/* command bar / url bar popup */
#urlbar[breakout-extend] > .urlbar-background,
#urlbar[breakout-extend] #urlbar-background {{
  background-color: {p['surface_low']} !important;
  border: 1px solid {rgba(ov, 0.7)} !important;
  box-shadow: 0 12px 40px rgba(0, 0, 0, 0.45) !important;
}}
.urlbarView-row[selected] {{
  background-color: {rgba(pr, 0.18)} !important;
}}

/* menus and popups */
menupopup, panel {{
  --panel-background: {p['surface_low']} !important;
  --panel-color: {p['on_surface']} !important;
  --panel-border-color: {rgba(ov, 0.6)} !important;
}}
"""


def zen_content(p):
    """userContent.css: dark, palette-tinted backgrounds for blank/new-tab pages and scrollbars everywhere."""
    return f"""/* Rice for Zen: generated by ~/.config/plasma-rice/bin/apps.py. Do not edit. */
:root {{
  scrollbar-color: {rgba(p['outline'], 0.7)} transparent;
}}
@-moz-document url("about:blank"), url("about:newtab"), url("about:home"), url("about:privatebrowsing") {{
  html, body {{ background-color: {p['background']} !important; }}
}}
"""


# (kept word for word, old path and all: it finds the block in the user.js files written before)
ZEN_BEGIN, ZEN_END = "// rice: begin (managed by ~/.config/plasma-rice/apps.py)", "// rice: end"


def zen_userjs(p, current):
    prefs = {
        "toolkit.legacyUserProfileCustomizations.stylesheets": True,
        "zen.widget.linux.transparency": True,
        "zen.theme.accent-color": p["primary"],
        "browser.display.background_color.dark": p["background"],
        "layout.css.prefers-color-scheme.content-override": 0,
        "ui.systemUsesDarkTheme": 1,       # Zen stays dark when a light wallpaper turns the desktop light
        "svg.context-properties.content.enabled": True,
    }
    block = [ZEN_BEGIN] + [f"user_pref({json.dumps(k)}, {json.dumps(v)});" for k, v in prefs.items()] + [ZEN_END]
    lines = current.splitlines()
    if ZEN_BEGIN in lines and ZEN_END in lines:
        i, j = lines.index(ZEN_BEGIN), lines.index(ZEN_END)
        lines[i:j + 1] = block
    else:
        lines += block
    return "\n".join(lines) + "\n"


def zen_profiles():
    import configparser
    root = HOME / ".config/zen"
    ini = configparser.ConfigParser()
    ini.read(root / "profiles.ini")
    for s in ini.sections():
        path = ini.get(s, "Path", fallback=None)
        if path and s.startswith("Profile"):
            d = root / path if ini.getboolean(s, "IsRelative", fallback=True) else Path(path)
            if d.is_dir():
                yield d


def apply_zen(p, glass=False):
    """Zen reads these at startup, so a wallpaper change shows up the next time it starts."""
    from . import changes
    for d in zen_profiles():
        changes.write(d / "chrome/userChrome.css", zen_chrome(p, glass), ours=(changes.OURS,))
        changes.write(d / "chrome/userContent.css", zen_content(p), ours=(changes.OURS,))
        uj = d / "user.js"
        util.write_if_changed(uj, zen_userjs(p, uj.read_text() if uj.exists() else ""))


def darkly_fills(glass):
    """Darkly's fills for the windows' material: the thin ones over a glass (one that's thinner already stays), and what
    was there before once it goes. One you changed in between stays yours. Apps read them when they start."""
    from . import kde
    have = kde.kde_read(HOME / ".config/darklyrc").get(("Style",), {})
    before = util.load_json(DARKLY_BEFORE)
    if glass and before is None and have:
        thin = {k: v for k, v in DARKLY_GLASS_FILL.items() if not have.get(k, "").isdigit() or int(have[k]) > v}
        util.write_if_changed(DARKLY_BEFORE, json.dumps({k: have.get(k) for k in thin}) + "\n")
        kde.kde_set("darklyrc", {"Style": thin})
    elif not glass and isinstance(before, dict):
        kde.kde_set("darklyrc", {"Style": {k: v for k, v in before.items() if have.get(k) == str(DARKLY_GLASS_FILL.get(k))}})
        DARKLY_BEFORE.unlink(missing_ok=True)


FASTFETCH_LOGO = "wallpaper"    # "wallpaper": a rounded square of it, else the text art (a .txt) in ~/.config/fastfetch
LOGO_KEEP = 32                  # bounded LRU cache size for fastfetch logos


def fastfetch_logo(p):
    """The current wallpaper as a rounded square (radius lg at the size it's shown), named after the image
    so fastfetch's own image cache never shows a stale one."""
    import hashlib
    img = Path(p.get("_wallpaper", ""))
    if FASTFETCH_LOGO != "wallpaper" or not img.is_file():
        return None
    d = HOME / ".cache/rice/fastfetch"
    out = d / f"logo-{hashlib.sha1(f'{img}:{img.stat().st_mtime}'.encode()).hexdigest()[:10]}.png"
    if out.exists():
        util.touch_lru(out)
    elif util.make(out, "magick", f"{img}[0]", "-resize", "400x400^", "-gravity", "center", "-extent", "400x400",
                   "(", "-size", "400x400", "xc:none", "-fill", "white", "-draw", "roundrectangle 0,0,399,399,40,40", ")",
                   "-compose", "DstIn", "-composite", timeout=30):
        util.prune_lru(d, keep=LOGO_KEEP, pattern="logo-*.png")
    return out if out.exists() else None


def accent3(p):
    """The palette colour furthest in hue from both primary and tertiary (red is kept for errors)."""
    from . import palette
    hue = lambda n: palette.to_oklch(p[n])[2]   # noqa: E731
    return max(("teal", "cyan", "blue", "magenta", "green", "yellow", "orange"),
               key=lambda n: min(palette.hue_dist(hue(n), hue("primary")), palette.hue_dist(hue(n), hue("tertiary"))))


def apply_fastfetch(p):
    from . import changes
    src = (ROOT / "templates/fastfetch.jsonc").read_text()
    body = "\n".join(line for line in src.splitlines() if not line.startswith("//"))
    logo = fastfetch_logo(p)
    art = next(iter(sorted((HOME / ".config/fastfetch").glob("*.txt"))), HOME / ".config/fastfetch/logo.txt")
    text = util.fill(body, dict(p, logo=logo or art, logo_type="kitty" if logo else "file-raw",
                                logo_width=20 if logo else 44, accent3=p[accent3(p)]), "fastfetch")
    changes.write(HOME / ".config/fastfetch/config.jsonc",
                  "// Generated by ~/.config/plasma-rice/bin/apps.py from templates/fastfetch.jsonc. Do not edit.\n" + text,
                  ours=(changes.OURS,))


# Not palette-driven, so rice.py doesn't rewrite them on every wallpaper (a setting the user changes
# in the app stays changed); `apps.py setup` applies them again, e.g. after a reset.
DOLPHIN_TOOLBAR = """    <ToolBar noMerge="1" name="mainToolBar" ToolButtonStyle="icononly" >
        <text context="@title:menu">Main Toolbar</text>
        <Action name="go_back" />
        <Action name="go_forward" />
        <Action name="url_navigators" />
        <Action name="toggle_search" />
        <Action name="view_settings" />
        <Action name="hamburger_menu" />
    </ToolBar>"""


DOLPHIN_USER_RC = HOME / ".local/share/kxmlgui5/dolphin/dolphinui.rc"
DOLPHIN_RC = ROOT / "atom/data/dolphinui.rc"            # Dolphin's dolphinui.rc with the rice toolbar
DOLPHIN_RC_FOR = ROOT / "atom/data/dolphinui.version"   # the Dolphin package it was taken from


def dolphin_version():
    return util.run("pacman", "-Q", "dolphin", quiet=True).stdout.split()[-1:] or [""]


def dolphin_refresh():
    """Take Dolphin's own dolphinui.rc again (after a Dolphin update) and put the rice toolbar in it:
    back/forward, the path, then search, view mode and the menu (split view stays on F3 and in the
    menu). The built-in file is a zstd-compressed Qt resource inside the binary; KXMLGUI ignores a
    local copy whose version is older than the app's, so a stale one does no harm, it just stops working."""
    blob, best = Path("/usr/bin/dolphin").read_bytes(), (-1, "")
    i = blob.find(b"\x28\xb5\x2f\xfd")
    while i >= 0:
        xml = util.run_bytes(["zstd", "-dcq"], blob[i:i + 400000]).decode(errors="replace")
        m = re.search(r'<gui name="dolphin" version="(\d+)"', xml)
        if m and 'ToolBar noMerge="1" name="mainToolBar" >' in xml and int(m.group(1)) > best[0]:
            best = (int(m.group(1)), xml)   # the desktop file (a phone layout with a bottom toolbar ships too)
        i = blob.find(b"\x28\xb5\x2f\xfd", i + 1)
    if best[0] < 0:
        sys.exit("dolphin-refresh: no dolphinui.rc found in /usr/bin/dolphin")
    ui = re.sub(r'    <ToolBar noMerge="1" name="mainToolBar" >.*?</ToolBar>', DOLPHIN_TOOLBAR, best[1], count=1, flags=re.S)
    util.write_if_changed(DOLPHIN_RC, ui)
    util.write_if_changed(DOLPHIN_RC_FOR, dolphin_version()[0] + "\n")
    print(f"dolphinui.rc version {best[0]}, from Dolphin {dolphin_version()[0]}")


def dolphin_toolbar(ui):
    """The buttons of a dolphinui.rc's main toolbar, in order (Dolphin writes the file again in its own words after an
    update, so its text says little about whose it is)."""
    bar = re.search(r'<ToolBar [^>]*name="mainToolBar".*?</ToolBar>', ui, re.S)
    return re.findall(r'<Action name="(\w+)"', bar[0]) if bar else []


def setup_keys():
    """The settings setup() writes: [(file, {group: {key: value}})]."""
    return [
        ("dolphinrc", {
            "General": {"ShowStatusBar": "Small", "ShowZoomSlider": False,
                        "ShowSelectionToggle": False},
            "IconsMode": {"PreviewSize": 96, "IconSize": 64}}),
        ("darklyrc", {"Style": {
            # the file view stays readable over a bright wallpaper; the sidebar shows more of the glass
            **(DARKLY_GLASS_FILL if DARKLY_BEFORE.exists() else DARKLY_FILL),
            # the current tab gets a neutral lift, not a solid accent fill (accents are for state)
            "TabUseHighlightColor": False}}),
    ]


def setup():
    from . import changes, kde
    if DOLPHIN_RC.exists():
        ours = dolphin_toolbar(util.text(DOLPHIN_USER_RC)) == dolphin_toolbar(DOLPHIN_TOOLBAR)
        changes.write(DOLPHIN_USER_RC, DOLPHIN_RC.read_text(), ours=("mainToolBar",) if ours else ())
        made_for = DOLPHIN_RC_FOR.read_text().strip() if DOLPHIN_RC_FOR.exists() else ""
        if made_for != dolphin_version()[0]:
            util.warn("Dolphin is %s, Atom's toolbar for it was made for %s: run `~/.config/plasma-rice/bin/apps.py dolphin-refresh`, then `atom setup`",
                      dolphin_version()[0], made_for or "an unknown version")
    for name, groups in setup_keys():
        kde.kde_set(name, groups)


def apply(p, glass=False, fastfetch=True):
    """Every app's colours from the palette `p`; `glass`: materials.under_apps(). `fastfetch=False` lets retheme()
    detach the slow logo crop into its background step."""
    from . import vscode
    steps = [(vscode.apply_vscode, worn_by("editor", p)), (apply_btop, worn_by("btop", p)), (apply_mangohud, worn_by("game", p)),
             (apply_zen, worn_by("browser", p), glass), (darkly_fills, glass)]
    if fastfetch:
        steps.append((apply_fastfetch, worn_by("terminal", p)))
    for fn, *args in steps:
        try:
            fn(*args)
        except Exception as e:  # one broken app must not stop the rest of the re-theme
            util.warn("apps: %s: %s", fn.__name__, e)


def windows_changed(glass):
    """The windows wear another material: only the apps whose fills depend on it."""
    apply_zen(worn_by("browser", palette_now()), glass)
    darkly_fills(glass)


def palette_now():
    """The palette the apps wear: the theme's, or its dark twin."""
    p = json.loads((util.STATE / "palette.json").read_text())
    if p.get("_scheme") != "light" or not p.get("_wallpaper"):
        return p
    from . import presets, screens, walls
    ss = screens.screens()
    return walls.dark_twin(p, Path(p["_wallpaper"]), util.settings(), presets.overrides().get(presets.lead_screen(ss), {}))


def main(args):
    # setup, dolphin-refresh and konsole-chrome need no palette (konsole-chrome runs at login, maybe before there is one)
    if args == ["install-vscode"]:
        from . import vscode
        vscode.install_vscode(palette_now())
    elif args == ["setup"]:
        setup()
    elif args == ["dolphin-refresh"]:
        dolphin_refresh()
    elif args == ["konsole-chrome"]:
        from . import terminals
        terminals.konsole_chrome()
    elif not args:
        from . import materials, screens
        apply(palette_now(), materials.under_apps(screens.screens()))
    else:
        sys.exit(__doc__)
