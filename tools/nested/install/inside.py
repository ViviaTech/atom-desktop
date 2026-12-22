#!/usr/bin/env python3
"""tools/nested/test-install.sh, inside the sandbox: a new machine's Plasma, `curl | sh`, an update, a rollback and the
uninstall. Each step checks what a person would see (and what's on disk); one line per check in $OUT/result.txt."""
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import time
import traceback
from pathlib import Path

HOME, OUT = Path.home(), Path(os.environ["OUT"])
CONFIG, DEST = HOME / ".config", HOME / ".config/plasma-rice"
BUILDS = Path(os.environ["BUILDS"])
BUILT = [".local/lib/qt6/qml/Atom", ".local/lib/qt6/plugins", ".local/bin/atom-settings", ".local/bin/atom-pad-im"]
result = open(OUT / "result.txt", "w", buffering=1)
bad = []


def say(line):
    print(line, file=result)


def check(what, ok, more=""):
    say(("ok    " if ok else "WRONG ") + what + (f": {str(more)[:1500]}" if more != "" and not ok else ""))
    if not ok:
        bad.append(what)
    return ok


def run(*cmd, timeout=900, **kw):
    return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, **kw)


def wait(ok, seconds=40):
    end = time.time() + seconds
    while time.time() < end:
        try:
            if ok():
                return True
        except Exception:
            pass
        time.sleep(0.5)
    return False


def script(js):
    """What a plasmashell script prints."""
    import dbus
    ps = dbus.Interface(dbus.SessionBus(private=True).get_object("org.kde.plasmashell", "/PlasmaShell", introspect=False), "org.kde.PlasmaShell")
    return str(ps.evaluateScript(js, timeout=60)).strip()


def panels():
    return json.loads(script("print(JSON.stringify(panels().map(function (p) { return {id: p.id, type: p.type, screen: p.screen, "
                             "location: p.location, height: p.height, widgets: p.widgets().map(function (w) { return w.type })} })))"))


def shot(name):
    run("spectacle", "-b", "-n", "-f", "-o", str(OUT / f"{name}.png"), timeout=60)


def key(code):
    """[(component, action)] on a global shortcut."""
    import dbus
    a = dbus.Interface(dbus.SessionBus(private=True).get_object("org.kde.kglobalaccel", "/kglobalaccel", introspect=False), "org.kde.KGlobalAccel")
    k = dbus.Struct((dbus.Array([code, 0, 0, 0], signature="i"),), signature="ai")
    return [(str(x[2]), str(x[0])) for x in a.globalShortcutsByKey(k, dbus.Struct((dbus.Int32(0),), signature="i"))]


def shell(verb):
    run("systemctl", "--user", verb, "plasma-plasmashell.service")
    if verb != "stop":
        wait(lambda: script("print(desktops().length)") != "0")
        time.sleep(8)


def files(top):
    """{path: text} of a folder: links as "-> target"."""
    out = {}
    for d, dirs, names in os.walk(top):
        for n in names + [x for x in dirs if (Path(d) / x).is_symlink()]:
            p = Path(d) / n
            rel = str(p.relative_to(top))
            if p.is_symlink():
                out[rel] = f"-> {os.readlink(p)}"
            elif rel.startswith("plasma-rice/"):
                continue
            else:
                out[rel] = p.read_text(errors="replace")
    return out


def installer(until=None, tty=None):
    """`curl ... | sh`. `until`: killed as soon as it prints this. (exit status, what it printed)."""
    p = subprocess.Popen("cat /work/install.sh | sh", shell=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, start_new_session=True)
    said = []
    for line in p.stdout:
        said.append(line)
        if until and until in line:
            os.killpg(p.pid, signal.SIGKILL)
            break
    p.wait(1800)
    text = "".join(said)
    with open(OUT / "installer.log", "a") as f:
        f.write(text + f"--- {p.returncode}\n")
    return p.returncode, text


# ---------------------------------------------------------------- the steps
def before():
    """Plasma as it comes, and a home as somebody might have it."""
    run("dbus-update-activation-environment", "WAYLAND_DISPLAY", "QT_QPA_PLATFORM")
    subprocess.Popen(["/usr/lib/kactivitymanagerd"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    (HOME / ".zshrc").write_text("# mine\n")
    (CONFIG / "MangoHud").mkdir(parents=True)
    (CONFIG / "MangoHud/MangoHud.conf").write_text("fps_limit=60\n")
    shell("start")
    p = panels()
    check("Plasma starts with KDE's own panel", [x["type"] for x in p] == ["org.kde.panel"], p)
    check("Meta+V is KDE's clipboard list", key(0x10000056) == [("plasmashell", "show-on-mouse-pos")], key(0x10000056))
    shot("1-before")
    sys.path.insert(0, "/work/src")
    shell("stop")
    shutil.copytree(CONFIG, OUT / "config-before", symlinks=True)
    shell("start")


def is_atoms(when):
    p = panels()
    check(f"{when}: one Atom bar, KDE's panel is gone", [x["type"] for x in p] == ["com.viviatech.bar"], p)
    widgets = p[0]["widgets"] if p else []
    check(f"{when}: with the launcher, the status island and the clock",
          {"com.viviatech.launcher", "com.viviatech.status", "com.viviatech.clock"} <= set(widgets), widgets)
    health = run("qdbus6", "org.kde.plasmashell", "/Atom", "org.viviatech.Atom.Peek", f"atombar:{p[0]['id']}").stdout if p else ""
    check(f"{when}: the bar runs", '"islands"' in health, health)
    pal = json.loads((HOME / ".local/state/rice/palette.json").read_text())
    check(f"{when}: colours from the wallpaper that was there", pal["_wallpaper"].startswith("/usr/share/wallpapers/"), pal["_wallpaper"])
    scheme = run("kreadconfig6", "--file", "kdeglobals", "--group", "General", "--key", "ColorScheme").stdout.strip()
    check(f"{when}: KDE's colours follow", scheme.startswith("Rice"), scheme)
    unit = lambda u, verb: run("systemctl", "--user", verb, u).stdout.strip()
    check(f"{when}: the display watcher runs", unit("atom-plasma-displayd.service", "is-active") == "active")
    check(f"{when}: KRunner's own daemon is out of the way", unit("plasma-krunner.service", "is-enabled") == "masked")
    owner = run("busctl", "--user", "call", "org.freedesktop.DBus", "/", "org.freedesktop.DBus", "GetConnectionUnixProcessID", "s", "org.freedesktop.Notifications").stdout
    mine = run("pgrep", "-x", "plasmashell").stdout.strip()
    check(f"{when}: notifications go to the shell", owner.split()[-1:] == [mine], (owner, mine))


def install():
    if (BUILDS / ".local").exists():
        subprocess.run(["cp", "-a", f"{BUILDS}/.local", str(HOME)], check=True)
        later = time.time() + 86400
        for b in BUILT:
            for f in [HOME / b, *(HOME / b).rglob("*")]:
                if f.is_file():
                    os.utime(f, (later, later))
    code, text = installer(until="Colours from your wallpaper")
    check("the installer was killed halfway", code < 0 and "Atom's taskbar" not in text, text[-1500:])
    check("KDE's panel was still there then", "org.kde.panel" in [x["type"] for x in panels()])
    code, text = installer()
    check("run again, it goes on and ends well", code == 0 and "Going on" in text and "ready" in text, text[-2500:])
    check("and says what was done already", "Plasma's shell with Atom in it: done already" in text, text[-2500:])
    if not (BUILDS / ".local").exists():
        for b in BUILT:
            if (HOME / b).exists():
                (BUILDS / b).parent.mkdir(parents=True, exist_ok=True)
                subprocess.run(["cp", "-a", str(HOME / b), str(BUILDS / b)], check=True)
    time.sleep(8)
    is_atoms("installed")
    check("Meta+V opens the clipboard's history on the bar", [k[1].startswith("activate widget") for k in key(0x10000056)] == [True], key(0x10000056))
    check("a file of theirs stayed", (CONFIG / "MangoHud/MangoHud.conf").read_text() == "fps_limit=60\n")
    check("and is named at the end", "MangoHud.conf" in text, text[-1500:])
    calls = (OUT / "calls.log").read_text()
    check("nothing was asked of root but its border plugin", re.findall(r"^(?:pkexec|sudo) (.*)$", calls, re.M)
          == [f"pacman -U --noconfirm {OUT}/kwin-effect-rounded-corners-rice-1-1-any.pkg.tar.zst"], calls)
    code, text = installer()
    check("a finished install is left alone", code == 0 and "already in" in text, text)
    again = run(str(DEST / "rice.py"), "install")
    check("rice.py install finds everything in place", again.stdout.startswith("everything was in place"), again.stdout + again.stderr)
    shot("2-installed")


def update():
    run("git", "-C", "/work/src", "push", "-q", "--tags", "/work/origin.git", "main")
    run(str(DEST / "rice.py"), "update", "check")
    r = run(str(DEST / "rice.py"), "update", "apply", "v9.0.0-alpha.2")
    head = run("git", "-C", str(DEST), "describe", "--tags").stdout.strip()
    check("it updates", r.returncode == 0 and head == "v9.0.0-alpha.2", r.stdout + r.stderr)
    time.sleep(8)
    is_atoms("updated")
    r = run(str(DEST / "rice.py"), "update", "rollback")
    head = run("git", "-C", str(DEST), "describe", "--tags").stdout.strip()
    check("it goes back", r.returncode == 0 and head == "v9.0.0-alpha.1", r.stdout + r.stderr)
    time.sleep(8)
    is_atoms("rolled back")


def look():
    """ATOM_TEST_TRY=FILE.py: a script of yours, run in there at this point (its output: $OUT/look.log)."""
    with open(OUT / "look.log", "a") as f:
        subprocess.run([sys.executable, "/work/bin/try.py"], stdout=f, stderr=f)


STEPS = {f.__name__: f for f in (before, install, update, look)}


def main():
    for name in sys.argv[1:] or [n for n in STEPS if n != "look"]:
        say(f"--- {name}")
        try:
            STEPS[name]()
        except Exception:
            check(name, False, traceback.format_exc())
            break
    say("all of it holds" if not bad else f"{len(bad)} wrong")
    run("systemctl", "--user", "stop", "plasma-plasmashell.service", "atom-plasma-displayd.service")


main()
