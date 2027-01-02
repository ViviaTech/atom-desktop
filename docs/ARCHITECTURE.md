# How Atom Desktop Is Built

Built by [ViVia Technologies](https://viviatechnologies.com/atom/) ([GitHub](https://github.com/ViviaTech/atom-desktop)).

**Atom Desktop** is **a desktop shell built on KDE Plasma**. Rather than forking KDE or patching Plasma applications, Atom layers first-party QML, Python, C++, C, and GLSL surfaces strictly over public, stable APIs (KWin on Wayland, Qt 6, KDE Frameworks 6, Wayland protocols, D-Bus, and standard config files).

It splits cleanly into three halves that communicate through watched JSON state, D-Bus, and CLI commands:

- **The theme & platform engine** (`atom/`, Python): analyses wallpapers in OKLab, reconciles EDID display topologies, generates design tokens & Plasma/Union styles, manages tiered modules, and handles channel updates & rollbacks.
- **The desktop shell** (`qml/Rice/`, `qml/Atom/`, `plasmoids/`, `pkg/atom-native/`, `kwin/`): renders the islands bar, morphing sheets & optical GPU glass shaders, launchers, finder, tray, notifications, Control Center, desk layer, and controller OSK — reacting live via inotify (`WatchedJson`).
- **Atom Settings** (`pkg/atom-settings/`, `qml/AtomSettings/`): standalone C++20/Qt6/KF6 System Settings host that discovers KDE QML KCMs at runtime via `KQuickConfigModuleLoader`, skins them with `UrlInterceptor` + generated Union CSS, and hosts Atom's own pages: Display, Features (every module on or off), the native modules' and one for each module with options that aren't its look (`ModulePage.qml`, drawn from its `addon.json`). Single-instance (`org.viviatech.AtomSettings`). Every way into KDE's settings reaches it through `bin/settings-route`: `rice.py install` links `systemsettings` and `kcmshell6` in `~/.local/lib/atom/shims` to it and puts that folder first on the session's PATH (`~/.config/plasma-workspace/env/atom-shims.sh`, read at login); KDE's look pages go to the Theme page, pages it can't host to one `kcmshell6` window.

---

## Three-Tier Architecture

1. **Tier 1 — Atom Core (Always-On Shell & Platform):**
   Pure design system (`qml/Rice/`), desktop shell (`qml/Atom/`, `pkg/atom-native/`, core `plasmoids/`, `kwin/`, `lnf/`), adaptive theme & EDID reconciler (`atom/`, `bin/displayd.py`), System Settings host (`pkg/atom-settings/`, `qml/AtomSettings/`), and lifecycle/updater runtime (`atom/modules.py`, `atom/updater.py`, `atom/install.py`, `atom/doctor.py`).
2. **Tier 2 — Native Modules (`tier: "native"`):**
   First-party core desktop capabilities woven cleanly into Core and registered uniformly in `atom/modules.py` (`auto | on | off`, capability probes, systemd units, Atom Settings integration): `tiling`, `keyboard_lights`, `battery_saver`, `boot_theme`, `login_theme`, `gamekeeper`, `tv_focus`, `depth`, and the device-agnostic `room` lighting connector (user-local drivers in `~/.config/atom-plasma/room.json`; zero hardware drivers in-repo).
3. **Tier 3 — Optional modules, and what people add (`tier: "optional"` / `"user"`):**
   Self-contained integrations under `modules/<id>/` (`claude`, `gemini`, `voice`, `update-check`), and the add-ons somebody added (a copy of each in `~/.config/atom-plasma/addons/`). Core never names one, in code or in words (`tests/test_modules.py` reads everything that ships): what it needs to know is in the `addon.json`. One somebody added keeps to its own folder and can't use a name of Atom's; nothing of it is linked while it's off (`modules.in_place()`).

### Add-ons

Everything that could be somebody's is an add-on, Atom's own too: a folder with an `addon.json` ([docs/ADDONS.md](ADDONS.md) is the format). `atom/addons/` is the only place that reads one:

| | |
|---|---|
| `kinds.py` | the kinds of thing one can bring: a table. The check, the options, the index and adding or removing go by it |
| `format.py`, `reader.py` | `addon.json` read and checked, every wrong field at once and by its place |
| `store.py` | the added ones: a copy named by what's in it, so a new version is another folder and the shell needs no restart; `held`: its files changed, or it crashed the desktop. What's off or held isn't linked anywhere: the desktop's next start knows nothing of it (`modules.follow`, `put_away`) |
| `fetch.py`, `check.py` | one from wherever it is, unpacked under limits; whether its names are free, its QML compiles and its shaders build. Nothing of it runs |
| `index.py` | what QML reads (Rice `Things`): `qml/Rice/things.js` for Atom's own, generated and committed; `~/.local/state/rice/addons.json` for the rest |
| `guard.py` | in displayd: two crashes of the shell just after its start hold the add-ons that run code in it |
| `wear.py` | which settings wear a thing of one, on which screens, and showing those again when it changes, goes off or comes back |
| `commands.py`, `old.py` | `atom addon`; the formats of before 2.0.0-alpha.9 |

Whether one is on, and its units, links and hooks, is `atom/modules.py`; an option of one is a setting like any other (`atom/options/`).

---

## Repository Layout

| Path | What it is |
| --- | --- |
| `bin/atom`, `rice.py` | Canonical `atom` CLI entrypoint (linked to `~/.local/bin/atom`) and backwards-compatible `rice.py` implementation. |
| `atom/` | Python engine: add-ons (`addons/`), which of them are on (`modules.py`), every setting (`options/`), capability probes (`caps.py`), OKLab palettes & tokens (`palette.py`, `theme.py`, `tokens.py`), EDID displays & reconciler (`displays.py`, `screens.py`, `reconcile.py`), the bars (`bar.py`, `panel.py`, `widgets.py`), Union settings skin (`settings_skin.py`), updater/install/doctor/migrate, KWin scripting (`kwin.py`, `kwinscript.py`, `js/`). |
| `modules/` | Built-in Optional Modules (`claude/`, `gemini/`, `voice/`, `update-check/`), each an add-on, self-contained. See [modules/README.md](../modules/README.md). |
| `qml/Rice/` | Pure Design System & generic runtime primitives (`import Rice`): generated `Tokens`, per-screen `RicePalette`, `WatchedJson`, `PortalHost`, `RiceShell`, `BarFit`, `PopupIn`, `PopupHeader`, `Selector` (the focus highlight; its styles in `qml/Rice/selectors/`), `Things` (what every add-on brings), and JS helpers (`C`, `M`, `Session`, `WatchSupport`). Contains zero module-specific widgets. |
| `qml/Atom/` | Desktop Shell (`import Atom`): `Shell` switchboard (what's open, where, and the island it grew from), `Windows`, `Notify` (with `news.js`: whose a message is, when, what a copy does), `Hotkeys` (the panels' keys, held by KDE's shortcut service), `Battery`, `DeskMenu` (Atom's entries in the desktop's right-click menu), `Prefs`, `RoomLight` generic connector, `SheetWindow` + the surfaces' materials (`Material`: Atom's own in `qml/Atom/materials/`, `LiquidGlass`; used by `Backdrop`, `Glass` and the bar styles), panels (`qml/Atom/panels/`) and the Control Center's switches (`qml/Atom/switches/`): see "Panels and switches" below, `Power`, `Toasts`, `Announce` (the volume and brightness pop-up), `Pad` + `Keyboard`, `GameMenu` (Game Keeper's in-game menu). |
| `qml/AtomSettings/` | Standalone Atom Settings UI, custom `DisplayPage`, native module pages (`AtomFeaturesPage`, `AtomBatteryPage`, `AtomPadPage`), and Union/Kirigami skin overrides. |
| `pkg/` | Native builds: `atom-native` (`Atom.Native` QML C++ plugin: `BlurBehind`, `InputMask`, `Bus`, `FileWatch`, `Tray`, `KRunner`, `Gamepad`, `WindowRest`, `LiveGlass`, `WindowPicture` (a window live, from KWin's stream of it), `KWinScript`, `Osd` (KDE's calls for its volume pop-up); and `Atom.KdeWidgets`, the settings of KDE's widgets for Atom to draw), `atom-glass` (C++23; the KWin effect `atom_glass` + its Wayland protocol `atom_glass_v1`: Liquid Glass drawn over the live screen, see below), `atom-settings` (C++20/Qt6/KF6 settings host), `atom-pad-im` (Wayland text input method), plus optional PKGBUILDs. |
| `plasmoids/` | Core Plasma 6 widgets (`com.viviatech.{bar,launcher,glimpse,desk,clock,status,quick,sysstats,network,storage,session,tiling,button,shell}`; `bar` is the panel container, `button` any bar button: `atom/buttons.py`). |
| `qml/Atom/customize/` | Customize (`atom customize`): the desktop in layers, live, and everything there is to set of it beside it. See "Customize" below. |
| `qml/AtomBar/` | Atom's bar (`import AtomBar`): the container's QML (`Bar`, `model.js`, `geometry.js`), bar styles (`styles/<id>/`), and what the Customize page moves on it (`edit.js`). See "The bar" below. |
| `kwin/` | `rice_islands` KWin script (tracks pointer/fullscreen to show islands on one screen at a time) plus `rice_window` and `rice_popups` motion effects, and the window switchers (`atom_cards`, `atom_names`). |
| `lnf/` | Look-and-feel package (`com.viviatech.rice`): splash, and the layout a new profile starts with (Atom's bar). |
| `wallpapers/`, `qml/AtomLock/` | The lock screen: a wallpaper plugin (`com.viviatech.lock`) Plasma's greeter shows under its own prompt, and the faces it draws the time with (`faces/<id>/`). `atom/lock.py` places them on each wallpaper and writes their data. See [qml/AtomLock/README.md](../qml/AtomLock/README.md). |
| `plasma-style/`, `templates/` | Plasma Style SVG/color generator and app/terminal/editor templates. |
| `systemd/` | Core & native module user units (`atom-plasma-displayd`, `atom-plasma-power`, `atom-plasma-updater`, `atom-plasma-rgb*`, `atom-plasma-pad`). |
| `bin/` | Core helper commands run by units, widgets, and shortcuts (`atom`, `displayd.py`, `rgb.py`, `pad.py`, `login-pad.py` (signing in with a controller: `boot.py login-keyboard` puts a root-owned copy of it, `atom/pads.py` and `qml/AtomLogin/` where the login screen's own user runs it), `gamekeeper`, `gamemenu.sh`, `tv-focus.py`, `gpus.py`, `weather.py`, `agenda.py`, `wallhaven.py`, `battery-saver.py`, `settings-route` (KDE's `systemsettings`/`kcmshell6` calls -> Atom Settings)). |
| `tests/` | `python3 -m unittest discover -s tests`: engine golden tests, 20+ display topologies, module boundary guards, shader & offscreen QML suites, and Qt 6 `qmllint` over Core + `modules/`. |
| `tools/` | Isolated nested KWin + plasmashell test harness (`tools/nested/`), uinput test pointer, the C++ linter (`tools/lint-cpp.sh`), and screenshot sheets. |

---

## How a Change of Wallpaper Reaches the Screen

1. `atom next` (or the Customize page) picks an image. `atom/theme.py` analyses it in OKLab, builds a palette, and applies it across the KDE colour scheme, Plasma Style, Atom Settings Union CSS, terminals, VS Code, Zen, and keyboard RGB. Each screen gets its own `~/.local/state/rice/palette-<connector>.json` (plus `_desk.overlays` populated dynamically from enabled modules).
2. Widgets read a `RicePalette { output: Screen.name }` backed by a shared per-screen `PaletteHub` / `PaletteScreen`. Only one `WatchedJson` per active output receives the inotify event through `Atom.Native`'s shared `FileWatch`, reads the file via `XMLHttpRequest` (zero subprocesses), and runs one colour fade per screen while hidden surfaces snap at the end of the fade.

### Settings are declared once

`atom/options/table.py` has a line for every setting: its name, what it can be (`kinds.py`), what it is until somebody
chooses, what it's called and what it does, whose it is, what it's part of and what showing a change of it runs
(`effects.py`). A module's options and a material's parameters come from their manifests as `modules.<id>.config.<key>` and
`materials.<id>.<param>`, with nothing to add there. Everything else follows from those lines: the checks, `atom set` and
`atom get`, undo (`undo.py` keeps the settings word for word before a change), saved looks (every setting that is part of the
look), what `atom doctor` says of a wrong one, and the shell's own reading (`qml/Atom/options.js` is generated from the table).

- A setting's name is its place in `~/.config/atom-plasma/settings.json`: `desk.clock.date` is `{"desk": {"clock": {"date": ...}}}`. What one
  screen has of its own is under `screens.<display id>`. One rule everywhere: this screen's own, else everybody's, else the
  default. A value that can't be is as if it weren't there. The file has only what was chosen, never a default.
- `stores.py` says where the few that aren't in `settings.json` are kept (the hand-picked colours, the keyboards' lights, the
  app drawer's), so nothing else has to know.
- Read with `options.get("desk.clock.date", screen)`, change with `options.change({"desk.clock.date": "short"}, screens)`: checked, kept,
  undoable and shown. In QML `Atom.Prefs` watches the file and has the same rule: `Prefs.get("taskbar.tint", pal)`.
- `format.py` brings the files of an older Atom to today's names (`migrate.py` does it once, and keeps the settings as they
  were in the file `settings` of format 2 beside it).

- `atom undo ID` goes back to before that change; `atom undo --only ID` takes back that one alone, and what came after it stays.

What app windows are made of also goes to `~/.local/state/rice/window-materials.json`, which KWin's `atom_glass` effect reads to
draw it under them.

### Panels and switches

A panel and a switch of the Control Center are things an add-on brings, Atom's own included (`qml/Atom/panels/<id>/addon.json`,
`qml/Atom/switches/<id>/addon.json`, the ones of a module beside it). No list of them is kept anywhere else: what can open, its key, its row on
"Atom's keys", its place in the launcher's search, `atom open` and the Control Center's circles all come from `Things`.

- `Shell.open(kind, screen, anchor, args)` opens one: `Shell.panels` has those of the add-ons that are on, `Shell.surfaces` the few
  things with windows of their own (the launcher, the power page, the Customize page ...). `SheetWindow` makes the panel's file on the sheet.
  One a taskbar widget draws (`PortalHost`) goes by the same name. From outside: `atom open`, over the Bus (topic `open`).
- `Hotkeys` registers an action of "Atom Desktop" for each in KDE's shortcut service and forgets the ones whose add-on goes off. A key asked for is
  given once, while nobody has it; from then on what KDE has counts. `atom/keys.py` reads the same declarations.
- A panel's root is `SheetPanel` (a title, a column, its keys, its ring), or `SheetContent` for one that does all that itself. The parts both are
  made of are in `panels/parts/`, public as `PanelRow`, `PanelLevel` ... (`qml/Atom/qmldir`).
- A switch's file says what it is (`ControlSwitch`), and `panels/control/Switches.qml` makes, orders and shows them. What it does to the computer goes
  through `Shell.act()`, which only writes it down in a test session.
- A choice made in the shell is kept with `Prefs.put(path, value)`: one `atom settings patch` at a time, with everything chosen meanwhile.

### Materials

Every material but Liquid glass is a thing an add-on brings: its `addon.json` says what lies behind it, the inputs it reads,
up to four options and how surfaces and windows veil it; `material.glsl` is one
function `vec4 atomMaterial(AtomMaterial m)` returning non-linear sRGB. The contract is
[qml/Atom/materials/README.md](../qml/Atom/materials/README.md). Atom's own six live there in the same format
(`docs/examples/material` is one to start from).

- `atom/material_kit.py` checks a material's GLSL, composes it into Atom's frame
  (`qml/Atom/materials/frame.frag`: shape, ripple, veil, grain, sheen, rim, dither, the same for every material)
  and builds it twice: a `.qsb` for Qt (`Material.qml` loads it through `Prefs.materialInfo()`) and plain GLSL for KWin (checked with
  `glslangValidator`). Those of the added ones go to `~/.local/state/rice/materials/<name>/`, named by a hash of what was built; a
  material built against an older frame is left out until the next re-theme builds it again. Nothing
  is kept unless both builds pass.
- KWin: `pkg/atom-glass/material_shader.py` compiles the built-ins into the effect at its build; one of yours
  reaches it at runtime (`window-materials.json` names its GLSL file as an output's `shader`, with `params` and
  the pictures it reads, `frost` and `wallpaper`). The effect compiles a material's shader when it reads the
  contract, between frames; which pictures a material reads comes from what its shader samples. A shader that
  fails draws nothing (logged once); Atom Material hides itself the same way on the shell's side.
- Pictures: a material reads them only through `atomFrost(uv)` and `atomWallpaper(uv)`, defined in one place
  (`material_kit.compose()`), and on KWin's side `MaterialUnderlay::picturesFor` picks a draw's pictures, so
  where a picture comes from (a live blur instead of a pre-blurred copy) can change without touching a material.
- Fades: a new wallpaper, palette or pick fades in over the old one, as Plasma's image wallpaper fades its new
  picture in over the old (its length and curve read from Plasma's package by `kde.wallpaper_fade()`: the window
  contract's `fade` and each palette's `_wallFade`, scaled by the animation speed: KWin's `animationTime`,
  `Tokens.ms`). The pipeline does it, not the material: each output (KWin) or surface (`Material.qml`) keeps up to
  three layers, each drawn with its own shader, pictures and colours at its share of the fade, so every material
  fades the same way.
- Parameters are a material's own, the same on every screen: settings `materials.<id>.<param>`, read live by Atom
  Prefs, written into the window contract, kept by saved looks.

---

## Inside `plasmashell`

- **One switchboard (`Atom.Shell`).** Holds which panel is open (`kind`), on which screen, and the island rectangle it grew from. Bar widgets call `Shell.toggle(...)`; each screen's `SheetWindow` renders the active panel or registered `PortalHost` popup.
- **What a screen reader gets (`Atom.Reader`, `Atom.Native`'s `ScreenReader`).** Every control names itself (`Accessible.role`, `name`, `description` for how it stands, `onPressAction` for what a click does); a panel's window is called `Shell.nameOf(kind)`. Two things Qt Quick keeps silent are done by `Reader`, only while a reader listens: a surface that shows calls `Reader.watch(root)` so its plain `Text`s are read, and whatever moves Atom's own focus (which isn't Qt's) says where it went with `Reader.stop(item)` or `Reader.say(item, words)`. `tools/nested/test-reader.sh` reads the whole desktop over AT-SPI as Orca would (`reader.py`: `tree`, `nameless`, `listen`) and fails on anything that can be pressed and has no name.
- **How big things are (`atom/displays.py`).** `comfort()` is the standard size for a screen's pixels, `text_scale()` the system's font over 10 points (1 to 1.5, `kdeglobals`), and `standard()` their product: the start of the taskbar's and panels' size (`_scale`), the launcher's (`_standard`) and the top bar's (`_topScale`) in each screen's palette. `bin/displayd.py` watches the font and reconciles when it changes. A widget's own panel content is drawn at 1 and enlarged by `panels/Portal.qml`. Atom Settings applies the same rule to its window at start (`main.cpp` `textScale()`), with the font made that much smaller for KDE's pages, which follow it by themselves.
- **One set of islands.** Every screen has a bar, while KWin's `rice_islands` script shows islands on one screen at a time and broadcasts `{screen, covered, pointer}` over D-Bus (`org.viviatech.Atom`, `/Atom`, `Post`). Widgets on hidden bars (`Shell.barShown(screen) === false`) stop their timers and file reads.
- **The desktop (`atom/desk`, `com.viviatech.desk`).** A desktop is a list of widgets for each screen, the setting `desk.widgets`; each is an add-on's thing of the kind `widget`, Atom's own ones too (`plasmoids/com.viviatech.desk/contents/ui/widgets`: the clock, the music, the weather, the agenda, the rings). What one has to set is `desk.<id>.<option>`, for every screen or for one; every widget has a place, a size, something behind it and a depth, whatever else it brings (`atom/addons/kinds.py`), and a second clock is `clock-2`, with settings of its own. `show.publish()` works out where all of them stand and writes `~/.local/state/rice/desktop-<output>.json`, whenever a screen, its wallpaper or one of those settings changes; the shell only draws what's written there. KDE's own widgets stand there too, kept by Plasma: `atom/desk/kde.py` puts them there and takes them off through Plasma's scripting, and our applet on that desktop (`KdeWidgets.qml`) says where they are while Customize is open and moves them, which only the running desktop can; each change is a step of its own for Undo. In a terminal: `atom desk`.
- **Where they stand (`atom/desk/place.py`, `atom/faces.py`, `atom/layout.py`, `atom/spots.py`).** Places are read off the wallpaper as Plasma covers and crops it: how busy and how bright it is per 8 px cell (`layout.analyse`), and how near, once the depth effect has read it. What was put somewhere by hand is there; then the clock takes the calmest spot its face has, then the others under it, beside what's there or in a calm corner: never over each other, never in the upper left, where the icons are. A place says its `box`, the `align` of its words, the `ink` that reads there, and whether it needs a shade. Everything it goes by is part of the name it's kept under (`spots.kept`), so the same picture is read once.
- **Drawing one (`qml/Atom/desk/WidgetView.qml`).** The widget itself is a `DeskWidget` that draws only its own; the view brings the rest: the shade (`Haze.qml`: the frosted wallpaper in the outline of the words, feathered) or the glass, the shadow, the figures standing on it, and the cut where something near in the picture stands in front, so the wallpaper under the window shows through and no second copy of it has to line up with Plasma's. `WidgetWindow.qml` is one window for each on the bottom layer, no larger than what's drawn; its input region is only what a widget says can be pressed (`touch`), so a digit never takes a click from the desktop. `WidgetView` knows nothing of windows: the same one draws a picture of a desktop (`tests/desktop_sheet.py`).
- **The clock's faces.** The widget `clock` wears a face (`desk.clock.face`): `quiet`, which is its own, or one of `qml/AtomLock` ([its README](../qml/AtomLock/README.md)), the same files the lock screen loads. One that doesn't load, or isn't a `LockFace`, leaves the quiet one there and says so in the log. `atom/deskclock.py` writes every face's place to `~/.local/state/rice/desk-clock.json` for the Customize page's cards.
- **Figures.** A `figure` is a `DeskFigure` that stands on a widget with a `perch` (Clawd on the clock), or only says something there: `widget.say(id, {text, color, onClick})`, taken back with `unsay(id)`. Which widget is its option `at`; "auto" is the clock of the screen you look at least (`desk.company`). So nothing in Core names the module it comes from.
- **The depth effect (native module `depth`, `atom/depth.py`, `bin/depth.py`; opt-in).** Research and model choice: `docs/research/depth-clock.md`. Turning it on (`atom modules enable depth`, or Customize › Desktop) builds a venv (`~/.local/share/atom-plasma/depth/venv`, pinned by `atom/data/depth-requirements.txt`) and downloads Depth Anything V2 Small (int8 ONNX, pinned URL + sha256). The job (`bin/depth.py job`: one at a time, nice, progress in `~/.cache/rice/depth/status.json`) reads the depth of each wallpaper as Plasma covers and crops it on that screen (`depth.fit`), then makes one picture of what's nearer (`depth.make_near`: soft, at device pixels, snapped to the picture by a guided filter) for every plane something stands at, on the desktop and on the lock screen, and has both written again. A plane is where the picture falls into near and far (Otsu); whether a clock goes behind one is up to its face's rules (`faces.py`; `depth.choose` for the quiet one, which then puts the date over the time), and any widget can be told where to stand (`depth`: `nearest`, `behind`, `far`: the last, the middle or the first of the picture's falls; `depth.cut`). On the
Customize page the wallpaper comes apart into those pieces, with the widget among them (`depth.apart`: each piece cut out, and what it hid painted from around
it, for the page's angle; made only when the page asks). `show.ask` and `lock.ask_depth` queue what's missing and never wait for it: until then everything stands in front. It is native rather than an optional module because it changes where Core's widgets stand and how they're cut, which optional modules can't; its weight (the venv and model) is downloaded only when it's on.
- **The system meters (`com.viviatech.sysstats`).** CPU and RAM come from ksystemstats; the GPUs are Atom's own (`atom/gpus.py`, `bin/gpus.py`, `qml/Atom/Gpus.qml`). They are found at runtime, any number and vendor, by PCI address (never `cardN`, which changes between boots): `bin/gpus.py find` runs once per session and lists, per GPU, the sysfs files readable without root (amdgpu's busy %, VRAM or an APU's carve-out + GTT, hwmon temperature and power; Intel's clock, for an estimated load) or that it is read through `nvidia-smi`. The shown bar reads those files with `XMLHttpRequest` each tick, `power/runtime_status` first: a runtime-suspended GPU is reported asleep and nothing else of it is read, since reading it would wake it. `nvidia-smi` runs only for awake NVIDIA GPUs, an idle one at most every 20 s, so the reads never keep a laptop's dGPU awake (ksystemstats' NVIDIA reader keeps `nvidia-smi dmon` running, which does). The bar shows one GPU ring, the busiest awake GPU's (its width never changes as GPUs wake and sleep; no ring without a GPU that tells its load); the popup lists every GPU.
- **The launcher (`com.viviatech.launcher`).** Supports pluggable styles (`ui/styles/<name>/Stage.qml`, including `atom` and `simplified`) sharing `HomeModel`, the moving parts of the focus (`ui/lens/`) and `Atom Manager`. Its layers button (Y on a controller) opens the Customize page over it. Atom's
  style measures everything in `styles/atom/Layout.js`: the atom (`RINGS`: one set for each way `launcher.rings` draws it, `Wave.qml` or `Haze.qml`) and the
  Games page (`gamesRoom()` shares out the screen, `shelf()` lays a library on it like a flex box). That page is three things: `ShelfScene.qml` (the art,
  its depth and reflection in one shader), `GameTitle.qml` (never moves, whichever input is in use) and a `LensGrid`.

---

## Customize (`qml/Atom/customize/`)

The page for everything there is to set of the desktop (`atom customize [PLACE...] [--screen NAME]`, Shell kind `customize`). The desktop
lifts off the screen and comes apart into its layers, far to near: wallpaper, desktop, taskbar with the app drawer, windows, launcher, panels,
pointer. Press one and it stands beside a sheet with what there is to set of it; what stands on it opens a sheet further in (taskbar > island
> widget). It covers one screen, and another screen's desktop can take the place in the picture.

- **The picture is the real desktop** (`Stage.qml`, `stage.js`). A `KWinScript` says which windows there are and where, in their order;
  each is a `WindowPicture`: KWin's own stream of that window (the `zkde_screencast` protocol, over PipeWire), its buffers taken as
  textures without a copy. A plane is a layer with a matrix of its own, and a place has a pose. At home the planes lie exactly on the
  desktop, so nothing jumps as it lifts off or lands. While it's up `Shell.posed` tells the desktop's window to do without its wallpaper, or that
  would hide the layer under it; what a panel or the launcher would do with the keys and the blur behind it goes by `Shell.showBehind`,
  `pictured` and `setBlur(..., screen)`.
- **What's on a sheet is written as data** (`places.js`, `places/*.js`): a place says its groups, a group its rows (`{ is: "switch", path:
  "desk.depth" }`), and `rows/<Kind>Row.qml` draws one. A setting's words and values come from the table (`words.js` is generated), an
  add-on's from its manifest, so one more option needs nothing here. A row that would do nothing isn't in the data.
- **One hand for the values** (`Choices.qml`): `get(path)`, `set(path, v)`, wherever it's kept. A choice shows at once through `Prefs.trying`
  and is written a moment later through the command that checks it. What a button does is a deed (`Deeds.qml`), by name; both go through
  one queue and are a dry run in the nested tests.
- **What KDE keeps is set the same way** (`atom/options/kdekeys.py`): the fonts, the sounds, the pointer, the windows' frames, motion, night light, the
  apps' style and the splash are options like any other, in the store `kde`: read from and written to KDE's own files with `kde.kde_set()`, so
  KDE's pages show the same and Undo and an uninstall know them. The shell can't read those files: `~/.local/state/rice/kde.json` says how all of them
  are, written after every change and by displayd when KDE's own page changed one. What's installed (`atom/fonts.py`, `sounds.py`, `pointers.py`) is
  found at runtime; `atom page more` hands it to the page after it's up, so opening never waits for it.
- **The volume pop-up and Alt+Tab** are places at Panels though neither is a panel (`qml/Atom/panels/{osd,switcher}` are only what the picture shows of them).
  KDE's programs ask plasmashell for the pop-up over D-Bus (`/org/kde/osdService`); `Osd` answers there in KDE's place, hands what `announce.js` knows
  to `Announce` and passes the rest on to KDE's object, which is back as soon as Atom lets go. `AnnouncePlate` draws it, in a window of its own or on
  the Customize page while that covers the screen. The switchers are KWin's own kind of package (`KWin/WindowSwitcher`) that KWin runs itself: there's no
  `Rice` or `Atom` to import in there, only the colour scheme and the Plasma Style, which are the wallpaper's.
- **A wallpaper that moves** (`atom/moving.py`) is a video with a still: `walls.walls()` and `walls.pick()` give the still, a picture in
  `~/.local/share/wallpapers`, so the palette, looks, the lock screen and KDE only ever see pictures. `desktop-<screen>.json` says what plays over it
  (`moves`), and `desk/Moving.qml` does, in the desktop's own window over KDE's wallpaper item and under the icons. Nothing is cut out of the widgets there.
- **A tray under the picture** (`trays/<Name>Tray.qml`; a place or a sheet further in names one: `tray`): what's looked at or tried rather than set, such as
  text in the fonts, every shape of a pointer, the moments with a sound, the keyboards' lights, what stands before the clock. Its settings that Find
  should know are the sheet's `under`.
- **A menu for everything** (`Menu.qml`, `host.menu({ items })`): the right button, the Menu key or X on a controller. A setting's has the way back to
  Atom's own and the command that does the same; a thing's says what can be done with it. A long choice is a `Chooser`.
- **Things are moved in the picture**: the taskbar's islands and widgets larger under it (`Bench`, `Arrangement`, over the Bus to the
  running bar, kept by `atom bar arrange`), the desktop's widgets in it (`DeskBench`, `spots.js`). `Carry` is what's in hand, by the pointer;
  `KeyHand` does the same with the keys (hold Enter, arrows, Enter; Esc puts it back) and a controller (X, the D-pad, A; B). What isn't on a layer waits on its `Shelf`.
  A controller's left stick is the pointer here, as it is on the desktop (`bin/pad.py`): on the page, in the launcher and on the power page.
- **KDE's widgets without a window of KDE's** (`Atom.KdeWidgets`, `WidgetBook`, `widget/Reader.qml`, `places/kde.js`): a widget's own
  settings pages are made out of sight, what each control is (`Controls`) and says is read, and Atom's rows stand in for them; a change is made
  on the page's own control and saved as KDE's dialog would. Its "Configure…" leads to the same sheet. A page that fails to
  load says so, and only then is KDE's own window offered.
- **One way in for everybody** (`Shell.customize([PLACE, PART...], screen, bar)`): the desktop's right-click menu, a taskbar's "Edit Taskbar…"
  and a widget's "Configure…", the launcher, the search, the welcome card, `Meta+Shift+W`, a click on a bar in Plasma's edit mode, Atom
  Settings (`doors.js`: what KDE has a page for and Atom a place) and `atom customize`, `atom bar edit`. `places.js` `open()` is what the
  search and Settings list, so a place is named once.
- **Find** (`Finder`, `finder.js`) reads the places' own data all the way down, the add-ons and the system's pages; typing opens it.
- `tests/test_customize.py` goes through every place in every state; `tools/nested/test-kde-widgets.sh` opens the settings of every widget
  installed; `tools/nested/test-customize.sh` does with the pointer, the keys and a controller what somebody would (in a home of its own, so it
  all happens); `tools/nested/look-customize.sh` takes pictures.

---

## The bar (`com.viviatech.bar`, `qml/AtomBar/`)

Atom's bar is a Plasma panel containment of its own. Plasma's panel window (`PanelView`: edge, length, thickness,
auto-hide, strut, opacity, one per screen) holds `com.viviatech.bar` instead of KDE's `org.kde.panel`; the
container lays its widgets out itself (`qml/AtomBar/Bar.qml`, `geometry.js`) from a model of zones -> islands ->
items plus a stash (`model.js`, saved in the containment's config) and keeps Plasma's `AppletOrder` in step. A
**bar style** draws the islands (`BarStyle.qml`, or `GlassStyle.qml` with the drawing done in the
screen's material; Atom's own in `qml/AtomBar/styles/<id>/`, their contract in its README.md; its `addon.json` names the panel settings it
honours and the options it offers): their measures, their free and docked looks (docked under a maximized or touching window,
or as Plasma's Opacity setting says; eased over 260 ms) and the floor under a docked bar (`FloorWindow`). Any Plasma
widget fits on it: widgets come in through `processMimeData` as on KDE's panel and keep their ids, config and
global shortcuts.

- **Python side.** `atom/bar.py`: templates (today's bar), `ensure()` (run by the reconciler: a bar for every
  screen, from the main screen's), `convert()` (KDE's panel -> Atom bar through Plasma's own panel-to-panel move,
  a backup first in `~/.local/state/rice/backups/`), `add_meters()` (a module's meters onto every bar), and
  `rice.py bar ...`. `atom/barkeep.py` keeps what's on the bars, so a move, a widget taken off or a bar deleted has its way back. `atom/panel.py` keeps the plasmashell scripting helper, the thickness and the meters' widgets.
- **What a widget has to set** is `taskbar.<widget>.<option>` in `atom/options/table.py` (a screen can have its own), read by the widget with
  `Prefs.get(path, pal)` and shown on its sheet by `OWN` in `places/taskbar.js`. The pinned apps are the widget's own list
  (`com.viviatech.glimpse`), changed there by `rows/PinsRow.qml`. A widget is never empty: with all of its rings or icons off, a sign stands for its panel.
- **Changed on the Customize page** ("Edit Taskbar…", `atom bar edit`): what's on it, where it is and how it looks. The page draws the
  islands larger under the picture and says what moved over the Bus topic `atombar` (`set`, `adopt`, `rehome`, `cover`: the islands stay on
  that screen); the running bar moves it at once and `atom bar arrange` keeps it. The shelf of what isn't on it comes from runtime metadata
  (`atom/widgets.py`). `Bars` knows every running bar by its id and screen.
- **The user's own panels stay theirs.** Atom never changes a KDE panel it didn't make; Atom's widgets work there
  too (the 0 px `com.viviatech.shell` host gives them the shell's surfaces).
- **Why inside Plasma's panel** (decided 2026-12-18): Atom drawing its own layer-shell bar windows would lose the
  widget ecosystem and the panel features (edges, auto-hide, struts, screens, shortcuts) for every user. Inside
  Plasma's panel, Atom owns the layout and the looks and keeps all of that. Until 2.0, Atom's islands were KDE's
  panel dressed by Panel Colorizer; those bars switch on their own (`bar.ensure()`, the main screen's first).
- Plan, progress and the Plasma facts it rests on: [docs/taskbar/](taskbar/README.md).

---

## Live glass (`pkg/atom-glass`)

`LiquidGlass` (`qml/Atom/LiquidGlass.qml` + `liquid_glass.frag`) reads a picture of the wallpaper. Glass over live
content (windows behind a popup) can only be drawn by the compositor, so with `live: true` the item draws nothing
itself and describes its glass to KWin instead: `Atom.Native`'s `GlassShape` collects every live glass of a window
at the frame's sync and sends them on its `wl_surface` through `atom_glass_v1` (`pkg/atom-glass/atom-glass-v1.xml`:
per shape its rect, the rect it samples and the shader's uniforms, double-buffered on commit). KWin's `atom_glass`
effect copies what is already composited under those rects (after KWin's blur, before the window itself) into a
mipmapped texture (in the frame's own format: 10 bits or floats on an HDR screen) and runs the same fragment shader
there: `glass_shader.py` generates the effect's GLSL and the record layout from `liquid_glass.frag` at build time, so
the two can't drift apart. The effect is built and installed
per user (`pkg/atom-glass/build.sh`, `~/.local/lib/qt6/plugins`, found through `QT_PLUGIN_PATH` set by
`plasma-kwin_wayland.service.d/atom.conf`); KWin loads it only when it was built for the running KWin version, and
`LiveGlass.available` (the protocol's global) falls back to the wallpaper glass when it isn't there.

KWin's effect API changes with every release, so the effect is looked after: `displayd` has `atom/builds.py` build it
again when KWin's program on disk or the session's KWin isn't the one it was made for (Atom's other builds when Qt
moved on), and the running KWin takes it in when it can. `try.sh` runs each new build in a headless KWin of its own
before it's installed. And because KWin starts again after a crash, with its effects, the effect notes each of its
starts (`src/guard.h`): after three in a row that never ended, it stays off until its next build.

The same effect draws the windows' materials: from `window-materials.json` it puts each screen's material under
translucent app windows (each material's shader: built in by `material_shader.py`, or compiled at runtime for
one you added; see "Materials are plugins"), and for Liquid glass a liquid glass
card the size of each window's frame (`src/card.h`: LiquidGlass's card and pane materials, worked out per window; a test holds it to the QML's numbers).
A window's picture of what lies behind it is copied in `paintWindow`, before any blur effect draws under the window in
`drawWindow`, so the glass bends the sharp picture and then covers the blur.

Frost is 32 reads of the picture per pixel in `liquid_glass.frag`, too much for a window-sized glass. So there the effect
draws it ahead (`src/painter.h`, `src/frost.h`, `frost.glsl`): what lies behind, bent as the glass bends it, is gathered
on a grid of 1, 2, 4... px, blurred across and down, and read once per pixel. `frost.h` picks the coarsest grid the
frost hides and the blur that comes out as soft as the 32 reads; glass under 256 x 256 px still takes those. Everything
is made for the part a frame repaints, with only as many mip levels as a glass reads, and nothing of the frost is kept
between frames. `tools/nested/test-glass-frost.sh` holds a glass drawn in pieces against one drawn whole, and looks for
flicker while things move behind it. When something behind a glass changes, KWin still repaints the whole glass.

The glass and the materials are worked out in sRGB on every screen. KWin's frames aren't always: an HDR one is BT.2020
with sRGB's white well under its peak, a screen KWin dims has its white lower, a wide-gamut one its own primaries. So
the effect takes the frame's colour description from KWin (`src/screen.h`) and `screen.glsl`, which the generators put
into the glass's shader and after each material's (yours too), turns the picture behind into sRGB and the result into
the frame's colours, the way KWin converts the windows it draws. On an ordinary screen nothing is converted. Colours
past sRGB and highlights brighter than white show through untinted glass; under tinted glass, which carries text, white
is the most there is. `tools/nested/test-glass-colours.sh` draws a nested KWin's scene as such screens
(`tools/nested/screen-probe`) and holds it against the ordinary one.

The materials that show the wallpaper (Sanded glass's frost, Clear's screen-sized picture, or both for one of
yours) never load their picture
inside KWin's paint (`src/material.h`): the first draw that wants one starts its decode on a worker thread (at most
the screen's device size; a 4K JPEG takes ~45 ms), and the main thread uploads it between frames, a 4 MB band at a
time about one frame apart, after drawing one pixel from the still-empty texture so the driver sets it up then and
not at the first paint that uses it. Until the new picture is there, each screen keeps drawing what it drew before
(old picture, old colours), so a wallpaper change never shows a frame of nothing under the windows.

Then the new material fades in over the old (`MaterialUnderlay::Layer`): each output keeps a stack of what it
shows, bottom to top, and a draw puts each layer under the window at its share (its fade times what the layers over
it leave: one that covers hides what's under it by being drawn over it, as Plasma's new wallpaper covers the old;
a live material, or nothing, fades it out). A change during a fade halts the fading layer where it is and fades
the newest in over both, so it starts from what's on screen (three layers at most; a fourth change waits for the
third to end). While a fade runs, `postPaintScreen` repaints only the windows on its output; when it ends a timer
drops the layers under it and their pictures. Nothing fading costs nothing: one layer, one draw, as before. The
blend happens in the frame's encoding, as Plasma's own fade does (KWin keeps it gamma 2.2 on every screen, HDR too).
`tools/nested/test-material-fade.sh` measures it on two screens of
different sizes (frames, no late frame, the mix mid-fade, a change mid-fade, an unload mid-fade).

Pictures nothing shows any more are dropped; a decode that lands after its picture was dropped is ignored, and the effect waits for
decodes in flight when it unloads. `tools/nested/test-material-decode.sh` switches a 4K picture under a window and
fails when a switch holds up a frame (it was ~80 ms with the decode inside the paint), then unloads and loads the
effect while pictures decode and go up, and fails if KWin doesn't live through it.

---

## Releases and Updates

Releases are git tags `vVERSION`, made by `rice.py release` and signed with Atom's release key (git's SSH signing).
`atom/updater.py` is the engine behind Atom Manager; its docstring has an update's steps.

- **Checked before it's read.** After the fetch, `release()` checks a tag's signature against the keys of the copy
  that is running (`atom/data/allowed_signers`), whatever the user's own git setup says. Only then are its version,
  notes, package list and code used, all through the commit the signature covers. Anything else isn't offered, and
  `apply` checks again by itself.
- **The key can change.** A release signed with the old key brings the new one. `rice.py release` refuses a key the
  last release doesn't trust, since nobody could update to it.
- **The first install checks too.** `install.sh` carries the key, picks the newest signed release and checks it out;
  only then does that release's own code run (`rice.py update fresh`). `main` never runs. A mark in the copy
  (`.git/atom-installing`) says an install isn't finished: running `install.sh` again goes on from there.
- **Packages are installed only on Arch's family.** `atom/data/requirements.json` has each distro family's own names; away
  from Arch `updater.to_do_first()` compares them with what `rpm` or `dpkg` has and gives the command to paste, plus
  what isn't packaged there (`by_hand`: fonts, commands under another name). The same check holds an update back. A
  distro it doesn't know is asked for the commands and fonts themselves. A Plasma that's too old is said by
  `install.sh` before it downloads anything.
- **It ends with the desktop done** (`atom/first.py`, `rice.py first-run`): plasmashell restarts once with Atom's
  environment, everything is themed from the wallpaper that's there, Atom's bar takes the place of KDE's panel, the keys
  are given where they're free. Each step is on record in `~/.local/state/rice/first-run.json` once it's done. A panel counts as nobody's
  when it's as one of the installed look-and-feel packages lays it out: their layout scripts run in plasmashell with a
  `Panel` that only takes notes (`atom/js/panels-as-laid-out.js`).
- **Then the desktop says what to do first** (`atom/welcome.py`, `qml/Atom/Welcome.qml`): a card with what a new login still
  brings and four things to try. The first run's end writes `~/.local/state/rice/welcome.json`, which is what brings it up (an
  update never does): once then, once at the next login; in between it's small above the taskbar. `atom welcome open` shows it.
- **The weather's city and the holidays' country come from the system** (`atom/place.py`): the time zone's city, with its
  coordinates from the zone table, and the country of the region settings, else the zone's. Nothing is asked of a
  location service. A choice of one's own (`weather.city`, `calendar.holidays`; asked once at the first run, then Atom
  Settings › Weather & calendar) comes before it. Holidays are read from KHolidays' plan files by a mode of
  `atom-settings` that opens no window (`--holidays CODE FROM TO`); `bin/agenda.py` has Portugal's own table.
- **What Atom changes outside its own folders is on record** (`atom/changes.py`, `~/.local/state/rice/changes.json`):
  KDE's keys with the value before Atom's first change, files, links, masked units, the panel. It's written before the
  change is made. A new writer of KDE's files goes through `kde.kde_set()`, or runs inside `changes.tracked()`; a file
  a person may have of their own is written with `changes.write()`, which leaves theirs alone. A rollback doesn't put
  an older record back.
- **The way out reads that record** (`atom/uninstall.py`, `rice.py uninstall`): a value that is still what Atom wrote last
  gets the one from before, any other was changed by the person and stays, named at the end (a colour scheme goes or
  stays whole). Plasma's shell is stopped while its layout is edited in its files: Atom's bars and widgets out, KDE's
  recorded panel back in, with new ids where its own are taken, or the default panel template's when there's no record.
  It works from a text console too, and a run that was cut off goes on when it's started again. A copy older than the
  record is adopted first (`changes.adopt()`): what holds Atom's own values goes back to KDE's defaults. A new file or
  folder Atom makes outside its own goes through `changes`, or in `MADE` there. Modules clean up in their `uninstall` hook.
- **A published release never changes.** The fetch adds tags and never moves one this copy has; a release that is
  something else on the server is refused and reported.
- **One version per process.** `updater.py` imports everything an update needs before it starts. After the checkout
  the new version's code only runs in processes of its own (`rice.py install`, `rice.py update selftest`).
- **An install says when it failed.** A step of `rice.py install` that didn't work (a build, a link, a unit, a module's
  setup) makes it exit with an error whose last line names the steps, and the updater goes back. The other steps still
  run. What a user's own module couldn't do is said too, and fails nothing.
- **What's compiled is built again when it's stale** (`native_stale()` and its siblings in `atom/install.py`): any file
  that goes into it is newer (`build_inputs()` reads them from its `CMakeLists.txt`), or Qt's minor version is another.
- **An update can be undone, once.** Your build is kept as `backup/<date>-<version>` and your uncommitted changes as
  `...-changes` before the code moves (`keep()`). `rice.py update rollback` goes back to it while the copy is still on
  what that update installed, after keeping what changed since the same way. It never moves a branch of yours that has
  gone on.
- **The settings go back too.** The backup step copies `settings.json`, the files of `~/.local/state/rice` and Plasma's
  layout (`snapshot()`, one copy in `~/.local/state/rice/update-snapshots`). Going back puts them in place, for
  good once plasmashell and Atom's daemons are stopped, and keeps what was there as the new copy. Left out: caches,
  logs, the updater's own files, files that say how something outside is right now (`NOT_KEPT`), and everything else
  in `~/.config/atom-plasma`, where keys and tokens live. Installed packages stay as they are.

---

## Rules the Code Follows

- **Nothing polls when it can watch.** Files use `WatchedJson` (backed by `Atom.Native`'s single-inotify `FileWatch`), D-Bus and KWin push state changes, and timers run only while visible.
- **No process per read.** Local files are read with `XMLHttpRequest` (`QML_XHR_ALLOW_FILE_READ=1`); `RiceShell` runs commands only for user actions.
- **Hidden things rest.** Bars whose islands are elsewhere do zero work; full-screen surfaces release GPU resources via `WindowRest` when hidden or under fullscreen apps.
- **Sleeping hardware stays asleep.** Nothing reads a runtime-suspended device to show its state: its `power/runtime_status` is read first (that never wakes it). The one process per read left is `nvidia-smi` for an awake NVIDIA GPU (it has no sysfs to read).
- **Writes are atomic.** The Python engine writes via `util.write_if_changed` / `util.save_json` (temp file + rename), and pictures and other files made by a command with `util.make`, so there's never half a file.
- **What the user chose is never lost.** Everything that changes `settings.json` goes through `options.change()` / `put()`
  and, under them, `util.edit_settings()`: under one lock, over the file as it is at that moment, only the keys that change. Atom
  Settings (C++) does the same with `rice.py settings patch`. A file that can't be read is never written over: Atom
  goes on with the last one that could (`settings.last-good.json`) and says what's wrong. A lock that isn't free
  after two minutes names the process that has it, and `displayd` ends a reconcile that hangs.
- **The way back is saved first.** TV focus and the battery saver write what they're about to change before changing
  it, so an interrupted switch can still be undone.
- **Text reads on what it's drawn on.** `build_v2()` keeps every text colour at 4.5:1 or more on the panels' surfaces and on
  the accents, in every mood and with any accent somebody picks (`reach()` in `atom/palette.py`).
- **Never bind to `Bus.state`.** Listen to `Bus.message` and cache locally.
- **Zero Core ↔ Optional coupling.** Optional modules live strictly under `modules/<id>/`; hardware-specific Room light drivers stay outside the repository in user-local services configured via `~/.config/atom-plasma/room.json`.
- **Components declare inputs as `required property`** (except dynamically `Loader.source`-instantiated overlays) and pass `python3 -m unittest tests/test_qmllint.py` cleanly.
