"""`rice.py install [--dry-run]`: put every piece of the rice where Plasma, KWin and systemd look for it,
from wherever this repo is cloned. Safe to run again (it only changes what differs) and never overwrites
something it didn't make (a file in the way is reported, not replaced).

  links      ~/.config/plasma-rice to the clone (when it's cloned elsewhere: units, widgets and shortcuts call
             that path), plasmoids/*, lnf/*, wallpapers/* and kwin/* into ~/.local/share (symlinks into the repo, so a git pull is
             the update), the user units in systemd/ into ~/.config/systemd/user
  units      enabled by feature/module: the display watcher always; native and optional module units when on
  plasmashell  its drop-in (the widgets read and write the rice's files with XMLHttpRequest)
  kwin       its drop-in (it finds the live glass effect, built per user by pkg/atom-glass/build.sh)
  shortcuts  command launchers (Meta+Alt+N / B / Shift+N: next, previous, random wallpaper; Meta+Shift+W the
             Customize page; Meta+Alt+T tiling; Meta+Esc Game Keeper's game menu)
             and the Dolphin "Atom" menu for images; keys are only bound where nothing is bound yet
  cli        ~/.local/bin/atom linked to bin/atom (with rice.py kept as a backwards-compatible entrypoint);
             ~/.local/bin/gamekeeper to bin/gamekeeper (Steam launch options call it) and Game Keeper's
             path unit (it watches each Steam user's localconfig.vdf)
  modules    optional & user drop-in module plasmoids, QML modules, systemd units and `install` hooks
  templates  Plasma's "Add Panel" entry "Atom Taskbar" (a layout template, atom/bar.py)
  checks     the commands and Python modules the rice needs

What needs root (login screen copier, the Razer udev rule, boot theming) is printed for the user to run (root_steps()).
`rice.py doctor` checks the result.

A step that fails doesn't stop the others, but it's named at the end and `rice.py install` exits non-zero: an update
goes back to the build before it. Not failures, only said: a file of yours in the way ("skipped"), a program missing()
names, and what goes wrong in a module you added yourself. Not tried at all: what this machine has no use for (a module
that's off, a unit whose `unit_needs` it lacks).
"""
import contextlib
import ctypes
import glob
import importlib.util
import os
from pathlib import Path
import re
import shutil

from . import caps, changes, kde, kwin, migrate, modules, util
from .options.kdekeys import first_switcher
from .util import HOME, ROOT

APPS = HOME / ".local/share/applications"
SERVICEMENUS = HOME / ".local/share/kio/servicemenus"
UNITS = HOME / ".config/systemd/user"
DROPIN = UNITS / "plasma-plasmashell.service.d/rice.conf"
KSPLASH_DROPIN = UNITS / "plasma-ksplash.service.d/rice.conf"
KWIN_DROPIN = UNITS / "plasma-kwin_wayland.service.d/atom.conf"
CANONICAL = HOME / ".config/plasma-rice"            # where units, shortcuts and widgets find the rice

NEEDS_CMDS = ["python3", "qdbus6", "kscreen-doctor", "kwriteconfig6", "kreadconfig6", "magick", "notify-send",
              "udevadm", "plasmashell"]
NEEDS_PY = ["PIL", "numpy", "dbus", "gi", "evdev"]

# command launchers: id -> (name, icon, command after the repo path, default keys)
LAUNCHERS = {
    "net.local.rice-wall-next": ("Next wallpaper", "go-next", "rice.py next --screen focused", "Meta+Alt+N"),
    "net.local.rice-wall-prev": ("Previous wallpaper", "go-previous", "rice.py prev --screen focused", "Meta+Alt+B"),
    # (not Meta+Alt+R: Spectacle's screen recording has it by default)
    "net.local.rice-wall-random": ("Random wallpaper", "media-playlist-shuffle", "rice.py random --screen focused",
                                   "Meta+Alt+Shift+N"),
    "net.local.rice-wallpapers": ("Customize, at the wallpaper", "preferences-desktop-wallpaper", "bin/wallpapers.sh", "Meta+Shift+W"),
    "net.local.rice-tiling": ("Toggle auto-tiling", "view-grid", "bin/tiling.sh", "Meta+Alt+T"),
    "net.local.rice-gamemenu": ("Game menu", "input-gamepad", "bin/gamemenu.sh", "Meta+Esc"),      # (Game Keeper's)
}

DROPIN_TEXT = """# Atom Desktop: the rice widgets read their palette files with QML's XMLHttpRequest instead of spawning a
# process per read (qml/Rice/RicePalette.qml), and pass a command's changing arguments in a file
# (qml/Rice/RiceShell.qml exec(), in $XDG_RUNTIME_DIR). The shell's QML (qml/Atom, imported by URI so every
# widget shares one Atom.Shell) and its native part (Atom.Native, built per user) are found through
# QML_IMPORT_PATH.
# QSG_ATLAS_*: Qt gives every window its own texture atlas, as big as the window rounded up to a power of two
# (64 MB for a 4K screen, in video memory and again in RAM), and the shell has many windows. At 512x512 images
# up to 256 px still share it. Apps started from the shell inherit these two; they only matter to Qt Quick.
# MALLOC_ARENA_MAX is for plasmashell alone: Atom.Native takes it (marked by ATOM_MALLOC) back out of the
# environment as soon as it loads (pkg/atom-native/src/lean.cpp), so apps started from the shell don't get it.
[Service]
Environment=QML_XHR_ALLOW_FILE_READ=1
Environment=QML_XHR_ALLOW_FILE_WRITE=1
Environment=QML_IMPORT_PATH=%h/.config/plasma-rice/qml:%h/.local/lib/qt6/qml
Environment=QSG_ATLAS_WIDTH=512
Environment=QSG_ATLAS_HEIGHT=512
Environment=MALLOC_ARENA_MAX=2
Environment=ATOM_MALLOC=1
"""
KSPLASH_DROPIN_TEXT = """# Atom Desktop: KSplash reads this screen's palette and pre-blurred backdrop (_glassFull) with QML's
# XMLHttpRequest instead of falling back to cat subprocesses at login.
[Service]
Environment=QML_XHR_ALLOW_FILE_READ=1
"""
KWIN_DROPIN_TEXT = """# Atom Desktop: KWin finds Atom's live glass (the effect atom_glass, built per user by pkg/atom-glass/build.sh)
# in ~/.local/lib/qt6/plugins/kwin/effects/plugins. QT_PLUGIN_PATH adds to Qt's own plugin folders, it doesn't
# replace them; only KWin and what it starts see it, and nothing else looks in kwin/effects.
[Service]
Environment=QT_PLUGIN_PATH=%h/.local/lib/qt6/plugins
"""
NATIVE = HOME / ".local/lib/qt6/qml/Atom/Native"     # pkg/atom-native/build.sh puts it there
KDE_WIDGETS = HOME / ".local/lib/qt6/qml/Atom/KdeWidgets/libatomkdewidgets.so"     # ...and this, where there's libplasma
GLASS = HOME / ".local/lib/qt6/plugins/kwin/effects/plugins/atom_glass.so"     # pkg/atom-glass/build.sh

# the programs that lived at the repo's root before bin/ (2026-11-15): what may still call them there
MOVED_TO_BIN = ("agenda.py", "apps.py", "battery-saver.py", "boot.py",
                "displayd.py", "kwin-run.py", "rgb.py", "run-argv.py", "servicemenu.sh", "tiling.sh",
                "tokens.py", "wallhaven.py", "wallpapers.sh", "weather.py")
# where a user's own setup may call them (the installer's own files it simply rewrites)
CALLERS = [".zshrc", ".bashrc", ".profile", ".config/fish/config.fish", ".config/autostart/*.desktop",
           ".config/plasma-workspace/env/*.sh",
           ".local/share/applications/*.desktop", ".local/share/kio/servicemenus/*.desktop", ".claude/settings.json"]


def old_paths():
    """[(file, line number, line)] of the user's files that still call a script at the root, not in bin/."""
    pat = re.compile(r"plasma-rice/(" + "|".join(re.escape(n) for n in MOVED_TO_BIN) + r")\b")
    out = []
    for glob in CALLERS:
        for f in sorted(HOME.glob(glob)):
            try:
                lines = f.read_text().splitlines()
            except (OSError, UnicodeDecodeError):
                continue
            out += [(f, i + 1, line.strip()) for i, line in enumerate(lines) if pat.search(line)]
    return out


def build_inputs(pkg):
    """The repo's files that go into pkg/<pkg>'s build: its build.sh, its src/ (the sources name the headers beside
    them) and every file its CMakeLists.txt names, wherever it is: generators, shaders, protocols (a pattern: the files
    it matches now)."""
    here = ROOT / "pkg" / pkg
    text = re.sub(r"#.*", "", (here / "CMakeLists.txt").read_text())
    names = {"CMAKE_CURRENT_SOURCE_DIR": str(here)}
    expand = lambda s: re.sub(r"\$\{(\w+)\}", lambda m: names.get(m[1], m[0]), s)
    for name, value in re.findall(r"\bset\((\w+)\s+([^\s()]+)\)", text):
        names[name] = expand(value)
    found = {here / "CMakeLists.txt", here / "build.sh", *(here / "src").rglob("*")}
    for word in re.findall(r'[^\s()"]+', expand(text)):
        found.update(Path(os.path.normpath(f)) for f in glob.glob(os.path.join(here, word)))
    return sorted(f for f in found if f.is_file())


def _newer_sources(pkg, built):
    at = built.stat().st_mtime
    return any(f.stat().st_mtime > at for f in build_inputs(pkg))


def qt_version():
    """The installed Qt's version ("6.12.1"), or None."""
    try:
        lib = ctypes.CDLL("libQt6Core.so.6")
        lib.qVersion.restype = ctypes.c_char_p
        return lib.qVersion().decode()
    except (OSError, AttributeError):
        return None


def built_for_qt(binary):
    """The Qt minor version ("6.12") a library was built against (Qt stamps it with a symbol of that version), or None."""
    try:
        m = re.search(rb"Qt_(\d+\.\d+)\0", binary.read_bytes())
    except OSError:
        return None
    return m.group(1).decode() if m else None


def _other_qt(binary):
    """Was it built for another Qt minor version than the one here? (Within one, Qt keeps built things working;
    the one private header Atom.Native includes, qplatformnativeinterface.h, only calls through a vtable.)"""
    here, built = qt_version(), built_for_qt(binary)
    return bool(here and built) and here.split(".")[:2] != built.split(".")


def unlinked(lib):
    """Is a library gone that `lib` was built with? (A Plasma update may bring libplasma under another name.)"""
    return "not found" in util.run("ldd", str(lib), quiet=True).stdout


def native_stale():
    """Atom.Native is missing, built for another Qt, or older than its sources (a pull brought new C++: the QML that
    uses it won't load until it's rebuilt); or its part for KDE's widgets lost its libplasma."""
    lib = NATIVE / "libatomnative.so"
    if not (NATIVE / "qmldir").exists() or not lib.exists():
        return True
    return _other_qt(lib) or _newer_sources("atom-native", lib) or (KDE_WIDGETS.exists() and unlinked(KDE_WIDGETS))


def kwin_version():
    """The installed KWin's version ("6.8.4"), or None."""
    r = util.run("kwin_wayland", "--version", quiet=True)
    words = r.stdout.split() if r is not None else []
    return words[1] if len(words) == 2 and words[0] == "kwin" else None


def glass_built_for(so=None):
    """The KWin version an atom_glass.so was built for (KWin's plugin IID carries it, and KWin loads a plugin only
    when it matches its own, patch level included), or None."""
    try:
        m = re.search(rb"org\.kde\.kwin\.EffectPluginFactory([0-9][0-9.]*)", (so or GLASS).read_bytes())
    except OSError:
        return None
    return m.group(1).decode() if m else None


def glass_stale():
    """Atom's live glass effect is missing, built for another KWin (an upgrade: KWin refuses it) or another Qt, or older
    than its sources (the effect's C++, its protocol, or what its shaders are generated from)."""
    if not (ROOT / "pkg/atom-glass/CMakeLists.txt").exists():
        return False
    if not GLASS.exists():
        return True
    kv = kwin_version()
    if kv and glass_built_for() != kv:
        return True
    return _other_qt(GLASS) or _newer_sources("atom-glass", GLASS)


PAD_IM = HOME / ".local/bin/atom-pad-im"
ATOM_BIN = HOME / ".local/bin/atom"
SETTINGS_BIN = HOME / ".local/bin/atom-settings"
# Atom's stand-ins for KDE commands (systemsettings, kcmshell6 -> bin/settings-route), first on the session's PATH
# through SHIM_ENV: Plasma sources it at login, before handing its environment to systemd and D-Bus. A folder of
# their own, not ~/.local/bin: putting all of that first would shadow system commands for every app.
SHIMS = HOME / ".local/lib/atom/shims"
SHIM_TOOLS = ("systemsettings", "kcmshell6")
SHIM_ENV = HOME / ".config/plasma-workspace/env/atom-shims.sh"
SETTINGS_WRAPPER = SHIMS / "systemsettings"
TV_FOCUS_BIN = HOME / ".local/bin/tv-focus"
GAMEKEEPER_BIN = HOME / ".local/bin/gamekeeper"
GAMEKEEPER_PATH_UNIT = "atom-plasma-gamekeeper-steam.path"


def gamekeeper_path_unit():
    """Game Keeper's path unit: Steam rewrites localconfig.vdf when it exits, and launch-option changes queued
    while it ran (`gamekeeper adopt`) go in then. One PathChanged per Steam user; None without Steam."""
    files = sorted(f for d in (".local/share/Steam", ".steam/steam")
                   for f in (HOME / d).glob("userdata/*/config/localconfig.vdf"))
    seen, lines = set(), []
    for f in files:
        real = f.resolve()
        if real not in seen:
            seen.add(real)
            lines.append(f"PathChanged={real}")
    if not lines:
        return None
    return ("# Atom: Game Keeper applies queued launch-option changes once Steam closes (written by rice.py install).\n"
            "[Unit]\nDescription=Game Keeper: apply queued launch-option changes once Steam closes\n\n"
            "[Path]\n" + "\n".join(lines) + "\nUnit=atom-plasma-gamekeeper-pending.service\n\n"
            "[Install]\nWantedBy=default.target\n")


def pad_im_stale():
    """Atom Pad's input method (the controller's keyboard types any character through it) is missing or older
    than its source."""
    src = ROOT / "pkg/atom-pad-im"
    if not PAD_IM.exists():
        return True
    return max(f.stat().st_mtime for f in (src / "atom-pad-im.c", src / "build.sh")) > PAD_IM.stat().st_mtime


def settings_stale():
    """Atom Settings is missing or older than its C++ sources."""
    if not (ROOT / "pkg/atom-settings/CMakeLists.txt").exists():
        return False
    return not SETTINGS_BIN.exists() or _newer_sources("atom-settings", SETTINGS_BIN)


class Plan:
    """The steps of an install: `done` (or, in a dry run, what would be), `blocked` (left as it is: something of yours),
    `failed` (what makes the install fail)."""

    def __init__(self, dry):
        self.dry, self.done, self.blocked, self.failed = dry, [], [], []

    def fail(self, what, why, ours=True):
        """A step that didn't work. `ours`: one of Atom's; otherwise it's a module you added, which is only said (an
        update must not go back because of it)."""
        (self.failed if ours else self.blocked).append(f"{what}: {why}" + ("" if ours else " (a module you added)"))

    def link(self, link, target):
        try:
            if link.resolve(strict=True) == target.resolve():
                return
        except OSError:
            pass
        if link.exists() and not link.is_symlink():
            self.blocked.append(f"{link} is in the way (a real file or folder, not ours)")
            return
        if not self.dry:
            try:
                if link.is_symlink() and "plasma-rice" not in (to := os.readlink(link)) and not to.startswith(str(ROOT)):
                    changes.link(link, to)
                link.parent.mkdir(parents=True, exist_ok=True)
                link.unlink(missing_ok=True)
                link.symlink_to(target)
            except OSError as e:
                return self.fail(f"link {link}", e.strerror or e)
        self.done.append(f"link {link} -> {target}")

    def write(self, path, text, ours_marker=None):
        try:
            cur = path.read_text()
        except OSError:
            cur = None
        except ValueError:          # (not text: not ours)
            cur = ""
        if cur == text:
            return
        marks = (ours_marker,) if isinstance(ours_marker, str) else ours_marker or ()
        if cur is not None and marks and not any(m in cur for m in marks):   # (a tuple: older names count too)
            self.blocked.append(f"{path} exists and isn't ours")
            return
        if not self.dry:
            try:
                changes.wrote(path, text)
                util.write_if_changed(path, text)
            except OSError as e:
                return self.fail(f"write {path}", e.strerror or e)
        self.done.append(f"write {path}")

    def run(self, *cmd, ours=True, timeout=60):
        """Run a command. True when it worked (in a dry run: it would)."""
        if not self.dry:
            r = util.run(*cmd, timeout=timeout)
            if r.returncode:
                self.fail("run " + " ".join(cmd), modules.why(r), ours)
                return False
        self.done.append("run " + " ".join(cmd))
        return True

    def set(self, file, group, key, value):
        """One of KDE's settings, on record (atom/changes.py)."""
        if not self.dry and kde.kde_read(HOME / ".config" / file).get(group, {}).get(key) is None:
            changes.keys(HOME / ".config" / file, {group: {key: (None, kde.raw(value))}})
        self.run("kwriteconfig6", "--file", file, *(x for g in group for x in ("--group", g)), "--key", key, value)

    def build(self, pkg):
        """Run pkg/<pkg>/build.sh (it replaces the installed one only once the new one is built). True when it worked."""
        return self.run(str(ROOT / "pkg" / pkg / "build.sh"), timeout=1200)

    def unlink_stale(self, directory, inside_root):
        if not directory.is_dir():
            return
        roots = {inside_root.resolve()}
        if CANONICAL != ROOT:
            try:
                rel = inside_root.relative_to(ROOT)
                canon = CANONICAL / rel
                roots.add(canon)
                if canon.exists():
                    roots.add(canon.resolve())
            except ValueError:
                pass
        for entry in sorted(directory.iterdir()):
            if not entry.is_symlink() or entry.exists():
                continue
            try:
                raw_target = entry.readlink()
            except OSError:
                continue
            if not raw_target.is_absolute():
                raw_target = entry.parent / raw_target
            norm = Path(os.path.normpath(str(raw_target)))
            parent_resolved = None
            try:
                if norm.parent.exists():
                    parent_resolved = norm.parent.resolve()
            except OSError:
                pass
            if any(r == parent_resolved or r == norm or r in norm.parents for r in roots):
                if not self.dry:
                    try:
                        entry.unlink(missing_ok=True)
                    except OSError as e:
                        self.fail(f"unlink stale {entry}", e.strerror or e)
                        continue
                self.done.append(f"unlink stale {entry}")


def launcher(name, icon, command):
    return ("[Desktop Entry]\nType=Application\n"
            f"Name={name}\nExec={ROOT / command}\nIcon={icon}\nNoDisplay=true\n"
            "X-KDE-GlobalAccel-CommandShortcut=true\nX-AtomPlasma=true\n")


def shims_env():
    """The login script putting SHIMS first on the session's PATH (once, however often it's sourced)."""
    return ("# Atom Desktop (X-AtomPlasma), written by `rice.py install`. Plasma sources this at login, before it hands\n"
            "# its environment to systemd and D-Bus, so KWin, plasmashell, kded and every app they start find Atom's\n"
            "# stand-ins for KDE commands first: systemsettings and kcmshell6 -> bin/settings-route (Atom Settings).\n"
            f'case ":$PATH:" in *":{SHIMS}:"*) ;; *) export PATH="{SHIMS}:$PATH" ;; esac\n')


def shims_on_path(pid=None):
    """Does the running session see the stand-ins? True/False from plasmashell's environment (None: no plasmashell).
    True only when SHIMS comes before every other folder holding systemsettings."""
    if pid is None:
        r = util.run("pgrep", "-x", "plasmashell", quiet=True)
        pids = r.stdout.split() if r is not None and r.returncode == 0 else []
        if not pids:
            return None
        pid = pids[0]
    try:
        env = Path(f"/proc/{pid}/environ").read_bytes().split(b"\0")
    except OSError:
        return None
    path = next((e[5:].decode(errors="replace") for e in env if e.startswith(b"PATH=")), "")
    for d in path.split(":"):
        if d and Path(d) == SHIMS:
            return True
        if d and (Path(d) / "systemsettings").exists():
            return False
    return False


def systemsettings_desktop():
    """User-level desktop entry masking KDE's System Settings with Atom Settings (through the router's shim)."""
    return ("[Desktop Entry]\n"
            "Type=Application\n"
            "Name=Settings\n"
            "GenericName=System Settings\n"
            "Comment=Atom Settings — system and desktop configuration\n"
            f"Exec={SETTINGS_WRAPPER}\n"
            "Icon=preferences-system\n"
            "Categories=Qt;KDE;Settings;\n"
            "SingleMainWindow=true\n"
            "StartupNotify=true\n"
            "OnlyShowIn=KDE;\n"
            "X-KDE-Shortcuts=Tools,Meta+I\n"
            "Actions=kcm-users;kcm-screenlocker;kcm-powerdevilprofilesconfig;kcm-kscreen;\n"
            "X-AtomPlasma=true\n\n"
            "[Desktop Action kcm-users]\n"
            "Name=Users\n"
            "Icon=preferences-desktop-user\n"
            f"Exec={SETTINGS_WRAPPER} kcm_users\n\n"
            "[Desktop Action kcm-screenlocker]\n"
            "Name=Screen Locking\n"
            "Icon=preferences-desktop-user-password\n"
            f"Exec={SETTINGS_WRAPPER} kcm_screenlocker\n\n"
            "[Desktop Action kcm-powerdevilprofilesconfig]\n"
            "Name=Power Management\n"
            "Icon=preferences-system-power-management\n"
            f"Exec={SETTINGS_WRAPPER} kcm_powerdevilprofilesconfig\n\n"
            "[Desktop Action kcm-kscreen]\n"
            "Name=Display Configuration\n"
            "Icon=preferences-desktop-display-randr\n"
            f"Exec={SETTINGS_WRAPPER} kcm_kscreen\n")


def servicemenu():
    menu = ROOT / "bin/servicemenu.sh"
    return ("[Desktop Entry]\nType=Service\nMimeType=image/jpeg;image/png;image/webp;video/mp4;video/webm;video/x-matroska;video/quicktime;\nActions=here;all;add;\n"
            "X-KDE-Submenu=Atom\nIcon=preferences-desktop-wallpaper\nX-AtomPlasma=true\n\n"
            "[Desktop Action here]\nName=Wallpaper for this screen (re-theme)\nIcon=preferences-desktop-wallpaper\n"
            f"Exec={menu} here %f\n\n"
            "[Desktop Action all]\nName=Wallpaper for all screens (re-theme)\nIcon=preferences-desktop-display\n"
            f"Exec={menu} all %f\n\n"
            "[Desktop Action add]\nName=Add to wallpaper collection\nIcon=list-add\n"
            f"Exec={menu} add %F\n")


def missing():
    cmds = [c for c in NEEDS_CMDS if not shutil.which(c)]
    mods = [m for m in NEEDS_PY if importlib.util.find_spec(m) is None]
    return cmds, mods


def root_steps(cfg):
    """What's outside your home, so it's yours to run if you want it: [(command, what for)]."""
    at = f"~/{ROOT.relative_to(HOME)}" if ROOT.is_relative_to(HOME) else ROOT
    out, found = [], caps.found()
    pad = found["plasma_login"] and found["uinput"] and caps.feature("gamekeeper", cfg)
    if caps.feature("login_theme", cfg):
        out.append((f"{at}/bin/boot.py login", "the login screen follows your wallpaper" + (", and a controller can sign in" if pad else "")))
    elif pad:
        out.append((f"{at}/bin/boot.py login-keyboard", "a controller can sign in on the login screen"))
    if caps.feature("boot_theme", cfg):
        out += [(f"{at}/bin/boot.py plymouth", "Atom's boot splash"), (f"{at}/bin/boot.py limine", "Atom's boot menu")]
    if found["razer"]:
        out.append((f"{at}/bin/rgb.py setup", "Atom lights your Razer keyboard"))
    return out


def install(dry=False):
    """Every step (module doc). Returns (the report, the steps that failed)."""
    p = Plan(dry)
    from .addons import commands as addon
    cfg = util.settings()
    # the units and the widgets call ~/.config/plasma-rice/...: a clone kept elsewhere is reached through it
    if ROOT != CANONICAL:
        p.link(CANONICAL, ROOT)
    core_plasmoids = ROOT / "plasmoids"
    qml_user = HOME / ".local/lib/qt6/qml"
    p.unlink_stale(HOME / ".local/share/plasma/plasmoids", core_plasmoids)
    p.unlink_stale(HOME / ".local/share/plasma/plasmoids", ROOT / "modules")
    p.unlink_stale(qml_user, ROOT / "modules")
    p.unlink_stale(UNITS, ROOT / "systemd")
    p.unlink_stale(UNITS, ROOT / "modules")
    for d in sorted(x for x in core_plasmoids.iterdir() if x.is_dir()):
        p.link(HOME / ".local/share/plasma/plasmoids" / d.name, d)
    if not dry and (brought := addon.bring_over())[0] + brought[1]:      # (add-ons in the folders of before)
        p.done += [f"{name} is an add-on now" for name in brought[0]]
        p.blocked += brought[1]
        cfg = util.settings()
    # the modules' widgets, QML modules and systemd units (an added one's: while it's on)
    for a in modules.in_place(cfg):
        for at, to in modules.links(a).items():
            p.link(at, to)
    # Plasma's "Add Panel" menu offers an Atom bar: a layout template, written (it holds today's template), not linked
    from . import bar
    for rel, text in bar.layout_template(cfg).items():
        p.write(bar.TEMPLATES / bar.TEMPLATE_ID / rel, text, ours_marker=bar.CONTAINER)
    core_lnf = ROOT / "lnf"
    p.unlink_stale(HOME / ".local/share/plasma/look-and-feel", core_lnf)
    for d in sorted(x for x in core_lnf.iterdir() if x.is_dir()):
        p.link(HOME / ".local/share/plasma/look-and-feel" / d.name, d)
    wallpapers = ROOT / "wallpapers"          # Atom's part of Plasma's lock screen (atom/lock.py switches it on)
    p.unlink_stale(HOME / ".local/share/plasma/wallpapers", wallpapers)
    for d in sorted(x for x in wallpapers.iterdir() if x.is_dir()):
        p.link(HOME / ".local/share/plasma/wallpapers" / d.name, d)
    for src, link in kwin.packages():         # effects, scripts and window switchers, each where KWin looks for it
        p.link(link, src)
    if first_switcher(dry):
        p.done.append("Atom's window switcher (Alt+Tab)")
        if not dry:
            kwin.reconfigure()
    for f in sorted((ROOT / "systemd").glob("*.service")) + sorted((ROOT / "systemd").glob("*.timer")):
        p.link(UNITS / f.name, f)
    p.write(DROPIN, DROPIN_TEXT, ours_marker=("Atom Desktop", "Atom Plasma"))
    p.write(KSPLASH_DROPIN, KSPLASH_DROPIN_TEXT, ours_marker=("Atom Desktop", "Atom Plasma"))
    p.write(KWIN_DROPIN, KWIN_DROPIN_TEXT, ours_marker="Atom Desktop")
    rebuilt_native = native_stale() and p.build("atom-native")
    if glass_stale():                   # the live glass's KWin effect (loads at the next login)
        p.build("atom-glass")
    if kwin.scripts_need_reload(force=rebuilt_native):
        p.done.append("reload KWin scripts")
        if not dry:
            kwin.start_scripts(reload=True)
    if caps.feature("gamekeeper", cfg) and caps.found().get("uinput") and pad_im_stale():     # (also sets it as KWin's input method, if none is)
        with contextlib.nullcontext() if dry else changes.tracked("kwinrc"):
            p.build("atom-pad-im")
    if settings_stale():                # Atom Settings C++ host
        p.build("atom-settings")
    if (ROOT / "bin/atom").exists():
        p.link(ATOM_BIN, ROOT / "bin/atom")
    if (ROOT / "bin/settings-route").exists():    # every way into KDE's settings opens Atom's (live at the next login)
        for tool in SHIM_TOOLS:
            p.link(SHIMS / tool, ROOT / "bin/settings-route")
        p.write(SHIM_ENV, shims_env(), ours_marker="X-AtomPlasma")
        p.write(APPS / "systemsettings.desktop", systemsettings_desktop(), ours_marker="X-AtomPlasma")
    if (ROOT / "bin/tv-focus.py").exists():
        p.link(TV_FOCUS_BIN, ROOT / "bin/tv-focus.py")
    p.link(GAMEKEEPER_BIN, ROOT / "bin/gamekeeper")
    unit = gamekeeper_path_unit()
    if unit:
        p.write(UNITS / GAMEKEEPER_PATH_UNIT, unit, ours_marker="Game Keeper")
    for i, (name, icon, cmd, _) in LAUNCHERS.items():
        p.write(APPS / f"{i}.desktop", launcher(name, icon, cmd), ours_marker="X-AtomPlasma")
    p.write(SERVICEMENUS / "rice.desktop", servicemenu(), ours_marker="X-AtomPlasma")
    hook_notes, hook_rewritten = modules.run_install_hooks(p, cfg)

    # keys, only where none is bound (kglobalaccel reads them at the next login)
    have = kde.kde_read(HOME / ".config/kglobalshortcutsrc")
    for i, (_, _, _, keys) in LAUNCHERS.items():
        if not have.get(("services", f"{i}.desktop"), {}).get("_launch"):
            p.set("kglobalshortcutsrc", ("services", f"{i}.desktop"), "_launch", keys)

    want = ["atom-plasma-displayd.service", "atom-plasma-power.service"]
    if (ROOT / ".git").exists():
        want.append("atom-plasma-updater.timer")              # Atom Manager's daily look for releases
    for u in modules.module_units(cfg):
        if u not in want:
            want.append(u)
    # KRunner is replaced by the launcher's search (Atom.Native's KRunner holds its place on the bus, so its
    # shortcut and typing on the desktop open the finder): its own daemon must never start
    r = util.run("systemctl", "--user", "is-enabled", "plasma-krunner.service", quiet=True)
    if r.stdout.strip() != "masked":        # (--now stops it, and fails on a unit that doesn't exist)
        if not dry:
            changes.unit("plasma-krunner.service", r.stdout.strip() or "static")
        p.run("systemctl", "--user", "mask", *(["--now"] if r.stdout.strip() != "not-found" else []), "plasma-krunner.service")
    if not dry and (p.done or p.failed):
        p.run("systemctl", "--user", "daemon-reload")
    owner = modules.all_module_units()
    for u in want:
        r = util.run("systemctl", "--user", "is-enabled", u, quiet=True)
        if r.stdout.strip() != "enabled":
            mod = modules.get(owner.get(u))
            p.run("systemctl", "--user", "enable", "--now", u, ours=not mod or mod.own)

    if not dry:                         # (last: the shell that runs until the restart reads them as they were)
        try:
            with util.locked():
                if migrate.names_v7():
                    p.done.append("settings and saved looks in today's names")
        except util.Refused as e:
            p.blocked.append(str(e))
    if not dry and (SERVICEMENUS / "rice.desktop").exists():
        (SERVICEMENUS / "rice.desktop").chmod(0o755)        # Dolphin only runs executable service menus
        (ROOT / "bin/servicemenu.sh").chmod(0o755)
    if not dry and (ROOT / "bin/atom").exists():
        (ROOT / "bin/atom").chmod(0o755)
    if not dry and (ROOT / "bin/settings-route").exists():
        (ROOT / "bin/settings-route").chmod(0o755)
    if not dry and (ROOT / "bin/tv-focus.py").exists():
        (ROOT / "bin/tv-focus.py").chmod(0o755)

    cmds, mods = missing()
    out = [("would " if dry else "") + x for x in p.done] or ["everything was in place"]
    out += [f"skipped: {b}" for b in p.blocked]
    out += hook_notes
    rewritten = {APPS / f"{i}.desktop" for i in LAUNCHERS} | {APPS / "systemsettings.desktop", SERVICEMENUS / "rice.desktop"} | hook_rewritten
    for f, n, line in old_paths():
        if not (dry and f in rewritten):     # (a dry run hasn't rewritten its own files yet)
            out.append(f"still calls a script's old place (it's in bin/ now): {f}:{n}: {line}")
    if cmds or mods:
        out.append("missing: " + ", ".join(cmds + [f"python module {m}" for m in mods]))
    if steps := root_steps(cfg):
        out += ["", "if you want them (these ask for your password):"] + [f"  {cmd:<44} # {what}" for cmd, what in steps]
    if p.failed:
        out += ["", "didn't work (put it right, then run atom install again):"] + [f"  {x}" for x in p.failed]
    else:
        out.append("then: log out and in once (plasmashell's environment, shortcuts). On a new copy, `atom first-run` puts the "
                   "taskbar, the colours and the keys in place, now")
    return "\n".join(out), p.failed
