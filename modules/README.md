# Atom Modules & Connectors

Atom organizes desktop capabilities into three tiers behind one unified registry ([atom/modules.py](../atom/modules.py)):

1. **Native modules (`tier: "native"`)** — first-party core desktop capabilities woven into Atom Core (`tiling`, `keyboard_lights`, `battery_saver`, `boot_theme`, `login_theme`, `gamekeeper`, `tv_focus`, `depth`, and the generic `room` lighting connector). Managed in **Settings → Atom → Features** (`auto | on | off`).
2. **Built-in optional modules (`tier: "optional"`)** — self-contained extensions in `<repo>/modules/<id>/module.json` (`claude`, `gemini`, `voice`, `update_check`). Atom Core never names one, in code or in words (`tests/test_modules.py` checks everything that ships): what it needs to know is in the manifest.
3. **User drop-in modules (`tier: "user"`)** — standalone third-party modules in `~/.config/atom-plasma/modules/<id>/module.json` (ChatGPT, Grok, Codex, custom widgets, etc.), managed alongside the built-in optional modules in **Settings → Atom → Features**. One is **off until you switch it on** (there, or `atom modules enable <id>`): until then nothing of it is linked, started or loaded, whatever its manifest says. It can't use an id, a widget, a QML module or a unit name of Atom's, and every path in its manifest stays in its folder.

## CLI

```bash
atom modules list [--tier native|optional|user|all]
atom modules enable|disable|toggle <id>
atom modules mode <id> auto|on|off
atom modules set <id> <key> <value> [<key> <value> ...]
```


A module whose `module.json` can't be used (not JSON, a list where an object goes...) is left out, and everything else
goes on without it: `atom doctor` names it and says why. It names what `settings.json` says of a module that can't be, too.

## Writing a Standalone Optional / Drop-In Module

Create `~/.config/atom-plasma/modules/<id>/` with:

- **`module.json`** — manifest describing the module, its capability probes, plasmoid, QML modules, systemd units, lifecycle hooks, desk overlay, and its options (`config`), drawn for you (see below):
  ```json
  {
    "id": "chatgpt",
    "name": "ChatGPT",
    "subtitle": "Codex usage meter",
    "icon": "bolt",
    "accent": "#10a37f",
    "bar_slot": "meters",
    "order": 30,
    "plasmoid": "com.user.chatgptusage",
    "portal_kind": "chatgpt",
    "capabilities": ["codex"],
    "probes": { "codex": { "commands": ["codex"], "paths": ["~/.codex"] } },
    "colours": { "chatgpt": "#10a37f" },
    "systemd": ["my-chatgpt-usage.timer"],
    "systemd_inactive": ["my-chatgpt-usage.service"],
    "setup": "setup.py",
    "lifecycle": ["enable", "disable", "install", "uninstall", "doctor"],
    "ui": {
      "desk_clock_qml": "qml/MyModule/DeskOverlay.qml"
    },
    "config": [
      { "key": "meter", "label": "Meter", "type": "choice", "default": "ring", "look": true,
        "options": [{ "value": "ring", "label": "Ring" }, { "value": "bar", "label": "Bar" }] },
      { "key": "alerts", "section": "Notifications", "label": "80% / 95% alerts", "type": "bool", "default": true,
        "desc": "A notification once per window when usage crosses 80% or 95%." }
    ]
  }
  ```
- **`config`** — the module's options, each `{key, label, desc, type, default}` with a `type` of `bool`, `choice` (`options`: `[{value, label, dots?}]`), `int` or `number` (`min`, `max`, `step`, `unit`) or `string` (`placeholder`). An option for people who know it can be `"hidden": true` (on no page; `atom set modules.<id>.config.<key>`), and only such a one can be `data`: a list or an object of your own. `default`, `min`, `max` and the choices are the only place they're said: Atom checks every change against them. **Where they show:** an option that changes what is seen says `"look": true` and is drawn on the **Theme page** (Modules: switches and choices only); every other one goes on the module's own page in **Atom Settings** (Settings → Atom → its name), under the heading its `section` names, in the manifest's order. A module needs no code for either. Read them live in QML with `Prefs.moduleOpt(id, key, fallback)`, in Python with `modules.module_config(id)` (whatever `settings.json` has, that gives you a value that can be).
- **`capabilities` and `probes`** — what the module needs (a built-in one on `auto` is on where that's there; `auto` for one of yours is off). `capabilities` names them: the ones Atom probes (`battery`, `steam`, `nvidia`, `arch`...: `found()` in [atom/caps.py](../atom/caps.py)) or your own, each with a probe that says how it's found: any of the `commands` on the PATH, or any of the `paths` there (`~/` is the home). A name Atom probes keeps Atom's answer.
- **Optional `colours`** — named colours of your own (`"#rrggbb"`), put in every palette at the next theme run: `{{chatgpt}}` in the templates, `pal.values.chatgpt` in QML. For `pal.chatgpt`, give your QML module a palette type of its own: `RicePalette { readonly property color chatgpt: values.chatgpt ?? "#10a37f" }` (example: `modules/claude/qml/AtomClaude/ClaudePalette.qml`). A name the palette has already stays the palette's.
- **Optional `packages`** (modules in this repository only) — `{"arch": [{"pkg": "jq"}]}`: what the updater installs with an update while the module is set to on, and on a fresh install when it's detected.
- **Optional `plasmoid/` folder** (`metadata.json` + `contents/ui/main.qml`) — symlinked to `~/.local/share/plasma/plasmoids/<plasmoid>` when the module is switched on (and by `atom install` while it is).
- **Optional `shortcut`** — `"Meta+U"` (Meta and a letter): the key that opens the module's widget. A new install gives it, if nobody has it.
- **Optional `qml/<ModuleUri>/` folder** (containing a `qmldir` file) — symlinked the same way to `~/.local/lib/qt6/qml/<ModuleUri>` so your plasmoid or desk overlay can `import <ModuleUri>`.
- **Optional `systemd/` folder** (`*.service`, `*.timer`) — symlinked the same way to `~/.config/systemd/user/`. Units listed in `systemd_inactive` are timer/udev-triggered units that `atom doctor` checks as linked without requiring them to stay continuously active.
- **Optional `setup` script** (`lifecycle` defaults to `["enable", "disable"]`; opt into `"install"`, `"uninstall"` and `"doctor"` to integrate with `atom install [--dry-run]`, `atom uninstall` and `atom doctor`):
  - `enable` / `disable` — apply or remove external hooks/shortcuts idempotently.
  - `install [--dry]` — print JSON `{"done": [...], "blocked": [...], "notes": [...], "rewritten": [...]}`.
  - `uninstall [--dry] [--purge]` — Atom is being taken off: remove what the module put in other programs' files, whether it's on or not (`--purge`: its caches too), and print the same JSON; `blocked` says what stays. Without it, a module that's on gets `disable`.
  - `doctor` — print JSON `[{"ok": true, "what": "...", "fix": "..."}]`.
- **Optional `ui.desk_clock_qml`** — relative path to a QML component loaded dynamically on the desk clock (`com.viviatech.desk`: `ClockWindow.qml`, or `FaceWindow.qml` when the clock wears a face). Its root declares `clockWindow`, `desk` (the plasmoid's data for this screen: `pal`, `weather`, `player`, `screenName`), `anchorItem`, `col`, `timeRow` (their sum is where a figure stands on the digits) and `hovered`; on a face only the items it lists in `touch` get the pointer, the rest is the desktop's. It may register transient desk notices via `clockWindow.setNotice(id, { text, color, onClick })` / `clockWindow.clearNotice(id)`.
- **Optional `ui.control_tile`** — `{label, icon, off_icon, on_sub, off_sub}`: a quick toggle in the Control Center (the status island's panel) that turns the whole module on or off, as `atom modules enable|disable <id>` does (its units start and stop with it, so switching it off frees what it holds). Listed in each screen palette's `_control.tiles` (rewritten on the next theme run); the tile reads the live mode through `Atom.Prefs`. Example: the voice module.
- **Optional `ui.bar_buttons`** — a list of buttons for the taskbar, no widget needed (one Atom widget draws them all: `com.viviatech.button`, [atom/buttons.py](../atom/buttons.py)): `{id, label, icon, desc}` plus the one thing a click does: `panel` (a panel of the shell, or your `portal_kind`), `run` (a command as a list of words; a relative path is your folder's) or `toggle: true` (your module on and off). Optional `qml`: a file of yours whose root is an Atom `BarButton` ([qml/Atom/BarButton.qml](../qml/Atom/BarButton.qml)), for what the button shows live: `lit`, `present` (false takes it off the bar), `news` (a dot), `tip`, and the wheel, the middle button or a click of its own. The taskbar editor's shelf lists them under Buttons (Edit Taskbar → Widgets); listed in each screen palette's `_buttons`, rewritten on the next theme run. A wrong one is left out and `atom doctor` says why. Example: the room's lights, [qml/Atom/buttons/Room.qml](../qml/Atom/buttons/Room.qml).
- **Optional `ui.top_qml`** — relative path to a QML component the top strip (Glimpse's resting band, one per screen) lays over its bezel while the module is on (read live through `Atom.Prefs`; listed in each screen palette's `_top.overlays`, rewritten on the next theme run). Its root is an `Item` the strip sizes to the screen's width × the strip's height; it may declare `screenObj`, `stripH` (the strip's height) and `pal` (the screen's `RicePalette`). It hides with the band (under the opened shelf and fullscreen windows) and should draw nothing while it has nothing to show. Example: the voice module's light, `modules/voice/qml/AtomVoice/Horizon.qml`.
- **In your QML plasmoid:**
  - Read live mode, toggle & options via `Atom.Prefs`: `Prefs.moduleEnabled("chatgpt", true)`, `Prefs.moduleMode("chatgpt")`, and `Prefs.moduleOpt("chatgpt", "alerts", true)`.
  - Collapse cleanly when disabled by setting `Plasmoid.status: moduleOn ? PlasmaCore.Types.ActiveStatus : PlasmaCore.Types.HiddenStatus` and `Layout.preferredWidth: moduleOn ? ... : 0`.
  - Use `Rice.PortalHost { widget: root; kind: "chatgpt"; screenName: root.myScreenName; popup: root.popup }` — `Atom.Shell` auto-registers any portal `kind` on its morphing glass sheet (or call `Shell.registerPanel(kind, url)` for custom sheet QML).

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
