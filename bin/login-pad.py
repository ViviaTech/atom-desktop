#!/usr/bin/env python3
"""Atom: signing in with a game controller, on KDE's login screen (Plasma Login Manager).

    login-pad.py run        (atom-plasma-login-pad.service: `bin/boot.py login-keyboard` installs it)

The first press of the D-pad, A, X, Y or Menu, or push of the left stick, wakes the password prompt and brings a keyboard
under it, on the pointer's screen. From there, as on the lock screen (bin/pad.py):
    D-pad, stick   walk the keys                A    types one (Delete and the arrows repeat while it's held)
    X   Delete     Y   Space                    LT   Shift (again: locked)      RT   AltGr, where the layout has it
    LB / RB        the text cursor (with nothing typed, KDE's prompt goes to the user before or after)
    Menu           signs in, never with nothing typed (an empty password is a failed login, and a few lock the account)
    B              puts it away: then the stick is the pointer and A a click. (B does nothing more: Esc there clears the
                   password and turns the screens off)
It goes by itself after 30 s of nothing.

It runs as the login screen's own user, from a root-owned copy of this file, atom/pads.py and qml/AtomLogin (in
/usr/local/lib/atom-plasma/login), so it reads no settings and nothing from anybody's home, and an update of Atom doesn't change it.
Nothing of it may keep the login screen from coming up or from a real keyboard: the login screen neither waits for it nor knows
of it; it opens nothing but controllers and keeps none to itself; its window never takes the keyboard; it only ever taps
keys, so none is left down; the one it taps by itself, to keep the prompt up, changes nothing about what's typed meanwhile.
It types as a keyboard would (uinput): whatever a real one can type in that layout, dead keys and AltGr too. Virtual keyboards
and open controllers reach whichever session is in front, so it lets go of both the moment that isn't the login screen's (logind
says; when it can't, nothing is opened).
The keyboard is drawn by a program of its own (qml6, without the graphics driver), there while a controller is. It only shows
what this one tells it over D-Bus (org.viviatech.AtomLogin /Keyboard): Keys (the rows and their labels), At (where the focus is);
and says when it's up (Ready) and which key a pointer or a finger is on (Down, Up).
"""
import json
import math
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from atom import pads  # noqa: E402
from atom.pads import ALTGR, DPAD, SHIFT, Keymap, active_layout, locked_press, log, pushed  # noqa: E402

NAME = "org.viviatech.AtomLogin"
PATH = "/Keyboard"
VIEW = ROOT / "qml/AtomLogin/Keyboard.qml"
CODES = {"del": 14, "enter": 28, "space": 57, "left": 105, "right": 106}
AWAKE = 125             # Super: nothing on the login screen answers to it, and, as a modifier, it comes between neither a dead
                        # key and its letter nor a held key and its repeats, on a real keyboard too (a key with no symbol does)
KEYS = [*range(1, 112), AWAKE]      # what the virtual keyboard has: the typing keys (none for power or sleep)
REPEATS = ("del", "left", "right")
COLS = 15               # the widest row, in keys
SPEED, DEADZONE = 1700, 0.14
IDLE_S = 30


class Board:
    """The keyboard without its window and devices: the rows for a layout, where the focus is, Shift and AltGr, and the key
    events each key makes, [(code, 1 | 0)]."""

    def __init__(self, keymap):
        self.typed = 0          # characters typed since the last Enter
        self.load(keymap)
        self.start()

    def load(self, keymap):
        rows = [[{"t": "char", "w": 1, "code": k["code"], "l": k["l"], "dead": k["dead"]} for k in row] for row in keymap.rows()]
        self.has_altgr = any(k["l"][2] or k["l"][3] for row in rows for k in row)
        side = max(1.5, (COLS - len(rows[3])) / 2)
        self.rows = [rows[0] + [{"t": "del", "w": 2}],
                     rows[1] + [{"t": "enter", "w": 2}],
                     rows[2],
                     [{"t": "shift", "w": side}] + rows[3] + [{"t": "shift", "w": side}],
                     [{"t": "altgr", "w": 1.5}] * self.has_altgr
                     + [{"t": "space", "w": 7}, {"t": "left", "w": 1}, {"t": "right", "w": 1}, {"t": "hide", "w": 1.5}]]
        self.r, self.c = 2, len(self.rows[2]) // 2
        self.shift, self.altgr = 0, False

    def start(self):
        """It comes up: the focus in the middle, no Shift."""
        self.r, self.c = 2, len(self.rows[2]) // 2
        self.shift, self.altgr = 0, False

    def level(self, key):
        """Which of its characters a key types now: 1 shifted, 2 with AltGr (3 both); one it has."""
        low, up = key["l"][:2]
        letter = low != low.upper() and up == low.upper()
        shifted = self.shift == 1 or self.shift == 2 and letter         # (locked: capitals, as Caps Lock)
        want = (ALTGR if self.altgr else 0) | (SHIFT if shifted else 0)
        return next((n for n in (want, want & ALTGR, 0) if key["l"][n]), 0)

    def faces(self):
        """The rows as the window draws them: how wide, what they say, lit (1) or locked (2)."""
        words = {"del": "Delete", "enter": "Enter", "shift": "Shift", "altgr": "AltGr", "space": "Space", "left": "←", "right": "→",
                 "hide": "Close"}
        on = {"shift": self.shift, "altgr": int(self.altgr)}
        return [[{"t": k["t"], "w": k["w"], "s": words.get(k["t"]) or k["l"][self.level(k)], "on": on.get(k["t"], 0)} for k in row]
                for row in self.rows]

    def _middle(self, r, c):
        row = self.rows[r]
        return (COLS - sum(k["w"] for k in row)) / 2 + sum(k["w"] for k in row[:c]) + row[c]["w"] / 2

    def move(self, dx, dy):
        """The focus: around its row, or to the nearest key of the next one."""
        if dx:
            self.c = (self.c + dx) % len(self.rows[self.r])
            return
        r = max(0, min(len(self.rows) - 1, self.r + dy))
        if r != self.r:
            x = self._middle(self.r, self.c)
            self.r, self.c = r, min(range(len(self.rows[r])), key=lambda c: abs(self._middle(r, c) - x))

    def act(self, key):
        """A key is pressed: its events; None when it puts the keyboard away."""
        t = key["t"]
        if t == "char":
            n = self.level(key)
            self.typed += not key["dead"][n]            # (a dead key is a character with the next one)
            self.shift, self.altgr = self.shift if self.shift == 2 else 0, False
            around = [code for bit, code in ((SHIFT, 42), (ALTGR, 100)) if n & bit]
            return [(c, 1) for c in around] + [(key["code"], 1), (key["code"], 0)] + [(c, 0) for c in reversed(around)]
        if t == "shift":
            self.shift = (self.shift + 1) % 3
        elif t == "altgr":
            self.altgr = self.has_altgr and not self.altgr
        elif t == "enter" and not self.typed:           # (an empty password is a failed login)
            return []
        elif t in CODES:
            self.typed = {"enter": 0, "del": max(0, self.typed - 1), "space": self.typed + 1}.get(t, self.typed)
            return [(CODES[t], 1), (CODES[t], 0)]
        return None if t == "hide" else []


def localed(system):
    """(layout, variant) the system is set to: what KWin starts the login screen with."""
    try:
        get = [str(system.call_blocking("org.freedesktop.locale1", "/org/freedesktop/locale1", "org.freedesktop.DBus.Properties", "Get",
                                        "ss", ("org.freedesktop.locale1", p), timeout=2)).split(",")[0] for p in ("X11Layout", "X11Variant")]
        return get[0] or "us", get[1]
    except Exception:
        return "us", ""


def run():
    try:
        import dbus
        import dbus.service
        from dbus.mainloop.glib import DBusGMainLoop
        from evdev import InputDevice, UInputError, ecodes as e
        from gi.repository import Gio, GLib, GLibUnix
    except ImportError as err:
        log("not without", err.name)
        return
    DBusGMainLoop(set_as_default=True)
    bus, system = dbus.SessionBus(), dbus.SystemBus()

    class Login(dbus.service.Object):
        def __init__(self):
            super().__init__(dbus.service.BusName(NAME, bus, do_not_queue=True), PATH)
            self.pads, self.timers = {}, {}
            self.kbd = self.ptr = None      # the virtual keyboard and pointer: there while a controller is
            self.view, self.crashes = None, 0
            self.ready = False              # the keyboard's window can be shown
            self.asked = self.shown = False
            self.screen = ""
            self.lit = None                 # the key a press holds down, [row, key]
            self.holding = ""               # the button that's repeating one
            self.fresh = True               # the controller did nothing yet, or not for a while
            self.used = 0.0
            self.pointer = False            # the stick moved the pointer last
            self.moving = False
            self.rest = [0.0, 0.0]          # what's left of the pointer's moves, under a pixel
            self.board = Board(Keymap())
            self.layout()
            self.monitor = Gio.File.new_for_path("/dev/input").monitor_directory(Gio.FileMonitorFlags.NONE, None)
            self.monitor.connect("changed", lambda *a: self.later("rescan", 400, self.rescan))
            self.front = False
            pads.watch_front(system, self.in_front)

        def later(self, name, ms, fn):
            self.cancel(name)

            def fire():
                self.timers.pop(name, None)
                fn()
                return False
            self.timers[name] = GLib.timeout_add(ms, fire)

        def cancel(self, *names):
            for name in names:
                if name in self.timers:
                    GLib.source_remove(self.timers.pop(name))

        # ---- the login screen is in front, or not
        def in_front(self, front):
            front = front is True               # (not knowing is "no": nothing is typed into somebody's session)
            if front != self.front:
                self.front = front
                log("the login screen is in front" if front else "another session is in front: letting go")
                self.rescan()

        def rescan(self):
            paths = pads.controllers() if self.front else []
            for p in list(self.pads):
                if p not in paths:
                    self.drop(self.pads[p])
            for p in paths:
                if p in self.pads:
                    continue
                try:
                    pad = pads.Pad(InputDevice(p))
                except OSError:
                    continue
                pad.way = None              # the stick, as an arrow; "held": not until it's let go
                pad.watch = GLib.io_add_watch(pad.dev.fd, GLib.PRIORITY_HIGH, GLib.IO_IN | GLib.IO_ERR | GLib.IO_HUP,
                                              lambda fd, cond, pad=pad: self.read(pad, cond))
                self.pads[p] = pad
                log("controller:", pad.name)
            if self.pads and not self.kbd:
                try:
                    self.kbd = pads.device({e.EV_KEY: KEYS}, "Atom Login Keys", 0xA70F)
                    self.ptr = pads.device({e.EV_KEY: [e.BTN_LEFT, e.BTN_RIGHT], e.EV_REL: [e.REL_X, e.REL_Y]}, "Atom Login Pointer", 0xA710)
                except (OSError, UInputError) as err:
                    log("no virtual keyboard:", err)
                    self.let_go()
                    self.later("rescan", 5000, self.rescan)
                    return
                self.later("flat", 800, lambda: pads.flat_pointer(bus, "Atom Login Pointer"))
                self.draw()
            elif self.kbd and not self.pads:
                self.let_go()

        def drop(self, pad):
            if pad.watch:
                GLib.source_remove(pad.watch)
                pad.watch = None
            try:
                pad.dev.close()
            except OSError:
                pass
            self.pads.pop(pad.path, None)
            self.cancel("walk")
            self.release()

        def let_go(self):
            """Nothing of this is left in the way: no controller, no virtual device, no window."""
            for pad in list(self.pads.values()):
                self.drop(pad)
            self.cancel(*list(self.timers))
            for out in (self.kbd, self.ptr):
                if out:
                    out.close()
            self.kbd = self.ptr = None
            view, self.view = self.view, None
            if view:
                view.force_exit()
            self.ready = self.asked = self.shown = False
            self.fresh = True

        # ---- the keyboard's window
        def draw(self):
            run = Gio.SubprocessLauncher.new(Gio.SubprocessFlags.NONE)
            for k, v in {"QT_QPA_PLATFORM": "wayland", "QT_QUICK_BACKEND": "software"}.items():
                run.setenv(k, v, True)
            try:
                self.view = run.spawnv(["/usr/bin/qml6", str(VIEW)])
            except GLib.Error as err:
                log("no keyboard:", err.message)
                return

            def ended(proc, result):
                proc.wait_finish(result)
                if proc is not self.view:       # (let go)
                    return
                self.view, self.ready = None, False
                self.hide()
                self.crashes += 1
                log("the keyboard's window went away")
                if self.crashes < 3:
                    self.later("draw", 1000, self.draw)
            self.view.wait_async(None, ended)

        @dbus.service.signal(NAME, signature="s")
        def Keys(self, rows):
            pass

        @dbus.service.signal(NAME, signature="s")
        def At(self, state):
            pass

        def tell(self, keys=False):
            if keys:
                self.Keys(json.dumps(self.board.faces(), ensure_ascii=False))
            b = self.board
            self.At(json.dumps({"shown": self.shown, "screen": self.screen, "r": b.r, "c": b.c, "lit": self.lit, "typed": b.typed > 0,
                                "altgr": b.has_altgr}))

        @dbus.service.method(NAME)
        def Ready(self):
            self.ready = True
            self.tell(keys=True)
            if self.asked:
                self.place()

        @dbus.service.method(NAME, in_signature="s")
        def Down(self, at):                     # a pointer or a finger on a key: "ROW KEY"
            try:
                r, c = (int(n) for n in at.split())
                key = self.board.rows[r][c]
            except (ValueError, IndexError):
                return
            if self.shown and self.kbd:
                self.board.r, self.board.c = r, c
                self.hold("touch", key)

        @dbus.service.method(NAME)
        def Up(self):
            self.release("touch")

        def layout(self):
            try:
                self.board.load(Keymap(*active_layout(localed(system))))
            except (OSError, RuntimeError) as err:
                log("layout:", err)
            self.tell(keys=True)

        def show(self):
            """The prompt first: the pointer moving there decides which screen has it, and the keyboard goes there."""
            self.nudge()
            self.busy()
            if not self.view and "draw" not in self.timers:     # (its window can't be had: the stick is the pointer)
                return
            self.asked = True
            self.settle()
            self.later("place", 120, self.place)

        def settle(self):
            """A stick that's pushed over does nothing more until it's let go."""
            for pad in self.pads.values():
                pad.way = "held" if math.hypot(pad.v["lx"], pad.v["ly"]) >= 0.4 else None

        def place(self):
            if not self.ready:                  # (its window is still on its way: nothing is typed blind)
                return
            try:
                self.screen = str(bus.call_blocking("org.kde.KWin", "/KWin", "org.kde.KWin", "activeOutputName", "", (), timeout=0.5))
            except dbus.DBusException:
                self.screen = ""
            self.asked, self.shown, self.pointer = False, True, False
            log("the keyboard is up on", self.screen or "the first screen")
            self.board.start()
            self.tell(keys=True)
            self.keep()

        def keep(self):
            """The prompt stays as long as the keyboard does: KDE takes it away 10 s after the last key or move of the pointer
            over it, unless something is typed."""
            self.send([(AWAKE, 1), (AWAKE, 0)])
            self.later("keep", 8000, self.keep)

        def nudge(self):
            """The pointer moves a little, for the prompt to come back (the keyboard isn't there, so it's over the prompt's
            window)."""
            self.fresh = False
            steps = iter((1, -1, -1, 1))

            def step():
                dx = next(steps, None)
                if dx is not None:
                    self.ptr.write(e.EV_REL, e.REL_X, dx)
                    self.ptr.syn()
                    self.later("nudge", 25, step)
            step()

        def hide(self):
            self.asked = self.shown = False
            self.cancel("walk", "place", "keep")
            self.release()
            self.settle()
            self.tell()

        def busy(self):
            self.used = time.monotonic()
            if "idle" not in self.timers:
                self.later("idle", IDLE_S * 1000, self.idle)

        def idle(self):
            left = self.used + IDLE_S - time.monotonic()
            if left > 0:
                self.later("idle", int(left * 1000) + 1, self.idle)
                return
            self.hide()
            self.fresh = True

        # ---- the controller
        def read(self, pad, cond):
            try:
                if cond & (GLib.IO_ERR | GLib.IO_HUP):
                    raise OSError
                for ev in pad.reader.read():
                    self.event(pad, ev)
                    if not self.kbd:
                        return False
            except BlockingIOError:
                pass
            except OSError:
                log("controller gone:", pad.name)
                self.drop(pad)
                self.later("rescan", 400, self.rescan)
                return False
            return True

        def event(self, pad, ev):
            if ev.type == e.EV_KEY and ev.value != 2:       # (2: the kernel's own repeat)
                if ev.code in DPAD:
                    self.dpad(*DPAD[ev.code], bool(ev.value))
                elif ev.code in pad.names:
                    self.press(pad.names[ev.code], bool(ev.value))
            elif ev.type == e.EV_ABS and ev.code in (e.ABS_HAT0X, e.ABS_HAT0Y):
                axis, v = int(ev.code == e.ABS_HAT0Y), (ev.value > 0) - (ev.value < 0)
                was, pad.hat[axis] = pad.hat[axis], v
                if was and v != was:
                    self.dpad(axis, was, False)
                if v and v != was:
                    self.dpad(axis, v, True)
            elif ev.type == e.EV_ABS and ev.code in pad.axes:
                role, info = pad.axes[ev.code]
                pad.v[role] = pad.norm(role, info, ev.value)
                if role in ("lt", "rt"):
                    down = pad.pull(role)
                    if down is not None:
                        self.press(role, down)
                elif role in ("lx", "ly"):
                    self.stick(pad)

        def stick(self, pad):
            x, y = pad.v["lx"], pad.v["ly"]
            if pad.way == "held":
                if math.hypot(x, y) >= 0.4:
                    return
                pad.way = None
            if self.shown:
                way = pushed(x, y, pad.way)
                if way != pad.way:
                    was, pad.way = pad.way, way
                    for w, down in ((was, False), (way, True)):
                        if w:
                            self.dpad(int(w in ("up", "down")), 1 if w in ("right", "down") else -1, down)
            elif self.fresh:
                if math.hypot(x, y) > 0.6:
                    self.press("stick", True)
            elif not self.moving and math.hypot(x, y) > DEADZONE:
                self.moving, self.tilt, self.t = True, 0.0, time.monotonic()
                GLib.timeout_add(4, self.tick)

        def tick(self):
            """The stick is the pointer (as on the desktop: bin/pad.py)."""
            now = time.monotonic()
            dt, self.t = min(0.05, now - self.t), now
            x, y = max(((p.v["lx"], p.v["ly"]) for p in self.pads.values() if p.way != "held"), key=lambda v: math.hypot(*v), default=(0, 0))
            r = math.hypot(x, y)
            self.moving = r > DEADZONE and self.ptr is not None and not self.shown and not self.fresh
            if not self.moving:
                return False
            t = min(1.0, (r - DEADZONE) / (1 - DEADZONE))
            self.tilt = self.tilt + dt if t > 0.97 else 0.0
            speed = SPEED * t ** 2.3 * (1 + min(1.3, max(0.0, self.tilt - 0.3) * 2.2))
            for i, (code, way) in enumerate(((e.REL_X, x), (e.REL_Y, y))):
                self.rest[i] += way / r * speed * dt
                whole = int(self.rest[i])
                if whole:
                    self.rest[i] -= whole
                    self.ptr.write(e.EV_REL, code, whole)
            self.ptr.syn()
            self.pointer = True
            self.busy()
            return True

        def dpad(self, axis, sign, down):
            if not down:
                self.cancel("walk")
            elif self.shown:
                self.walk((0, sign) if axis else (sign, 0), 380)
            else:
                self.press("dpad", True)

        def walk(self, way, again):
            self.busy()
            self.board.move(*way)
            self.tell()
            self.later("walk", again, lambda: self.walk(way, 115))

        def press(self, name, down):
            if not down:
                self.release(name)
                return
            what = locked_press(name, self.shown, self.pointer, self.fresh)
            if what == "keyboard":
                self.show()
            elif what == "click":
                for v in (1, 0):
                    self.ptr.write(e.EV_KEY, e.BTN_LEFT, v)
                    self.ptr.syn()
                self.board.typed = 0            # (on another user's picture, say: the password starts over)
                self.busy()
            elif what == "osk":
                self.busy()
                b = self.board
                if name == "a":
                    self.hold(name, b.rows[b.r][b.c])
                elif name == "b":
                    self.hide()
                else:
                    t = {"x": "del", "y": "space", "lb": "left", "rb": "right", "lt": "shift", "rt": "altgr", "menu": "enter"}.get(name)
                    if t:
                        self.hold(name, {"t": t}, lit=False)

        # ---- a key goes down, and up
        def hold(self, name, key, lit=True):
            self.release()
            self.holding = name
            self.lit = [self.board.r, self.board.c] if lit else None
            self.use(key)
            if key["t"] in REPEATS:
                self.later("again", 420, lambda: self.again(key))

        def again(self, key):
            self.use(key)
            self.later("again", 55, lambda: self.again(key))

        def use(self, key):
            events = self.board.act(key)
            if events is None:
                self.hide()
                return
            self.send(events)
            self.busy()
            self.tell(keys=key["t"] in ("char", "shift", "altgr"))

        def release(self, name=None):
            if name in (None, self.holding):
                self.cancel("again")
                self.holding = ""
                if self.lit:
                    self.lit = None
                    self.tell()

        def send(self, events):
            for code, value in events:
                self.kbd.write(e.EV_KEY, code, value)
                self.kbd.syn()

    try:
        login = Login()
    except dbus.exceptions.NameExistsException:
        log("it runs already")
        return
    for change in ("layoutChanged", "layoutListChanged"):
        bus.add_signal_receiver(lambda *a: login.layout(), change, "org.kde.KeyboardLayouts", None, "/Layouts")
    loop = GLib.MainLoop()
    for sig in (15, 2):
        GLibUnix.signal_add(GLib.PRIORITY_DEFAULT, sig, loop.quit)
    try:
        loop.run()
    finally:
        login.let_go()


if __name__ == "__main__":
    if sys.argv[1:] == ["run"]:
        run()
    else:
        sys.exit(__doc__)
