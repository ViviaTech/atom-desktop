# Atom Bar: ledger

Progress and handoff for [the plan](README.md). Status: `[ ]` to do, `[~]` in progress (who, date), `[x]` done
(commit), `[!]` blocked (why). Take the first open task of the lowest phase unless the user says otherwise.
Mark it `[~]` before starting; on finishing, `[x]` + commit + one line of notes. Stopping mid-task: add a
**Handoff** note under it (state, next step, traps). Record verified Plasma facts in PLASMA.md.

## Next up

The user picked the editor's Showroom design and gave the go to apply everything live (2026-12-19): P3 is done (the
live bars are Atom bars, Panel Colorizer is gone, released as 2.0.0-beta.1). Unified surface materials & taskbar
docking/size/material rework completed (2026-12-21) — see [MATERIALS_PLAN.md](MATERIALS_PLAN.md) for full details and
verification log. P6 is done (2026-12-22). The editor (P4) is
nested-tested. What's left of P1 is listed under P1.9's handoff.

## P0 Plan

- [x] P0.1 Decide the approach with the user; write README.md, PLASMA.md, this ledger (2026-12-18).

## P1 Container core (beside the live bars; nested only)

- [x] P1.1 Skeleton (commit "Atom Bar: the panel container"). `plasmoids/com.viviatech.bar/` (metadata, main.xml:
  AppletOrder, Layout, Style, StyleOptions; main.qml only connects Plasma to `AtomBar.Bar`), module
  `qml/AtomBar/` (Bar.qml, AppletSlot.qml, model.js, geometry.js). `rice.py install` links it with the other
  plasmoids (generic). `tools/nested/test-atombar.sh` (13 checks): a bottom bar with islands in all three zones
  holding Atom widgets, KDE's digital clock and test widgets; a bar made by Plasma scripting
  (`new Panel("com.viviatech.bar")`, top edge); a widget removed by script; Layout + AppletOrder saved; no
  Plasma background (backgroundHints 0). Bars log `ATOM bar <containment id> {json}` under Shell.debug.
  Notes: widgets without a Layout minimum get a square of the bar's thickness (as KDE does); widgets without
  CanFillArea get `metrics.padAcross` across (4 px by default; the islands style sets 0: Atom's widgets fill
  their island as they do under Colorizer's 0 margins). A widget added with a position lands in the island under it
  (a scripted panel's widgets therefore share one island); without one, a new island at the end of the start zone.
- [x] P1.2 BarModel (commit "Atom Bar: drops and scripted reorders checked nested"). `model.js` (normalize,
  parse, flat, locate, insert, remove, reconcile, fromOrder, reorder, moveIsland, setIslandProps; pure, 17 tests in
  `tests/qml/tst_atombar_model.qml`), Layout/AppletOrder restore + save, `reorderApplets(order)`, added/removed
  widgets, undo of a removal puts it back where it was (`atomPlaceBeforeDeletion`, like KDE's
  `positionBeforeDeletion`), drops call `processMimeData` and land via `Bar.placeAt(x, y)`; the container honours
  KDE's `appletRequestsInhibitDnD`. Nested: a widget dragged as the widget explorer drags one
  (`text/x-plasmoidservicename`, from `tools/nested/drag-widget.qml`) opens a new island in the gap it was dropped
  in; scripting's `Widget.index` (what a layout template's widget order uses) reorders through `reorderApplets`.
  Under Shell.debug the bar logs drag enter / drop / applet added. Left for P4: a drop hint while dragging (KDE's
  container inserts a spacer); what else may go to the stash (the shell host is the first, P1.5).
- [x] P1.3 BarLayout. Done: `geometry.js` (zones, centre pushed aside by start/end, hidden items, fill items share
  the rest, short of room items shrink to their minimum, right-to-left; tests in
  `tests/qml/tst_atombar_geometry.qml`). Islands are corner notches (`cornerStart/End`) only where the bar meets
  the screen's corner (a shorter bar's end islands round all their outer corners). Springs (commit "Atom Bar: islands glide"): `Bar.geo` = the layout's targets,
  `Bar.live` = where things are, one FrameAnimation per bar steps critically damped springs (Rice Spring's
  formula, stiffness 16, ~0.15 s) for every island and widget position and length while anything moves; new
  ones open from nothing at their place; the bar's first 2 s land at once; Tokens.speed 0 = no glide. Slots,
  islandInfo and blurShapes read `live`; the report is logged when a glide ends (`glideFrames`). A vertical bar
  (scripted, left edge) checked nested. The log line stays the report (no Bus report needed so far).
- [x] P1.4 Fitting: the `riceFit` contract read by the container (BarFit's step logic moves in; Glimpse's
  folder step keeps working). `tests/test_barfit.py` adapted. (commit "Atom Bar: fitting and BarContext")
  `geometry.js fitStep()` (BarFit's sum over the islands: riceFit widths, else natural, filling items at their
  least; tested) run in every layout -> `Bar.fitStep` / `fitNeeds`; AppletSlot passes `riceFit` up
  (`fitWidths`). Rice BarFit reads the bar's step on an Atom bar and keeps its own sum on KDE's panel
  (tests/test_barfit.py unchanged: it covers that path). `place()` now shrinks items toward their minimum when
  short of room, in proportion to what they have over it (Qt's layouts did that for Glimpse's pins). Nested: a
  bar shortened between steps 2 and 3 folds the pins, every island stays on it, full length = step 0.
- [x] P1.5 BarContext + `AtomBar.Bars.of(item)`; widgets ported off KDE's GridLayout (BarFit, Claude's
  `islandLiveH`/roof, the launcher's rect, the shell host's `panelLayout`), keeping a fallback for bars
  still on `org.kde.panel` until P3.
  Done: the context is `Rice/BarContext.qml` (in Rice, so widgets need no AtomBar import; it finds an Atom bar
  by its slot's `atomBarSlot` up the parents, else KDE's GridLayout + Panel.qml): atom, container, reach (the
  islands' far side from the screen's edge), docked, island, fitStep, bar. `AtomBar.Bars.of()` is dropped:
  BarContext is that. Ported: BarFit (`fit.context`), Claude (islandLiveH, measure, container, reach), the
  launcher (docked). KDE-panel paths verified nested (test-bar.sh, test-roof-move.sh). On an Atom bar (nested):
  Clawd's roof stands on his island at the screen's edge; the shell host (com.viviatech.shell) sits in the
  stash and loads clean (a stashed widget's PlasmoidItem exists, only its representations aren't built; the
  shell host's work is in its root): its LiquidBar never mounts there (no GridLayout: the style draws), its
  Colorizer freeze finds nothing, its SheetWindow / FloorWindow stay (P3.1 gives them an owner).
- [x] P1.6 Style host + `BarStyle` base type + `qml/AtomBar/styles/islands/` reproducing today's look
  exactly: materials (Material / LiquidGlass, live glass), outline gradient primary -> tertiary across the
  bar, top sheen, hover / attention / popup-open states, the launcher jewel, docked morph + floor
  (DOCK_MS 260). Values come from `atom/panel.py` (island_style, launcher_style, island_overrides,
  bar_looks, floor, BAR_PAD) and LiquidBar.
  Done (commit "Atom Bar: the islands style"): Bar.qml loads `styles/<id>/Style.qml` (built-in) or
  `~/.config/atom-plasma/bar-styles/<id>/Style.qml` (Style config key; a failing style falls back to islands
  with a warning); `BarStyle.qml` = the contract (bar, options, metrics, backdrop, surface, overlay; its header
  says what each gets); `IslandSurface.qml` = one island's geometry, state and `body(ext, corners)` (the notch
  rect run past the screen's edge and the bar's ends). Bar.qml keeps per-island info (`islandInfo`, ListModel
  `islandModel`, t = position along the bar for the outline gradient) and the palette (`RicePalette` on the
  bar's screen). The islands style: metrics (6 px top inset, 6 px between widgets, 16 between islands),
  materials as LiquidBar (LiquidGlass lenses, tinted jewel, live over windows; else the Material field), what
  Colorizer drew on top from `look.js` (numbers copied from panel.py island_style/launcher_style: body, outline,
  sheen, shade, glows; states only for lone widgets and the jewel), the jewel's OKLCh tones from the palette's
  `_bar` (`atom/bar.py colors()`, written by atom/screens.py; C.mix fallback until the next retheme).
  Nested test: at the primary screen's size and scale with its real palette and wallpaper (`ATOM_BAR_MATERIAL`
  forces the taskbar material; the live displayd may tidy palette-Virtual-0.json away mid-run, so the inner
  script copies whole palettes in); bars report island states
  (`states`: e popup open, a attention, h hovered). A widget showing its full representation in the bar is
  `expanded` in Plasma: only a popup counts (compactRepresentationItem set, as Colorizer did).
  Hover checked nested (a lone widget's island lights, the status island's three don't; nested fake input sends
  no leave, so the last hover sticks). Finished with P1.9 (commit "Atom Bar: parity with today's bar"): an Atom
  Island's sheet lights its widget's island like a popup (Island.qml tells its AppletSlot: `sheetOpen()`), a
  widget asking for attention marks its island (both nested), the light theme's shot (P1.9's test with
  `ATOM_PARITY_PALETTE`), a lone KDE clock / show-desktop gets its pad (the style's `metrics.lonePads`; any
  island's own `props.pad` wins). Plasma's own popups (`expanded`) are not seen nested yet. Traps: a PanelView doesn't expose QWindow's `screen` to QML (use the
  `Screen` attached property); a stashed widget is kept out of the window (Bar.addSlot(), 2026-12-22: Plasma still
  makes its item, and one with a slot answered for the visible widget of its kind: tools/nested/test-traymenu.sh).
- [x] P1.7 R1 Blur: the Blur ("clear") material without Colorizer (atom_glass channel, or BlurBehind
  re-applied). Record the answer in PLASMA.md. (commit "Atom Bar: KWin's blur behind the bar") BlurBehind
  re-applied: Atom.Native `BlurBehind.keep` puts the blur back at every frame the window draws (GUI thread,
  `afterAnimating`; KWindowEffects returns at once while the region is unchanged), because PanelView switches it
  off at every re-mask (PLASMA.md). Styles give `blurShapes` (bar coordinates); `qml/AtomBar/BarBlur.qml`
  (loaded by a Loader: no Atom.Native = no blur, the bar still works) maps them into the window. The islands
  style: docked = the whole bar; free = each shown island's body for materials that blur
  (`Prefs.materialBlurs`: Blur, user "live" materials). Nested: the clear material frosts the wallpaper behind
  every island; docked = one shape. The atom_glass route stays open for looks KWin's blur can't give.
- [x] P1.8 Docked state: Plasma's opacity mode mapping (README decision 4) + touching/maximized from the
  Windows singleton; the shell host's Colorizer freeze around the launcher/power page becomes the
  container's own hold. The islands style's docked look: islands flatten (radius 0, no outline, sheen or
  shadow; the jewel keeps its fill), the floor fades in (alpha 0 -> .86, `_floor`), one top hairline, the top
  inset goes (BAR_PAD_DOCKED), DOCK_MS 260 morph; the style gets `bar.docked` + a 0..1 `bar.dock` to ease on.
  Done (commit "Atom Bar: docked"): Bar.docked = Opacity Opaque, or Adaptive and (Plasma's
  PrefersOpaqueBackground hint: a touching window or the on-screen keyboard; or `Windows.maximized[screen]`,
  a lazy TasksModel on the current desktop + activity made by `Windows.watchMaximized()`); held while
  `Shell.holdsScreen(screen)` (launcher not search-only, power page), let go 320 ms after. `Bar.dock` eases
  0..1 over 260 ms. The islands style: insetFar 6 -> 0, radius x (1 - dock), the material / Liquid glass fade
  with 1 - dock, look.js DOCK + the jewel's docked JEWEL values, the floor as the style's `backdrop` (`_floor`:
  colour at .86, the accents' hairline .34 and a white .06 sheen inside it). Nested: maximized -> docked
  (widgets 52 high from y 0), unmaximized -> free, Opaque -> docked with no window, Translucent -> never.
  The hold checked nested (the launcher minimizes the maximized window; the bar stays docked, `held` in the
  report). **Handoff**: left = the FloorWindow for a docked screen the islands left (shell host today:
  P3.1). PanelView's `opacityMode` reads fine from QML through `Window.window` (0 Adaptive, 1 Opaque, 2
  Translucent).
- [x] P1.9 Nested parity (commit "Atom Bar: parity with today's bar"): `tools/nested/test-atombar-parity.sh`, two
  nested screens at the main screen's size and scale: KDE's panel + Colorizer with the rice's looks (as
  test-bar.sh) on the left, the same widgets on the Atom container on the right; the left reports through the
  test probe plasmoid (`tools/nested/plasmoids/com.atom.test.probe`, in the stretch: every widget's rect), the
  right through its own report. Free and docked (a maximized window on each screen) every widget is within 1 px,
  dark and light (`ATOM_PARITY_PALETTE=FILE`; shots `parity-free.png` / `parity-docked.png`, KDE's bar above
  Atom's). Differences kept on purpose (the test names them): KDE's row runs 2 px past both screen ends
  (BAR_PAD -2: its corner islands lose 2 px off-screen; Atom's are whole, everything else 2 px nearer the
  edges on KDE); KDE's widgets are the bar's whole thickness pushed 6 px under the screen's edge (compared where
  they show); docked, KDE's first row is empty (Plasma's layout). Glimpse sized its pins off "window height - 4"
  (= 48, KDE's BAR_PAD): on an Atom bar it reads `BarContext.restReach` (the islands' reach in the bar's resting
  look, `metrics.insetFarRest`), 46: pins 1 px smaller, and they no longer grow when the bar docks.
  `atom/js/bars-configure.js` skips Atom bars (it would have added spacers and a Colorizer to them, and removed
  KDE's clock). `tools/nested/main-palette.sh` finds the main screen's palette for every nested test (they named
  HDMI-A-1). **Handoff**: KDE's own widgets on an Atom bar draw text in the Plasma style's colours: Colorizer's
  foreground override for stock islands (tray, clock) is gone; nested lacks the Rice colour scheme (dark text on
  the dark island), so check live when P3 switches the bars (an Atom-side override would be the style's job).
  The probe's stretch spot shows a faint Colorizer end piece on the reference bar (test-only).

## P2 Bridge and Python

- [x] P2.1 PanelBridge (QML): read PanelView properties live; write through the scripting API (one queue,
  coalesced); focus shortcut via KGlobalAccel. (commit "Atom Bar: PanelBridge") `qml/AtomBar/PanelBridge.qml`,
  one per bar (`bar.bridge`): every window setting as a value (`bridge.js`: names and values = Plasma's
  scripting API's, `thickness` for its `height`), `state` (+ `screen` name, `configuring`, `focusShortcut`),
  `set(values)` validates (refused keys warn and emit `refused`), coalesces changes of one moment into one
  `evaluateScript` (async D-Bus to its own plasmashell; a change made while one is on its way waits for it), emits
  `wrote(result, values)`; `screen` by name (the script finds Plasma's number by geometry). Focus shortcut =
  `Plasmoid.globalShortcut` (PLASMA.md). Bus topic **`atombar`** (not `bar`: kwin/rice_islands posts that one):
  `{bar: containment id | "all", op: "set", values}`; P2.2 adds its ops there. Reports carry `panel` (the
  bridge's state). Pure tests `tests/qml/tst_atombar_bridge.qml`; nested: three posts at once = one script, a
  bad key refused, top edge + 44 + translucent + shortcut, KDE's side changing `hiding` read back, all back.
  Left for P4: what the focus shortcut does on an Atom bar (KDE's panel focuses its first widget; the bar has no
  key walk yet).
- [x] P2.2 `atom/bar.py` + `rice.py bar` (commit "Atom Bar: atom/bar.py and rice.py bar"). Templates = islands
  of widget PLUGIN names (`default_template()` = today's bar: launcher jewel | pins ... meters | status (+tiling)
  | clock, the shell host stashed; `check_template()`, `template_of(bar)`). Scripts `atom/js/atombar-list.js`
  (every panel on a present screen, kind atom|kde, Atom bars with Layout/Style/StyleOptions),
  `atombar-layout.js` (create on a screen/edge or re-lay bar ID: widgets reused by plugin first come, missing
  ones added with config, a new Glimpse copies the main screen's pins, unnamed ones STASHED never removed; writes
  Layout + AppletOrder (+ Style), reloadConfig), `atombar-config.js` (container keys on Atom bars). CLI: `rice.py
  bar` (list), `bar style [--bar ID|all] [NAME]` (a material NAME keeps the old taskbar-material alias; bar
  styles win a shared name; `--bar` = bar styles), `bar layout [--bar ID] [default|FILE]`, `bar set [--bar
  ID|all] KEY=VALUE...` (window settings over the Bus to each bar's bridge), `bar new [--screen] [--edge]
  [--thickness] [--style]`, `bar gpus` unchanged. R5 settled: scripting config writes reach the running bar
  (PLASMA.md). Fixed on the way: an unknown style left the bar with NO style (the fallback looped through
  styleId while the Loader's source was being set: now deferred). Reports carry the style `options` and log on
  their change. Tests: `tests/test_bar.py` (the scripts against `tests/scripting/plasma.qml`, a stand-in for
  the scripting API; the CLI with bars() stood in); nested: a template re-lays the running top bar, Style
  "nope" + StyleOptions reach it (falls back to islands), back. Moved on: `bar edit` is P4's editor, `bar
  convert` is P2.4's migration.
- [x] P2.3 Screens, install, doctor (commit "Atom Bar: screens, Add Panel, doctor"). `atom/bar.py` ensure()
  (reconcile, via `panel.ensure_bars`): Atom's bars are in charge once the MAIN screen's bar (Plasma screen 0) is
  one (no setting: P3's conversion flips it; until then KDE's path runs as before); then bars on present screens
  take their screen's thickness and a screen with no bar gets one LIKE THE MAIN ONE (its islands, style, style
  options; today's template when the main has no layout). Settings `bar.new_screens` (default true) turns that off;
  registry `~/.local/state/rice/bars.json` {made: {display id: containment}, declined: [display id]}: a bar Atom
  made whose containment is gone was deleted on purpose, that display gets none again (to undo: delete it from
  declined, or Add Panel). `layout_template()` -> `~/.local/share/plasma/layout-templates/com.viviatech.bar.taskbar`
  ("Atom Taskbar" in Add Panel; `rice.py install` writes it; installed live 2026-12-19 with the container link).
  Each bar posts its health on the Bus (`atombar:<id>` {style, wanted, failed, islands}); doctor: bar counts, a
  screen without a bar, an Atom bar not running, a style that didn't load, the template. Fixed on the way
  (Atom.Native Bus): values set from QML stayed QJSValues, so every `Peek` of them read "" (rice_islands never knew
  which screens the launcher covered: test-cover.sh's 4 failures; pad.py's startup read): now plain values, scalars
  Peek too (`tests/test_bus.py`, skipped in CI: no Atom.Native build there). Tests: tests/test_bar.py (Ensure,
  AddPanel); nested `tools/nested/test-atombar-screens.sh` (12 checks). Moved to P3.3: migrate.py entries (legacy
  `bar.style`, Colorizer state) can only go once Colorizer does. Left for P4: an Atom bar's own thickness (today
  every bar follows its screen's UI size, as KDE's do here); copying a widget's config to the new screen's bar (only
  Glimpse's pins are copied; P2.4 needs a config-group copy anyway).
- [x] P2.4 R4 Migration routine (commit "Atom Bar: converting KDE's panel"). `atom/bar.py` plan_convert() (islands =
  widget groups between spacers; expanding spacers part the zones: one group -> start, two -> start/end, three or
  more -> the middle ones centre; islands named by content: launcher, pins, meters, status, clock, else the first
  widget's name; a lone launcher = `{"role": "jewel"}`; Colorizer and spacers go, the shell's host goes to the
  stash; min/max lengths only with lengthMode custom), convert() (backup of appletsrc + plasmashellrc to
  `~/.local/state/rice/backups/bars-<time>/`; atombar-create.js = a new Atom bar with the panel's window settings;
  once its health is on the Bus, Bus op "adopt" makes the BAR take the widgets with Plasma's own panel-to-panel move,
  so ids, config and shortcuts stay; then its Layout/AppletOrder/Style; the old panel removed; op "rehome"), undo()
  (plasmashell stopped, the backup copied back, started). CLI `rice.py bar convert [--bar ID]` prints the plan,
  `--yes` does it, `--undo [DIR]`. Copying config by scripting was tried first and dropped: writeConfig of a string
  to a StringList key gives ONE item live (Glimpse lost its pins; PLASMA.md). Moved widgets lose their window with
  the old panel's: AppletSlot re-parents them (PLASMA.md "Moving a widget"); the report's `lost` lists any that
  didn't. Atom.Native `MimeData` (new). Tests: tests/test_bar.py (ConvertPlan, Convert); nested
  `tools/nested/test-atombar-convert.sh` (14 checks: plan, conversion, ids/config/shortcut kept, the window, undo).
  Live dry run of bar 23 reads right (launcher jewel | pins ... meters | status | clock; keys Meta+U, Meta+V).
  Not covered: applet ids used outside Plasma's files (none found in Atom's state; a user's own scripts may).

## P3 Switch and remove Panel Colorizer

- [x] P3.1 R8 (commit "Atom Bar: the shell's surfaces belong to the screen"). The shell's surfaces (sheet, power
  overlay, game menu) are `Atom.Shell`'s: one `qml/Atom/ScreenSurfaces.qml` per screen (a ListModel of screen names:
  a hotplug adds or removes one, the others stay), made once a host calls `Shell.host()` (every Atom bar; the shell's
  host widget on KDE's panel) and torn down at `aboutToQuit` (left to the engine's teardown, the keyboard's keys
  printed thousands of TypeErrors: test-sheet/power/calendar failed on them). A screen with no bar or two bars has
  exactly one set; they live through conversions. The bar's own floor: an Atom bar on the bottom edge makes its
  FloorWindow (Bar.qml; the host widget keeps one only on KDE's panel), so the host widget has nothing left on an
  Atom bar: `plan_convert` and `default_template` drop it (its LiquidBar / Colorizer parts go in P3.3). Found on the
  way: a converted bar didn't reserve its strip (PLASMA.md "Which panel reserves space"): convert() now makes it.
  Nested: test-sheet, test-surfaces, test-power, test-gamemenu, test-calendar, test-cover, test-osk, test-atombar,
  test-atombar-screens, test-floor (KDE's panels, and `FLOOR_BARS=atom`: both converted; the window's bottom checked),
  test-atombar-convert (15 checks: the clock's calendar opens after the conversion).
- [x] P3.2 Convert the live bars (commit "Atom Bar: the live bars converted"). Done live 2026-12-19 with the user's
  go: panels 23 / 96 / 90 / 216 (1440p, 4K, laptop, TV) are Atom bars 233 / 234 / 235 / 236, ~3 s each, widgets kept
  with their ids, config and shortcuts (Meta+U, Meta+V). Backups `~/.local/state/rice/backups/bars-20261219-1240*`
  (the first, `-124027`, is the all-KDE state: `rice.py bar convert --undo DIR`). `rice.py doctor` clean (4 Atom,
  0 KDE's). Found: rice.py took `--screen` for itself, so `bar edit|new --screen` acted on the default bar: it's
  handed on now (tests/test_bar.py). The editor opened live on the TV (room of four screens, shelves, deck).
- [x] P3.3 Remove Colorizer (commit "Atom Bar: Panel Colorizer removed"). `bar.ensure()` is always in charge: it
  converts KDE panels carrying Colorizer (Atom's bars from before 2.0; the main screen's first, the main bar's style
  and options carried over), leaves KDE's own panels alone and gives screens without a bar an Atom bar
  (`atombar-ensure.js` reports each KDE panel's `colorizer`). `atom/panel.py` slimmed to the scripting helper, the
  widget ids, the meters' widgets (`bar.add_meters()` puts a turned-on module's meters onto every Atom bar), the
  thickness and the floor. Gone: `panel/build.py`, `atom/js/{bars,bars-configure,bars-new,colorizer-apply}.js`,
  `atom/data/colorizer-preset.json`, `qml/Atom/LiquidBar.qml` (the islands style draws the materials),
  `screens.restyle_bars`, the `colorizer` capability and the `islands` native module (caps, modules, doctor, Atom
  Settings), Colorizer in `requirements.json` (kept in credits.json, without a package). The shell's host widget is
  `Shell.host()` only (for Atom's widgets on a KDE panel of the user's). `migrate.py` state 5 removes
  `state/colorizer` and `cache/colorizer`. Tests: tests/test_bar.py (ensure: KDE's own panel stays, old bars switch
  main first), golden `bar-colours` (replaces `islands`). Nested: `tools/nested/atom_bars.py` converts the old-style
  bars `bar-applets.sh` writes (test-floor, test-horizon, test-roof-move, showcase); `test-bar.sh`, `bar_looks.py`
  and `test-atombar-parity.sh` (KDE + Colorizer vs Atom) deleted, their job done.
  Found on the way: a new bar's window can map on another output than its screen (three nested screens: the main
  screen's converted bar drew on the first output): `bar.settle_screen()` moves every new bar through another screen
  and back once it runs (PLASMA.md "A new panel's window"); test-roof-move passes again. `rice.py doctor` hints at
  `bar convert` when the main screen's bar is KDE's (a fresh install keeps KDE's default panel until then).
- [x] P3.4 Docs (README "The Taskbar", ARCHITECTURE "The bar", AGENTS, CHANGELOG) in P3.3's commit; released as
  v2.0.0-beta.1 (2026-12-19). Updates convert old bars after the restart: the updater restarts displayd, whose
  first reconcile runs `bar.ensure()`.

## P4 Editor

- [x] P4.0 Lab design (lab commit "Taskbar editor: round 1"): 1 Lift, 2 In place, 3 Showroom. The user picked
  **Showroom** (2026-12-19: "by far the best... less clutter, more organized, easily expandable") and asked to
  build it, then apply everything live. README 4.7 describes what was built.
- [x] P4.1 Doors (commit "Atom Bar: the taskbar editor"): "Edit Taskbar…" in the bar's context menu, KDE's configure
  action hidden (re-hidden on every immutability change: Plasma resets it), "Classic panel settings" in the deck
  (KDE's dialog), a click on the bar in Plasma's edit mode (ends it), `rice.py bar edit`, Bus op `edit`.
- [x] P4.2 Canvas: select, drag widgets/islands (tags), new island by gap, remove by drag-off or Delete/Y, undo stack.
- [x] P4.3 Deck: Styles (cards, live preview), Material, Bar (PanelBridge), the Widgets shelf
  (atom/widgets.py catalog; Get new), the selection (widget / island props), the room (screens, edge moves), history.
  2026-12-22: "Copy to every screen" in the Bar tab (`rice.py bar copy`: islands, style, options, Plasma's settings; the
  others keep their size and stash what the source hasn't); saved looks keep each bar's look (`atom/bar.py look()`: never
  its widgets); the switches for every screen live in the Theme page (P4.6).
- [x] P4.4 Direct manipulation: edge/screen moves on the room's cards; the bar's inner edge dragged for its size, its
  ends for its length (2026-12-22): EditorWindow `edgeAt/sizeGrab/sizeTo/sizeDrop`, Bench's grips + ghost, `edit.js
  sizeAt/lengthAt` (pure, tested). Plasma's window settings are in the undo history too (`Editor.setWindow`,
  `windowNow()` = Plasma's state + what's still on its way). The screens' own sizes: `rice.py bar catalog` `sizes`.
- [~] (Claude, 2026-12-19) P4.5 Keys walk + hints done (nested). Left: a nested run with the uinput pad
  (tools/nested/pad.py; Atom.Native Gamepad sends keys, `north` = remove).
- [x] P4.6 (2026-12-22) Theme page `Editing [screen] → Taskbar` (`StudioTaskbar.qml`, data `atom/bar.py page()`): style
  cards (`StyleMini.qml`, the deck's too), the style's options, its size and GPU rings (from Desktop), "Follow the pointer",
  "A bar on new screens", "Copy to every screen", and Edit taskbar (`rice.py bar edit --screen`). Atom Settings: a part
  of the Theme door and a search entry. Off "Follow the pointer" = settings `bar.follow` -> `Shell.updateCover()` puts
  `every` in the Bus state "cover" -> rice_islands shows every uncovered bar and says so (`Shell.barShown`). Nested:
  `test-bar-copies.sh`.
  **Handoff (P4)**: code `qml/AtomBar/Editor.qml` (session, catalog, history, finish), `qml/AtomBar/editor/`
  (EditorWindow = stage, focus, keys, holding, bringing; Bench, Room, WidgetShelf, Deck, DeckRow, Hints; edit.js pure
  moves), `atom/widgets.py`, `rice.py bar edit|catalog`. Traps: parts take the window as `host` (never `win: win`, a
  self-binding); Rice exports `M` (Motion), so model.js is `L` here; ids vs properties (the room part is `roomView`,
  the window has a `room` rect); a delegate role named `enabled`/`scale` shadows Item's (renamed `live`, `fit`);
  MouseAreas, not TapHandlers, where a click could land twice. Nested: tools/nested/test-atombar-editor.sh.

## P5 Styles

- [x] P5.1 `qml/AtomBar/styles/README.md` contract; user styles in `~/.config/atom-plasma/bar-styles/` (2026-12-22).
  `GlassStyle.qml` = what the islands style drew, with its shapes as properties (`corner`, `flush`, `whole`,
  `plateCorner`, `plateInset`). A style's `options` show in the deck (`Editor.setOption`, StyleOptions; a key two styles
  share keeps its choice). A style's Plasma settings come with it and go with it (`edit.js styleWindow()`,
  `atom/bar.py style_window()`; a new bar gets them at creation).
- [x] P5.3 bubbles, P5.4 full, P5.5 drawer (2026-12-22, nested `test-bar-styles.sh`; the user hasn't seen them live).
  P5.2 notches dropped (README 4.3). What a widget draws along its island's outline asks BarContext (`radius`, `notch`,
  `inset`, `cornerStart/End`: the launcher's ring); what stands on a bar in a window of its own asks `hides` (Clawd
  leaves the roof of a bar that slides away). `rice_islands` counts short bars too (wider than twice their height);
  FloorWindow keeps to the bar's own stretch and to styles that dock. Not checked: that a hidden drawer comes back for
  a pointer at the edge (KWin's, not reachable with the fake pointer), a drawer on vertical edges.

## P6 Parts

- [x] P6.1 Generic button widget + module manifest `ui.bar_buttons` (2026-12-22, nested `test-bar-buttons.sh`).
  `atom/buttons.py` (Atom's own: clipboard, theme, settings, overview; then every module's), `com.viviatech.button`
  (config `button` = "module/id"; finds its declaration in the palette's `_buttons`), live state = a `BarButton` file
  (`qml/Atom/buttons/`: the room's lights, TV focus). Templates and the shelf name one `com.viviatech.button#module/id`
  (`buttons.named()`), so a new screen's bar gets the same ones. A button opening a panel claims it on its screen
  (`Shell.take/taken`): the status island drops its bulb there. Opt-in: the default bar is as it was.
- [x] P6.2 Control Center alternatives (2026-12-22, nested `test-quick.sh`). `Control.qml` has a light version (kind
  `quick`: one column of the same parts; "All controls" opens kind `control` with `args.from: "quick"`, and an Island counts
  a panel that came from its own as its own: lit, and a click closes it). Two ways to it: the widget
  `com.viviatech.quick` (glyphs, no tray; wheel = volume) and the status island's setting `panel`. Both draw
  `qml/Atom/SystemIsland.qml`; `Shell.statusIsland(screen)` finds whichever a screen has. Roles (`X-Plasma-Provides`):
  `com.viviatech.systemcontrols` for those two, KDE's own for the clock (`org.kde.plasma.time`/`.date`) and the rings
  (`org.kde.plasma.systemmonitor`). Plasma's swap keeps the place, the island and the shortcut (hence Quick's own
  Meta+V handler). The `alternatives` action is only made visible as a widget's menu is about to show:
  `AppletSlot.alternatives()` asks for it, and the deck lists it only then.
- [x] P6.3 Meters, arrangements, the global theme's layout (2026-12-22, nested `test-meters.sh`, `test-bar-layouts.sh`,
  `test-atombar-screens.sh`). `com.viviatech.network` (ksystemstats; the ring is on a log scale) and
  `com.viviatech.storage` (`df`, `disks.js`) draw with Rice's `RingGlyph` / `HistoryGraph`, shared with sysstats; history
  lives in `Shell.meters`, so it survives a widget. Arrangements = `atom/bar.py arrangements()` (Atom's, Centred, Quiet, a
  style's own `layouts`; a style's `layout` names the one it goes well with): the editor's Bar tab runs `rice.py bar
  layout --bar ID NAME` and takes the answer as one undo step; what is left out goes to the stash, and `bringIn`
  takes a stashed widget of the same kind before it makes a new one. The global theme: `lnf/com.viviatech.rice/contents/
  layouts/` loads the Atom Taskbar template (Plasma's `loadLookAndFeelDefaultLayout`, a new profile's first start).
  A widget's shelf glyph is its metadata's `X-Atom-Symbol`. AppletSlot switches Plasma's tooltip area off while a sheet
  is open.

## Decisions log

- 2026-12-18: the approach, ownership, islands as data, every item an applet, one door, the editor owns
  KDE's window settings too (README section 3).
- 2026-12-19: the editor is the lab's Showroom (the real bar as the workbench; room of screens, Widgets shelf, deck).
  The user: apply everything to the live setup once it's built (convert, remove Colorizer, release).
- 2026-12-19: Atom draws, KDE runs (Gemini's suggestion, the user's call; AGENTS.md section 1, README decision 10):
  looks never touch Plasma, Plasma only through the adapters (tests/test_boundaries.py); the bar is the edge strip
  on purpose (R2 settled: no click-through gaps; room = the drawer style; other shapes on Atom's own surfaces).
