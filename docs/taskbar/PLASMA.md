# Plasma's panel: verified facts

What the Atom Bar builds on, checked against Plasma 6.8.4's sources (plasma-desktop, plasma-workspace,
libplasma tags `v6.8.4`) and this machine's install. Add what you verify; give the source.

## The three layers

| Layer | What | Where |
|---|---|---|
| Window | `PanelView` (C++, plasmashell): a layer-shell dock window; edge, thickness, length, alignment, offset, visibility, opacity, floating, strut | plasma-workspace `shell/panelview.{h,cpp}`; settings in `~/.config/plasmashellrc` `[PlasmaViews][Panel <id>]` |
| View QML | `Panel.qml` of the shell package: the background SVG, floating margins, `touchingWindow`, sets the containment's display hints | `/usr/share/plasma/shells/org.kde.plasma.desktop/contents/views/Panel.qml` |
| Container | `org.kde.panel`: lays out the widgets in a GridLayout, edit mode overlay, drag and drop, AppletOrder | plasma-desktop `containments/panel/` (main.qml 479 lines, LayoutManager.js 173, ConfigOverlay.qml 441, AppletContainer.qml 36); compiled into `/usr/lib/qt6/plugins/plasma/applets/org.kde.panel.so` |

Widgets and the container's config live in `~/.config/plasma-org.kde.plasma.desktop-appletsrc`
(`[Containments][<id>]` with `plugin=org.kde.panel`, `formfactor=2`, `location=4` = bottom; applets under
`[Containments][<id>][Applets][<n>]`; order in `[Containments][<id>][General] AppletOrder=`).

## A container can be QML only

libplasma `src/plasma/pluginloader.cpp` (6.8.4) lines 33-35 and 89-90: a package whose metadata has
`X-Plasma-ContainmentType` is created as a `Plasma::Containment` even without a compiled plugin. So
`com.viviatech.bar` is a plain KPackage under `~/.local/share/plasma/plasmoids/`, no rebuild after Plasma
upgrades. KDE's own panel declares `X-Plasma-ContainmentType: Panel`, `NoDisplay: true`,
`X-Plasma-API-Minimum-Version: 6.0`, and its QML imports only public modules: QtQuick, QtQuick.Layouts,
org.kde.plasma.plasmoid, org.kde.plasma.core, org.kde.ksvg, org.kde.plasma.components, org.kde.draganddrop,
org.kde.kirigami (ConfigOverlay also org.kde.plasma.extras, QtQuick.Window).

## What KDE's container does (main.qml, 6.8.4)

- Root `ContainmentItem`. `Containment.onAppletAdded: (applet, geometry)` -> place it, `LayoutManager.save()`
  (writes AppletOrder). `Containment.onAppletRemoved: (applet)` -> `root.itemFor(applet)` gives its
  PlasmoidItem; remembers `positionBeforeDeletion` (for undo).
- `function reorderApplets(order)`: "called externally by the Plasma scripting language to setup the panel
  layout". Ours must keep it.
- Drops: a `DragDrop.DropArea` inserts a placeholder while dragging and on drop calls
  `root.processMimeData(event.mimeData, x, y)` (ContainmentItem's: creates the widget from the explorer's mime).
  Verified (libplasma 6.8.4 `plasmaquick/plasmoid/containmentitem.cpp`, nested 2026-12-18): for
  `text/x-plasmoidservicename` it splits the data on newlines and, per plugin id, queues
  `createApplet(id, [], QRectF(x, y, -1, -1))`; that rect reaches `Containment.onAppletAdded` as the geometry hint.
  Empty data does nothing and logs nothing (debug category `kf.plasma.quick` shows "Arrived mimeData"). An earlier
  drop's DropMenu still open makes it ignore every later drop. `text/x-plasmoidinstanceid` ("containment:applet")
  moves an existing widget between containments.
- Edit: `Plasmoid.onUserConfiguringChanged` creates ConfigOverlay while the Panel Settings dialog is open. In
  global edit mode (`Containment.corona.editMode`) a MouseArea over the bar triggers
  `Plasmoid.internalAction("configure")` (= open Panel Settings). The container itself binds that action's
  `visible`/`enabled` to `!Plasmoid.immutable`: a container controls it.
- "Add Widgets…" button when empty: `Plasmoid.internalAction("add widgets").trigger()`.
- Spacers: `Layout.fillWidth` of the container is true when an `org.kde.plasma.panelspacer` applet has
  `configuration.expanding`.

## What Panel.qml tells the container

- `imagePath: containment.plasmoid.backgroundHints === NoBackground ? "" : "widgets/panel-background"` (lines
  155-180): a container asking for no background gets no Plasma Style panel SVG.
- Lines 190-235: from `panel.floating`, `touchingWindow` (debounced, false while showing the desktop), the
  opacity mode (Opaque / Translucent / Adaptive) and `panel.floatingApplets`, it sets the containment's
  `containmentDisplayHints` flags `ContainmentPrefersOpaqueBackground` and `ContainmentPrefersFloatingApplets`.
  Panels whose visibility isn't "always visible" never de-float.
- Atom's note (2026-11-29): `touchingWindow` misses a maximized window on a non-floating bar; Atom computes
  docked itself (Windows singleton).

## PanelView (window) properties

`shell/panelview.h` Q_PROPERTYs: alignment, offset, thickness, length, maximumLength, minimumLength,
backgroundHints, enabledBorders, screenToFollow, visibilityMode, opacityMode, lengthMode,
adaptiveOpacityEnabled, floating, minThickness, relativeConfigRect, userConfiguring, floatingApplets (all with
NOTIFY). KDE's Panel Settings dialog reads and writes these on its `panel` object.

`Window.window.screen` is undefined from QML in a panel (QWindow's screen is no Q_PROPERTY; only Qt Quick's own
`Window` type exposes one, and a PanelView is a QQuickView): the container takes its screen from the `Screen`
attached property (`Screen.name`, `virtualX/Y`, `width/height`), verified nested 2026-12-18.

## The scripting API (the public way to write panel settings)

`shell/scripting/panel.h`: `screen`, `location` ("top"/"bottom"/"left"/"right"), `alignment`
("left"/"center"/"right"), `offset`, `lengthMode`, `length`, `minimumLength`, `maximumLength`, `height`,
`hiding`, `floating`, `floatingApplets`, `opacity`, `locked`, `widgetIds`, plus config access
(`currentConfigGroup`, `readConfig`, `writeConfig`). Reached over D-Bus `org.kde.plasmashell /PlasmaShell
org.kde.PlasmaShell.evaluateScript` (Atom: `atom/panel.py` `shell()`, dbus-python: a script can't go on a
command line past 128 KB). `new Panel("<plugin>")` creates a panel with any panel container.

Verified (plasma-workspace 6.8.4 `shell/scripting/panel.cpp`, nested 2026-12-18): `lengthMode` "fill"/"fit"/"custom",
`hiding` "none"/"autohide"/"dodgewindows"/"windowsgobelow", `opacity` "adaptive"/"opaque"/"translucent", `screen`
= Plasma's screen number (not Qt's order: find it by `screenGeometry(i)`), `height` = the thickness. A
containment has no scripting `globalShortcut` (only Widget has): a bar's focus shortcut is its own applet's
`Plasmoid.globalShortcut`, which the container may set itself (KGlobalAccel registration is Plasma's). The
container calling evaluateScript on its own plasmashell over D-Bus (asyncCall) works: the reply comes back
asynchronously, the PanelView changes, and its properties notify the container.

Live container config (verified nested 2026-12-19, `tools/nested/test-atombar.sh` "templated"/"styled"): a script's
`writeConfig` of a key in the container's main.xml (General: Layout, AppletOrder, Style, StyleOptions), then
`reloadConfig()`, reaches the RUNNING container: `Plasmoid.configuration` notifies (`valueChanged(key)`), and the
bar adopts a new Layout (`Bar.qml configChanged()`), loads another style and takes new style options without a
restart. So `atom/bar.py` writes container config by scripting and needs no Bus op for it (R5 settled). Atom's
scripts: `atom/js/atombar-{list,layout,config}.js`; tests run them against a stand-in for the scripting API
(`tests/scripting/plasma.qml`: only what Atom's scripts use; add to it when a script needs more).

## Masks, input and blur (panelview.cpp `updateMask()`, lines 1355-1415)

- Blur and background contrast: `NoBackground` -> `KWindowEffects::enableBlurBehind(this, false)` (and
  contrast off). Otherwise blur over `panelMask` (a QRegion property on Panel.qml's root, which Panel Colorizer
  overrides from outside: we won't).
- Input: always `setMask(screenPanelRect)`: the whole panel rect stretched to the screen edge (Fitts's law).
  Called on many changes (lines 373, 645, 685, 1052, 1539, 1556). A container can't keep gaps click-through
  without re-applying its own mask after these.
- Popups "now align to the mask" (comment at the top of updateMask).
- Panel windows are layer-shell windows: Panel Colorizer calls `LayerShellQt::Window::get(window)` on the
  panel window to change its margins (plasma-panel-colorizer 8.3.0 `plugin/panelcolorizer.cpp`).

### Blur on an Atom bar (verified nested 2026-12-18)

`updateMask()` runs on every reposition/resize (`positionPanel`, `positionAndResizePanel`), `setFloating`,
`integrateScreen`, Plasma theme changes (`Plasma::Theme::themeChanged`, connected in the constructor) and Panel.qml's
`panelMaskChanged` (its mask follows `panelOpacity`, so it changes as Plasma's opaque/translucent state flips). With
NoBackground each run calls `KWindowEffects::enableBlurBehind(this, false)`. KWindowSystem 6.33's Wayland
`enableBlurBehind(window, true, region)` returns at once when that window already has that region
(`m_blurRegions`), so re-applying it every frame costs a lookup; after Plasma's reset it installs it again. Atom
re-applies from `QQuickWindow::afterAnimating` (Atom.Native `BlurBehind.keep`). Colorizer instead writes Panel.qml's
`panelMask` (private QML) with Plasma's background on: not for Atom.

## Panel Settings dialog (what KDE offers; our deck must cover all of it)

`/usr/share/plasma/shells/org.kde.plasma.desktop/contents/configuration/PanelConfiguration.qml`: Add New
(Spacer, Margins Separator, Widgets…), Position (Top/Right/Left/Bottom, Set Position… = move to another
screen), Alignment, Length (Fill / Fit content / Custom) with ruler handles (offset, min, max), Visibility
(Always visible / Auto hide / Dodge windows / Windows go below), Opacity (Adaptive / Opaque / Translucent;
"The current Plasma style does not support opacity options" when the style lacks a solid variant), Floating
(Disabled / Applets only / Panel and applets), Panel Width/Height, Focus shortcut, Delete Panel, Clone Panel.

Writing a widget's config by scripting (plasma-workspace 6.8.4 `shell/scripting/applet.cpp`, read 2026-12-19,
nested): `writeConfig(key, v)` first sets the widget's LIVE config-schema item (`item->setProperty(v.toVariant())`,
then saves the loader's KConfig), THEN writes v's raw text to the scripting's own KConfigGroup, a different KConfig
object. So a JS string written to a StringList key becomes ONE item in the running widget (Glimpse drew no pins),
while the file ends with the right text; a JS array works. `readConfig(key)` is a raw `readEntry` (lists come as
KConfig text with `\,` escapes); `readConfig(key, [])` parses a list. `reloadConfig()` = `restore()` (not for
containments) + `configChanged()`. Also there: `configKeys`, `configGroups`, Widget `globalShortcut`, `locked`. So
copying a widget's config through scripting is lossy: move the widget instead (next).

## Moving a widget between panels (verified nested 2026-12-19)

libplasma `ContainmentItem::processMimeData` with `text/x-plasmoidinstanceid` = "<containment id>:<applet id>" is
Plasma's own panel-to-panel drop: the applet OBJECT moves (`appletItem->setParentItem(nullptr)`, then
`Containment::addApplet` reparents its config group), so it keeps its id, all its config and its global shortcut.
Refused when the target containment isn't Mutable. Its QML overload takes a QObject (a QMimeData, or an object with
a `mimeData` property): Atom.Native `MimeData` (`pkg/atom-native/src/mimedata.h`, `set(format, text)`) feeds it
without a drag. Trap: the moved PlasmoidItems keep their new parent but LOSE their window when the old panel's
window goes (`Window.window` null; they lay out and draw nothing, even seconds later): re-parenting them (parent =
null, then back) puts them in the new window (`qml/AtomBar/AppletSlot.qml` rehome(), on the item's
`windowChanged(null)`; Bar.qml op "rehome" catches any it missed). Atom's conversion (`atom/bar.py convert()`,
`rice.py bar convert`) is built on it: `tools/nested/test-atombar-convert.sh` (14 checks, one of them the window).

## Which panel reserves space (plasma-workspace 6.8.4, verified nested 2026-12-19)

`ShellCorona::shouldPanelReserveSpace()`: of the panels with visibility "none" (NormalPanel) on one screen edge,
only the THICKEST reserves its strip (exclusive zone = thickness); a tie goes to the first in a hash (any of them).
`PanelView::updateExclusiveZone()` runs on the panel's own changes (visibility, resize/move, edit mode, its screen's
geometry), NOT when another panel on that edge goes. So a new bar beside an old one of the same thickness may never
reserve space once the old one is removed: maximized windows then reach under the bar (and under its docked floor,
`tools/nested/test-floor.sh` caught it). `atom/bar.py convert()` waits for the old panel to
leave `panels()`, then sets the new bar's `hiding` to "windowsgobelow" and back to "none" in one script
(`setVisibilityMode` -> `updateExclusiveZone`; no window moves in between).

## Removing, adding and configuring widgets from QML (verified nested 2026-12-19)

- `Containment::createApplet` is not invokable from QML. A container adds a widget the way the widget explorer's
  drop does: `containment.processMimeData(mime, x, y)` with `text/x-plasmoidservicename` = the plugin id (Atom.Native
  `MimeData`); the new applet arrives through the container's `appletAdded` (Atom's Bar puts it where `placeNext` says).
- `applet.internalAction("remove").trigger()` = Plasma's own removal: `askDestroy()`, a notification with Undo
  (`setDestroyed(false)`), then gone from the appletsrc. `Applet.destroy()` (a public slot) removes at once with no
  undo. A panel's "Delete Panel" is the containment's `internalAction("remove")`.
- `internalAction("configure")` still triggers when hidden (`visible = false`); Plasma re-shows it on every
  immutability change, so hiding it means re-hiding on `onImmutabilityChanged`.
- The global edit mode: plasmashell's D-Bus property `org.kde.PlasmaShell.editMode` (read/write; set it through
  `org.freedesktop.DBus.Properties.Set` with a real boolean), `containment.corona.editMode` in QML. Scripting's
  global `locked` = "Lock Widgets".
- Installed widgets: packages carry `metadata.json` (`KPlugin.Id`); compiled ones (`plasma/applets/*.so`) carry their
  metadata in the ELF note `qt-project!\0` (4 header bytes, then a CBOR map; key 4 = MetaData) and often no `Id`:
  the id is the file stem (atom/widgets.py).

## What wraps a widget, and its popup's window (libplasma 6.8.4, verified nested 2026-12-29)

- A widget in its compact form sits in a wrapper Plasma makes: the tooltip, Tab / Space / Enter, the name for a screen reader, the popup.
  `Plasma::Containment::compactApplet()` takes `contents/applet/CompactApplet.qml` of the **container's** package first (key `compactapplet` of
  the `Plasma/Applet` package structure), the shell package's only without one. A widget in its full form on the bar gets none.
- KDE's makes the popup's window (`PlasmaCore.AppletPopup`) with the widget, open or not, and each works its frame's mask out anew for every
  colour of a new scheme. With four screens' bars of 14 such widgets: 56 windows at rest, the shell still for 350 to 370 ms at a change of scheme
  (nested); 0 and 45 to 65 ms with ours.
- Ours (`plasmoids/com.viviatech.bar/contents/applet/CompactApplet.qml`) is KDE's with that window in a Loader, made the first time there's
  something to open. Meta, and Space or Enter on a widget, set `expanded` too: with an empty full form (`fullRepresentation: Item {}`)
  no window is made and `expanded` goes back. After a Plasma update, `tests/test_compact_applet.py` says if KDE's has something new by name;
  `tools/nested/test-bar-popups.sh` counts the windows and opens KDE's clock, volume and tray (`--stock`: KDE's wrapper, to compare).
- KDE's system tray makes one window of its own for itself, whatever wraps it. Widgets on a KDE panel (`org.kde.panel`) have KDE's wrapper.

## Layout templates

KPackage type `Plasma/LayoutTemplate` with `contents/layout.js`, in `/usr/share/plasma/layout-templates/`
(here: KDE's defaultPanel, emptyPanel, appmenubar, and Klassy's bottomPanel and leftPanel). They appear in
Plasma's "Add Panel" menu.

Verified nested 2026-12-19 (`tools/nested/test-atombar-screens.sh`): a user's template in
`~/.local/share/plasma/layout-templates/<id>/` (metadata.json: `KPackageStructure` "Plasma/LayoutTemplate",
`X-Plasma-ContainmentCategories` ["panel"], `X-Plasma-Shell` "plasmashell") is found without a restart; scripting's
`loadTemplate("<id>")` runs it the way the Add Panel menu does (Breeze's look-and-feel layouts call it too). Its
layout.js has the whole scripting API (`panels()`, `gridUnit`, `languageId`). `new Panel("<plugin>")` without a
screen or location takes Plasma's choice: the screen and a FREE edge (the top of screen 0 when its bottom was
taken). Atom's: `com.viviatech.bar.taskbar` "Atom Taskbar" = atombar-layout.js with today's template, written by
`rice.py install` (atom/bar.py layout_template()).

A panel removed by scripting (`panelById(id).remove()`) is out of `panels()` within 3 s (no undo window for a
script's remove), and its containment never comes back: `atom/bar.py` ensure() takes a bar it made that's gone
from every listing (unplugged screens' panels stay listed) as deleted on purpose.

## A new panel's window (plasma-workspace 6.8.4, verified nested 2026-12-19)

`ShellCorona::addPanel()` (what scripting's `new Panel()` calls) puts the panel on the screen of KWin's
`activeOutputName` and makes its view at once; `ShellCorona::setScreenForContainment()` moves it on, and
`PanelView::setScreenToFollow()` hides and shows the window around a move ("layer surfaces can't be moved between
outputs"). But a new panel's window can still map on another output than its screen and stay there: on three nested
screens (`tools/nested/test-roof-move.sh`, Plasma screen 0 = the second output, the pointer on the first) the bar
converted for screen 0 drew on the FIRST output while Plasma counted it on screen 0, with no move involved; the bars
that moved landed right. A screen change (any) maps it right. `atom/bar.py settle_screen()`: once a new bar runs
(its health on the Bus), it moves to another screen and back in one script, for every bar `create()`, `ensure()` or
`convert()` makes; with one screen there's nothing to do.

## Atom before 2.0 (Panel Colorizer)

Bar 23 (the 1440p) holds, in order: launcher | spacer | glimpse | spacer spacer spacer | shell (host,
0 px) | Panel Colorizer | spacer | claudeusage geminiusage sysstats | spacer | status tiling session |
spacer | clock. Spacers split the islands, Colorizer paints them (6 % body, outline, sheen, hover/attention,
the docked preset switch, the Blur material, the floor), `qml/Atom/LiquidBar.qml` draws every other material
under them. Adding or reordering a widget means stopping plasmashell (`atom/panel.py main()` rewrites
AppletOrder).
