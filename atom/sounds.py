"""The sounds KDE makes: the sets there are, and playing one of a set. Which moments make one is each program's own setting
(atom/options/kdekeys.py MOMENTS); those Atom's shell makes are here: `notice` when a notification comes, `done` when something that
took a while is."""
import configparser
import functools
import os
import subprocess

from . import util

START = "ocean"
OURS = {"notice": "message-new-instant", "done": "outcome-success", "level": "audio-volume-change"}


def folders():
    """Where sets of sounds are (the sound theme specification's places)."""
    env = os.environ
    return [util.Path(d) / "sounds" for d in [env.get("XDG_DATA_HOME") or util.HOME / ".local/share", *(env.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":")] if d]


@functools.cache
def _set(sid):
    """{name, where (its folders), dirs, inherits} of the set `sid`, None when there's none."""
    where = [d for f in folders() if (d := f / sid).is_dir()]
    ini = configparser.RawConfigParser(strict=False)
    try:
        ini.read_string(next((util.text(d / "index.theme") for d in where if (d / "index.theme").is_file()), ""))
        head = ini["Sound Theme"]
    except (configparser.Error, KeyError):
        return None
    words = lambda k: [w.strip() for w in head.get(k, "").split(",") if w.strip()]
    return {"name": head.get("name", sid), "where": where, "dirs": words("directories"), "inherits": words("inherits"),
            "hidden": head.get("hidden", "").lower() == "true"}


def installed():
    """{set: its name}."""
    ids = sorted({d.name for f in folders() if f.is_dir() for d in f.iterdir() if d.is_dir()})
    return {i: s["name"] for i in ids if (s := _set(i)) and not s["hidden"]}


def file(name, sid):
    """The file of the sound `name` in the set `sid`, or in those it comes from; else that of a more general one ("dialog-error" for
    "dialog-error-serious"). None when there's none."""
    todo, sets = [sid], []
    while todo:
        if (i := todo.pop(0)) not in sets and (s := _set(i)):
            sets.append(i)
            todo += s["inherits"]
    sets += [i for i in (START, "freedesktop") if i not in sets and _set(i)]
    while name:
        for i in sets:
            for d in _set(i)["where"]:
                for sub in _set(i)["dirs"]:
                    if f := next((f for ext in ("oga", "ogg", "wav") if (f := d / sub / f"{name}.{ext}").is_file()), None):
                        return f
        name = name.rpartition("-")[0]
    return None


def named(moment):
    """The name of the sound of a moment (one a program makes, or Atom's)."""
    from .options.kdekeys import MOMENTS
    return OURS.get(moment) or (MOMENTS[moment][0][2] if moment in MOMENTS else moment)


def _its_own(app, event):
    """Does the program `app` make a sound of its own at `event` (as KDE's notifications name the two)?"""
    from . import kde
    from .options import kdekeys
    says = kde.kde_read(util.CONFIG / f"{app}.notifyrc").get((f"Event/{event}",), {}).get("Action") or kdekeys._event(app, event).get("Action") or ""
    return "Sound" in says.split("|")


def moment(what, app="", event=""):
    """One of Atom's own moments is now: it's heard, if it should be. Not beside the one the program that sent it makes itself (`app`,
    `event`: its notifications' name in KDE, and which this is)."""
    from . import options
    return bool(options.get("sounds.on") and options.get(f"sounds.{what}") and not (app and event and _its_own(app, event)) and play(what))


def play(what, sid=None):
    """Plays a moment's sound (or one by its name), as loud as all of them are. False when the set has none."""
    from . import options
    f = file(named(what), sid or options.get("sounds.set"))
    if not f:
        return False
    subprocess.Popen(["pw-play", "--media-role", "Notification", str(f)], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                     stderr=subprocess.DEVNULL, start_new_session=True)
    return True
