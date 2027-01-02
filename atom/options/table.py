"""Every setting Atom has, declared once. The defaults, the checks, `atom set`, undo, the saved looks, the shell's own reading
(qml/Atom/options.js) and the pages all come from here. A new one = a line here and the place that uses it.

A setting's name is its place in settings.json: "strip.look" is {"strip": {"look": ...}}, and what one screen has of its own is
under screens.<its display id>. Everywhere the same: this screen's own, else everybody's, else the default.

What an add-on has to set, Atom's own ones too, is in its addon.json (of_addon(), below): modules.<id>.config.<option>, and for a
thing it brings <materials, faces, rings, figures, desk>.<the thing>.<option>.

The taskbars aren't here: each is Plasma's own object with its own configuration (atom/bar.py)."""
import re
from dataclasses import dataclass, replace

from .. import lights, tokens
from .kinds import Choice, Colour, Data, Font, Hour, Installed, Kind, Number, Switch, Text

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
    # what a page does with it
    group: str = ""             # the heading it stands under
    hint: str = ""              # what an empty text field says
    hidden: bool = False        # no page shows it (what only its own code writes)
    look: bool = False          # it changes what you see: the Customize page's; the rest: Atom Settings'
    shown: tuple = ()           # a number that stands for a thing: what each is called, from the first on

    def __post_init__(self):
        if not self.said:
            object.__setattr__(self, "said", self.name[:1].lower() + self.name[1:])


# ---------------------------------------------------------------- what's installed, for the choices that depend on it
def things_of(kind, ok=lambda t: True):
    """The things of a kind there are (atom/addons), by name."""
    def of():
        from .. import addons
        return {t.key: t.name for t in addons.things(kind) if ok(t)}
    return of


def _lock_faces():
    from .. import lock
    return things_of("face", lambda t: "lock" in t["where"])() | {lock.PLASMA: "Plasma's own"}


def _key_materials():
    return {"": "None"} | things_of("material", lambda t: t["ground"] in ("opaque", "wallpaper"))()


def _icons():
    from .. import icons
    return {t["id"]: t["name"] for t in icons.installed()}


def _icons_lack(v):
    from .. import icons
    return "Atom's coloured set is made of the Papirus icons: install the Papirus icon theme first" \
        if any(t["missing"] for t in icons.installed() if t["id"] == v) else ""


def _sounds():
    from .. import sounds
    return sounds.installed()


def _pointers():
    from .. import pointers
    return pointers.names()


def _frames():
    from . import kdekeys
    return kdekeys.frames()


def _app_styles():
    from .. import apps
    return apps.styles()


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
    keys, docked = p == "keyboard.keys", p == "taskbar.docked"
    mine = dict(whose=EACH, part=LOOK, applies="materials" if p == "windows" else "")
    out = []
    if material:
        out.append(Option(f"{p}.material", Choice(things_of("material"), "materials", things="material"), material, "Material", "What it's made of.", f"{said} material",
                          "transparent transparency opacity opaque glass blur see-through texture", whose=EACH, part=LOOK, applies="materials"))
    if keys:
        out.append(Option(f"{p}.material", Choice(_key_materials, "keyMaterials", things="material"), "", "Material", "What the keys are made of; none: a light fill.",
                          f"{said} material", "texture", **mine))
        out.append(Option(f"{p}.outline", Number(0, 1, 0.02, auto=True), "auto", "Outline", "The line around each key.", f"{said} outline", "border", **mine))
    out.append(Option(f"{p}.tint", Colour(TINTS, auto=docked), "auto" if docked else "", "Colour", "Over the material.", f"{said} colour", "tint color", **mine))
    out.append(Option(f"{p}.amount", Number(0, 1, 0.02, auto=True), "auto", "Colour strength", "How much of the colour lies over what's behind.",
                      f"{said} colour strength", "opacity transparency tint", **mine))
    if not keys:
        out.append(Option(f"{p}.frost", Number(0, FROST_MAX, 1, auto=True), "auto", "Frost", "How blurred what's behind it is.", f"{said} frost", "blur", **mine))
        out.append(Option(f"{p}.readable", Switch(auto=docked), "auto" if docked else True, "Keep text readable", "Just enough shade behind the words.", f"{said} readable text",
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


# (moment, does it make a sound at first, where it's kept, its name, when, "the sound of ...", other words)
SOUNDS = (
    ("login", False, "kde", "Signing in", "When the desktop is there.", "signing in", "startup login"),
    ("notice", False, "settings", "Notification", "When one comes in.", "a notification", "message"),
    ("plugged", True, "kde", "Plugged in", "The charger.", "the charger plugged in", "power"),
    ("unplugged", True, "kde", "Unplugged", "The charger.", "the charger unplugged", "power"),
    ("device", True, "kde", "A device", "Plugged in or pulled out.", "a device", "usb disk"),
    ("trash", True, "kde", "Trash emptied", "", "the trash emptied", "bin"),
    ("error", True, "kde", "An error", "When something fails.", "an error", "warning"),
    ("done", False, "settings", "Finished", "When something long is done.", "something finished", "copy job"),
    ("battery", True, "kde", "Battery low", "Low, and nearly empty.", "a low battery", "power"),
    ("shot", False, "kde", "Screenshot", "When one is taken.", "a screenshot", "camera"),
    ("level", True, "kde", "Volume", "As you turn it.", "the volume", "loud"),
    ("logout", False, "kde", "Signing out", "When the desktop goes.", "signing out", "logout"),
)
# (what it is, its name, the line, "whether ... the colours", other words): what takes the wallpaper's colours along
FOLLOW = (
    ("terminal", "Terminal", "Konsole, Alacritty and what runs in them.", "the terminal follows", "konsole alacritty console"),
    ("editor", "Code editor", "VS Code.", "the editor follows", "vs code vscode"),
    ("browser", "Browser", "Zen's own frame, not the pages.", "the browser follows", "zen firefox"),
    ("btop", "System monitor", "btop.", "btop follows", "monitor"),
    ("game", "Game overlay", "MangoHud.", "MangoHud follows", "mangohud fps overlay"),
)
BUSY = {"busiest": "The busiest", "each": "One per GPU"}

TABLE = [
    # ---- colours
    Option("colours.mood", Choice(_moods), "auto", "Mood", "The same picture, read another way.", "the mood", "dark mode light mode night black white",
           OWN, LOOK, "colours", "mood", "theme"),
    Option("colours.primary", Colour(), "", "First accent", "In place of the wallpaper's.", "the first accent", "color highlight", OWN, LOOK, "colours", "primary", "theme"),
    Option("colours.secondary", Colour(), "", "Second accent", "In place of the wallpaper's.", "the second accent", "color", OWN, LOOK, "colours", "secondary", "theme"),
    Option("colours.tertiary", Colour(), "", "Third accent", "In place of the wallpaper's.", "the third accent", "color", OWN, LOOK, "colours", "tertiary", "theme"),
    Option("colours.strength", Number(0.3, 1.5, 0.05), 1.0, "Accent strength", "Down for calm, up for neon.", "the accents' strength",
           "saturation contrast vivid intensity", OWN, LOOK, "colours", "intensity", "theme"),
    Option("colours.keep", Switch(), False, "Keep my colours", "Else a new wallpaper brings its own.", "what a new wallpaper does to your colours", whose=EACH, part=DESK),
    Option("colours.dark", Number(0, 0.2, 0.01), 0.0, "Darker", "The dark behind everything, down to black. Not in Light.", "the darkness",
           "black oled amoled background surface", part=LOOK, applies="theme"),
    Option("colours.blue", Number(0, 1), 0.6, "Blue tint in Soft", "Turns the Soft mood's dark background slightly towards blue.", "the blue tint in Soft",
           "tint indigo surface night blue", part=LOOK, applies="theme"),
    Option("colours.light", Switch(), True, "Light pictures turn it all light", "Else they're worn in the dark too.", "what a light picture does",
           "dark mode light mode white", part=LOOK, applies="theme"),
    # ---- sizes
    Option("ui.size", Number(0.5, 3.5), 1.0, "Size", "Of all that Atom draws on the desk. Each part can still have its own.", "the size",
           "zoom scale bigger smaller ui accessibility", EACH, LOOK, applies="size"),
    Option("ui.fit", Switch(), True, "Fit each screen by itself", "From how fine its pixels are and how far away you sit.", "the size of each screen",
           "automatic scale dpi", part=LOOK, applies="size"),
    # ---- the desktop
    # (what each of them has to set is in its addon.json, like anybody's: desk.<which>.<option>, atom/desk)
    Option("desk.widgets", Data([]), ["clock", "music"], "Widgets", "What stands on the desktop.", "the desktop's widgets", "clock music weather agenda", EACH, LOOK, applies="desk"),
    Option("desk.media", Text(), "", "Music's screen", "The screen that has the music card and the figures; none: Atom picks one.", "the music's screen",
           part=DESK, applies="desk"),
    Option("clock.hours", Choice({"region": "As your region", "24": "14:05", "12": "2:05 PM"}), "region", "Hours", "On every clock Atom draws: the taskbar's, the desktop's, the lock screen's.",
           "the clocks' hours", "24 hour 12 am pm time format", part=DESK, applies="hours"),
    # ---- the taskbar
    Option("taskbar.follow", Switch(), True, "Follow the pointer", "One set of islands, on the screen you use; the others rest.", "where the islands are", part=DESK),
    Option("taskbar.gpus", Choice(BUSY), "busiest", "GPU rings", "One ring for whichever works hardest, or a ring each.", "the GPU rings", "graphics card meter", part=LOOK),
    # ... and its widgets, each on its own sheet there; a screen can have its own
    Option("taskbar.launcher.mark", Choice({"atom": "Atom's", "os": "Your system's", "yours": "Yours"}), "atom", "Its mark", "The picture on the button.", "the launcher button's mark",
           "logo icon distro emblem start", EACH, LOOK),
    Option("taskbar.launcher.own", Text(takes="an icon's name, or a picture's path"), "", "Your picture", "From the icons, or a file of yours.", "the launcher button's picture",
           "logo icon image", EACH, LOOK),
    Option("taskbar.launcher.opens", Choice({"home": "Home", "apps": "Apps", "last": "Where you were"}), "home", "Opens on", "The page the launcher starts on.",
           "the page the launcher opens on", "first page start", EACH, DESK),
    Option("taskbar.windows", Choice({"drawer": "In the app drawer", "bar": "On the taskbar", "both": "Both"}), "drawer", "Open windows", "On the taskbar: their apps' icons after your pinned ones, and no drawer.",
           "where the open windows are", "classic windows like task manager running apps hide drawer off", EACH, DESK),
    Option("taskbar.pins.run", Choice({"dots": "Dots", "glow": "Glow", "underline": "Line"}), "dots", "Open apps", "How an open app is marked.", "how open apps are marked",
           "running indicator", part=LOOK, store="strip", key="launcherMark"),
    Option("taskbar.pins.badge", Switch(), True, "Unread counts", "A small count on an app with news.", "the counts on the app icons", "badges notifications", EACH, DESK),
    Option("taskbar.pins.fold", Switch(), True, "Fold when short", "Too little room: the pins go into one folder. Off: they get smaller.", "whether the app icons fold",
           "overflow narrow", EACH, DESK),
    Option("taskbar.sys.cpu", Switch(), True, "Processor", "A ring that fills with its load.", "the processor's ring", "cpu", EACH, LOOK),
    Option("taskbar.sys.mem", Switch(), True, "Memory", "A ring that fills with what's used.", "the memory's ring", "ram", EACH, LOOK),
    Option("taskbar.sys.gpu", Switch(), True, "Graphics", "A ring that fills with its load.", "the graphics card's ring", "gpu nvidia amd", EACH, LOOK),
    Option("taskbar.tray.bell", Switch(), True, "Notifications", "A bell, while some wait in their panel.", "the bell on the taskbar", "bell", EACH, DESK),
    Option("taskbar.tray.mic", Switch(), True, "Microphone", "While something listens.", "the microphone on the taskbar", "recording", EACH, DESK),
    Option("taskbar.tray.wifi", Switch(), True, "Network", "Wi-Fi or a cable.", "the network on the taskbar", "internet wifi", EACH, DESK),
    Option("taskbar.tray.bt", Switch(), True, "Bluetooth", "While something is connected.", "Bluetooth on the taskbar", "headphones", EACH, DESK),
    Option("taskbar.tray.vol", Switch(), True, "Sound", "Roughly how loud, or off.", "the sound on the taskbar", "volume speaker", EACH, DESK),
    Option("taskbar.tray.bat", Switch(), True, "Battery", "Where there is one.", "the battery on the taskbar", "charge power", EACH, DESK),
    Option("taskbar.tray.apps", Choice({"stack": "One stack", "all": "Each one", "hide": "Hidden"}), "stack", "Quiet apps",
           "Apps that run without a window. Hidden: only in the notifications' panel.", "the quiet apps on the taskbar", "system tray background", EACH, DESK),
    Option("taskbar.tray.opens", Choice({"full": "Control Center", "small": "The small one"}), "full", "A click opens", "The small one has sound, brightness and four switches.",
           "what the system icons open", "quick settings", EACH, DESK),
    Option("taskbar.power.opens", Choice({"page": "The power page", "lock": "It locks"}), "page", "A click", "Holding it always opens the power page.", "what the power button does",
           "lock shut down", EACH, DESK),
    Option("taskbar.clock.date", Choice({"short": "Short", "long": "Long", "off": "Off"}), "short", "Date", "The day, dim, before the time.", "the taskbar clock's date",
           "weekday month", EACH, LOOK),
    Option("taskbar.clock.secs", Switch(), False, "Seconds", "Counts them too.", "the taskbar clock's seconds", "", EACH, LOOK),
    # ---- the app drawer: the open windows of every screen, along an edge that has no taskbar (its names inside stay "strip")
    Option("strip.edge", Choice({"top": "Top", "bottom": "Bottom", "left": "Left", "right": "Right"}), "top", "Edge", "Any side of the screen but the taskbar's. Where that has it, it's across from it.",
           "the app drawer's edge", "side position place move", part=DESK, store="strip", key="edge"),
    Option("strip.size", Number(0.6, 2), 1.05, "Size", "Of what opens from it.", "the app drawer's size", "zoom open windows", part=LOOK, applies="strip"),
    Option("strip.show", Switch(), True, "Show it", "Before you touch the edge.", "the app drawer at rest", "hide strip open windows", part=DESK, store="strip", key="showStrip"),
    Option("strip.look", Choice({"pills": "Pills", "line": "A line"}), "pills", "It shows", "A pill for each window, or one line.", "the app drawer's look",
           part=DESK, store="strip", key="glimpseStyle"),
    Option("strip.height", Number(3, 16, 1, "px"), 8, "Thickness", "How thick it is at rest.", "the app drawer's thickness", part=DESK, store="strip", key="stripHeight"),
    Option("strip.names", Switch(), False, "App names", "Beside each icon, along the top or the bottom.", "the app drawer's names", part=DESK, store="strip", key="showNames"),
    Option("strip.pictures", Switch(), True, "Window pictures", "Live, by the app you point at.", "the app drawer's pictures", "thumbnails preview",
           part=DESK, store="strip", key="thumbnails"),
    Option("strip.music", Switch(), True, "Music", "What's playing, at its end.", "music in the app drawer", part=DESK, store="strip", key="showMedia"),
    Option("strip.order", Choice({"name": "Name", "screen": "Screen", "recent": "Last used"}), "name", "Apps in order of", "By name, they stay where they are.",
           "the app drawer's order", part=DESK, store="strip", key="order"),
    Option("strip.hold", Number(100, 3000, 50, "ms"), 700, "Wait over a full screen", "How long the pointer rests before it opens over a game.",
           "how long the app drawer waits", "delay games", part=DESK, store="strip", key="dwellDelay"),
    # ---- the launcher
    Option("launcher.style", Choice(things_of("launcher"), things="launcher"), "simplified", "Style", "Two different launchers.", "the launcher", part=LOOK),
    Option("launcher.rings", Choice({"wave": "Waves", "haze": "Soft light"}), "wave", "Its rings", "What your apps stand on, in Atom's own launcher.", "the launcher's rings",
           "atom orbit wave haze look", part=LOOK),
    Option("launcher.size", Number(0.6, 2), 1.0, "Size", "Its own: the desk's size doesn't change it.", "the launcher's size", "zoom bigger", part=LOOK),
    # ---- what lies on what
    *(o for p, (name, said, mat) in PLACES.items() for o in _place(p, name, said, mat)),
    Option("mixes", Data({}), {}, "Mixes", "Materials with what a place adds to them, under a name.", "your mixes", part=DESK),
    # ---- what comes up by itself: notifications, the volume, the windows you go through; and how much the clipboard keeps
    Option("notices.corner", Choice({"bar": "By the taskbar", "tr": "Top right", "tl": "Top left", "br": "Bottom right"}), "bar", "They come in", "Where a new one shows.",
           "where notifications come in", "popup position corner toast", part=DESK),
    Option("notices.stay", Number(2, 20, 1, "s"), 6, "They stay", "Then they wait in the panel. An app can ask for a time of its own.", "how long notifications stay", "popup time duration timeout", part=DESK, store="kde"),
    Option("clipboard.keeps", Number(10, 200, 10), 20, "Keeps", "The last things you copied. A change counts from your next login.", "how much the clipboard keeps", "history length items", part=DESK, store="kde"),
    Option("clipboard.pictures", Switch(), False, "Pictures too", "And not only text. A change counts from your next login.", "pictures on the clipboard", "images screenshots", part=DESK, store="kde"),
    Option("osd.on", Switch(), True, "Show the pop-up", "While you turn the volume or the brightness, and when the like of them changes.", "the volume pop-up", "osd on screen display", part=DESK, store="kde"),
    Option("osd.place", Choice({"bottom": "Bottom", "top": "Top", "side": "Side"}), "bottom", "Where", "Of the screen you're using.", "the volume pop-up's place", "osd position", part=DESK),
    Option("osd.number", Switch(), False, "The number", "Beside the bar.", "the volume pop-up's number", "osd percent", part=DESK),
    Option("switcher.shows", Choice({"cards": "Live pictures", "names": "Names", "kde": "KDE's own"}), "cards", "Shows", "What you pick from.", "the window switcher",
           "alt tab task switcher", part=DESK, store="kde", applies="kwin"),
    Option("switcher.all", Switch(), True, "Every screen's", "Or only the ones on this screen.", "whose windows the switcher has", "alt tab monitors", part=DESK, store="kde", applies="kwin"),
    # ---- the keyboard on screen (a controller's, a touch screen's)
    Option("keyboard.size", Number(0.6, 1.5), 1.0, "Size", "How big its keys are.", "the keyboard's size", whose=EACH, part=DESK),
    Option("keyboard.x", Number(0, 1, 0.001, auto=True), "auto", "Place, sideways", "A share of the room around it.", "the keyboard's place", whose=EACH),
    Option("keyboard.y", Number(0, 1, 0.001, auto=True), "auto", "Place, up and down", "A share of the room around it.", "the keyboard's place", whose=EACH),
    # ---- motion, icons, lights, the lock screen
    Option("motion.page", Number(0.25, 2, 0.05), 1.0, "This page", "How fast Customize itself moves, whatever everything else does.", "Customize's own speed",
           "animation speed slow fast", part=DESK),
    Option("motion.ring", Choice(things_of("ring"), things="ring"), "fade", "It goes by", "What shows where the keys or the controller are.", "the selection ring",
           "selector controller highlight gamepad focus", part=LOOK),
    Option("icons.set", Installed(_icons, _icons_lack), "Papirus-Rice", "Set", "Every app and file.", "the icons", "theme", part=LOOK, applies="icons"),
    Option("icons.follow", Switch(), True, "Folders follow the wallpaper", "In its accent colour, in Atom's own set.", "the folders' colour", "color accent", part=LOOK,
           applies="icons"),
    *(o for dev, said in lights.DEVICES.items() for o in _lights(dev, said)),
    Option("lights.dark", Switch(), True, "Off when screens sleep", "The keyboards go dark once every screen turns off.", "when the keyboards go dark", "sleep off idle", part=DESK),
    Option("lock.face", Choice(_lock_faces, things="face"), "monument", "Face", "KDE keeps the locking and the password in all of them.", "the lock screen", "clock screensaver",
           part=LOOK, applies="lock"),
    Option("lock.depth", Choice({"auto": "As the desktop's", "on": "On", "off": "Off"}), "auto", "Depth", "What's near stands in front of the time.",
           "the lock screen's depth", part=LOOK, applies="lock"),
    # ---- screens
    Option("displays.new", Choice({"main": "The same as the main one", "bare": "Only a taskbar", "none": "Nothing on it"}), "main", "It starts with",
           "Its wallpaper, taskbar and widgets. One you had before gets its own back.", "what a new screen starts with", "new screen second monitor mirror", part=DESK),
    # ---- what changes by itself (atom/turns.py)
    Option("wallpaper.every", Choice({"off": "Never", "hour": "Hourly", "day": "Daily", "login": "At login"}), "off", "How often", "It changes by itself.",
           "how often the wallpaper changes", "slideshow change every rotate timer", part=DESK),
    Option("wallpaper.from", Choice({"mood": "The same mood", "some": "The starred ones", "all": "All"}), "mood", "From", "Star a picture below to pick it.",
           "which wallpapers take turns", "slideshow favourites", part=DESK),
    Option("wallpaper.order", Choice({"mix": "Shuffled", "row": "One after the other"}), "mix", "Order", "Which one is next.", "the order of the wallpapers", part=DESK),
    Option("wallpaper.each", Switch(), False, "Each screen its own", "Or the same one everywhere.", "whether each screen has its own", part=DESK),
    Option("wallpaper.rest_covered", Switch(), True, "Rest when covered", "Under a window that fills the screen, or a game, they stand still.", "whether wallpapers that move rest under a window",
           "video live animated moving", part=DESK),
    Option("wallpaper.rest_battery", Switch(), True, "Rest on battery", "They stand still to save power.", "whether wallpapers that move rest on battery", "video live animated moving power", part=DESK),
    Option("wallpaper.starred", Data([]), [], "Starred", "The pictures you starred.", "the starred pictures", part=DESK, hidden=True),
    Option("day.on", Switch(), False, "Two looks", "One while it's light, one when it's dark.", "the looks of day and night", "day night light dark auto mode schedule", part=DESK),
    Option("day.light", Text(), "", "By day", "Any of your looks.", "the look of the day", "light mode", part=DESK),
    Option("day.dark", Text(), "", "By night", "Any of your looks.", "the look of the night", "dark mode", part=DESK),
    Option("day.when", Choice({"sun": "With the sun", "times": "At these times", "hand": "By hand"}), "sun", "They swap", "By hand: with a switch in the Control Center.",
           "when the looks swap", part=DESK),
    Option("day.from", Hour(), "07:00", "Day from", "", "when the day begins", part=DESK),
    Option("day.to", Hour(), "19:00", "Night from", "", "when the night begins", part=DESK),
    # ---- what KDE keeps (kdekeys.py says which of its keys each of them is)
    Option("fonts.ui", Font(), tokens.TOKENS["font"]["ui"], "Everything", "Menus, windows, panels.", "the font", "typeface text letters", part=LOOK, store="kde", applies="fonts"),
    Option("fonts.wide", Font(), tokens.TOKENS["font"]["display"], "Titles and clocks", "The big numbers and the names of pages.", "the titles' font", "clock font typeface",
           part=LOOK, applies="fonts"),
    Option("fonts.mono", Font(mono=True), tokens.TOKENS["font"]["mono"], "Code", "Terminal and editor.", "the font of code", "monospace fixed width terminal", part=LOOK,
           store="kde", applies="fonts"),
    Option("fonts.size", Number(8, 16, 0.5, "pt"), 10, "Size", "Everywhere text is.", "the size of text", "bigger text size font size larger accessibility zoom", part=LOOK,
           store="kde", applies="fonts"),
    Option("sounds.on", Switch(), True, "Play sounds", "All of them.", "the sounds", "mute silent", part=DESK, store="kde"),
    Option("sounds.set", Installed(_sounds), "ocean", "Set", "A click plays one.", "the set of sounds", "sound theme", part=DESK, store="kde"),
    Option("sounds.volume", Number(0, 100, 5, "%"), 100, "How loud", "Beside your music's volume.", "how loud the sounds are", "volume", part=DESK, store="kde"),
    *(Option(f"sounds.{m}", Switch(), on, name, line, f"the sound of {what}", words, part=DESK, store=store) for m, on, store, name, line, what, words in SOUNDS),
    Option("pointer.theme", Installed(_pointers), "breeze_cursors", "Pointer", "Every shape is redrawn to match.", "the pointer", "cursor theme mouse arrow", part=LOOK,
           store="kde", applies="pointer"),
    Option("pointer.size", Number(16, 64, 4, "px"), 24, "Size", "On every screen alike.", "the pointer's size", "bigger cursor mouse accessibility", part=LOOK, store="kde",
           applies="pointer"),
    Option("pointer.shake", Switch(), True, "Grows when shaken", "To find it again.", "the shaken pointer", "find lost cursor", part=DESK, store="kde", applies="effects"),
    Option("motion.speed", Number(0, 2, 0.1), 1.0, "Speed", "Of everything that moves.", "how fast things move", "animation animations speed slow fast reduce motion off", part=LOOK,
           store="kde", applies="kwin"),
    Option("motion.open", Choice({"grow": "Grow", "fade": "Fade", "rise": "Rise"}), "grow", "Open", "And close the same way back.", "how windows open", "animation close", part=LOOK,
           store="kde", applies="effects"),
    Option("motion.minimize", Choice({"island": "Into the island", "shrink": "Shrink", "fade": "Fade"}), "shrink", "Minimize", "Where they go.", "how windows are minimized",
           "animation magic lamp squash genie", part=LOOK, store="kde", applies="effects"),
    Option("motion.move", Choice({"none": "Nothing", "see": "See-through", "wobble": "It wobbles"}), "none", "While you move one", "What it does under your hand.",
           "what a moved window does", "wobbly drag translucent", part=LOOK, store="kde", applies="effects"),
    Option("motion.desks", Choice({"slide": "Slide", "fade": "Fade", "none": "Nothing"}), "slide", "Between desktops", "From one to the next.", "how desktops change",
           "virtual desktops", part=LOOK, store="kde", applies="effects"),
    Option("windows.frame", Installed(_frames), "org.kde.klassy", "Drawn by", "Klassy is the one whose height and shadow are chosen here.", "what draws the windows' frames",
           "decoration title bar theme breeze klassy", part=LOOK, store="kde", applies="frame"),
    Option("windows.bar", Choice({"slim": "Slim", "normal": "Normal", "none": "None"}), "normal", "Title bar", "Its height.", "the windows' title bar",
           "decoration frame borderless", part=LOOK, store="kde", applies="frame"),
    Option("windows.side", Choice({"left": "Left", "right": "Right"}), "right", "Buttons", "The side they're on.", "the side of the windows' buttons", "close minimize maximize",
           part=LOOK, store="kde", applies="frame"),
    Option("windows.buttons", Choice({"three": "All three", "close": "Only close"}), "three", "Buttons shown", "Minimize, maximize, close.", "the windows' buttons",
           "close button minimize maximize", part=LOOK, store="kde", applies="frame"),
    Option("windows.corners", Number(0, 26, 1, "px"), tokens.TOKENS["radius"]["md"], "Corners", "How round.", "the windows' corners", "rounded radius", part=LOOK, store="kde",
           applies="frame"),
    Option("windows.border", Choice({"accent": "Accent", "rim": "Rim", "none": "None"}), "accent", "Border", "The line around the one in use.", "the windows' border", "outline",
           part=LOOK, applies="frame"),
    Option("windows.shadow", Number(0, 100, 5, "%"), 90, "Shadow", "How deep.", "the windows' shadow", part=LOOK, store="kde", applies="frame"),
    Option("night.light", Choice({"never": "Never", "sun": "With the sun", "times": "At these times", "always": "Always"}), "never", "When",
           "KDE's Night Light. The Control Center has a switch for it.", "the warmer light at night", "night light blue light", part=DESK, store="kde", applies="kwin"),
    Option("night.warmth", Number(0, 100, 5, "%"), 40, "How warm", "From a little to candlelight.", "how warm the light at night is", "night light temperature", part=DESK, store="kde",
           applies="kwin"),
    Option("night.from", Hour(), "18:00", "From", "", "when the light turns warm", part=DESK, store="kde", applies="kwin"),
    Option("night.until", Hour(), "06:00", "Until", "", "when the light turns back", part=DESK, store="kde", applies="kwin"),
    Option("apps.style", Installed(_app_styles), "Darkly", "Style", "In KDE's apps, and those made like them.", "how apps draw buttons", "application style kvantum qt", part=LOOK,
           store="kde", applies="apps"),
    *(Option(f"apps.{a}", Switch(), True, name, line, f"whether {what} the colours", words, part=DESK, applies="follow") for a, name, line, what, words in FOLLOW),
    Option("login.splash", Choice({"atom": "Atom's", "none": "Nothing", "kde": "KDE's"}), "atom", "While it loads", "Between signing in and the desktop.",
           "what shows while it loads", "splash screen", part=DESK, store="kde"),
    # (the desktop's files are Plasma's folder view, on each screen)
    Option("files.show", Switch(), True, "Show files", "What's in your Desktop folder.", "the desktop's files", "desktop icons hide", OWN, DESK, "files"),
    Option("files.size", Number(0, 6, 1), 3, "Size", "How big a file's picture is.", "the size of the desktop's files", "desktop icons bigger", OWN, DESK, "files",
           shown=("22 px", "32 px", "48 px", "64 px", "96 px", "128 px", "256 px")),
    Option("files.order", Choice({"hand": "By hand", "name": "Name", "newest": "Newest", "kind": "Kind", "size": "Size"}), "hand", "Order",
           "How they're sorted. By hand: they stay where you drop them.", "the order of the desktop's files", "sort desktop icons", OWN, DESK, "files"),
    Option("files.across", Choice({"rows": "In rows", "columns": "In columns"}), "rows", "They fill", "From the top left corner on.", "how the desktop's files stand",
           "grid align", OWN, DESK, "files"),
    Option("files.gap", Choice({"close": "Close", "normal": "Normal", "wide": "Wide"}), "normal", "Between them", "From one to the next.", "the room between the desktop's files",
           "grid spacing", OWN, DESK, "files"),
    Option("files.names", Switch(), True, "Names", "The name under each.", "the names of the desktop's files", "labels", OWN, DESK, "files"),
    Option("files.locked", Switch(), False, "Keep them in place", "They can't be dragged about.", "whether the desktop's files stay", "lock", OWN, DESK, "files"),
    # ---- what isn't the look
    Option("wallpaper.folder", Text(), "", "Your pictures", "The folder they're in; none: Wallpapers in your Pictures.", "the pictures' folder", part=DESK),
    Option("wallhaven.queries", Data([]), [], "What to look for", "One of these is looked for when nothing is asked."),
    Option("wallhaven.categories", Text("[01]{3}", "three digits: general, anime, people, each 0 or 1"), "010", "Kinds of pictures"),
    Option("wallhaven.exclude", Data([]), ["anime girls"], "What to leave out"),
    Option("terminal.font", Text(), "", "Terminal's font", "None: the one all code is in.", applies="fonts"),
    Option("terminal.size", Number(6, 32, 0.5, "pt"), 11, "Terminal's text size"),
    Option("terminal.opacity", Number(0, 1), 0.85, "Terminal's background", "How much of it hides what's behind."),
    Option("terminal.padding", Number(0, 64, 1, "px"), tokens.TOKENS["space"]["lg"], "Room around the terminal's text"),
    Option("control.order", Data([]), [], "The Control Center's order", part=DESK),
    Option("control.hidden", Data([]), [], "What the Control Center leaves out", part=DESK),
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
    Option("pad.osk_auto", Switch(), True, "Open automatically", "It opens when a text field has the focus.", "whether the keyboard opens by itself", "auto on screen keyboard", part=DESK),
    Option("pad.osk_position", Choice({"bottom": "Low", "top": "High"}), "bottom", "Where the keyboard opens", part=DESK),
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

# ---------------------------------------------------------------- what the add-ons declare
MODES = {"auto": "Automatic", "on": "On", "off": "Off"}


def of_addon(a):
    """What there is to set of an add-on: whether it's on, its own options, and those of what it brings."""
    seen = a.options[0].part if a.options else DESK if a.seen else ""
    out = [] if a.always else [Option(f"modules.{a.id}.mode", Choice(MODES), "auto", a.name, a.line, a.name, part=seen, applies="module")]
    return out + list(a.options) + [o for t in a.things if t.keeps for o in t.options]


def _of_addons():
    from .. import addons
    return [o for a in addons.every() for o in of_addon(a)]


AGAIN = re.compile(r"(desk\..+)-(\d+)(\.\w+)")      # (a second clock on a screen is "clock-2": atom/desk)


def of_another(o, n):
    """The option of a widget as its `n`th on the same screen has it."""
    at, _, oid = o.path.rpartition(".")
    return replace(o, path=f"{at}-{n}.{oid}")


def find(path):
    """The setting called `path`, None when there's none."""
    if (o := BY_PATH.get(path)) or "." not in path:
        return o
    some = {o.path: o for o in _of_addons()}
    if (o := some.get(path)) or not (hit := AGAIN.fullmatch(path)):
        return o
    o = some.get(hit[1] + hit[3])
    return of_another(o, hit[2]) if o else None


def every():
    """All of them, what the add-ons declare included, for each widget of the desktop there is."""
    from .. import desk
    some = _of_addons()
    more = [of_another(o, n) for at, n in desk.others() for o in some if o.path.rpartition(".")[0] == f"desk.{at}"]
    return TABLE + some + more
