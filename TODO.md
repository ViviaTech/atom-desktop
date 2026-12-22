# TODO

What's left to do, in batches: things that share code or a decision are together, and a batch comes before the
ones that need it. Regrouped on 2026-12-22 (a full audit, the user's own list, and other agents' reviews). Remove an
item when it's done.

**Before changing code, check this list.** If an item here touches the same code, prepare for it
where that's cheap (a seam, a parameter, no new obstacles), or say first that the item should come
before the change.

| # | Batch | Needs | Size |
|---|---|---|---|
| 1 | Finish the taskbar and materials work | - | small |
| 2 | Bugs seen every day | 1 | small |
| 3 | Nothing gets lost: settings and saved state | 1 | large |
| 4 | Failures show up: install steps, builds, CI, tests | 1 | medium |
| 5 | Updates that can't break the desktop | 3, 4 | large |
| 6 | Windows, virtual desktops and keyboard focus | 1 | medium |
| 7 | Agents and privacy | - | small |
| 8 | Materials, liquid glass and the Theme page | 1, 3, 4 | large |
| 9 | Controller and on-screen keyboard | 3, 8 | medium |
| 10 | The launcher's look | 2 | large |
| 11 | Install, as a finished product | 3, 4, 5 | large |
| 12 | Glass: HDR and frost cost | 4, 5, 8 | large |
| 13 | Memory | 4, 6 | medium |
| 14 | New features | see each | large |

Do 1 to 5 in order (3 and 4 can swap). Between them, or whenever a change of subject helps: 6 and 10 after 2, 7 at any
time. "Lab first" means the design is settled in the Atom lab before any QML is written.

## 1. Finish the taskbar and materials work

First, because it's finished but uncommitted, and it touches files that most batches below change (`Windows.qml`,
`screens.py`, `panel.py`, `rice.py`, the materials, the launcher).

- [ ] **Commit it** (plan: [docs/taskbar/MATERIALS_PLAN.md](docs/taskbar/MATERIALS_PLAN.md)).
- [ ] **Keep the size picked in the taskbar editor.** `atom/js/atombar-ensure.js` puts every bar back to its screen's
  size at each login and screen change. The plan asks for this and says Done, but it isn't. Bars nobody resized must
  still follow (`BAR_PX` just went from 49 to 43), so Atom has to remember the size it last set on each bar
  (`~/.local/state/rice/bars.json`) and leave a bar alone once its size differs from that.
- [ ] **A screen can lose its bar for good.** `bar.ensure()` marks a bar it made and can't find as "declined", and
  nothing clears that (for example after `rice.py bar convert --undo`). Same function and same file as the size.
- [ ] **Liquid glass on Zen and Dolphin looks like a plain blur.** Log out and in, then look again: KWin has been
  running since before `atom_glass` was rebuilt (2026-12-21), so it still draws the old glass, which is frosted (10 px
  of blur) and does look like one. If it's still only a blur: Better Blur is set to force its blur on exactly these two
  and Alacritty, and Darkly paints Dolphin's view 72% opaque over the glass. The glass was only ever checked with a test
  window, so add the real Dolphin and Zen to the nested check.
- [ ] **Docs that are wrong today.** `modules/README.md` and `docs/ARCHITECTURE.md` still list the modules `islands`
  and `gamepad` (gone, and now `gamekeeper`); README says a C++20 compiler is enough, but atom-glass needs C++23;
  AGENTS.md section 4 lists finished phases as planned and places the update check in `bin/`. Batch 4 adds the test
  that keeps them right.

## 2. Bugs seen every day

Small, and none of them waits for a redesign.

- [ ] **An app's option panel slides all the way to the left** (the tray menu of Steam, Discord...). The sheet centres
  itself on the rectangle it's given and is then kept inside the screen, so a wrong or empty rectangle lands it at the
  left edge. Suspect: the icon's rectangle, read while the icon is folded in a stack or moving
  (`com.viviatech.status` main.qml, `Shell.rectOf`). An empty rectangle should fall back to the whole island.
- [ ] **The simplified launcher sometimes opens with no apps** until the Theme page is opened and closed. Not
  reproduced yet. Suspect: `HomeModel` reads the app list before it's filled and nothing asks again.
- [ ] **The power page over the launcher shows the material twice** (Sanded glass: its grain looks tiled). The code
  means to draw only a dark veil there (`overHome` in `PowerWindow.qml`), so first find which layer still draws it.
- [ ] **Searching the launcher with a controller never brings the keyboard up.** Atom's style has no text field, it
  collects key presses, so KWin never reports one and the keyboard can't know; and in the launcher the pad's Y opens
  the Theme page instead of the keyboard. The launcher should ask for the keyboard itself when a pad opens the search,
  with a hint for the button that shows it. Simplified has a real field and fails too: check why.
- [ ] **Notification icons: only the app's or system's own icon**, without the coloured ball around it, in the toasts
  (`Toasts.qml`) and on the bar (`com.viviatech.status`). The bar's ball also carries the count: give it another place.

## 3. Nothing gets lost: settings and saved state

One safe way to read and change a file, then everything that writes moves onto it. Batches 5, 8, 9 and 11 all
save settings, so this comes first.

The helper, and settings.json:

- [ ] **A broken settings.json wipes every setting.** `util.load_json` answers "empty" for a file it can't parse, and
  the next save overwrites it. Tell missing from broken: keep a copy of the broken file, say so, refuse to save over
  it. Same for the saved looks, hand-picked colours and the materials index.
- [ ] **One lock, and only the keys that changed.** `updater.set_channel`, `pad.py mode --save`, the state upgrades,
  Atom Settings (C++) and `rgb.py` read or write without it. Atom Settings' Apply also writes back everything it
  loaded, can save the pad's temporary mode for good, and reports a failed write as applied.
- [ ] **The lock can wait forever.** `util.hold_lock` has no timeout, nor has displayd's `screens-changed`: one hung
  command blocks every later re-theme.
- [ ] **Commands that only read shouldn't upgrade saved state** (`screens.screens()` does). A fresh install shouldn't
  run the old upgrades at all.
- [ ] `util.write_if_changed`: a unique temp name, keep the file's mode, write through symlinks (dotfile managers).

Everything else that saves:

- [ ] **`rice.py update rollback` throws away uncommitted edits** and can move `main` back with an old backup. Save the
  edits first, and drop the backup once it's used or too old.
- [ ] **Save the way back before changing anything.** `tv-focus.py` and `battery-saver.py` write their restore state
  after switching; tv-focus also clears it when nothing matched.
- [ ] **Half-written pictures count as finished** (frost, wall-fit, thumbnails): write beside, then rename.
- [ ] Game Keeper: `set_launch_options` damages non-UTF-8 text in Steam's file; `check.py` can overwrite state saved
  during a long download.

## 4. Failures show up: install steps, builds, CI, tests

Batch 5 rebuilds and rolls back on its own, so it has to be able to trust these answers.

- [ ] **A failed install step counts as done** (`install.Plan.run` ignores the exit code). `rice.py install` must fail,
  so the updater sees it. Same for `modules.set_mode`, which says "enabled" when the unit didn't start.
- [ ] **Changed shaders don't trigger a rebuild.** `glass_stale()` misses `frame.frag`, `material.glsl/json` and
  `material_shader.py`; `native_stale()` misses `atom-glass-v1.xml`, `liquid_glass.frag` and `glass_shader.py`. Neither
  notices a Qt upgrade.
- [ ] **CI builds the C++**: atom-native, atom-glass, atom-settings and atom-pad-im, plus a linter. Today it builds none
  of it. Before any C++ below. Add a nightly build against the Plasma beta or kwin-git, so a KWin change shows up
  before it reaches anyone's desktop.
- [ ] **A test that Core never names an optional module**, the rule in AGENTS.md that nothing checks
  (`tests/test_boundaries.py` only covers Plasma, and new folders of looks are added to it by hand). It would fail
  today on `atom/bar.py` (the meters), `atom/caps.py` (the Claude and Gemini checks) and the `claude` colour in
  `atom/tokens.py` and `atom/palette.py`: move those into the modules' manifests. `atom/migrate.py` may keep its old
  names.
- [ ] **A test that the docs match the code**: module names, C++ versions, the paths they mention.
- [ ] **A contrast floor in `palette.build_v2`**, and a golden test that fails below 4.5:1 for text pairs. Body text
  passes everywhere; the dim text colour `muted` never does (3.5 to 3.8), and text on the accent colours misses it in a
  few palettes (4.1 to 4.5), the main screen's of 2026-12-22 among them. Before batch 8, which builds on it.
- [ ] **Tray icons grow a list without limit**: `tray.cpp` adds the same icon folder at every refresh. The first C++
  fix, and early on purpose: batch 13 measures memory over days.
- [ ] **One bad drop-in module breaks theming, install and the doctor** (`modules._normalize_entry`), as does
  `"modules": {"claude": true}` in the settings. Skip the bad one and name it in the doctor.
- [ ] **An interrupted first install can't be finished**: `install.sh` run again stops at "already in ...". Let it
  resume (the rest of the install path is batch 11).
- [ ] `rice.py` with no arguments, or with a mistyped command, shouldn't change the wallpaper.

## 5. Updates that can't break the desktop

- [ ] **Verify releases, before anything in them is read.** The updater fetches with `--force +refs/tags/*` and checks
  no signatures, so anyone who gets push access can ship code that gets compiled and loaded into KWin. The list of
  packages to install comes from the new release too, and is used before the code even changes. Fix: signed tags,
  checked against an allowed-signers file kept in the repo as the first step after the fetch, and refusing a tag that
  has moved. The same check in `install.sh`. Needs nothing from batches 3 and 4, so it can be done sooner, and has to be
  done before Atom is offered to anyone else.
- [ ] **Rollback restores everything it says it does**: settings, `~/.local/state/rice` and Plasma's layout, not only
  the code (needs batch 3's safe files).
- [ ] **atom_glass survives KWin updates.** It uses KWin's C++ effect API, the one API KWin doesn't keep
  stable between releases (a plugin loads only if built for its exact version, patch included).
  - Rebuild the effect on login when KWin's version changed (today: `pkg/atom-glass/build.sh` by hand). Needs batch
    4's rebuild checks.
  - A crash guard like KWin's own OpenGL one: if KWin restarts several times right after login, turn
    atom_glass off. Today a broken effect means a desktop that won't come up, and the updater's
    25 s check never sees it, because the effect only loads at the next login.
- [ ] The updater's checks: untracked files count as your own edits; a crash between the restart and the first
  reading is noticed; no old and new code mixed after the checkout (not confirmed).

## 6. Windows, virtual desktops and keyboard focus

All one question: which windows Atom puts away, and who gets the keyboard back (`qml/Atom/Windows.qml`).

- [ ] **The launcher and the power page minimize the windows of every virtual desktop**, and closing them can switch
  desktop. Only the current desktop and activity.
- [ ] **Windows stay minimized if plasmashell restarts while the launcher is open**: the list is only in memory.
- [ ] After Esc, keyboard focus doesn't go back to an app on another screen.
- [ ] `tools/nested/test-portal.sh` "keyboard back to the app": the first key typed right after focusing
  the app is lost.
- [ ] `Windows.qml` keeps two window models and reads every window again on each move or resize. Measure while
  dragging, then trim.
- [ ] The nested tests that guard this: one launcher-wheel check fails, and `tools/nested/test-tray.sh` is flaky: now
  and then its first click on the stack island never reaches the shell, and the 5 checks after it fail (1 run of 4 on
  2026-12-17, base and fixed tray code alike; it never opens a tray menu, so the menu crash wasn't it).

## 7. Agents and privacy

- [ ] **Voice typing**: a short list of apps it may type in, instead of a list of blocked ones. Risky actions need a
  confirmation the model can't give itself.
- [ ] **The update check runs Claude with a clean context**: no personal notes while it reads the web.

## 8. Materials, liquid glass and the Theme page

One subject: which materials exist, what can be adjusted on each, and where that's done. In this order, since the page
can only be laid out once the options are settled. After batch 4's contrast floor and C++ builds.

- [ ] **Review liquid glass against its reference** (https://liquidglass.onemorethink.dev/docs, now v3.4). The rework
  of batch 1 gave every surface one glass with no frost: 60% tint, 0 blur. In the reference that's the glass of a small
  button. What carries text there is frosted: a card has 85% white or 62% dark grey over a 3 px blur, a dialog or a
  menu 60% over 10 px. Give each kind of surface the reference's values for it, in the QML and in KWin (`card.h`), and
  judge them on real windows: too much frost is what reads as "just a blur".
- [ ] **Its options, for the setups that need more**: the colour of the glass (a free pick, not only the palette's),
  how much tint, how much frost, per screen and per area. The reference has the same ones (`material`, `tint`, `blur`,
  `optics`). Half of it exists as "Local layers" (`surface_modifiers.<area>`): extend that, don't add a second system.
- [ ] **Text stays readable by default** on every material, Clear included. The rework removed the dark veils
  everywhere, so readability is now something to switch on by hand per area.
- [ ] **Redesign the Theme page's Materials section** (lab first). Today it's one long column: "Wear it on" with 3
  places, the material cards, each material's sliders, then "Local layers" with 5 other places and its own sliders. One
  picker for the place, then the material, then what can be changed on it, with a live preview
  (`theme/StudioMaterials.qml`).
- [ ] **The Voice Agent's settings move to Atom Settings**, out of the Theme page's "Misc Modules": they change nothing
  about the look. Make it the rule for every module (AGENTS.md, phase 4): the Theme page keeps only options that change
  what you see, the rest gets a page in Atom Settings, built from the module's manifest.

## 9. Controller and on-screen keyboard

Settings need batch 3, the keyboard's materials need batch 8; all of it needs a try with the real pad.

The keyboard (`qml/Atom/Keyboard.qml`):

- [ ] **Resizable, and it remembers**: size and position per screen, kept after a restart. Today the width is fixed and
  the position is forgotten when plasmashell restarts.
- [ ] **Its own material**, as one more area of batch 8 (today it wears the windows' one, and on Clear it's close to
  unusable), and a separate one for the keys: material, tint, opacity, outline. The defaults must be readable on Clear.
- [ ] **A press you can see** (lab first). Today a key shrinks by 7% for 60 ms. It must read from the couch, and hold
  while the button is held.
- [ ] **The on-screen keyboard never auto-shows in XWayland apps** (Steam's search): they have no
  text-input, so KWin's VirtualKeyboard never goes active (Y still opens it). Idea: after an A-click in
  an X11 window, show it if the cursor is the I-beam. Do it with `osk_auto` below: the same decision, when to show it.

The controller:

- [ ] **Game Keeper settings reach `pad.py` only when it starts** (Apply doesn't restart it).
  `osk_auto` and `osk_position` are read by nothing yet.
- [ ] `pad.py`: who may send keys over its D-Bus service, a paste that doesn't block it (up to 3 s today), and events
  dropped by the kernel.

## 10. The launcher's look

Atom's style, lab first. The Games page doesn't wait for the rest.

- [ ] **Rework the atom's look**, then give Home and Apps the same one. Today they're set up apart: Home magnifies the
  icon in focus and makes room around it, Apps doesn't, and their rings and icon sizes differ (`HomePage.qml`,
  `AppsPage.qml`). One set of sizes and motions that both read, so they can't drift apart again.
- [ ] **The Games page should look like the Theme page's wallpaper grid**, and never cut the game in focus: the grid
  clips at its edge, and the enlarged tile with its shadow and glow needs more room than it leaves. Build both on the
  same grid (`theme/StudioGrid.qml`).

## 11. Install, as a finished product

The user's call (2026-12-19): reworked all at once. Last of the chain, because it's made of batches 3 to 5.

- [ ] **The whole install path.**
  Today: `install.sh` + `rice.py install` / `setup` / `random`, tried only on this machine. Known gap since 2.0: a
  fresh install keeps KDE's default panel as it is; nothing turns it into an Atom bar (doctor names
  `rice.py bar convert --yes` + `rice.py bar layout default`), and bars made from a template get no Meta+V /
  Meta+U shortcuts (conversion keeps them; giving Meta+V means freeing Klipper's binding first: kglobalaccel
  `setForeignShortcutKeys` on plasmashell's `show-on-mouse-pos`, as panel.free_clipboard_key did before 2.0). Also: a
  first run with no palette yet, and other distros' packages.
- [ ] **Uninstall.** There's none, though install turns KRunner off and changes KWin and Konsole settings. Record what
  install changes as it does it, so the same list undoes it.
- [ ] **City and holidays.** Everyone gets Lisbon's weather and Portugal's holidays. Ask at the first run, and
  put both in Atom Settings.
- [ ] **A true fresh-machine test** (VM or new user): install, interrupt and resume, update, roll back, uninstall.

## 12. Glass: HDR and frost cost

Together, because both rewrite how atom_glass captures the screen and both change `liquid_glass.frag`, its C++ twin and
the golden images. HDR first: it decides the format the blur works in. After batch 5's crash guard, and after batch 8
has settled how much frost each surface gets.

- [ ] **HDR and colour management.** The effect copies the screen into an 8-bit texture and draws its
  colours with no colour-space conversion. When KWin composites in HDR or a wide-gamut space, the
  tint and rim light come out at the wrong brightness and highlights clip. That matters on TVs.
  Needs: a float or 10-bit capture, the output's colour description from KWin, and the shader working
  in linear light with a conversion in and out.
  The window materials' cross-fade blends its layers in the same 8-bit encoding (`MaterialUnderlay::paint`,
  `drawLayer`): it changes with the rest, there.
- [ ] **Frost cost on big panes.** Each pixel of a window pane takes ~35 texture reads plus 32 shape
  calculations, and the whole mip chain is rebuilt on every frame where something behind the glass
  changes. Heavy on a 4K TV with an integrated GPU. A dual-Kawase blur (the downsample/upsample
  method KWin's own blur uses), done once per capture, would cut the work a lot and stop the mip
  shimmer when content moves behind the glass.

## 13. Memory (plasmashell)

Measure with `tools/memory.py` (PSS+swap); the hourly log is in `~/.local/state/rice/memory.log`.

- [ ] **Check the daily climb.** From the log: a peak of 1.77 GB on 2026-12-08, and peaks of 0.9 to 1.4 GB in the long
  sessions in use since. Better, but it still grows. Read it again once batches 4 (tray icons) and 6 (window models)
  are in; to compare, run one day with `ATOM_KEEP_THP=1`.
- [ ] **Merge the Glimpse band and strip into one window** (~48 MB). No longer blocked: the voice work on
  `plasmoids/com.viviatech.glimpse/contents/ui/main.qml` has landed.
- [ ] **Basic render loop (one render thread for all windows)** (~260 MB). Needs an A/B test by eye
  at 144/160 Hz for smoothness. Last, so the comparison isn't mixed with the other changes.

## 14. New features

- [ ] **The rest of the taskbar plan** ([docs/taskbar/LEDGER.md](docs/taskbar/LEDGER.md), P4.3 to P6): dragging the
  bar's edge for its size (needs batch 1), more styles, bar buttons for modules.
- [ ] **Stacked effect presets** (after batch 12, so the layers are built once, on the new drawing). Batch 8 gives
  each area one tint, scrim and frost, with a free colour; this would let several effects be stacked and saved as a
  preset. Base: `surface_modifiers.<area>` in `atom/materials.py`, `Prefs.qml`, the Theme page and the taskbar editor.
- [ ] **An Atom lock screen.** Today the lock screen is KDE's. The Look-and-Feel package's lockscreen slot
  (public API) is the natural place for the desk clock, its placement and its depth effect. Lab first.
