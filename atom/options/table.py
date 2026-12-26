"""Every setting Atom has, declared once. The defaults, the checks, `atom set`, undo, the saved looks, the shell's own reading
(qml/Atom/options.js) and the pages all come from here. A new one = a line here and the place that uses it.

A setting's name is its place in settings.json: "desk.date" is {"desk": {"date": ...}}, and what one screen has of its own is
under screens.<its display id>. Everywhere the same: this screen's own, else everybody's, else the default.

What isn't written here one by one comes from the thing's own manifest (families(), below): a module's options
(modules.<id>.config.<key>), a material's parameters (materials.<id>.<param>).

The taskbars aren't here: each is Plasma's own object with its own configuration (atom/bar.py)."""
from dataclasses import dataclass

from .. import lights, tokens
from .kinds import Choice, Colour, Data, Installed, Kind, Number, Switch, Text

# whose it is
ALL = "all"         # one for every screen
EACH = "each"       # every screen's, and a screen can have its own
OWN = "own"         # each screen's alone (what goes with its wallpaper)
# what it's part of
LOOK = "look"       # how the desk looks: a saved look keeps it, undo brings it back
DESK = "desk"       # how the desk behaves: undo brings it back


@dataclass(frozen=True)
class Option:
    path: str
    kind: Kind
    default: object
    name: str               # what it's called on a page
    line: str = ""          # what it does, in a line
    said: str = ""          # what a change of it is a change of: "the clock's date"
    words: str = ""         # other words a person looks for
    whose: str = ALL
    part: str = ""
    store: str = "settings"     # where it's kept (stores.py)
    key: str = ""               # ... and its name there, where it has another
    applies: str = ""           # what a change of it runs (effects.py); "": what shows it reads it live

    def __post_init__(self):
        if not self.said:
            object.__setattr__(self, "said", self.name[:1].lower() + self.name[1:])


# ---------------------------------------------------------------- what's installed, for the choices that depend on it
def _faces():
    from .. import deskclock
    return {f["id"]: f["name"] for f in deskclock.styles()}


def _lock_faces():
    from .. import lock
    return {f["id"]: f["name"] for f in lock.faces()} | {lock.PLASMA: "Plasma's own"}


def _rings():
    from .. import selectors
    return {s["id"]: s["name"] for s in selectors.discover()}


def _materials():
    from .. import materials
    return {i: materials.name_of(i) for i in materials.ids()}


def _key_materials():
    from .. import material_kit
    return {"": "None"} | {i: m.get("name", i) for i, m in material_kit.infos().items() if m.get("kind") in ("opaque", "wallpaper")}


def _launchers():
    from ..util import ROOT
    d = ROOT / "plasmoids/com.viviatech.launcher/contents/ui/styles"
    names = {"atom": "Atom's"}
    more = sorted(x.name for x in d.iterdir() if (x / "Stage.qml").exists()) if d.is_dir() else []
    return {"simplified": "Simplified"} | {n: names.get(n) or n.replace("-", " ").capitalize() for n in more}


def _icons():
    from .. import icons
    return {t["id"]: t["name"] for t in icons.installed()}


def _icons_lack(v):
    from .. import icons
    return "Atom's coloured set is made of the Papirus icons: install the Papirus icon theme first" \
        if any(t["missing"] for t in icons.installed() if t["id"] == v) else ""


def _moods():
    from .. import palette
    return {"auto": "Automatic"} | {m: m.capitalize() for m in palette.MOODS}


# ---------------------------------------------------------------- the places a material lies on
# place -> (what it's called, how a change of it is said, its material as Atom has it; None: it wears another place's)
PLACES = {
    "taskbar": ("Taskbar", "the taskbar's", "solid"),
    "taskbar.docked": ("Taskbar, when a window touches it", "the docked taskbar's", None),
    "launcher": ("Launcher", "the launcher's", "matte"),
    "panels": ("Panels", "the panels'", "solid"),
    "windows": ("Windows", "the windows'", "clear"),
    "keyboard": ("Keyboard on screen", "the keyboard's", "clear"),
    "keyboard.keys": ("Its keys", "the keys'", None),
}
TINTS = ("surface", "accent", "primary", "tertiary")
FROST_MAX = 24


def _place(p, name, said, material):
    keys = p == "keyboard.keys"
    mine = dict(whose=EACH, part=LOOK, applies="materials" if p == "windows" else "")
    out = []
    if material:
        out.append(Option(f"{p}.material", Choice(_materials, "materials"), material, "Material", "What it's made of.", f"{said} material",
                          "transparent transparency opacity opaque glass blur see-through texture", whose=EACH, part=LOOK, applies="materials"))
    if keys:
        out.append(Option(f"{p}.material", Choice(_key_materials, "keyMaterials"), "", "Material", "What the keys are made of; none: a light fill.",
                          f"{said} material", "texture", **mine))
        out.append(Option(f"{p}.outline", Number(0, 1, 0.02, auto=True), "auto", "Outline", "The line around each key.", f"{said} outline", "border", **mine))
    out.append(Option(f"{p}.tint", Colour(TINTS), "", "Colour", "Over the material.", f"{said} colour", "tint color", **mine))
    out.append(Option(f"{p}.amount", Number(0, 1, 0.02, auto=True), "auto", "Colour strength", "How much of the colour lies over what's behind.",
                      f"{said} colour strength", "opacity transparency tint", **mine))
    if not keys:
        out.append(Option(f"{p}.frost", Number(0, FROST_MAX, 1, auto=True), "auto", "Frost", "How blurred what's behind it is.", f"{said} frost", "blur", **mine))
        out.append(Option(f"{p}.readable", Switch(), True, "Keep text readable", "Just enough shade behind the words.", f"{said} readable text",
                          "contrast legible accessibility", **mine))
    return out


# place -> what it has beside a part's own material: tint, amount ...
ADDS = {p: tuple(k for o in _place(p, *of) if (k := o.path[len(p) + 1:]) != "material" or not of[2]) for p, of in PLACES.items()}


def _lights(dev, said):
    d, at = lights.START[dev], dict(part=LOOK, store="lights", applies="lights")
    o = lambda key, kind, name, line, what, words="": Option(f"lights.{dev}.{key}", kind, d[key], name, line, f"{said}' {what}" if said.endswith("s") else f"{said}'s {what}",
                                                             words, key=f"{dev}.{key}", **at)
    return [
        o("on", Switch(), "Lights", "On or off.", "lights", "rgb backlight"),
        o("mode", Choice(lights.MODES), "Colours", "From a screen, or by hand.", "colours", "rgb"),
        o("style", Choice({s: lights.STYLE_NAMES[s] for s in lights.DEVICE_STYLES[dev]}), "How it shows them", "A screen's colours on the keys.", "effect", "rgb wave"),
        o("follow", Text(), "Colours from", "The screen it follows; lead: the one that colours everything.", "screen"),
        o("effect", Choice({e: n for e, n, _ in lights.EFFECTS[dev]}), "Effect", "What it does by hand.", "effect", "rgb wave"),
        o("colour", Colour(), "Colour", "One for every key.", "colour", "color"),
        o("colour2", Colour(), "The second", "From left to right it turns into this one.", "second colour", "color"),
        o("brightness", Number(0, 100, 1, "%"), "Brightness", "How bright.", "brightness"),
    ]


BUSY = {"busiest": "The busiest", "each": "One per GPU"}
WHEN = {"off": "Never", "auto": "When needed", "always": "Always"}

TABLE = [
    # ---- colours
    Option("colours.mood", Choice(_moods), "auto", "Mood", "The same picture, read another way.", "the mood", "dark mode light mode night black white",
           OWN, LOOK, "colours", "mood", "theme"),
    Option("colours.primary", Colour(), "", "First accent", "In place of the wallpaper's.", "the first accent", "color highlight", OWN, LOOK, "colours", "primary", "theme"),
    Option("colours.secondary", Colour(), "", "Second accent", "In place of the wallpaper's.", "the second accent", "color", OWN, LOOK, "colours", "secondary", "theme"),
    Option("colours.tertiary", Colour(), "", "Third accent", "In place of the wallpaper's.", "the third accent", "color", OWN, LOOK, "colours", "tertiary", "theme"),
    Option("colours.strength", Number(0.3, 1.5, 0.05), 1.0, "How strong they are", "Down for calm, up for neon.", "the accents' strength",
           "saturation contrast vivid intensity", OWN, LOOK, "colours", "intensity", "theme"),
    Option("colours.keep", Switch(), False, "Keep my colours", "Else a new wallpaper brings its own.", "what a new wallpaper does to your colours", whose=EACH),
    Option("colours.dark", Number(0, 0.2, 0.01), 0.0, "Darker", "The dark behind everything, down to black. Not in Light.", "the darkness",
           "black oled amoled background surface", part=LOOK, applies="theme"),
    Option("colours.blue", Number(0, 1), 0.6, "Night blue in it", "The Soft mood's dark, turned a little towards blue.", "the night blue",
           "tint indigo surface", part=LOOK, applies="theme"),
    Option("colours.light", Switch(), True, "Light pictures turn it all light", "Else they're worn in the dark too.", "what a light picture does",
           "dark mode light mode white", part=LOOK, applies="theme"),
    # ---- sizes
    Option("ui.size", Number(0.5, 3.5), 1.0, "Size", "Of all that Atom draws on the desk. Each part can still have its own.", "the size",
           "zoom scale bigger smaller ui accessibility", EACH, LOOK, applies="size"),
    Option("ui.fit", Switch(), True, "Fit each screen by itself", "From how fine its pixels are and how far away you sit.", "the size of each screen",
           "automatic scale dpi", part=LOOK, applies="size"),
    # ---- the desktop
    Option("desk.clock", Choice(_faces), "quiet", "Clock", "How the desktop's clock looks.", "the desktop's clock", "face style time", part=LOOK, applies="desk"),
    Option("desk.date", Choice({"auto": "Automatic", "short": "Short", "long": "Full", "off": "Hidden"}), "auto", "Date",
           "Automatic: long where there's room.", "the clock's date", part=LOOK),
    Option("desk.backing", Choice(WHEN), "auto", "Its background", "A soft frost behind it, only where the picture is too busy to read on.", "the clock's background",
           "backing shade transparent", part=LOOK),
    Option("desk.music", Switch(), True, "Music", "What's playing, on the desktop.", "music on the desktop", "song media", part=LOOK, applies="desk"),
    Option("desk.media", Text(), "", "Music's screen", "The screen that has the music card and what the modules add; none: Atom picks one.", "the music's screen",
           part=DESK, applies="desk"),
    # ---- the taskbar
    Option("taskbar.follow", Switch(), True, "Follow the pointer", "One set of islands, on the screen you use; the others rest.", "where the islands are", part=DESK),
    Option("taskbar.new", Switch(), True, "On new screens", "A screen plugged in for the first time gets a taskbar.", "new screens' taskbar", part=DESK),
    Option("taskbar.gpus", Choice(BUSY), "busiest", "GPU rings", "One ring for whichever works hardest, or a ring each.", "the GPU rings", "graphics card meter", part=LOOK),
    # ---- the strip at the top
    Option("strip.size", Number(0.6, 2), 1.05, "Size", "Of what opens from it.", "the top strip's size", "zoom top bar", part=LOOK, applies="strip"),
    Option("strip.show", Switch(), True, "Show it", "Before you touch the edge.", "the top strip", "hide top bar", part=DESK, store="strip", key="showStrip"),
    Option("strip.look", Choice({"pills": "Pills", "line": "A line"}), "pills", "It shows", "A pill for each window, or one line.", "the top strip's look",
           part=DESK, store="strip", key="glimpseStyle"),
    Option("strip.height", Number(3, 16, 1, "px"), 8, "Thickness", "How thick it is at rest.", "the top strip's thickness", part=DESK, store="strip", key="stripHeight"),
    Option("strip.names", Switch(), False, "App names", "Beside each icon.", "the top strip's names", part=DESK, store="strip", key="showNames"),
    Option("strip.pictures", Switch(), True, "Window pictures", "Live, under the app you point at.", "the top strip's pictures", "thumbnails preview",
           part=DESK, store="strip", key="thumbnails"),
    Option("strip.music", Switch(), True, "Music", "What's playing, at the right.", "music on the top strip", part=DESK, store="strip", key="showMedia"),
    Option("strip.order", Choice({"name": "Name", "screen": "Screen", "recent": "Last used"}), "name", "Apps in order of", "By name, they stay where they are.",
           "the top strip's order", part=DESK, store="strip", key="order"),
    Option("strip.hold", Number(100, 3000, 50, "ms"), 700, "Wait over a full screen", "How long the pointer rests before it opens over a game.",
           "how long the top strip waits", "delay games", part=DESK, store="strip", key="dwellDelay"),
    # ---- the launcher
    Option("launcher.style", Choice(_launchers), "simplified", "Style", "Two different launchers.", "the launcher", part=LOOK),
    Option("launcher.size", Number(0.6, 2), 1.0, "Size", "Its own: the desk's size doesn't change it.", "the launcher's size", "zoom bigger", part=LOOK),
    # ---- what lies on what
    *(o for p, (name, said, mat) in PLACES.items() for o in _place(p, name, said, mat)),
    Option("mixes", Data({}), {}, "Mixes", "Materials with what a place adds to them, under a name.", "your mixes", part=DESK),
    # ---- the keyboard on screen (a controller's, a touch screen's)
    Option("keyboard.size", Number(0.6, 1.5), 1.0, "Size", "How big its keys are.", "the keyboard's size", whose=EACH),
    Option("keyboard.x", Number(0, 1, 0.001, auto=True), "auto", "Place, sideways", "A share of the room around it.", "the keyboard's place", whose=EACH),
    Option("keyboard.y", Number(0, 1, 0.001, auto=True), "auto", "Place, up and down", "A share of the room around it.", "the keyboard's place", whose=EACH),
    # ---- motion, icons, lights, the lock screen
    Option("motion.ring", Choice(_rings), "fade", "It goes by", "What shows where the keys or the controller are.", "the selection ring",
           "selector controller highlight gamepad focus", part=LOOK),
    Option("icons.set", Installed(_icons, _icons_lack), "Papirus-Rice", "Set", "Every app and file.", "the icons", "theme", part=LOOK, applies="icons"),
    *(o for dev, said in lights.DEVICES.items() for o in _lights(dev, said)),
    Option("lock.face", Choice(_lock_faces), "monument", "Face", "KDE keeps the locking and the password in all of them.", "the lock screen", "clock screensaver",
           part=LOOK, applies="lock"),
    Option("lock.depth", Choice({"auto": "As the desktop's", "on": "On", "off": "Off"}), "auto", "Depth", "What's near stands in front of the time.",
           "the lock screen's depth", part=LOOK, applies="lock"),
    # ---- what isn't the look
    Option("wallpaper.folder", Text(), "", "Your pictures", "The folder they're in; none: Wallpapers in your Pictures.", "the pictures' folder"),
    Option("wallhaven.queries", Data([]), [], "What to look for", "One of these is looked for when nothing is asked."),
    Option("wallhaven.categories", Text("[01]{3}", "three digits: general, anime, people, each 0 or 1"), "010", "Kinds of pictures"),
    Option("wallhaven.exclude", Data([]), ["anime girls"], "What to leave out"),
    Option("terminal.font", Text(), tokens.TOKENS["font"]["mono"], "Terminal's font"),
    Option("terminal.size", Number(6, 32, 0.5, "pt"), 11, "Terminal's text size"),
    Option("terminal.opacity", Number(0, 1), 0.85, "Terminal's background", "How much of it hides what's behind."),
    Option("terminal.padding", Number(0, 64, 1, "px"), tokens.TOKENS["space"]["lg"], "Room around the terminal's text"),
    Option("control.order", Data([]), [], "The Control Center's order"),
    Option("control.hidden", Data([]), [], "What the Control Center leaves out"),
    Option("weather.city", Text(), "", "City", "Of the weather and the holidays; none: where the system says you are.", applies="weather"),
    Option("calendar.holidays", Text(), "auto", "Holidays", "A country's (pt, de_by), none, or auto: where you are.", applies="calendar"),
    Option("calendar.municipal", Text(), "auto", "City holiday", "A city's own day off; none, or auto: yours.", applies="calendar"),
    Option("tv_focus.tv", Text(), "", "The TV", "The screen TV focus keeps lit; none: the one that is a TV."),
    Option("tv_focus.rgb", Switch(), False, "Dark keyboards", "The keyboards' lights go out with TV focus."),
    Option("updates.channel", Choice({"auto": "As this copy came", "stable": "Stable", "beta": "Beta", "alpha": "Alpha"}), "auto", "Updates", "Which releases you get."),
    Option("pad.mode", Choice({"auto": "Automatic", "desktop": "Desktop", "game": "Game"}), "auto", "The controller", "What it does: Atom's pointer, or the game's own."),
    Option("pad.speed", Number(50, 20000, 10, "px/s"), 1700, "Pointer speed", "With the stick all the way."),
    Option("pad.scroll", Number(1, 200, 1), 18, "Scrolling speed", "With the stick all the way."),
    Option("pad.deadzone", Number(0.01, 0.9, 0.01), 0.14, "Dead zone", "How far a stick moves before it counts."),
    Option("pad.osk_auto", Switch(), True, "Keyboard by itself", "It opens when a text field has the focus."),
    Option("pad.osk_position", Choice({"bottom": "Low", "top": "High"}), "bottom", "Where the keyboard opens"),
    Option("gamekeeper.notify", Switch(), True, "Tell me", "What it finds or does, as a notification.", applies="gamekeeper"),
    Option("gamekeeper.driver_notice", Switch(), True, "New graphics driver", "Say when it changed: every shader cache starts over.", applies="gamekeeper"),
    Option("gamekeeper.cache_watch", Switch(), True, "Watch the shader cache", "Steam's, past 4 GiB: tell, and give your games one each.", applies="gamekeeper"),
    Option("gamekeeper.proton_autoupdate", Switch(), False, "Keep Proton new", "DW-Proton Latest follows its releases; the old one stays.", applies="gamekeeper"),
    Option("gamekeeper.nvidia_cache_env", Switch(), False, "Bigger NVIDIA cache", "One that's never pruned, from the next login.", applies="gamekeeper"),
    Option("gamekeeper.performance", Switch(), True, "Performance mode", "Games run with the system's, where it has one.", applies="gamekeeper"),
    Option("gamekeeper.session_log", Switch(), True, "Session log", "The graphics card, the processor and the shaders while you play.", applies="gamekeeper"),
    Option("gamekeeper.fps_log", Switch(), False, "Frame log", "MangoHud's, with nothing on screen.", applies="gamekeeper"),
    Option("battery_saver.power_profile", Switch(), True, "Power profile", "The computer saves power."),
    Option("battery_saver.keyboard_lights", Switch(), True, "Keyboard lights", "They go out."),
    Option("battery_saver.laptop_screen", Switch(), True, "Laptop screen", "It refreshes at 60 Hz."),
    Option("battery_saver.auto_start", Switch(), False, "By itself", "It starts when the charger is unplugged."),
]
BY_PATH = {o.path: o for o in TABLE}

# ---------------------------------------------------------------- what the things themselves declare
MODES = {"auto": "Automatic", "on": "On", "off": "Off"}


def of_manifest(e):
    """The kind an option of a manifest has (modules.py's schema)."""
    t = e.get("type")
    if t == "bool":
        return Switch()
    if t == "choice":
        return Choice({o["value"]: o["label"] for o in e["options"]})
    if t in ("int", "number"):
        return Number(e["min"], e["max"], e["step"], e["unit"])
    if t == "data":
        return Data(e["default"] if isinstance(e.get("default"), (list, dict)) else {})
    return Text()


def of_module(m):
    """A module's (modules.py): whether it's on, then what its manifest declares."""
    seen = DESK if m["plasmoid"] or m["desk"] or any(o["look"] for o in m["schema"]) else ""      # (one there is something of to see)
    return [Option(f"modules.{m['id']}.mode", Choice(MODES), "auto", m["name"], m["subtitle"], m["name"], part=seen, applies="module")] + [
        Option(f"modules.{m['id']}.config.{o['key']}", k := of_manifest(o), o["default"] if k.near(o["default"]) is not None else k.empty, o["label"], o["desc"],
               f"{m['name']}: {o['label']}", part=seen, applies="desk" if m["desk"] else "") for o in m["schema"]]


def _a_module(mid):
    from .. import modules
    return modules.get(mid)


def _modules():
    from .. import modules
    return modules.discover()


def _material(i):
    return [Option(f"materials.{i['id']}.{p['id']}", Number(p["min"], p["max"], p["step"]), p["default"], p["name"], "", f"{i['name']}: {p['name']}",
                   part=LOOK, applies="materials") for p in i["params"]]


def _all_materials():
    from .. import material_kit
    return [i | {"id": mid} for mid, i in material_kit.infos().items()]


# prefix -> (the options of a thing, the thing called so (None: none is), all of them)
FAMILIES = {"modules.": (of_module, _a_module, _modules),
            "materials.": (_material, lambda mid: next((i for i in _all_materials() if i["id"] == mid), None), _all_materials)}


def find(path):
    """The setting called `path`, None when there's none."""
    if path in BY_PATH:
        return BY_PATH[path]
    for prefix, (of, one, _) in FAMILIES.items():
        if path.startswith(prefix):
            thing = one(path[len(prefix):].partition(".")[0])
            return next((o for o in of(thing) if o.path == path), None) if thing else None
    return None


def every():
    """All of them, what the installed things declare included."""
    return TABLE + [o for of, _, all_of in FAMILIES.values() for thing in all_of() for o in of(thing)]
