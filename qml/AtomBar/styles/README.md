# Bar styles

A bar style draws an Atom taskbar and gives it its measures; the bar does the rest (which widgets sit where, dragging,
fitting, Plasma's window). One folder per style: `style.json` and `Style.qml`. Built-ins are here; yours go in
`~/.config/atom-plasma/bar-styles/<id>/` (an id is lowercase letters, digits and dashes, and can't be a built-in's).
They show up in the taskbar editor (right-click the bar, Edit Taskbar…) with a live preview, and in `rice.py bar style`.
A style that doesn't load leaves the bar in `islands`, and `rice.py doctor` says so.

| Built-in | |
|---|---|
| `islands` | notches flush with the screen's edge, one plate when the bar docks |
| `bubbles` | round islands floating off the edge |
| `full` | one plate from end to end, all the time |
| `drawer` | one plate in the middle, as long as its widgets; it slides away when a window needs the room |

## The short way: GlassStyle

`GlassStyle` (qml/AtomBar) is what the built-ins are made of: islands and plate in the screen's taskbar material, the
launcher's jewel, hover / open / attention, the docking morph, KWin's blur. A style on it only says its shapes:

```qml
import Rice
import AtomBar

GlassStyle {
    id: style
    flush: false                                                    // lifted off the edge
    corner: style.pick("corner", { soft: 14, pill: 99 }, "pill")    // an option of style.json
    metrics: Object.assign({}, style.baseMetrics, { islandGap: 10, zoneGap: 10, insetFar: 2, insetNear: 5 })
}
```

| Property | |
|---|---|
| `corner` | an island's corner radius (a big number = a pill) |
| `flush` | islands are notches in the screen's edge (true) or float, round all around (false) |
| `whole` | one plate under everything all the time |
| `plateCorner` | the plate's corners toward the desktop |
| `plateInset` | on the plate, the jewel and the hover plates sit this far inside their island's place |
| `pick(key, map, fallback)` | the value an enum option stands for |

## The long way: BarStyle

Anything else starts from `BarStyle` (qml/AtomBar/BarStyle.qml, whose head lists every input and output): `metrics`,
up to three components (`backdrop` under everything, `surface` one per island, `overlay` over everything) and
`blurShapes`. `IslandSurface` is a handy root for a surface: it sits on its island and knows its states.

Rules: a style never imports Plasma (`org.kde.plasma.*`; read the bar's own properties, tests/test_boundaries.py), its
measures are logical px, and motion stays calm (Rice `Spring`, `Tokens.ms()` for every duration).

## style.json

```json
{
    "id": "bubbles",
    "name": "Bubbles",
    "description": "One or two sentences for its card in the editor.",
    "preview": {"island": 9, "lift": 4},
    "honours": ["position", "alignment", "length", "size", "visibility"],
    "panel": {"floating": false, "lengthMode": "fill"},
    "options": [
        {"key": "corner", "type": "enum", "values": ["soft", "pill"], "default": "pill", "label": "Corners"}
    ],
    "island": [
        {"key": "role", "type": "enum", "values": ["", "jewel"], "default": "", "label": "Role"}
    ]
}
```

- `honours`: which of Plasma's panel settings mean something to it, of `position`, `alignment`, `length`, `size`,
  `visibility`, `opacity` (when it docks) and `floating`. The editor offers those and leaves the rest out.
- `panel`: Plasma's settings it needs, set once when it's picked and put back when another style is
  (`location`, `alignment` left|center|right, `lengthMode` fill|fit|custom, `hiding` none|autohide|dodgewindows|
  windowsgobelow, `opacity` adaptive|opaque|translucent, `floating`, `floatingApplets`).
- `options`: what the look deck lets you change (`corner` and `gap` as questions of their own, the rest in its Fine
  tune); a style reads them in `options`. Types: `enum` (`values`), `bool`, `number` (`min`, `max`, `step`, `unit`). They
  stay with the bar when the style changes, so the same key in two styles (`gap`, `corner`) keeps its choice; a value a
  style doesn't know means its default.
- `island`: the same for one island (its `props`; `role: "jewel"` is the launcher's).
- `layout`: the arrangement of widgets it goes well with (`rice.py bar layout --list`): the editor's Bar tab says so.
- `layouts`: arrangements of its own, offered while the style is on: `[{"id", "name", "description", "zones": {"start":
  [{"id": "launcher", "widgets": ["com.viviatech.launcher"], "props": {"role": "jewel"}}], "center": [], "end": []}}]`.
- `preview`: its miniature on the card: `island` (corner), `lift`, `plate`, `packed`, `corner` (the plate's).
