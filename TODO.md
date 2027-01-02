# TODO

What's left to do, in batches: things that share code or a decision are together, and a batch comes before the
ones that need it. Regrouped on 2026-12-22 (a full audit, the user's own list, and other agents' reviews). Remove an
item when it's done.

**Before changing code, check this list.** If an item here touches the same code, prepare for it
where that's cheap (a seam, a parameter, no new obstacles), or say first that the item should come
before the change.

| # | Batch | Needs | Size |
|---|---|---|---|
| 0 | The PC doesn't turn off when asked | - | done 2026-12-23 |
| 1 | Finish the taskbar and materials work | - | done 2026-12-22 |
| 2 | Bugs seen every day | 1 | done 2026-12-22 |
| 3 | Nothing gets lost: settings and saved state | 1 | done 2026-12-22 |
| 4 | Failures show up: install steps, builds, CI, tests | 1 | done 2026-12-22 |
| 5 | Updates that can't break the desktop | 4 | done 2026-12-22 |
| 6 | Windows, virtual desktops and keyboard focus | 1 | done 2026-12-22 |
| 7 | Agents and privacy | - | done 2026-12-22 |
| 8 | Materials, liquid glass and the Theme page | 1, 3, 4 | done 2026-12-22 |
| 9 | Controller and on-screen keyboard | 3, 8 | built 2026-12-23, to try with a real controller |
| 10 | The launcher's look | 2 | large |
| 11 | Install, as a finished product | 3, 4, 5 | large |
| 12 | Glass: HDR and frost cost | 4, 5, 8 | done 2026-12-22, to see on a real HDR screen |
| 13 | Memory | 4, 6 | medium |
| 14 | New features | see each | done 2026-12-22, but for one idea |
| 15 | Taskbar theming and the materials menu, reworked | - | tried 2026-12-25; unified UX rework in 17 |
| 16 | The UX report: 80 findings, in nine parts | 16e goes with 15 | done 2026-12-24, but for Atom in other languages |
| 17 | Unified desktop customization: taskbar, materials, desktop widgets, clock & depth | 15 | built 2026-12-26, to try |
| 18 | The rest of the theming: everything KDE still asks for in a window of its own | 17 | built 2026-12-26, to try; two parts left |
| 19 | Pointers: a framework for 2D and 3D ones, and the cat | 17 (its page), a spike first | very large |
| 20 | Speed: switching themes, the graphics card's spikes, memory | - (before 13's render loop) | medium |

The numbers stay when a batch is done. Do 1 to 5 in order (3 and 4 can swap). Between them, or whenever a change of subject helps: 10 after 2, 7 at any
time. "Lab first" means the design is settled in the Atom lab before any QML is written.
Anything new about the taskbar, materials, desktop widgets or the desk clock is a place, a part or a row of the Customize page (17).

## Small leftovers

- [x] **A box with a gradient inside a sheet** (the user, 2026-12-23): done the same day. The light fills the sheet, in its own round
  shape; `tests/test_sheet_light.py` looks for an edge in it, `tools/nested/look-sheets.sh` pictures every panel in every material.
- [x] **atom-glass on KWin's next version** (6.8.80, git master): done 2026-12-23, it builds and runs on both; what differs is in
  `pkg/atom-glass/src/compat.h`. Not seen: two graphics cards each driving a screen there.
- [ ] **The taskbar's own colour, strength and "Keep text readable" seem to do nothing** (the user, 2027-01-02). Customize › Taskbar › Material ›
  "On this one". They are saved and do reach a free bar; seen in a nested session with the user's wallpaper and Sanded glass:
  - A maximized window (or one under the bar) turns the bar into one plate, and the plate only reads `taskbar.docked.*` ("When a window touches
    it"). `taskbar.tint` primary at 100% with readable off then changes not one pixel, in the page's own picture too; the same under `docked` does.
  - By the code, the Full and Drawer styles are that plate all the time (`whole: true`), so for them these rows never do anything.
  - On a free bar over a dark wallpaper the shade that readable text needs is 0, so its switch has nothing to show; "surface" there is black on black.

  To do: the plate wears the bar's own choices until it has some of its own (an empty `docked` value = "as the bar"; old settings carried over),
  `whole` styles read the bar's, the page shows the state the sheet is about, and a row that has nothing to do here says so. In
  `Prefs.dockedLayer()` / `glass()`, `GlassStyle.qml`, `FloorWindow.qml` and `places/rows.js material()`; a nested check counts changed pixels.
- [ ] The keyboard by itself in XWayland apps: a click on text that can only be selected brings it up too. Parked 2026-12-23: no
  reliable sign exists. Accessibility says nothing unless each app is started with it on, then calls a text field "not
  editable" at three times the CPU, and Wine has none.
- [x] The update check and the account's email: done 2026-12-23 (a review runs with an empty configuration folder and the
  sign-in's own token; only when that's about to run out does it go as before).
- [ ] Glass on a real HDR screen: only seen with a nested KWin drawing as if for one (`tools/nested/test-glass-colours.sh`).

## 9. Controller and on-screen keyboard

- [x] The on-screen keyboard on the lock screen, by controller: done 2026-12-23, from the first button press to unlocked
  (`tools/nested/test-osk-lock.sh`). Still to try with a real controller on the real lock screen.
- [ ] **The same on the login screen**: built 2026-12-23 (`bin/login-pad.py`; `tools/nested/test-login-pad.sh` signs in on
  KDE's real login screen in a sandbox). Left: `bin/boot.py login-keyboard` once (root), then a real sign-in with a real
  controller: open the keyboard, type, delete, submit, correct a wrong password. A Bluetooth one may connect too late.
- [ ] Signing in by touch or pointer with no controller: try KDE's own `plasma-keyboard` package on the login screen.

## 10. The launcher's look

Atom's style, lab first.

- [ ] **Rework the atom's look: three looks as options** (Gyroscope, Cloud, Planet; the lab's `atom-look` study, round 1).
  The user likes all three and wants to iterate on them in the lab first, once the other batches are done (2026-12-22).
  Then they land as options, like the bar styles. Home, Apps and the search already share one set of measures and
  motions (`Layout.js` SHELLS and DOCK, `Orbit.qml`, `Node.qml`, `Haze.qml`), so they land in one place.
- [ ] **Rework the Games page** (the user, 2027-01-02: pretty, but not polished enough; the items cover far too much of the game's art, which looks
  very weird). Lab first, as a study of its own. What's wrong, on the TV (2560x1440 at 1.65), the same on four games:
  - The art lies across the top (2560x827) and the grid starts 322 px down it: it covers a third of the picture, and that's the side with the
    characters. What's left is heads and roofs between the store chips, the search and the clock.
  - The game in focus is there twice, its banner on top of its own art, and the other banners are as loud as the one that's picked.
  - The caption's side is mostly empty, so the page is heavy on the right.

  To settle there: where the art gets a place of its own, how many games are in view at once, and the same page for a controller on the TV, for
  a library of 5 and one of 200, and for a game without art. Keep: art whole, never zoomed or cropped (the user's rule), play time and last session,
  the store chips. Code: `styles/atom/GamesPage.qml`, `Scene.qml` (the art), `Layout.js`. Pictures of today: the lab's `cache/shots/games-2027-01-02/`.

## 11. Install, as a finished product

Done 2026-12-22 (one command to a finished desktop, `atom uninstall`, your own city and holidays, Fedora, openSUSE and
Debian): `tools/nested/test-install.sh` runs all of it on a machine nobody has touched, in a sandbox.

- [ ] **On a real one.** Its root steps (pacman through pkexec, the AUR terminal, the border plugin) are stand-ins in the
  test: a spare laptop or a virtual machine, once. The CI job `install` runs with the next release tag.

## 13. Memory (plasmashell)

Measure with `tools/memory.py` (PSS+swap); the hourly log is in `~/.local/state/rice/memory.log`.

- [x] **The daily climb** (looked at again 2026-12-28): there is none any more. A shell that ran 21 hours stood at 1.1 GB with four screens, as it
  had since its first half hour, and didn't move in nine hours of nobody there. What's left to win is what it starts with and what screens leave behind (20).
- [ ] **Basic render loop (one render thread for all windows)** (~260 MB). Needs an A/B test by eye
  at 144/160 Hz for smoothness. Last, so the comparison isn't mixed with the other changes.

## 14. New features

- [ ] **More layers in a mix.** A mix (2026-12-22) is a material with a colour, its amount, Liquid glass's frost and
  readable text. Two of the materials' own effects could go over any of them: Sanded glass's grain and Aurora's glow.
  After 17, lab first, and only if the user wants them: both cost a pass on every surface, and KWin's windows need them too.

## 15. Taskbar theming and the materials menu, reworked

- [x] **One place to choose the look** (2026-12-24): the look deck, a low bar of answers over the desktop, worn by the real thing
  while you choose (`qml/Atom/look/`). It took over the Theme page's Materials and Taskbar tabs, the taskbar editor's Look tab
  and the top strip's settings. User feedback (2026-12-25): the banner itself feels good, but its split from the taskbar editor
  feels off and desktop widgets are unreachable — reworked into one unified customization flow in batch 17.

## 16. The UX report of 2026-12-23

80 findings from using every part of Atom in a sandbox (the user, 2026-12-24: fix all of them). The number after the name is how
much it hurts: 1 blocks or loses something, 2 hurts daily, 3 noticeable, 4 polish. Where a design had to be chosen, three drafts
were judged by a fresh pair of eyes, and the choice is noted here.

### 16a. Atom Settings

- [x] B29 (1): Opening Settings › Autostart and pressing Enter deletes the first entry.
- [x] F5 (2): In Settings, the answers to one question are spread over the page.
- [x] B14 (3): Code shows through in Settings: “<html>Speakers</html>”, “&Click raises focused window”.
- [x] F7 (3): On a module's page you can't tell which of Auto, On and Off is chosen.
- [x] B15 (4): A thin purple frame is drawn around whole pages in Settings.
- [x] B16 (3): Small grey text on KDE's pages is hard to read.
- [x] B17 (4): Settings shows an old picture of the Theme page.
- [x] B11 (4): Asking for icons or the splash screen in Settings opens a page that has neither.
- [x] F4 (4): The lock screen's look can't be reached from Settings.
- [x] F9 (4): Features explains itself with the names of its parts.

### 16b. Control Center, Wi-Fi and Bluetooth, Game Keeper

- [x] F1 (1): You can't join a new Wi-Fi network with a password.
- [x] M1 (3): A new Bluetooth device can't be paired from the Control Center.
- [x] B25 (4): The Bluetooth button names a device that isn't on its list.
- [x] B1 (3): The Wi-Fi button never shows which network you're on.
- [x] F2 (3): Buttons with only an icon never say what they do.
- [x] H1 (4): The Control Center leaves half its right side empty when nothing is playing.
- [x] M3 (3): Do Not Disturb is only on or off: no “for an hour”, no “until tomorrow”.
- [x] M4 (3): The Control Center can't be arranged, and has no VPN or airplane mode.
- [x] B23 (3): Over a bright window, the small text in panels almost disappears.
- [x] H3 (3): Game Keeper's advice is a terminal command, and it's cut off.
- [x] B6 (4): The Game Keeper panel covers the taskbar and cuts its last line.
- [x] M8 (3): What you copied before is hidden behind Meta+V.

### 16c. Notifications, and keys for the panels

- [x] B18 (2): A notification over a light window can't be read.
- [x] H11 (2): A file copy shows only a bar: not what, how long, or a way to stop it.
- [x] B12 (3): A notification from an app without an icon leaves loose dots on the taskbar.
- [x] B13 (3): A notification covers the panel you're reading.
- [x] H8 (3): The list of past notifications hides part of what it counts.
- [x] M11 (3): You can't answer a message from its notification.
- [x] B19 (4): Taskbar hints and notifications land on the same spot, one through the other.
- [x] F10 (4): The bell opens a page called “Apps”.
- [x] F11 (4): “Clear all” throws every notification away at once, with no way back.
- [x] F22 (3): No key opens the Control Center, the calendar or the notifications.

### 16d. Search and the launcher

- [x] B4 (2): Typing on the desktop always loses the first letter.
- [x] B5 (2): Searching for something that doesn't exist offers an app you didn't ask for.
- [x] B20 (4): Search offers the same web search twice.
- [x] B8 (4): The key hints at the bottom of the launcher fade into the wallpaper.
- [x] F15 (4): Esc on the Theme page leaves you in the launcher, even if you came from the desktop.
- [x] F19 (3): In Atom's launcher only the picked app or result has a name.
- [x] B27 (4): In any language but English, the launcher's categories lose their icons.
- [x] R1 (4): A click on empty space doesn't close the launcher. Kept as it is, on purpose (the user, 2026-12-25): a right click does.

### 16e. The Theme page, with batch 15

- [x] M9 (2): Nothing on the Theme page can be undone.
- [x] F23 (2): A saved look is overwritten or deleted with one press, without asking.
- [x] R3 (4): Colours you picked by hand go away with the next wallpaper.
- [x] B28 (2): The first time, the Theme page is empty for up to half a minute.
- [x] B3 (3): When the depth effect can't download, it shows a raw command.
- [x] H7 (3): “It needs a one-time setup first” doesn't say which, or how.
- [x] F13 (3): The materials all look alike on their cards.
- [x] F14 (3): Nothing says how far a choice on the Theme page reaches.
- [x] F17 (3): The strip at the top of the screen is set up inside the settings of the taskbar's app icons.
- [x] F18 (3): A saved look doesn't show or say what it will change.
- [x] H10 (3): Some looks can only be changed by editing a file, icons first of all.
- [x] I1 (3): Show the real panel in a material while you're choosing it.
- [x] F12 (3): The same setting has different names and units on the Theme page and in the taskbar editor.
- [x] F16 (4): Seven words for “choose this” and five for “the normal value”.

### 16f. The taskbar and its editor

- [x] B21 (3): A taskbar on the left or right edge loses most of what's on it.
- [x] B22 (4): Making the taskbar bigger in the editor only makes the app icons bigger.
- [x] F3 (4): The taskbar editor calls the same thing by two names and shows its file name.
- [x] H5 (4): Three rows of the taskbar editor can never be used.
- [x] B10 (4): Text in the taskbar editor that sits on the wallpaper is hard to read.
- [x] B26 (3): On a light desktop the usage rings on the taskbar are grey on grey.
- [x] H2 (3): The Gemini popup says “0% used, fresh window ready” when it knows nothing.
- [x] B2 (4): Clawd's feet stick out under an open sheet.

### 16g. Power, clipboard, calendar, the desk and the top strip

- [x] B24 (3): Ctrl+Alt+Del and the PC's power button open KDE's log-out screen, not Atom's.
- [x] M5 (3): The power page can't hibernate or switch user, and doesn't warn about others.
- [x] B7 (3): The names and key hints on the power page are too faint to read.
- [x] H9 (2): The clipboard list can only be walked with the mouse.
- [x] H4 (2): Connecting a calendar means running a script with a secret address.
- [x] B9 (4): Turning the calendar to another month leaves the old day beside it.
- [x] B30 (4): The music card on the desktop cuts the title while half of it is empty.
- [x] B31 (3): The top right corner opens the strip instead of closing the window.
- [x] F20 (3): Right-clicking the desktop offers KDE's wallpaper window, not Atom's.

### 16h. The first steps, and updates

- [x] H6 (2): A new install ends in silence: nothing on the desktop says what to do first.
- [x] I2 (4): One card with all of Atom's keys.
- [x] F6 (3): Display, Sound and Wi-Fi take a hunt through Settings.
- [x] M2 (3): There's no button to go back to the version before an update.

### 16i. Everywhere: words, text size, screen readers, languages

- [x] F8 (4): “Rice” is still what Atom calls itself in several places.
- [x] F21 (4): The atom command uses other names than the screens do.
- [x] M10 (3): Setting larger text changes nothing in Atom's own panels, launcher or taskbar.
- [x] M7 (3): A screen reader finds nothing to read in Atom's own panels.
- [x] M6 (3): Dates and units can't be changed.
- [ ] M6, the rest: Atom only speaks English. Needs every shown text to go through one translation function, page by page;
      Portuguese first.

## 17. Unified desktop customization: taskbar, materials, desktop widgets, clock & depth

Lab first (the user, 2026-12-25): iterate on the whole UX in the Atom lab (`~/Projects/personal/atom-lab`) with the user
before implementing anything in the repo. It was split across a look deck, a separate taskbar editor, the Theme page and Plasma's own
windows for its desktop widgets.

**Picked (the user, 2026-12-25): the lab's "Layers"** (`studies/customize.html`, round 4): the desktop comes apart into its
layers, you pull one out and set it in a sheet beside the picture, one sheet deeper per step (taskbar › island › widget). One
page for all of it, so it **replaces the Theme page**, the look deck and the taskbar editor. The design is settled; its reference is in the lab (`studies/customize/build.md`:
the rules and where everything of today is; `settings.md`: every setting). Both hard parts are proven there (`spikes/`): the real
windows in 3D, and KDE's widgets with their settings drawn by Atom, so no window of KDE's shows. The order, each step finished before the next:

- [x] **0. Modules of your own wait until you switch them on**, keep to their folder and can't use a name of Atom's.
- [x] **1. A setting is declared once** (path, kind, default, values, a screen's own or everyone's, where it's kept, how it's applied, its words):
  the defaults, the checks, `atom set`, undo, saved looks, the shell and Atom Settings all come from that (`atom/options`); the page's rows and its search do too (5).
- [x] **2. One format for everything people add** (`docs/ADDONS.md`, `atom/addons`): taskbar widgets, buttons and styles, faces, figures, the strip,
  rings, materials, panels, switches, services; with a version, a check, add, update and remove. Adding one keeps a copy of its files; changed
  files ask again. Still to come as kinds: saved looks (5), icons and sounds (18), pointers (19).
- [x] **3. The desktop is a list of widgets for each screen** (`atom/desk`, `qml/Atom/desk`, `atom desk`): the clock with any face, the music, the weather, the
  agenda, the rings and what add-ons bring; each with a place (calm, or by hand), a size, a shade or glass and a depth. Dragging them comes with the page (5).
- [x] **4. Panels and the Control Center's switches** come from the same declarations (`qml/Atom/panels`, `qml/Atom/switches`): their keys, the
  search, "Atom's keys" and `atom open` too, and an add-on can bring either, with code of its own (`atom addon new panel`).
- [ ] **5. The page** (`qml/Atom/customize`, `atom customize`).
  - [x] The desktop in its layers, live; a sheet for every setting there is, the add-ons' and those of KDE's widgets; the taskbar's islands and widgets and the
    desktop's own moved by hand; Find; a second taskbar; one change taken back alone; another screen in the picture; all of it with the keys or a controller.
  - [x] The Theme page, the look deck and the taskbar's editor are gone, and everything that led there leads to it.
  - [x] KDE's widgets on the desktop are added, moved and set there too, and their "Configure…" leads to it (2026-12-27).

From the list from before the design: how far back a widget stands is chosen on five cards beside the wallpaper in its pieces (2026-12-26).

## 18. The rest of the theming

The user, 2026-12-25: Atom takes the theming of the whole system into its own hands. What we can't build ourselves we wrap, as with the
taskbar, KWin and the widgets: KDE's setting and its files underneath, Atom's page and additions on top. Every item below becomes a place
in batch 17's UI (the same controls, Undo, saved looks and "every screen"), never a page with its own rules. For each: found at runtime
(never a hardcoded list), written through `kde.kde_set()` / `changes.tracked()` so Undo and uninstall know it, part of a saved look,
and KDE's own page keeps working for whoever opens it.

Already Atom's: wallpaper, colours, materials, the taskbar's looks, the top strip, the launcher, the lock screen's face, the desktop's
clock, icon themes, the selection ring, keyboard lights, login and boot in the palette's colours.

Done 2026-12-26, as the lab has them: the pointer (theme and size; its page is where batch 19 lands), the windows' frames, motion, the fonts, the sounds,
the apps' style, the files on the desktop, a wallpaper that turns by itself, day and night with the warmer light, which apps follow the wallpaper,
the splash, and KDE's global themes as a look to try on. The window switcher and the volume and brightness pop-up are Atom's own.
The panels, notifications, the clipboard and each of the taskbar's own widgets have their settings there too (`taskbar.<widget>.*`).

- [ ] **A wallpaper that a shader draws.** Videos are in (2026-12-26). Still to be seen on a real screen: that one rests while the screen is off.
- [ ] **More from the store**: KDE's "Get new" (KNewStuff) for pointers, icons, sounds and widgets inside our own page, with the size, the author
  and what it runs before installing.

## 19. Pointers: a framework for 2D and 3D ones, and the cat

The user's idea, 2026-12-25. The product is **the framework**; pointers are what people make with it and share. We build one 3D pointer
ourselves, the cat, as the benchmark and the test of it: if the framework can carry a cat, it can carry anything.

The page has two halves, **2D pointers** and **3D pointers**. Both are folders you drop in (`~/.config/atom-plasma/pointers/<id>/`, with a
manifest, as materials, bar styles and lock faces are), with a gallery, a live test area, options the pointer declares itself, and skins.

- [ ] **A spike first: who draws it.** KWin's effect API has what's needed (checked in 6.8.4's headers: `hideCursor()`, `mouseChanged` with
  the buttons, `cursorShapeChanged`, `cursorImage()`, `OffscreenQuickView`), so it's an effect beside `atom_glass`, not a window (Wayland
  windows can't know where the pointer is). To measure: the lag against KWin's own pointer (it moves on a hardware plane, an effect's
  doesn't), what drawing it costs at 144/160 Hz, and Qt Quick 3D inside KWin against a small glTF renderer of our own. A crash in it must
  never take KWin along: off after one, back to the 2D pointer. To find out: how to know the shape's *name* (the API gives its picture).
- [ ] **The triggers: one engine, read by every pointer, 2D or 3D.** The pointer's logic becomes named events and live values, and a pointer
  only says what it does with them:
  - Values: speed, acceleration, heading, how sharply it's turning, how long it has been still, clicks per second.
  - Moving: starts, slow (up to X), fast (over X), a sudden dash, a sharp turn, stops, reaches an edge, changes screen.
  - Buttons: left, right and middle down and up, double click, many clicks in a row, holding, dragging, dropping, the wheel.
  - Under it: something clickable, text, a resize edge, something forbidden, something draggable.
  - The system: loading, still for N seconds, typing, a full-screen game, a screenshot or recording.
  Thresholds have one good default for all, and a pointer or its user can change them. Events have priorities and a least time, so quick
  ones don't flicker (a dash interrupts a walk, a walk never interrupts a paw hit).
- [ ] **2D pointers.** Today's cursor themes as they are, and on top, for any of them: colours from the wallpaper, size, a trail (length, width,
  how long it stays, how it fades, colour), click effects (a ring, sparks, a press; separate from the pointer's own reaction), a glow,
  growing when it's shaken. Also frame-by-frame pointers that answer the triggers without any 3D.
- [ ] **3D pointers.** A rigged model (glTF) with its clips, a state machine in the manifest (state, clip, blend time, what leads out of it),
  procedural layers on top (leaning into turns, feet that keep up with the speed, looking where it's going), a hotspot tied to a bone, light
  from the wallpaper's palette, a soft shadow on what's below.
- [ ] **Skins.** One pointer, many looks: textures, colours or a shader of its own, listed in the pointer's folder, each with a preview.
- [ ] **The cat**, our benchmark. A fully rigged cat with procedural walking, running and idling:

  | What the pointer does | What the cat does |
  |---|---|
  | Moves up to X | walks, then runs |
  | Moves suddenly and fast | a quick leap |
  | Turns sharply | stumbles over, and jumps back up |
  | Left click | a paw hit |
  | Many left clicks | scratches |
  | Right click | jumps, with a double paw hit |
  | Over something clickable | its ears stand up |
  | Loading | its tail wiggles |
  | Still | sits |
  | Still for over 15 seconds | rests: a loaf, or curls up |

  Skins: orange, black, white, and one that shows what a shader can do (liquid glass, rainbow, celestial).
- [ ] **It's still a pointer.** What's under it can be hit exactly, always: the hotspot never moves with an animation, a small precise tip shows
  over text and little targets, and it's never bigger than what it points at needs. Full-screen games and remote desktop get the plain
  pointer. It rests on battery saver, honours reduced motion, and shows in screenshots and recordings when the pointer should.
- [ ] **For the people who make them**: a contract (README, a schema, `rice.py pointer check DIR`), a workbench that plays every trigger by hand
  and shows the state it's in, a budget it warns about (triangles, texture size, milliseconds a frame), and a small example of each kind.
  A dropped-in pointer is data and shaders, never code that runs.

## 20. Speed: switching themes, the graphics card's spikes, memory

An audit on the real session, 2026-12-28 (four screens; an RTX 4060 and a Radeon 680M; the numbers are from screens KWin drew without showing
them, at 60 Hz) plus follow-up live 4-screen 144/160 Hz profiling (2026-12-29). Everything here leaves the look as it is. Shipped in
`2.0.0-alpha.5`: live 4-screen `plasma-apply-colorscheme` stall `1,996 → 8–32 ms`, `tv-focus` 1→4 `3,466 → 42 ms` and 4→1 `2,014 → 3 ms`,
warm 4-screen wallpaper switch `1.1 s` (`0.7–1.2 ms` shell stall), 4-screen idle with Gemini active `NV 22.7% → 7.6%` / `plasma 22.7% → 6.7%`,
and DPMS-off idle `2.3–3.2% → 0.47% CPU` / `1,740 → 0.2 KB/s rchar`.

- [x] **The taskbar's widgets without Plasma's hidden popups.** Solved with a 1-file containment override
  (`plasmoids/com.viviatech.bar/contents/applet/CompactApplet.qml`) via libplasma 6.8.4 `Plasma::Containment::compactApplet()`: covers all
  11 Atom widgets, add-ons, and KDE widgets on Atom bars without rewriting plasmoids or `PortalHost`/`AppletSlot`/`ClawdRoof`, creating
  `AppletPopup` lazily only on first real non-hollow expansion (0 popups at rest vs 56 across 4 screens; `tools/nested/test-bar-popups.sh` 13/13,
  `tests/test_compact_applet.py`).
- [x] **One palette for each screen, and a fade only where it's seen.** `qml/Rice/PaletteHub.qml` + `PaletteScreen.qml` share one file read and
  one colour fade per active screen; hidden surfaces (`live: false`, wired via `AppletSlot.seen`, `Bar.qml`, `glimpse`, and transient windows)
  hold still during fades and snap at completion (joining mid-fade cleanly if shown); also fixed the `AppletSlot` → `highlightColor` XHR loop
  and light-theme `tuned()` evaluation (`tests/test_palette_hub.py`).
- [x] **A screen's pictures made side by side, and all screens recoloured together.** Single-decode ImageMagick (`mpr:orig`) + `ThreadPoolExecutor`
  across screens in `atom/screens.py`, 32-entry atime-based LRU (`glass`, `glass-full`, `wall-fit`, `fastfetch-logo`) preserved across disconnects
  in `reconcile.tidy()`, sharp `wall_fit` `_backdropSharp` with bounded disk-cached `palette.zone_light()`, NumPy bit-identical `palette.analyse()`
  (10.1×), memoized `kdelooks.there()` (4–21×), and coalesced detached `stage_login` + `fastfetch` worker in `atom/theme.py`.
- [x] **A copy or a download redraws the whole screen all the time.** `JobLines.qml` caps progress updates at ≤4 Hz (gliding only on ≥8% jumps,
  immediate on start/end/pause/fail) and `Toasts.qml` filters `onDataChanged` by grouping roles (`tests/test_shell_rest.py`; live 20 Hz copy GPU
  `38.7% → 21.1%`, `plasmashell` `33.9% → 21.2%`).
- [x] **The shell knows when the screens are off.** `bin/displayd.py` publishes non-blocking Atom Bus `"screens"` `{"off": bool}` transitions and
  skips DPMS-only reconciles via full topology+EDID fingerprinting (preserving session start, `battery-saver`, and `tv-focus` syncs); `qml/Atom/Sensed.qml`
  centralizes all 9 KDE `Sensors.Sensor`s (avoiding `ksystemstats` 6.8.4 duplicate-subscription refcount leaks); `Shell.screensOff` pauses sensors,
  `Gpus`, `Moving.qml`, `sysstats`, `AtomView`, and Gemini (`tools/nested/test-rest.sh` 10/10).
- [x] **Gemini's signs while it works.** Unified 25 Hz `WaveClock.qml` across `GeminiStar`, `HorizonMeter`, and a new stepped-phase GLSL
  `ShaderEffect` (`gravity_wave.frag` / `.qsb`) replacing `GravityWave`'s software `Canvas`, honoring `Tokens.speed` and `Shell.screensOff`, plus
  rate-limited `GeminiActivity.qml` WAL probes (`tests/test_gemini_rest.py`).
- [x] **Nothing over a full-screen game.** `glimpse` suppresses `edgeWin` over fullscreen games (`Windows.isGame`, matching `pad.py` rules while
  leaving Steam Big Picture and ordinary fullscreen apps/video players with drawer access; verified in `tools/nested/test-rest.sh`).
- [x] **What screens leave behind.** Added `WindowRest` to `ClawdRoof`, `FloorWindow`, `glimpse` `bandWin`, and desk `WidgetWindow` (+ null `qs`
  fix), plus `Atom.Native` `Memory.trim()` (`collectGarbage`, `trimComponentCache`, glibc `malloc_trim(0)`) triggered by `Shell.qml` 6 s after a
  screen leaves (reclaimed 109 MB live on 4→1).
- [x] **Smaller ones.**
  - [x] `WatchHub` (`pkg/atom-native/src/filewatch.cpp`) coalesces `refresh()` per event-loop turn (50→1 on startup bursts) with post-arm catch-up `check()`.
  - [x] `atom-settings --kconfig-batch` headless stdin writer wired into `atom/kde.py:kde_set()` for ≥5 keys with `kwriteconfig6` fallback (15-key `73.5 → 22.4 ms`), plus constructor pre-filtering in `UrlInterceptor`.
  - [x] `displays.probe()` 0.75 s monotonic in-process cache invalidated on writes; `kwin.apply_kwin()` batched & skipped when `windows.border == "none"`.
  - [x] `aurora/material.glsl` degree-3 Chebyshev dark peak + `dot()` + hoisted `boostSat` (RTX 4060 dark frame `-41.6%`, `<1e-5` error); `atom-glass` zero-alloc `fillCardUniforms()` (`14–18×` faster, 0 heap allocs) + `FrostShrink`; `bin/pad.py` `CURSOR_JS` gated on connected gamepads; `bin/rgb.py` stat-cached `stays_dark()`; `gamekeeper` NVML runtime-suspended guard with mid-session retry; `AtomView` orbit dot gated on `Tokens.speed` and `Shell.screensOff`.
  - [ ] Rounded corners (`MarkWindowsTranslucent`) & native `Window::setBorderRadius()` — spiked on KWin 6.8.4 and deferred: `Window::updateDecorationBorderRadius()` overwrites `m_borderRadius` from decorations, native borders lack 2-stop gradients, and `EffectWindow::window()` is private ABI. Revisit only if `shapecorners_rice` is replaced wholesale.

Measured and not worth doing: loading the keyboard, the power page and the game menu only when needed (only ~16 MB RSS, 0 VRAM, 0 render threads while hidden with `WindowRest`).
