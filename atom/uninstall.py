"""`rice.py uninstall`: Atom goes and KDE's desktop comes back, from the record of what Atom changed (atom/changes.py).

It says what it will do and asks first; --dry-run only says it, file by file; --yes doesn't ask; --purge also deletes
what is yours of Atom (settings, saved looks, materials, modules) and its caches. In this order (NAMES), each step
fine to do again, so a run that stopped halfway goes on when it's started again:

  games      Steam's launch options of the games handed to Game Keeper
  modules    what they put in other programs' files (their `uninstall` hook, else `disable`)
  services   TV focus and the battery saver off, Atom's units stopped, the ones it masked back
  windows    KWin lets go of Atom's effects and scripts
  shortcuts  Atom's go, KDE's clipboard list has its key again
  settings   KDE's settings as they were. One that isn't what Atom wrote last was changed by somebody since: it stays,
             and is named at the end. On a copy older than the record they go back to KDE's own (changes.adopt())
  taskbar    Atom's bars and widgets out of Plasma's layout, KDE's panel back as it was (else Plasma's standard one)
  files      what Atom wrote, built and linked. A file that was changed since stays, and is named

From the windows to the files Plasma's shell is stopped: it would write its layout over the one put back. Outside the
home Atom only ever put something with your password, so that's yours to undo: by_hand() has the commands. Wallpapers
and pictures are never touched. This copy of Atom goes last, when it's a release nobody changed."""
import contextlib
import os
import re
import shlex
import shutil
import sys
import time
from pathlib import Path

from . import apps, bar, changes, first, install, kde, kwin, modules, panel, updater, util, vscode, welcome
from .util import HOME, ROOT, STATE

CONFIG = HOME / ".config"
SHELL_UNIT = "plasma-plasmashell.service"
LAYOUT, VIEWS = CONFIG / "plasma-org.kde.plasma.desktop-appletsrc", CONFIG / "plasmashellrc"
KEYS = CONFIG / "kglobalshortcutsrc"
OWN_WIDGETS = "com.viviatech."
# where links into Atom's folder (and into your modules' folders) are
LINKED = [".local/share/plasma/plasmoids", ".local/share/plasma/look-and-feel", ".local/share/plasma/wallpapers", ".local/share/kwin/scripts", ".local/share/kwin/effects",
          ".local/lib/qt6/qml", ".local/lib/atom/shims", ".local/bin", ".config/systemd/user", ".config/systemd/user/*.wants"]
# what has a name only Atom uses
MADE = [".local/share/color-schemes/Rice[AB].colors", ".local/share/konsole/Rice-??????.profile", ".local/share/konsole/Rice-??????.colorscheme",
        ".local/share/konsole/rice-tabs.css", ".local/share/plasma/desktoptheme/Rice", ".local/share/plasma/desktoptheme/Rice-Light",
        ".local/share/plasma/layout-templates/" + bar.TEMPLATE_ID, ".local/share/icons/Papirus-Rice", ".local/share/union/styles/atom",
        ".local/share/atom-plasma", ".local/share/applications/org.viviatech.atom-pad-im.desktop", ".local/lib/qt6/qml/Atom",
        ".local/lib/qt6/plugins/kwin/effects/plugins/atom_glass.so", ".local/bin/atom-settings", ".local/bin/atom-pad-im",
        ".config/alacritty/plasma-rice.toml", ".config/btop/themes/rice.theme"]
# what may also be somebody's own: Atom's when it has these words in it (and the record doesn't know it)
MARKED = {".config/starship.toml": changes.OURS, ".config/zsh/rice-colors.zsh": changes.OURS, ".config/fastfetch/config.jsonc": changes.OURS,
          ".config/MangoHud/MangoHud.conf": changes.OURS, ".config/systemd/user/plasma-*.service.d/*.conf": "# Atom ",
          ".config/plasma-workspace/env/atom-shims.sh": "X-AtomPlasma", ".local/share/applications/*.desktop": "X-AtomPlasma=true",
          ".local/share/kio/servicemenus/rice.desktop": "X-AtomPlasma=true",
          ".config/systemd/user/" + install.GAMEKEEPER_PATH_UNIT: "Game Keeper"}
# folders that stay when they're left empty
KEEP = {HOME, CONFIG, HOME / ".local", *(HOME / ".local" / d for d in ("share", "bin", "lib", "state"))}
PURGE = [util.CONFIG, STATE, util.CACHE]


class Stop(Exception):
    """Nothing can be undone yet: why, and what to do."""


def some(names, most=4):
    names = list(names)
    return ", ".join(names[:most]) + (f" and {len(names) - most} more" if len(names) > most else "")


def ours(target):
    """Does a link that points there point into Atom (this copy, ~/.config/plasma-rice, your modules)?"""
    t = Path(os.path.normpath(target))
    return any(t.is_relative_to(p) for d in (ROOT, install.CANONICAL, modules.USER_DIR) for p in (d, d.resolve()))


def links():
    """{link: target} of the links Atom made."""
    out = {}
    for d in LINKED:
        for f in sorted(x for top in HOME.glob(d) for x in top.iterdir()):
            if f.is_symlink() and ours(f.parent / os.readlink(f)):
                out[f] = os.readlink(f)
    return out


def _on_bus(name):
    try:
        import dbus
        return bool(dbus.SessionBus().name_has_owner(name))
    except Exception:       # (no session bus at all, e.g. a login on another terminal)
        return False


class Undo:
    """One run: `dry` only finds out what there is to do. `left`: what stays, in words."""

    def __init__(self, dry=False, purge=False):
        self.dry, self.purge, self.left, self.removed = dry, purge, [], set()
        self.rec = changes.whole()
        self.links = links()
        self.widgets = {f.name for f in self.links if f.parent.name == "plasmoids"}
        # the shortcuts of Atom's launchers and of modules' (KDE names them after their .desktop file)
        self.launchers = {f.name for f in install.APPS.glob("*.desktop") if "X-AtomPlasma=true" in util.text(f)} \
            | {f"{i}.desktop" for i in install.LAUNCHERS}
        self.launchers.discard("systemsettings.desktop")
        self.kwin = _on_bus("org.kde.KWin")

    def write(self, file, text):
        if self.dry:
            return
        if text.strip():
            util.write_if_changed(file, text)
        else:
            self.remove(file)

    def remove(self, path):
        """This file, link or folder goes, and the folders that leaves empty. Returns its name."""
        self.removed.add(path)
        if not self.dry:
            if path.is_dir() and not path.is_symlink():
                shutil.rmtree(path)
            else:
                path.unlink(missing_ok=True)
            for d in path.parents:
                if d in KEEP or not d.is_relative_to(HOME):
                    break
                try:
                    d.rmdir()
                except OSError:
                    break
        return changes.short(path)


# ---------------------------------------------------------------- games, modules, services
def _adopted():
    from .gamekeeper import paths
    return paths.load_state().get("adopted") or {}


def ready():
    """Stop when something has to be closed first."""
    from .gamekeeper import steam
    if util.run("systemctl", "--user", "is-active", updater.UNIT + ".service", quiet=True).stdout.strip() in ("active", "activating"):
        raise Stop("Atom is updating right now. Wait until that's done, then do this again.")
    if _adopted() and steam.steam_running():
        raise Stop("Close Steam first, then do this again: some games start through Atom's Game Keeper, and Steam only takes "
                   "their own launch options back while it's closed.")


def games(u):
    from .gamekeeper import check, cli, paths, steam
    done = []
    for appid in list(_adopted()):
        done.append(f"{steam.app_name(appid)}: its launch options as they were")
        if not u.dry:
            with contextlib.redirect_stdout(None):
                cli.unadopt(appid)
    had = util.text(paths.ENV_FILE)
    if had and (text := check.env_file_text(had, on=False)) != had:
        done.append(changes.short(paths.ENV_FILE))
        u.write(paths.ENV_FILE, text)
    return done


def module_hooks(u):
    done = []
    for m in modules.discover():
        if not m["setup"]:
            continue
        if "uninstall" in m["lifecycle"]:
            r = modules._run_setup(m, "uninstall", *["--dry"] * u.dry, *["--purge"] * u.purge)
            said = modules._parse_json_stdout(r)
            if isinstance(said, dict):
                done += [str(x) for x in said.get("done") or []]
                u.left += [str(x) for x in said.get("blocked") or []]
                u.removed |= {Path(x) for x in said.get("rewritten") or []}
                continue
        elif "disable" in m["lifecycle"] and modules.is_enabled(m["id"]):
            done.append(f"{m['name']}: switched off")
            if u.dry:
                continue
            r = modules._run_setup(m, "disable")
        else:
            continue
        if r.returncode or "uninstall" in m["lifecycle"]:
            u.left.append(f"what {m['name']} put in other programs' files ({modules.why(r)})")
    return done


def services(u):
    done = []
    for name, key, what in (("tv-focus", "active", "TV focus"), ("battery-saver", "on", "the battery saver")):
        if (util.load_json(STATE / f"{name}.json") or {}).get(key):
            done.append(f"{what} off")
            if not u.dry:
                util.run(sys.executable, str(ROOT / "bin" / f"{name}.py"), "off", timeout=60)
    units = sorted({f.name for f in u.links if f.suffix in (".service", ".timer", ".path")})
    if (install.UNITS / install.GAMEKEEPER_PATH_UNIT).exists():
        units.append(install.GAMEKEEPER_PATH_UNIT)
    masked = [n for n in u.rec["units"] if (install.UNITS / n).is_symlink() and os.readlink(install.UNITS / n) == "/dev/null"]
    if not u.dry:
        for n in units:         # (one by one: a unit that's gone already must not keep the others)
            util.run("systemctl", "--user", "disable", "--now", n, quiet=True)
        for n in masked:
            util.run("systemctl", "--user", "unmask", n, quiet=True)
            if (install.UNITS / n).is_symlink():
                (install.UNITS / n).unlink()
    names = {"plasma-krunner.service": "KRunner"}
    return done + units + [f"{names.get(n, n)} may start again" for n in masked]


# ---------------------------------------------------------------- KWin and the shortcuts
def windows(u):
    """Effects and scripts at once (their settings follow in settings()): the ones Atom switched on, and the ones it
    switched off that were on by themselves."""
    plugins = u.rec["keys"].get("~/.config/kwinrc", {}).get("Plugins", {})
    names = {k.removesuffix("Enabled"): v for k, v in plugins.items() if k.endswith("Enabled")}
    on = [n for n, (was, now) in names.items() if now == "true" and was != "true"]
    off = [n for n, (was, now) in names.items() if now == "false" and was != "false"]
    if not u.kwin:
        return []
    if not u.dry:
        for n in dict.fromkeys([*on, "atom_glass", *kwin.KWIN_SCRIPTS]):
            util.run("qdbus6", "org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting.unloadScript", n, quiet=True)
            kwin.effects("unloadEffect", n)
        for n in off:
            kwin.effects("loadEffect", n)
        shutil.rmtree(kwin._stage_root(), ignore_errors=True)
    return [f"{n} off" for n in on] + [f"{n} on" for n in off]


def _atoms_shortcut(u, group, key, gone):
    """Is this one Atom's? A launcher's of its own, one of the shell's (qml/Atom/Hotkeys.qml), or an Atom widget's."""
    return group[:1] == ("services",) and group[-1] in u.launchers or group == ("atom_desktop",) \
        or group == ("plasmashell",) and (m := re.fullmatch(r"activate widget (\d+)", key)) is not None and m[1] in gone


def shortcuts(u):
    """In the running session (KWin has them in memory); the file follows in settings()."""
    gone = atom_widgets(u)[1]
    found = [(g, k, v) for g, ks in kde.kde_read(KEYS).items() for k, v in ks.items() if _atoms_shortcut(u, g, k, gone)]
    was = u.rec["keys"].get("~/.config/kglobalshortcutsrc", {}).get("plasmashell", {}).get(bar.CLIPBOARD[1])
    if u.kwin and not u.dry:
        import dbus
        accel = bar._accel()
        for g, k, _ in found:
            with contextlib.suppress(dbus.DBusException):
                accel.unregister(g[-1], k)
        if was and was[0]:
            with contextlib.suppress(dbus.DBusException):
                if not [c for c in accel.shortcutKeys(bar.CLIPBOARD) if any(c[0])]:
                    accel.setForeignShortcutKeys(bar.CLIPBOARD, bar._keys(bar.META + ord("V")))
        time.sleep(1.5)         # (KWin writes the file a moment later)
    return [v.split(",")[0] + (f" ({g[-1].removesuffix('.desktop')})" if g[0] == "services" else "") for g, k, v in found if v.split(",")[0] != "none" and k != "_k_friendly_name"] \
        + (["Meta+V is KDE's clipboard list again"] if was else [])


# ---------------------------------------------------------------- KDE's settings
def _atoms_value(v):
    return v is not None and (changes._is_rice(v) or v == "Papirus-Rice")


def put_back(name, groups, now):
    """What to write in one of KDE's files: {group: {key: the raw value from before, or None}}, and the keys somebody
    changed since. `groups`: the record's; `now`: the file (kde.kde_read()). A colour scheme goes or stays as one."""
    back, theirs = {}, []
    scheme = now.get(("General",), {}).get("ColorScheme")
    for g, ks in groups.items():
        g = changes.groups_of(g)
        for k, (was, wrote) in ks.items():
            cur = now.get(g, {}).get(k)
            if _atoms_value(was):       # (on record from one of Atom's own)
                was = None
            if cur == was:
                continue
            if name == "~/.config/kdeglobals" and (changes._scheme_keys(g, k, cur) or k == "ColorSchemeHash"):
                mine = scheme is None or _atoms_value(scheme)
                if not mine:
                    continue            # (it came with the scheme they picked, which is named)
            else:                       # (Konsole writes its windows' state itself, over and over)
                mine = cur == wrote or _atoms_value(cur) or (name.endswith("/konsolestaterc") and k == "State")
            if mine:
                back.setdefault(g, {})[k] = was
            else:
                theirs.append(k)
    return back, theirs


def settings(u):
    done, told, gone = [], {}, atom_widgets(u)[1]
    files = dict(u.rec["keys"])
    files.setdefault(changes.short(KEYS), {})
    for name, groups in files.items():
        file = changes.full(name)
        now = kde.kde_read(file)
        back, theirs = put_back(name, groups, now)
        words = lambda g, k: g[-1] if k == "_launch" else k      # noqa: E731 (a shortcut is its launcher's)
        if file == KEYS:
            for g, ks in now.items():
                for k in ks:
                    if _atoms_shortcut(u, g, k, gone):
                        back.setdefault(g, {})[k] = None
                        theirs = [t for t in theirs if g[0] != "services" or t != "_launch"]
        if back:
            done.append(f"{name}: {some([words(g, k) for g, ks in back.items() for k in ks])}")
            u.write(file, kde.edit_text(util.text(file), back))
            told[file] = back
        if theirs:
            u.left.append(f"{name}: {some(theirs)} (changed since)")
    # (KDE's own copies of the look-and-feel package's defaults, and where Klassy notes which one it saw)
    package = CONFIG / "kdedefaults/package"
    for name, was in {changes.short(package): None, **u.rec["texts"]}.items():
        file = changes.full(name)
        if _atoms_value(util.text(file).strip()):
            done.append(name)
            u.write(file, "" if was is None or _atoms_value(was.strip()) else was)
    for file in [*sorted((CONFIG / "kdedefaults").glob("*rc")), CONFIG / "kdedefaults/kdeglobals", CONFIG / "klassy/klassyrc"]:
        back = {g: hit for g, ks in kde.kde_read(file).items() if (hit := {k: None for k, v in ks.items() if _atoms_value(v)})}
        if back:
            done.append(changes.short(file))
            u.write(file, kde.edit_text(util.text(file), back))
    if not u.dry:
        (STATE / "darkly-fills.json").unlink(missing_ok=True)
        tell(told)
    return done


def tell(files):
    """Running programs hear that KDE's settings changed ({file: {group: keys}}), as KDE's own pages tell them."""
    try:
        import dbus
        import dbus.lowlevel
        bus = dbus.SessionBus()
        for file, groups in files.items():
            m = dbus.lowlevel.SignalMessage("/" + str(file.relative_to(CONFIG)) if file.is_relative_to(CONFIG) else "/" + file.name,
                                            "org.kde.kconfig.notify", "ConfigChanged")
            m.append({"\x1d".join(g): [dbus.ByteArray(k.encode()) for k in ks] for g, ks in groups.items()}, signature="a{saay}")
            bus.send_message(m)
        for path, iface, member, *args in (("/KGlobalSettings", "org.kde.KGlobalSettings", "notifyChange", 0, 0),
                                           ("/KGlobalSettings", "org.kde.KGlobalSettings", "notifyChange", 2, 0),
                                           *(("/KIconLoader", "org.kde.KIconLoader", "iconChanged", i) for i in range(6))):
            m = dbus.lowlevel.SignalMessage(path, iface, member)
            m.append(*args, signature="i" * len(args))
            bus.send_message(m)
        bus.flush()
    except Exception as e:      # (no session: they read the files when they start)
        util.log("uninstall: running programs weren't told (%s)", e)
    if _on_bus("org.kde.KWin"):
        util.run("qdbus6", "org.kde.KWin", "/KWin", "org.kde.KWin.reconfigure", quiet=True)


# ---------------------------------------------------------------- the taskbar
def _items(groups):
    """{(..., "Containments" or "Applets", id): plugin} of a layout, at any depth."""
    out = {}
    for g, ks in groups.items():
        if len(g) % 2 == 0 and all(x in ("Containments", "Applets") for x in g[::2]):
            out[g] = ks.get("plugin", "")
    return out


def _under(g, tops):
    return any(g[:len(t)] == t for t in tops)


def standard_panel():
    """The widgets of the panel Plasma makes for a new user, from its own template."""
    for d in bar._data_dirs():
        js = util.text(d / "plasma/layout-templates/org.kde.plasma.desktop.defaultPanel/contents/layout.js")
        if found := re.findall(r'^panel\.addWidget\("([\w.]+)"\)', js, re.M):
            return found
    return [f"org.kde.plasma.{w}" for w in ("kickoff", "pager", "icontasks", "marginsseparator", "systemtray", "digitalclock", "showdesktop")]


def without_atom(layout, views, panels, widgets, standard):
    """Plasma's layout and its panels' windows (kde.kde_read() of the two files) without Atom's bars and widgets
    (`widgets`: plugins that go besides com.viviatech.*), and KDE's `panels` (the record's) back on the screens that have
    none; a `standard` one (plugins) when that leaves no panel at all. Returns (layout, views, what came back, in words)."""
    gone = [g for g, plugin in _items(layout).items() if plugin.startswith(OWN_WIDGETS) or plugin in widgets]
    ids = {g[-1] for g in gone}
    pins = next((ks["launchers"] for g, ks in layout.items() if _under(g, gone) and ks.get("launchers")
                 and layout.get(g[:4], {}).get("plugin") == panel.TASKS), None)
    layout = {g: dict(ks) for g, ks in layout.items() if not _under(g, gone)}
    bars = {f"Panel {g[1]}" for g in gone if len(g) == 2}
    views = {g: ks for g, ks in views.items() if not (g[0] == "PlasmaViews" and len(g) > 1 and g[1] in bars)}
    for ks in layout.values():
        if "AppletOrder" in ks:
            ks["AppletOrder"] = ";".join(i for i in ks["AppletOrder"].split(";") if i not in ids)
    said = []

    def numbers(groups):
        return {int(g[-1]) for g in _items(groups)}

    def panels_now():
        return [ks for g, ks in layout.items() if len(g) == 2 and g[0] == "Containments" and ks.get("plugin") == "org.kde.panel"]
    for screen, was in sorted(panels.items()):
        groups = {changes.groups_of(g): dict(ks) for g, ks in was["groups"].items()}
        top = groups.get(("Containments", str(was["id"])))
        if not top or any((p.get("lastScreen"), p.get("location")) == (top.get("lastScreen"), top.get("location")) for p in panels_now()):
            continue
        new = {}
        if numbers(groups) & numbers(layout):
            start = max(numbers(groups) | numbers(layout)) + 1
            new = {str(n): str(start + i) for i, n in enumerate(sorted(numbers(groups)))}
        for g, ks in groups.items():
            ks.pop("SystrayContainmentId", None)        # (its containment went with the panel: the tray makes another)
            if "AppletOrder" in ks:
                ks["AppletOrder"] = ";".join(new.get(i, i) for i in ks["AppletOrder"].split(";"))
            layout[tuple(new.get(x, x) if i % 2 and g[i - 1] in ("Containments", "Applets") else x for i, x in enumerate(g))] = ks
        for g, ks in was["view"].items():
            g = changes.groups_of(g)
            views[(g[0], f"Panel {new.get(str(was['id']), was['id'])}", *g[2:])] = dict(ks)
        said.append("KDE's panel as it was" + (f" (screen {int(screen) + 1})" if len(panels) > 1 else ""))
    if layout and not panels_now():
        n = max(numbers(layout) | {0}) + 1
        top = ("Containments", str(n))
        layout[top] = {"activityId": "", "formfactor": "2", "immutability": "1", "lastScreen": "0", "location": "4",
                       "plugin": "org.kde.panel", "wallpaperplugin": "org.kde.image"}
        order = {str(n + 1 + i): plugin for i, plugin in enumerate(standard)}
        for i, plugin in order.items():
            layout[(*top, "Applets", i)] = {"immutability": "1", "plugin": plugin}
            if plugin == "org.kde.plasma.icontasks" and pins:
                layout[(*top, "Applets", i, "Configuration", "General")] = {"launchers": pins}
        layout[(*top, "General")] = {"AppletOrder": ";".join(order)}
        views[("PlasmaViews", f"Panel {n}")] = {"floating": "1"}
        views[("PlasmaViews", f"Panel {n}", "Defaults")] = {"thickness": "46"}
        said.append("KDE's standard panel" + (" with your pinned apps" if pins else ""))
    return layout, views, said


def atom_widgets(u):
    """(names, ids) of Atom's bars and widgets in Plasma's layout."""
    found = {g: p for g, p in _items(kde.kde_read(LAYOUT)).items() if p.startswith(OWN_WIDGETS) or p in u.widgets}
    ids = {g[-1] for g in _items(kde.kde_read(LAYOUT)) if _under(g, found)}
    return sorted(set(found.values())), ids


def taskbar(u):
    names, _ = atom_widgets(u)
    layout, views, said = without_atom(kde.kde_read(LAYOUT), kde.kde_read(VIEWS), u.rec["panels"], u.widgets, standard_panel())
    if names or said:
        u.write(LAYOUT, kde.kde_dump(layout))
        u.write(VIEWS, kde.kde_dump(views))
    return said + [f"without {n}" for n in names]


# ---------------------------------------------------------------- files
ZEN_CSS = ("chrome/userChrome.css", "chrome/userContent.css")


def _zen(u):
    """Zen's profiles: Atom's block out of user.js, and what it set out of prefs.js, where Zen keeps it."""
    done = []
    for d in apps.zen_profiles():
        for name in ZEN_CSS:
            if changes.OURS in util.text(d / name) and changes.short(d / name) not in u.rec["files"]:
                done.append(u.remove(d / name))
        lines = util.text(d / "user.js").splitlines()
        if not (apps.ZEN_BEGIN in lines and apps.ZEN_END in lines):
            continue
        i, j = lines.index(apps.ZEN_BEGIN), lines.index(apps.ZEN_END)
        block = {x for x in lines[i + 1:j] if not (".stylesheets" in x and list(d.glob("chrome/*.css")))}
        done.append(f"{changes.short(d / 'user.js')} (Atom's lines)")
        u.write(d / "user.js", "\n".join(lines[:i] + lines[j + 1:]) + "\n")
        prefs = util.text(d / "prefs.js").splitlines(keepends=True)
        if not (d / "lock").is_symlink():       # (while Zen runs it would write them back)
            u.write(d / "prefs.js", "".join(x for x in prefs if x.strip() not in block))
        elif any(x.strip() in block for x in prefs):
            u.left.append("Zen's colours, because it's open: about:config has them (zen.theme.accent-color, "
                          "browser.display.background_color.dark)")
    return done


def files(u):
    done = []
    rec = u.rec["files"]
    for name, was in rec.items():
        f = changes.full(name)
        if not f.exists():
            continue
        text = util.text(f)
        if changes.digest(text) == was or f == apps.DOLPHIN_USER_RC and apps.dolphin_toolbar(text) == apps.dolphin_toolbar(apps.DOLPHIN_TOOLBAR):
            done.append(u.remove(f))
        else:
            u.left.append(f"{name} (changed since)")
    done += _zen(u)
    marked = {f: words for glob, words in MARKED.items() for f in sorted(HOME.glob(glob)) if changes.short(f) not in rec}
    done += [u.remove(f) for f, words in marked.items() if words in util.text(f)]
    if changes.short(apps.DOLPHIN_USER_RC) not in rec and apps.dolphin_toolbar(util.text(apps.DOLPHIN_USER_RC)) == apps.dolphin_toolbar(apps.DOLPHIN_TOOLBAR):
        done.append(u.remove(apps.DOLPHIN_USER_RC))
    for f, _ in u.links.items():
        if u.dry or f.is_symlink():
            done.append(u.remove(f))
    done += [u.remove(f) for glob in MADE for f in sorted(HOME.glob(glob))]
    for name, target in u.rec["links"].items():
        f = changes.full(name)
        if u.dry or not (f.exists() or f.is_symlink()):
            done.append(f"{name}: back to {target}")
            if not u.dry:
                f.parent.mkdir(parents=True, exist_ok=True)
                f.symlink_to(target)
    if vscode._rice_theme_dirs():
        done.append("the VS Code theme")
        if not u.dry:
            if shutil.which("code"):
                util.run("code", "--uninstall-extension", f"{vscode.VSCODE_PKG['publisher']}.{vscode.VSCODE_PKG['name']}", quiet=True)
            for d, _ in vscode._rice_theme_dirs():
                shutil.rmtree(d, ignore_errors=True)
    if not u.dry:
        util.run("systemctl", "--user", "daemon-reload", quiet=True)
    return done


# ---------------------------------------------------------------- what's left for a person
def by_hand(rec, root=Path("/"), aside=()):
    """What's outside the home, or not Atom's to decide: [(command, what it does)]. `aside`: names of the packages of
    Atom's own (its window borders)."""
    there = lambda p: (root / p).exists()    # noqa: E731
    out = []
    from . import boot
    if boot.login_keyboard_state(root) is not None:
        out.append((" && ".join("sudo " + shlex.join(c) for c in boot.login_keyboard_steps(remove=True)), "signing in with a controller"))
    if there("etc/systemd/system/atom-plasma-greeter.path"):
        out.append(("sudo systemctl disable --now atom-plasma-greeter.path && sudo rm -rf /etc/systemd/system/atom-plasma-greeter.path "
                    "/etc/systemd/system/atom-plasma-greeter.service /usr/local/lib/atom-plasma", "the login screen stops following Atom"))
        conf = "/etc/plasmalogin.conf"
        out.append((f"sudo mv {conf}.pre-rice {conf}" if there("etc/plasmalogin.conf.pre-rice") else f"sudo rm {conf}",
                    "the login screen's own settings"))
        out.append(("sudo sh -c 'cd /var/lib/plasmalogin/.config && rm -f kdeglobals plasmarc kcminputrc kwinrc ../wallpapers/rice-login.*; "
                    "for f in *.pre-rice; do [ ! -e \"$f\" ] || mv \"$f\" \"${f%.pre-rice}\"; done'", "its colours and wallpaper"))
    copies = [f"/{p}" for p in ("usr/share/plasma/desktoptheme/Rice", "usr/share/plasma/desktoptheme/Rice-Light", "usr/share/icons/Papirus-Rice")
              if there(p)]
    if copies:
        out.append(("sudo rm -rf " + " ".join(copies), "the copies of Atom's style it used"))
    if there("usr/share/plymouth/themes/rice"):
        rm = "sudo rm -rf /usr/share/plymouth/themes/rice"
        if re.search(r"^Theme=rice$", util.text(root / "etc/plymouth/plymouthd.conf"), re.M):
            theme = next((t for t in ("cachyos", "bgrt", "spinner") if there(f"usr/share/plymouth/themes/{t}")), "text")
            build = "limine-mkinitcpio" if there("usr/bin/limine-mkinitcpio") else "mkinitcpio -P"
            rm = f"sudo plymouth-set-default-theme {theme} && sudo {build} && {rm}"
        out.append((rm, "the boot splash"))
    # (where /boot is root's: did `boot.py limine` ever prepare one?)
    if there("boot/limine-rice.png") if os.access(root / "boot", os.X_OK) else (util.CACHE / "boot/limine-rice.png").exists():
        out.append(("sudo sed -i '/^# Rice Limine theme/,/^# end Rice Limine theme/d' /boot/limine.conf && sudo rm -f /boot/limine-rice.png",
                    "the boot menu in Limine's own colours (/boot/limine.conf.pre-rice has your old ones)"))
    if there("etc/udev/rules.d/70-atom-plasma-rgb.rules"):
        out.append(("sudo rm /etc/udev/rules.d/70-atom-plasma-rgb.rules && sudo udevadm control --reload", "the Razer keyboard's rule"))
    if aside:
        out.append(("sudo pacman -R " + shlex.join(aside), "Atom's window borders"))
    others = [p for p in rec["packages"] if p not in aside]
    if others:
        out.append(("sudo pacman -Rs " + shlex.join(others), "what the installer added (look first: other programs may use them now)"))
    return out


def _atoms_packages():
    if not shutil.which("pacman"):
        return []
    names = [pl["name"] for pl in updater.requirements().get("plugins", [])]
    return [n for n in names if util.run("pacman", "-Q", n, quiet=True).returncode == 0]


def callers(gone=()):
    """["file:line: text"] of your own files that use something of Atom's (`gone`: files that go anyway)."""
    out = []
    for glob in [*install.CALLERS, ".config/alacritty/*.toml"]:
        for f in sorted(set(HOME.glob(glob)) - set(gone)):
            for i, line in enumerate(util.text(f).splitlines(), 1):
                if ("plasma-rice/" in line or "plasma-rice.toml" in line) and not line.lstrip().startswith("#"):
                    out.append(f"{changes.short(f)}:{i}: {line.strip()[:100]}")
    return out


def own_copy():
    """Why this copy of Atom stays, "" when it can go: a release in the installer's place, as it came."""
    if ROOT != install.CANONICAL:
        return "it's a copy you put there yourself"
    if updater.mode() != "managed":
        return "it's a developer copy" if updater.is_checkout() else "it isn't a git checkout"
    why = updater.custom_reasons()
    if new := [x for x in updater.out("status", "--porcelain").splitlines() if x.startswith("??")]:
        why.append(f"{len(new)} new file{'s' * (len(new) > 1)}")
    return ", ".join(why)


# ---------------------------------------------------------------- the run
# (name, step, what it did in words: {n} things, the {first} of them)
NAMES = [("Games", games, "{n} start with their own launch options again"),
         ("Other programs", module_hooks, "what Atom's modules put in their settings is out"),
         ("Services", services, "Atom's background services stopped"),
         ("Windows", windows, "KDE's own effects"),
         ("Shortcuts", shortcuts, "KDE's own, and Atom's keys are free"),
         ("KDE's settings", settings, "as they were, in {n} files"),
         ("Taskbar", taskbar, "{first}"),
         ("Files", files, "{n} of Atom's files and links gone")]


def installed():
    return changes.path().exists() or changes._older_install() or bool(links())


@contextlib.contextmanager
def _shell_stopped(running):
    if first._shell_env() is not None:
        util.run("systemctl", "--user", "stop", SHELL_UNIT)
        if not bar._wait(lambda: first._shell_env() is None, 5):
            util.run("kquitapp6", "plasmashell", quiet=True)
            if not bar._wait(lambda: first._shell_env() is None, 10):
                raise Stop("Plasma's shell doesn't stop, and it would write over its own settings. Log out, log in on a text "
                           "console (Ctrl+Alt+F3) and do this again there.")
    try:
        yield
    finally:
        if running:
            util.run("systemctl", "--user", "reset-failed", SHELL_UNIT, quiet=True)
            util.run("systemctl", "--user", "start", SHELL_UNIT, timeout=120)


def run(u, say=print):
    """Every step. In a dry run: {name: what it would do}."""
    found = {}

    def steps(which):
        for name, step, words in which:
            found[name] = done = step(u)
            if done and not u.dry:
                say(f"  {name}: " + words.format(n=len(done), first=done[0]))
    at = next(i for i, (_, f, _) in enumerate(NAMES) if f is windows)      # (Plasma's shell is stopped from there on)
    if u.dry:
        steps(NAMES)
        return found
    util.hold_lock()
    with changes.edit():        # (an older copy's record is saved before anything goes: a run that goes on needs it)
        pass
    steps(NAMES[:at])
    # (in a session with no shell, one that was stopped halfway left it so: it's started too)
    with _shell_stopped(first._shell_env() is not None or u.kwin):
        steps(NAMES[at:])
    for f in (changes.path(), first.STEPS, STATE / welcome.NAME, bar.REGISTRY):
        f.unlink(missing_ok=True)
    return found


def rest(u, copy_stays):
    """What to know once it's done."""
    out = []
    if u.left:
        out += ["Left as they are:"] + [f"  - {x}" for x in u.left]
    if copy_stays:
        out.append(f"Atom's own folder stays, {changes.short(ROOT)}: {copy_stays}.")
    lines = callers(u.removed)
    if lines:
        out += ["Lines of yours that call Atom (take them out):"] + [f"  {x}" for x in lines]
    cmds = by_hand(u.rec, aside=_atoms_packages())
    if cmds:
        out += ["For you to run, outside your home (they ask for your password):"]
        for cmd, what in cmds:
            out += [f"  # {what}", f"  {cmd}"]
    if not u.purge:
        have = [changes.short(d) for d in PURGE if d.exists()]
        if have:
            out.append("Your settings and saved looks stay, for another time. To delete them: rm -r " + " ".join(have))
    return out


USAGE = "usage: rice.py uninstall [--dry-run] [--purge] [--yes]"


def main(args):
    if set(args) - {"--dry-run", "--purge", "--yes"}:
        print(USAGE)
        return 2
    purge = "--purge" in args
    if not installed():
        print("Atom isn't installed for you: there's nothing to undo.")
        return 0
    plan = Undo(dry=True, purge=purge)
    found, stays = run(plan), own_copy()
    if "--dry-run" in args:
        print("What `rice.py uninstall` would do:")
        for name, done in found.items():
            print("\n".join([f"  {name}:", *(f"    {x}" for x in done)] if done else [f"  {name}: nothing"]))
        for d in PURGE * purge:
            if d.exists():
                print(f"  {changes.short(d)}: deleted, with everything in it")
        print("\n".join(rest(plan, stays)))
        print("(--dry-run: nothing was changed)")
        return 0
    print("This takes Atom Desktop off and puts back what was there before it: "
          + (found["Taskbar"][0] if found["Taskbar"] else "the taskbar stays as it is")
          + ", KDE's settings, shortcuts and window effects.\n"
          "What you changed yourself since stays, and so do your wallpapers and pictures. The screen flickers for a moment.\n"
          "`atom uninstall --dry-run` lists every change without making any.")
    if purge:
        print("It also DELETES your settings, saved looks, materials and modules of Atom, for good: "
              + ", ".join(changes.short(d) for d in PURGE if d.exists()))
    try:
        ready()
        if not ("--yes" in args or first.ask("Take Atom off?")):
            print("Nothing was changed. (No terminal to answer in: --yes.)")
            return 1
        u = Undo(purge=purge)
        run(u, lambda line: print(line, flush=True))
    except Stop as e:
        print(f"This didn't work. {e}")
        return 1
    if ROOT != install.CANONICAL and install.CANONICAL.is_symlink():
        install.CANONICAL.unlink()
    text = "\n".join(rest(u, stays))
    if purge:
        for d in PURGE:
            shutil.rmtree(d, ignore_errors=True)
    if not stays:
        shutil.rmtree(ROOT, ignore_errors=True)
    print("\nAtom is off: this is KDE's own desktop again. Log out and in once, so every open program lets go of it too.")
    if text:
        print(text)
    return 0
