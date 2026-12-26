# Modules

A module is an [add-on](../docs/ADDONS.md) that can be on or off. There are three tiers of them, behind one registry
([atom/modules.py](../atom/modules.py)):

1. **Native** (`"core": true`): Atom's own features, woven into the desktop: `tiling`, `keyboard_lights`, `battery_saver`, `boot_theme`,
   `login_theme`, `gamekeeper`, `tv_focus`, `depth`, and the `room` lighting connector below. Their `addon.json` is here too; what they do
   is in Core.
2. **Optional**: what comes with Atom and stands on its own: `claude`, `gemini`, `voice`, `update_check`. Each keeps to its folder here, and
   Core never names one, in code or in words (`tests/test_modules.py` reads everything that ships): what it needs to know is in the
   `addon.json`.
3. **User**: the ones somebody added (`atom addon add`), a copy of each in `~/.config/atom-plasma/addons/`.

`auto` means on where the machine has what it needs, unless its `addon.json` says otherwise (`"on"`). One you added is on, since adding it was
saying yes to it. They're all in **Settings → Atom → Features**, with a page of their own for the ones that have options.

```
atom modules list [--tier native|optional|user|all]
atom modules enable|disable|toggle ID
atom modules mode ID auto|on|off
atom modules set ID OPTION VALUE [OPTION VALUE ...]
```

[docs/ADDONS.md](../docs/ADDONS.md) has the whole of `addon.json`, what an add-on can bring, its options and its hooks. Atom's own are the same
files, with a few fields more:

| field | |
|---|---|
| `id` | one word, with no maker |
| `core` | one of Atom's features (tier 1) |
| `always` | part of Atom: it can't be turned off (`modules/atom`, and what is in the folders of styles, faces, rings and materials) |
| `order` | its place in the lists |
| `settings_page` | the page of Atom Settings it has, where the options aren't enough |
| `packages` | what the updater installs while it's set to on, and a fresh install when it's detected: `{"arch": [{"pkg": "jq"}]}` |
| `desk` | it changes the desktop itself without bringing a thing to it |

A path that starts with `@/` is from the repo's root. After a change of one of them: `python3 rice.py restore`, or
`python3 -c "from atom.addons import index; index.write_js()"`, writes `qml/Rice/things.js`, what the shell reads.

---

## Native Room Lighting Connector (`~/.config/atom-plasma/room.json`)

Atom's native `room` module ships **only** a device-agnostic lighting connector (`qml/Atom/RoomLight.qml`) and UI shell (`qml/Atom/panels/Room.qml`, Control Center room rows, status island button). Hardware-specific lamp, strip, or display drivers are user-local services outside this repository.

When `~/.config/atom-plasma/room.json` is absent or empty (or `room` is set to `off` in Settings), `RoomLight` runs zero timers, makes zero HTTP requests, and hides every Room control across the desktop.

To connect your own local HTTP lighting driver(s), create `~/.config/atom-plasma/room.json` (watched live via inotify):

```json
{
  "version": 1,
  "title": "Room",
  "drivers": [
    {
      "kind": "lamp",
      "protocol": "lamp_http_v1",
      "baseUrl": "http://127.0.0.1:PORT",
      "header": "X-Atom-Room",
      "label": "Desk lamp",
      "shortLabel": "Lamp",
      "icon": "light",
      "offIcon": "light_off",
      "kelvinMin": 1700,
      "kelvinMax": 6500
    },
    {
      "kind": "hub",
      "protocol": "room_hub_v1",
      "baseUrl": "http://127.0.0.1:PORT",
      "header": "X-Atom-Room",
      "strip": {
        "label": "Accent strip",
        "shortLabel": "Strip",
        "icon": "wb_iridescent",
        "kelvinMin": 2000,
        "kelvinMax": 6500,
        "calibratePath": "/calibrate"
      },
      "display": {
        "label": "Auxiliary display",
        "shortLabel": "Display",
        "icon": "grid_view",
        "studioPath": "/studio",
        "studioLabel": "Open studio"
      },
      "lights": [
        {
          "id": "mic",
          "label": "Mic light",
          "shortLabel": "Mic",
          "icon": "mic",
          "swatches": ["#ff1a1a", "#ffb000", "#33e07a", "#3a6bff"],
          "effects": [
            { "id": "solid", "text": "Steady", "colour": true },
            { "id": "cycle", "text": "Rainbow", "colour": false }
          ]
        }
      ]
    }
  ]
}
```

### Supported Local Driver Protocols
- **`lamp_http_v1`**:
  - `GET /state` → `{ power, bright, mode ("white"|"colour"|"night"), ct, hue, sat, rgb, scene, flow: { name, speed, level } | null, online?, error? }`
  - `POST /set` (with configured request `header: "1"`) → accepts `{ power: "on"|"off" }`, `{ bright, fade }`, `{ ct, fade }`, `{ hsv: [h, s], fade }`, `{ scene }`, `{ flow, speed }`, or `{ stop: true }`; returns updated state JSON.
- **`room_hub_v1`**:
  - `GET /api/state` → `{ home, strip: { enabled, on, mode, color, kelvin, bright, status, error, stuck? }, sync: { on, screen, vivid, screens, colours, problem }, screen?: { on, bright, flip, status, progress, error, show } }`
  - `POST /api/strip`, `/api/sync`, `/api/sync/apply`, `/api/screen`, `/api/wake`, `/api/reset` (with configured request `header: "1"`).
  - Optional extra lights (`lights` in the hub's room.json entry; each gets its own Room panel column and a Control Center level): `/api/state` answers `lights: { <id>: { enabled, on, mode, color, bright (1-100), speed (1-100), status ("ok"|"starting"|"unplugged"|"error"), error } }`; `POST /api/lights/<id>` takes any of `{ on: true|false|"toggle", bright, color, mode, speed }` (a look also switches it on). An effect's `colour: false` means it ignores the picked colour (the hue field rests).
  - Optional `GET /api/screen/items` → `{ items: [{ id, name, frames, ms, updated }] }` with previews at `/api/screen/items/<id>.gif?v=<updated>`.
