#!/usr/bin/env python3
"""Atom: a game controller drives the desktop (for a TV seen from the couch).

    pad.py run                      the daemon (atom-plasma-pad.service)
    pad.py status                   what it's doing, as JSON: the controllers, the mode, the input used last
    pad.py mode auto|desktop|game [--save]   auto: game mode while a game has the focus; desktop / game: held there
                                    (Settings' Game Keeper page, Mode; View + Menu still switches the window in front);
                                    --save keeps it in settings.json (Game Keeper's panel)
    pad.py layout                   the keyboard layout as the on-screen keyboard draws it (JSON)
    pad.py menu                     the game menu for the game in front (Meta+Esc; nothing when no game has the focus)
    pad.py cursor                   is the X11 pointer the text I-beam? (exit code 0: yes; the daemon asks, see below)

Desktop mode (Xbox names; another pad's face buttons by their place: X is the left one, Y the top one):
    left stick   the pointer (click it: slow and precise; again: back)     right stick  scrolling, both ways
    D-pad        the arrow keys
    A            click, or Enter after the D-pad (the input used last wins: the stick, or the D-pad)
    X            right click, or the Menu key after the D-pad              B   Esc
    Y            the on-screen keyboard           LB / RB   previous / next tab     LT / RT   back / forward
    View         every window (KWin's Overview)   Menu      the window before (Alt+Tab)
    Guide        the launcher (held: the power page)          Share   a screenshot      R3   middle click
    View + Menu held for a second: game mode on / off for the window in front (a game's launcher that wants the
                 pointer, a game that froze); that window keeps the choice until it closes, every other window
                 gets its own mode, and holding them again gives it back
The on-screen keyboard (plasmashell: Atom Pad + Keyboard) takes the buttons while it shows: the D-pad
walks its keys, A types one (a click after the stick), B hides it, X backspace, Y space, LB / RB move the
text cursor, LT shift, RT the next set of keys, View moves it to the top of the screen (or back down), Menu
Enter (the pointer drags it by any bare part). It has a whole keyboard's keys (Esc, F1-F12, PrtSc, Del, Home,
End, PgUp, PgDn, the arrows) and sticky Shift, Ctrl, Alt and Super, as Windows' On-Screen Keyboard does: tapped
once, on for the next key; twice, locked (see Mods: Ctrl, Alt and Shift stay down on the keyboard device, so the
stick's clicks get them too, and X, Y, LB, RB, Menu type with them). It comes up on its own when a text field
takes the focus right after the controller was used (KWin's input method state, VirtualKeyboard.active). An app
in XWayland (Steam) never says it has a text field: there, a click with the I-beam as the pointer is one.
On the lock screen any of the D-pad, A, X, Y and Menu, or the first push of the stick, brings up the prompt and the
keyboard together. The left stick walks the keys too there, as on a console: the pointer stays on the lock screen,
whose prompt only stays for a pointer over it. A never presses Enter there, and Menu only once something was typed (an
empty password is a failed login, and a few of those lock the account). B hides the keyboard: the stick is the pointer
again, A a click after it, B Esc. The other buttons do nothing.
Game mode: the controller is left to the game (not grabbed, nothing sent) while a game has the focus: a
Steam game, Wine or Proton, a Lutris or Heroic game, gamescope, Steam's Big Picture. Guide held opens Game Keeper's
game menu over it (also on a game given the pointer); View + Menu held, desktop mode for that window. The game menu
(menu mode) grabs the controller, so the game sees none of it, and drives the menu as keys: the D-pad or the left
stick the arrows, A Enter (held as long as A is: Force quit's ring), B Esc, Guide closes it. The shell's own
full-screen surfaces (the launcher, the power page) read the controller themselves (Atom.Native Gamepad): while one
is open this steps back (the shell tells it: Shell(kind)). In every mode, real controller input (buttons, D-pad,
deliberate stick or trigger movement beyond the deadzone) notifies KWin (org.freedesktop.ScreenSaver.SimulateUserActivity,
throttled) so the screen never dims or powers off while playing, and wakes a powered-down screen on input.

How: evdev in, two uinput devices out (a pointer, a keyboard), the controller grabbed in desktop mode so
nothing sees it twice (only once no button is down: a game would keep a button it saw go down pressed
forever). Idle, it sleeps in poll(); a stick off its centre runs a 250 Hz loop (pointer
speed and scrolling are worked out per tick, sub-pixel remainders kept). Devices made by uinput (this
daemon's, the nested tests' pretend pad, Steam's virtual pads) are never read. KWin's focused window comes
from a small KWin script this loads (Focus over D-Bus). Typing: a key of the active layout (libxkbcommon
says which key makes which character), anything else through Atom Pad's input method (pkg/atom-pad-im: KWin
starts it and lets it commit text into the focused field), or, where that can't (an app without text-input
support), the clipboard, which gets its own back.
D-Bus: org.viviatech.AtomPad /Pad: Layout, Status, Mode, Menu for anyone; Shell, Osk, Mods, Key, Text, Choose, Tap
only from the shell (whoever owns org.kde.plasmashell); Focus, Screen, OverX11 only from KWin.
Settings (settings.json "pad", all optional, applied as soon as the file changes): speed (pointer px/s at full tilt,
1700), scroll (wheel notches/s, 18), deadzone (0.14), mode (auto | desktop | game: held from the start), osk_auto
(true: the keyboard comes up by itself for a text field; false: only with Y). Atom Settings' Game Keeper page
explains the buttons to people (keep its lists in step with this one).
"""
import ctypes
import json
import math
import os
import sys
import time
from collections import deque, namedtuple
from pathlib import Path

HOME = Path.home()
CACHE = HOME / ".cache/rice"
LAYOUT_FILE = CACHE / "pad-keyboard.json"       # the on-screen keyboard reads it (WatchedJson)
NAME = IFACE = "org.viviatech.AtomPad"
PATH = "/Pad"
ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))


def log(*a):
    print("pad:", *a, file=sys.stderr, flush=True)


# ---------------------------------------------------------------------------- the keyboard layout
# The on-screen keyboard's character keys, as rows of the main block (evdev codes); the keyboard adds Tab,
# Backspace, Enter, Shift and the rest itself.
ROWS = [[41, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13],
        [16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 43],
        [30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40],
        [86, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53]]
DEAD = {"dead_acute": "´", "dead_grave": "`", "dead_circumflex": "^", "dead_tilde": "~", "dead_diaeresis": "¨",
        "dead_cedilla": "¸", "dead_abovering": "°", "dead_caron": "ˇ", "dead_macron": "¯", "dead_breve": "˘",
        "dead_doubleacute": "˝", "dead_ogonek": "˛", "dead_abovedot": "˙"}
SHIFT, ALTGR, CTRL, ALT, META = 1, 2, 4, 8, 16     # a typed key's modifiers (Key's "mods")
# (tests, tools/nested: a pipe. Only the pretend TEST_PAD counts as a controller then, and what the daemon
# presses goes down the pipe, for the nested KWin, never to this machine's own devices)
TEST = os.environ.get("ATOM_PAD_TEST", "")
TEST_PAD = os.environ.get("ATOM_PAD_TEST_NAME", "Atom test pad")        # (one per nested session, side by side)


class Keymap:
    """The active XKB layout through libxkbcommon: what each key types at each level, and back."""

    class Names(ctypes.Structure):
        _fields_ = [("rules", ctypes.c_char_p), ("model", ctypes.c_char_p), ("layout", ctypes.c_char_p),
                    ("variant", ctypes.c_char_p), ("options", ctypes.c_char_p)]

    def __init__(self, layout="us", variant="", model="pc105"):
        self.layout, self.variant = layout, variant
        x = ctypes.CDLL("libxkbcommon.so.0")
        x.xkb_context_new.restype = ctypes.c_void_p
        x.xkb_context_new.argtypes = [ctypes.c_int]
        x.xkb_keymap_new_from_names.restype = ctypes.c_void_p
        x.xkb_keymap_new_from_names.argtypes = [ctypes.c_void_p, ctypes.POINTER(Keymap.Names), ctypes.c_int]
        x.xkb_keymap_key_get_syms_by_level.restype = ctypes.c_int
        x.xkb_keymap_key_get_syms_by_level.argtypes = [ctypes.c_void_p, ctypes.c_uint32, ctypes.c_uint32, ctypes.c_uint32,
                                                       ctypes.POINTER(ctypes.POINTER(ctypes.c_uint32))]
        x.xkb_keysym_to_utf8.argtypes = [ctypes.c_uint32, ctypes.c_char_p, ctypes.c_size_t]
        x.xkb_keysym_get_name.argtypes = [ctypes.c_uint32, ctypes.c_char_p, ctypes.c_size_t]
        x.xkb_keymap_unref.argtypes = [ctypes.c_void_p]
        x.xkb_context_unref.argtypes = [ctypes.c_void_p]
        ctx = x.xkb_context_new(0)
        names = Keymap.Names(b"evdev", model.encode(), layout.encode(), variant.encode(), None)
        km = x.xkb_keymap_new_from_names(ctx, ctypes.byref(names), 0)
        if not km:
            x.xkb_context_unref(ctx)
            raise RuntimeError(f"no keymap for {layout}({variant})")
        self.keys = {}          # code -> [label per level]: a character, or a dead key's mark ("" none)
        self.dead = {}          # code -> [dead key name or "" per level]
        for row in ROWS:
            for code in row:
                labels, dead = [], []
                for level in range(4):
                    syms = ctypes.POINTER(ctypes.c_uint32)()
                    n = x.xkb_keymap_key_get_syms_by_level(km, code + 8, 0, level, ctypes.byref(syms))
                    ch, dn = "", ""
                    if n > 0:
                        buf = ctypes.create_string_buffer(16)
                        if x.xkb_keysym_to_utf8(syms[0], buf, 16) > 1:
                            ch = buf.value.decode("utf-8", "replace")
                        else:
                            nb = ctypes.create_string_buffer(64)
                            x.xkb_keysym_get_name(syms[0], nb, 64)
                            dn = nb.value.decode()
                            ch = DEAD.get(dn, "")
                            if not dn.startswith("dead_"):
                                dn = ""
                    labels.append(ch)
                    dead.append(dn)
                self.keys[code] = labels
                self.dead[code] = dead
        x.xkb_keymap_unref(km)
        x.xkb_context_unref(ctx)
        # a character -> the key and level that make it (the first found; dead keys never type themselves)
        self.chars = {}
        for code, labels in self.keys.items():
            for level, ch in enumerate(labels):
                if ch and not self.dead[code][level] and ch not in self.chars:
                    self.chars[ch] = (code, level)
        # (the 102nd key only where it types something no other key does: on a US keyboard it doesn't exist)
        lsgt = self.keys.get(86, [])
        others = {ch for code, labels in self.keys.items() if code != 86 for ch in labels[:2] if ch}     # (plain, shifted)
        self.has102 = bool(lsgt and lsgt[0] and lsgt[0] not in others)

    def rows(self):
        out = []
        for row in ROWS:
            keys = []
            for code in row:
                if code == 86 and not self.has102:
                    continue
                labels = self.keys[code]
                if not any(labels):
                    continue
                keys.append({"code": code, "l": labels, "dead": [bool(d) for d in self.dead[code]]})
            out.append(keys)
        return out

    def json(self):
        return {"layout": self.layout, "variant": self.variant, "rows": self.rows()}


def active_layout():
    """(layout, variant) of KWin's active keyboard layout (org.kde.keyboard), us when it can't say."""
    try:
        import dbus
        o = dbus.SessionBus().get_object("org.kde.keyboard", "/Layouts", introspect=False)
        layouts = o.getLayoutsList(dbus_interface="org.kde.KeyboardLayouts")
        i = int(o.getLayout(dbus_interface="org.kde.KeyboardLayouts"))
        lay = layouts[i] if 0 <= i < len(layouts) else layouts[0]
        return str(lay[0]) or "us", str(lay[1])
    except Exception:
        return "us", ""


# ---------------------------------------------------------------------------- the keyboard's modifiers
MOD_KEYS = {"ctrl": 29, "alt": 56, "meta": 125, "shift": 42}      # evdev: LeftCtrl, LeftAlt, LeftMeta, LeftShift
MOD_BITS = ((CTRL, 29), (ALT, 56), (META, 125), (SHIFT, 42), (ALTGR, 100))     # (pressed in this order; 100 RightAlt)
HELD_DOWN = ("ctrl", "alt", "shift")    # the ones kept down while on (Super only goes down with a key)
QUIET = 240                             # KEY_UNKNOWN: a key with no symbol (XKB's <I248> is NoSymbol)


class Mods:
    """The on-screen keyboard's sticky modifiers, as Windows' On-Screen Keyboard has them: Shift, Ctrl, Alt and
    Super each off, on for the next key (1) or locked (2; Shift's is Caps: letters only, never held down). The
    keyboard (plasmashell, Atom Pad) says which are on; this works out the key events, [(code, 1 | 0)].
    Ctrl, Alt and Shift stay down on the virtual keyboard while on, so the pointer gets them too (Ctrl+click,
    Shift+click, Ctrl+wheel) and a locked Alt walks Alt+Tab's switcher. Super goes down only with a key: KWin
    takes Meta+click to move a window, so a held Meta would stop the keyboard's own keys answering the pointer.
    One let go with nothing pressed while it was down first presses a key with no symbol: on its own a Meta
    opens the launcher (KWin), an Alt a browser's menu bar. Not live (the keyboard hidden, the controller a
    game's), nothing stays down; live again, what's on goes back down."""

    def __init__(self):
        self.on = {}            # name -> 1 (the next key) | 2 (locked)
        self.down = {}          # name -> used (a key or a click went out while it was down)
        self.live = False

    def set(self, on=None, live=None):
        """New states from the keyboard ({name: 0 | 1 | 2}), or the keyboard shows / doesn't: the events."""
        if on is not None:
            self.on = {}
            for n, v in dict(on).items():
                try:
                    v = int(v)
                except (TypeError, ValueError):
                    continue
                if n in MOD_KEYS and v in (1, 2):
                    self.on[n] = v
        if live is not None:
            self.live = bool(live)
        want = [n for n in HELD_DOWN if self.live and n in self.on and not (n == "shift" and self.on[n] == 2)]
        out = []
        gone = [n for n in self.down if n not in want]
        if any(not self.down[n] for n in gone):
            out += [(QUIET, 1), (QUIET, 0)]
            self.used()
        for n in gone:
            out.append((MOD_KEYS[n], 0))
            del self.down[n]
        for n in want:
            if n not in self.down:
                out.append((MOD_KEYS[n], 1))
                self.down[n] = False
        return out

    def bits(self):
        """What's on, as a key's mods (Caps isn't Shift)."""
        b = 0
        for n, bit in (("ctrl", CTRL), ("alt", ALT), ("meta", META)):
            if n in self.on:
                b |= bit
        return b | (SHIFT if self.on.get("shift") == 1 else 0)

    def key(self, code, mods=0):
        """A key with its modifiers: those not down already go down around it."""
        held = {MOD_KEYS[n] for n in self.down}
        extra = [c for bit, c in MOD_BITS if mods & bit and c not in held]
        self.used()
        return [(c, 1) for c in extra] + [(code, 1), (code, 0)] + [(c, 0) for c in reversed(extra)]

    def extra(self):
        """The modifier keys a key the controller types itself goes down with (on, not held down: Super)."""
        held = {MOD_KEYS[n] for n in self.down}
        return [c for bit, c in MOD_BITS if self.bits() & bit and c not in held]

    def used(self):
        """A key or a click went out with what's down. True when something was on for just that one: the
        keyboard lets it go then (Bus "pad" {osk: "used"})."""
        for n in self.down:
            self.down[n] = True
        return any(v == 1 for v in self.on.values())

    def status(self):
        return {"on": dict(self.on), "down": sorted(self.down)}


# ---------------------------------------------------------------------------- games
GAME_CLASSES = ("gamescope", "steam_proton")
GAME_ENV = (b"SteamAppId=", b"SteamGameId=", b"STEAM_COMPAT_APP_ID=", b"LUTRIS_GAME_UUID=", b"HEROIC_APP_NAME=")
TERMINALS = ("konsole", "org.kde.konsole", "alacritty", "kitty", "foot", "wezterm", "org.wezfurlong.wezterm",
             "xterm", "ghostty", "com.mitchellh.ghostty")


def pieces(text, chars):
    """A text as what types it, in order: ("tap", code) for Enter, Tab and Space, ("key", code, mods) for what the
    layout has (Keymap.chars), ("text", run) for the rest, a run of it at a time."""
    out, plain = [], {"\n": 28, "\t": 15, " ": 57}
    for ch in text:
        if ch in plain:
            out.append(("tap", plain[ch]))
        elif ch in chars:
            code, level = chars[ch]
            out.append(("key", code, (SHIFT if level & 1 else 0) | (ALTGR if level & 2 else 0)))
        elif out and out[-1][0] == "text":
            out[-1] = ("text", out[-1][1] + ch)
        else:
            out.append(("text", ch))
    return out


def is_game(info):
    """Does the focused window ({cls, name, pid, caption, full}, from the KWin script) belong to a game?"""
    cls = (info.get("cls") or "").lower()
    if cls.startswith("steam_app_") or cls in GAME_CLASSES:
        return True
    if cls == "steam" and "big picture" in (info.get("caption") or "").lower():
        return True             # (Steam's own couch mode handles the controller)
    pid = int(info.get("pid") or 0)
    if pid <= 0:
        return False
    try:
        exe = os.path.basename(os.readlink(f"/proc/{pid}/exe")).lower()
        if exe.endswith(".exe") or exe.startswith("wine"):
            return True
        env = Path(f"/proc/{pid}/environ").read_bytes().split(b"\0")
    except OSError:
        return False
    for e in env:
        for k in GAME_ENV:
            if e.startswith(k) and e[len(k):] not in (b"", b"0"):
                return True
    return False


# ---------------------------------------------------------------------------- settings
def options(cfg):
    """settings.json's "pad" as the daemon uses it: what's missing or makes no sense is at its default."""
    cfg = cfg if isinstance(cfg, dict) else {}

    def number(key, default, low, high):
        v = cfg.get(key)
        ok = isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v)
        return max(low, min(high, float(v))) if ok else default
    return {"speed": number("speed", 1700.0, 50, 20000),        # logical px / s at full tilt (before the boost)
            "scroll": number("scroll", 18.0, 1, 200),           # wheel notches / s at full tilt
            "deadzone": number("deadzone", 0.14, 0.01, 0.9),
            "mode": cfg.get("mode") if cfg.get("mode") in HOLDS else None,      # (None: automatic)
            "osk_auto": cfg.get("osk_auto") is not False}


# ---------------------------------------------------------------------------- the pointer over an X11 window
def is_ibeam(name, rows, hot):
    """Is an X11 cursor the one of text fields? name: "" when the app gave it none (most: Qt, Chromium); then the
    picture says it. rows: each line's first and last solid pixel (None: empty); hot: the hotspot (x, y)."""
    if name:
        return name.lower() in ("text", "xterm", "ibeam")
    ys = [y for y, r in enumerate(rows) if r]
    box = rows[ys[0]:ys[-1] + 1] if ys else []
    h = len(box)
    if h < 8 or None in box:
        return False
    left, right = min(a for a, _ in box), max(b for _, b in box)
    width = [b - a + 1 for a, b in box]
    stem = width[h // 4:h - h // 4]
    slack, end = max(1, h * 0.06), max(1, round(h * 0.12))
    # tall; a thin straight stem; widest right at an end (a resize arrow's ends are points); held by its middle
    return ((right - left + 1) * 3 <= h * 2
            and max(stem) <= max(2, h * 0.3) and max(stem) - min(stem) <= slack
            and max(width[:end] + width[-end:]) >= max(width) - slack
            and abs(hot[0] - (left + right) / 2) <= max(2, (right - left + 1) / 4)
            and h / 4 <= hot[1] - ys[0] <= h * 3 / 4)


def x11_cursor():
    """The X11 pointer as is_ibeam() takes it (XFixes). For a process of its own: Xlib ends it on an error."""
    class Image(ctypes.Structure):
        _fields_ = [("x", ctypes.c_short), ("y", ctypes.c_short), ("w", ctypes.c_ushort), ("h", ctypes.c_ushort),
                    ("xhot", ctypes.c_ushort), ("yhot", ctypes.c_ushort), ("serial", ctypes.c_ulong),
                    ("pixels", ctypes.POINTER(ctypes.c_ulong)), ("atom", ctypes.c_ulong), ("name", ctypes.c_char_p)]
    x, fixes = ctypes.CDLL("libX11.so.6"), ctypes.CDLL("libXfixes.so.3")
    x.XOpenDisplay.restype = ctypes.c_void_p
    fixes.XFixesQueryExtension.argtypes = [ctypes.c_void_p] * 3
    fixes.XFixesGetCursorImage.argtypes = [ctypes.c_void_p]
    fixes.XFixesGetCursorImage.restype = ctypes.POINTER(Image)
    display, n = x.XOpenDisplay(None), ctypes.c_int()
    if not display or not fixes.XFixesQueryExtension(display, ctypes.addressof(n), ctypes.addressof(n)):
        sys.exit("pad.py: no X11 display")
    found = fixes.XFixesGetCursorImage(display)
    if not found:
        sys.exit("pad.py: no X11 cursor")
    im, rows = found.contents, []
    for y in range(im.h):
        solid = [i for i in range(im.w) if im.pixels[y * im.w + i] >> 24 & 255 > 100]      # (ARGB)
        rows.append((solid[0], solid[-1]) if solid else None)
    return (im.name or b"").decode(errors="replace"), rows, (im.xhot, im.yhot)


# ---------------------------------------------------------------------------- who may call
SHELL, KWIN = "org.kde.plasmashell", "org.kde.KWin"


def is_owner(sender, name, owner_of, pid_of):
    """Does the caller (its unique name on the bus) belong to the process that owns a well-known name? owner_of: that
    name's owner; pid_of: a connection's process (one process can have several connections)."""
    owner = owner_of(name)
    return sender == owner or pid_of(sender) == pid_of(owner)


# ---------------------------------------------------------------------------- modes
HOLDS = ("desktop", "game")
MENUS = ("gamemenu",)       # shell surfaces over a game that this drives itself, the game seeing nothing (grabbed)

# The keys that count as a button held (the grab waits for them to come up): BTN_MISC..BTN_THUMBR, the D-pad,
# BTN_TRIGGER_HAPPY*, Share (KEY_RECORD). A pad's kernel state can hold other keys down for good: the Xbox Wireless
# Controller over Bluetooth reports KEY_UNKNOWN down, and waiting on it left the controller ungrabbed in desktop
# mode, so Atom's own readers saw every press next to the keys sent here (two steps a D-pad press, the stick moving
# the focus as well as the pointer).
PAD_BUTTONS = frozenset(range(0x100, 0x13f)) | frozenset(range(0x220, 0x224)) | frozenset(range(0x2c0, 0x2e8)) | {167}


def buttons_down(keys):
    """Is a controller button among these keys held down (the device's EVIOCGKEY state)?"""
    return any(k in PAD_BUTTONS for k in keys)


def osk_move(field, up, itself, recent, auto):
    """Does the on-screen keyboard come (True), go (False) or stay as it is (None)? field: a text field has the
    focus; up: the keyboard shows, itself: because it came by itself; recent: the controller was just used; auto:
    Settings lets it come by itself. One brought up with Y only goes with B."""
    if field:
        return True if recent and auto and not up else None
    return False if up and itself else None


def locked_press(name, osk, pointer, fresh):
    """What a button (or the "dpad", the "stick") does on the lock screen: "osk" (the keyboard's, as anywhere) |
    "keyboard" (it comes up, and the prompt with it) | "click" | "esc" | "pointer" | None (nothing). pointer: the stick
    was used last; fresh: the controller did nothing here yet."""
    if osk:
        return "osk"
    if name == "b":
        return "esc"
    if name == "stick":
        return "keyboard" if fresh else "pointer"
    if name == "a" and pointer and not fresh:
        return "click"
    return "keyboard" if name in ("dpad", "a", "x", "y", "menu") else None


Event = namedtuple("Event", "type code value")
EV_SYN, EV_KEY, EV_ABS, SYN_REPORT, SYN_DROPPED = 0, 1, 3, 0, 3


class Reader:
    """A controller's events, whole again after the kernel dropped some (its buffer was full: SYN_DROPPED). What it
    still sends up to the next report is skipped, as its documentation asks, then the device's state now stands in for
    what was lost: buttons that came up are let go, held ones pressed, every axis where it is."""

    def __init__(self, dev, axes):
        self.dev, self.axes = dev, axes
        self.down, self.lost = set(), False         # the buttons seen going down

    def read(self):
        for ev in self.dev.read():
            if ev.type == EV_SYN and ev.code == SYN_DROPPED:
                self.lost = True
            elif not self.lost:
                if ev.type == EV_KEY:
                    (self.down.add if ev.value else self.down.discard)(ev.code)
                yield ev
            elif ev.type == EV_SYN and ev.code == SYN_REPORT:
                self.lost = False
                yield from self.catch_up()
                return                              # (the rest of this batch is older than the state just read)

    def catch_up(self):
        now = set(self.dev.active_keys()) & PAD_BUTTONS
        before, self.down = self.down, now
        yield from (Event(EV_KEY, c, 0) for c in sorted(before - now))
        yield from (Event(EV_ABS, c, self.dev.absinfo(c).value) for c in self.axes)
        yield from (Event(EV_KEY, c, 1) for c in sorted(now - before))


def pick(game, hold=None, choice=None, osk=False, shell="", locked=False):
    """The controller's mode: menu | game | osk | shell | desktop. game: the focused window is a game; hold: Settings'
    mode ("desktop" / "game"; None = automatic); choice: what View + Menu picked for the focused window; locked:
    KWin's lock screen is active (only the on-screen keyboard or desktop pointer/arrows/Y run there, never game mode
    or shell surfaces behind the lock screen). Otherwise the game menu comes first (it's over the game, which must not
    see the buttons), then game mode (it reads nothing, whatever shows)."""
    if locked:
        return "osk" if osk else "desktop"
    if shell in MENUS:
        return "menu"
    if (choice or hold or ("game" if game else "desktop")) == "game":
        return "game"
    if osk:
        return "osk"
    if shell in ("launcher", "power", "bareditor"):
        return "shell"
    return "desktop"


def flip(game, hold=None, choice=None):
    """View + Menu held: the focused window's choice from now on (None: what it would get anyway)."""
    auto = hold or ("game" if game else "desktop")
    want = "desktop" if (choice or auto) == "game" else "game"
    return None if want == auto else want


def choose(game, hold=None, want=None):
    """The game menu's pick for a window ("desktop": the pointer; "game": the controller back to the game; None:
    automatic): the choice to keep (None: what it would get anyway)."""
    auto = hold or ("game" if game else "desktop")
    return None if want not in HOLDS or want == auto else want


def wants_menu(game, choice=None):
    """Does Guide held (or Meta+Esc) open the game menu for the focused window? A game, also one given the pointer;
    a window given game mode by hand too."""
    return bool(game) or choice == "game"


# ---------------------------------------------------------------------------- idle / screen wakeup
ACTIVITY_S = 15.0       # how often controller input pokes KWin's idle timer (PowerDevil's shortest timeout is 60 s)
ACTIVITY_MOVE = 0.06    # stick / trigger travel that counts as deliberate input (well above resting ADC jitter)
WAKE_QUIET_S = 2.0      # check for powered-down screens only after a quiet spell (zero sysfs reads during play)


def screens_off(conns=None):
    """Every connected display is powered down (DRM sysfs keeps each connector's DPMS state current)."""
    states = []
    for c in (Path("/sys/class/drm").glob("card*-*") if conns is None else conns):
        if not (c / "dpms").exists():
            continue
        try:
            if (c / "status").read_text().strip() == "connected":
                states.append((c / "dpms").read_text().strip())
        except OSError:
            continue
    return bool(states) and all(st == "Off" for st in states)


class Activity:
    """Distinguishes deliberate controller input from resting stick drift and throttles KWin idle pokes.
    Buttons and D-pad changes always count; sticks and triggers only once they leave the deadzone and move at
    least `move` from where they last counted (so drift near or past the deadzone, or a controller set down on
    its stick, never keeps a screen awake forever). `poke()` returns "wake" (all screens are off after a quiet
    spell), "poke" (at most once every `interval` s while active), or None."""

    def __init__(self, deadzone=0.14, move=ACTIVITY_MOVE, interval=ACTIVITY_S, quiet=WAKE_QUIET_S):
        self.dz, self.move, self.interval, self.quiet = float(deadzone), float(move), float(interval), float(quiet)
        self.stick = {}         # (pad_id, "l"|"r") -> (x, y) last active point
        self.trig = {}          # (pad_id, "lt"|"rt") -> float last active value
        self.last_input = None  # monotonic time of last deliberate input
        self.last_poke = None   # monotonic time of last SimulateUserActivity

    def drop(self, pad_id):
        for side in ("l", "r"):
            self.stick.pop((pad_id, side), None)
        for tr in ("lt", "rt"):
            self.trig.pop((pad_id, tr), None)

    def axis(self, pad_id, role, v):
        if role in ("lt", "rt"):
            val = v[role]
            key = (pad_id, role)
            prev = self.trig.get(key, 0.0)
            if val <= self.dz and prev <= self.dz:
                return False
            if abs(val - prev) >= self.move:
                self.trig[key] = val if val > self.dz else 0.0
                return True
            return False
        side = role[0]          # "l" or "r"
        x, y = v[side + "x"], v[side + "y"]
        key = (pad_id, side)
        px, py = self.stick.get(key, (0.0, 0.0))
        r = math.hypot(x, y)
        if r <= self.dz and math.hypot(px, py) <= self.dz:
            return False
        if math.hypot(x - px, y - py) >= self.move:
            self.stick[key] = (x, y) if r > self.dz else (0.0, 0.0)
            return True
        return False

    def poke(self, now, is_off=screens_off):
        """Real input arrived at monotonic `now`: "wake", "poke", or None."""
        was_quiet = self.last_input is None or now - self.last_input >= self.quiet
        self.last_input = now
        if was_quiet and is_off():
            self.last_poke = now
            return "wake"
        if self.last_poke is None or now - self.last_poke >= self.interval:
            self.last_poke = now
            return "poke"
        return None


# ---------------------------------------------------------------------------- the KWin script
FOCUS_JS = r"""
// Atom Pad: tell the controller daemon which window has the focus (it leaves the controller to games)
const seen = {};
function report() {
    const w = workspace.activeWindow;
    const info = w ? { id: String(w.internalId), cls: String(w.resourceClass || ""), name: String(w.resourceName || ""),
                       pid: w.pid || 0, full: !!w.fullScreen, caption: String(w.caption || ""),
                       screen: w.output ? String(w.output.name || "") : "" } : {};
    callDBus("org.viviatech.AtomPad", "/Pad", "org.viviatech.AtomPad", "Focus", JSON.stringify(info));
}
function hook(w) {
    if (!w || seen[w.internalId]) return;
    seen[w.internalId] = true;
    w.fullScreenChanged.connect(report);
    w.captionChanged.connect(() => { if (w === workspace.activeWindow) report(); });
    w.outputChanged.connect(() => { if (w === workspace.activeWindow) report(); });
}
workspace.windowActivated.connect(w => { hook(w); report(); });
workspace.windowRemoved.connect(w => { delete seen[w.internalId]; });
hook(workspace.activeWindow);
report();
// and KWin's active screen (the pointer's, or the focused window's): where the on-screen keyboard comes up
let screen = "";
function where() {
    const o = workspace.activeScreen;
    const name = o ? String(o.name || "") : "";
    if (name === screen) return;
    screen = name;
    callDBus("org.viviatech.AtomPad", "/Pad", "org.viviatech.AtomPad", "Screen", name);
}
workspace.cursorPosChanged.connect(where);
workspace.windowActivated.connect(where);
where();
// and whether the pointer is over an X11 app that has the focus (its text fields are told by the pointer's shape;
// KWin has no property for "X11", its class name says it)
const x11 = w => !!w && String(w).startsWith("KWin::X11Window");
let active = false, over = false;
function look() {
    const now = active && x11(workspace.windowAt(workspace.cursorPos, 1)[0]);
    if (now === over) return;
    over = now;
    callDBus("org.viviatech.AtomPad", "/Pad", "org.viviatech.AtomPad", "OverX11", over);
}
function activated() { active = x11(workspace.activeWindow); look(); }
workspace.cursorPosChanged.connect(look);
workspace.windowActivated.connect(activated);
activated();
"""
SCRIPT_NAME = "atom-pad-focus"


# ---------------------------------------------------------------------------- the daemon
def run():
    import dbus
    import dbus.service
    from dbus.mainloop.glib import DBusGMainLoop
    from evdev import AbsInfo, InputDevice, UInput, ecodes as e, ff, list_devices  # noqa: F401
    from gi.repository import Gio, GLib

    from atom import util

    class Out(UInput):
        """A uinput device that doesn't wait to open its own event node: python-evdev retries for 2 s to get
        an InputDevice for it, which the user can't open anyway (its nodes are root's), so every start took 4 s."""
        def _find_device(self, fd):
            return None

    class Told:
        """Out for the tests: "TYPE CODE VALUE" a line, down TEST (tools/nested/fakein stream reads it)."""
        def __init__(self, *_a, **_k):
            self.pipe = open(TEST, "w", buffering=1)

        def write(self, kind, code, value):
            print(int(kind), int(code), int(value), file=self.pipe)

        def syn(self):
            pass

        def close(self):
            self.pipe.close()

    if TEST:
        Out = Told      # noqa: F811

    DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()

    TICK_MS = 4

    def call(service, path, iface, member, *args, sig=None):
        """A D-Bus call that never blocks the loop (its answer is ignored)."""
        try:
            o = bus.get_object(service, path, introspect=False)
            o.get_dbus_method(member, iface)(*args, signature=sig, reply_handler=lambda *a: None,
                                             error_handler=lambda err: log(member, "failed:", err.get_dbus_message()))
        except dbus.DBusException as err:
            log(member, "failed:", err.get_dbus_message())

    def post(data):
        """A message to the shell (Atom Bus topic "pad": the on-screen keyboard, the power page)."""
        call("org.kde.plasmashell", "/Atom", "org.viviatech.Atom", "Post", "pad", json.dumps(data), sig="ss")

    def clipboard(argv, done, data=None):
        """Run wl-copy or wl-paste without waiting for it: done(what it wrote, or None when it failed or took over a
        second)."""
        f = Gio.SubprocessFlags
        # (wl-copy leaves a child serving the clipboard, which would hold a pipe open)
        flags = f.STDERR_SILENCE | (f.STDOUT_PIPE if argv[0] == "wl-paste" else f.STDOUT_SILENCE)
        try:
            proc = Gio.Subprocess.new(argv, flags | f.STDIN_PIPE if data is not None else flags)
        except GLib.Error:
            done(None)
            return
        late = GLib.timeout_add(1000, lambda: proc.force_exit() or True)    # (True: until it has ended)

        def ended(proc, result):
            GLib.source_remove(late)
            try:
                _ok, out, _err = proc.communicate_finish(result)
            except GLib.Error:
                out = None
            done((out.get_data() if out else b"") if proc.get_successful() else None)
        proc.communicate_async(None if data is None else GLib.Bytes.new(data), None, ended)

    class Pad:
        """One controller: its axes by role, its face buttons by place."""

        def __init__(self, dev):
            self.dev, self.path, self.name = dev, dev.path, dev.name
            caps = dev.capabilities()
            absinfo = dict(caps.get(e.EV_ABS, []))
            xbox = dev.info.vendor == 0x045E or "xbox" in dev.name.lower() or "x-box" in dev.name.lower()
            # (Xbox pads report their X as BTN_X = 0x133, which the kernel also calls BTN_NORTH: by place it's
            # the left one; Steam's own database says the same, x:b3. Pads that follow the kernel's spec put
            # the left button on BTN_WEST.)
            self.west, self.north = (e.BTN_X, e.BTN_Y) if xbox else (e.BTN_WEST, e.BTN_NORTH)
            if e.ABS_RX in absinfo:         # xpad: the right stick on RX/RY, the triggers on Z/RZ
                right, trig = (e.ABS_RX, e.ABS_RY), (e.ABS_Z, e.ABS_RZ)
            else:                           # Bluetooth (hid-generic): the right stick on Z/RZ, triggers BRAKE/GAS
                right, trig = (e.ABS_Z, e.ABS_RZ), (e.ABS_BRAKE, e.ABS_GAS)
            self.axes = {}
            for code, role in ((e.ABS_X, "lx"), (e.ABS_Y, "ly"), (right[0], "rx"), (right[1], "ry"),
                               (trig[0], "lt"), (trig[1], "rt")):
                if code in absinfo:
                    self.axes[code] = (role, absinfo[code])
            self.v = {"lx": 0.0, "ly": 0.0, "rx": 0.0, "ry": 0.0, "lt": 0.0, "rt": 0.0}
            self.reader = Reader(dev, [*self.axes, *(c for c in (e.ABS_HAT0X, e.ABS_HAT0Y) if c in absinfo)])
            self.hat = [0, 0]
            self.watch = None
            self.grabbed = False
            self.rumble = None

        def norm(self, role, info, value):
            if role in ("lt", "rt"):
                return max(0.0, min(1.0, (value - info.min) / max(1, info.max - info.min)))
            mid, half = (info.min + info.max) / 2, max(1, (info.max - info.min) / 2)
            return max(-1.0, min(1.0, (value - mid) / half))

        def grab(self, on):
            if on == self.grabbed:
                return
            try:
                self.dev.grab() if on else self.dev.ungrab()
                self.grabbed = on
            except OSError as err:
                log("grab" if on else "ungrab", self.name, err)

        def held(self):
            """Is a controller button down? (the kernel's state of the device)"""
            try:
                return buttons_down(self.dev.active_keys())
            except OSError:
                return False

        def buzz(self, ms=90, strong=0x3000, weak=0x7000):
            try:
                if self.rumble is not None:
                    self.dev.erase_effect(self.rumble)
                eff = ff.Effect(e.FF_RUMBLE, -1, 0, ff.Trigger(0, 0), ff.Replay(ms, 0),
                                ff.EffectType(ff_rumble_effect=ff.Rumble(strong_magnitude=strong, weak_magnitude=weak)))
                self.rumble = self.dev.upload_effect(eff)
                self.dev.write(e.EV_FF, self.rumble, 1)
            except (OSError, AttributeError):
                pass

    class Daemon:
        def __init__(self):
            self.pads = {}
            self.shell = ""             # the shell's open surface (launcher, power...: they read the pad)
            self.locked = False         # KWin's screen locker is active (org.freedesktop.ScreenSaver)
            self.locked_at = 0.0
            self.lock_fresh = False     # ...and the controller did nothing there yet
            self.lock_typed = 0         # keys typed there since the last Enter
            self.stick_dir = None       # the stick as a direction (the game menu, the lock screen); "held": not until it's let go
            self.osk = False            # the on-screen keyboard shows
            self.osk_auto = False       # ...because a text field took the focus (it goes with it)
            self.jobs, self.typing = deque(), False     # what's still to type; whether a run of text is on its way
            self.clip = None            # what the clipboard held before a paste, until it's put back
            self.over_x11 = False       # the pointer is over an X11 app that has the focus
            self.mods = Mods()          # its Shift, Ctrl, Alt, Super (sticky; some held down on the keyboard device)
            self.osk_down = False       # A is down on one of its keys
            self.osk_uses = set()       # buttons whose press typed or clicked with them: they're spent on release
            self.focus = {}
            self.screen = ""            # KWin's active screen (the pointer's / the focused window's): the keyboard's
            self.game = False           # a game has the focus
            self.opt = options(util.settings().get("pad"))
            self.forced = self.opt["mode"]      # held by Settings (None: automatic)
            self.choices = {}           # a window's id -> what View + Menu picked for it ("desktop" | "game")
            self.last = "keys"          # the input used last: "keys" (the D-pad) or "pointer" (the stick)
            self.last_pad_input = 0.0   # when the controller was last used (the keyboard comes up for it)
            self.activity = Activity(deadzone=self.opt["deadzone"])
            self.precise = False
            self.guide_long = False
            self.chordheld = {"view": False, "menu": False}
            self.chord_done = False
            self.held = {}              # a button -> what its press did ([("key"|"btn", code), ...]), to undo on release
            self.timers = {}            # named GLib timeouts
            self.loop_id = None
            self.t_last = 0.0
            self.acc = [0.0, 0.0, 0.0, 0.0]     # sub-unit remainders: pointer x, y, wheel v, h
            self.wheel120 = [0, 0]              # hi-res units not yet a whole notch
            self.full_tilt = 0.0
            self.keymap = None
            self.ptr = Out({e.EV_KEY: [e.BTN_LEFT, e.BTN_RIGHT, e.BTN_MIDDLE],
                               e.EV_REL: [e.REL_X, e.REL_Y, e.REL_WHEEL, e.REL_HWHEEL, e.REL_WHEEL_HI_RES,
                                          e.REL_HWHEEL_HI_RES]},
                              name="Atom Pad Pointer", vendor=0x1209, product=0xA70D, version=1)
            self.kbd = Out({e.EV_KEY: list(range(1, 249))}, name="Atom Pad Keys", vendor=0x1209, product=0xA70E,
                              version=1)
            GLib.timeout_add(800, self.flat_pointer)
            self.rescan()
            mon = Gio.File.new_for_path("/dev/input").monitor_directory(Gio.FileMonitorFlags.NONE, None)
            mon.connect("changed", lambda *a: self.later("rescan", 400, self.rescan))
            self.monitors = [mon]       # (kept: a dropped monitor stops)
            # (the settings file is replaced when it's saved, so its folder is watched; behind a symlink, the real one)
            for folder in {util.SETTINGS.parent, util.SETTINGS.resolve().parent}:
                mon = Gio.File.new_for_path(str(folder)).monitor_directory(Gio.FileMonitorFlags.WATCH_MOVES, None)
                mon.connect("changed", self.settings_changed)
                self.monitors.append(mon)
            self.load_layout()

        # ---- small helpers
        def later(self, name, ms, fn):
            if name in self.timers:
                GLib.source_remove(self.timers.pop(name))

            def fire():
                self.timers.pop(name, None)
                fn()
                return False
            self.timers[name] = GLib.timeout_add(ms, fire)

        def cancel(self, name):
            if name in self.timers:
                GLib.source_remove(self.timers.pop(name))

        # ---- settings
        def settings_changed(self, _mon, file, other, _event):
            if util.SETTINGS.name in [f.get_basename() for f in (file, other) if f]:
                self.later("settings", 150, self.load_settings)

        def load_settings(self):
            """settings.json changed: use it from now on, the controllers left as they are. One that can't be read
            changes nothing."""
            if why := util.unreadable(util.SETTINGS, dict):
                log("settings.json can't be read, going on as it was:", why)
                return
            old, self.opt = self.opt, options(util.settings().get("pad"))
            if old == self.opt:
                return
            log("settings:", ", ".join(f"{k} {v}" for k, v in self.opt.items() if v != old[k]))
            self.activity.dz = self.opt["deadzone"]
            if self.opt["mode"] != old["mode"]:     # (a mode held for now, `pad.py mode`, stays when it's something else)
                self.hold(self.opt["mode"])

        def hold(self, mode):
            """A mode held from Settings ("desktop" | "game"; anything else: automatic); every window follows it again."""
            self.forced = mode if mode in HOLDS else None
            self.choices.clear()
            self.apply_mode()

        def key(self, code, down):
            self.kbd.write(e.EV_KEY, code, 1 if down else 0)
            self.kbd.syn()

        def send(self, events):
            for code, value in events:
                self.kbd.write(e.EV_KEY, code, value)
                self.kbd.syn()

        def tap(self, *codes):
            for c in codes:
                self.kbd.write(e.EV_KEY, c, 1)
                self.kbd.syn()
            for c in reversed(codes):
                self.kbd.write(e.EV_KEY, c, 0)
                self.kbd.syn()

        def button(self, code, down):
            self.ptr.write(e.EV_KEY, code, 1 if down else 0)
            self.ptr.syn()

        def flat_pointer(self):
            """KWin accelerates a mouse's motion; ours is already shaped: flat, at its own speed."""
            try:
                sysname = next((d.name for d in Path("/sys/class/input").glob("event*")
                                if (d / "device/name").read_text().strip() == "Atom Pad Pointer"), "")
                if not sysname:
                    return False
                o = bus.get_object("org.kde.KWin", f"/org/kde/KWin/InputDevice/{sysname}", introspect=False)
                props = dbus.Interface(o, "org.freedesktop.DBus.Properties")
                props.Set("org.kde.KWin.InputDevice", "pointerAccelerationProfileFlat", dbus.Boolean(True), signature="ssv")
                props.Set("org.kde.KWin.InputDevice", "pointerAcceleration", dbus.Double(0.0), signature="ssv")
            except dbus.DBusException as err:
                log("flat pointer:", err.get_dbus_message())
            return False

        # ---- controllers come and go
        def rescan(self):
            paths = set()
            for p in list_devices():
                try:
                    real = os.path.realpath(f"/sys/class/input/{os.path.basename(p)}/device")
                    if TEST and Path(real, "name").read_text().strip() != TEST_PAD:
                        continue
                    if not TEST and "/virtual/input/" in real:
                        continue                        # made by uinput: ours, test pads, Steam's
                    if p in self.pads:
                        paths.add(p)
                        continue
                    dev = InputDevice(p)
                    caps = dev.capabilities()
                    if e.BTN_SOUTH not in caps.get(e.EV_KEY, []) or e.EV_ABS not in caps:
                        dev.close()
                        continue
                except OSError:
                    continue
                pad = Pad(dev)
                pad.watch = GLib.io_add_watch(dev.fd, GLib.PRIORITY_HIGH, GLib.IO_IN | GLib.IO_ERR | GLib.IO_HUP,
                                              lambda fd, cond, pad=pad: self.read(pad, cond))
                self.pads[p] = pad
                paths.add(p)
                log("controller:", pad.name, p)
            for p in list(self.pads):
                if p not in paths:
                    self.drop(self.pads[p])
            self.apply_mode()

        def drop(self, pad):
            log("controller gone:", pad.name)
            if pad.watch:
                GLib.source_remove(pad.watch)
                pad.watch = None
            try:
                pad.dev.close()
            except OSError:
                pass
            self.pads.pop(pad.path, None)
            self.activity.drop(pad.path)
            self.release_all()
            for t in ("chord", "guide"):        # (a chord or a Guide hold it was in the middle of)
                self.cancel(t)
            self.stick_dir = None
            self.chordheld = dict.fromkeys(self.chordheld, False)
            self.chord_done = False

        def release_all(self):
            self.osk_up()
            for name in list(self.held):
                self.undo(name)

        # ---- modes
        def wid(self):
            return str(self.focus.get("id") or "")

        def mode(self):
            return pick(self.game, self.forced, self.choices.get(self.wid()), self.osk, self.shell, self.locked)

        def set_locked(self, on):
            on = bool(on)
            if on == self.locked:
                return
            log("screen locked" if on else "screen unlocked")
            for t in ("chord", "guide", "cursor", "textfield", "lock-wake", "lock-show", "lock-idle", "dpad-repeat"):
                self.cancel(t)
            self.chordheld = dict.fromkeys(self.chordheld, False)
            self.chord_done = False
            self.locked, self.lock_fresh, self.lock_typed, self.locked_at = on, on, 0, time.monotonic()
            self.stick_dir = "held"
            if self.osk:
                self.show_keyboard(False)       # the lock screen starts clean, and so does the desktop after it
            post({"locked": on})
            self.apply_mode()

        def apply_mode(self):
            m = self.mode()
            grab = m in ("desktop", "osk", "menu")
            for pad in self.pads.values():
                if grab and not pad.grabbed and pad.held():
                    # (grabbed now, the game, or the launcher, would never see those buttons come back up: View
                    # and Menu right after the chord, most of all) once the hands let go
                    self.later("grab", 100, self.apply_mode)
                    continue
                pad.grab(grab)
            if m in ("game", "shell"):
                self.release_all()
                self.stick_dir = None
            self.send(self.mods.set(live=self.osk and m == "osk"))     # (down only while the keyboard has the controller)
            if getattr(self, "_mode", None) != m:
                log("mode", m)
                self._mode = m

        # ---- reading
        def read(self, pad, cond):
            if cond & (GLib.IO_ERR | GLib.IO_HUP):
                self.drop(pad)
                return False
            try:
                for ev in pad.reader.read():
                    self.event(pad, ev)
            except BlockingIOError:
                pass
            except OSError:
                self.drop(pad)
                return False
            return True

        def note_activity(self):
            """Report real controller input to KWin so idle dim/DPMS/lock don't fire while playing."""
            act = self.activity.poke(time.monotonic())
            if not act:
                return
            call("org.freedesktop.ScreenSaver", "/ScreenSaver", "org.freedesktop.ScreenSaver", "SimulateUserActivity")
            if act == "wake":
                # Idle-blanked screens wake via PowerDevil's resume handler; a manually blanked screen needs DPMS on.
                self.later("wake", 300, self.wake_screens)

        def wake_screens(self):
            if not screens_off():
                return
            try:
                Gio.Subprocess.new(["kscreen-doctor", "--dpms", "on"],
                                   Gio.SubprocessFlags.STDOUT_SILENCE | Gio.SubprocessFlags.STDERR_SILENCE)
            except Exception as err:
                log("wake screens:", err)

        def event(self, pad, ev):
            m = self.mode()
            # (every mode: the launcher's search asks for the keyboard too) A or the D-pad: what puts you into a text
            # field (B going back to a window whose field still has the focus mustn't bring the keyboard)
            if (ev.type == e.EV_KEY and ev.value == 1 and ev.code == e.BTN_SOUTH) or (ev.type == e.EV_ABS and ev.code in (e.ABS_HAT0X, e.ABS_HAT0Y) and ev.value):
                self.last_pad_input = time.monotonic()
            if ev.type == e.EV_ABS:
                if ev.code in (e.ABS_HAT0X, e.ABS_HAT0Y):
                    i = 0 if ev.code == e.ABS_HAT0X else 1
                    v = (ev.value > 0) - (ev.value < 0)
                    if v != pad.hat[i]:
                        self.note_activity()
                        if pad.hat[i]:
                            self.dpad(m, i, pad.hat[i], False)
                        pad.hat[i] = v
                        if v:
                            self.dpad(m, i, v, True)
                    return
                ax = pad.axes.get(ev.code)
                if not ax:
                    return
                role, info = ax
                pad.v[role] = pad.norm(role, info, ev.value)
                if self.activity.axis(pad.path, role, pad.v):
                    self.note_activity()
                if self.stick_dir == "held" and math.hypot(pad.v["lx"], pad.v["ly"]) < 0.4:
                    self.stick_dir = None
                if role in ("lt", "rt"):
                    self.trigger(m, pad, role)
                elif m == "menu" or self.locked and m == "osk":
                    self.stick_keys(pad)
                elif self.locked and self.lock_fresh:       # (nothing for the pointer yet: a resting stick drifts)
                    if (self.opt["osk_auto"] and time.monotonic() - self.locked_at > 1.2
                            and math.hypot(pad.v["lx"], pad.v["ly"]) > 0.6):
                        self.lock_press("stick")
                elif m in ("desktop", "osk") and self.loop_id is None and self.moving(pad):
                    self.t_last = time.monotonic()
                    self.loop_id = GLib.timeout_add(TICK_MS, self.tick)
            elif ev.type == e.EV_KEY:
                down = ev.value != 0
                if ev.value == 2:           # (the kernel's own autorepeat on a held button)
                    return
                self.note_activity()
                d = {e.BTN_DPAD_UP: (1, -1), e.BTN_DPAD_DOWN: (1, 1), e.BTN_DPAD_LEFT: (0, -1), e.BTN_DPAD_RIGHT: (0, 1)}.get(ev.code)
                if d:
                    self.dpad(m, d[0], d[1], down)
                    return
                name = {e.BTN_SOUTH: "a", e.BTN_EAST: "b", pad.west: "x", pad.north: "y", e.BTN_TL: "lb",
                        e.BTN_TR: "rb", e.BTN_SELECT: "view", e.BTN_START: "menu", e.BTN_MODE: "guide",
                        e.BTN_THUMBL: "l3", e.BTN_THUMBR: "r3", e.KEY_RECORD: "share"}.get(ev.code)
                if name:
                    self.press(m, name, down)

        def moving(self, pad):
            dz = self.opt["deadzone"]
            return math.hypot(pad.v["lx"], pad.v["ly"]) > dz or math.hypot(pad.v["rx"], pad.v["ry"]) > dz

        def stick_keys(self, pad):
            """Menu mode: the left stick pushed well over is an arrow key, held while it stays over (KWin repeats
            it, as the D-pad's); back near the centre lets go. On the lock screen it walks the keyboard, as the D-pad."""
            x, y = pad.v["lx"], pad.v["ly"]
            r = math.hypot(x, y)
            now = self.stick_dir
            if now == "held":
                return
            want = None
            if r > 0.6 or (now and r > 0.4):
                want = ("right" if x > 0 else "left") if abs(x) >= abs(y) else ("down" if y > 0 else "up")
            if want == now:
                return
            self.stick_dir = want
            if self.locked:
                for d, down in ((now, False), (want, True)):
                    if d:
                        self.dpad("osk", int(d in ("up", "down")), 1 if d in ("right", "down") else -1, down)
                return
            if now:
                self.undo("stick-" + now)
            if want:
                self.last = "keys"
                self.do("stick-" + want, [("key", {"left": e.KEY_LEFT, "right": e.KEY_RIGHT, "up": e.KEY_UP, "down": e.KEY_DOWN}[want])])

        # ---- the sticks: one loop while either is off centre
        def tick(self):
            now = time.monotonic()
            dt = min(0.05, max(0.0, now - self.t_last))
            self.t_last = now
            m = self.mode()
            if m not in ("desktop", "osk") or self.locked and (m == "osk" or self.lock_fresh):
                self.loop_id = None
                return False
            dz = self.opt["deadzone"]
            # (several pads: the one pushed furthest)
            lx = ly = rx = ry = 0.0
            for p in self.pads.values():
                if math.hypot(p.v["lx"], p.v["ly"]) > math.hypot(lx, ly):
                    lx, ly = p.v["lx"], p.v["ly"]
                if math.hypot(p.v["rx"], p.v["ry"]) > math.hypot(rx, ry):
                    rx, ry = p.v["rx"], p.v["ry"]
            active = False
            r = math.hypot(lx, ly)
            if r > dz:
                active = True
                t = min(1.0, (r - dz) / (1 - dz))
                # held at full tilt for a moment, it speeds up (a wide desktop is crossed in a second or so)
                self.full_tilt = self.full_tilt + dt if t > 0.97 else 0.0
                boost = 1 + min(1.3, max(0.0, self.full_tilt - 0.3) * 2.2)
                speed = self.opt["speed"] * (t ** 2.3) * boost * (0.3 if self.precise else 1)
                self.acc[0] += lx / r * speed * dt
                self.acc[1] += ly / r * speed * dt
                ix, iy = int(self.acc[0]), int(self.acc[1])
                self.acc[0] -= ix
                self.acc[1] -= iy
                if ix or iy:
                    if ix:
                        self.ptr.write(e.EV_REL, e.REL_X, ix)
                    if iy:
                        self.ptr.write(e.EV_REL, e.REL_Y, iy)
                    self.ptr.syn()
                if self.last != "pointer":
                    self.last = "pointer"
                self.last_pad_input = now
            else:
                self.full_tilt = 0.0
                self.acc[0] = self.acc[1] = 0.0
            r2 = math.hypot(rx, ry)
            if r2 > dz:
                active = True
                t = min(1.0, (r2 - dz) / (1 - dz))
                s = self.opt["scroll"] * 120 * (t ** 2.0)      # (hi-res wheel units)
                self.acc[2] += -ry / r2 * s * dt          # (pushed up: the page goes up, as a wheel turned up)
                self.acc[3] += rx / r2 * s * dt
                wrote = False
                for i, (hi, lo) in ((2, (e.REL_WHEEL_HI_RES, e.REL_WHEEL)), (3, (e.REL_HWHEEL_HI_RES, e.REL_HWHEEL))):
                    n = int(self.acc[i])
                    if not n:
                        continue
                    self.acc[i] -= n
                    self.ptr.write(e.EV_REL, hi, n)
                    w = i - 2
                    self.wheel120[w] += n
                    whole = int(self.wheel120[w] / 120)
                    if whole:
                        self.wheel120[w] -= whole * 120
                        self.ptr.write(e.EV_REL, lo, whole)
                    wrote = True
                if wrote:
                    self.ptr.syn()
                self.last_pad_input = now
            else:
                self.acc[2] = self.acc[3] = 0.0
            if not active:
                self.loop_id = None
                return False
            return True

        # ---- the D-pad
        def dpad(self, m, axis, sign, down):
            name = ("left", "right", "up", "down")[axis * 2 + (sign > 0)]
            if not down:                # (a release always lets go of what the press did, whatever the mode now)
                self.undo("dpad-" + name)
                self.cancel("dpad-repeat")
                if m != "osk":
                    return
            if m in ("game", "shell"):
                return
            if down:
                self.last = "keys"
                self.last_pad_input = time.monotonic()
                if self.locked and m != "osk":
                    self.lock_press("dpad")
                    return
            if m == "osk":          # the keyboard isn't focused (the text field is): its moves go over D-Bus
                dx, dy = (sign, 0) if axis == 0 else (0, sign)
                if down:
                    self.lock_awake()
                    post({"osk": "move", "dx": dx, "dy": dy, "pad": True})
                    self.later("dpad-repeat", 380, lambda: self.repeat_move(dx, dy))
                else:
                    self.cancel("dpad-repeat")
                return
            code = {"left": e.KEY_LEFT, "right": e.KEY_RIGHT, "up": e.KEY_UP, "down": e.KEY_DOWN}[name]
            self.do("dpad-" + name, [("key", code)])        # (held: KWin repeats it, as a held arrow key)

        def repeat_move(self, dx, dy):
            if self.mode() != "osk":
                return
            self.lock_awake()
            post({"osk": "move", "dx": dx, "dy": dy, "pad": True})
            self.later("dpad-repeat", 115, lambda: self.repeat_move(dx, dy))

        # ---- the triggers (as buttons, with some hysteresis)
        def trigger(self, m, pad, role):
            v, on = pad.v[role], getattr(pad, role + "_on", False)
            if not on and v > 0.55:
                setattr(pad, role + "_on", True)
                self.press(m, role, True)
            elif on and v < 0.35:
                setattr(pad, role + "_on", False)
                self.press(m, role, False)

        # ---- the buttons
        def press(self, m, name, down):
            if name == "guide":
                if not self.locked:
                    self.guide(m, down)
                return
            if not down and name in self.held:
                self.undo(name)
            if not down and name == "a":
                self.osk_up()
            if not down and name in self.osk_uses:
                self.osk_uses.discard(name)
                self.osk_used()
            if name in ("view", "menu"):        # (every mode: held together they switch it; a tap does theirs on release)
                self.chord(name, down)
                return
            if m in ("game", "shell"):
                return
            if not down:
                self.undo(name)
                return
            if name == "share":
                if not self.locked:
                    self.tap(e.KEY_SYSRQ)
            elif m == "menu":
                self.menu_press(name)
            elif m == "osk":
                self.osk_press(name)
            elif self.locked:
                self.lock_press(name)
            else:
                self.desktop_press(name)

        def do(self, name, actions):
            """Press what a button does and keep it for its release."""
            for kind, code in actions:
                (self.button if kind == "btn" else self.key)(code, True)
            self.held[name] = actions

        def undo(self, name):
            actions = self.held.pop(name, [])
            for kind, code in reversed(actions):
                (self.button if kind == "btn" else self.key)(code, False)
            if ("btn", e.BTN_LEFT) in actions and self.over_x11 and self.opt["osk_auto"]:
                self.later("cursor", 250, self.look_at_cursor)

        def lock_press(self, name):
            """A button on the lock screen while the keyboard is hidden."""
            what = locked_press(name, self.osk, self.last == "pointer", self.lock_fresh)
            if what == "keyboard":
                self.show_keyboard(True)
            elif what == "click":
                self.do(name, [("btn", e.BTN_LEFT)])
            elif what == "esc":
                self.do(name, [("key", e.KEY_ESC)])

        def desktop_press(self, name):
            pointer = self.last == "pointer"
            if name == "a":
                self.do(name, [("btn", e.BTN_LEFT)] if pointer else [("key", e.KEY_ENTER)])
            elif name == "b":
                self.do(name, [("key", e.KEY_ESC)])
            elif name == "x":
                self.do(name, [("btn", e.BTN_RIGHT)] if pointer else [("key", e.KEY_COMPOSE)])
            elif name == "y":
                self.show_keyboard(not self.osk, auto=False)
            elif name == "lb":
                self.do(name, [("key", e.KEY_LEFTCTRL), ("key", e.KEY_LEFTSHIFT), ("key", e.KEY_TAB)])
            elif name == "rb":
                self.do(name, [("key", e.KEY_LEFTCTRL), ("key", e.KEY_TAB)])
            elif name == "lt":
                self.do(name, [("key", e.KEY_LEFTALT), ("key", e.KEY_LEFT)])
            elif name == "rt":
                self.do(name, [("key", e.KEY_LEFTALT), ("key", e.KEY_RIGHT)])
            elif name == "r3":
                self.do(name, [("btn", e.BTN_MIDDLE)])
            elif name == "l3":
                self.precise = not self.precise
                for p in self.pads.values():
                    p.buzz(40 if self.precise else 25)

        def menu_press(self, name):
            """The game menu: keys only (no pointer over a game); A stays down while held (Force quit's ring)."""
            if name == "a":
                self.do(name, [("key", e.KEY_ENTER)])
            elif name == "b":
                self.do(name, [("key", e.KEY_ESC)])
            elif name == "lb":
                self.do(name, [("key", e.KEY_LEFTSHIFT), ("key", e.KEY_TAB)])
            elif name == "rb":
                self.do(name, [("key", e.KEY_TAB)])

        def osk_up(self):
            """A no longer holds a key of the keyboard (let go, or the controller went away)."""
            if self.osk_down:
                self.osk_down = False
                post({"osk": "release"})

        def osk_press(self, name):
            keys = {"x": e.KEY_BACKSPACE, "y": e.KEY_SPACE, "lb": e.KEY_LEFT, "rb": e.KEY_RIGHT}
            self.lock_awake()
            if name == "a":
                if self.last == "pointer" and not self.locked:
                    self.do(name, [("btn", e.BTN_LEFT)])        # (with what the keyboard holds down: Ctrl+click)
                    self.osk_uses.add(name)
                else:
                    post({"osk": "press", "held": True, "pad": True})        # (the key stays lit, and repeats, until A is up)
                    self.osk_down = True
            elif name == "b":
                self.show_keyboard(False)
            elif name in keys:          # (with the keyboard's modifiers: Ctrl+Backspace, Shift+arrows, Super+Left)
                self.do(name, [("key", c) for c in self.mods.extra()] + [("key", keys[name])])
                self.osk_uses.add(name)
                self.lock_typed += name == "y"
            elif name == "lt":
                post({"osk": "shift"})
            elif name == "rt":
                post({"osk": "layer"})
            elif name == "r3":
                self.do(name, [("btn", e.BTN_MIDDLE)])
            elif name == "l3":
                self.precise = not self.precise

        # ---- View / Menu: a tap does theirs (on release), both held for a second switch game mode
        def chord(self, name, down):
            if down:
                if self.mode() in ("shell", "menu"):    # (the launcher's own: View is Atom Manager, Menu its top bar)
                    return
                self.chordheld[name] = True
                if not self.locked and all(self.chordheld.values()):
                    self.later("chord", 1000, self.chord_fire)
                return
            was = self.chordheld[name]
            self.chordheld[name] = False
            self.cancel("chord")
            if self.chord_done:                 # (the chord's own releases do nothing)
                if not any(self.chordheld.values()):
                    self.chord_done = False
                return
            if not was or any(self.chordheld.values()) or self.mode() in ("game", "shell", "menu"):
                return
            if name == "view":
                if self.mode() == "osk":
                    post({"osk": "flip"})       # (the keyboard to the top of the screen, or back down)
                elif not self.locked:
                    call("org.kde.kglobalaccel", "/component/kwin", "org.kde.kglobalaccel.Component",
                         "invokeShortcut", "Overview", sig="s")
            elif self.mode() == "osk":
                self.lock_awake()
                if self.locked and not self.lock_typed:     # (an empty password: a failed login)
                    return
                self.lock_typed = 0
                self.send(self.mods.key(e.KEY_ENTER, self.mods.bits()))
                self.osk_used()
            elif self.locked:
                self.lock_press(name)
            else:
                self.tap(e.KEY_LEFTALT, e.KEY_TAB)

        def chord_fire(self):
            """The window in front gets the other mode, for as long as it lives (or until the chord again)."""
            self.chord_done = True
            wid = self.wid()
            choice = flip(self.game, self.forced, self.choices.pop(wid, None))
            if choice:
                self.choices[wid] = choice
                while len(self.choices) > 32:           # (closed windows' choices: their ids never come back)
                    self.choices.pop(next(iter(self.choices)))
            log("View + Menu:", self.focus.get("cls"), choice or "automatic")
            self.apply_mode()
            on = self.mode() == "game"
            call("org.kde.plasmashell", "/org/kde/osdService", "org.kde.osdService", "showText",
                 "input-gamepad", "Controller: game mode" if on else "Controller: desktop mode", sig="ss")
            for p in self.pads.values():
                p.buzz(160 if on else 70)

        # ---- Guide: the launcher, held the power page; on a game, held: the game menu (tapped there: closes it)
        def guide(self, m, down):
            if down:
                self.guide_long = False
                self.later("guide", 600, self.guide_held)
                return
            if "guide" in self.timers:
                self.cancel("guide")
                if self.guide_long:
                    return
                if m == "menu":
                    post({"action": "gamemenu", "close": True})
                elif m != "game":
                    if self.osk:
                        self.show_keyboard(False)
                    post({"input": "pad"})      # (first, on the same bus: the launcher opens showing the pad's buttons)
                    call("org.kde.plasmashell", "/PlasmaShell", "org.kde.PlasmaShell", "activateLauncherMenu")

        def guide_held(self):
            self.guide_long = True
            m = self.mode()
            if m == "menu":
                return
            if self.open_menu("pad"):
                pass
            elif m == "game":       # (a window held in game mode that isn't a game: the launcher, as before)
                post({"input": "pad"})
                call("org.kde.plasmashell", "/PlasmaShell", "org.kde.PlasmaShell", "activateLauncherMenu")
            else:
                post({"action": "power"})
            for p in self.pads.values():
                p.buzz(60)

        def open_menu(self, how):
            """The game menu over the focused window, when it's a game (False: it isn't)."""
            wid = self.wid()
            choice = self.choices.get(wid)
            if self.locked or self.shell or not wants_menu(self.game, choice):
                return False
            if self.osk:
                self.show_keyboard(False)
            f = self.focus
            post({"action": "gamemenu", "input": how, "pointer": self.mode() != "game", "pad": True,
                  "window": {"id": wid, "pid": int(f.get("pid") or 0), "cls": f.get("cls") or "",
                             "caption": f.get("caption") or "", "screen": f.get("screen") or self.screen}})
            log("game menu:", f.get("cls"), f"({how})")
            return True

        def choose(self, wid, want):
            """The game menu: the window's controller ("desktop" = the pointer, "game" = back to the game)."""
            wid = str(wid)
            game = self.game if wid == self.wid() else True       # (the menu's window: a game)
            c = choose(game, self.forced, want)
            if c:
                self.choices[wid] = c
                while len(self.choices) > 32:
                    self.choices.pop(next(iter(self.choices)))
            else:
                self.choices.pop(wid, None)
            log("game menu: controller", want, "for", wid)
            self.apply_mode()
            on = (c or self.forced or ("game" if game else "desktop")) == "game"
            call("org.kde.plasmashell", "/org/kde/osdService", "org.kde.osdService", "showText",
                 "input-gamepad", "Controller: game mode" if on else "Controller: the pointer", sig="ss")
            for p in self.pads.values():
                p.buzz(160 if on else 70)

        # ---- the on-screen keyboard
        def osk_used(self):
            """The controller typed a key or clicked with the keyboard's modifiers: the one-key ones are spent."""
            if self.mods.used():
                post({"osk": "used"})

        def set_mods(self, on):
            self.send(self.mods.set(on=on, live=self.osk and self.mode() == "osk"))

        def lock_awake(self):
            """The controller is busy on the lock screen: its prompt stays up, or comes back (KDE takes it away 10 s
            after it came, unless the pointer is over it and something is typed; the pointer moving brings it, on the
            pointer's screen, but for the first move after locking). The keyboard goes after 30 s of nothing."""
            if not self.locked:
                return
            steps = iter((1, -1, -1, 1) if self.lock_fresh else (1, -1))

            def step():
                dx = next(steps, None)
                if dx is not None:
                    self.ptr.write(e.EV_REL, e.REL_X, dx)
                    self.ptr.syn()
                    self.later("lock-wake", 25, step)
            if "lock-wake" not in self.timers:
                step()
            self.lock_fresh = False
            self.later("lock-idle", 30000, self.lock_idle)

        def lock_idle(self):
            self.show_keyboard(False)
            self.lock_fresh = True

        def show_keyboard(self, on, auto=False):
            self.osk_auto = auto and on
            self.stick_dir = "held"
            self.cancel("lock-show")
            if not (on and self.locked):
                post({"osk": "show", "screen": self.screen} if on else {"osk": "hide"})
                return
            # (the prompt first: the pointer moving there decides which screen has it, and the keyboard goes there)
            self.lock_awake()
            self.later("lock-show", 120, lambda: post({"osk": "show", "screen": self.screen, "pad": True}))

        def text_input(self, active):
            """A text field has (or lost) the focus, says KWin or an X11 app's pointer: the keyboard comes for the
            controller, or goes."""
            if self.locked or self.mode() == "game":        # (locked: lock_press brings it)
                return
            recent = time.monotonic() - self.last_pad_input < 3.25    # (the controller just put it there)
            move = osk_move(active, self.osk, self.osk_auto, recent, self.opt["osk_auto"])
            if move is not None:
                log("a text field took the focus: the keyboard comes up" if move
                    else "the text field let go: the keyboard goes")
                self.show_keyboard(move, auto=True)

        def look_at_cursor(self):
            """A click in an X11 app: with the I-beam, it was in a text field."""
            def done(proc, result):
                proc.wait_finish(result)
                if self.over_x11:
                    self.text_input(proc.get_if_exited() and proc.get_exit_status() == 0)
            if self.over_x11:
                Gio.Subprocess.new([sys.executable, __file__, "cursor"],
                                   Gio.SubprocessFlags.STDERR_SILENCE).wait_async(None, done)

        # ---- typing (the on-screen keyboard)
        def load_layout(self):
            lay, var = active_layout()
            try:
                self.keymap = Keymap(lay, var)
            except (OSError, RuntimeError) as err:
                log("layout:", err)
                self.keymap = None
                return
            util.write_if_changed(LAYOUT_FILE, json.dumps(self.keymap.json(), ensure_ascii=False) + "\n")
            log("layout", lay, var)

        def type_key(self, code, mods):
            self.type_jobs([("key", code, mods)])

        def type_text(self, text):
            """Keys for what the layout types; the rest (a run of it at a time) through the input method, else
            the clipboard."""
            self.type_jobs(pieces(text, self.keymap.chars if self.keymap else {}))

        def type_jobs(self, jobs=()):
            """Type these in order, after what's still being typed: a run of text takes other programs, which are
            never waited for here (the pointer would stop)."""
            self.jobs.extend(jobs)
            while self.jobs and not self.typing:
                kind, *what = self.jobs.popleft()
                if self.locked:
                    self.lock_typed = 0 if kind == "key" and what[0] == e.KEY_ENTER else self.lock_typed + 1
                if kind == "tap":
                    self.tap(*what)
                elif kind == "key":
                    self.send(self.mods.key(*what))
                else:
                    self.typing = True
                    self.commit(*what)

        def typed(self):
            self.typing = False
            self.type_jobs()

        def commit(self, text):
            """Into the focused text field through Atom Pad's input method (pkg/atom-pad-im, KWin starts it): any
            character, no clipboard. When it isn't running or no field has the focus: the clipboard (never while
            locked, so password characters never enter the clipboard)."""
            def fallback():
                self.typed() if self.locked else self.paste(text)
            bus.call_async("org.viviatech.AtomPadIM", "/IM", "org.viviatech.AtomPadIM", "Commit", "s", (text,),
                           lambda done: self.typed() if done else fallback(), lambda err: fallback(),
                           timeout=0.5)

        def paste(self, text):
            """A character the layout can't type: through the clipboard (wl-copy, then Ctrl+V; a terminal's
            Ctrl+Shift+V), which gets what it held back (its text, or its first type) half a second after the last."""
            window = self.wid()

            def types(out):
                names = (out or b"").decode(errors="replace").split()
                kind = next((t for t in names if t.startswith("text/plain")), names[0] if names else None)
                if kind:
                    clipboard(["wl-paste", "-n", "-t", kind], lambda out: keep(kind, out))
                else:
                    keep(None, None)

            def keep(kind, content):
                self.clip = (kind, content)
                clipboard(["wl-copy", "--", text], copied)

            def copied(out):
                if out is None:
                    log("paste: no wl-copy")
                    self.clip = None
                    self.typed()
                else:
                    GLib.timeout_add(60, press)

            def press():
                if self.wid() == window:                    # (else: another window came in front meanwhile)
                    live = self.mods.live
                    self.send(self.mods.set(live=False))    # (the keyboard's held Alt or Shift would change the paste)
                    term = (self.focus.get("cls") or "").lower() in TERMINALS
                    self.tap(e.KEY_LEFTCTRL, e.KEY_LEFTSHIFT, e.KEY_V) if term else self.tap(e.KEY_LEFTCTRL, e.KEY_V)
                    self.send(self.mods.set(live=live))
                self.later("clipboard", 500, self.clipboard_back)
                GLib.timeout_add(120, self.typed)           # (the app reads the clipboard before what follows)
                return False

            self.cancel("clipboard")
            if self.clip:                   # (still the last paste's: what it held before that is what goes back)
                keep(*self.clip)
            else:
                clipboard(["wl-paste", "--list-types"], types)

        def clipboard_back(self):
            if self.typing:                 # (a paste after this one puts it back, or this does once it's done)
                self.later("clipboard", 500, self.clipboard_back)
                return
            (kind, content), self.clip, self.typing = self.clip, None, True
            clipboard(["wl-copy", "--clear"] if content is None else ["wl-copy", "-t", kind],
                      lambda out: self.typed(), content)

        # ---- status
        def status(self):
            return {"mode": self.mode(), "forced": self.forced, "choice": self.choices.get(self.wid()), "game": self.game,
                    "shell": self.shell, "locked": self.locked, "osk": self.osk, "mods": self.mods.status(),
                    "last": self.last, "precise": self.precise, "focus": self.focus, "screen": self.screen,
                    "pads": [{"name": p.name, "path": p.path, "grabbed": p.grabbed} for p in self.pads.values()]}

    d = Daemon()

    def only(name, sender):
        """Refuse a caller that isn't the owner of `name`: what types and clicks is for the shell's keyboard and game
        menu, what says where the focus is for KWin. It keeps other apps on the session bus (a sandboxed one that may
        talk to it, a script with the wrong name) from working the controller's keyboard. It's no wall against a
        program that runs as the user outside a sandbox: that one can do what the user can."""
        try:
            if is_owner(sender, name, bus.get_name_owner, lambda n: bus.call_blocking(
                    dbus.BUS_DAEMON_NAME, dbus.BUS_DAEMON_PATH, dbus.BUS_DAEMON_IFACE, "GetConnectionUnixProcessID",
                    "s", (n,))):
                return
        except dbus.DBusException:
            pass                                # (nobody owns the name, or the caller is gone)
        raise dbus.DBusException(f"only {name} may call this", name="org.freedesktop.DBus.Error.AccessDenied")

    class Service(dbus.service.Object):
        @dbus.service.method(IFACE, in_signature="s", sender_keyword="sender")
        def Shell(self, kind, sender=None):
            only(SHELL, sender)
            d.shell = str(kind)
            d.apply_mode()

        @dbus.service.method(IFACE, in_signature="s", sender_keyword="sender")
        def Osk(self, state, sender=None):      # {"shown": bool, "screen": name}
            only(SHELL, sender)
            # (JSON: QML's D-Bus sends numbers as doubles)
            try:
                d.osk = bool(json.loads(str(state)).get("shown"))
            except (ValueError, AttributeError):
                d.osk = False
            if not d.osk:
                d.osk_auto = False
                d.cancel("dpad-repeat")
                d.send(d.mods.set(on={}, live=False))     # (it starts with none on next time)
            d.apply_mode()

        @dbus.service.method(IFACE, in_signature="s", sender_keyword="sender")
        def Focus(self, info, sender=None):
            only(KWIN, sender)
            wid = d.wid()
            try:
                d.focus = json.loads(str(info)) or {}
            except ValueError:
                d.focus = {}
            if d.osk and d.osk_auto and d.wid() != wid:
                vk_changed()                    # (an X11 app's field: nothing else says it lost the focus)
            game = is_game(d.focus)
            choice = d.choices.get(d.wid())
            if (game, choice) != (d.game, getattr(d, "_choice", None)):
                log("focus", d.focus.get("cls"), "(a game)" if game else "",
                    f"(View + Menu: {choice})" if choice else "")
            d.game, d._choice = game, choice
            d.apply_mode()

        @dbus.service.method(IFACE, in_signature="s", sender_keyword="sender")
        def Screen(self, name, sender=None):   # KWin's active screen changed (the KWin script)
            only(KWIN, sender)
            d.screen = str(name)

        @dbus.service.method(IFACE, in_signature="b", sender_keyword="sender")
        def OverX11(self, over, sender=None):   # the pointer is over an X11 app that has the focus (the KWin script)
            only(KWIN, sender)
            d.over_x11 = bool(over)

        @dbus.service.method(IFACE, in_signature="s", sender_keyword="sender")
        def Mods(self, state, sender=None):
            only(SHELL, sender)
            # the keyboard's modifiers: {"shift"|"ctrl"|"alt"|"meta": 0 off | 1 next key | 2 locked}
            try:
                on = json.loads(str(state))
                d.set_mods(on if isinstance(on, dict) else {})
            except ValueError as err:
                log("Mods:", err)

        @dbus.service.method(IFACE, in_signature="s", sender_keyword="sender")
        def Key(self, key, sender=None):   # {"code": evdev code, "mods": 1 Shift | 2 AltGr | 4 Ctrl | 8 Alt | 16 Super}
            only(SHELL, sender)
            try:
                k = json.loads(str(key))
                d.type_key(int(k["code"]), int(k.get("mods", 0)))
            except (ValueError, KeyError, TypeError) as err:
                log("Key:", err)

        @dbus.service.method(IFACE, in_signature="s", sender_keyword="sender")
        def Text(self, text, sender=None):
            only(SHELL, sender)
            d.type_text(str(text))

        @dbus.service.method(IFACE, out_signature="s")
        def Layout(self):
            return json.dumps(d.keymap.json() if d.keymap else {}, ensure_ascii=False)

        @dbus.service.method(IFACE, out_signature="s")
        def Status(self):
            return json.dumps(d.status())

        @dbus.service.method(IFACE, out_signature="b")
        def Menu(self):                 # Meta+Esc (pad.py menu): the game menu, if a game has the focus
            return d.open_menu("keys")

        @dbus.service.method(IFACE, in_signature="s", sender_keyword="sender")
        def Tap(self, codes, sender=None):
            only(SHELL, sender)
            # keys pressed together then let go (JSON evdev codes): the game menu's tools
            try:
                d.tap(*[int(c) for c in json.loads(str(codes))][:4])
            except (ValueError, TypeError) as err:
                log("Tap:", err)

        @dbus.service.method(IFACE, in_signature="ss", sender_keyword="sender")
        def Choose(self, wid, want, sender=None):   # the game menu's "Use the pointer" / "Give the game the controller"
            only(SHELL, sender)
            d.choose(str(wid), str(want) or None)

        @dbus.service.method(IFACE, in_signature="s")
        def Mode(self, m):
            d.hold(str(m))

    name = dbus.service.BusName(NAME, bus, do_not_queue=True)
    svc = Service(name, PATH)  # noqa: F841
    log("on the bus as", name.get_name(), bus.get_unique_name())

    # KWin: the focused window (games), and whether a text field has the focus (the keyboard)
    def load_script():
        js = CACHE / "kwin-pad" / f"focus-{os.getpid()}.js"     # (a fresh path: KWin caches scripts by path)
        js.parent.mkdir(parents=True, exist_ok=True)
        for old in js.parent.glob("focus-*.js"):
            old.unlink(missing_ok=True)
        js.write_text(FOCUS_JS)
        try:
            s = dbus.Interface(bus.get_object("org.kde.KWin", "/Scripting", introspect=False), "org.kde.kwin.Scripting")
            if s.isScriptLoaded(SCRIPT_NAME):
                s.unloadScript(SCRIPT_NAME)
            sid = s.loadScript(str(js), SCRIPT_NAME)
            bus.get_object("org.kde.KWin", f"/Scripting/Script{sid}", introspect=False).run(dbus_interface="org.kde.kwin.Script")
        except dbus.DBusException as err:
            log("KWin script:", err.get_dbus_message())
        else:
            log("KWin script loaded:", sid)
        return False
    GLib.timeout_add(300, load_script)

    def vk_now():
        try:
            p = dbus.Interface(bus.get_object("org.kde.KWin", "/VirtualKeyboard", introspect=False), "org.freedesktop.DBus.Properties")
            return bool(p.Get("org.kde.kwin.VirtualKeyboard", "active"))
        except dbus.DBusException:
            return None

    def vk_changed(*a):
        # (settled: a field has to keep the focus for a moment; focus passing through a terminal on its way to
        # another window flips it on and off)
        def settle():
            v = vk_now()
            if v is not None:
                d.text_input(v)
        d.later("textfield", 250, settle)
    # (KWin's input method state: `active` follows the focused text field, whether or not an input method is
    # set up; activeClientSupportsTextInput only says the app could have one, and stays true)
    bus.add_signal_receiver(vk_changed, "activeChanged", "org.kde.kwin.VirtualKeyboard", "org.kde.KWin", "/VirtualKeyboard")
    bus.add_signal_receiver(lambda on: d.set_locked(bool(on)), "ActiveChanged", "org.freedesktop.ScreenSaver",
                            "org.freedesktop.ScreenSaver", "/ScreenSaver")
    bus.add_signal_receiver(lambda *a: d.load_layout(), "layoutChanged", "org.kde.KeyboardLayouts", None, "/Layouts")
    bus.add_signal_receiver(lambda *a: d.load_layout(), "layoutListChanged", "org.kde.KeyboardLayouts", None, "/Layouts")

    def ask_locked():
        try:
            o = bus.get_object("org.freedesktop.ScreenSaver", "/ScreenSaver", introspect=False)
            d.set_locked(bool(o.GetActive(dbus_interface="org.freedesktop.ScreenSaver")))
        except dbus.DBusException:
            pass
        return False
    GLib.timeout_add(200, ask_locked)

    # the shell's state now (it pushes changes: Atom Pad.qml)
    def ask_shell():
        try:
            o = bus.get_object("org.kde.plasmashell", "/Atom", introspect=False)
            st = json.loads(str(o.Peek("padShell", dbus_interface="org.viviatech.Atom")) or "null") or {}
            d.shell, d.osk = st.get("kind", ""), bool(st.get("osk", False))
            d.apply_mode()
        except (dbus.DBusException, ValueError, AttributeError):
            pass
        return False
    GLib.timeout_add(200, ask_shell)

    loop = GLib.MainLoop()
    from gi.repository import GLibUnix
    GLibUnix.signal_add(GLib.PRIORITY_DEFAULT, 15, loop.quit)
    GLibUnix.signal_add(GLib.PRIORITY_DEFAULT, 2, loop.quit)
    log("running")
    try:
        loop.run()
    finally:
        d.release_all()
        d.send(d.mods.set(live=False))
        for pad in list(d.pads.values()):
            pad.grab(False)
        try:
            s = dbus.Interface(bus.get_object("org.kde.KWin", "/Scripting", introspect=False), "org.kde.kwin.Scripting")
            s.unloadScript(SCRIPT_NAME)
        except dbus.DBusException:
            pass
        d.ptr.close()
        d.kbd.close()


def menu():
    """Meta+Esc: the game menu over the focused game. Through the daemon when it runs (it knows the window choices);
    else here: KWin says which window has the focus, is_game() decides, the shell is told directly."""
    try:
        if not client().Menu():
            osd("No game in front")
        return
    except Exception:
        pass
    from atom import kwinscript
    js = ("const w = workspace.activeWindow;"
          "answer(JSON.stringify(w ? { id: String(w.internalId), cls: String(w.resourceClass || ''), pid: w.pid || 0,"
          " caption: String(w.caption || ''), screen: w.output ? String(w.output.name || '') : '' } : {}));")
    try:
        info = json.loads(kwinscript.run(js, answer=True) or "{}")
    except (ValueError, Exception):
        info = {}
    if not info or not is_game(info):
        osd("No game in front")
        return
    import dbus
    data = {"action": "gamemenu", "input": "keys", "pointer": False, "pad": False, "window": info}     # (no daemon: no pointer switch)
    dbus.Interface(dbus.SessionBus().get_object("org.kde.plasmashell", "/Atom", introspect=False),
                   "org.viviatech.Atom").Post("pad", json.dumps(data))


def osd(text):
    try:
        import dbus
        dbus.Interface(dbus.SessionBus().get_object("org.kde.plasmashell", "/org/kde/osdService", introspect=False),
                       "org.kde.osdService").showText("input-gamepad", text)
    except Exception:
        pass


def client():
    import dbus
    return dbus.Interface(dbus.SessionBus().get_object(NAME, PATH, introspect=False), IFACE)


def main(argv):
    cmd = argv[1] if len(argv) > 1 else "status"
    if cmd == "run":
        run()
    elif cmd == "status":
        try:
            print(json.dumps(json.loads(str(client().Status())), indent=2))
        except Exception as err:
            sys.exit(f"pad.py: the daemon isn't running ({err})")
    elif cmd == "mode" and len(argv) > 2 and argv[2] in ("auto", "desktop", "game"):
        if "--save" in argv:            # (kept in settings.json too, as Settings' Game Keeper page does: Game Keeper's panel)
            from atom import util
            util.patch_settings({"pad": {"mode": None if argv[2] == "auto" else argv[2]}})
        try:
            client().Mode(argv[2])
        except Exception as err:
            print(f"pad.py: the daemon isn't running ({err})", file=sys.stderr)
        print(argv[2])
    elif cmd == "menu":
        menu()
    elif cmd == "cursor":
        sys.exit(0 if is_ibeam(*x11_cursor()) else 1)
    elif cmd == "layout":
        lay, var = active_layout()
        print(json.dumps(Keymap(lay, var).json(), ensure_ascii=False, indent=1))
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv)
