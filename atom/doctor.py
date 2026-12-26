"""`rice.py doctor`: is the rice whole on this machine? What it has (atom/caps.py), the displays
(atom/displays.py), and the pieces installed outside the repo: the plasmoids, the look-and-feel, the KWin
effects, the user units, plasmashell's environment, the bars, the saved state's version.
Each check is one line: ok, or what's wrong and what to run."""
import os
import subprocess

from pathlib import Path

from . import bar, builds, caps, displays, install, kwin, lock, migrate, modules, options, settings_skin, util
from .util import HOME, ROOT

PLASMOIDS = HOME / ".local/share/plasma/plasmoids"
LNF = HOME / ".local/share/plasma/look-and-feel"
UNITS = HOME / ".config/systemd/user"
DROPIN = UNITS / "plasma-plasmashell.service.d/rice.conf"
KSPLASH_DROPIN = UNITS / "plasma-ksplash.service.d/rice.conf"


def _linked(link, target):
    try:
        return link.resolve(strict=True) == target.resolve(strict=True)
    except OSError:
        return False


def shell_loads():
    """Atom (qml/Atom) and Atom.Native import in a throwaway offscreen qml6, as plasmashell would load them."""
    import tempfile
    src = "import QtQuick\nimport Atom\nimport Atom.Native\nItem { Component.onCompleted: { console.warn('atom-ok', Shell.kind === ''); Qt.quit() } }\n"
    with tempfile.NamedTemporaryFile("w", suffix=".qml", delete=False) as f:
        f.write(src)
    env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_FORCE_STDERR_LOGGING="1",
               QML_IMPORT_PATH=f"{ROOT / 'qml'}:{HOME / '.local/lib/qt6/qml'}")
    try:
        r = subprocess.run(["qml6", f.name], capture_output=True, text=True, timeout=20, env=env)
        return "atom-ok true" in r.stderr
    except (OSError, subprocess.TimeoutExpired):
        return False
    finally:
        os.unlink(f.name)


def wifi_power_save():
    """{interface: power save on?} for every Wi-Fi interface (`iw`, no root; {} without Wi-Fi or iw)."""
    r = util.run("iw", "dev", quiet=True)
    ifaces = [l.split()[1] for l in (r.stdout.splitlines() if r.returncode == 0 else [])
              if l.strip().startswith("Interface ") and len(l.split()) > 1]
    out = {}
    for i in ifaces:
        r = util.run("iw", "dev", i, "get", "power_save", quiet=True)
        if r.returncode == 0 and "Power save:" in r.stdout:
            out[i] = r.stdout.split("Power save:", 1)[1].strip().lower() == "on"
    return out


WIFI_FIX = ("printf '[connection]\\nwifi.powersave = 2\\n' | sudo tee /etc/NetworkManager/conf.d/wifi-powersave-off.conf"
            " && sudo nmcli general reload && nmcli device reapply IFACE")


def login_keyboard():
    """Signing in with a controller, where that's installed: is the login screen's copy (root's: an update leaves it) this
    version's?"""
    from . import boot
    state = boot.login_keyboard_state()
    return [] if state is None else [(state, "signing in with a controller: the login screen's copy is this version's",
                                      f"{ROOT / 'bin/boot.py'} login-keyboard (it needs your password)")]


def checks():
    """[(ok, what, fix)]"""
    out = []
    core_plasmoids = ROOT / "plasmoids"
    for d in sorted(p for p in core_plasmoids.iterdir() if p.is_dir()):
        out.append((_linked(PLASMOIDS / d.name, d), f"plasmoid {d.name}", f"ln -sfn {d} {PLASMOIDS / d.name}"))
    qml_user = HOME / ".local/lib/qt6/qml"
    cfg = util.settings()
    placed = modules.in_place(cfg)
    for m in placed:
        if m["plasmoid"] and m["plasmoid_path"]:
            mp = Path(m["plasmoid_path"])
            if not mp.is_relative_to(core_plasmoids):
                out.append((_linked(PLASMOIDS / m["plasmoid"], mp), f"plasmoid {m['plasmoid']}",
                            f"ln -sfn {mp} {PLASMOIDS / m['plasmoid']}"))
        for q in m.get("qml_paths") or ():
            qp = Path(q)
            out.append((_linked(qml_user / qp.name, qp), f"QML module {qp.name}",
                        f"ln -sfn {qp} {qml_user / qp.name}"))
    for d in sorted(p for p in (ROOT / "lnf").iterdir() if p.is_dir()):
        out.append((_linked(LNF / d.name, d), f"look-and-feel {d.name}", f"ln -sfn {d} {LNF / d.name}"))
    for d in sorted(p for p in (ROOT / "wallpapers").iterdir() if p.is_dir()):
        at = HOME / ".local/share/plasma/wallpapers" / d.name
        out.append((_linked(at, d), f"wallpaper plugin {d.name}", f"ln -sfn {d} {at}"))
    out += lock.doctor() + login_keyboard()
    for src, link in kwin.packages():
        kind = "script" if link.parent.name == "scripts" else "effect"
        out.append((_linked(link, src), f"KWin {kind} {src.name}", "atom setup"))
    for name, on in kwin.KWIN_SCRIPTS.items():
        r = util.run("qdbus6", "org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting.isScriptLoaded", name, quiet=True)
        loaded = r is not None and r.stdout.strip() == "true"
        out.append((loaded == on, f"KWin script {name} " + ("running" if loaded else "not running"),
                    "atom setup (or: qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.start)"))
        if name == "rice_islands" and on and loaded:
            connected = kwin.islands_connected()
            if connected is not None and (connected or not displays.asleep()):      # (asleep: no bar has asked yet)
                out.append((connected,
                            "KWin script rice_islands reaches plasmashell"
                            + ("" if connected else " (Bus 'bar' is empty — stale KWin script in memory?)"),
                            "atom setup"))
    mod_units = modules.all_module_units()
    inactive = modules.inactive_units() | {"atom-plasma-updater.service"}
    unit_files = [f for f in sorted((ROOT / "systemd").glob("*")) if f.suffix in (".service", ".timer")]
    seen_units = {f.name for f in unit_files}
    for m in placed:
        for u in m["systemd_paths"]:
            up = Path(u)
            if up.name not in seen_units:
                unit_files.append(up)
                seen_units.add(up.name)
    for f in unit_files:
        linked = _linked(UNITS / f.name, f)
        wanted = f.name not in inactive
        if f.name in mod_units and not modules.is_enabled(mod_units[f.name], cfg):
            wanted = False
        active = True
        if wanted:
            r = util.run("systemctl", "--user", "is-active", f.name, quiet=True)
            active = r is not None and r.stdout.strip() == "active"
        out.append((linked and active, f"unit {f.name}" + ("" if active else " (not running)"),
                    f"ln -sf {f} {UNITS / f.name} && systemctl --user enable --now {f.name}"))
    env = DROPIN.read_text() if DROPIN.exists() else ""
    out.append(("QML_XHR_ALLOW_FILE_READ=1" in env and "QML_XHR_ALLOW_FILE_WRITE=1" in env,
                "plasmashell may read and write Atom's files (QML_XHR_ALLOW_FILE_*)",
                f"write {DROPIN} (see README), then relog"))
    out.append(("QML_IMPORT_PATH=" in env and "plasma-rice/qml" in env,
                "plasmashell finds the shell's QML (QML_IMPORT_PATH: qml/Atom, Atom.Native)",
                "atom install && systemctl --user daemon-reload && systemctl --user restart plasma-plasmashell"))
    ks_env = KSPLASH_DROPIN.read_text() if KSPLASH_DROPIN.exists() else ""
    out.append(("QML_XHR_ALLOW_FILE_READ=1" in ks_env,
                "KSplash reads Atom's palette and frost itself (QML_XHR_ALLOW_FILE_READ=1)",
                "atom install && systemctl --user daemon-reload"))
    out.append((shell_loads(), "the shell loads (Atom and Atom.Native import offscreen)",
                f"{ROOT / 'pkg/atom-native/build.sh'} (after a Qt or Frameworks upgrade: rebuild it)"))
    out.append((not install.native_stale(), "Atom.Native is built for this Qt, from the current sources",
                f"{ROOT / 'pkg/atom-native/build.sh'} && systemctl --user restart plasma-plasmashell"))
    if (ROOT / "pkg/atom-glass/CMakeLists.txt").exists():
        kw_env = install.KWIN_DROPIN.read_text() if install.KWIN_DROPIN.exists() else ""
        out.append(("QT_PLUGIN_PATH=" in kw_env, "KWin finds Atom's live glass effect (QT_PLUGIN_PATH)",
                    "atom install && systemctl --user daemon-reload, then relog"))
        out.append((not install.glass_stale(), "the live glass effect is built for this KWin, from the current sources",
                    f"{ROOT / 'pkg/atom-glass/build.sh'}, then relog"))
        off = builds.glass_off()
        out.append((not off, "the live glass isn't held back" + (": KWin went down three times in a row with it, so it keeps "
                    "itself off until its next build" if off else ""), "atom builds glass on (to try it again)"))
        r = util.run("qdbus6", "org.kde.KWin", "/Effects", "org.kde.kwin.Effects.isEffectLoaded", "atom_glass",
                     quiet=True)
        if r is not None and r.stdout.strip() in ("true", "false"):
            loaded = r.stdout.strip() == "true"
            out.append((loaded, "KWin runs the live glass (atom_glass)" + ("" if loaded else
                        ": not loaded (it loads at login; KWin refuses one built for another KWin version)"),
                        f"{ROOT / 'pkg/atom-glass/build.sh'}, then relog"))
    if (ROOT / "bin/atom").exists():
        out.append((_linked(install.ATOM_BIN, ROOT / "bin/atom"), "CLI entrypoint ~/.local/bin/atom", "atom install"))
    if (ROOT / "pkg/atom-settings/CMakeLists.txt").exists():
        out.append((not install.settings_stale(), "Atom Settings is built from the current sources",
                    f"{ROOT / 'pkg/atom-settings/build.sh'}"))
        union_css = settings_skin.default_union_dir() / "contents/css/style.css"
        out.append((union_css.exists(), "Atom Settings Union style is generated", "atom restore"))
    if (ROOT / "bin/settings-route").exists():
        linked = all(_linked(install.SHIMS / t, ROOT / "bin/settings-route") for t in install.SHIM_TOOLS)
        live = install.shims_on_path()
        out.append((linked and install.SHIM_ENV.exists() and live is not False,
                    "KDE's settings open in Atom (systemsettings, kcmshell6 -> bin/settings-route)"
                    + ("" if linked and install.SHIM_ENV.exists() else ": the stand-ins aren't installed")
                    + (": not on the session's PATH yet (it's set at login)" if live is False else ""),
                    "atom install, then log out and back in"))
    out.extend(bar.checks())             # (a bar on every screen; Atom's bars run, in their style)
    tpl = bar.TEMPLATES / bar.TEMPLATE_ID / "contents/layout.js"
    out.append((tpl.exists(), "Add Panel offers the Atom Taskbar (layout template)", "atom install"))
    # KRunner is the launcher's finder: plasmashell holds KRunner's bus name, KRunner's own daemon never starts
    r = util.run("systemctl", "--user", "is-enabled", "plasma-krunner.service", quiet=True)
    masked = r is not None and r.stdout.strip() == "masked"
    r = util.run("busctl", "--user", "status", "org.kde.krunner", quiet=True)
    owner = next((l.split("=", 1)[1] for l in (r.stdout.splitlines() if r else []) if l.startswith("Comm=")), "")
    waits = masked and not owner and displays.asleep()       # (the bars take the name, once a screen wakes)
    out.append((masked and (owner == "plasmashell" or waits), "KRunner opens the launcher's search"
                + ("" if masked else " (plasma-krunner.service isn't masked)")
                + (" once a screen wakes" if waits else "" if owner == "plasmashell" else f" (org.kde.krunner is held by {owner or 'nobody'})"),
                "systemctl --user mask --now plasma-krunner.service && systemctl --user restart plasma-plasmashell"))
    # and Atom's power page is KDE's log-out screen (Ctrl+Alt+Del, the PC's power button): the same way
    r = util.run("busctl", "--user", "status", "org.kde.LogoutPrompt", quiet=True)
    owner = next((l.split("=", 1)[1] for l in (r.stdout.splitlines() if r else []) if l.startswith("Comm=")), "")
    waits = not owner and displays.asleep()
    out.append((owner == "plasmashell" or waits, "Ctrl+Alt+Del and the power button open Atom's power page"
                + (" once a screen wakes" if waits else "" if owner == "plasmashell" else f" (org.kde.LogoutPrompt is held by {owner or 'nobody'})"),
                "systemctl --user restart plasma-plasmashell"))
    out.extend(modules.doctor_checks(cfg))
    out.extend([(False, what, fix) for what, fix in options.problems(cfg)] or [(True, "every setting is one Atom knows", "")])
    old = install.old_paths()
    out.append((not old, "nothing calls the scripts at their old place (they're in bin/)"
                + "".join(f"\n       {f}:{n}: {line}" for f, n, line in old), "point those at ~/.config/plasma-rice/bin/..."))
    # on the move = a phone hotspot or café Wi-Fi: power save there stalls the link for seconds (the MT7921
    # did, 2026-12-02). Power saving never costs connectivity: the battery saver leaves the radios alone.
    if caps.feature("battery_saver", cfg):
        for i, on in wifi_power_save().items():
            out.append((not on, f"Wi-Fi {i} at full speed (power save off; the battery saver never touches it)"
                        + (": power save is ON (seconds-long stalls on hotspots)" if on else ""),
                        WIFI_FIX.replace("IFACE", i)))
    out.append(((migrate.version() or 0) >= migrate.VERSION, f"saved state version {migrate.version() or 'none yet'}", "atom restore"))
    return out


def report():
    cfg = util.settings()
    ds = displays.probe()
    lines = ["== machine", caps.report(cfg), "", "== displays", displays.report(ds, cfg), "", "== install"]
    bad = 0
    for ok, what, fix in checks():
        lines.append(("ok   " if ok else "FIX  ") + what + ("" if ok else f"\n       -> {fix}"))
        bad += not ok
    lines.append("" if not bad else f"\n{bad} thing(s) to fix")
    return "\n".join(lines), bad
