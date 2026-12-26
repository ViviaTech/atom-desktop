"""The pages of the system's settings there are (Atom Settings shows them): for the Customize page's Find, where what isn't Atom's is
found too. Read off the plugins that are installed, in your language, so a page KDE renames or adds is there as it is.

    rice.py pages --json      [{"id", "name", "line", "words"}]
"""
from . import widgets

HOSTED = ("systemsettings", "systemsettings_qwidgets")
# (not places of their own: what Atom does itself, and KDE's start page. bin/settings-route's LOOKS, UNLISTED and HOME_PAGES)
OURS = {"kcm_wallpaper", "kcm_colors", "kcm_desktoptheme", "kcm_lookandfeel", "kcm_splashscreen", "kcm_plymouth", "kcm_landingpage"}
# Atom's own pages there (pkg/atom-settings/src/settingshost.cpp)
OWN = [{"id": "atom_keys", "name": "Atom's keys", "line": "The keys that work anywhere, and what they open.", "words": "shortcuts hotkeys keyboard meta super bindings"},
       {"id": "atom_pad", "name": "Controller and games", "line": "The controller, and Steam games kept tuned.", "words": "gamepad game keeper xbox playstation joystick deadzone steam proton"},
       {"id": "atom_battery", "name": "Battery saver", "line": "What changes while the laptop saves its battery.", "words": "power refresh rate hz unplugged"},
       {"id": "atom_manager", "name": "Updates and health", "line": "Atom's version, its updates and how it is.", "words": "update version upgrade doctor channel rollback credits about"}]


def pages():
    langs, out = widgets.languages(), {p["id"]: p for p in OWN}
    for d in widgets.plugin_dirs():
        for so in sorted(f for n in HOSTED for f in (d / "plasma/kcms" / n).glob("*.so")):
            if so.stem in out or so.stem in OURS:
                continue
            meta = widgets.plugin_metadata(so) or {}
            kp = meta.get("KPlugin") or {}
            if name := widgets.localized(kp, "Name", langs):
                said = widgets.localized(meta, "X-KDE-Keywords", langs) + "," + str(meta.get("X-KDE-Keywords") or "")
                out[so.stem] = {"id": so.stem, "name": name, "line": widgets.localized(kp, "Description", langs), "words": " ".join(dict.fromkeys(w.strip() for w in said.split(",") if w.strip()))}
    return list(out.values())
