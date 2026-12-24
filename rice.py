#!/usr/bin/env python3
"""Atom Desktop: set a wallpaper and re-theme the desktop from it.

    rice.py <image>          set a specific image
    rice.py next|prev        step through the wallpaper collection (settings wallpaper_dir)
    rice.py random           pick a random one
    rice.py restore          re-apply the current wallpaper's theme
    rice.py screens-changed  after screens are plugged in, out or moved (atom-displayd runs it): every screen
                             gets the whole rice (wallpaper, desk, bar, tiling, palette; atom/reconcile.py)
    rice.py settings patch [JSON]
                             change settings.json by a JSON object (here or on stdin): only the keys it names, null
                             takes one out (Atom Settings' Apply, the on-screen keyboard's size)
    rice.py setup            the one-shot settings that don't follow the wallpaper (window chrome, Dolphin,
                             Darkly): run once, and again only to put them back
    rice.py thumbs           (re)build picker thumbnails
    rice.py walls            the picker's list: wallpaper file names, one per line (thumbnails built)
    rice.py material [--screen NAME|all] [--part taskbar,launcher,sheets,windows,keyboard] solid|satin|aurora|matte|
                             clear|liquid|none
                             what the surfaces are made of, per screen (atom/materials.py): Solid, Satin, Aurora,
                             Sanded glass (matte), Blur (clear), Liquid glass or Clear (none), on the taskbar, the
                             launcher (and power page), the panels (sheets), the windows (apps, notifications, the
                             game menu, Atom Settings) and the on-screen keyboard. --screen: a connector or display
                             id (default: every screen); --part: default all. No NAME: what each screen wears.
                             Settings materials.<display id>
    rice.py material modifier [--screen NAME] PLACE KEY VALUE|auto
                             what a place (a part, taskbar_docked or the keyboard's keys) adds to its material: readable
                             on|off (keep text readable), tint surface|accent|primary|tertiary|#rrggbb, amount 0..1,
                             frost 0..24 (Liquid glass, px), outline 0..1 and material NAME (the keys); PLACE reset;
                             nothing: as they are. Settings material_places
    rice.py material mix [--screen NAME] [save NAME PLACE | wear ID PLACE | remove ID]
                             a material and what a place adds to it, kept under a name to wear on any place (without
                             --screen: saved from the main screen, worn on every one); nothing: the ones there are.
                             Settings material_mixes
    rice.py material add PATH   check a material of your own (a folder with material.json + material.glsl, or
                             one .glsl file with its manifest; qml/Atom/materials/README.md), build it for Atom
                             and KWin, keep it in ~/.config/atom-plasma/materials/<id> (the same id again replaces it)
    rice.py material check PATH   the same checks and builds, keeping nothing
    rice.py material list [--json]   every material there is (* = worn somewhere; yours marked)
    rice.py material remove ID   forget one of yours (screens wearing it go back to what they'd wear without it)
    rice.py material set ID PARAM VALUE|default   a material's parameter (settings material_params.<id>)
    rice.py material sync    rebuild your materials that changed or were built for an older Atom
    rice.py bar [list]       every bar: id, Plasma screen, edge, style (or KDE's panel), its islands
    rice.py bar style [--bar ID|all] [NAME]
                             an Atom bar's style (qml/AtomBar/styles/<id>, or one of yours in
                             ~/.config/atom-plasma/bar-styles/<id>), applied live; a material NAME instead =
                             material --part taskbar NAME (every screen, or --screen S); no NAME lists them
    rice.py bar layout [--bar ID] [default|FILE]
                             no FILE: an Atom bar's islands as a template (JSON, widget plugin names); default or
                             a template FILE lays it out again (its widgets reused, missing ones added, others
                             kept in its stash: nothing is removed)
    rice.py bar set [--bar ID|all] KEY=VALUE...
                             Plasma's window settings of Atom bars, through each bar's bridge: location,
                             alignment, lengthMode, offset, length, minimumLength, maximumLength, thickness,
                             hiding, opacity, floating, floatingApplets, screen (a connector), focusShortcut
    rice.py bar new [--screen NAME] [--edge bottom|top|left|right] [--thickness PX] [--style NAME]
                             a new Atom bar from today's template (default: the main screen's bottom edge)
    rice.py keys [--json]    Atom's keys that work anywhere (KDE's shortcut service has them): set KEY 'Meta+G' [--take: from
                             whoever has it], clear KEY, reset KEY|--all, run KEY (atom/keys.py)
    rice.py backdrop NAME    = material --part launcher NAME (every screen; legacy `noise` and `rice.py blur` too)
    rice.py selector [NAME]  the focus's highlight (launcher pages, Atom Settings): fade (default; lands in place) or
                             glide (travels), or a style of yours in ~/.config/atom-plasma/selectors/<id>; no
                             NAME lists them (* = in use); settings selector.style
    rice.py lockscreen [NAME | depth on|off|auto]
                             the lock screen's face, over the wallpaper and under Plasma's own prompt: monument
                             (default; the time as wide as the screen), still, orbit, one of yours in
                             ~/.config/atom-plasma/lock-faces/<id>, or plasma (Plasma's own picture and clock); no
                             NAME lists them (* = in use). depth: the time behind the wallpaper's foreground (auto:
                             as the desk clock's depth effect); settings lock.face, lock.depth
    rice.py launcher size F  the launcher's own size, apart from the taskbar's (ui): 1 = each screen's standard
                             size (how big a pixel looks from where you sit); settings launcher.size
    rice.py launcher style NAME   which launcher opens: simplified (rows under a hero) or atom (the apps as an
                             atom); any folder of the launcher's ui/styles/ with a Stage.qml is a style; settings
                             launcher.style, applied at the next opening
    rice.py top size F       the top strip's own size (and the shelf of windows it opens), apart from the taskbar's: 1 =
                             each screen's standard size; settings top.size, applied live
    rice.py top strip [KEY=VALUE...]
                             the strip at the top of every screen: show on|off, look pills|line, height 3..16, names,
                             pictures and music on|off (what the open shelf shows), order name|screen|recent, hold MS (how
                             long to push over a fullscreen window); nothing: as it is (atom/strip.py)
    rice.py desk backing [off|auto|always]
                             the desk clock's backing, a soft frost behind its text: auto (default) shows it
                             only where the wallpaper under the clock is busy or too bright to read on;
                             settings desk.backing, applied live; no mode: the one in use
    rice.py desk date [auto|short|long|off]
                             the desk clock's date: auto (default) the full one, short on a portrait screen's
                             stacked clock or where the full one doesn't fit; short ("FRI · 18 DEC") always; long
                             ("FRIDAY · 18 DECEMBER") wherever it fits; off: no date. settings desk.date, live
    rice.py desk music [on|off]
                             what's playing, on the desk: the card on one screen's clock and a line under the others'
                             (default on). settings desk.music
    rice.py icons [--json | NAME]
                             the icon themes there are (* the one in use), or this one from now on: Papirus-Rice is Atom's
                             coloured set, its folders follow the wallpaper. settings icon_theme (atom/icons.py)
    rice.py bar gpus [busiest|each]
                             the taskbar's GPU rings: busiest (default) one ring for the busiest awake GPU; each:
                             a ring per GPU, a sleeping one's empty and dimmed. settings bar.gpus, applied live
    rice.py walls-index      every wallpaper as the theme engine sees it (mood, hue, the palette it would make), for
                             Atom's Theme page: ~/.cache/rice/walls-index.json, only new or changed files analysed
    rice.py launcher-data    the launcher's own data (~/.cache/rice/launcher.json): Steam's art for the
                             installed games, when each app was last used and how much (atom/home.py)
    rice.py check FILE...    can these be wallpapers (format and readable)? names the ones that can't
    rice.py wallpaper-dir    where the collection is
    rice.py page             everything the Theme page shows, as one JSON (wallpapers, screens, themes)
    rice.py screens          JSON list of screens and their wallpapers (for the picker)
    rice.py install [--dry-run]
                             put every piece where Plasma, KWin and systemd look for it (links into this repo,
                             units, plasmashell's environment, shortcuts); safe to re-run; exits non-zero when a
                             step failed, naming it (atom/install.py)
    rice.py first-run        the end of a new install: the running desktop becomes Atom's (taskbar, colours from the
                             wallpaper that's there, shortcuts). What's done isn't done again (atom/first.py)
    rice.py welcome [open]   the first steps after an install, and what a new login still brings (atom/welcome.py)
    rice.py uninstall [--dry-run] [--purge] [--yes]
                             Atom goes and KDE's own desktop comes back as it was: it says what it will do and asks
                             first; what you changed since stays. --dry-run: every change it would make, making none;
                             --purge: your settings, saved looks and caches of Atom go too (atom/uninstall.py)
    rice.py doctor           is the rice whole here? the machine's capabilities and features (settings
                             `features` {name: auto|on|off}), the displays, and every installed piece
    rice.py builds [tend [--wait] | glass on]
                             Atom's compiled parts after a system update: what each was built for; tend builds again
                             what another KWin or Qt outgrew (displayd runs it at login and when KWin is updated;
                             --wait: once the update is over); glass on: the live glass again, after it kept itself
                             off because KWin crashed three times in a row with it (atom/builds.py)
    rice.py modules [list [--tier native|optional|user|all]]
                             JSON: every module, whether it's on and its options (modules/README.md)
    rice.py modules enable|disable|toggle ID, modules mode ID auto|on|off, modules set ID KEY VALUE
                             switch a module, or one of its options; exits non-zero naming what didn't start
    rice.py version          Atom's version
    rice.py manager [check|doctor]
                             JSON for Atom Manager (the launcher's settings page): version, updates, the
                             machine, features, credits; check asks the repo's home first (atom/manager.py)
    rice.py update check|start|channel|rollback ...
                             the updater: releases on your channel (stable, beta, alpha), updating in the
                             background with a backup and a rollback (atom/updater.py has the whole story)
    rice.py release VERSION [--critical SUMMARY]
                             for maintainers: set the version, date the changelog, commit, tag vVERSION
                             (annotated; --critical marks it a security fix); pushing is yours
    rice.py ui show          JSON: the UI size settings and every screen's size (standard and effective)
    rice.py ui set [--auto true|false] [--size F] [--screen X --own F|--own auto]
                             the UI size: automatic (each screen's standard size x the overall size) or one
                             size everywhere; --own sets (or clears) one screen's own size; applied live
    rice.py tiling toggle|tile|float|status [--screen focused|<output>|<display id>]
                             auto-tiling per screen (Krohnkite; floating unless a screen is set to tile;
                             default screen: the focused window's)
    rice.py displays [--json|--fix|--ask]
                             the monitors: identity, size, UI size, whether they're arranged soundly (overlaps,
                             gaps); --fix applies the proposed arrangement, --ask offers it in a notification
    rice.py hdr [status|probe|on|off|toggle] [CONNECTOR...]
                             HDR on HDR-capable displays (kscreen-doctor; also a Control Center tile): status/probe
                             prints JSON (probe refreshes hdr.json); on/off/toggle switches the named displays (or all)
    rice.py tv-focus [on|off|toggle|status|sync|probe] [--tv ID|CONN|NAME] [--keep-windows] [--rgb]
                             TV focus mode: disable all non-TV displays (saving & restoring the layout and
                             windows) so the TV gets the stage (bin/tv-focus.py; also a Control Center tile)
    rice.py look save|load|delete <name>     (`preset`, its old name, works too)
                             saved looks: every screen's wallpaper (and the one that drives the
                             theme) under a short name, to switch whole looks at once
    rice.py look edit [TAB] [--screen NAME]
                             try looks on the desktop itself: whole, taskbar, strip, launcher, panels, windows or
                             keyboard; without --screen, where the taskbar's islands are
    rice.py look wear [NAME] a look that comes with Atom, on --screen or every screen: the taskbar's style and what every
                             surface is made of; your wallpaper and colours stay. No NAME: the ones there are
    rice.py looks            JSON list of the saved looks, with thumbnails (for the picker)
    rice.py theme show       JSON for the Theme page: a screen's mood, wallpaper swatches, accents
                             (auto and current) and its overrides
    rice.py theme set [--mood M|auto] [--primary HEX] [--secondary HEX] [--tertiary HEX]
                      [--intensity F]
                             hand-picked colours for a screen (--screen, default focused; or all),
                             re-themed live. They last until a new wallpaper is picked on that
                             screen, unless they're kept (`theme keep on`) or saved (`look save`)
    rice.py theme reset      back to the wallpaper's own colours
    rice.py theme keep on|off
                             a screen's hand-picked colours stay with its next wallpaper (default off); settings
                             displays.<display id>.keep_colours
    rice.py undo [ID | --list]
                             back to how the desk was before the last change of its look (a wallpaper, colours, a
                             material, a size, the launcher, a saved look loaded, replaced or deleted...), all of
                             it; again: the one before. The last six are kept: --list names them, ID goes back
                             to before that one (atom/undo.py)
    rice.py redo             take an undo back

    --screen all|focused|<output>   which screens get the wallpaper (default: focused,
                                    the one KWin reports as active; kglobalaccel caches
                                    a shortcut's Exec line until relogin, so this default
                                    is what plain `rice.py next` shortcuts get)

Each screen keeps its own wallpaper. The last one picked drives the global theme
(colour scheme, terminals, window borders); each bar's islands and the widgets on
it follow their own screen's wallpaper (palette-<output>.json, read live).
The work is done by the atom package (atom/__init__.py lists its parts); what goes wrong is logged to
~/.local/state/rice/rice.log, and a re-theme that couldn't apply a step exits non-zero naming it.

Writes / applies:
    ~/.local/state/rice/palette.json            global palette (last wallpaper picked)
    ~/.local/state/rice/palette-<output>.json   per-screen palette for the widgets on that bar, with
                                                `_layout` (where the desktop clock and music card sit on that
                                                wallpaper) and `_desk` (com.viviatech.desk)
    ~/.local/share/color-schemes/Rice{A,B}.colors  KDE colour scheme (alternated so
                                                Plasma always sees a "new" scheme)
    ~/.local/share/konsole/Rice-<hash>.*        Konsole scheme + profile, hot-swapped into open sessions
    ~/.config/alacritty/plasma-rice.toml
    templates/*                                 e.g. ~/.config/starship.toml
    kwinrc [Round-Corners]                      gradient window border (primary -> tertiary), per screen
    the icon theme, the look-and-feel's splash palette, VS Code, btop, MangoHud, Zen, fastfetch,
    keyboards on Automatic (rgb.py), the login screen's stage (boot.py)
Settings: ~/.config/atom-plasma/settings.json over the repo's settings.default.json: soft_tint (how far the soft mood's surfaces lean toward
Tokyo Night's indigo), depth (extra darkness for dark surfaces), light_ui (light wallpapers turn the
desktop light: frosted Plasma Style "Rice-Light", a light KDE scheme, white-frost islands and popups;
terminals and apps keep a dark twin palette), ui {auto (default true: each screen gets the standard size
for its pixel density and viewing distance, atom/displays.py), size (the overall preference: x that with
auto, the size itself without), top (the Glimpse band next to the bar widgets), clock_pt (the bar clock's
points at size 1)}, displays {<display id>: {size}} (one screen's own size), icon_theme, desk_media (the
display id whose desktop clock carries the music card and the modules' overlays; by default the only
screen, else one beside the main bar's), weather {"city": ...} and calendar {"holidays": a country or region code, "none"} (without them the time zone's and the
system's: atom/place.py), terminal {font, size, opacity, padding}, wallpaper_dir,
wallhaven_* (wallhaven.py); what a module reads is in its folder. Display ids: `rice.py displays`. The current-wallpaper symlink is ~/.local/state/rice/wallpaper.
"""
import difflib
import json
import re
import sys
from pathlib import Path

from atom import displays, presets, screens, theme, tiling, undo, util, walls


def commands():
    """Every command, as the usage above names them."""
    words = [w for first in re.findall(r"^    rice\.py ([a-z][a-z|-]*)", __doc__, re.M) for w in first.split("|")]
    return list(dict.fromkeys(words))


def no_command(arg=""):
    """What to say to no command, or to one there isn't: the commands, and last the one that was probably meant."""
    near = difflib.get_close_matches(arg, commands(), 1)
    return ("rice.py COMMAND ..., or an image to make it the wallpaper. The commands (rice.py --help explains them):\n  "
            + " ".join(commands())
            + (f"\nno command {arg!r}" + (f": did you mean {near[0]}?" if near else "") if arg else ""))


def launcher_styles():
    """The launcher's styles: simplified (its Stage.qml) and every ui/styles/NAME/ holding a Stage.qml."""
    d = util.ROOT / "plasmoids/com.viviatech.launcher/contents/ui/styles"
    return ["simplified"] + sorted(x.name for x in d.iterdir() if (x / "Stage.qml").exists()) if d.is_dir() else ["simplified"]


def bar_material(args, screen=None):
    """Is this `rice.py bar style ... NAME` the taskbar material's alias (NAME a material, or --screen given) rather
    than an Atom bar style? Bar styles win a shared name; --bar always means bar styles."""
    if len(args) < 3 or args[:2] != ["bar", "style"] or "--bar" in args:
        return False
    from atom import bar, materials
    return args[-1] not in bar.style_ids() and (screen is not None or bool(materials.valid(args[-1])))


def material_command(cmd, rest, screen=None):
    """rice.py material add|check|list|remove|set|sync (atom/material_kit.py: materials as plugins) modifier (what a
    place adds to its material, on `screen` or on every one) and mix (both under a name). Returns the exit status (0, or the message to exit with)."""
    from atom import material_kit as kit, materials
    try:
        if cmd in ("add", "check"):
            if len(rest) != 1:
                return f"rice.py material {cmd} PATH  (a folder with material.json and material.glsl, or one .glsl file)"
            if cmd == "check":
                mat, checked = kit.check(rest[0])
                print(f"{mat['id']} ({mat['manifest']['name']}): builds for Atom"
                      + (" and KWin" if checked else " (KWin's build not checked: needs glslangValidator)"))
                return 0
            was_worn = bool(materials.worn().get(kit.read(rest[0])["id"])) if kit.REGISTRY.exists() else False
            mid, info, checked = kit.add(rest[0])
            print(f"added {mid} ({info['name']}): built for Atom"
                  + (" and KWin" if checked else " (KWin's build not checked: needs glslangValidator)")
                  + f"\n  wear it: rice.py material {mid}  (or on the Theme page)")
            if was_worn:            # (worn already: its new build goes under the windows too)
                materials.refresh_windows()
            return 0
        if cmd == "list":
            cat = materials.catalog()
            worn = materials.worn()
            if rest[:1] == ["--json"]:
                print(json.dumps([dict(m, worn=[list(w) for w in worn.get(m["id"], [])]) for m in cat], indent=2))
                return 0
            for m in cat:
                w = worn.get(m["id"], [])
                where = ", ".join(f"{part} on {conn}" for conn, part in w)
                print(("* " if w else "  ") + f"{m['id']:<12} {m['name']:<16} {m['kind']:<9}"
                      + ("" if m["builtin"] else " (yours)") + (f"  [{where}]" if where else ""))
                for prm in m["params"]:
                    print(f"      {prm['id']} = {prm['value']:g}  ({prm['min']:g}..{prm['max']:g}, default {prm['default']:g})")
            return 0
        if cmd == "remove":
            if len(rest) != 1:
                return "rice.py material remove ID"
            mid = rest[0]
            worn = materials.worn().get(mid)
            changed = materials.forget(mid)
            if not kit.remove(mid) and not changed:
                return f"no material of yours called {mid!r}"
            print(f"removed {mid}")
            if worn:
                print("  worn on " + ", ".join(f"{part} on {conn}" for conn, part in worn) + ": back to what they wore before")
                materials.apply()
            return 0
        if cmd == "set":
            if len(rest) != 3:
                return "rice.py material set ID PARAM VALUE|default"
            v = kit.set_param(rest[0], rest[1], rest[2])
            print(f"{rest[0]} {rest[1]} = {v:g}")
            if any(part == "windows" for _, part in materials.worn().get(rest[0], [])):
                materials.refresh_windows()
            return 0
        ss, display = [], None
        if cmd in ("modifier", "mix") and (cmd == "mix" or screen not in (None, "all")):
            ss = screens.screens()
            display = next((s["id"] for s in ss if screen in (s["name"], s["id"])), None)
            if screen not in (None, "all") and not display:
                return f"no screen {screen}"
        if cmd == "mix":
            if not rest or rest == ["--json"]:
                found = materials.mixes()
                if rest:
                    print(json.dumps(found, indent=2))
                for m in () if rest else found:
                    print(f"{m['id']:<16} {m['name']:<20} {m['material']:<10} " + "  ".join(f"{k} {v}" for k, v in m["adds"].items()))
                return 0
            util.hold_lock()        # (wearing one changes the palettes)
            if len(rest) == 3 and rest[0] == "save":
                print(json.dumps(materials.save_mix(rest[1], rest[2], display or materials.main_id(ss), ss)))
                return 0
            if len(rest) == 3 and rest[0] == "wear":
                print(json.dumps(materials.wear_mix(rest[1], rest[2], display, ss)))
                materials.apply()
                return 0
            if len(rest) == 2 and rest[0] == "remove":
                return 0 if materials.remove_mix(rest[1]) else f"no mix {rest[1]!r}"
            return ("rice.py material mix [--screen NAME] [--json | save NAME PLACE | wear ID PLACE | remove ID]\n"
                    f"       places: {', '.join(a for a in materials.AREAS if a != 'keys')}")
        if cmd == "modifier":
            if not rest or rest == ["--json"]:
                found = materials.all_modifiers(None, display)
                if rest:
                    print(json.dumps({a: dict(m, modified=materials.is_modified(a, None, display)) for a, m in found.items()}, indent=2))
                    return 0
                say = lambda v: "auto" if v in (None, "") else ("on" if v else "off") if isinstance(v, bool) else str(v)
                for a, m in found.items():
                    print(f"{a:<16} " + "  ".join(f"{k} {say(v)}" for k, v in m.items()))
                return 0
            if len(rest) == 2 and rest[1] == "reset":
                print(json.dumps(materials.reset_modifiers(rest[0], display)))
                return 0
            if len(rest) == 3:
                print(json.dumps(materials.set_modifier(rest[0], rest[1], rest[2], display)))
                return 0
            return ("rice.py material modifier [--screen NAME] [--json]\n"
                    "       rice.py material modifier [--screen NAME] PLACE KEY VALUE|auto\n"
                    "       rice.py material modifier [--screen NAME] PLACE reset\n"
                    f"       places: {', '.join(materials.AREAS)}; keys: {', '.join(materials.MODIFIERS)}")
        if cmd == "sync":
            errors = kit.sync()
            for mid, e in errors.items():
                print(f"{mid}: left out: {e}", file=sys.stderr)
            print(f"{len(kit.user_ids())} of yours built")
            return 1 if errors else 0
    except (kit.MaterialError, ValueError) as e:
        return f"material {cmd}: {e}"
    return 2


def main(args):
    target, screen_given = "focused", None
    if "--screen" in args:
        i = args.index("--screen")
        if i + 1 >= len(args) or args[i + 1].startswith("--"):
            sys.exit("--screen takes all, focused or an output name")
        target = screen_given = args[i + 1]
        del args[i:i + 2]
    args[:1] = [{"preset": "look", "presets": "looks"}.get(a, a) for a in args[:1]]       # (their names before)
    arg = args[0] if args else ""
    if arg in ("-h", "--help", "help"):
        print(__doc__)
        return
    util.STATE.mkdir(parents=True, exist_ok=True)
    undo.before(args, target)       # (a change of the look: the desk as it is, to come back to)
    try:
        command(arg, args, target, screen_given)
    except SystemExit as e:
        if e.code:
            undo.settle()
        raise


def command(arg, args, target, screen_given):
    """`rice.py ARGS` (ARG its first word), --screen taken out."""
    if arg == "thumbs":
        walls.make_thumbs(walls.walls())
    elif arg == "walls":      # the picker's list (file names, thumbnails built): one list of formats, walls.EXTS
        walls.make_thumbs(walls.walls())
        for w in walls.walls():
            print(w.name)
    elif arg == "check":      # servicemenu.sh: can these files be wallpapers? names the ones that can't
        bad = [f"{f}: {why}" for f in args[1:] if (why := walls.unusable(Path(f).expanduser()))]
        if bad:
            sys.exit("\n".join(bad))
    elif arg == "wallpaper-dir":
        print(walls.WALLDIR)
    elif arg == "page":
        print(json.dumps(theme.page()))
    elif arg == "walls-index":       # every wallpaper's mood, hue and palette (Atom's colour wheel)
        from atom import wallindex
        print(wallindex.write())
    elif arg == "launcher-data":     # the launcher's own data: Steam's art for the games, when apps were used
        from atom import home
        print(home.write())
    elif arg == "material" and len(args) >= 2 and args[1] in ("add", "check", "list", "remove", "set", "sync", "modifier", "mix"):
        sys.exit(material_command(args[1], args[2:], screen_given))
    elif arg in ("material", "backdrop", "blur") or bar_material(args, screen_given):
        # what each screen's surfaces are made of (atom/materials.py; the shell reads the palettes live)
        from atom import materials
        rest = args[2:] if arg == "bar" else args[1:]
        part = {"bar": "taskbar", "backdrop": "launcher", "blur": "launcher"}.get(arg)
        where, name = screen_given or "all", None
        if where == "focused":
            where = theme.focused_output() or "all"
        while rest:
            a = rest.pop(0)
            if a == "--part" and rest and arg == "material":
                part = rest.pop(0)
            else:
                name = a
        usage = ("rice.py material [--screen NAME|all] [--part " + ",".join(materials.PARTS) + "] " + "|".join(materials.ids())
                 + "\n       rice.py material add|check|list|remove|set|sync|modifier|mix ...")
        ss = screens.screens()
        if name is None and arg == "material":
            for s in ss:
                m = materials.of(s["id"], util.settings(), materials.main_id(ss))
                print(f"{s['name']:<10} " + "  ".join(f"{p} {m[p]}" for p in materials.PARTS))
            sys.exit(0)
        parts = (part or ",".join(materials.PARTS)).split(",")
        if not materials.valid(name or "") or any(p not in materials.PARTS for p in parts):
            sys.exit(usage)
        ids = [s["id"] for s in ss if where in ("all", s["name"], s["id"])]
        if not ids:
            sys.exit(f"no screen {where}: " + ", ".join(s["name"] for s in ss))
        util.hold_lock()
        materials.choose(name, parts, ids, ss)
        materials.apply(ss)
        print(materials.valid(name))
    elif arg == "selector":         # the focus's highlight style (Rice Selector; Atom Prefs reads it live)
        from atom import selectors
        if len(args) < 2:
            now = selectors.current()
            for st in selectors.discover():
                print(("* " if st["id"] == now else "  ") + f"{st['id']:<12} {st['name']}" + ("" if st["builtin"] else "  (yours)"))
        elif not selectors.choose(args[1]):
            sys.exit("rice.py selector " + "|".join(st["id"] for st in selectors.discover()))
        else:
            print(args[1])
    elif arg == "lockscreen":       # Atom's part of Plasma's lock screen (atom/lock.py)
        from atom import lock
        sys.exit(lock.main(args[1:]))
    elif arg == "top" and args[1:2] == ["strip"]:       # the strip as it is on every screen (each taskbar reads the file live)
        from atom import strip
        try:
            values = strip.parse(args[2:])
        except ValueError as e:
            sys.exit(f"top strip: {e}")
        if values:
            strip.choose(values)
        print("\n".join(f"{k} {strip.say(k, v)}" for k, v in strip.now().items()))
    elif arg == "top":              # its size (palettes' _topScale: Glimpse reads them live)
        if len(args) < 3 or args[1] != "size":
            sys.exit("rice.py top size F   (1 = the standard size on every screen)\nrice.py top strip [KEY=VALUE...]")
        try:
            v = round(max(screens.TOP_RANGE[0], min(screens.TOP_RANGE[1], float(args[2]))), 2)
        except ValueError:
            sys.exit("the size is a number (1 = the standard size)")
        util.hold_lock()        # (the palettes change too)
        util.patch_settings({"top": {"size": v}, "ui": {"top": None}})     # (ui.top: the old ratio to the taskbar's size)
        screens.retop()
        print(v)
    elif arg == "desk" or (arg == "bar" and len(args) >= 2 and args[1] == "gpus"):
        # the desk clock's backing and date, the taskbar's GPU rings (the widgets read them live through Atom Prefs)
        from atom import gpus, layout, modules
        known = {("desk", "backing"): (layout.BACKINGS, layout.backing_mode),
                 ("desk", "date"): (layout.DATES, layout.date_mode),
                 ("desk", "music"): (screens.MUSIC, screens.music_mode),
                 ("bar", "gpus"): (gpus.RINGS, gpus.rings_mode)}
        key = (arg, args[1] if len(args) > 1 else "")
        if key not in known or (len(args) > 2 and args[2] not in known[key][0]):
            sys.exit("\n".join(f"rice.py {s} {k} [{'|'.join(v[0])}]" for (s, k), v in known.items() if s == arg))
        current = known[key][1]
        if len(args) == 2:
            print(current(util.settings()))
            sys.exit(0)
        util.patch_settings({arg: {key[1]: args[2]}})
        if key[1] == "music":           # (which clock carries it is in the screens' palettes)
            modules.refresh_desk(util.settings())
        print(args[2])
    elif arg == "icons":
        sys.exit(theme.icons_command(args))
    elif arg == "bar":              # Atom bars: list, style, layout, window settings, new (atom/bar.py)
        from atom import bar
        try:
            # (its verbs read --screen themselves: `bar new`, `bar edit`)
            sys.exit(bar.command(args[1:] + (["--screen", screen_given] if screen_given else [])))
        except ValueError as e:
            sys.exit(str(e))
    elif arg == "launcher" and len(args) >= 2 and args[1] == "style":   # which launcher opens (read live, at the next opening)
        styles = launcher_styles()
        if len(args) < 3 or args[2] not in styles:
            sys.exit("rice.py launcher style " + "|".join(styles))
        util.patch_settings({"launcher": {"style": args[2]}})
        print(args[2])
    elif arg == "launcher":         # the launcher's own size (Atom Home reads settings.json live)
        if len(args) < 3 or args[1] != "size":
            sys.exit("rice.py launcher size F   (1 = the standard size on every screen)\n"
                     "rice.py launcher style " + "|".join(launcher_styles()))
        try:
            v = round(max(0.6, min(2.0, float(args[2]))), 2)
        except ValueError:
            sys.exit("the size is a number (1 = the standard size)")
        util.patch_settings({"launcher": {"size": v}})
        print(v)
    elif arg == "displays":
        ds, cfg = displays.probe(), util.settings()
        if "--json" in args:
            print(json.dumps(displays.summary(ds, cfg)))
        elif "--fix" in args:
            fix = displays.proposal(ds)
            if fix and not displays.apply_fix(fix):
                sys.exit("kscreen-doctor didn't take: " + fix)
            print(fix or "nothing to fix")
        elif "--ask" in args:
            if displays.ask(ds):
                theme.screens_changed()
        else:
            print(displays.report(ds, cfg))
    elif arg == "hdr":
        sub = args[1] if len(args) > 1 else "status"
        targets = args[2:]
        if not targets and screen_given is not None and screen_given != "all":
            one = theme.focused_output() if screen_given == "focused" else screen_given
            if one:
                targets = [one]
        if sub == "status":
            print(json.dumps(displays.hdr_state(displays.probe()), indent=2, ensure_ascii=False))
        elif sub == "probe":
            print(json.dumps(displays.write_hdr(), indent=2, ensure_ascii=False))
        elif sub in ("on", "off", "toggle"):
            want = True if sub == "on" else False if sub == "off" else None
            ok, state, err = displays.set_hdr(targets, want)
            print(json.dumps(state, indent=2, ensure_ascii=False))
            if not ok:
                sys.exit(err)
        else:
            sys.exit("rice.py hdr [status|probe|on|off|toggle] [CONNECTOR...]")
    elif arg == "tv-focus":
        import subprocess
        r = subprocess.run([sys.executable, str(util.ROOT / "bin/tv-focus.py"), *args[1:]])
        sys.exit(r.returncode)
    elif arg == "first-run":
        from atom import first
        sys.exit(first.main())
    elif arg == "uninstall":
        from atom import uninstall
        sys.exit(uninstall.main(args[1:]))
    elif arg == "install":
        from atom import install
        text, failed = install.install(dry="--dry-run" in args)
        print(text, flush=True)
        if failed:                   # (one line: the updater shows the last one)
            sys.exit(f"{len(failed)} step{'s' * (len(failed) > 1)} of the install failed: " + "; ".join(failed))
    elif arg == "doctor":
        from atom import doctor
        text, bad = doctor.report()
        print(text)
        sys.exit(1 if bad else 0)
    elif arg == "builds":           # what a system update left behind (atom/builds.py)
        from atom import builds
        builds.main(args[1:])
    elif arg == "ui":
        sub = args[1] if len(args) > 1 else "show"
        if sub == "show":
            print(json.dumps(theme.ui_info()))
        elif sub == "set":
            theme.ui_set(args, None if target == "focused" and "--own" not in args else target)
        else:
            sys.exit("rice.py ui show|set ...")
    elif arg == "tiling":
        sub = args[1] if len(args) > 1 else "status"
        if sub == "status":
            print(json.dumps(tiling.state()))
        elif sub in ("toggle", "tile", "float"):
            print(tiling.set_mode(target, sub))
        else:
            sys.exit("rice.py tiling toggle|tile|float|status [--screen X]")
    elif arg == "screens":
        print(json.dumps(theme.screens_info()))
    elif arg == "looks":
        print(json.dumps(theme.presets_info()))
    elif arg == "screens-changed":     # plugged in or out: palettes, bars and borders follow (com.viviatech.desk asks)
        theme.screens_changed()
    elif arg == "setup":
        theme.setup()
    elif arg == "theme":
        theme.theme_command(args[1] if len(args) > 1 else "show", target, args)
    elif arg in ("undo", "redo"):
        sys.exit(undo.main(args))
    elif arg == "look":
        sub, name = (args[1:3] + ["", ""])[:2]
        if sub not in ("save", "load", "delete", "wear", "edit") or sub == "edit" and name not in ("", *presets.PLACES):
            sys.exit(f"rice.py look save|load|delete <name>\nrice.py look wear [NAME]\nrice.py look edit [{'|'.join(presets.PLACES)}]")
        if sub == "edit":           # (qml/Atom/look: the shell opens it)
            from atom import bar
            bar.post({"op": "edit", "tab": name, "screen": "" if screen_given in (None, "focused", "all") else screen_given}, "look")
            return
        if sub == "wear" and not name:
            print("\n".join(f"{r['id']:<16} {r['name']:<16} {r['desc']}" for r in presets.READY))
            return
        util.hold_lock()
        if sub == "wear":
            r, ss = presets.ready(name), screens.screens()
            where = screen_given or "all"
            where = theme.focused_output() or "all" if where == "focused" else where
            ids = [s["id"] for s in ss if where in ("all", s["name"], s["id"])]
            if not r or not ids:
                sys.exit(f"no screen {where}" if r else f"Atom has no look {name!r}: " + ", ".join(x["id"] for x in presets.READY))
            presets.wear_ready(r, ids, ss)
            from atom import materials
            materials.apply(ss)
            print(r["name"])
            return
        if sub == "save":
            presets.preset_save(name, screens.screens())
        elif sub == "delete":
            presets.preset_delete(name)
        else:
            theme.pick("", target, preset=name)
    elif arg == "settings":     # Atom Settings' Apply: only the keys it names change, null takes one out
        if args[1:2] != ["patch"] or len(args) > 3:
            sys.exit("rice.py settings patch [JSON]   (a JSON object, here or on stdin, merged into settings.json)")
        try:
            patch = json.loads(args[2]) if len(args) > 2 else json.load(sys.stdin)
        except ValueError as e:
            sys.exit(f"settings patch: not JSON: {e}")
        if not isinstance(patch, dict):
            sys.exit("settings patch: a JSON object, please")
        util.patch_settings(patch)
    elif arg == "manager":
        from atom import manager
        manager.main(args[1:])
    elif arg == "keys":             # Atom's keys, as KDE's shortcut service has them (atom/keys.py)
        from atom import keys
        sys.exit(keys.cli(args[1:]))
    elif arg == "welcome":          # the first steps after an install (atom/welcome.py)
        from atom import welcome
        sys.exit(welcome.cli(args[1:]))
    elif arg == "modules":
        from atom import modules
        modules.main(args[1:])
    elif arg == "update":
        from atom import updater
        updater.main(args[1:])
    elif arg == "release":
        from atom import release
        release.main(args[1:])
    elif arg in ("version", "--version"):
        import atom
        print(f"Atom Desktop {atom.__version__}")
    elif arg in ("next", "prev", "random", "restore") or walls.is_image(arg):
        theme.pick(arg, target)
    else:
        sys.exit(no_command(arg))


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except util.Refused as e:
        sys.exit(str(e))
