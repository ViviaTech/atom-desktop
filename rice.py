#!/usr/bin/env python3
"""Atom Desktop: set a wallpaper and re-theme the desktop from it.

    atom <image> [--keep]    set a specific image, or a video, which then moves; --keep: a copy goes to your pictures
    atom next|prev           step through the wallpaper collection (settings wallpaper.folder)
    atom random              pick a random one
    atom restore             re-apply the current wallpaper's theme
    atom screens-changed     after screens are plugged in, out or moved (atom-displayd runs it): every screen
                             gets all of Atom (wallpaper, desk, bar, tiling, palette; atom/reconcile.py)
    atom set SETTING VALUE|default
                             any of Atom's settings by its name (strip.look, taskbar.tint, launcher.size ...), checked, applied
                             and undoable; a screen can have its own where --screen names one (without it: every screen)
    atom get [SETTING] [--json]
                             what a setting is, and what it can be; the start of a name (desk): all under it; nothing: all
                             there are. Atom's own list, with what each does: atom/options/table.py
    atom settings patch [JSON]
                             `atom set` for several at once, as a JSON object like settings.json (here or on stdin): only
                             what it names changes, null: as if never chosen (Atom Settings' Apply)
    atom look kde [ID [PART,PART]]
                             KDE's global themes, as JSON with the parts each would change; ID: worn as a look of Atom's, all
                             of it or those parts (wallpaper, colours, icons, pointer, style, frame, sounds)
    atom day [light|dark|toggle]
                             the look of the day or that of the night, now (settings day.*); nothing: which one is on
    atom turns [login]       does what's due of what changes by itself with the hours, and says when to ask again (atom-displayd
                             runs it): the next wallpaper (wallpaper.every), the looks of day and night
    atom sound [MOMENT [SET]]        plays the sound of a moment (login, error, battery ...); nothing: the sets there are
    atom font FILE ...       installs fonts for you
    atom setup               the one-shot settings that don't follow the wallpaper (window chrome, Dolphin,
                             Darkly): run once, and again only to put them back
    atom thumbs              (re)build picker thumbnails
    atom walls               the picker's list: wallpaper file names, one per line (thumbnails built)
    atom material [--screen NAME|all] [PLACE] [NAME]
                             what the surfaces are made of, per screen: Solid, Satin, Aurora, Sanded glass, Blur, Liquid
                             glass or Clear (or one of yours), on a PLACE: taskbar, launcher (and the power page), panels,
                             windows (apps, notifications, the game menu, Atom Settings), keyboard, or everywhere
                             (default). `atom material taskbar blur`. --screen: a connector or display id (default: every
                             screen). No NAME: what each screen wears. Settings <place>.material, by id: solid, satin,
                             aurora, matte (Sanded glass), clear (Blur), liquid, none (Clear); with --id, NAME is one of
                             those; --part PLACE,PLACE: several places at once
    atom material modifier [--screen NAME] PLACE KEY VALUE|auto
                             what a place (one of those, taskbar.docked or the keyboard's keys) adds to its material:
                             readable on|off (keep text readable), tint surface|accent|primary|tertiary|#rrggbb, amount
                             0..1, frost 0..24 (Liquid glass, px), outline 0..1 and material NAME (the keys); PLACE reset;
                             nothing: as they are. Settings <place>.<key>
    atom material mix [--screen NAME] [save NAME PLACE | wear ID PLACE | remove ID]
                             a material and what a place adds to it, kept under a name to wear on any place (without
                             --screen: saved from the main screen, worn on every one); nothing: the ones there are.
                             Settings mixes
    atom material list [--json]      every material there is (* = worn somewhere; yours marked)
    atom material set NAME OPTION VALUE|default      a material's own option (settings materials.<its id>.<option>)
    atom addon               what people made for Atom and you added: taskbar styles, widgets, buttons, clock faces,
                             materials, focus rings, panels, switches ... each a folder with an addon.json (docs/ADDONS.md)
    atom addon check PATH|LINK
                             what one is, what it brings, whether it works, and whether it runs code; nothing changes
    atom addon add PATH|LINK [--yes]
                             says all that, asks, and it's yours: a copy in ~/.config/atom-plasma/addons. PATH: a folder, a
                             .zip or .tar.gz, or a material in one .glsl file. If its files ever change by themselves it's
                             switched off, and asks again
    atom addon update [ID] [--yes]
                             the newest from where it came
    atom addon on|off ID | off --all | remove ID
                             off --all works from a text console, when the desktop won't start; remove: everything of it goes
    atom addon new KIND MAKER.NAME [PATH]
                             a working example to start your own from; see it with: atom addon link PATH
    atom bar [list]          every bar: id, Plasma screen, edge, style (or KDE's panel), its islands
    atom bar style [--bar ID|all] [NAME]
                             an Atom bar's style (or one you added), applied live; a material NAME instead =
                             material --part taskbar NAME (every screen, or --screen S); no NAME lists them
    atom bar layout [--bar ID] [default|FILE]
                             no FILE: an Atom bar's islands as a template (JSON, widget plugin names); default or
                             a template FILE lays it out again (its widgets reused, missing ones added, others
                             kept in its stash: nothing is removed)
    atom bar set [--bar ID|all] KEY=VALUE...
                             Plasma's window settings of Atom bars, through each bar's bridge: location,
                             alignment, lengthMode, offset, length, minimumLength, maximumLength, thickness,
                             hiding, opacity, floating, floatingApplets, screen (a connector), focusShortcut
    atom bar new [--screen NAME] [--edge bottom|top|left|right] [--thickness PX] [--style NAME]
                             a new Atom bar from today's template (default: the main screen's bottom edge)
    atom customize [PLACE [PART...]] [--screen NAME]
                             the desktop taken apart in layers, with everything there is to set of it beside it: at a place (wall,
                             desktop, taskbar, windows, launcher, panels, colours, icons, lock ...) and a part of it (taskbar strip)
    atom open [PANEL]        a panel, as its key or its place in the taskbar would: calendar, control, notifications, clipboard
                             or an add-on's (you.focus/panel); launcher and power too. On the screen in use, or --screen
                             NAME; no PANEL lists them
    atom keys [--json]       Atom's keys that work anywhere (KDE's shortcut service has them): set KEY 'Meta+G' [--take: from
                             whoever has it], clear KEY, reset KEY|--all, run KEY (atom/keys.py)
    atom selector [NAME]     the focus's highlight (launcher pages, Atom Settings): fade (default; lands in place) or
                             glide (travels), or one you added; no
                             NAME lists them (* = in use); settings motion.ring
    atom lockscreen [NAME | depth on|off|auto]
                             the lock screen's face, over the wallpaper and under Plasma's own prompt: monument
                             (default; the time as wide as the screen), still, orbit, one you added, or plasma (Plasma's own picture and clock); no
                             NAME lists them (* = in use). depth: the time behind the wallpaper's foreground (auto:
                             as the desk clock's depth effect); settings lock.face, lock.depth
    atom launcher size F     the launcher's own size, apart from the taskbar's (ui): 1 = each screen's standard
                             size (how big a pixel looks from where you sit); settings launcher.size
    atom launcher style NAME      which launcher opens: simplified (rows under a hero) or atom (the apps as an
                             atom); any folder of the launcher's ui/styles/ with a Stage.qml is a style; settings
                             launcher.style, applied at the next opening
    atom drawer size F       the app drawer's own size (what opens from the edge), apart from the taskbar's: 1 =
                             each screen's standard size; settings strip.size, applied live
    atom drawer [KEY=VALUE...]
                             the app drawer, the open windows along an edge of every screen: edge top|bottom|left|right (where
                             the taskbar has that one it's across from it), show on|off (at rest), look pills|line, height
                             3..16, names, pictures and music on|off (what it shows open), order name|screen|recent, hold MS
                             (how long to push over a fullscreen window); nothing: as it is. settings strip.*
    atom desk                what stands on this screen's desktop, and what else can. (--screen NAME for another one's; the
                             commands below change this screen's too, --screen all every one's)
    atom desk add NAME [at SPOT]
                             one more, by itself on a calm spot or at one: weather, agenda, rings (the machine), a second clock, or one you added (atom addon)
    atom desk remove NAME    not that one any more
    atom desk move NAME SPOT where it stands: auto (a calm spot in each picture) or top, bottom, left, right, middle, a corner
                             ("bottom right"), with how far from there if you like ("bottom right 48 90")
    atom desk size NAME X    how big it is, 1 = as it comes. The rest of what each can be is a setting: atom get desk
    atom desk clock [NAME]   every clock's face: quiet (default; small, on a calm corner), or one of the lock screen's:
                             monument (as wide as the screen), still, orbit, or one you added;
                             no NAME lists them (* = in use). settings desk.clock.face
    atom desk date [auto|short|long|off]
                             the clock's date: auto (default) the full one, short on a portrait screen's
                             stacked clock or where the full one doesn't fit; short ("FRI · 18 DEC") always; long
                             ("FRIDAY · 18 DECEMBER") wherever it fits; off: no date. settings desk.clock.date
    atom desk backing [auto|none|shade|glass]
                             what's behind the clock: auto (default), a soft shade only where the picture under it is too
                             busy or bright to read on. settings desk.clock.back
    atom desk music [on|off]
                             what's playing, on every screen: the card on one of them and a line under the others' clocks
    atom icons [--json | --names | NAME]
                             the icon themes there are (* the one in use), or this one from now on: Papirus-Rice is Atom's
                             coloured set, its folders follow the wallpaper. settings icons.set (atom/icons.py)
    atom bar gpus [busiest|each]
                             the taskbar's GPU rings: busiest (default) one ring for the busiest awake GPU; each:
                             a ring per GPU, a sleeping one's empty and dimmed. settings taskbar.gpus, applied live
    atom pages [--json]      every page of settings there is, KDE's own and Atom's, as the Customize page finds them (atom/pages.py)
    atom walls-index         every wallpaper as the theme engine sees it (mood, hue, the palette it would make), for
                             the Customize page: ~/.cache/rice/walls-index.json, only new or changed files analysed
    atom launcher-data       the launcher's own data (~/.cache/rice/launcher.json): Steam's art for the
                             installed games, when each app was last used and how much (atom/home.py)
    atom check FILE...       can these be wallpapers (format and readable)? names the ones that can't
    atom wallpaper-dir       where the collection is
    atom page                what the Customize page asks for, as one JSON (wallpapers, screens, looks)
    atom screens             JSON list of screens and their wallpapers (for the picker)
    atom install [--dry-run]
                             put every piece where Plasma, KWin and systemd look for it (links into this repo,
                             units, plasmashell's environment, shortcuts); safe to re-run; exits non-zero when a
                             step failed, naming it (atom/install.py)
    atom first-run           the end of a new install: the running desktop becomes Atom's (taskbar, colours from the
                             wallpaper that's there, shortcuts). What's done isn't done again (atom/first.py)
    atom welcome [open]      the first steps after an install, and what a new login still brings (atom/welcome.py)
    atom uninstall [--dry-run] [--purge] [--yes]
                             Atom goes and KDE's own desktop comes back as it was: it says what it will do and asks
                             first; what you changed since stays. --dry-run: every change it would make, making none;
                             --purge: your settings, saved looks and caches of Atom go too (atom/uninstall.py)
    atom doctor              is Atom whole here? the machine's capabilities and modules, the displays, the
                             settings, and every installed piece
    atom builds [tend [--wait] | glass on]
                             Atom's compiled parts after a system update: what each was built for; tend builds again
                             what another KWin or Qt outgrew (displayd runs it at login and when KWin is updated;
                             --wait: once the update is over); glass on: the live glass again, after it kept itself
                             off because KWin crashed three times in a row with it (atom/builds.py)
    atom modules [list [--tier native|optional|user|all]]
                             JSON: every module, whether it's on and its options (modules/README.md)
    atom modules enable|disable|toggle ID, modules mode ID auto|on|off, modules set ID KEY VALUE
                             switch a module, or one of its options; exits non-zero naming what didn't start
    atom version             Atom's version
    atom manager [check|doctor]
                             JSON for Atom Manager (the launcher's settings page): version, updates, the
                             machine, features, credits; check asks the repo's home first (atom/manager.py)
    atom update check|start|channel|rollback ...
                             the updater: releases on your channel (stable, beta, alpha), updating in the
                             background with a backup and a rollback (atom/updater.py has the whole story)
    atom release VERSION [--critical SUMMARY]
                             for maintainers: set the version, date the changelog, commit, tag vVERSION
                             (annotated; --critical marks it a security fix); pushing is yours
    atom ui show             JSON: the UI size settings and every screen's size (standard and effective)
    atom ui set [--auto true|false] [--size F] [--screen X --own F|--own auto]
                             the UI size: automatic (each screen's standard size x the overall size) or one
                             size everywhere; --own sets (or clears) one screen's own size; applied live
    atom tiling toggle|tile|float|status [--screen focused|<output>|<display id>]
                             auto-tiling per screen (Krohnkite; floating unless a screen is set to tile;
                             default screen: the focused window's)
    atom displays [--json|--fix|--ask]
                             the monitors: identity, size, UI size, whether they're arranged soundly (overlaps,
                             gaps); --fix applies the proposed arrangement, --ask offers it in a notification
    atom hdr [status|probe|on|off|toggle] [CONNECTOR...]
                             HDR on HDR-capable displays (kscreen-doctor; also a Control Center tile): status/probe
                             prints JSON (probe refreshes hdr.json); on/off/toggle switches the named displays (or all)
    atom tv-focus [on|off|toggle|status|sync|probe] [--tv ID|CONN|NAME] [--keep-windows] [--rgb]
                             TV focus mode: disable all non-TV displays (saving & restoring the layout and
                             windows) so the TV gets the stage (bin/tv-focus.py; also a Control Center tile)
    atom look save|load|delete <name>        (`preset`, its old name, works too)
                             saved looks: every screen's wallpaper (and the one that drives the
                             theme) under a short name, to switch whole looks at once
    atom look wear [NAME] a look that comes with Atom, on --screen or every screen: the taskbar's style and what every
                             surface is made of; your wallpaper and colours stay. No NAME: the ones there are
    atom look lead [SCREEN]  the screen whose wallpaper colours what isn't one screen's alone (apps, icons, keyboards); none named:
                             which does now. Picking a wallpaper on a screen makes it that one too
    atom look copy [--screen NAME] [--to NAME]
                             copy one screen's whole look (wallpaper, colours, materials, widgets, taskbar look) to every other screen, or to --to NAME
    atom looks               JSON list of the saved looks, with thumbnails (for the picker)
    atom theme show          a screen's mood, its wallpaper's swatches, its accents (its own and those worn) and
                             what was picked by hand, as JSON
    atom theme set [--mood M|auto] [--primary HEX] [--secondary HEX] [--tertiary HEX]
                      [--intensity F]
                             hand-picked colours for a screen (--screen, default focused; or all),
                             re-themed live. They last until a new wallpaper is picked on that
                             screen, unless they're kept (`theme keep on`) or saved (`look save`)
    atom theme reset         back to the wallpaper's own colours
    atom theme keep on|off
                             a screen's hand-picked colours stay with its next wallpaper (default off); settings
                             colours.keep
    atom undo [ID | --only ID | --list]
                             back to how the desk was before the last change of its look (a wallpaper, colours, a
                             material, a size, the launcher, a saved look loaded, replaced or deleted...), all of
                             it; again: the one before. The last twenty are kept: --list names them, ID goes back
                             to before that one, --only ID takes back that change alone (atom/undo.py)
    atom redo                take an undo back

    --screen all|focused|<output>   which screens get the wallpaper (default: focused,
                                    the one KWin reports as active; kglobalaccel caches
                                    a shortcut's Exec line until relogin, so this default
                                    is what plain `atom next` shortcuts get)

Each screen keeps its own wallpaper. The last one picked drives the global theme
(colour scheme, terminals, window borders); each bar's islands and the widgets on
it follow their own screen's wallpaper (palette-<output>.json, read live).
The work is done by the atom package (atom/__init__.py lists its parts); what goes wrong is logged to
~/.local/state/rice/rice.log, and a re-theme that couldn't apply a step exits non-zero naming it.

Writes / applies:
    ~/.local/state/rice/palette.json            global palette (last wallpaper picked)
    ~/.local/state/rice/palette-<output>.json   per-screen palette for the widgets on that bar
    ~/.local/state/rice/desktop-<output>.json   what stands on that screen's desktop, and where (atom/desk)
    ~/.local/share/color-schemes/Rice{A,B}.colors  KDE colour scheme (alternated so
                                                Plasma always sees a "new" scheme)
    ~/.local/share/konsole/Rice-<hash>.*        Konsole scheme + profile, hot-swapped into open sessions
    ~/.config/alacritty/plasma-rice.toml
    templates/*                                 e.g. ~/.config/starship.toml
    kwinrc [Round-Corners]                      gradient window border (primary -> tertiary), per screen
    the icon theme, the look-and-feel's splash palette, VS Code, btop, MangoHud, Zen, fastfetch,
    keyboards on Automatic (rgb.py), the login screen's stage (boot.py)
Settings: ~/.config/atom-plasma/settings.json holds what was chosen; what there is to choose, and what each is until then, is
atom/options/table.py's (`atom get`). A setting's name is its place in the file ("strip.look"), and what one screen has of its
own is under screens.<display id> (`atom displays`). The current-wallpaper symlink is ~/.local/state/rice/wallpaper.
"""
import os
import sys

_LAZY_ATOM = frozenset(("displays", "presets", "screens", "theme", "tiling", "told", "undo", "util", "walls"))


def __getattr__(name):
    if name in _LAZY_ATOM:
        import importlib
        mod = importlib.import_module(f"atom.{name}")
        globals()[name] = mod
        return mod
    raise AttributeError(f"module {__name__!r} has no attribute {name!r}")


def usage():
    """[(its commands, its lines)] of the usage above, in order: "    atom COMMAND ..." and what's under it."""
    import re
    out = []
    for line in __doc__.split("\n    --screen all|focused|")[0].splitlines()[2:]:
        first = re.match(r"    atom ([a-z][a-z|-]*|<image>)", line)
        if first:
            out.append((first[1].split("|"), []))
        out[-1][1].append(line)
    return out


def commands():
    """Every command, as the usage above names them."""
    return list(dict.fromkeys(w for words, _ in usage() for w in words if w[0] != "<"))


# `atom` by itself: what a person wants from it most (test_cli.py: each one there is)
FIRST = (
    ("The wallpaper and what follows it", (("PICTURE", "make a picture the wallpaper"), ("next", "the next one (prev, random too)"), ("undo", "take the last change of the look back"))),
    ("How it looks", (("customize", "everything there is to set of the desktop, on the desktop itself"), ("look wear", "the looks that come with Atom"), ("look save NAME", "keep the desktop as it is now (look load NAME)"),
                      ("material taskbar blur", "what a surface is made of"), ("bar style", "the taskbar's styles"), ("customize taskbar", "arrange it"))),
    ("The machine", (("modules", "Atom's features, on and off"), ("keys", "the keys that work anywhere"), ("open control", "the Control Center (or another panel)"), ("displays", "the screens and how they stand"), ("tv-focus", "only the TV"))),
    ("Looking after it", (("update check", "is there a new Atom?"), ("doctor", "is every piece in place?"), ("uninstall", "KDE's own desktop again"))),
)


def overview():
    from atom import told
    out = ["Atom Desktop, from a terminal. Most of it is also in the launcher and in Settings.", ""]
    for title, rows in FIRST:
        out += [title] + told.table([["  atom " + c, what] for c, what in rows], "   ") + [""]
    return "\n".join(out + ["atom help COMMAND explains one, atom help all everything."])


def help_for(words):
    """`atom help [COMMAND...|all]`"""
    if words[:1] == ["all"]:
        return __doc__
    if not words:
        return overview()
    import re
    want = {"preset": "look", "presets": "looks"}.get(words[0], words[0])
    found = [lines for names, lines in usage() if want in names]
    if not found:
        return no_command(words[0])
    narrow = [ls for ls in found if len(words) > 1 and re.match(rf"    atom {re.escape(want)} \S*\b{re.escape(words[1])}\b", ls[0])]
    return "\n".join(line for ls in narrow or found for line in ls).rstrip()


def no_command(arg):
    """What to say to a command there isn't: the one that was probably meant, else all of them."""
    import difflib
    near = difflib.get_close_matches(arg, commands() + ["help"], 1)
    if near:
        return f"Atom has no command “{arg}”. Did you mean “{near[0]}”?" + ("" if near[0] == "help" else f"   (atom help {near[0]})")
    return f"Atom has no command “{arg}”, and no picture is called that. There are:\n  " + " ".join(commands())


def meant(what, word, there):
    """"No material is called “blurr”. Did you mean “Blur”?", or what there is."""
    import difflib
    near = difflib.get_close_matches(word.lower(), [t.lower() for t in there], 1)
    return f"No {what} is called “{word}”." + (f" Did you mean “{next(t for t in there if t.lower() == near[0])}”?" if near else " There are: " + ", ".join(there))


def customize(at, screen=None, tab=0):
    """`atom customize [PLACE [PART...]]`: the page, opened there (qml/Atom/customize)"""
    from atom import bar, screens
    if screen in (None, "focused", "all"):
        screen = ""
    elif screen not in (there := [s["name"] for s in screens.screens()]):
        sys.exit(meant("screen", screen, there))
    bar.post({"panel": "customize", "screen": screen, "args": {"at": at, "tab": tab}}, "open")


def open_panel(name, screen=None):
    """`atom open [PANEL]`"""
    from atom import bar, keys, told
    there = {t.key: t.name for _, t in keys.panels()} | {"launcher": "Launcher", "power": "Power", "customize": "Customize"}
    if not name:
        print("\n".join(told.table([["  " + k, n] for k, n in there.items()])))
        return
    key = next((k for k, n in there.items() if name.lower() in (k, n.lower())), None)
    if not key:
        sys.exit(meant("panel", name, list(there)))
    bar.post({"panel": key, "screen": "" if screen in (None, "focused", "all") else screen}, "open")


PLACES = ("taskbar", "launcher", "panels", "windows", "keyboard")
FORMER = {"sheets": "panels", "taskbar_docked": "taskbar.docked", "keys": "keyboard.keys"}      # (places by the names they had)


def bar_material(args, screen=None):
    """Is this `rice.py bar style ... NAME` the taskbar material's alias (NAME a material, or --screen given) rather
    than an Atom bar style? Bar styles win a shared name; --bar always means bar styles."""
    if len(args) < 3 or args[:2] != ["bar", "style"] or "--bar" in args:
        return False
    from atom import bar, materials
    return args[-1] not in bar.style_ids() and (screen is not None or bool(materials.find(args[-1])))


def everywhere(ids, ss):
    """The screens `ids` as options.change() takes them: None when they're all there are."""
    return None if ids is None or set(ids) >= {s["id"] for s in ss} else ids


def material_command(cmd, rest, screen=None):
    """atom material list|set, modifier (what a place adds to its material, on `screen` or on every one) and mix (both under a
    name). Returns the exit status (0, or the message to exit with)."""
    import json
    from atom import materials, options, screens, told
    from atom.options.commands import screens_asked
    from atom.options.table import ADDS
    by_id, rest = "--id" in rest, [a for a in rest if a != "--id"]
    mine = lambda name: (None if by_id else materials.find(name)) or name           # (a name as the pages have it, or an id)
    text = lambda path, v: options.find(path).kind.text(v)

    def place(name):
        name = FORMER.get(name, name)
        if name not in ADDS:
            raise ValueError(f"no place {name!r} ({', '.join(ADDS)})")
        return name
    try:
        if cmd == "list":
            cat = materials.catalog()
            worn = materials.worn()
            if rest[:1] == ["--json"] or not told.in_words():
                print(json.dumps([dict(m, worn=[list(w) for w in worn.get(m["key"], [])]) for m in cat], indent=2))
                return 0
            for m in cat:
                w = worn.get(m["key"], [])
                where = ", ".join(f"{part} on {conn}" for conn, part in w)
                print(("* " if w else "  ") + f"{m['key']:<12} {m['name']:<16} {m['ground']:<11}"
                      + (" (yours)" if m["yours"] else "") + (f"  [{where}]" if where else ""))
                for o in m["options"]:
                    print(f"      {o['id']} = {o['value']:g}  ({o['lo']:g}..{o['hi']:g}, default {o['default']:g})")
            return 0
        if cmd == "set":
            if len(rest) != 3:
                return "atom material set NAME OPTION VALUE|default"
            mid = mine(rest[0])
            path = f"materials.{mid}.{rest[1]}"
            options.change({path: None if rest[2] == "default" else options.named(path).kind.parse(rest[2])})
            print(f"{materials.name_of(mid)}: {rest[1]} = {text(path, options.get(path))}")
            return 0
        if cmd == "mix":
            if not rest or rest == ["--json"]:
                found = materials.mixes()
                if rest:
                    print(json.dumps(found, indent=2))
                for m in () if rest else found:
                    print(f"{m['id']:<16} {m['name']:<20} {m['material']:<10} " + "  ".join(f"{k} {v}" for k, v in m["adds"].items()))
                return 0
            ss = screens.screens()
            ids = screens_asked(screen, ss)
            if len(rest) == 3 and rest[0] == "save":
                told.answer(materials.save_mix(rest[1], place(rest[2]), (ids or [materials.main_id(ss)])[0]),
                            lambda m: [f"“{m['name']}” is one of your mixes now. Wear it with: atom material mix wear {m['id']} PLACE"])
                return 0
            if len(rest) == 3 and rest[0] == "wear":
                told.answer(materials.wear_mix(rest[1], place(rest[2]), everywhere(ids, ss)), lambda m: [f"“{m['name']}” on the {rest[2]}"])
                return 0
            if len(rest) == 2 and rest[0] == "remove":
                return 0 if materials.remove_mix(rest[1]) else f"no mix {rest[1]!r}"
            return ("atom material mix [--screen NAME] [--json | save NAME PLACE | wear ID PLACE | remove ID]\n"
                    f"places: {', '.join(PLACES)}, taskbar.docked")
        if cmd == "modifier":
            ids = screens_asked(screen) if screen not in (None, "all") else None
            display = ids[0] if ids else None
            if not rest or rest == ["--json"]:
                found = {p: materials.adds(p, display) for p in ADDS}
                if rest:
                    print(json.dumps(found, indent=2))
                    return 0
                for p, m in found.items():
                    print(f"{p:<16} " + "  ".join(f"{k} {text(f'{p}.{k}', v)}" for k, v in m.items()))
                return 0
            if len(rest) == 3 or len(rest) == 2 and rest[1] == "reset":
                p = place(rest[0])
                if len(rest) == 2:      # (as its material comes; where every screen has something, this one says it doesn't)
                    values = {f"{p}.{k}": options.find(f"{p}.{k}").default if ids else None for k in ADDS[p]}
                else:
                    path, v = f"{p}.{rest[1]}", mine(rest[2]) if rest[1] == "material" else rest[2]
                    opt = options.named(path)
                    values = {path: opt.default if v in ("auto", "default", "none") else opt.kind.parse(v)}
                options.change(values, ids)
                told.answer(materials.adds(p, display), lambda m: [f"{p}: " + "  ".join(f"{k} {text(f'{p}.{k}', v)}" for k, v in m.items())])
                return 0
            return ("atom material modifier [--screen NAME] [--json]\n"
                    "atom material modifier [--screen NAME] PLACE KEY VALUE|auto\n"
                    "atom material modifier [--screen NAME] PLACE reset\n" + "\n".join(f"{p}: {', '.join(ks)}" for p, ks in ADDS.items()))
    except ValueError as e:
        return f"material {cmd}: {e}"
    return 2


def wear_material(arg, rest, given):
    """atom material [--part PLACE,PLACE] [PLACE] [NAME] (`atom bar style NAME` too). Returns the exit status, or what to say."""
    from atom import materials, options, screens
    from atom.options.commands import screens_asked
    parts, words, by_id = PLACES if arg != "bar" else ("taskbar",), [], "--id" in rest
    rest = [a for a in rest if a != "--id"]
    as_places = lambda a: tuple(FORMER.get(x, x) for x in a.lower().split(","))
    while rest:
        a = rest.pop(0)
        if a == "--part" and rest and arg == "material":
            parts = as_places(rest.pop(0))
        elif arg == "material" and not by_id and not words and (a.lower() in ("everywhere", "all") or set(as_places(a)) <= set(PLACES)):
            parts = PLACES if a.lower() in ("everywhere", "all") else as_places(a)
        else:
            words.append(a)
    name = " ".join(words)
    if wrong := [p for p in parts if p not in PLACES]:
        return meant("place", wrong[0], PLACES)
    ss = screens.screens()
    if not name and arg == "material":
        for s in ss:
            m = materials.of(s["id"])
            print(f"{s['name']:<10} " + "  ".join(f"{p} {m[p] if by_id else materials.name_of(m[p])}" for p in parts))
        return 0
    mid = (materials.valid if by_id else materials.find)(name)
    if not mid and len(words) > 1 and materials.find(" ".join(words[1:])):
        return meant("place", words[0], PLACES)
    if not mid:
        return meant("material", name, materials.ids() if by_id else [materials.name_of(m) for m in materials.ids()]) if name else help_for(["material"])
    try:
        ids = everywhere(screens_asked(given, ss), ss)
    except options.Wrong as e:
        return str(e)
    where = "everywhere" if len(parts) == len(PLACES) else "on the " + " and the ".join(p for p in PLACES if p in parts)
    options.change({f"{p}.material": mid for p in parts}, ids, ("the new material", f"{materials.name_of(mid)} {where}"))
    print(mid if by_id else f"{materials.name_of(mid)} {where}" + ("" if ids is None else ", on " + ", ".join(s["name"] for s in ss if s["id"] in ids)))
    return 0


_SHORT_VERBS = frozenset(("selector", "icons", "lockscreen", "launcher", "drawer", "top", "desk", "bar"))
_UNDO_VERBS = frozenset(("look", "bar", "keyboard", "next", "prev", "random"))
_NO_UNDO_VERBS = frozenset((
    "thumbs", "walls", "check", "wallpaper-dir", "page", "walls-index", "launcher-data",
    "addon", "material", "lockscreen", "icons", "pages", "drawer", "top", "set", "get",
    "desk", "launcher", "displays", "hdr", "tv-focus", "first-run", "uninstall", "install",
    "doctor", "builds", "ui", "tiling", "screens", "open", "customize", "looks",
    "screens-changed", "setup", "theme", "undo", "redo", "turns", "day", "sound", "font",
    "settings", "manager", "keys", "welcome", "modules", "update", "release", "version",
    "--version", "selector", "restore",
))


def _may_undo(arg):
    """Could `undo.change([arg, ...])` record a step? Avoids importing atom.undo on read-only commands."""
    if arg in _UNDO_VERBS:
        return True
    if not arg or arg in _NO_UNDO_VERBS:
        return False
    return "/" in arg or "." in arg or os.path.isfile(os.path.expanduser(arg))


def commands_of_one(args):
    """Is this one setting under a shorter name (`atom desk date short`)?"""
    if not args or args[0] not in _SHORT_VERBS:
        return False
    from atom.options import commands as one
    return one.short(args) is not None


TELLS = ("desk", "update", "modules", "addon", "material", "theme", "ui", "screens", "looks", "hdr", "tiling")     # (atom/told.py: words in a terminal, JSON elsewhere)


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
    if arg in ("", "-h", "--help", "help") or args[1:2] in (["--help"], ["-h"]):
        words = [a for a in args if a not in ("-h", "--help", "help")]
        print(help_for(words))
        return
    if arg in TELLS and "--json" in args:
        from atom import told
        told.AS_JSON = True
        args = [a for a in args if a != "--json"]
    from atom import util
    util.STATE.mkdir(parents=True, exist_ok=True)
    if _may_undo(arg):
        from atom import undo
        undo.before(args, target)       # (a change of the look: the desk as it is, to come back to)
    try:
        command(arg, args, target, screen_given)
    except SystemExit as e:
        if e.code and "atom.undo" in sys.modules:
            sys.modules["atom.undo"].settle()
        raise


def command(arg, args, target, screen_given):
    """`rice.py ARGS` (ARG its first word), --screen taken out."""
    if arg == "thumbs":
        from atom import walls
        walls.make_thumbs(walls.walls())
    elif arg == "walls":      # the picker's list (file names, thumbnails built): one list of formats, walls.EXTS
        from atom import walls
        walls.make_thumbs(walls.walls())
        for w in walls.walls():
            print(w.name)
    elif arg == "check":      # servicemenu.sh: can these files be wallpapers? names the ones that can't
        from pathlib import Path
        from atom import walls
        bad = [f"{f}: {why}" for f in args[1:] if (why := walls.unusable(Path(f).expanduser()))]
        if bad:
            sys.exit("\n".join(bad))
    elif arg == "wallpaper-dir":
        from atom import walls
        print(walls.WALLDIR)
    elif arg == "page":
        import json
        from atom import theme
        print(json.dumps(theme.page_more() if args[1:] == ["more"] else theme.page()))
    elif arg == "walls-index":       # every wallpaper's mood, hue and palette (their names on the Customize page)
        from atom import wallindex
        print(wallindex.write())
    elif arg == "launcher-data":     # the launcher's own data: Steam's art for the games, when apps were used
        from atom import home
        print(home.write())
    elif arg == "addon" or arg == "material" and args[1:2] and args[1] in ("add", "check", "remove"):       # what people made (atom/addons)
        from atom.addons import commands as addon
        addon.main(args[1:])
    elif arg == "material" and args[1:2] and args[1] in ("list", "set", "modifier", "mix"):
        sys.exit(material_command(args[1], args[2:], screen_given))
    elif arg == "material" or bar_material(args, screen_given):       # what each screen's surfaces are made of (atom/materials.py)
        sys.exit(wear_material(arg, args[2:] if arg == "bar" else args[1:], screen_given))
    elif arg == "lockscreen" and args[1:2] == ["sync"]:       # Atom's part of Plasma's lock screen, as it is now (atom/lock.py)
        from atom import lock
        lock.main(args[1:])
    elif arg == "icons" and args[1:] == ["--json"]:
        import json
        from atom import theme
        print(json.dumps({"themes": theme.icon_themes()}))
    elif arg == "pages":           # (the Customize page's Find)
        import json
        from atom import pages
        print(json.dumps(pages.pages(), ensure_ascii=False))
    elif arg == "icons" and args[1:] == ["--names"]:
        from atom import icons
        print("\n".join(icons.names()))
    elif arg == "drawer" and all("=" in a for a in args[1:]) or arg == "top" and args[1:2] == ["strip"] and all("=" in a for a in args[2:]):
        from atom import options
        try:
            if said := args[1 + (arg == "top"):]:                # (`atom top strip`: what it was called until 1.0)
                pairs = [a.partition("=")[::2] for a in said]
                options.change({f"strip.{k}": options.named(f"strip.{k}").kind.parse(v) for k, v in pairs})
        except ValueError as e:
            sys.exit(f"app drawer: {e}")
        print("\n".join(f"{o.path.partition('.')[2]} {o.kind.text(options.get(o.path))}" for o in options.TABLE if o.path.startswith("strip.") and o.path != "strip.size"))
    elif arg in ("set", "get") or commands_of_one(args):
        from atom.options import commands as one
        sys.exit(one.run(args, screen_given))
    elif arg == "desk":             # what stands on the desktop (atom/desk)
        from atom.desk import commands as desk
        sys.exit(desk.main(args[1:], screen_given))
    elif arg in ("launcher", "drawer", "top"):
        sys.exit(help_for(["drawer" if arg == "top" else arg]))
    elif arg == "bar":              # Atom bars: list, style, layout, window settings, new (atom/bar.py)
        from atom import bar
        try:
            # (its verbs read --screen themselves: `bar new`, `bar edit`)
            sys.exit(bar.command(args[1:] + (["--screen", screen_given] if screen_given else [])))
        except ValueError as e:
            sys.exit(str(e))
    elif arg == "displays":
        from atom import displays, util
        ds, cfg = displays.probe(), util.settings()
        if "--json" in args:
            import json
            print(json.dumps(displays.summary(ds, cfg)))
        elif "--fix" in args:
            fix = displays.proposal(ds)
            if fix and not displays.apply_fix(fix):
                sys.exit("kscreen-doctor didn't take: " + fix)
            print(fix or "nothing to fix")
        elif "--ask" in args:
            if displays.ask(ds):
                from atom import theme
                theme.screens_changed()
        else:
            print(displays.report(ds, cfg))
    elif arg == "hdr":
        from atom import displays, told
        sub = args[1] if len(args) > 1 else "status"
        targets = args[2:]
        if not targets and screen_given is not None and screen_given != "all":
            if screen_given == "focused":
                from atom import theme
                one = theme.focused_output()
            else:
                one = screen_given
            if one:
                targets = [one]
        if sub == "status":
            told.answer(displays.hdr_state(displays.probe()), told.hdr)
        elif sub == "probe":
            told.answer(displays.write_hdr(), told.hdr)
        elif sub in ("on", "off", "toggle"):
            want = True if sub == "on" else False if sub == "off" else None
            ok, state, err = displays.set_hdr(targets, want)
            told.answer(state, told.hdr)
            if not ok:
                sys.exit(err)
        else:
            sys.exit("atom hdr [status|probe|on|off|toggle] [CONNECTOR...]")
    elif arg == "tv-focus":
        import subprocess
        from atom import util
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
        from atom import theme, told
        sub = args[1] if len(args) > 1 else "show"
        if sub == "show":
            told.answer(theme.ui_info(), told.sizes)
        elif sub == "set":
            theme.ui_set(args, None if target == "focused" and "--own" not in args else target)
        else:
            sys.exit("atom ui show|set ...")
    elif arg == "tiling":
        from atom import tiling, told
        sub = args[1] if len(args) > 1 else "status"
        if sub == "status":
            told.answer(tiling.state(), told.tiling)
        elif sub in ("toggle", "tile", "float"):
            print(tiling.set_mode(target, sub))
        else:
            sys.exit("atom tiling toggle|tile|float|status [--screen X]")
    elif arg == "screens":
        from atom import theme, told
        told.answer(theme.screens_info(), told.screens)
    elif arg == "open":             # (qml/Atom/Shell.qml, as it hears it on the Bus)
        open_panel(args[1] if len(args) > 1 else "", screen_given)
    elif arg == "customize":
        tab = args[args.index("--tab") + 1] if "--tab" in args[:-1] else "0"
        customize([a for i, a in enumerate(args[1:]) if not a.startswith("--") and args[i] != "--tab"], screen_given, int(tab) if tab.isdigit() else 0)
    elif arg == "looks":
        from atom import theme, told
        told.answer(theme.presets_info(), told.looks)
    elif arg == "screens-changed":     # plugged in or out: palettes, bars and borders follow (com.viviatech.desk asks)
        from atom import theme
        theme.screens_changed()
    elif arg == "setup":
        from atom import theme
        theme.setup()
    elif arg == "theme":
        from atom import theme
        theme.theme_command(args[1] if len(args) > 1 else "show", target, args)
    elif arg in ("undo", "redo"):
        from atom import undo
        sys.exit(undo.main(args))
    elif arg == "look":
        sub, name = (args[1:3] + ["", ""])[:2]
        if sub not in ("save", "load", "delete", "wear", "lead", "rename", "kde", "give", "take", "show", "copy"):
            sys.exit("atom look save|load|delete <name>\natom look rename NAME ANOTHER\natom look wear [NAME]\natom look lead [SCREEN]\n"
                     "atom look copy [--screen NAME] [--to NAME]\natom look kde [ID [PART,PART]]\natom look give NAME FILE [--pictures]\natom look take|show FILE")
        if sub == "kde":            # KDE's global themes (atom/kdelooks.py)
            from atom import kdelooks
            kdelooks.main(args[2:])
            return
        if sub in ("give", "take", "show"):
            from atom import lookfile
            lookfile.main(args[1:])
            return
        from atom import presets, screens, theme, undo, util
        if sub == "lead":
            theme.lead(name)
            return
        if sub == "copy":
            rest = list(args[2:])
            to = ""
            if "--to" in rest:
                i = rest.index("--to")
                if i + 1 >= len(rest) or rest[i + 1].startswith("--"):
                    sys.exit("--to takes a screen's name")
                to = rest[i + 1]
                del rest[i:i + 2]
            if rest:
                sys.exit("atom look copy [--screen NAME] [--to NAME]")
            util.hold_lock()
            ss = screens.screens()
            where = screen_given or theme.focused_output() or ""
            src = next((s for s in ss if where in (s["name"], s["id"])), None) if where else next((s for s in ss if s["main"]), ss[0] if ss else None)
            if not src:
                sys.exit(f"no screen {where!r}" if where else "couldn't map the screens (is plasmashell running?)")
            if to:
                dst = [s for s in ss if to in (s["name"], s["id"])]
                if not dst:
                    sys.exit(f"no screen {to!r}")
                targets = [s for s in dst if s["id"] != src["id"]]
            else:
                targets = [s for s in ss if s["id"] != src["id"]]
            if not targets:
                sys.exit("no other screen to copy it to")
            if failed := presets.copy_screen(src, targets, ss, every=not to):
                sys.exit(theme.not_applied(failed))
            if to:
                undo.say(f"Copied look to {targets[0]['label']}")
            print(f"Copied {src['label']}'s look to {', '.join(t['label'] for t in targets)}")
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
            if failed := presets.wear_ready(r, ids, ss):
                sys.exit(theme.not_applied(failed))
            print(r["name"])
            return
        if sub == "save":
            presets.preset_save(name, screens.screens())
        elif sub == "delete":
            presets.preset_delete(name)
        elif sub == "rename":
            print(presets.preset_rename(name, (args[3:] or [""])[0]))
        else:
            theme.pick("", target, preset=name)
    elif arg in ("turns", "day"):       # what changes by itself with the hours (atom/turns.py)
        from atom import turns
        turns.main(args)
    elif arg == "sound":
        from atom import sounds
        if len(args) < 2:
            print("\n".join(f"{i}  {n}" for i, n in sounds.installed().items()))
        elif args[1] == "now" and args[2:]:         # (the shell: it's that moment)
            sounds.moment(*args[2:5])
        elif not sounds.play(args[1], (args[2:] or [None])[0]):
            sys.exit(f"there's no sound for {args[1]!r}")
    elif arg == "font" and len(args) > 1:
        from atom import fonts
        print("\n".join(fonts.add(f) for f in args[1:]))
    elif arg == "settings":     # several at once, as a JSON object
        import json
        from atom import options
        if args[1:2] != ["patch"] or len(args) > 3:
            sys.exit("atom settings patch [JSON]   (a JSON object like settings.json, here or on stdin)")
        try:
            patch = json.loads(args[2]) if len(args) > 2 else json.load(sys.stdin)
        except ValueError as e:
            sys.exit(f"settings patch: not JSON: {e}")
        if not isinstance(patch, dict):
            sys.exit("settings patch: a JSON object, please")
        try:
            _, failed = options.patch(patch)
        except ValueError as e:
            sys.exit(f"nothing was changed: {e}")
        if failed:                  # (saved all the same: Atom Settings tells the two apart)
            from atom import theme
            print(theme.not_applied(failed), file=sys.stderr)
            sys.exit(3)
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
    elif arg in ("next", "prev", "random", "restore"):
        from atom import theme
        theme.pick(arg, target)
    else:
        from atom import walls
        if walls.is_image(arg):
            from atom import theme
            theme.pick(str(walls.keep(arg)) if "--keep" in args else arg, target)
        else:
            sys.exit(no_command(arg))


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except Exception as e:
        if (u := sys.modules.get("atom.util")) and isinstance(e, u.Refused):
            sys.exit(str(e))
        raise
