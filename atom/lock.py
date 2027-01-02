"""Atom's lock screen: the wallpaper with the time on it, behind what's near in the picture; Plasma's own prompt comes
over it at a touch.

Plasma's lock screen (kscreenlocker_greet) has one public way in: a wallpaper plugin of its own (kscreenlockerrc
[Greeter] WallpaperPlugin). Atom's is `wallpapers/com.viviatech.lock`: the greeter shows it, blurs it and puts its own
password prompt over it when somebody touches the keyboard or the mouse. Nothing of Atom's looks at that. A face somebody
added runs in the same window and could, so adding one says that it draws there (atom/addons/commands.py about()).

    What must never happen is a lock screen that can't be opened. kscreenlocker 6.8.4 crashes on a plugin whose
    main.qml doesn't load, tries three more times without the graphics card and then gives up. So main.qml is a
    picture and a few Loaders, imports nothing of Atom's, and everything else (the data, the face) is loaded inside
    those: what fails to load isn't there, and the picture and the prompt are. And it's switched on only after
    Plasma's greeter opened it on the side (`works()`), once per version of the greeter: a Plasma update puts Plasma's
    own back until that went well again (`ensure()`, at login and on every theming). A face somebody added is tried the same
    way, with graphics, before the lock screen wears it (`fits()`): one that doesn't load, crashes the greeter or keeps it
    from answering never gets there, and Atom's first face shows instead.

A face is how the time stands on the picture: an add-on's thing of the kind "face" (qml/AtomLock/faces: monument, still, orbit;
the contract is in qml/AtomLock/README.md). settings lock.face names
one ("plasma": Plasma's own picture and clock); lock.depth puts the time behind the wallpaper's foreground (true, false
or "auto": as the desktop's own depth effect; the model is that one's, atom/depth.py, fetched the first time).

Where each face's time goes on a wallpaper is atom/faces.py's: big enough to be the picture's subject, on its calm part, in the ink
that reads there and, with a depth map, behind an object that covers a little of it. The greeter's QML can't
read files, so all of it goes into generated QML (~/.local/state/rice/lock/Data.qml and Weather.qml), which main.qml
loads: every theming, a finished depth job and new weather write their part again.
"""
import json
import os
import time
from pathlib import Path

from . import addons, depth, options, util
from .util import CACHE, HOME, ROOT, STATE

PLUGIN = "com.viviatech.lock"
PACKAGE = ROOT / "wallpapers" / PLUGIN
PLASMA = "plasma"                       # Plasma's own lock screen picture and clock
OUT = STATE / "lock"
DATA, WEATHER = OUT / "Data.qml", OUT / "Weather.qml"
LAST = OUT / "data.json"                # the same for Atom itself: to redo it, and for the Customize page's cards
WORKS = OUT / "works.json"              # the greeter it was tried with, and how that went
GREETERS = ("/usr/lib/kscreenlocker_greet", "/usr/libexec/kscreenlocker_greet", "/usr/lib64/libexec/kscreenlocker_greet",
            "/usr/lib/x86_64-linux-gnu/libexec/kscreenlocker_greet", "/usr/lib/aarch64-linux-gnu/libexec/kscreenlocker_greet")


# ---------------------------------------------------------------------------------------------- the faces

def faces():
    """Every face it can wear (atom/addons): Atom's, then the added ones."""
    return [t for t in addons.things("face") if "lock" in t["where"]]


def current(cfg=None):
    """The face in use, or PLASMA."""
    return options.get("lock.face", cfg=cfg)


def on(cfg=None):
    return current(cfg) != PLASMA


def depth_on(cfg=None):
    """Does the time stand behind the wallpaper's foreground?"""
    v = options.get("lock.depth", cfg=cfg)
    return on(cfg) and (depth.enabled(cfg) if v == "auto" else v == "on")


# ---------------------------------------------------------------------------------------------- places

def places(img, s, cfg=None):
    """{face: where its time goes} on the lock screen of screen `s`, with what's near in the picture in front of it where that's wanted
    and has been read (atom/faces.py)."""
    from . import faces as faces_
    return faces_.everywhere(img, s, "lock", depth_on(cfg))


def planes(img, s, cfg=None):
    """The depths they stand at: what the job makes masks of (bin/depth.py)."""
    return sorted({p["plane"] for p in places(img, s, cfg).values() if p.get("plane") is not None})


# ---------------------------------------------------------------------------------------------- what the greeter loads

# WMO weather codes -> words (the desktop's: qml/Rice/Sky.js)
SKY = {0: "Clear", 1: "Mostly clear", 2: "Partly cloudy", 3: "Overcast", 45: "Fog", 48: "Fog", 51: "Drizzle", 53: "Drizzle",
       55: "Drizzle", 56: "Drizzle", 57: "Drizzle", 61: "Rain", 63: "Rain", 66: "Rain", 80: "Rain", 81: "Rain", 65: "Heavy rain",
       67: "Heavy rain", 82: "Heavy rain", 71: "Snow", 73: "Snow", 75: "Snow", 77: "Snow", 85: "Snow", 86: "Snow",
       95: "Thunderstorm", 96: "Thunderstorm", 99: "Thunderstorm"}


def _qml(d):
    # (JSON is a JavaScript literal; ASCII only, so no line separator inside a string ends it)
    return ("// Written by atom/lock.py for the lock screen, whose QML can't read files: edits here are replaced\n"
            "import QtQml\nQtObject {\n    readonly property var values: (" + json.dumps(d, ensure_ascii=True) + ")\n}\n")


def write_weather(w=None):
    """The weather for the lock screen, from the desk's (bin/weather.py calls this when it's new)."""
    w = util.load_json(CACHE / "weather.json", {}) if w is None else w
    now = w.get("now") if isinstance(w, dict) else None
    d = {"temp": now["temp"], "sky": SKY.get(now.get("code"), ""), "at": w.get("updated", 0)} if now and "temp" in now else {}
    return util.write_if_changed(WEATHER, _qml(d))


def screen_data(s, p, cfg=None):
    """Everything a face needs on screen s, whose palette is `p`: the picture, the colours, the places and the masks."""
    img = s.get("image")
    if not img or not s.get("w") or not s.get("h") or not Path(img).is_file():
        return None
    from . import spots
    d = {"w": s["w"], "h": s["h"], "scale": spots.scale(s), "picture": _uri(p.get("_wallFit") or img), "original": str(img),
         "fallback": _uri(img), "primary": p["primary"]}
    return _placed(d, cfg)


def _uri(path):
    return Path(path).resolve().as_uri()


def _placed(d, cfg=None):
    """A screen's data with its face's place and what stands in front of it as they are on file now; `places` and `masks`: every
    face's (the Customize page's cards)."""
    s = _screen(d)
    where = places(d["original"], s, cfg)
    masks = {k: _uri(f) for k, p in where.items() if p.get("plane") is not None and (f := depth.near(d["original"], s, p["plane"])).is_file()}
    f = addons.thing("face", current(cfg))
    return dict(d, places=where, masks=masks, **_worn(f, where, masks), options=options.of_thing(f, cfg) if f else {})


def _worn(f, where, masks):
    return {"face": f.key, "place": where.get(f.key), "near": masks.get(f.key, "")} if f else {"face": "", "place": None, "near": ""}


def _screen(d, name=""):
    """Such data as a screen again (what places() and the depth job take)."""
    return {"name": name, "image": d["original"], "w": d["w"], "h": d["h"], "display": {"scale": d["scale"]}}


def write_data(screens, main="", cfg=None):
    f = next((t for t in faces() if t.key == current(cfg)), None)
    if not f or not screens:
        return False
    if not fits(f, screens):
        f = faces()[0]
        screens = {n: dict(x, **_worn(f, x["places"], x["masks"]), options=options.of_thing(f, cfg)) for n, x in screens.items()}
    screens = {n: x | {"hours": options.get("clock.hours", cfg=cfg)} for n, x in screens.items()}
    d = {"face": f.key, "url": f.file.as_uri(), "main": main, "screens": screens}
    util.save_json(LAST, d)
    return util.write_if_changed(DATA, _qml(d))


def _last():
    """What the lock screen was last given ({}: nothing yet)."""
    d = util.load_json(LAST, {})
    return d if isinstance(d, dict) else {}


def publish(ss, pals, cfg=None):
    """The greeter's data from the screens (screens.screens()) and their palettes (by connector)."""
    cfg = util.settings() if cfg is None else cfg
    if not on(cfg):
        return False
    out = {s["name"]: d for s in ss if s["name"] in pals and (d := screen_data(s, pals[s["name"]], cfg))}
    write_weather()
    return write_data(out, next((s["name"] for s in ss if s["main"]), ""), cfg)


def refresh(cfg=None):
    """The same from what's on file, with the places the depth job just found."""
    cfg = util.settings() if cfg is None else cfg
    with util.locked("lockscreen"):
        old = _last()
        if not on(cfg) or not old.get("screens"):
            return False
        now = {n: _placed(d, cfg) if Path(d["original"]).is_file() else d for n, d in old["screens"].items()}
        return write_data(now, old.get("main", ""), cfg)


# ---------------------------------------------------------------------------------------------- Plasma's side

def _before(group, name):
    """What kscreenlockerrc had for a key before Atom (None: nothing)."""
    from . import changes
    was = (changes.load()["keys"].get("~/.config/kscreenlockerrc") or {}).get(group, {}).get(name)
    return was[0] if was and was[0] != PLUGIN else None


def plasma_keys(atom):
    """kscreenlockerrc with Atom's picture on the lock screen and Plasma's clock left to its prompt; or as it was."""
    return {("Greeter",): {"WallpaperPlugin": PLUGIN if atom else _before("Greeter", "WallpaperPlugin")},
            ("Greeter", "Wallpaper", PLUGIN, "General"): {"Folder": OUT.as_uri() + "/" if atom else None},
            ("Greeter", "LnF", "General"): {"hideClockWhenIdle": "true" if atom else _before("Greeter][LnF][General", "hideClockWhenIdle")}}


def greeter():
    return next((g for g in GREETERS if os.access(g, os.X_OK)), None)


def _stamp(exe):
    """What the check's answer holds for: this greeter, its screen, our part of it."""
    import hashlib
    h = hashlib.sha1()
    for f in (Path(exe), Path("/usr/share/plasma/shells/org.kde.plasma.desktop/contents/lockscreen/LockScreenUi.qml")):
        if f.exists():
            st = f.stat()
            h.update(f"{f}:{st.st_size}:{st.st_mtime_ns}".encode())
    for f in sorted(PACKAGE.rglob("*")):
        if f.is_file():
            h.update(f.read_bytes())
    return h.hexdigest()[:16]


READY = "ATOM lock picture"             # what main.qml says once it's there


def _testing(exe, env, seconds, answer, given=None):
    """Plasma's greeter in its testing mode (it locks nothing), off screen, with a config of its own and Atom's plugin, which
    gets `given` (the data; None: the real one). What `answer(what it said so far)` makes of it once that isn't None and the
    greeter still runs; else False."""
    from . import kde
    import subprocess
    import tempfile
    with tempfile.TemporaryDirectory(prefix="atom-lock-") as d:
        conf = Path(d) / "config"
        conf.mkdir()
        data = Path(d) / "data/plasma/wallpapers"
        data.mkdir(parents=True)
        (data / PLUGIN).symlink_to(PACKAGE)
        keys = plasma_keys(True)
        if given:
            (Path(d) / DATA.name).write_text(_qml(given))
            keys["Greeter", "Wallpaper", PLUGIN, "General"] = {"Folder": Path(d).as_uri() + "/"}
        (conf / "kscreenlockerrc").write_text(kde.kde_dump({g: {k: v for k, v in ks.items() if v is not None} for g, ks in keys.items()}))
        env = {**os.environ, "XDG_CONFIG_HOME": str(conf), "XDG_DATA_HOME": str(Path(d) / "data"),
               "QT_QPA_PLATFORM": "offscreen", "QT_FORCE_STDERR_LOGGING": "1", **env}
        env.pop("WAYLAND_DISPLAY", None)
        log = Path(d) / "log"
        with open(log, "wb") as f:
            p = subprocess.Popen([exe, "--testing"], env=env, stdin=subprocess.DEVNULL, stdout=f, stderr=f)
            end, said = time.monotonic() + seconds, None
            while said is None and time.monotonic() < end and p.poll() is None:
                time.sleep(0.1)
                said = answer(log.read_text(errors="replace"))
            time.sleep(0.5 if said else 0)                   # (past its first frame)
            ok = said if p.poll() is None else False
            if p.poll() is None:
                p.kill()
            p.wait()
        if ok or ok == "":
            return ok
        util.warn("lock screen: Plasma's greeter didn't open %s: %s", given["url"] if given else "Atom's",
                  " | ".join(log.read_text(errors="replace").strip().splitlines()[-4:]) or f"exit {p.returncode}")
        return False


def try_out(exe, seconds=8):
    """Does Plasma's greeter open Atom's plugin?"""
    return _testing(exe, {"QT_QUICK_BACKEND": "software"}, seconds, lambda said: True if READY in said else None)


BEAT = "ATOM lock beat "                # and what it says every second of a trial: does it draw, the face's Loader, is it no face
BEATS = 2                               # that many with the face there, one after the other: it loaded, and goes on answering
BLIND = "false 0 false"                 # nothing is drawn: no graphics off screen here


def try_face(exe, given, seconds=12):
    """Does the greeter show the face of `given` (the lock screen's data) and go on? "": there's no telling here."""
    def answer(said):
        beats = [ln.partition(BEAT)[2].strip() for ln in said.splitlines() if BEAT in ln]
        if len(beats) > 4 and set(beats) == {BLIND}:
            return ""
        now = [b for b in beats if b != BLIND]
        return None if len(now) < BEATS else set(now) == {"true 1 false"}
    return _testing(exe, {"QT_QUICK_BACKEND": "rhi", "QSG_RHI_BACKEND": "opengl"}, seconds, answer, given)


def fits(f, screens):
    """Can the lock screen wear the face `f`? Atom's own can; somebody else's is tried first, once per version of it and of the
    greeter (the answer's on file). A few seconds."""
    if f.addon.own or not (exe := greeter()):
        return True
    was, of = util.load_json(WORKS, {}) or {}, addons.store.digest(f.addon.folder) + _stamp(exe)
    if (tried := was.get("face") or {}).get("of") != of or tried.get("key") != f.key:
        one = dict(next(iter(screens.values())), trial=True)
        trial = lambda x: try_face(exe, {"face": x.key, "url": x.file.as_uri(), "main": "", "screens": {"": one}})
        said = trial(f)
        if said == "" or not said and not trial(faces()[0]):        # (Atom's own doesn't draw here either: it's not the face)
            return True
        util.save_json(WORKS, was | {"face": (tried := {"of": of, "key": f.key, "name": f.name, "ok": said})})
    return tried["ok"]


def refused(cfg=None):
    """Why the lock screen doesn't wear the face it should, in words; "": it does."""
    tried = (util.load_json(WORKS, {}) or {}).get("face") or {}
    return f"{tried['name']} didn't open there on a try, or didn't answer any more: {faces()[0].name} shows instead" if tried.get("key") == current(cfg) and tried.get("ok") is False else ""


def works():
    """try_out(), once per greeter and version of ours (the answer's on file)."""
    exe = greeter()
    if not exe:
        return False
    stamp, was = _stamp(exe), util.load_json(WORKS, {}) or {}
    if was.get("stamp") != stamp:
        was |= {"stamp": stamp, "ok": try_out(exe)}
        util.save_json(WORKS, was)
    return bool(was.get("ok"))


def ensure(cfg=None):
    """Plasma's lock screen as the settings want it. With a greeter Atom's plugin wasn't tried with yet, Plasma's own
    picture goes back first. Returns whether Atom's is on."""
    from . import kde
    want = on(cfg) and DATA.is_file()
    exe = greeter() if want else None
    if want and (not exe or (util.load_json(WORKS, {}) or {}).get("stamp") != _stamp(exe)):
        kde.kde_set("kscreenlockerrc", plasma_keys(False))
    want = want and works()
    kde.kde_set("kscreenlockerrc", plasma_keys(want))
    return want


# ---------------------------------------------------------------------------------------------- choosing

def sync(cfg=None):
    """The whole of it, from the settings, the screens and their palettes as they are now: the data, the depth job where
    a picture has no depth yet, and Plasma's side. (Seconds for a new wallpaper: theming leaves it to `start()`.)"""
    from . import screens
    cfg = util.settings() if cfg is None else cfg
    with util.locked("lockscreen"):
        if on(cfg):
            ss = screens.screens(cfg)
            pals = {s["name"]: util.load_json(STATE / f"palette-{s['name']}.json") for s in ss}
            publish(ss, {n: p for n, p in pals.items() if isinstance(p, dict) and "primary" in p}, cfg)
            ask_depth(cfg)
        return ensure(cfg)


def start(cfg=None):
    """sync() in the background, gently: after a theming, a change of screens, an update of Plasma."""
    if not on(cfg):
        return
    import subprocess
    try:
        subprocess.Popen(["nice", "-n", "10", str(ROOT / "rice.py"), "lockscreen", "sync"], stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    except OSError as e:
        util.warn("lock screen: %s", e)


def ask_depth(cfg=None):
    """Start the depth job for what of the lock screen's pictures hasn't been read yet."""
    if not depth_on(cfg):
        return False
    ss = [_screen(d, n) for n, d in (_last().get("screens") or {}).items() if Path(d["original"]).is_file()]
    return depth.request([s for s in ss if depth.lacks(s["image"], s, planes(s["image"], s, cfg))])


def info(cfg=None):
    """For the Customize page: the face in use, what the depth effect costs (its cards draw what's in LAST)."""
    cfg = util.settings() if cfg is None else cfg
    was = util.load_json(WORKS, {}) or {}
    return {"current": current(cfg), "depth": depth_on(cfg), "installed": depth.info(cfg)["installed"],
            "refused": "This version of Plasma didn't open Atom's lock screen when Atom tried it, so Plasma's own is up. Atom tries again after the next "
                       "update of either." if on(cfg) and was.get("ok") is False else f"{why}." if (why := refused(cfg)) else "",
            "last": str(LAST)}


def doctor():
    """[(ok, what, fix)] for rice.py doctor."""
    from . import kde
    if not on():
        return []
    have = kde.kde_read(HOME / ".config/kscreenlockerrc").get(("Greeter",), {}).get("WallpaperPlugin")
    was = util.load_json(WORKS, {}) or {}
    exe = greeter()
    out = [(have == PLUGIN, "the lock screen is Atom's", "atom lockscreen " + current())]
    if exe and was.get("stamp") == _stamp(exe):
        out.append((bool(was.get("ok")), "Plasma's lock screen opens Atom's part of it", "see ~/.local/state/rice/rice.log"))
    if why := refused():
        out.append((False, f"the lock screen's face: {why}", "atom lockscreen NAME for another; ~/.local/state/rice/rice.log says more"))
    return out


def main(args):
    """`atom lockscreen sync` (the face and its depth are settings: `atom lockscreen [NAME | depth on|off|auto]`)."""
    if args == ["sync"]:
        sync()
        return 0
    return "atom lockscreen [" + "|".join([*(t.key for t in faces()), PLASMA]) + "] | depth on|off|auto"
