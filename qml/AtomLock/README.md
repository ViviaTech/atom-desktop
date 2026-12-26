# The faces of the clock

A **face** is how the time stands on the wallpaper: while the screen is locked, and on the desktop if you like (below).

On the lock screen Plasma's own greeter draws the lock screen:
Atom gives it the picture and the time (`wallpapers/com.viviatech.lock`), and the password prompt that comes over them at a
touch is Plasma's. Atom's faces have nothing to do with it; one that somebody made is code in the same window, so whoever adds it
is told. One that doesn't load just isn't there: the picture, a plain clock and the prompt are. And before the lock screen wears one
that was added, Plasma's greeter opens it once on the side (`lock.fits()`): a face that doesn't start from `LockFace`, doesn't load or
stops answering leaves Atom's first one in its place.

Built in:

| id         | name     | what it is |
|------------|----------|------------|
| `monument` | Monument | The default. The time as wide as the screen, part of the scenery; what's near in the picture stands in front of it. Smaller, or two over two, beside somebody who fills the middle. |
| `still`    | Still    | The desk's own clock, grown, on the picture's calmest spot. |
| `orbit`    | Orbit    | A ring of light with the minute going round it, the time in the middle; it closes round the prompt at a touch. |

Pick one on the Customize page (Lock screen), or with `atom lockscreen NAME` (`atom lockscreen` lists them; `plasma` =
Plasma's own picture and clock). It's `lock.face` in `~/.config/atom-plasma/settings.json`, used at the next lock.

`lock.depth` (`atom lockscreen depth on|off|auto`) puts the time behind the wallpaper's foreground. It uses the desk
clock's depth model (`atom/depth.py`), downloaded the first time; `auto` follows the desk clock's own depth effect.

## On the desktop

A clock on the desktop wears the same faces (Customize page, Desktop, or `atom set desk.clock.face NAME`); `quiet` is its own small
one, the default. There a face keeps off the upper left, where the shortcuts are, unless somebody puts it there; it stands behind the
wallpaper's foreground when the desktop's depth effect is on; every click goes through it to the desktop; and a face that doesn't load
leaves the quiet clock there. `atom/desk` says which one and where, `widgets/clock/Widget.qml` (`plasmoids/com.viviatech.desk`) shows
it.

## Making your own

One of yours is an add-on that brings a `face` ([docs/ADDONS.md](../../docs/ADDONS.md); `atom addon new face you.corner` is a working
one to start from). `"where": ["desktop"]` or `["lock"]` if it's only for one of the two; `"depth": true` if what's near in the picture
may stand in front of it. Where it stands: `"like": "still"` (a calm spot for a clock of that size, the usual), `"monument"` or `"orbit"` give it
the place that one would have; `"size": [400, 160]`, in design pixels, a calm spot of just that size.

`Face.qml` starts from `LockFace`. Atom puts it beside the file, with everything else its own faces are made of (`parts/` here), as
`AtomParts`: the greeter knows no module of Atom's.

```qml
import QtQuick
import "AtomParts"

LockFace {
    id: clock
    Text {
        x: clock.place.box.x + (clock.place.box.w - width) * clock.lean
        y: clock.place.box.y
        text: clock.hh + ":" + clock.mm
        color: clock.ink
        font.pixelSize: (clock.options.size ?? 120) * clock.u
        opacity: clock.away ? 1 : 0  // make room for the prompt
    }
}
```

It fills its screen and is given:

| property  | what it is |
|-----------|------------|
| `options` | its own options, `{ size: 120 }` |
| `d`       | this screen: `w`, `h`, `primary` (the palette's accent), `place` and `near` (below), `size` (the desktop's: as somebody made it larger), `hours` (`"12"`, `"24"`, or as the region counts) |
| `weather` | `temp`, `sky`, `at`; `{}` without any. `face.sky` is the line to show ("16° Overcast"), empty when it's old |
| `now`     | the time, every second |
| `away`    | nobody's at it: the time shows. `false`: Plasma's prompt is over the picture, which it blurs |
| `still`   | no motion, everything in its place at once (the Customize page's cards) |
| `small`   | drawn as a small card (give a layer `layer.mipmap: face.small`, or its small text falls apart) |

and on the desktop also:

| property    | what it is |
|-------------|------------|
| `desk`      | it stands on the desktop. Dim nothing (people work there); `now` comes once a minute |
| `dateStyle` | the date as the desk has it: `auto`, `short`, `long`, `off`. `face.date` follows it |
| `aside`     | more for the weather's line (what's playing). `face.line` is both |
| `notice`    | a message for under it, `{ text, color }`, or `null` (`parts/Info.qml` shows all of these) |

and works out from those: `place` (where it stands: `box`, `align`, `ink`, `contrast` and what Atom's face it's like draws by; `null`
without one), `lean` (the side its words go by: 0 the left, 0.5 the middle, 1 the right), `near` (the foreground's mask, a picture for the
whole screen whose alpha is what stands in front; `parts/cut.frag` cuts with it), `ink`, `accent`, `hh`, `mm`, `date`,
`u` (a design pixel: 1 on a 2226×1252 screen, times its size), `come` (the way in, 0 to 1) and `eased(from, to)` for a part of it.

For the desktop a face can say three things of itself: `bounds` (where it draws, at most: its window is no larger, the whole
screen if you don't say; `roomy(rect, by)` and `both(a, b)` help; it mustn't change with the time), `perch` (the top of a
digit, for a figure to stand on) and `noticeItem` (where the message is, so a click reaches it).

Rules: import only `QtQuick`, `QtQuick.Effects` and the parts; read no files (the greeter's QML can't); nothing private in
it (whoever passes by sees it; `aside` and `notice` are empty on the lock screen). Repaint only when something changes: the lock screen may stand there all day.

`tools/lock/sheet.py OUT.png --faces mine IMG...` draws faces on any wallpapers; `kscreenlocker_greet --testing` shows the
real thing without locking. `tools/nested/test-lock.sh` runs Plasma's greeter on two screens with everything broken in turn,
`tools/nested/test-desktop.sh` a desktop with each face.
