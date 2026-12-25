# The faces of the clock

A **face** is how the time stands on the wallpaper: while the screen is locked, and on the desktop if you like (below).

On the lock screen Plasma's own greeter draws the lock screen:
Atom gives it the picture and the time (`wallpapers/com.viviatech.lock`), and the password prompt that comes over them at a
touch is Plasma's. A face never sees a password, and one that doesn't load just isn't there: the picture, a plain clock and
the prompt are.

Built in:

| id         | name     | what it is |
|------------|----------|------------|
| `monument` | Monument | The default. The time as wide as the screen, part of the scenery; what's near in the picture stands in front of it. Smaller, or two over two, beside somebody who fills the middle. |
| `still`    | Still    | The desk's own clock, grown, on the picture's calmest spot. |
| `orbit`    | Orbit    | A ring of light with the minute going round it, the time in the middle; it closes round the prompt at a touch. |

Pick one on the Theme page (Lock screen), or with `rice.py lockscreen NAME` (`rice.py lockscreen` lists them; `plasma` =
Plasma's own picture and clock). It's `lock.face` in `~/.config/atom-plasma/settings.json`, used at the next lock.

`lock.depth` (`rice.py lockscreen depth on|off|auto`) puts the time behind the wallpaper's foreground. It uses the desk
clock's depth model (`atom/depth.py`), downloaded the first time; `auto` follows the desk clock's own depth effect.

## On the desktop

The desktop's clock wears the same faces (Theme page, Desktop, or `rice.py desk clock NAME`; `desk.clock` in the settings).
`quiet` is its own small clock, the default. There a face keeps off the upper left, where the shortcuts are; it stands behind
the wallpaper's foreground when the clock's depth effect is on; every click goes through it to the desktop; and a face that
doesn't load leaves the quiet clock there. `atom/deskclock.py` says which one and where, `FaceWindow.qml`
(`plasmoids/com.viviatech.desk`) shows it.

## Making your own

A face is a folder in `~/.config/atom-plasma/lock-faces/<id>/` (`<id>`: lowercase letters, digits, `-`; a built-in id always
means the built-in face):

```
~/.config/atom-plasma/lock-faces/corner/
    face.json     {"name": "Corner", "description": "Small and out of the way."}
    Face.qml      the face (required)
```

`Face.qml` starts from `LockFace` (`qml/AtomLock/parts`; import that folder by its path, the greeter knows no module of
Atom's):

```qml
import QtQuick
import "file:///home/me/.config/plasma-rice/qml/AtomLock/parts"

LockFace {
    id: face
    id_: "still"                    // whose place to stand at (atom/lock.py places the built-in faces)
    Text {
        x: face.place.box.x; y: face.place.box.y
        text: face.hh + ":" + face.mm
        color: face.ink
        font.pixelSize: 120 * face.u
        opacity: face.away ? 1 : 0  // make room for the prompt
    }
}
```

It fills its screen and is given:

| property  | what it is |
|-----------|------------|
| `d`       | this screen: `w`, `h`, `primary` (the palette's accent), `places` and `masks` by face id (`atom/lock.py`: `place()`) |
| `weather` | `temp`, `sky`, `at`; `{}` without any. `face.sky` is the line to show ("16° Overcast"), empty when it's old |
| `now`     | the time, every second |
| `away`    | nobody's at it: the time shows. `false`: Plasma's prompt is over the picture, which it blurs |
| `still`   | no motion, everything in its place at once (the Theme page's cards) |
| `small`   | drawn as a small card (give a layer `layer.mipmap: face.small`, or its small text falls apart) |

and on the desktop also:

| property    | what it is |
|-------------|------------|
| `desk`      | it stands on the desktop. Dim nothing (people work there); `now` comes once a minute |
| `dateStyle` | the date as the desk has it: `auto`, `short`, `long`, `off`. `face.date` follows it |
| `aside`     | more for the weather's line (what's playing). `face.line` is both |
| `notice`    | a message for under it, `{ text, color }`, or `null` (`parts/Info.qml` shows all of these) |

and works out from those: `place` (its own place, `null` without one), `near` (the foreground's mask, a picture for the
whole screen whose alpha is what stands in front; `parts/cut.frag` cuts with it), `ink`, `accent`, `hh`, `mm`, `date`,
`u` (a design pixel: 1 on a 2226×1252 screen), `come` (the way in, 0 to 1) and `eased(from, to)` for a part of it.

For the desktop a face can say three things of itself: `bounds` (where it draws, at most: its window is no larger, the whole
screen if you don't say; `roomy(rect, by)` and `both(a, b)` help; it mustn't change with the time), `perch` (the top of a
digit, for a figure to stand on) and `noticeItem` (where the message is, so a click reaches it).

Rules: import only `QtQuick`, `QtQuick.Effects` and the parts; read no files (the greeter's QML can't); nothing private in
it (whoever passes by sees it; `aside` and `notice` are empty on the lock screen). Repaint only when something changes: the lock screen may stand there all day.

`tools/lock/sheet.py OUT.png --faces mine IMG...` draws faces on any wallpapers; `kscreenlocker_greet --testing` shows the
real thing without locking. `tools/nested/test-lock.sh` runs Plasma's greeter on two screens with everything broken in turn,
`tools/nested/test-desk-clock.sh` a desktop with each face.
