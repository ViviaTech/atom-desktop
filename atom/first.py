"""The end of a new install (`rice.py first-run`; install.sh gets here through `rice.py update fresh`): the running desktop
becomes Atom's, without a new login. In this order, each one said in a line:

  place      whose weather and holidays: the system's own answer (atom/place.py), unless a city is typed
  look       window borders and effects, Dolphin, the splash and power screens (theme.setup(), look())
  shell      plasmashell with Atom's environment (its drop-in from `rice.py install`): restarted once if it has none
  colours    everything themed from the wallpaper that's there: none is changed, none is downloaded
  taskbar    Atom's bar on every screen. KDE's panel goes when nobody changed it (bar.kde_panels()); one with changes
             of its owner's stays unless they say otherwise (no terminal to ask in: it stays)
  shortcuts  the panels' own (Meta+V, Meta+S ...: keys.give_first()), where the key is free
  screens    what every change of screens does (atom/reconcile.py): the desk, tiling, each screen's colours

A step that's done is on record (STEPS) and isn't done again, so a run that stopped goes on where it was. One that
can't be done stops the run with what went wrong and what to do about it (Stop). What only a new login brings is
said once, at the end (after())."""
import contextlib
import json
import os
import subprocess
import time
from pathlib import Path

from . import bar, changes, kde, kwin, options, panel, place, presets, screens, style, theme, util, walls, welcome
from .options import kdekeys
from .util import HOME, STATE

STEPS = STATE / "first-run.json"
LOOK = "com.viviatech.rice"         # Atom's look-and-feel package (lnf/): the splash and power screens
PLUGINS = [Path(p) for p in ("/usr/lib/qt6/plugins", "/usr/lib64/qt6/plugins", *Path("/usr/lib").glob("*-linux-gnu/qt6/plugins"))]


class Stop(Exception):
    """This step can't be done: what went wrong, and what to do."""


def ask(question):
    """A yes or no question, no by default. The terminal is asked itself (`curl | sh` has the script on its stdin);
    without one the answer is no."""
    return answer(f"{question} [y/N] ").lower() in ("y", "yes")


def answer(prompt):
    """What's typed in the terminal after `prompt`; "" for just Enter, or when there's no terminal."""
    try:
        with open("/dev/tty", "w") as out, open("/dev/tty") as tty:
            out.write(prompt)
            out.flush()
            return tty.readline().strip()
    except OSError:
        return ""


def _plugin(rel):
    return any((d / rel).exists() for d in PLUGINS)


# ---------------------------------------------------------------- the steps
def where():
    """The weather's city and the holidays' country. The guess isn't saved: it follows the system."""
    here, chosen = place.here(), options.get("weather.city")
    guess = ", ".join(p for p in (here["city"], place.country_name(here["country"])) if p)
    if chosen:
        return chosen
    typed = answer(f"Whose weather and holidays should the desktop show? Enter for {guess}, or type your city: " if here["city"]
                   else "Which city is the weather for? Type it, or Enter for no weather: ")
    while typed:
        try:
            hit = place.find(typed)
        except (OSError, ValueError):
            options.change({"weather.city": typed})
            return f"{typed} (looked up once there's a connection)"
        if hit:
            abroad = hit["country"] and hit["country"] != here["country"]
            options.change({"weather.city": typed} | ({"calendar.holidays": hit["country"].lower()} if abroad else {}))
            return hit["label"]
        typed = answer(f"There's no place called {typed}. Another way to write it, or a bigger town nearby (Enter for "
                       + (f"{guess}): " if here["city"] else "no weather): "))
    return f"{guess or 'nowhere yet'} (Atom Settings, Weather & calendar changes it)"


def look():
    """The settings that don't follow the wallpaper. The decoration and the app style only when they're installed."""
    had = kde.kde_read(HOME / ".config/kdeglobals").get(("KDE",), {}).get("LookAndFeelPackage")
    if had != LOOK:
        # a desktop with no wallpaper of its own shows its look-and-feel package's: it keeps that one
        was, now = screens.default_wallpaper(had), screens.default_wallpaper(LOOK)
        if was and was != now:
            unset = [d["id"] for d in json.loads(panel.shell(util.script("desktops")) or "[]")
                     if d["wallpaper"] == "org.kde.image" and not d["image"]]
            panel.shell(util.script("set-wallpapers", want={str(i): f"file://{was}/" for i in unset}))
        # (Plasma applies a look-and-feel package's defaults at login when this file names another one than kdeglobals)
        package = HOME / ".config/kdedefaults/package"
        changes.text(package)
        util.write_if_changed(package, LOOK)
    kde.kde_set("kdeglobals", {"KDE": {"LookAndFeelPackage": LOOK} | ({"widgetStyle": "Darkly"} if _plugin("styles/darkly6.so") else {})})
    kde.kde_set("ksplashrc", {"KSplash": {"Theme": LOOK}})
    if _plugin("org.kde.kdecoration3/org.kde.klassy.so"):
        kde.kde_set("kwinrc", {"org.kde.kdecoration2": {"library": "org.kde.klassy", "theme": "Klassy",
                                                        "BorderSize": "None", "BorderSizeAuto": False}})
    theme.setup(fonts=False)            # (they come after the taskbar: taskbar())


def _shell_env():
    """The running plasmashell's environment; None when there's none."""
    r = util.run("pgrep", "-u", str(os.getuid()), "-x", "plasmashell", quiet=True)
    for pid in r.stdout.split():
        try:
            return dict(e.split("=", 1) for e in Path(f"/proc/{pid}/environ").read_bytes().decode(errors="replace").split("\0") if "=" in e)
        except OSError:
            continue
    return None


def _shell_ready():
    env = _shell_env()
    if not env or "/.config/plasma-rice/qml" not in env.get("QML_IMPORT_PATH", ""):
        return False
    try:
        return int(panel.shell("print(desktops().length)")) > 0
    except (subprocess.CalledProcessError, ValueError):
        return False


def shell():
    if _shell_env() is None:
        raise Stop("Plasma isn't running for you here. Log in to a Plasma (Wayland) session and do this in a terminal there.")
    if _shell_ready():
        return
    util.run("systemctl", "--user", "daemon-reload")
    util.run("systemctl", "--user", "restart", "plasma-plasmashell.service", timeout=120)
    if not bar._wait(_shell_ready, 60):
        raise Stop("Plasma's shell didn't come back with Atom's settings. Log out and in, then do this again.")
    time.sleep(3)           # (its panels and desktops load after it first answers)


def colours():
    """Everything themed from the main screen's wallpaper; Plasma's own one when that can't be read (a slideshow, a
    plain colour, a format Atom doesn't know)."""
    for variant, v in style.VARIANTS.items():
        if not (style.THEMES / v["dir"] / "metadata.json").exists():
            with contextlib.redirect_stdout(None):
                style.build(variant)
    ss = screens.screens()
    if not ss:
        raise Stop("Plasma doesn't say which screens there are. Do this again in a minute.")
    lead = next((s for s in ss if s["main"]), ss[0])
    pictures = [s["image"] for s in (lead, *ss)] + [screens.picture("", lead["w"], lead["h"])]
    img = next((Path(p) for p in pictures if p and not walls.unusable(Path(p))), None)
    if img and img.parent.name == "images":     # (a wallpaper package: with Atom's dark colours Plasma shows its dark picture)
        dark = Path(screens.picture(str(img.parents[2]), lead["w"], lead["h"], dark=True))
        if walls.palette_for(dark, util.settings()).get("_scheme") != "light":
            img = dark
    if img is None:
        raise Stop("Atom takes its colours from your wallpaper, and can't read the one you have (a jpg, png or webp). "
                   "Pick another one in Plasma's desktop settings, then do this again.")
    if not walls.CURRENT.exists():
        walls.CURRENT.unlink(missing_ok=True)
        walls.CURRENT.symlink_to(img)
        presets.set_lead(lead["id"])
    try:
        theme.pick("restore", "all")
    except SystemExit as e:
        raise Stop(f"Some of it didn't take the colours: {str(e.code).removeprefix('atom: not applied: ')}. "
                   "Do this again; if it stays, `atom doctor` says more.") from None


def taskbar():
    cfg, ss = util.settings(), screens.screens()
    found = bar.bars()
    atom_on = {b["screen"]: b["id"] for b in found if b["kind"] == "atom"}
    replaced = {str(k): v["id"] for k, v in changes.load()["panels"].items()}
    old = bar.kde_panels()
    todo, mine = [], []
    for s in sorted(ss, key=lambda s: s["screen"]):
        here = [p for p in old if p["screen"] == s["screen"]]
        if s["screen"] in atom_on:
            # (a run that stopped between the two)
            for p in here:
                if replaced.get(str(s["screen"])) == p["id"]:
                    bar.remove_panel(p["id"], atom_on[s["screen"]])
            continue
        p = next((p for p in here if p["asLaidOut"]), None)
        if p:
            todo.append((p, s))
        elif here:
            mine.append((next((p for p in here if p["location"] == "bottom"), here[0]), s))
    for p, s in mine:
        util.log("the taskbar of %s isn't as it came: %s", s["name"], ", ".join(p["differs"][:8]))
    if mine and ask("Your taskbar has changes of your own. Replace it with Atom's? (`atom bar undo` brings it back)"):
        todo, mine = todo + mine, []
    for p, s in todo:
        try:
            bar.take_over(p, s, cfg)
        except ValueError as e:
            raise Stop(f"The taskbar of {s['label']} is still KDE's: {e}.") from None
    bar.ensure(ss, cfg)
    # another font is another grid unit, which KDE's panel is measured by: before this, one as it came would look changed
    kdekeys.first_fonts()
    if mine:
        return ("your own taskbar stays on " + ", ".join(s["label"] for _, s in mine)
                + f": `atom bar convert {mine[0][0]['id']} --yes` makes it Atom's")
    return None


def shortcuts():
    from . import keys
    given = keys.give_first()
    try:
        given += ["the wallpapers', tiling's and the game menu's"] if keys.wake() else []
    except Exception as e:                      # (they come at the next login then, as `after` says)
        util.warn("first run, the applications' keys: %s: %s", type(e).__name__, e)
    return ", ".join(given) or None


def all_screens():
    from . import reconcile
    reconcile.run()


NAMES = [("place", "Weather and holidays", where),
         ("look", "Windows, Dolphin, splash and power screens", look),
         ("shell", "Plasma's shell with Atom in it", shell),
         ("colours", "Colours from your wallpaper", colours),
         ("taskbar", "Atom's taskbar", taskbar),
         ("shortcuts", "Shortcuts", shortcuts),
         ("screens", "Every screen", all_screens)]


# ---------------------------------------------------------------- the run
def waiting():
    """What only a new login brings, because it's read when the session starts: [(what, why)]. Empty once it's there."""
    from . import install, keys

    def shortcut_known(i):
        try:
            return keys.Service().known((f"{i}.desktop",))
        except Exception:       # (no KDE's shortcuts at all)
            return False
    out = []
    if install.GLASS.exists() and "atom_glass" not in kwin.effects("listOfEffects").stdout.split():
        out.append(("the live glass", "KWin looks for its effects when it starts"))
    if install.shims_on_path() is False:
        out.append(("Atom Settings in the place of KDE's System Settings", "the session's PATH"))
    if not all(shortcut_known(i) for i in install.LAUNCHERS):
        out.append(("the shortcuts for wallpapers, tiling and the game menu", "read at login"))
    return out


def after():
    """waiting(), in words for the terminal."""
    return [f"{what} ({why})" for what, why in waiting()]


def run():
    """The steps that aren't done yet. True when all of them are."""
    def say(line):
        print(line, flush=True)         # (as it happens, also when a program reads it)
    util.hold_lock()        # (the display watcher waits: it would lay out the same screens)
    done = util.load_own(STEPS, {})
    for key, name, step in NAMES:
        if key == "shell" and done.get("shell") and not _shell_ready():
            del done["shell"]           # (another plasmashell since)
        if key in done:
            say(f"  {name}: done already")
            continue
        try:
            note = step()
        except Stop as e:
            say(f"  {name}: this didn't work. {e}")
            return False
        except Exception as e:
            util.warn("first run, %s: %s: %s", key, type(e).__name__, e)
            say(f"  {name}: this didn't work ({type(e).__name__}: {e}). `atom doctor` looks at the parts it needs.")
            return False
        say(f"  {name}" + (f": {note}" if note else ""))
        done[key] = True
        util.save_json(STEPS, done)
    return True


def main():
    """`rice.py first-run`: the steps, then what's left. Exit status 1 when it stopped."""
    ok = run()
    if ok:
        print("\n" + farewell())
        welcome.begin()         # (last: the card comes up over the terminal, which has said it all by then)
    return 0 if ok else 1


def farewell():
    from . import install
    left, kept, root = after(), changes.load()["kept"], install.root_steps(util.settings())
    out = ["Atom Desktop is ready."]
    if left:
        out += ["Log out and in once, when it suits you, for:"] + [f"  - {x}" for x in left]
    if kept:
        out.append("Yours, so left as they are: " + ", ".join(kept) + ".")
    if root:
        out += ["If you want them (these ask for your password):"] + [f"  {cmd:<44} # {what}" for cmd, what in root]
    return "\n".join(out)
