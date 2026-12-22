# Unified Surface Materials & Taskbar Behavior — Staged Plan & Handoff Log

> Persistent plan and stage-by-stage progress log so any agent can pick up cleanly without losing context.
> Companion to [README.md](README.md), [LEDGER.md](LEDGER.md), [PLASMA.md](PLASMA.md), and [qml/Atom/materials/README.md](../../qml/Atom/materials/README.md).

## Locked User Decisions (2026-12-21)

1. **Taskbar docking ("turning whole") triggers (Adaptive opacity mode):**
   - Do **not** dock merely because a window touches the bar's edge (drop Plasma's `+1 px` `touchingWindow` / `plasmaOpaque` trigger in Adaptive mode).
   - Dock **only** when:
     1. A non-minimized window **strictly overflows under** the bar's strip, **or**
     2. An app is **maximized** on that screen, **or**
     3. Krohnkite **tiling is active** on that screen **and at least one non-minimized window** is open on that screen.
   - All three checks filter to the current virtual desktop + current activity + non-minimized normal windows (excluding `SkipTaskbar`/docks/desktop). `FloorWindow` shares the exact same rule.
2. **Constant visual size (free vs. docked):**
   - Visual height of the taskbar must be identical in free and docked states (no 6 px jump; Clawd does not move upward when docking).
   - `islands` style uses `insetFar: 0` permanently so islands and docked bar match `PanelView`'s exclusive zone (maximized/tiled windows sit flush against the bar).
   - Default `BAR_PX` drops from `49` to `43` (matching today's `49 - 6` free island height).
   - Stop `atombar-ensure.js` from overwriting user-customized bar thickness on every screen reconcile; users adjust thickness via the Taskbar Editor's Size setting.
3. **Pure material definitions & single shader source of truth across ALL surfaces:**
   - **Clear (`none`)**: **true transparency** (zero background fill, zero blur, zero wallpaper cutout; real content behind shows through). Not every wallpaper fits Clear—that's the user's choice.
   - **Blur (`clear`)**: **literally just live blur** (zero noise, neutral saturation, zero dark shadow bleed-through, zero opaque veil baked in).
   - **Sanded glass (`matte`)**: **live blur + noise** (live blur + fine screen-space grain from the material shader).
   - **Solid / Satin / Aurora**: pure opaque field shaders, identical everywhere (no extra dark veil in Atom Settings or extra body fill on the taskbar).
   - **Liquid glass (`liquid`)**: unified across ALL surfaces (taskbar, launcher, power, sheets/OSK/toasts/game menu, Atom Settings, FloorWindow, and KWin app windows via `card.h`), instead of diverging between `lens` / `card` / `pane` + hardcoded veils/frost.
   - **Better Blur DX (`kwinrc`)**: `NoiseStrength=0`, `Saturation=100`, `BlurDocks=false` (so KWin's blur is pure neutral blur; Sanded glass owns the noise via our shader; `BarBlur.qml` explicitly owns dock blur regions).
4. **Composable local layers / overrides (future-proofed for effect stacking):**
   - Base materials never bake surface-specific hacks.
   - Local modifications for readability or aesthetics (e.g. adaptive docked taskbar readability over busy wallpaper/overflowing windows, or future effects like adding a hue tint over Liquid Glass) are modeled as **explicit composable surface modifiers** (`settings.json` `surface_modifiers.<area>`), modifiable in settings/editor, with clear UI indication whenever an area has a local modification over the base material.
   - Docked taskbar keeps the **exact same chosen material** (both in `Style.qml` and `FloorWindow.qml`), adding only the composable accent-tinted readability layer when busy/overflowing (and slight frost boost for `liquid`).

---

## Staged Plan

### Stage 1 — Plan, Ledger & Better Blur DX Clean Baseline
- **Status:** `[x]` Done (2026-12-21)
- **Goals:**
  - Create this plan/ledger (`docs/taskbar/MATERIALS_PLAN.md`) and link it in `docs/taskbar/LEDGER.md`.
  - Update `atom/kwin.py` `setup_chrome()` to enforce `Effect-better-blur-dx`: `BlurStrength=8`, `NoiseStrength=0`, `Saturation=100`, `BlurDocks=false`, `WindowClasses`.
  - Apply to live `~/.config/kwinrc` and reconfigure `better_blur_dx`.
- **Files:** `docs/taskbar/MATERIALS_PLAN.md`, `docs/taskbar/LEDGER.md`, `atom/kwin.py`.

### Stage 2 — Material System Source of Truth & Composable Surface Modifiers
- **Status:** `[x]` Done (2026-12-21)
- **Goals:**
  - Add `"transparent"` material kind in `atom/material_kit.py` (`KINDS`), `atom/materials.py`, `qml/Atom/materials/README.md`, `qml/Atom/Material.qml`, `qml/Atom/Prefs.qml`.
  - Update built-in manifests & GLSL:
    - `none` (Clear): `kind: "transparent"`, `inputs: ["palette"]`, `grain: 0.0`, `surfaces.veil: 0.0`, `windows: false` (emitted in `window_contract` as `transparent: true`, `opaque: false`).
    - `clear` (Blur): `kind: "live"`, `inputs: ["palette"]`, `grain: 0.0`, `surfaces.veil: 0.0`, `windows: false`.
    - `matte` (Sanded glass): `kind: "live"`, `inputs: ["palette"]`, `grain: 0.05`, `surfaces.veil: 0.0`, `windows: {"veil": 0.0, "grain": 0.05}` (returns `vec4(0.0)` so `frame.frag` layers pixel-locked grain directly over KWin's live blur).
    - `solid`, `satin`, `aurora`: `surfaces.veil: 0.0`, `windows.veil: 0.0` (keep `satin` `grain: 0.075`, `aurora` `veilScale: 0.42`).
  - Rebuild built-in `.qsb` + `qml/Atom/materials/builtin.js` (`python3 -m atom.material_kit build`).
  - Implement composable surface modifiers (`surface_modifiers` in `settings.json`):
    - Areas: `"taskbar"`, `"taskbar_docked"`, `"launcher"`, `"windows"`, `"sheets"`.
    - Schema per area: `{adaptive: bool, scrim: 0..1, tint: "surface"|"accent"|"primary"|"tertiary"|"#rrggbb", tintAlpha: 0..1, frost: 0..24}`.
    - Defaults: `{}` everywhere except `taskbar_docked: {adaptive: true}` (explicitly shown as a local modifier in UI, user-editable & resettable).
    - Python API in `atom/materials.py` + CLI `rice.py material modifier ...` + QML live accessors in `qml/Atom/Prefs.qml` (`surfaceModifiers(area)`, `hasLocalModifiers(area)`, `localModifierLabel(area)`, `modifierTint(area, pal)`, `combineTint(...)`, `dockedLayer(...)`).
  - Update `qml/Atom/Material.qml` to support `transparent` (`blurs: false`, `opaque: false`, `transparent: true`) and composable tint/scrim overlay (`tintColor`, `tintAlpha` via `frame.frag` `tint` uniform).
  - Update `qml/Atom/LiquidGlass.qml` with unified `"glass"` mode (`bendMode: 0`, `unit` clamped `<= 1.0`, `frost: 0`, `tintAmount: 0.6`, `light: 1`, `shadow: 0`, optional composable `frost` / `hueColor` / `hueAlpha` modifiers) while keeping `"lens"`, `"card"`, `"pane"`, `"tinted"` working for golden/backwards-compat tests.
  - Update `tests/test_materials.py`, `tests/test_material_plugins.py`, `tests/qml/material_fade.qml`, `tests/qml/StandInPrefs.qml`.

### Stage 3 — KWin `atom_glass` Alignment (`pkg/atom-glass`)
- **Status:** `[x]` Done (2026-12-21)
- **Goals:**
  - Update `pkg/atom-glass/material_shader.py` & rebuild embedded built-in shaders (`matte` live blur+grain, `solid`/`satin`/`aurora`).
  - Support `"transparent": true` in `pkg/atom-glass/src/material.{h,cpp}` & `glasseffect.{h,cpp}`: capture sharp pre-blur background in `paintWindow` (chain pos before `better_blur_dx` 20) and blit sharp rounded-rect background in `drawWindow` (chain pos 22) over any force-blur/app-requested blur, plus optional composable `windows` tint/scrim modifier from `window-materials.json`.
  - Unify `pkg/atom-glass/src/card.h` with `LiquidGlass.qml`'s `"glass"` mode (`Card::glass`, `unit` capped `<= 1.0`, composable `extraFrost`/`hueR,G,B,Alpha` modifiers passed through `window-materials.json`), set `WINDOW_LIQUID = {"glass": "glass"}` in `atom/materials.py`.
  - Build `pkg/atom-glass` via `pkg/atom-glass/build.sh` and verify `tests/test_atom_glass.py` & `tests/test_liquid_glass.py` (exact QML ↔ C++ parity for `"glass"` too).

### Stage 4 — Unify ALL Shell Surfaces on the Shader Source of Truth
- **Status:** `[x]` Done (2026-12-21)
- **Goals:**
  - Create/update shared composable surface rendering so **every** shell surface renders the base material identically and applies local modifiers only from `Prefs.surfaceModifiers(area)`:
    - `qml/Atom/Glass.qml` + callers (`Sheet.qml`, `Keyboard.qml`, `Toasts.qml`, `GameMenu.qml`, `SheetWindow.qml`): eliminate `"clear" -> ""` obsidian `#12131a` override; route all field/live/transparent materials through `Material` + `BlurBehind` (`blurs` from contract), `liquid` through unified `LiquidGlass` (`material: "glass"`), disable `RectangularShadow` interior bleed on non-opaque materials.
    - `qml/Atom/Backdrop.qml` + callers (`Stage.qml`, `styles/atom/Scene.qml`, `PowerWindow.qml`, `EditorWindow.qml`, `qml/AtomSettings/Main.qml`): remove hardcoded `veil: 0.5 / 0.52 / 0.34 / 0.18` and `frost: 18` overrides; render pure material + unified `LiquidGlass` (`material: "glass"`) + explicit `Prefs.surfaceModifiers(area)`.
    - `plasmoids/com.viviatech.launcher/contents/ui/theme/StudioMaterials.qml` + `ThemeModel.qml`: update material preview cards to show true Clear (transparent), pure Blur (no dark tint), Sanded glass (live blur + noise), and unified Liquid glass; add clear UI badges + "Local layers" section showing when an area has local modifications (`Prefs.hasLocalModifiers`) so users can inspect, customize (`adaptive`, `tint`, `tintAlpha`, `scrim`, `frost`), or reset to pure.

### Stage 5 — Taskbar Docking Behavior, Constant Size & Wallpaper Strip Analysis
- **Status:** `[x]` Done (2026-12-21)
- **Goals:**
  - `atom/layout.py` (VERSION 7) & `atom/screens.py`: add `bar_strips()` / `_barStrip` per-edge busyness/luminance/spread metric (`{bottom, top, left, right: {busy, lum, spread}}`) using existing `Scene` analysis, written into each screen's `palette-*.json`.
  - `atom/panel.py` & `tests/test_bar.py`: set `BAR_PX = 43` so free and docked bars share today's free island height (`49 - 6 = 43`), resized cleanly through Theme Studio's Taskbar size setting (`ui set`) or Taskbar Editor's Size stepper.
  - `qml/Atom/Windows.qml`: extend `deskTasks` (filtered to current virtual desktop + activity + non-minimized, excluding `SkipTaskbar`) to maintain `maximized[screen]`, `hasWindow[screen]`, `deskRects` + edge-aware `overflowsBar(rect, edgeName, margin)`; watch `~/.local/state/rice/tiling.json` via `WatchedJson` and expose `tiled[screen]` (`screens[screen] === "tile" && hasWindow[screen]`).
  - `qml/AtomBar/Bar.qml`: in `Adaptive` mode (`opacityMode === 0`), dock iff `bar.overflowing || Windows.maximized[bar.screenName] === true || bar.tiled` (dropping `bar.plasmaOpaque`); expose `bar.overflowing`, `bar.tiled`, `bar.stripInfo`, `bar.globalRect` to styles and pass `opacityMode` to `FloorWindow`.

### Stage 6 — Taskbar `islands` Style, `FloorWindow` Material Continuity & Editor Local-Modifier UI
- **Status:** `[x]` Done (2026-12-21)
- **Goals:**
  - `qml/AtomBar/styles/islands/Style.qml` & `look.js`:
    - `insetFar: 0, insetFarRest: 0` always (free height === docked height; Clawd stays rock-solid; maximized/tiled windows sit flush).
    - Zero `RectangularShadow` bleed-through on transparent/live materials; zero rest-state body fill so islands show the pure base material identically to other surfaces.
    - Keep the **exact same chosen material** across the full docked bar `backdrop` (`Material` / unified `LiquidGlass` / `blurShapes` only when `Prefs.materialBlurs`), morphing island boundaries smoothly on `bar.dock` instead of fading out to flat `_floor`.
    - Apply the composable local readability layer (`Prefs.surfaceModifiers("taskbar")` on free islands, `Prefs.dockedLayer(...)` on docked bar): when `adaptive` is enabled and material is see-through (`transparent` / `live` / `liquid`), blend an accent-tinted scrim scaled by `bar.stripInfo.busy` / `bar.overflowing` (and slight `frost` boost on `liquid`), smoothly eased on `bar.dock`.
  - `qml/Atom/FloorWindow.qml`: share the exact docking trigger from `Windows` (maximized / tiled-with-window / strict overflow + `opacityMode`) and render the screen's actual taskbar material + composable docked readability layer (`Prefs.dockedLayer`) instead of hardcoded `_glassFull` + 86% `_floor`.
  - `qml/AtomBar/editor/Deck.qml`: display active local taskbar/docked modifications clearly in the Style tab ("Local layers") and allow toggling Adaptive readability or resetting taskbar layers to pure live.

### Stage 7 — Full Verification & Live Refresh
- **Status:** `[x]` Done (2026-12-21)
- **Goals:**
  - Full Python + QML + boundary + lint suite (`env -u QML_XHR_ALLOW_FILE_READ -u QML_XHR_ALLOW_FILE_WRITE -u WAYLAND_DISPLAY python3 -m unittest discover -s tests`).
  - Nested KWin test runs (`test-window-material.sh`, `test-material-fade.sh`, `test-atombar.sh` under Blur / Clear / Sanded glass, `test-floor.sh`, `test-liveglass.sh`, `test-atombar-editor.sh`, `test-roof-move.sh`, `test-sheet.sh`, `test-power.sh`) — all 100% passing and visually verified.
  - Refresh live palettes (`_barStrip` + `_materials` + `window-materials.json`), verify `./rice.py doctor`.
  - Update `docs/taskbar/LEDGER.md`, `TODO.md`, and mark all stages complete here.

---

## Work Log & Handoff Notes

- **2026-12-21 — Stage 1:** Created plan/ledger; updated `atom/kwin.py` Better Blur DX defaults (`NoiseStrength=0`, `Saturation=100`, `BlurDocks=false`) and applied live via `reconfigureEffect`.
  - *Important trap noted during investigation:* Internal material IDs are inverted relative to UI names (`"none"` = **"Clear"**, `"clear"` = **"Blur"**). Keep internal IDs stable for backwards compatibility with existing `settings.json`, presets, and palettes (`AGENTS.md` §3.4).
  - *Important KWin note:* `pkg/atom-glass` is loaded at KWin startup (chain position 22, after blur at 20). Rebuilding `pkg/atom-glass` updates the installed `.so` immediately for nested KWin tests; the user's live KWin session picks up C++ effect changes on next login, whereas QML changes apply after restarting `plasma-plasmashell.service` and `kwinrc` (`reconfigureEffect`) applies immediately.
- **2026-12-21 — Stage 2:** Added `"transparent"` material kind, pure `none` (Clear), pure `clear` (Blur), live blur+grain `matte` (Sanded glass), zero-veil `solid`/`satin`/`aurora`, single-pass composable `tint` uniform in `frame.frag`, composable `surface_modifiers` API/CLI (`rice.py material modifier ...`) & `Prefs.qml` helpers (`surfaceModifiers`, `hasLocalModifiers`, `localModifierLabel`, `modifierTint`, `combineTint`, `dockedLayer`), and unified `"glass"` mode + `hueColor`/`hueAlpha` in `LiquidGlass.qml`. Rebuilt all 6 `.qsb` shaders + `builtin.js`.
- **2026-12-21 — Stage 3:** Aligned `pkg/atom-glass` (`card.h`, `material.{h,cpp}`, `glasseffect.cpp`) with unified `"glass"` mode, `transparent: true` sharp blur-bypass path for Clear app windows, and composable `windows` tint/frost modifiers. Rebuilt and installed `atom_glass.so`; verified exact QML ↔ C++ parity (`test_atom_glass.py`, `test-window-material.sh`, `test-material-fade.sh`).
- **2026-12-21 — Stage 4:** Unified `Glass.qml`, `Backdrop.qml`, `Sheet.qml`, `Keyboard.qml`, `Toasts.qml`, `GameMenu.qml`, `Stage.qml`, `styles/atom/Scene.qml`, `PowerWindow.qml`, `EditorWindow.qml`, `AtomSettings/Main.qml`, and `StudioMaterials.qml` on the single shader source of truth; added "Local layers" UI & modified-area badges to Theme Studio (`StudioMaterials.qml`).
- **2026-12-21 — Stage 5:** Added per-edge wallpaper strip analysis (`layout.bar_strips`, `VERSION = 7`, palette `_barStrip`), set `BAR_PX = 43`, upgraded `Windows.qml` to watch `tiling.json` + current-desktop/activity windows (`maximized`, `hasWindow`, `tiled`, `overflowsBar`, `barDocked`), and updated `Bar.qml` to dock in Adaptive mode only on strict overflow, maximized app, or active tiling with ≥1 non-minimized window.
- **2026-12-21 — Stage 6:** Set `insetFar: 0, insetFarRest: 0` in `islands/Style.qml` (constant free/docked size, zero Clawd shift), removed `RectangularShadow` bleed-through and rest-state body fills, made docked `Style.qml` and `FloorWindow.qml` render the exact same chosen taskbar material + shared `Prefs.dockedLayer` composable adaptive readability layer, and added "Local layers" awareness & controls to the Taskbar Editor (`Deck.qml`).
- **2026-12-21 — Stage 7:** Updated golden `tests/golden/layout.json` and nested tests (`test-atombar.sh`, `test-floor.sh`, `test-window-material.sh`, `test-material-fade.sh`); verified full CI-parity unit test suite + 10 nested KWin/Plasma suites (including visual verification of Blur, Clear, Sanded glass, and FloorWindow `0.00` RGB parity); refreshed live palettes & `window-materials.json`.
