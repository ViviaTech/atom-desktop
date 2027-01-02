# Atom Desktop

**A desktop shell built on KDE Plasma**, by [ViVia Technologies](https://viviatechnologies.com/atom/) ([GitHub](https://github.com/ViviaTech/atom-desktop)).

Atom replaces everything you touch on a KDE Plasma desktop, from the bar and launcher to notifications and System Settings, and themes all of it from each screen's wallpaper. KWin and KDE Frameworks stay underneath, untouched: Atom is a layer on their public APIs, never a fork or a patch. Its surfaces (bar islands, morphing sheets, launcher, finder, window switcher, tray, notifications, Control Center, calendar, clipboard, power, splash and logout, and System Settings) are first-party QML, Python, C++, C and GLSL, driven by a per-screen adaptive wallpaper engine. It's built to hold up on whatever is plugged in: one laptop panel, seven monitors, a portrait 4K next to an 8K and an 800×800 panel.

## Showcase

![Desktop with Liquid Glass islands, desk clock, Clawd, and Gemini](docs/showcase/desktop.jpg)

| Atom's Launcher · Liquid glass | Morphing Control Center · Satin islands |
| :---: | :---: |
| ![Atom Launcher](docs/showcase/launcher.jpg) | ![Control Center Sheet](docs/showcase/control-center.jpg) |

| Morphing Calendar · Liquid glass | Customize: the desktop in its layers |
| :---: | :---: |
| ![Morphing Liquid Glass Calendar](docs/showcase/popup.jpg) | ![The Customize page: the panels, launcher, windows, taskbar, desktop and wallpaper lifted apart](docs/showcase/customize.jpg) |

| Customize: the taskbar, every part of it | Customize: a whole look at once |
| :---: | :---: |
| ![The Customize page at the taskbar](docs/showcase/customize-taskbar.jpg) | ![The Customize page at the whole look](docs/showcase/customize-look.jpg) |

---

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/ViviaTech/atom-desktop/main/install.sh | sh
```

It takes the newest release on your channel and checks its signature before anything in it runs, checks the system (KDE Plasma on Wayland, a Plasma version this release supports), installs what's missing (one password prompt; AUR packages build in a terminal you can watch), puts every piece in place and turns the desktop you're in into Atom's: its taskbar on every screen (KDE's own panel makes way, one you changed stays unless you say otherwise), its launcher, notifications and shortcuts, and the colours of the wallpaper you have. It asks one thing, whose weather and holidays to show, with your time zone's city and your country as the answer (Enter takes it; Atom Settings › Weather & calendar changes it any time). If it stops halfway, it says why; run it again and it goes on from there. At the end it names what waits for your next login, and the optional parts that need your password (the login screen, the boot splash). It starts you on the Alpha channel (`ATOM_CHANNEL=beta` or `stable` before `sh` picks another).

**Updates** come through Atom Manager (the gear at the launcher's bottom right). Releases are stable (`1.2.0`, fixes `1.2.1`), beta (`1.3.0-beta.1`) or alpha (`1.3.0-alpha.4`); a channel takes its own and every steadier one. **For now Atom is alpha-only:** it changes daily (refactors, fixes and polish land every day), so every release is an alpha and Beta and Stable stay empty until it's polished. Releases are signed, and your copy only takes the ones signed with the key it already has. An update keeps your build as a backup branch, installs what the new version needs, rebuilds what's compiled, restarts the shell, and goes back by itself, settings and desktop layout included, if the desktop doesn't come back (for 30 days, "Go back…" in Atom Manager does the same by hand). A build with changes of your own asks first. A clone on any branch but `atom-release` is a developer copy: the updater reports releases but never touches it (`atom help update` has the commands).

**Uninstall:** `atom uninstall` puts back what was there before Atom: KDE's panel, its settings, shortcuts and window effects, KRunner. It says what it will do and asks first (`--dry-run` lists every change and makes none). What you changed yourself since then stays, and it names it; wallpapers and pictures are never touched. Your Atom settings and saved looks stay for another time unless you say `--purge`. What only your password can undo (the login screen, the boot splash and menu, packages) it lists as commands to paste.

By hand (developers): clone anywhere, then `./rice.py install --dry-run`, `./rice.py install`, `./rice.py first-run` (the taskbar, the colours, the keys), relog, `./rice.py doctor`. `install` is safe to re-run and never overwrites files it didn't create; a step that fails is named and makes it exit with an error; anything needing root is printed for you to run.

**Distros:** on Arch and its family (CachyOS, EndeavourOS, Manjaro) everything is installed for you. On Fedora and openSUSE Tumbleweed the installer shows the exact commands to paste, with that distro's package names, and goes on when you run it again; Klassy, Darkly and the better blur aren't packaged there, and Atom works without them. Debian and Ubuntu are ready the same way, but don't have Plasma 6.8 yet (December 2026): the installer says so before it changes anything. KDE neon has the Plasma but not all the libraries. Atom is made and tried on Arch, so elsewhere [say what didn't work](https://github.com/ViviaTech/atom-desktop/issues).

**Needs:** Plasma 6.8 on Wayland, Python 3 with Pillow, numpy, dbus-python and PyGObject, plus ImageMagick, git and OpenSSH (it checks the releases' signatures); to build the shell's native parts, CMake, Ninja, extra-cmake-modules, vulkan-headers, a C++20 compiler (C++23 for the KWin effect, `pkg/atom-glass`), `qt6-declarative`, `libdbusmenu-lxqt`, `libpipewire` and `libplasma` (with their headers, where a distro packs those apart: `atom/data/requirements.json` has every distro's names). Optional: Darkly, Klassy, KWin better-blur-dx, Krohnkite (tiling), Claude Code and `jq` (Clawd & Claude usage module), Gemini CLI / T3 Code (Gemini usage & gravity waves module), `python-icalendar` and `python-recurring-ical-events` (Google Calendar), Limine and Plymouth (boot theming), Plasma Login Manager (login screen). *(Pre-compiled `.qsb` GPU shaders ship in the repo; `qt6-shadertools` is only needed if editing `.frag` sources.)*

---

## Customize

`atom customize` lifts your desktop off the screen and takes it apart in its layers, live: the wallpaper, the desktop, the taskbar, your
windows, the launcher, the panels. Press one and it stands beside a sheet with everything there is to set of it. What's on it opens a step
further in, down to one widget on the taskbar, and is moved by hand in the picture: along the taskbar, off it, in from the shelf of
everything there is, or to a spot on the desktop. KDE's own widgets have their settings there, drawn like the rest.

So does what KDE had a window of its own for: the fonts, the sounds and which moments make one, the pointer, the windows' frames and buttons, how
things move, night light, the files on the desktop, which apps follow the wallpaper, a look for the day and one for the night.

Typing finds anything on it, by the word you'd use. Every change shows at once; any one of them can be taken back alone. What you choose is for
the screen in the picture or for all of them, and another screen can be shown there. The mouse, the keys and a controller do all of it.

## Surfaces & Materials

Every screen has five places, each wearing a material of its own: the **taskbar**, the **launcher** (and the power page),
the **panels** (the sheets that grow out of the bar), the **windows** (apps, Atom Settings, notifications, the game menu)
and the **on-screen keyboard**. They're chosen on the Customize page, each beside the real thing, which wears it at once, for this
screen or every one, with the rest of it below (its colour and how much of it, the frost, the brightness, text kept readable).
A material with its options can be kept under a name, a **mix**, and worn on any place of any screen. Saved looks keep them.

| Material | Key | Description |
| :--- | :--- | :--- |
| **Solid** | `solid` | Clean architectural obsidian or sunlit alabaster tonal gradient matched to your screen's palette. Nothing behind ever shows. |
| **Satin** | `satin` | Bead-blasted anodized solid with a soft directional top sheen and fine tactile micro-grain (opaque, zero blur cost). |
| **Aurora** | `aurora` | Velvety multi-lobe ambient silk mesh woven smoothly from your wallpaper's `primary`, `secondary`, and `tertiary` accents (opaque, dithered: zero 8-bit banding). |
| **Sanded glass** | `matte` | A live blur of whatever sits behind, under a fine frosted grain. |
| **Blur** | `clear` | A pure live blur of whatever sits behind, open windows included. |
| **Liquid glass** | `liquid` | Clear lenses and frosted cards (`Atom.LiquidGlass`, a native port of [Liquid Glass UI](https://github.com/bilalgursen/liquid-glass)'s material): what is behind them (windows included: KWin draws it through Atom's own effect, `pkg/atom-glass`) bends, blurs and splits into colour toward the rims. Without the effect the glass reads the wallpaper. |
| **Clear** | `none` | True transparency: whatever lies behind shows straight through. |

Every surface shows its own cut of one screen-sized field (each material a small shader in
`qml/Atom/materials/`; [add more, or make your own](#make-it-yours)), so islands,
launcher and windows on a screen line up. Text stays readable on all of them: Atom adds just the shade it takes. Windows: KWin's `atom_glass` effect draws the screen's material under
translucent app windows (and see-through titlebars), so a see-through terminal or browser stays readable on a TV.
Blur leaves windows as they are; with Liquid glass each see-through window wears a liquid glass pane of its own
(Liquid Glass UI's glass for dialogs and popups, same values), frosted and bent towards the centre at its rim, over
what really lies behind it.

```sh
atom material                                         what each screen wears
atom material [--screen NAME|all] [PLACE] MATERIAL    atom material taskbar "liquid glass" (no place: everywhere)
atom material mix save NAME PLACE | wear ID PLACE | remove ID
```

---

## Screens

- **Every screen gets all of Atom.** When screens are plugged in, unplugged, moved or rescaled, `atom-plasma-displayd` (a user unit that sleeps until KWin or udev reports a change) runs the reconciler. It gives a new screen the main screen's wallpaper, a desk clock, a bar and floating windows.
- **One set of islands, on the screen you're on.** Every screen has a bar, but the islands show on one at a time: the screen the pointer rests on, unless a fullscreen window (a game, a movie) covers it; then the free screen with the most pixels, the nearest on a tie (none at all when every screen is fullscreen). They follow the pointer at once, with a quick fade (`kwin/rice_islands`, a KWin script; hidden bars keep their place, so no window ever resizes). The islands are notches on the screen's bottom edge, rounded only at the top; the launcher jewel and the clock sit flush in the screen's corners. Five of them: the launcher, your Glimpse pins, the meters (enabled AI usage modules + CPU/RAM/GPU rings), the status island (tray apps, system state, tiling, power) and the clock.
- **The bar docks under a window.** When a window is maximized or touches the bar, the islands fuse smoothly over 260 ms into one full-width docked bar that meets the window's edge: gaps fill with the docked floor, corners straighten, and optical glass layers fade gracefully into the floor. When the window lets go, the islands separate again.
- **Bars fit their screen.** When a bar needs more room than its screen has (e.g. moving from a desk monitor to the laptop panel), pinned apps that don't fit fold into a folder tile that opens them in a popup, and come back as soon as there's room.
- **Monitors are known by their EDID** (maker, model, serial), not by connector. A monitor keeps its colours, size and place in your themes when it moves to another port (`atom displays`).
- **Odd arrangements get flagged.** Overlapping or disconnected monitors are flagged with a notification and a one-click fix (Customize, *Screens*).
- **UI size is standardised.** Each screen gets the size that looks the same from where you sit (calculated from pixel density and viewing distance), larger with the system's text size. The taskbar, the app drawer and the launcher have sizes of their own on the Customize page (what suits each screen, or one size everywhere).

---

## Architecture: Core and modules

Atom is organized into three explicit tiers behind one unified registry (`atom/modules.py`):

1. **Atom Core (Tier 1)** — Always-on desktop shell, pure design system (`qml/Rice/`), morphing sheets & GPU glass shaders (`qml/Atom/`, `pkg/atom-native/`), adaptive OKLab theme engine & EDID display reconciler (`atom/`, `bin/displayd.py`), standalone System Settings host (`pkg/atom-settings/`, `qml/AtomSettings/`), and release/rollback updater (`atom/updater.py`).
2. **Native Modules (Tier 2)** — First-party desktop capabilities woven into Core and managed in **Settings → Atom → Features** (`auto | on | off`): `tiling`, `keyboard_lights`, `battery_saver`, `boot_theme`, `login_theme`, `gamekeeper`, `tv_focus`, `depth`, and `room` (a device-agnostic Smart Room Lighting connector driven by user-local drivers in `~/.config/atom-plasma/room.json`).
3. **Optional & Drop-In Modules (Tier 3)** — Self-contained integrations under `modules/<id>/` (`claude`, `gemini`, `voice`, `update_check`) plus the add-ons you add yourself, managed in **Settings → Atom → Features** or with `atom modules`. Atom Core never names one.

Underneath, the rest is KDE's: KWin (the compositor), the session and login manager, KDE Frameworks, the KDE apps, and plasmashell, whose panels hold Atom's bars.

---

## Optional Modules (Claude, Gemini, Voice, Update Check & Custom Extensions)

Optional AI, voice, and distro integrations live self-contained under `modules/<id>/` and are managed in **Settings → Atom → Features** or via `atom modules`, each with a page of its own there; what you see of them is chosen in **Theme → Modules**. Turn any module on/off independently without affecting Core.

### Make it yours

Everything you see is made of things anybody can make: clock faces, materials, taskbar styles, widgets, buttons, focus rings, switches, characters on the desktop's clock. Atom's own are the same files as yours.

```
atom addon add ~/Downloads/tides.zip        # a folder, a .zip or a link (a GitHub page too)
atom addon new face marta.tides             # a working example to start your own from
```

Before anything is added you're told what it is, whether it works and what it can do on your computer; it asks again if its files ever change, one that crashes the desktop is switched off by itself, and removing one takes everything of it away. Making one: [docs/ADDONS.md](docs/ADDONS.md).

### Claude + Clawd (`modules/claude/`)
The meters island (and the clock on one screen's desktop, or the widget you choose) hosts **Clawd**, Claude Code's pixel-art creature, alongside Claude's double usage ring and session reset timer. Clawd reflects what Claude Code is doing in real time (typing, thinking, running commands, reading, web search, delegating to subagents, compacting), tires as usage fills, and enjoys thirty seasonal/weather-aware hobbies off duty. On the bar, Clawd hops dynamically between the meters island roof (when space above is clear), inside the island (when occluded by a window), and inside the usage popup when open.

Clawd reads activity from Claude Code hooks (`atom install` wires `~/.claude/settings.json` through `modules/claude/setup.py`) and usage limits from `modules/claude/bin/claude-statusline.sh` + the 5-minute `atom-plasma-claude-usage` timer (`modules/claude/bin/claude-usage.py`). Toggle roof mascot and desk clock mascot individually in **Theme → Modules**, the 80% / 95% alerts on its page in **Settings → Atom**.

### Gemini (`modules/gemini/`)
A minimalist Gemini-inspired usage widget sitting right alongside Claude on the meters island (or completely standalone if you don't use Claude):
- **Gemini 4-point star + horizon usage meter** showing your remaining quota and reset countdown (with a full per-model / Flash / Pro quota breakdown popup).
- **Selectable star palette:** switch live between **Gemini gradient** (iridescent violet→blue→cyan) and **4-colour star** (classic Google/Gemini four-point hues).
- **Antigravity gravity waves:** soft organic radial gravitational ripples emit around the star whenever Gemini / Antigravity is actively working — driven event-by-event via Gemini CLI hooks (`modules/gemini/bin/gemini-hook.sh`) and live T3 Code session activity (`modules/gemini/bin/t3-activity.py` watching T3 Code's SQLite WAL via `FileWatch`, 0% idle polling).

### Update Check (`modules/update-check/`)
Daily Arch/CachyOS + CVE update advisor (`modules/update-check/bin/update-check.py` + `atom-plasma-update-check.timer`). Publishes structured update notices to `~/.cache/cachy-update.json` and renders them through the desk clock's generic notice overlay API (works standalone or coordinated with Clawd when both are enabled).

### Voice Agent (`modules/voice/`, off by default)
Call it by name from anywhere (a game, a film, across the room) and talk to your desktop. It answers out loud, keeps
listening a few seconds after each answer so a conversation needs the name only once, checks the system (desktop,
audio, GPU, network, disk, errors, updates), manages windows and monitors via KWin 6, opens apps and YouTube videos,
controls media/volume/brightness/keyboard RGB/room lights, looks at any screen, sets timers, searches the web, and
hands heavy coding/research jobs to T3 Code. Other audio ducks while you talk. `Meta+Alt+J` is push-to-talk.
- **Local speech, on the CPU** (the GPU stays the game's): PipeWire WebRTC echo-cancellation/AGC/noise-suppression
  (`atom-voice aec`), trained neural wake-word models (LiveKit for "hey Jarvis", or local ONNX training on
  openWakeWord embeddings for any custom name via `atom-voice train-wake` / `atom-voice enroll`), Silero VAD,
  Pipecat Smart Turn v3, NVIDIA Parakeet TDT 0.6B v3 offline ASR (25 European languages including EN/ES/PT with
  SentencePiece hotword biasing, ~0.35 s per utterance on CPU), a 3D-Speaker CAM++ voiceprint so follow-ups heed
  only your voice, and Kokoro or Supertonic 3 voices. Idle it runs
  only the wake word (~2–3% of one core); the speech models load on wake and unload after ten quiet minutes.
- **Brain:** a Claude Code session on Sonnet 5.5 (or Haiku 5.5), executing multi-step desktop, window, browser,
  media, and device tasks synchronously via first-party MCP tools (`window_control`, `open_app_or_url`,
  `youtube_search`, `desktop_input`, `device_control`, `desktop_action`, `look_at_screen`, `check_system`). Its
  voice rules are in `modules/voice/jarvis.md`; its personality in `~/.config/atom-plasma/voice/persona.md`. Or run
  it on the Anthropic API instead (Settings → Atom → Voice Agent → Runs on).
- **Big jobs in T3 Code** (when [T3 Code](https://t3.codes) is installed and open): code changes, fixes, builds and
  long research start as T3 Code threads you can watch and carry on there, each able to orchestrate other harnesses
  ("get Gemini and Claude to review this"). Off, or without T3 Code: hidden Claude Code subagents.
- **Needs** Claude Code, signed in (it runs on your plan), or for the API engine an API key:
  `modules/voice/bin/atom-voice key` (stored encrypted with `systemd-creds`). The first start builds its own Python
  environment and downloads ~1 GB of models (pinned by hash). `atom-voice status | ask "…" | say "…" | wake | stop |
  train-wake | enroll | aec | debug-mic` drive it from a terminal.

---

## The Taskbar

Atom's bar is a panel container of its own (`com.viviatech.bar`, `qml/AtomBar/`) inside Plasma's panel window, so
Plasma still gives it everything a panel has (edges, auto-hide, struts, every screen) and any Plasma widget fits on
it, while Atom draws the rest.

- **Islands, zones and a stash.** A bar is three zones (start, centre, end) of islands, each island a group of
  widgets; widgets you take off stay in the bar's stash with their settings, ready to come back.
- **Bar styles are plugins.** A style draws the islands and their states (free, docked, hovered); built in are
  `islands` (notches in the screen's edge), `bubbles`, `full` and `drawer` (slides away when a window needs the room),
  each with a few options. Yours is an [add-on](docs/ADDONS.md); what a style can say:
  [qml/AtomBar/styles/README.md](qml/AtomBar/styles/README.md).
- **Everything of it in one place.** Right-click a bar, **Edit Taskbar…** (or `atom bar edit`): the Customize page at that taskbar.
  Drag widgets and islands along it, off it, or in from the shelf below; each one's own settings open beside it, KDE's widgets' too;
  its style, material, corners, spacing, size, edge and when it hides are on the same sheet. Keys and a controller do all of it, and
  any change can be taken back.
- **Your own panels stay yours.** Atom never touches a KDE panel you made; Atom's widgets work on those too.
  `atom bar convert` turns one into an Atom bar if you want (a backup first; `--undo` brings it back). Bars from
  Atom before 2.0 (KDE's panel with Panel Colorizer) switch on their own.

```
atom bar                                     every bar: id, screen, edge, style, islands
atom bar edit [--screen NAME]                the Customize page at that taskbar
atom bar style [--screen NAME] NAME          a bar style, or the taskbar's material
atom bar option [--screen NAME] KEY=VALUE    the style's options (corner=round gap=wide)
atom bar copy [--screen NAME] [--to NAME]    that bar on every other screen, or on one
atom bar follow on|off                       the islands on the pointer's screen alone, or on every screen
atom bar layout [--bar ID] [default|FILE]    a bar's islands as a template, or laid out again from one
atom bar new [--screen NAME] [--edge EDGE]   a new Atom bar
atom bar convert [--bar ID] [--yes|--undo]   KDE's panel as an Atom bar (and back)
```

## The Shell

The bar's widgets are islands, and their panels all open on one morphing sheet per screen: it grows out of the island you clicked, glides smoothly to another island while you move along the bar, and folds back when it closes (`qml/Atom`; the shell keeps one sheet per screen, whatever bars it has).

- **Launcher** (*Atom's* & *Simplified*, opened via the jewel or `Meta`): minimizes the current screen's windows into their pins and opens under the top band. **Atom's** arranges your apps as orbital rings around a glass core (up/down turns a ring, left/right steps rings, wheel turns; drawn as waves or soft light), with your games on a shelf under the art of the one you're on; **Simplified** presents rows of tiles under a hero banner. Typing searches immediately. Its layers button (`Y` on a controller) opens the Customize page.
- **Finder** (KRunner replacement): `Alt+Space`, `Alt+F2`, Search key, or typing on the bare desktop opens search on a floating frosted plate over your windows (`Alt+Shift+F2` searches the clipboard).
- **Atom Manager** (bottom-right gear, `F1`, or controller `View`): version & channel updater, `atom doctor` health checks with fixes, credits, and machine diagnostics.
- **Power** (power button on the status island or launcher): a circular backdrop ripple (with curved optical meniscus in Liquid glass) spreads across every monitor and presents session actions.
- **Game controller & On-Screen Keyboard** (`bin/pad.py`, `atom-plasma-pad` service): full couch/TV desktop control: the left stick is the pointer and the D-pad goes from thing to thing, automatic pause while a game has focus, and a themed on-screen keyboard (`pkg/atom-pad-im` input method supporting full layouts & accents), on the lock screen too. Signing in after a restart with nothing but a controller: `bin/boot.py login-keyboard` (once, with your password) puts a keyboard for it on Plasma's login screen.
- **Atom Settings** (`pkg/atom-settings/`, `qml/AtomSettings/`): standalone C++20/Qt6/KF6 System Settings host that discovers and hosts KDE QML KCMs at runtime via `KQuickConfigModuleLoader`, applies Atom's glass skin (`UrlInterceptor` + generated Union CSS + per-process color scheme), provides explicit Apply/Discard semantics, a custom `DisplayPage`, and Atom's native module pages (`Features`, `Battery saver`, `Controller`).
- **Desktop widgets** (`atom desk`): the clock, the music, the weather, your agenda, the system's rings and what add-ons bring, each on a calm spot of the wallpaper or where you put it, with a shade or glass behind it where you like. The clock is small, or wears one of the lock screen's faces (`atom desk clock quiet|monument|still|orbit`): as wide as the screen and behind the scenery, grown, or in a ring of light. Clicks go through it to the desktop. KDE's widgets (sticky notes, a calculator, a picture frame) stand beside them, and Customize adds, moves and sets them the same way.
- **Lock screen** (`atom lockscreen monument|still|orbit|plasma`): the wallpaper with the time as part of it, behind what's near in the picture if you like. Three faces, and your own ([qml/AtomLock/README.md](qml/AtomLock/README.md)). The password prompt stays Plasma's own, and Atom's part is tried in Plasma's lock screen before it's switched on.
- **Status island, Notifications & Calendar**: replaces Plasma's system tray with stacked quiet icons, notification beads, a unified Control Center (Wi-Fi, Bluetooth, DND, night light, power profile, battery saver, per-app volume, per-screen brightness, media controls, and the optional user-configured Room connector), notification cards growing out of the status island (answer a message, pause or stop a copy, right there; the list keeps them all), your country's public holidays + Google Calendar (`bin/agenda.py`), and clipboard history on `Meta+V`.

---

## Native Modules (`Features`)

Each native module supports `auto` (on when the machine has what it needs), `on`, or `off`. Manage them in **Settings → Atom → Features** or with `atom modules mode <id> auto|on|off`, and check status with `atom doctor`:

| Module | What it provides | Auto-enables when |
| --- | --- | --- |
| `tiling` | Per-screen auto-tiling, bar toggle, `Meta+Alt+T` | Krohnkite installed |
| `keyboard_lights` | Keyboard RGB synced to screen accents | ASUS (`asusd`) or Razer keyboard |
| `battery_saver` | Laptop battery refresh-rate & power saver (never degrades Wi-Fi/BT) | Battery present |
| `boot_theme` | Boot menu & splash in the active theme | Limine + Plymouth |
| `login_theme` | Login screen synced to the active theme | Plasma Login Manager |
| `gamekeeper` | Game Keeper: couch/TV controller navigation + themed OSK; an in-game menu (Guide held / Meta+Esc) and a games panel; Steam games kept tuned (Proton builds, shader caches, per-game profiles; specific changes opt-in) | Writable `/dev/uinput` + `evdev`, or Steam (each part needs its own) |
| `tv_focus` | Single-TV display switch with EDID layout & window snapshot/restore | Always available |
| `depth` | The clock (or any desktop widget) behind what stands in front in the wallpaper | Never: turn it on (it downloads a model) |
| `room` | Generic Smart Room Lighting connector & UI shell | Local drivers in `~/.config/atom-plasma/room.json` |

---

## Commands

`atom install` links `~/.local/bin/atom` as the canonical CLI (`rice.py` remains 100% compatible as a shim):

```
atom | atom help COMMAND | atom help all                        the everyday commands, one explained, all of them
atom next|prev|random|<image> [--screen focused|all|<output>]   set wallpaper and re-theme from it
atom look save|load|delete <name>                               saved looks: everything the Customize page sets, on every screen
atom look wear [NAME]                                           the looks that come with Atom
atom customize [PLACE [PART...]] [--screen NAME]                everything there is to set of the desktop, on the desktop itself
atom undo [ID | --only ID | --list] | atom redo                 the last change of the look back, all of it (and that again)
atom theme show|set|reset ...                                   hand-picked colours & mood per screen
atom theme keep on|off [--screen S|all]                         they stay with the screen's next wallpaper (off)
atom material [--screen S|all] [PLACE] [MATERIAL]               what surfaces are made of: atom material taskbar blur
atom modules list [--tier native|optional|user|all]             inspect tiered modules
atom modules mode <id> auto|on|off | enable|disable|set ...     toggle & configure native or optional modules
atom launcher style simplified|atom | launcher size F           launcher style and scale
atom ui show|set ... | drawer size F                            taskbar and app drawer sizing
atom drawer [edge=top|left|... show=on|off look=pills|line ...] the open windows along an edge of the screens
atom icons [NAME]                                               the icon themes there are, or the one in use from now on
atom desk [add|remove NAME | catalog]                           what stands on this screen's desktop, KDE's widgets too, and what else can
atom desk move NAME auto|top left|... | desk size NAME X        where one stands and how big it is
atom desk clock [quiet|monument|still|orbit]                    the desktop's clock
atom desk music on|off | desk date|backing ...                  what the desk's clocks show
atom walls-index                                                index wallpapers (mood, hue, palette)
bin/pad.py status | mode auto|desktop|game                      game controller daemon (atom-plasma-pad.service)
bin/boot.py login-keyboard [--remove] [--dry-run]               sign in with a controller on the login screen (needs root)
atom welcome open                                               the first steps again: a few things to try
atom open [PANEL]                                               the Control Center, the calendar ... or an add-on's panel
atom keys [set KEY 'Meta+G' [--take] | clear KEY | reset KEY|--all | run KEY]    Atom's keys that work anywhere
atom tiling toggle|tile|float [--screen ...]                    auto-tiling per screen
atom displays [--fix]                                           monitors, arrangement, sizes
atom install | first-run | doctor                               every piece in place, the running desktop, verify
atom uninstall [--dry-run] [--purge]                            KDE's own desktop back, as it was before Atom
```

In a terminal they answer in words; with `--json`, or into a pipe, the ones with something to tell answer in JSON.

Shortcuts: `Meta` opens the launcher; `Meta+V` clipboard history; `Meta+S` Control Center; `Meta+N` notifications; `Meta+C` calendar; `Meta+Alt+N` / `B` next or previous wallpaper; `Meta+Alt+Shift+N` random wallpaper; `Meta+Shift+W` the Customize page; `Meta+Alt+T` auto-tiling toggle; `Meta+I` Atom Settings. A key you already use for something else stays yours; Atom Settings › Atom's keys lists them all as they are now, and changes them (`atom keys` does too).

---

## Layout of the repo

| Path | What |
| --- | --- |
| `bin/atom`, `rice.py` | Canonical `atom` CLI entrypoint (symlinked to `~/.local/bin/atom`) and backwards-compatible `rice.py` implementation |
| `atom/` | Python engine: add-ons (`addons/`), which of them are on (`modules.py`), every setting (`options/`), capabilities (`caps.py`), displays & reconciler, OKLab palettes, saved looks, KDE/KWin/apps theming, the bars (`bar.py`, `panel.py`), updater, install, doctor |
| `modules/` | Self-contained built-in Optional Modules (`claude/`, `gemini/`, `voice/`, `update-check/`), each an add-on with its `addon.json`, and `setup.py`, `plasmoid/`, `qml/`, `bin/`, `systemd/` where it needs them ([modules/README.md](modules/README.md)) |
| `bin/` | Core helper scripts for units, widgets, and shortcuts: `atom`, `displayd.py`, `rgb.py`, `pad.py`, `tv-focus.py`, `weather.py`, `agenda.py`, `wallhaven.py`, `battery-saver.py`, `settings-route` (KDE's `systemsettings`/`kcmshell6` calls -> Atom Settings) |
| `qml/Rice/` | Pure Design System & generic primitives (`import Rice`): generated `Tokens`, per-screen `RicePalette`, `WatchedJson`, `PortalHost`, `RiceShell`, `BarFit`, colour/motion helpers (`C`, `M`) |
| `qml/Atom/` | Desktop Shell (`import Atom`): switchboard (`Shell`), morphing sheets & the surfaces' materials (`Material`, `LiquidGlass`, in `Backdrop`, `Glass`), panels (`Control`, `Calendar`, `Clipboard`, `Room`, …), generic `RoomLight` connector, toasts, power overlay, on-screen keyboard |
| `qml/Atom/customize/` | Customize: the desktop taken apart in layers, live, with everything there is to set of it on sheets beside it |
| `qml/AtomBar/` | Atom's bar (`import AtomBar`): the panel container's QML (`Bar`, the island model, geometry), bar styles (`styles/<id>/`), what the Customize page moves on it (`edit.js`) |
| `qml/AtomSettings/` | Standalone System Settings UI, custom `DisplayPage`, Atom native module pages (`AtomFeaturesPage`, `AtomBatteryPage`, `AtomPadPage`), and Kirigami/Union skin components |
| `plasmoids/` | Core Plasma 6 widgets (`com.viviatech.{bar,launcher,glimpse,desk,clock,status,quick,sysstats,network,storage,session,tiling,button,shell}`; `bar` is the panel container, `button` any bar button: `atom/buttons.py`) |
| `lnf/` | Look-and-feel package (`com.viviatech.rice`): splash, and the layout a new profile starts with (Atom's bar) |
| `wallpapers/`, `qml/AtomLock/` | The lock screen: Atom's wallpaper plugin for Plasma's greeter, and the faces it and the desktop's clock show the time with ([qml/AtomLock/README.md](qml/AtomLock/README.md)) |
| `plasma-style/`, `kwin/`, `templates/`, `shell/` | Plasma Style generator, KWin effects & `rice_islands` script, config templates, shell rice |
| `systemd/` | Core & native module user units (display watcher, updater, keyboard RGB, pad daemon) |
| `pkg/` | Native builds (`atom-native` C++ QML plugin, `atom-glass` C++23 KWin effect for live glass, `atom-settings` C++20/Qt6/KF6 host, `atom-pad-im` Wayland IM) and optional PKGBUILDs |
| `docs/` | Architecture notes ([ARCHITECTURE.md](docs/ARCHITECTURE.md)) and showcase screenshots (`docs/showcase/`) |
| `tests/` | `python3 -m unittest discover -s tests` (golden outputs, 20+ display topologies, module boundary guards, material shaders, offscreen QML tests, `qmllint`) |
| `tools/nested/` | Isolated nested KWin + plasmashell test harness and Atom Settings 57-KCM conformance suite |

What you choose is in `~/.config/atom-plasma/settings.json`; `atom get` lists every setting there is and `atom set NAME VALUE` changes one (with undo). State lives in `~/.local/state/rice/` and caches in `~/.cache/rice/`.

## Contributing

How the parts fit together is in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md); setting up, testing changes safely, and conventions are in [CONTRIBUTING.md](CONTRIBUTING.md). Tests run on every push (`.github/workflows/tests.yml`).

## License

GPL-3.0-or-later (see `LICENSE`). The KWin effects in `kwin/` are adapted from KWin's own Scale and Fading popups effects (GPL-2.0-or-later), and `pkg/` patches GPL projects (KDE-Rounded-Corners, BlueZ).
