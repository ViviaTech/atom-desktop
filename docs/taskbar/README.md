# Atom Bar: the taskbar rework

The plan for Atom's taskbar: what we are building, why, how it fits together and in which order. Read this
first, then [LEDGER.md](LEDGER.md) (what is done, what is next, handoff notes) and [PLASMA.md](PLASMA.md)
(facts about Plasma's panel, verified against its 6.8.4 sources). Agents: work from the ledger, keep it
current, and never change a decision below without the user's OK (log it under "Decisions").

## 1. Goal

A taskbar as flexible as Plasma's panel and as bold as Atom: many bar styles (islands, notches, floating
bubbles, full taskbar, drawer, and wild ones later), lots of options, more widgets (like the Claude and Gemini
meters), more buttons (like the room light), lighter alternatives to the Control Center, and ONE editor on the
bar itself where all of it is changed live, with a mouse, keys or a controller.

Nothing a Plasma user can do with a panel today may be lost: any widget (KDE's, third party, Atom's), any edge,
vertical bars, several bars, auto-hide, the widget explorer and the KDE Store, per-widget settings and
shortcuts, keyboard focus and accessibility, scripting, layout templates.

## 2. The approach in one paragraph

A Plasma panel is three layers: the **window** (plasmashell's PanelView: edge, size, strut, visibility,
floating), the **container** (`org.kde.panel`, KDE's QML that lays out the widgets and runs edit mode) and the
**widgets** (plasmoids). Atom keeps Plasma's window and every widget, and **replaces only the container** with
its own: `com.viviatech.bar`. Plasma lets anyone write a panel container (a QML package with
`X-Plasma-ContainmentType: Panel`; no compiled code, so no rebuild after Plasma upgrades). The Atom container
knows islands natively, draws them through bar *styles*, and hosts Atom's editor. Panel Colorizer goes away.
This is the same move as Atom Settings: wrap what Plasma provides, in Atom's style, with Atom's extras.

Rejected (2026-12-18): Atom drawing its own bar windows outside Plasma's panel. Full freedom, but it loses the
whole widget ecosystem (KDE's own Task Manager, Pager, Global Menu, KDE Connect... and the Store) plus every
panel feature listed above, which would all need rebuilding.

## 3. Decisions (2026-12-18, with the user)

1. **Atom container** replaces `org.kde.panel` on Atom's bars; Plasma's PanelView and any widget stay.
2. **Panel Colorizer is removed** (presets, config, the dependency). Atom draws everything itself.
3. **One owner per setting.** Plasma owns the window settings (edge, alignment, length, size, visibility,
   opacity, floating, screen, focus shortcut) and each widget's own settings. Atom owns the look and the
   structure: style, style options, islands, material, colours (the look: `qml/Atom/look/`). Atom's editor writes Plasma's settings
   through Plasma's own interface and never keeps a copy. Atom stops re-forcing thickness, floating and
   widget order on every screen change: it sets Plasma's values only when it creates a bar or when the user
   picks a style. After that, the user's changes stick.
4. **Styles interpret Plasma's options instead of fighting them.** Each style declares which Plasma options
   it honours (`honours` in its `style.json`) and what they mean for it; the editor shows only those. The
   built-in mapping:

   | Plasma option | Built-in meaning |
   |---|---|
   | Opacity: Adaptive / Opaque / Translucent | docks under a touching or maximized window (today's look) / always docked / never docked |
   | Floating: Disabled / Applets only / Panel and applets | one surface / islands on the edge / islands lifted off the edge |
   | Visibility: Auto hide (+ Dodge) | the base of the drawer style |
   | Position, alignment, length, size | the layout follows them, any edge, vertical too; size nudged 1-2 px only so edges land on whole pixels |

5. **Islands are explicit data**, not "widgets between spacers": a bar is `zones -> islands -> items`.
   Zones are start / center / end along the bar (top / middle / bottom when vertical). Islands carry open
   props that styles read (shape, behaviour, overrides), so wild ideas fit without a format change. KDE's
   spacer widgets still work as plain spacing inside an island.
6. **Every item on a bar is a Plasma widget** (applet). That keeps KDE's per-widget settings, "Show
   Alternatives", the Store and scripting working. Atom's buttons are ONE generic Atom widget configured by
   id (modules declare buttons in their manifest; no widget per button). Applets on the bar but in no island
   sit in the **stash** (hidden: a disabled module's widget).
7. **One door: Atom's editor, on the bar.** Right-click "Edit Taskbar" replaces KDE's "Show Panel
   Configuration"; Plasma's global edit mode, the Theme page and Atom Settings all open the same editor. What the bar looks
   like has its own one door since 2026-12-24, the look deck; the editor keeps where things are, and leads there. KDE's
   own Panel Settings dialog stays reachable from inside the editor ("Classic panel settings"), and both
   always agree because they write the same values.
8. **The editor takes over KDE's window settings now**, not later: the deck has the full Panel Settings
   (edge, alignment, length, size, visibility, opacity, floating, focus shortcut, screen, clone, delete).
9. Design of the editor goes through the Atom lab first (the user's rule: `~/.claude/notes/design-lab.md`
   for Claude; the lab is `~/Projects/personal/atom-lab`). The user picks between variants.
10. **Atom draws, KDE runs** (2026-12-19, AGENTS.md section 1). The bar's looks never touch Plasma: styles and
    the editor read the bar's own properties and BarContext, Plasma is reached through PanelBridge and
    `atom/panel.py` only (`tests/test_boundaries.py`). **The bar is the edge strip, on purpose:** PanelView
    takes input across the whole strip and Atom accepts it (R2). Wanting clicks through the gaps means wanting
    room for apps: that is the drawer style. Shapes that leave the strip are drawn on Atom's own surfaces (the
    sheet, overlays like Clawd's roof), never by cutting the panel window. Only Plasma itself changing would
    reopen the choice of host.

## 4. Architecture

```
plasmashell
 └─ PanelView (Plasma's window: edge, size, strut, visibility)   <- read live, written via PanelBridge
     └─ com.viviatech.bar (Atom container, plasmoids/com.viviatech.bar)
         ├─ BarModel      zones -> islands -> items (+ stash), saved in the container's config
         ├─ BarLayout     places islands and items from widget size hints + the style's metrics
         ├─ BarStyle      a style plugin: metrics + the surfaces it draws (per island, whole bar, overlay)
         │   └─ Material  the screen's taskbar material (existing system, atom/materials.py)
         ├─ BarContext    what widgets may ask: their island, thickness, edge, docked, fit step, editing
         ├─ Editor        canvas layer on the bar + the deck (a sheet) + PanelBridge
         └─ widgets       any applet: Atom's, KDE's, third party
```

QML lives in a new module `qml/AtomBar/` (`import AtomBar`; `qml/` is already on plasmashell's
QML_IMPORT_PATH). The container package `plasmoids/com.viviatech.bar/` stays thin: `main.qml` builds the bar
from `AtomBar` types. Python lives in `atom/bar.py` (replacing most of `atom/panel.py`).

### 4.1 The container (`com.viviatech.bar`)

- QML-only package, `metadata.json` with `X-Plasma-ContainmentType: Panel`, `NoDisplay: true`,
  `X-Plasma-API-Minimum-Version: 6.0`. Root item: `ContainmentItem` (public, `org.kde.plasma.plasmoid`).
- Asks for no Plasma background (`Plasmoid.backgroundHints = NoBackground`): Plasma's Panel.qml then draws
  no Plasma Style panel SVG, whatever Plasma Style is active.
- Handles `Containment.onAppletAdded/Removed`, drops (`processMimeData`, the widget explorer's drags),
  `reorderApplets(order)` (called by Plasma scripting), keeps KDE's `AppletOrder` key in sync with the flat
  order so Plasma tools and scripts still see a sane order.
- Hides KDE's `configure` internal action and offers "Edit Taskbar" instead; triggers the hidden action for
  "Classic panel settings". In Plasma's global edit mode, a click on the bar opens Atom's editor.
- KDE's own container (GPL-2.0-or-later, see PLASMA.md) is the reference; Atom is GPL-3.0, so borrowing
  pieces is allowed with their SPDX attribution kept. Prefer writing our own.

### 4.2 The model (container config, `main.xml`)

- `AppletOrder` (String): KDE's flat order, kept in sync.
- `Layout` (String, JSON):
  ```json
  {"version": 1,
   "zones": {"start":  [{"id": "launcher", "items": [41], "props": {"role": "jewel"}},
                        {"id": "pins", "items": [42], "props": {}}],
             "center": [],
             "end":    [{"id": "meters", "items": [44, 45, 46], "props": {}},
                        {"id": "status", "items": [47, 48, 49], "props": {}},
                        {"id": "clock", "items": [50], "props": {}}]},
   "stash": [43]}
  ```
  Items are applet ids. Island `props` is an open dict: styles read what they know and ignore the rest.
- `Style` (String): the style id. `StyleOptions` (String, JSON): the style's options for this bar.
- The bar's material is the screen's taskbar material (`atom/materials.py`, per display); a per-bar
  override can come later as a style option.
- Live changes from outside (rice.py, the Theme page) go to the container over Atom's Bus (topic `bar`), not
  by writing the config behind its back: Plasma scripting's writeConfig doesn't notify a running QML config.

### 4.3 Styles (plugins, same pattern as materials and selectors)

- Built-ins in `qml/AtomBar/styles/<id>/`, user styles in `~/.config/atom-plasma/bar-styles/<id>/`. The
  contract: `qml/AtomBar/styles/README.md`.
- `style.json`: `id`, `name`, `description`, `honours` (Plasma options it uses), `panel` (Plasma values it
  sets when picked: floating, floatingApplets, lengthMode, alignment, visibility, opacity, size factor),
  `options` (a schema the look deck renders: key, type bool|enum|real|role, default, label, range), `island`
  (island prop defaults and schema).
- `Style.qml`: a `BarStyle` (base type in AtomBar with today's defaults, so a style overrides only what
  differs). Inputs: the BarContext (edge, horizontal, thickness, length, floating, opacity mode, visibility,
  docked 0..1, revealed 0..1 for drawers, editing, palette, material, the islands with their rects, items,
  props and states hovered / attention / popup open, the options). Outputs: metrics the layout uses
  (padding along and across an island, gap between islands and zones, edge inset: 0 = flush notch, > 0 =
  lifted, island thickness), and components: `surface` (one per island, under its items), `backdrop` (one per
  bar: a full taskbar, the docked floor), `overlay` (one per bar, above the items).
- Built-ins (2026-12-22): `islands`, `bubbles`, `full`, `drawer`, all on `GlassStyle.qml` (materials, jewel, states,
  docking plate, blur); each only says its shapes and options. `notches` was dropped: the islands are notches already; a
  version with flared feet needs materials that can take any outline.
- Motion: Rice Spring (critically damped) for every geometry change; calm and gradual (the user's taste).

### 4.4 Layout

- Each island's length = its items' sizes (applet Layout hints) + the style's padding; zones placed start /
  center / end with the style's gaps; vertical bars and right-to-left handled from the start.
- Fitting: widgets publish `riceFit` (their length along the bar at steps 0..4, see `qml/Rice/BarFit.qml`); the
  container picks the first step that fits, on any edge. Pins that don't fit fold into a folder (step 3). If even the
  last step is too long (a very thick bar on a short edge), everything is drawn smaller (`squeeze`, down to 0.6).
- Size: what's on the bar grows with its thickness (`Bar.grow`: the thickness over what the screen's size asks); panels
  keep the screen's size.
- On the left or right edge a widget is one icon wide and its parts stand under each other: the clock on two lines,
  meters as rings only (their names and numbers in the hints), marks of open apps on the screen's edge side.
- Panels and message cards stand beside a bar on a side (`Shell.sideBars`), under one at the top.
- Geometry is reported on the Bus (for nested tests) instead of screenshot diffs.

### 4.5 BarContext: the API for widgets

Widgets get `AtomBar.Bars.of(item)` -> the BarContext of the bar they sit in: their island (rect, index,
first / last / only), thickness and live island height, edge, horizontal, docked, editing, fit step, the
style's metrics. On the bar a widget draws at `pal.uiScale * ctx.grow` (its panel at `pal.uiScale`); `ctx.upright` says
the bar stands on a side; `ctx.padStart` / `padEnd` are the room to leave at its ends. It replaces today's reach-ins into KDE's private GridLayout (`qml/Rice/BarFit.qml`,
`qml/Atom/LiquidBar.qml`, `plasmoids/com.viviatech.shell`, the Claude widget's `islandLiveH`, the launcher's
rect), which break whenever KDE changes its container.

### 4.6 PanelBridge: Plasma's window settings

- Reads live from the container's window (`Window.window` is the PanelView; its Q_PROPERTYs notify:
  thickness, length, minimumLength, maximumLength, offset, alignment, lengthMode, visibilityMode, opacityMode,
  floating, floatingApplets, screenToFollow, userConfiguring; edge = `Plasmoid.location`).
- Writes through Plasma's documented scripting API (`panelById(id).<prop> = ...` over
  `org.kde.PlasmaShell.evaluateScript`: location, alignment, offset, lengthMode, length, minimumLength,
  maximumLength, height, hiding, floating, floatingApplets, opacity, screen). The same calls from Python in
  `atom/bar.py`. Focus shortcut: the bar applet's own `Plasmoid.globalShortcut` (scripting has none for a
  containment; PLASMA.md). Never write PanelView properties directly and never
  touch Plasma's private shell QML.

### 4.7 The editor ("Edit Taskbar")

The user's brief: one door, on the bar, "go wild and bold". Designed in the lab (`studies/taskbar-editor.html`,
round 1); the user picked **Showroom** (2026-12-19: "by far the best... less clutter, more organized, easily
expandable"). Built: `qml/AtomBar/Editor.qml` (the session, singleton) + `qml/AtomBar/editor/`.

- **Doors** (all open the same editor): the bar's right-click "Edit Taskbar…" (KDE's configure action is hidden on
  Atom bars); a click on the bar in Plasma's global edit mode (ends the edit mode); `rice.py bar edit [--bar ID |
  --screen NAME]` (Bus `atombar` op `edit`; no bar named = where the islands are). The Theme page's
  Taskbar section leads there too (Arrange what's on it), as does the look deck (Fine tune, This taskbar: Arrange it), and Atom Settings to that section. Locked widgets: the editor refuses.
- **The stage.** Shell kind `bareditor` (solo, like the power page): the screen's windows step back
  (`Windows.clear/restore`), the islands stay on that screen (`rice_islands` reads Bus "cover" `{screens, pin}`), and
  one layer-shell overlay (`editor/EditorWindow.qml`) covers everything but the bar's strip with the screen's
  launcher material. It takes all input, including over the bar: real widgets get no clicks while editing.
- **The workbench is the real bar.** It shows through live; the editor draws over it (`Bench.qml`): the caption
  ("The 1440p's taskbar · N islands · style · material", Undo / Redo / Done), the zones' names, a tag per island
  (named by role or its widgets; drag a tag to move the island), rings for the pointer, the keys' focus and the
  selection, an empty centre's "+" slot, the dragged thing. Moves are computed on the layout without the moved
  thing (`editor/edit.js`, pure, `tests/qml/tst_atombar_edit.qml`): drag a widget along the bar (in a gap = a new
  island, over an island = joins it, far off the bar = removed), drag an island between zones.
- **Around it** (each part takes the window as `host`):
  - the room (`Room.qml`): every screen as a card with its wallpaper and its bars drawn small; a click switches the
    editor to that screen's bar; lit edges move the bar there (PanelBridge `location` / `screen`).
  - the Widgets shelf (`WidgetShelf.qml`, `rice.py bar catalog` = `atom/widgets.py`: Atom's widgets, the modules'
    (an off module's widget turns the module on), the buttons (`atom/buttons.py`: one widget, `com.viviatech.button`,
    whose config says which; Atom's own and the modules' `ui.bar_buttons`), KDE's and others' (Qt plugin metadata read from the ELF note for
    compiled ones), "Get new widgets…" = KDE's store). Click or drag a widget onto the bar: Plasma makes it as the
    widget explorer's drop does (`processMimeData`), `Bar.placeNext` puts it where it was asked, and it's held.
  - the deck (`Deck.qml` + `DeckRow.qml`): tabs Bar (the arrangement; Plasma's window settings, only those the style
    honours; "Classic panel settings" opens KDE's dialog; back to how it was; delete the bar with a second press), Look (its
    style, and "Try its look on…": the look deck, ARCHITECTURE.md), and the selection (a widget: its settings, alternatives, an
    island of its own, remove; an island: its role chips from the style's island schema, its zone, its widgets,
    remove).
- **The bar's own edges**: a grip on its inner edge (drag it for the size; it catches on the screen's own) and on its
  ends (the length: a bar that fills stays in the other corner, a centred one grows both ways, end to end fills
  again). A ghost of the bar and its measure (the size in ×, as everywhere) follow the drag, Esc drops it, Plasma gets the
  values on release. Only what the style honours. For keys and the pad the length is in the deck, the size in the look deck: a
  size chosen there counts for a bar made bigger by hand too (`bar.take_size()`).
- **History**: every change is a snapshot (layout, style, options, Plasma's window settings); undo/redo (Ctrl+Z, Ctrl+Shift+Z / Ctrl+Y, the
  buttons). Removed widgets wait in the stash while editing (instant undo) and leave at Done through Plasma's own
  "remove" (KDE's notification still offers Undo); one brought in and removed again is destroyed.
- **Controller and keys first**: arrows walk the bar (Up: a widget -> its island -> the shelf, room or deck above
  it), Enter/A grabs, arrows move it, Enter/A drops, Esc/B puts it back; Menu/X = options in the deck; Delete/Y
  removes; Tab/LB/RB the deck, then its tabs; Esc/B steps back, then Done. Hints (`Hints.qml`) show only the input in use.
- Nested: `tools/nested/test-atombar-editor.sh` (42 checks). Logs under Shell.debug: "ATOM editor {state}",
  "ATOM editor open|done|bring|catalog|run".
- Not yet: RTL.

### 4.8 Python and the rest of Atom

- `atom/bar.py`: the default layout (today's islands: launcher | pins ... meters | status | clock), create a
  bar (`new Panel("com.viviatech.bar")` + widgets + Layout), convert a KDE panel (asks first), read/write
  layouts, Bus commands, the CLI `rice.py bar style|layout|edit|convert|new`.
- `atom/reconcile.py`: new screens get an Atom bar from the template (unless the user turned that off or
  deleted that screen's bar on purpose).
- `atom/install.py`: link the container like the other plasmoids; install layout templates (Plasma's "Add
  Panel" menu gets "Atom Taskbar", like Klassy ships its own).
- `atom/doctor.py`: every bar is an Atom bar (or a KDE panel the user kept on purpose); the container loads.
- `atom/migrate.py`: legacy `bar.style`, Colorizer state under `~/.local/state/rice/colorizer` and
  `~/.cache/rice/colorizer` removed.
- Saved looks (presets) snapshot each bar's style and layout per display and edge (later phase).
- `kwin/rice_islands` (one set of islands, on the pointer's screen) keeps working: it fades plasmashell dock
  windows; becomes the option "islands follow the pointer".

## 5. Phases

Each phase ends tested (unit + nested) and committed; the ledger has the task list with status.

- **P1 Container core**: the container, model, layout, BarContext, the `islands` style reproducing today's
  look exactly, docked state. Runs beside the current bars (nested first), nothing live changes yet.
- **P2 Bridge and Python**: PanelBridge, `atom/bar.py`, Bus commands, reconcile, install, doctor, migrate.
- **P3 Switch**: convert the live bars (asks first, backs up appletsrc), port every reach-in, remove Panel
  Colorizer everywhere (code, requirements, caps, doctor, tests, tools). Release: a beta first; it migrates
  settings, so by Atom's semver rules it is a major version.
- **P4 Editor**: lab design, doors, canvas, deck, direct manipulation, controller walk, Theme page and Atom
  Settings doors.
- **P5 Styles**: notches, bubbles, full, drawer; the styles README; user styles.
- **P6 Parts**: the generic button widget + manifest `ui.bar_buttons`; Control Center alternatives (one shared
  provides-role so KDE's "Show Alternatives" swaps them); more meter widgets; layout templates per style;
  Atom's global theme layout.

## 6. Risks and open research

Each one is a task in the ledger; record the answer in PLASMA.md.

- **R1 Blur.** PanelView turns KWin's blur off for a container with no background. Plan: draw the Blur
  material through Atom's own `atom_glass` channel (KWin effect, our protocol), which PanelView can't undo;
  fallback: Atom.Native BlurBehind re-applied after PanelView's updates.
- **R2 Click-through gaps.** Settled (2026-12-19, decision 10): not fought. PanelView sets the input region to
  the whole strip and the gaps between islands belong to the bar (an always-visible bar's strip is reserved
  anyway). With Plasma's "windows go below" or "dodge windows" the gaps catch clicks, as on every KDE panel.
- **R3 Doors.** Hiding the `configure` action and still triggering it; the global edit mode click.
- **R4 Migration.** A containment's plugin can't be swapped in place: create the Atom bar, re-add each
  widget, copy its config groups, remove the old panel. Applet ids change: find everything keyed by them.
- **R5 Live config.** Settled (P2.2): scripting's writeConfig + reloadConfig reaches a running container's QML
  (PLASMA.md); the Bus carries only what isn't config (window settings through the bridge, later editor ops).
- **R6 Popups.** PanelView aligns widget popups to the panel mask; with no mask, to the whole bar. KDE
  widgets' popups must still look right with every style.
- **R7 Fractional scales.** `panel.bar_thickness`'s pixel-grid logic carries over (the container nudges).
- **R8 Multi-bar screens.** Settled (P3.1): the shell's surfaces (sheet, power overlay, game menu) belong to
  the SCREEN: `Atom.Shell` makes one set per screen (`qml/Atom/ScreenSurfaces.qml`) once a host asks
  (`Shell.host()`: every Atom bar, and the shell's host widget on a KDE panel), so a screen with no bar or with
  two has exactly one of each, and they live through bars coming and going. What belongs to a BAR stays with it:
  its docked floor (KDE's panel: the host widget's FloorWindow; an Atom bar: its own, P3.2). A converted bar drops
  the host widget (its other parts are Colorizer's).

## 7. Rules for whoever works on this

- Nested session first, always (`tools/nested/`); anything that applies or acts is a dry run under
  `Shell.debug`. Never break the live bar: the Atom container runs beside it until P3.
- Public Plasma API only: `ContainmentItem` / `Plasmoid.*`, PanelView's properties READ-only, the scripting
  API for writes. Never patch or override Plasma's shell QML. Only `Bar.qml`, `AppletSlot.qml`, `PanelBridge.qml`
  and `atom/panel.py` talk to Plasma; styles and the editor get everything from them (decision 10, guarded by
  `tests/test_boundaries.py`).
- The user's taste (AGENTS.md section 3, CLAUDE notes): obsidian-glass islands, calm critically damped
  motion, no ruled lines, no percentages on the bar, controller-first with visible focus.
- One commit per finished task, tests green (`python3 -m unittest discover -s tests`, plus the CI-parity run
  from AGENTS.md section 5). Update LEDGER.md in the same commit.
- Stopping mid-task: write a "Handoff" note under the task in LEDGER.md (state, next step, traps found).
