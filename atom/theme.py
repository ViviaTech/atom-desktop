"""The re-theme: from one wallpaper (and its screen's hand-picked colours) to the whole desktop; picking
wallpapers onto screens; loading themes (presets); the Customize page's data and the hand-picked colours."""
import json
import os
import sys
from pathlib import Path

from . import util
from .util import HOME, ROOT, STATE

_LAZY = frozenset((
    "apps", "changes", "depth", "displays", "icons", "kde", "kwin", "materials", "options",
    "palette", "presets", "screens", "settings_skin", "terminals", "told", "tokens", "undo", "walls",
))


def __getattr__(name):
    import importlib
    if name in _LAZY:
        mod = importlib.import_module(f"{__package__}.{name}")
        globals()[name] = mod
        return mod
    if name in ("subprocess", "time"):
        mod = importlib.import_module(name)
        globals()[name] = mod
        return mod
    raise AttributeError(f"module {__name__!r} has no attribute {name!r}")

COLOURS = {"mood": "colours.mood", "primary": "colours.primary", "secondary": "colours.secondary", "tertiary": "colours.tertiary",
           "intensity": "colours.strength"}         # (what `theme set` calls them)
TEMPLATES = {  # template in ~/.config/plasma-rice/templates -> output; {{name}} = palette colour
    "starship.toml": HOME / ".config/starship.toml",
    "shell.zsh": HOME / ".config/zsh/rice-colors.zsh",     # read by shell/rice.zsh
}
SPLASH_PALETTE = HOME / ".local/share/plasma/look-and-feel/com.viviatech.rice/contents/splash/palette.js"


def fail(msg):
    """Stop before anything changed, and say why where it was asked from (a shortcut or Dolphin has no terminal)."""
    util.notify("Theme not changed", msg, icon="dialog-error")
    sys.exit(f"atom: {msg}")


def focused_output():
    """The output KWin calls active (it follows the pointer)."""
    return util.run("qdbus6", "org.kde.KWin", "/KWin", "org.kde.KWin.activeOutputName").stdout.strip()


# ---------------------------------------------------------------- hand-picked colours
def theme_args(args):
    """--mood/--primary/... from `theme set` as settings ("auto" or "": as the wallpaper has it)."""
    from . import options
    out = {}
    for k, path in COLOURS.items():
        if "--" + k in args:
            v = "".join(args[args.index("--" + k) + 1:][:1])
            try:
                out[path] = None if v in ("auto", "") else options.named(path).kind.parse(v)
            except options.Wrong as e:
                sys.exit(f"--{k} is {e}")
    return out


def theme_show(s, cfg):
    """One screen's colours, for `atom theme show`."""
    from . import options, palette, presets, walls
    img = Path(s["image"]) if s["image"] else None
    if not img or not img.is_file():
        return {"screen": s["name"], "image": ""}
    ov = presets.overrides().get(s["id"], {})
    auto = walls.palette_for(img, cfg)
    cur = walls.palette_for(img, cfg, ov) if ov else auto
    roles = ("primary", "secondary", "tertiary")
    return {"screen": s["name"], "id": s["id"], "image": str(img), "thumb": str(walls.thumb(img)),
            "mood": cur["_mood"], "scheme": cur["_scheme"], "autoMood": auto["_mood"],
            "detected": cur["_analysis"]["mood"], "moods": list(palette.MOODS), "lightUi": options.get("colours.light", cfg=cfg),
            "swatches": cur["_swatches"], "overrides": ov,
            "auto": {r: auto[r] for r in roles}, "current": {r: cur[r] for r in roles},
            "surface": cur["background"], "fg": cur["on_surface"]}


def theme_command(sub, target, args):
    """`rice.py theme show|set|reset|keep [--screen X|all] [--mood M] [--primary HEX] ...`: show prints JSON;
    set/reset change the hand-picked colours and re-theme everything from the wallpapers as they are; keep on|off:
    whether they stay with the next wallpaper."""
    from . import options, screens, told
    if sub not in ("show", "set", "reset", "keep") or sub == "keep" and args[2:] not in (["on"], ["off"]):
        sys.exit("atom theme show|set|reset|keep on|off")
    if sub != "show":
        util.hold_lock()        # before overrides.json is read: a re-theme running now may be writing it
    ss, cfg = screens.screens(), util.settings()
    if not ss:
        sys.exit("couldn't map the screens (is plasmashell running?)")
    asked = target
    if target == "focused":
        target = focused_output() or "all"
    pickd = [s for s in ss if target in ("all", s["name"], s["id"])]
    if not pickd:
        if asked != "focused":      # a name given by hand: a typo must not edit another screen
            sys.exit(f"no screen named {target!r} (have: {', '.join(s['name'] for s in ss)})")
        pickd = ss[:1]              # KWin's active output isn't one of the mapped screens
    if sub == "show":
        told.answer(theme_show(pickd[0], cfg) if target != "all" else [theme_show(s, cfg) for s in ss], told.colours)
        return
    ids = [s["id"] for s in pickd]
    if sub == "keep":
        options.change({"colours.keep": args[2] == "on"}, None if len(ids) == len(ss) else ids)
        return
    _, failed = options.change({path: None for path in COLOURS.values()}, ids, ("the wallpaper's own colours", "")) if sub == "reset" else \
        options.change(theme_args(args), ids)
    if failed:
        sys.exit(not_applied(failed))


def not_applied(failed):
    return f"atom: not applied: {', '.join(failed)} (see {util.LOG_FILE})"


# ---------------------------------------------------------------- the pieces of a re-theme
def render_templates(p):
    """templates/* for this palette ({{name}}, {{name.rgb}}: util.fill)."""
    from . import changes
    for name, out in TEMPLATES.items():
        src = ROOT / "templates" / name
        if src.exists():
            changes.write(out, util.fill(src.read_text(), p, name), ours=(changes.OURS,))


def apply_rgb():
    """Keyboards on Automatic follow the new accents (rgb.py writes only those whose colours changed).
    In the background: a keyboard is no reason to make the theme wait. Only with keyboard_lights on."""
    import subprocess
    from . import caps
    if not caps.feature("keyboard_lights"):
        return
    subprocess.Popen([sys.executable, str(ROOT / "bin/rgb.py"), "apply"], stdout=subprocess.DEVNULL,
                     stderr=subprocess.DEVNULL, start_new_session=True)


def stage_login(p, img):
    """The login screen follows the theme: its wallpaper, colours and Plasma Style are staged for the copier
    that `boot.py login` installs (a system unit; the greeter can't read ~). Skipped until it's installed."""
    from . import caps
    if not caps.feature("login_theme") or not Path("/etc/systemd/system/atom-plasma-greeter.path").exists():
        return
    from . import boot, kde     # numpy and PIL: only imported here, off the path of the quick commands
    boot.stage_greeter(img, kde.STYLE.get(p.get("_scheme"), "Rice"))


def _run_deferred(p, tp, img):
    """Non-visible post-theme work: login-screen staging and the fastfetch terminal logo.
    Logged via util.warn so one broken part never blocks the other."""
    from . import apps
    for name, fn, args in (("login screen", stage_login, (p, img)),
                           ("fastfetch", apps.apply_fastfetch, (apps.worn_by("terminal", tp),))):
        try:
            fn(*args)
        except Exception as e:
            util.warn("%s: %s: %s", name, type(e).__name__, e)


def _deferred_entry(state_dir=None):
    """Serialized background worker draining the latest deferred re-theme job without racing back-to-back switches."""
    global STATE
    if state_dir:
        STATE = Path(state_dir)
        util.STATE = STATE
    pending_path = STATE / "theme-bg-pending.json"
    done_path = STATE / "theme-bg-done"
    with util.locked("theme-bg"):
        while True:
            job = util.load_json(pending_path)
            if not isinstance(job, dict) or not job.get("id"):
                return
            if util.text(done_path).strip() == job["id"]:
                return
            _run_deferred(job["p"], job["tp"], Path(job["img"]) if job.get("img") else None)
            util.write_if_changed(done_path, job["id"] + "\n")


def defer_nonvisible(p, tp, img):
    """Detach login-screen staging and fastfetch logo generation so interactive wallpaper switches don't block
    on them. Set ATOM_SYNC_THEME=1 to run synchronously (e.g. in deterministic tests)."""
    if os.environ.get("ATOM_SYNC_THEME") == "1":
        _run_deferred(p, tp, img)
        return
    import subprocess
    import time
    job = {"id": f"{os.getpid()}-{time.time_ns()}", "p": p, "tp": tp, "img": str(img) if img else ""}
    util.write_if_changed(STATE / "theme-bg-pending.json", json.dumps(job))
    subprocess.Popen(
        [sys.executable, "-c",
         "import sys; sys.path.insert(0, sys.argv[1]); from atom import theme; theme._deferred_entry(sys.argv[2])",
         str(ROOT), str(STATE)],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True,
    )


def write_palettes(p, tp):
    """palette.json (the theme's), Alacritty's colours, the templates and the splash's palette."""
    from . import apps, terminals
    util.write_if_changed(STATE / "palette.json", json.dumps(p, indent=2) + "\n")
    own = apps.worn_by("terminal", tp)
    util.write_if_changed(HOME / ".config/alacritty/plasma-rice.toml", terminals.alacritty(own))
    render_templates(own)
    util.write_if_changed(SPLASH_PALETTE, ".pragma library\n// Written by ~/.config/plasma-rice/rice.py\n"
                          f"var wallpaper = {json.dumps(p.get('_wallpaper', ''))};\n"
                          f"var colors = {json.dumps({k: v for k, v in p.items() if not k.startswith('_')})};\n")


def palettes(ss, img, cfg):
    """The global theme's palette, from `img` with its screen's hand-picked colours, and its dark twin: terminals and apps
    stay dark."""
    from . import presets, walls
    lead_ov = presets.overrides().get(presets.lead_screen(ss), {}) if ss else {}
    p = walls.with_meta(walls.palette_for(img, cfg, lead_ov), img)
    return p, walls.dark_twin(p, img, cfg, lead_ov)


def accent(cfg):
    """What the app icons' folders are coloured by."""
    from . import screens, walls
    return palettes(screens.screens(), Path(walls.pick("restore")), cfg)[1]["primary"]


def icon_themes():
    """The icon themes there are, each with what its card shows (`atom icons --json`)."""
    from . import icons, walls
    return icons.installed(accent(util.settings()) if walls.CURRENT.exists() or walls.walls() else "")


def retheme(ss, img, cfg):
    """Everything from the theme-driving wallpaper `img` (with its screen's hand-picked colours). Each step
    stands alone: one that fails is logged and the others still run. Returns the failed steps."""
    from . import apps, icons, kde, kwin, materials, screens, settings_skin, terminals
    p, tp = palettes(ss, img, cfg)
    steps = [
        # per-screen palettes first: the widgets re-read theirs when the colour scheme changes below
        ("screens", screens.apply_screens, ss, cfg, p),
        ("palettes", write_palettes, p, tp),
        ("Plasma Style", kde.apply_style, p),
        ("colour scheme", kde.apply_scheme, p),
        ("settings skin", settings_skin.apply, p),
        ("window borders", kwin.apply_kwin, p),
        ("Konsole", lambda: terminals.apply_konsole(apps.worn_by("terminal", tp))),
        ("icons", icons.apply, tp["primary"], icons.current(cfg)),
        ("apps", lambda: apps.apply(tp, materials.under_apps(ss, cfg, p), fastfetch=False)),
        ("keyboards", apply_rgb),
        ("background", defer_nonvisible, p, tp, img),
    ]
    failed = []
    for name, fn, *args in steps:
        try:
            fn(*args)
        except Exception as e:
            util.warn("%s: %s: %s", name, type(e).__name__, e)
            failed.append(name)
    return failed


# ---------------------------------------------------------------- picks
def preset_prepare(name, ss):
    """Puts a preset's wallpapers on every screen but the one that drives the theme (presets.plan: the same
    monitor, else by role, else the main screen's) and the look's settings (presets.apply_look) in place, and returns
    (that image, that screen's connector, the preset's name), which pick() then themes from like any other pick.
    A wallpaper that's gone or unusable leaves that screen as it is."""
    from . import lock, presets, screens, walls
    from .options import effects
    p = presets.find_preset(presets.presets(), name)
    if not p:
        sys.exit(f"there's no saved look called “{name}”")
    want = {i: w for i, w in presets.plan(p, ss).items() if not walls.unusable(Path(w["image"]))}
    if not want:
        sys.exit(f"none of {p['name']!r}'s wallpapers can be shown any more")
    by_id = {s["id"]: s for s in ss}
    # the theme's lead screen if it's here, else the screen showing the theme's wallpaper, else the main one
    lead = p.get("lead") if p.get("lead") in want else \
        next((i for i, w in want.items() if w["image"] == p.get("theme")),
             next((s["id"] for s in ss if s["main"] and s["id"] in want), next(iter(want))))
    changes_made = presets.apply_look(p, want)
    changed = {c.option.applies for c in changes_made}
    if kdes := changed & effects.KDES:
        effects.told(kdes, changes_made)
    if "lock" in changed and not lock.on():         # (Plasma's own lock screen: Atom's goes; the re-theme brings Atom's)
        lock.sync()
    try:
        presets.wear_bars(want, ss)
    except Exception as e:                  # (no plasmashell, or it refused: the rest of the look goes on)
        util.warn("the look's taskbars: %s: %s", type(e).__name__, e)
    for i, w in want.items():
        if i != lead and by_id[i]["image"] != w["image"]:
            screens.set_images([by_id[i]], Path(w["image"]))
            by_id[i]["image"] = w["image"]
    if "size" in changed:
        refit(ss)
    return want[lead]["image"], by_id[lead]["name"], p["name"]


def refit(ss):
    """A taskbar size changed: the bars refit (as `rice.py ui set` does), and `ss` carry each screen's UI size as it is
    now, for the re-theme that does the rest."""
    from . import panel, screens
    fresh = screens.screens()
    try:
        panel.ensure_bars(fresh, util.settings())
    except Exception as e:
        util.warn("bars: %s: %s", type(e).__name__, e)
    for s in ss:
        s["ui"] = next((f["ui"] for f in fresh if f["id"] == s["id"]), s["ui"])


def pick(arg, target="focused", preset="", quiet=False):
    """A wallpaper (next | prev | random | restore | a file) on the target screens (all | focused | an
    output), or a theme (preset) loaded, then the whole re-theme. `quiet`: nobody asked for it now, so nothing is said of it.
    Exits non-zero if a step failed."""
    from . import kde, options, presets, screens, tokens, undo, walls
    from .addons import index
    util.hold_lock()
    tokens.write()      # qml/Rice/Tokens.qml, from the design tokens
    options.write_js()          # qml/Atom/options.js, from the settings there are
    index.write_js()            # qml/Rice/things.js, from the addon.json of Atom's own things
    if arg == "restore":        # (at login)
        from .addons import commands, store
        commands.verify()
        store.tidy()
    ss = screens.screens()
    if preset:      # load: the other screens first, then the lead one themes everything like a pick
        arg, target, preset = preset_prepare(preset, ss)
    if target == "focused":
        target = focused_output() or "all"
    chosen = [s for s in ss if target in ("all", s["name"], s["id"])]
    if ss and not chosen:
        sys.exit(f"no screen named {target!r} (have: {', '.join(s['name'] for s in ss)})")

    one = chosen[0] if len(chosen) == 1 else None
    img = walls.pick(arg, cur=Path(one["image"]).resolve() if one and one["image"] else None,
                     taken={Path(s["image"]).resolve() for s in ss if s["image"]},
                     portrait_screen=one["display"]["portrait"] if one else None)
    if why := walls.unusable(img):      # before anything changes: a file the palette can't read would leave a half theme
        fail(f"{img.name} {why}")
    gone = []
    if arg != "restore" and chosen:
        if not preset:      # a new wallpaper: back to its own colours (a loaded preset brings its own)
            ovs = presets.overrides()
            gone = [s["id"] for s in chosen if ovs.get(s["id"]) and not options.get("colours.keep", s["id"])]
            options.put({path: None for path in COLOURS.values()}, gone)
        focused = focused_output()
        lead = one if one else next((s for s in chosen if s["name"] == focused), chosen[0])
        presets.set_lead(lead["id"])
    cfg = util.settings()
    walls.set_current(img)

    if arg != "restore":
        if ss:
            screens.set_images(chosen, img)
            for s in chosen:
                s["image"] = str(img)
        else:   # couldn't map screens: old behaviour, every desktop
            util.run("plasma-apply-wallpaperimage", str(img))
        kde.set_lockscreen(img)

    failed = retheme(ss, img, cfg)
    if arg != "restore" and not quiet:
        where = one["label"] if one and len(ss) > 1 else "all screens" if len(ss) > 1 else ""
        lost = "The colours you picked went with the old one." if gone else ""
        if gone:
            undo.say("New wallpaper. " + lost)
        undo.offer("Theme updated", f"Your look “{preset}”" if preset else " · ".join(filter(None, (img.name, where))) + (f"\n{lost}" if lost else ""),
                   icon=walls.thumb(img))   # not the full image: plasmashell decodes the icon
    if failed:
        sys.exit(not_applied(failed))


def lead(name=""):
    """`atom look lead [SCREEN]`: that screen's wallpaper colours what isn't one screen's alone (apps, icons, keyboards); none named: which
    does now."""
    from . import kde, presets, screens, undo, walls
    ss = screens.screens()
    if not name:
        now = presets.lead_screen(ss)
        print(next((s["name"] for s in ss if s["id"] == now), ""))
        return
    s = next((s for s in ss if name in (s["name"], s["id"])), None)
    if not s:
        sys.exit(f"no screen named {name!r} (have: {', '.join(s['name'] for s in ss)})")
    img = Path(s["image"] or "")
    if why := walls.unusable(img):
        sys.exit(f"{s['label']}'s wallpaper {why}")
    util.hold_lock()
    presets.set_lead(s["id"])
    walls.set_current(img)
    kde.set_lockscreen(img)
    undo.say(f"{s['label']} leads")
    if failed := retheme(ss, img, util.settings()):
        sys.exit(not_applied(failed))


def screens_changed():
    """Screens plugged in, out or rearranged: the whole rice on every screen (atom/reconcile.py), and an odd
    arrangement (overlaps, a screen apart) offered a fix in a notification. That notification waits for an
    answer, so it runs in the background and the rest goes on."""
    import subprocess
    subprocess.Popen([sys.executable, str(ROOT / "rice.py"), "displays", "--ask"], stdout=subprocess.DEVNULL,
                     stderr=subprocess.DEVNULL, start_new_session=True)
    from . import reconcile
    if reconcile.run() is False:
        sys.exit(1)


# ---------------------------------------------------------------- UI size
def ui_info(ds=None, cfg=None):
    """`atom ui show`: the settings and, per screen, its standard and effective size. `own`: a size of its own."""
    from . import displays, options
    cfg = util.settings() if cfg is None else cfg
    ds = displays.probe() if ds is None else ds
    size = options.get("ui.size", cfg=cfg)
    return {"auto": options.get("ui.fit", cfg=cfg), "size": size,
            "screens": [{"name": d.connector, "id": d.id, "label": d.label, "title": d.name,
                         "standard": displays.standard(d), "size": (now := displays.ui_scale(d, cfg)),
                         "own": now if options.own("ui.size", d.id, cfg) is not None else None, "scaleAdvice": displays.scale_advice(d)}
                        for d in ds]}


def ui_set(args, screen=None):
    """`rice.py ui set`: change the UI size settings, then apply them everywhere (palettes, bars, clocks). --own is the size
    itself, as ui_info() has it: the setting is a share of what fits the screen."""
    from . import displays, options
    val = lambda flag: "".join(args[args.index(flag) + 1:][:1])
    failed = []
    try:
        shared = {path: options.named(path).kind.parse(val(flag)) for flag, path in (("--auto", "ui.fit"), ("--size", "ui.size")) if flag in args}
        failed += options.change(shared, keep=True)[1]
        if "--own" in args:
            key = screen or focused_output()
            d = next((d for d in displays.probe() if key in (d.connector, d.id)), None)
            if not d:
                sys.exit(f"no screen {key!r}")
            v = val("--own")
            share = None if v in ("auto", "") else options.named("ui.size").kind.parse(str(float(v) / displays.base(d, util.settings())))
            failed += options.change({"ui.size": share}, [d.id], keep=True)[1]
    except ValueError as e:
        sys.exit(f"ui set: {e}")
    if failed:
        sys.exit(not_applied(failed))


def setup(fonts=True):
    """The one-shot desktop settings that don't follow the wallpaper: window chrome, Dolphin, Darkly, the fonts."""
    from . import apps, kwin
    from .options import kdekeys
    kwin.setup_chrome()
    apps.setup()
    if fonts:
        kdekeys.first_fonts()
    kdekeys.mirror()


# ---------------------------------------------------------------- what the picker shows
def screens_info(ss=None):
    """Screens left to right, for the picker: screens() plus where each one's thumbnail is (page() says which aren't made
    yet), whether it drives the theme, its hand-picked colours and its accent."""
    from . import options, presets, screens, walls
    cfg = util.settings()
    ss = screens.screens(cfg) if ss is None else ss
    lead, ovs = presets.lead_screen(ss), presets.overrides()
    for s in ss:
        s["thumb"] = str(walls.thumb_file(Path(s["image"]))) if s["image"] else ""
        s["lead"] = s["id"] == lead                     # its wallpaper drives the system theme
        s["overrides"] = ovs.get(s["id"], {})           # hand-picked colours
        s["keepColours"] = options.get("colours.keep", s["id"], cfg)  # they stay with the next wallpaper
        s["colours"] = presets.colours(s["name"])
        s["accent"] = s["colours"].get("primary", "")
    return ss


def presets_info(ss=None):
    """The themes, each with its thumbnails and whether it's the one on screen right now. `thumbs` maps the
    screens now (connectors) to what loading it would put there; `layout` is what it was saved on (with each
    saved screen's thumbnail) and `plan` how it maps onto the screens now (same / role / mirror)."""
    from . import options, presets, screens, walls
    ss = screens.screens() if ss is None else ss
    on = presets.current_theme(ss)
    by_id = {s["id"]: s for s in ss}
    out = []
    for p in presets.presets():
        plan = presets.plan(p, ss)
        layout = [dict(e, thumb=str(walls.thumb_file(Path(e["image"]))) if Path(e["image"]).is_file() else "")
                  for e in p.get("layout", [])]
        out.append(dict(p, layout=layout, current=p["name"] == on,
                        coloured=any(v != options.find(path).default for e in layout for path, v in (e.get("set") or {}).items() if path in COLOURS.values()),
                        thumbs={by_id[i]["name"]: str(walls.thumb_file(Path(w["image"])))
                                for i, w in plan.items() if Path(w["image"]).is_file()},
                        plan={by_id[i]["name"]: {"how": w["how"], "from": w["from"]} for i, w in plan.items()}))
    return out


def pictures(ss=None):
    """Every picture the Customize page shows small: what the screens show first, then the saved looks' (those still there), then
    the collection."""
    from . import presets, screens, walls
    ss = screens.screens() if ss is None else ss
    used = [s["image"] for s in ss] + [e.get("image") for p in presets.presets() for e in p.get("layout", [])]
    return list(dict.fromkeys([Path(i) for i in used if i and Path(i).is_file()] + walls.walls()))


def there():
    """{setting: [[value, its name]]} of those that are one of what's installed: the shell can't know."""
    from . import options, turns
    from .options.kinds import Installed
    looks = list(turns.looks().items())
    return {o.path: list(o.kind.of.items()) for o in options.TABLE if isinstance(o.kind, Installed)} | {"day.light": looks, "day.dark": looks}


def page_more():
    """What the page asks for beside that, which takes a moment: the pointers with their pictures, KDE's global themes and what each
    would change, and whether the login screen and the computer's start look like Atom."""
    from . import boot, caps, fonts, kdelooks, pointers
    has = caps.found()
    return {"pointers": pointers.installed(), "kde": kdelooks.there(), "monos": fonts.monos(),
            "greets": boot.follows() | {"can": {"login": bool(has.get("plasma_login")), "start": bool(has.get("limine") and has.get("plymouth"))}}}


def page():
    """What the Customize page asks for (qml/Atom/customize/Commands.qml), in one go, at once: it makes no pictures. `pending` are
    the small ones that aren't there yet: `rice.py walls-index`, which the page starts beside this, makes them (walls.MADE)."""
    from . import bar, depth, deskclock, displays, lock, modules, palette, presets, screens, walls
    from .addons.kinds import KINDS
    from .options import kdekeys
    cfg = util.settings()
    ss = screens.screens(cfg)
    kdekeys.mirror(ss)          # (what KDE's own pages changed since)
    ds = displays.probe()
    issues = displays.check(ds)
    return {"dir": str(walls.WALLDIR),
            "walls": [{"name": w.name, "path": str(w), "thumb": str(walls.thumb_file(w)), "moves": walls.moving.moves(w) is not None} for w in walls.walls()],
            "waiting": walls.waiting(),                 # videos that can't be shown yet
            "pending": [str(walls.thumb_file(i)) for i in pictures(ss) if not walls.has_thumb(i)],
            "screens": screens_info([dict(s) for s in ss]), "presets": presets_info(ss),
            "nameMost": presets.PRESET_LEN, "moods": list(palette.MOODS),
            "ready": presets.READY,                     # the looks that come with Atom
            "bar": bar.page(ss),                        # each screen's taskbar
            "modules": modules.state_list(cfg, tiers=modules.EXTERNAL_TIERS),
            "kinds": {k: {"name": x.name, "icon": x.icon, "own": x.own} for k, x in KINDS.items()},           # what an add-on can bring
            "depth": depth.info(cfg),                   # the depth effect: on or off, what it still has to fetch
            "clock": deskclock.info(cfg), "lock": lock.info(cfg),       # what the clock's faces are drawn with
            "there": there(),
            "arrangement": {"problem": displays.describe(issues, ds)}}
