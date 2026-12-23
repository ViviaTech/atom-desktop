"""What Atom's two controller programs share: bin/pad.py (the desktop, the lock screen) and bin/login-pad.py (KDE's login
screen, which runs a root-owned copy of this file: keep it to the standard library and evdev, and free of anything of the
user's). The keyboard layout as an on-screen keyboard draws it, the controllers (which ones there are, their axes by role, their
buttons by place), the devices what they press goes out through, and whether a session is the one in front."""
import ctypes
import math
import os
import sys
from collections import namedtuple
from pathlib import Path

# (tests, tools/nested: a pipe. Only the pretend TEST_PAD counts as a controller then, and what's pressed goes down the
# pipe, for the nested KWin, never to this machine's own devices)
TEST = os.environ.get("ATOM_PAD_TEST", "")
TEST_PAD = os.environ.get("ATOM_PAD_TEST_NAME", "Atom test pad")        # (one per nested session, side by side)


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


def active_layout(otherwise=("us", "")):
    """(layout, variant) of KWin's active keyboard layout (org.kde.keyboard), or another when it can't say."""
    try:
        import dbus
        o = dbus.SessionBus().get_object("org.kde.keyboard", "/Layouts", introspect=False)
        layouts = o.getLayoutsList(dbus_interface="org.kde.KeyboardLayouts")
        i = int(o.getLayout(dbus_interface="org.kde.KeyboardLayouts"))
        lay = layouts[i] if 0 <= i < len(layouts) else layouts[0]
        return str(lay[0]) or "us", str(lay[1])
    except Exception:
        return otherwise


# ---------------------------------------------------------------------------- the controllers
# The keys that count as a button held (the grab waits for them to come up): BTN_MISC..BTN_THUMBR, the D-pad,
# BTN_TRIGGER_HAPPY*, Share (KEY_RECORD). A pad's kernel state can hold other keys down for good: the Xbox Wireless
# Controller over Bluetooth reports KEY_UNKNOWN down, and waiting on it left the controller ungrabbed in desktop
# mode, so Atom's own readers saw every press next to the keys sent here (two steps a D-pad press, the stick moving
# the focus as well as the pointer).
PAD_BUTTONS = frozenset(range(0x100, 0x13f)) | frozenset(range(0x220, 0x224)) | frozenset(range(0x2c0, 0x2e8)) | {167}


def buttons_down(keys):
    """Is a controller button among these keys held down (the device's EVIOCGKEY state)?"""
    return any(k in PAD_BUTTONS for k in keys)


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


DPAD = {0x220: (1, -1), 0x221: (1, 1), 0x222: (0, -1), 0x223: (0, 1)}      # BTN_DPAD_*: (axis, sign), as the hat's


class Pad:
    """One controller: its axes by role, its buttons by name (the face ones by place)."""

    def __init__(self, dev):
        from evdev import ecodes as e
        self.dev, self.path, self.name = dev, dev.path, dev.name
        caps = dev.capabilities()
        absinfo = dict(caps.get(e.EV_ABS, []))
        xbox = dev.info.vendor == 0x045E or "xbox" in dev.name.lower() or "x-box" in dev.name.lower()
        # (Xbox pads report their X as BTN_X = 0x133, which the kernel also calls BTN_NORTH: by place it's
        # the left one; Steam's own database says the same, x:b3. Pads that follow the kernel's spec put
        # the left button on BTN_WEST.)
        west, north = (e.BTN_X, e.BTN_Y) if xbox else (e.BTN_WEST, e.BTN_NORTH)
        self.names = {e.BTN_SOUTH: "a", e.BTN_EAST: "b", west: "x", north: "y", e.BTN_TL: "lb", e.BTN_TR: "rb",
                      e.BTN_SELECT: "view", e.BTN_START: "menu", e.BTN_MODE: "guide", e.BTN_THUMBL: "l3", e.BTN_THUMBR: "r3",
                      e.KEY_RECORD: "share"}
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
        self.pulled = {"lt": False, "rt": False}
        self.watch = None

    def norm(self, role, info, value):
        if role in ("lt", "rt"):
            return max(0.0, min(1.0, (value - info.min) / max(1, info.max - info.min)))
        mid, half = (info.min + info.max) / 2, max(1, (info.max - info.min) / 2)
        return max(-1.0, min(1.0, (value - mid) / half))

    def pull(self, role):
        """A trigger as a button, with some hysteresis: True it went down, False up, None neither."""
        v, was = self.v[role], self.pulled[role]
        now = v > 0.55 or was and v >= 0.35
        self.pulled[role] = now
        return None if now == was else now


def pushed(x, y, now=None):
    """The way a stick is pushed well over, as an arrow ("left" | "right" | "up" | "down"), or None. now: the way it was a
    moment ago (it stays until the stick is back near the centre)."""
    r = math.hypot(x, y)
    if r > 0.6 or now and r > 0.4:
        return ("right" if x > 0 else "left") if abs(x) >= abs(y) else ("down" if y > 0 else "up")
    return None


def controllers(devices=Path("/sys/class/input")):
    """The controllers there are, as their event nodes. By what the kernel says of each device: nothing that isn't one (a
    keyboard) gets opened to look. Not the ones made by uinput: ours, the tests' pretend ones, Steam's."""
    out = []
    for node in sorted(devices.glob("event*")):
        try:
            if TEST:
                ok = (node / "device/name").read_text().strip() == TEST_PAD
            else:
                ok = "/virtual/input/" not in os.path.realpath(node / "device")
            # (its keys and axes: a bit each, in 64-bit words, the highest first. Any axis, and BTN_SOUTH: 0x130)
            keys, axes = ((node / "device/capabilities" / kind).read_text().split() for kind in ("key", "abs"))
            if ok and any(int(w, 16) for w in axes) and len(keys) > 4 and int(keys[-5], 16) >> 0x130 % 64 & 1:
                out.append(f"/dev/input/{node.name}")
        except (OSError, ValueError):
            continue
    return out


# ---------------------------------------------------------------------------- what it presses
class Told:
    """A device for the tests: "TYPE CODE VALUE" a line, down TEST (tools/nested/fakein stream reads it)."""

    def __init__(self):
        self.pipe = open(TEST, "w", buffering=1)

    def write(self, kind, code, value):
        print(int(kind), int(code), int(value), file=self.pipe)

    def syn(self):
        pass

    def close(self):
        self.pipe.close()


def device(caps, name, product):
    """A virtual keyboard or pointer (uinput)."""
    if TEST:
        return Told()
    from evdev import UInput

    class Out(UInput):
        """One that doesn't wait to open its own event node: python-evdev retries for 2 s to get an InputDevice for it,
        which the user can't open anyway (its nodes are root's), so every start took 4 s."""
        def _find_device(self, fd):
            return None
    return Out(caps, name=name, vendor=0x1209, product=product, version=1)


def flat_pointer(bus, name):
    """KWin accelerates a mouse's motion; ours is already shaped: flat, at its own speed."""
    import dbus
    try:
        sysname = next((d.name for d in Path("/sys/class/input").glob("event*")
                        if (d / "device/name").read_text().strip() == name), "")
        if not sysname:
            return
        o = bus.get_object("org.kde.KWin", f"/org/kde/KWin/InputDevice/{sysname}", introspect=False)
        props = dbus.Interface(o, "org.freedesktop.DBus.Properties")
        props.Set("org.kde.KWin.InputDevice", "pointerAccelerationProfileFlat", dbus.Boolean(True), signature="ssv")
        props.Set("org.kde.KWin.InputDevice", "pointerAcceleration", dbus.Double(0.0), signature="ssv")
    except dbus.DBusException as err:
        log("flat pointer:", err.get_dbus_message())


# ---------------------------------------------------------------------------- the session in front
LOGIND, SEAT = "org.freedesktop.login1", "/org/freedesktop/login1/seat/" + (os.environ.get("XDG_SEAT") or "seat0")


def watch_front(system, told):
    """told(True | False | None), now and whenever another session comes on this seat's screens: is the one in front this
    user's? None: logind can't say. A device that's open stays open when another session comes in front, and a virtual
    keyboard types into whichever that is. Nothing waits for logind here."""
    asked = 0

    def look():
        nonlocal asked
        asked += 1
        now = asked                             # (an answer from before the last change is no answer)

        def say(front):
            if now == asked:
                told(front)

        def get(path, what, name, then):
            system.call_async(LOGIND, path, "org.freedesktop.DBus.Properties", "Get", "ss", (f"{LOGIND}.{what}", name),
                              then, lambda err: say(None), timeout=5)

        def seat(active):
            session, path = active
            if not session:                     # (a console nobody has logged in on)
                say(False)
                return
            get(path, "Session", "User", lambda user: say(int(user[0]) == os.getuid()))
        get(SEAT, "Seat", "ActiveSession", seat)
    system.add_signal_receiver(lambda _iface, now, gone: look() if "ActiveSession" in [*now, *gone] else None,
                               "PropertiesChanged", "org.freedesktop.DBus.Properties", LOGIND, SEAT)
    look()
