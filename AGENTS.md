# Atom Desktop — Agent Guide

> Read this before making architectural or code changes. For full internals see [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md); for build/test workflow see [CONTRIBUTING.md](CONTRIBUTING.md).
>
> **The taskbar:** Atom's bars are its own panel container (`com.viviatech.bar`, `qml/AtomBar/`, `atom/bar.py`) with bar styles as plugins, changed on the Customize page; Panel Colorizer is no longer used. Plan [docs/taskbar/README.md](docs/taskbar/README.md), progress and handoff [docs/taskbar/LEDGER.md](docs/taskbar/LEDGER.md), Plasma facts [docs/taskbar/PLASMA.md](docs/taskbar/PLASMA.md). Touching the bar, `atom/bar.py`, `atom/panel.py` or the bar widgets? Read them first.

## 1. What This Project Is

**Atom Desktop** (Atom for short) by [ViVia Technologies](https://viviatechnologies.com/atom/) ([`ViviaTech/atom-desktop`](https://github.com/ViviaTech/atom-desktop) / `~/.config/plasma-rice`) is **a desktop shell built on KDE Plasma**. It started as a KDE Plasma 6 rice called Atom Plasma; the internal names from that time stay for compatibility (see Naming).

- **Not a rice / dotfile pack:** Atom replaces nearly every user-facing Plasma surface (bar/islands, morphing sheets, launcher, finder/KRunner, window switcher, tray, notifications, control center, calendar, clipboard, power/splash/logout, and System Settings) with first-party QML, Python, C++, C, and GLSL components, plus its own release/channel/rollback updater.
- **Not a fork of KDE or KWin:** **Atom is a non-invasive layer on top of KWin (Wayland) and KDE Frameworks 6.** KWin, Qt 6, KF6 (Kirigami, KCMUtils, KIO, TaskManager, Runner, Solid, PowerDevil, NetworkManager/BlueZ/KScreen backends) are the stable chassis; Atom owns the desktop UX, adaptive theming engine, settings host, and module ecosystem.
- **Not a desktop environment, distro or fork (yet):** KWin, the session and login manager, KDE Frameworks, the KDE apps and plasmashell (which hosts Atom's bar widgets) are KDE's. Describe Atom as "a desktop shell built on KDE Plasma".
- **Naming:** user-facing text says "Atom Desktop", or "Atom" where that's clear; never "Atom Plasma" (it puts KDE's product name in ours and reads like an official KDE edition) or "rice". Internal ids stay as they are, because installs and the updater depend on them: `~/.config/plasma-rice`, `rice.py` (the `atom` command is the public face), `~/.config/atom-plasma/`, `~/.local/state/rice/`, `atom-plasma-*` units, `qml/Rice`, `com.viviatech.rice`, `X-AtomPlasma` markers, and the root-installed boot/login files (renaming those would force a sudo reinstall).
- **Hard platform rule:** Build exclusively on public, stable APIs (Qt 6, KF6, KWin scripts/effects, Wayland protocols, config files). Never patch Plasma applications or import their private QML. Discover KDE parts at runtime via metadata rather than hardcoding lists that a Plasma release can rename.
- **Atom draws, KDE runs:** Atom owns every look: the bar's container and styles, the shell's surfaces, the launcher, materials, themes, the settings skin. KDE owns the work underneath: KWin, plasmashell as the host (panel windows, widgets, wallpaper, desktop), KF6, the KCM backends, the session. Plasma is reached only through named adapters (`atom/panel.py`, `PanelView` via `qml/AtomBar/PanelBridge.qml`, the KWin plugins), and `tests/test_boundaries.py` holds that line: Atom's looks (`qml/AtomBar/styles/`, `qml/Atom/materials/`, `qml/Rice/selectors/`, the Customize page but for the one file that reads KDE's widgets' settings) never import Plasma or touch `Plasmoid`, `PanelView` or plasmashell scripting; they read what the bar or `Atom.Shell` hands them. The bar is the edge strip, on purpose: Plasma's panel window takes input across its whole strip, so the gaps between islands belong to the bar. More room for apps means the drawer (auto-hide) style; shapes beyond the strip are drawn on Atom's own surfaces (the sheet, overlays like Clawd's roof). Only Plasma itself changing (dropping or breaking its panel window or widget host) would be a reason to leave it.

---

## 2. Three-Tier Architecture (Target Model)

All new work and upcoming refactors organize the repository into three clear tiers:

### Tier 1 — Atom Core (Always-On Shell & Platform)
The irreducible shell layer shared by every Atom install:
- **Design System (`qml/Rice/`):** Design tokens (`atom/tokens.py` → generated `Tokens.qml`), per-screen `RicePalette`, shared controls, motion/colour helpers (`Motion.js`, `Color.js`), and generic runtime utilities (`WatchedJson`, `PortalHost`, `RiceShell`, `BarFit`), `Region.js` (every date, time and temperature people read goes through it: the region's format, the desktop's language), and `Selector`, the one focus highlight every keyboard/pad-walked page uses (never a page's own sliding ring; how it moves is a swappable style: `qml/Rice/selectors/README.md`). *Must remain free of module-specific widgets or business logic.*
- **Desktop Shell (`qml/Atom/`, `qml/AtomBar/`, `pkg/atom-native/`, core `plasmoids/`, `kwin/`, `lnf/`):** `Atom.Shell` switchboard, the bars (`com.viviatech.bar` container, bar styles), the Customize page (`qml/Atom/customize/`), `Atom.Native` C++ plugin (`BlurBehind`, `InputMask`, `Bus`, `FileWatch`, `Tray`, `KRunner`, `WindowRest`, `LiveGlass`), the KWin effect `atom_glass` (`pkg/atom-glass/`: live Liquid Glass (the shell's glass and Liquid glass app windows) and the windows' material underlay, its shaders generated from `qml/Atom/liquid_glass.frag` and the material plugins in `qml/Atom/materials/`, or compiled at runtime for materials people add: `atom material add`), morphing `SheetWindow` + the surfaces' materials (`Material`, `LiquidGlass`; per screen and part, `atom/materials.py`) in the bar styles, `Backdrop`, `Glass`, Launcher (`com.viviatech.launcher`, styles, `ThemeStudio`, `Atom Manager`), Finder (`org.kde.krunner`), Glimpse top-edge switcher, Status/Control Center/Tray/Notifications/Toasts/Calendar/Clipboard, Power overlay, Desk clock/weather/media, Splash/Logout.
- **Adaptive Theme Engine & Display Reconciler (`atom/`, `bin/displayd.py`):** Wallpaper-driven OKLab palette v2, per-screen palettes, cross-app/terminal/editor theming, EDID monitor identity & arrangement check/fix, CSS-reference-pixel UI sizing, saved looks.
- **System Settings Host (`pkg/atom-settings/`, `qml/AtomSettings/`):** Standalone C++20/Qt6/KF6 app hosting KDE QML KCMs via `KQuickConfigModuleLoader`, runtime discovery, Atom glass skin (`UrlInterceptor` + Union CSS + per-process color scheme), explicit Apply flow, custom `DisplayPage`, and Atom pages.
- **Lifecycle & Module Runtime (`atom/modules.py`, `atom/updater.py`, `atom/doctor.py`, `atom/install.py`, `atom/first.py`, `atom/place.py`, `atom/changes.py`, `atom/uninstall.py`, `atom/builds.py`, `atom/migrate.py`):** Release channels, backup/rollback updater, diagnostics, the install up to a finished desktop and the way back out of it (what Atom changes outside its own folders is on record in `atom/changes.py`: write there through it), rebuilds after a system update, migrations, and the unified module host/contract.

### Tier 2 — Native Modules (`tier: "native"`)
First-party **core desktop capabilities** that belong to Atom Desktop's identity, ship in-tree, and auto-enable when the machine has the required hardware or dependency. Because they are native capabilities, **their implementation may remain woven into the core repo layout** (`atom/`, `bin/`, `qml/Atom/`, `qml/AtomSettings/`, `pkg/`, `plasmoids/`, `systemd/`), while registering through the unified module registry (`tier: "native"`, `auto | on | off`, capability probes, units, and settings):
- **`gamekeeper`** (Game Keeper; was `gamepad`, still read from settings) — the games package: couch/TV controller desktop navigation (`bin/pad.py`, `atom-plasma-pad.service`), Wayland input method (`pkg/atom-pad-im`), on-screen keyboard (`Keyboard.qml`), `Atom.Native` Gamepad integration; signing in with a controller on Plasma's login screen (`bin/login-pad.py`, `qml/AtomLogin/`: a root-owned copy runs there as the login screen's user, installed only by `bin/boot.py login-keyboard`; what it shares with `bin/pad.py` is in `atom/pads.py`, which stays free of the rest of Atom; nothing of it may ever keep the login screen from coming up or from taking a real keyboard: `tools/nested/test-login-pad.sh`); Steam game tuning (`atom/gamekeeper/`, `bin/gamekeeper` for Steam launch options, `atom-plasma-gamekeeper.timer` + `-steam.path`: Proton builds, shader caches, per-game profiles, session logs); the game menu (`qml/Atom/GameMenu.qml`: Guide held in a game or Meta+Esc via `bin/gamemenu.sh`; centered over the dimmed game; the pad daemon's `menu` mode takes the controller from the game while it is open) and its side panel (`modules/gamekeeper/Panel.qml`, from the Control Center), both fed by `gamekeeper menu|panel --json`; its Settings page (Settings › Atom › Game Keeper). Each unit needs its own capability (`unit_needs`: the controller `uinput`, the tuning `steam`). Defaults suit anyone; what is specific to a setup (DW-Proton updates, the NVIDIA cache environment) is opt-in, and launch options change only for games handed over (`gamekeeper adopt`). A game launch never depends on any of it: when something of the tuning can't be read or loaded, `gamekeeper run` starts the game as it was given.
- **`tv_focus`** (`tv-focus`) — Single-TV display switch with EDID layout + window snapshot/restore (`bin/tv-focus.py`, `atom/js/tv-focus-*.js`, `displayd` disconnect recovery).
- **`tiling`** — Per-screen auto-tiling via Krohnkite (`atom/tiling.py`, `bin/tiling.sh`, `com.viviatech.tiling`, `Meta+Alt+T`).
- **`battery_saver`** — Laptop battery refresh-rate saver (`bin/battery-saver.py`, UPower sync; never touches Wi-Fi/BT radios).
- **`keyboard_lights`** — Keyboard RGB synced to screen accents (`bin/rgb.py`, `asusd` / Razer hidraw, DPMS sleep watch).
- **`depth`** — The desktop's depth effect, opt-in (`default_enabled: False`): the wallpaper's foreground in front of what stands on it (`atom/depth.py`, `bin/depth.py` with its own venv and a downloaded model; `qml/Atom/desk/WidgetView.qml` cuts it out by the mask; Theme › Desktop).
- **`boot_theme` / `login_theme`** — Bootloader, splash, and login screen theming (`atom/boot.py`, `bin/boot.py`, Limine, Plymouth, Plasma Login Manager).
- **`room`** — Generic Smart Room / Lighting **connector & UI shell** (`qml/Atom/RoomLight.qml`, `modules/room/`, Control Center room row). **Hard driver rule:** Atom ships ONLY the generic Room connector protocol/UI and stays hidden when no driver answers; **individual lamp/light hardware drivers are optional user-local plugins/services and MUST NEVER be shipped or pushed to this repository.**

### Tier 3 — Optional / Extension Modules (`tier: "optional"` + User Drop-Ins)
Personal, AI, voice, or distro-specific integrations outside the core desktop shell identity. **Unlike Native Modules, Optional Modules MUST NOT be woven into Core.** Built-in optional modules live self-contained under `modules/<id>/`; what people add is kept in `~/.config/atom-plasma/addons/` ([docs/ADDONS.md](docs/ADDONS.md)):
- **`claude`** — Claude Code hooks, Clawd mascot (bar/roof/desk/popup), usage rings (`modules/claude/`).
- **`gemini`** — Gemini / Antigravity / T3 Code usage meter and gravity waves (`modules/gemini/`).
- **`voice`** — Local-speech + LLM desktop voice assistant (`modules/voice/`).
- **`update_check`** — Arch/CachyOS + CVE update advisor (`modules/update-check/`).
- **Added add-ons & user room drivers** — what people add themselves, and local Room lighting drivers outside the repo.

**Hard boundary:** Atom Core MUST NEVER hardcode, import, or branch on optional module IDs, and MUST NEVER ship personal lamp/light hardware drivers. Optional modules integrate strictly through the add-on format (`addon.json`: what they bring, their options, units and hooks; `Atom.Prefs`, `Bus`, `PortalHost`).

---

## 3. Going-Forward Rules (Active Immediately)

Follow these rules on **every** change:

1. **Stop deepening Core ↔ Module coupling.**
   - Do **not** add new optional-module QML to `qml/Rice/` or `qml/Atom/`.
   - Do **not** add new optional-module Python to `atom/`.
   - Do **not** name an optional module anywhere in Core, in code or in a comment: `tests/test_modules.py` reads everything that ships. What Core needs to know of one goes in its `addon.json` ([docs/ADDONS.md](docs/ADDONS.md), [modules/README.md](modules/README.md)).
   - A new kind of thing people can bring = an entry in `atom/addons/kinds.py`, what shows it, and an example in `docs/examples/`. Atom's own are add-ons too: nothing of theirs is listed anywhere else.
2. **Design new capabilities against the module contract.**
   - New native desktop features (like `tv-focus` or future hardware/workflow modules) should expose a clean capability check, toggleable `auto | on | off` state, units/hooks, and declarative config rather than scattering one-off checks across Core.
3. **Keep `qml/Rice/` purely design-system & generic primitives.**
   - Tokens live in `atom/tokens.py` (which generates `qml/Rice/Tokens.qml` on every `rice.py` run — never edit `Tokens.qml` by hand).
4. **Preserve backwards compatibility during refactors.**
   - Existing user settings (`~/.config/atom-plasma/settings.json`), state (`~/.local/state/rice/`), caches (`~/.cache/rice/`), and CLI entrypoints (`rice.py`) must remain compatible or migrate cleanly through `atom/migrate.py`.
5. **Preserve product invariants.**
   - **Controller-first UX:** Every shell surface, launcher page, and settings page stays navigable by D-pad/gamepad with visible focus and input-mode hints.
   - **Everything says its name:** whatever can be pressed has `Accessible.role`, `name` and `onPressAction`, and what moves the focus tells `Atom.Reader` (`tools/nested/test-reader.sh` checks it as a screen reader would).
   - **Calm, uniform visual language:** Modern minimal sci-fi, wallpaper-driven palette roles (no hardcoded accent colours), critically damped springs, no ruled-line clutter.
   - **Connectivity safety:** Battery/power features must never enable Wi-Fi power save, PCIe ASPM/runtime PM on network cards, or rfkill/BT tricks.
6. **Check [TODO.md](TODO.md) before changing code.**
   - If a parked item touches the same code, prepare for it where that's cheap, or say first that the item should come before the change.

---

## 4. Where the Refactoring Stands

The move to the three tiers is done: one add-on format (`atom/addons/`) behind one registry (`atom/modules.py`), Claude, Gemini and the update check in `modules/`, `room` as a driver-free connector, the `atom` CLI (`rice.py` stays as its compatible entry point), and Atom's own bar container ([docs/taskbar/](docs/taskbar/README.md)). What's left is in [TODO.md](TODO.md)'s batches.

- **Where a setting goes:** the Customize page has what you see of the desktop. Everything else is in Atom Settings: a module's on its own page there (`"look": true` in its `addon.json` says which is which).

---

## 5. Engineering & Verification Quick Reference

- **Never poll when you can watch:** Use `WatchedJson` (`Atom.Native` `FileWatch`), D-Bus, or KWin signals; hidden bars (`Shell.barShown(screen) === false`) must do no work; no looping animations in panel widgets.
- **A window is not free:** each shell window is a render thread (~13 MB of RAM) plus its buffers. Map it only where it can be used (`Shell.near(screen)`, or only while it has something to show) and release it while hidden (`WindowRest`). Process-wide memory settings for plasmashell live in `pkg/atom-native/src/lean.cpp`; apps started from the shell inherit its environment, so anything passed in that way is removed there once read. Measure with `tools/memory.py` (PSS + swap, never VmRSS).
- **No process per read:** Read local files via `XMLHttpRequest`; invoke commands via `RiceShell` only for actions.
- **QML conventions:** Declare inputs as `required property`; qualify identifiers (`root.x`, `stage.pal`) in all new code; never bind to `Bus.state` (listen to `Bus.message` instead); use `Tokens.ms(...)` and `RicePalette` rather than hardcoded values.
- **Never lose what the user chose:** a setting is declared once, in `atom/options/table.py` (or a module's or material's manifest), read with `options.get(name, screen)` (QML: `Prefs.get(name, pal)`) and changed with `options.change({name: value}, screens)` (other languages: `atom set`, or `atom settings patch` with a JSON object); that checks it, keeps the way back and shows it. No default, check or list of values anywhere else. `util.edit_settings()` is the locked read-change-save underneath, and refuses to write over a file that can't be read. Saved looks, colours and lighting go through `util.save_choices()`. Atom's own notes load with `util.load_own()`. Anything that changes the system for a while (TV focus, the battery saver) saves the way back first.
- **Python conventions:** Use `util.run([...])` (no `shell=True`), atomic writes via `util.write_if_changed` / `util.save_json` / `util.make` (a file another program writes), and `util.log` / `util.warn`.
- **Releases: alpha only, for now** (2026-12-19): every release is `X.Y.Z-alpha.N`; beta and stable stay empty until Atom is polished (`atom/version.py` `OPEN`; `rice.py release` refuses a closed channel). A pushed tag is never moved or deleted: fix forward with the next alpha.
- **Native builds:**
  - `pkg/atom-native/build.sh` (`Atom.Native` QML C++ plugin)
  - `pkg/atom-settings/build.sh` (`atom-settings` standalone C++20/Qt6/KF6 app)
  - `pkg/atom-pad-im/build.sh` (or `rice.py install`, which rebuilds when newer)
- **Tests (run before committing):**
  - Full Python + golden + QML lint + offscreen suite: `python3 -m unittest discover -s tests` (`tools/suite.sh`: the same,
    side by side, in half a minute)
  - The same as CI sees it (a Plasma session lends the shell `QML_XHR_ALLOW_FILE_*` and screens; CI has neither):
    `env -u QML_XHR_ALLOW_FILE_READ -u QML_XHR_ALLOW_FILE_WRITE -u WAYLAND_DISPLAY python3 -m unittest discover -s tests`.
    A test's `qml6` that reads files over XHR sets `QML_XHR_ALLOW_FILE_READ=1` in its own env; a CLI's `--json`
    is parsed from stdout alone (warnings go to stderr).
  - QML lint only (uses Qt 6 `/usr/lib/qt6/bin/qmllint`): `python3 -m unittest tests/test_qmllint.py`
  - C++ lint (clang-tidy and clazy; build the part first): `tools/lint-cpp.sh [atom-glass ...]`
  - Nested KWin + plasmashell shell tests (always test UI changes nested before live): `tools/nested/test-*.sh`
  - Atom Settings 57-KCM conformance test: `tools/nested/test-settings-conformance.sh`
  - System health check: `./rice.py doctor`
