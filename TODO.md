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
| 15 | Taskbar theming and the materials menu, reworked | - | large, lab first |
| 16 | The UX report: 80 findings, in nine parts | 16e goes with 15 | large |

The numbers stay when a batch is done. Do 1 to 5 in order (3 and 4 can swap). Between them, or whenever a change of subject helps: 10 after 2, 7 at any
time. "Lab first" means the design is settled in the Atom lab before any QML is written.
**15 comes before anything new in the taskbar's looks or the materials**: until its design is settled, only bug fixes there.

## Small leftovers

- [x] **A box with a gradient inside a sheet** (the user, 2026-12-23): done the same day. The light fills the sheet, in its own round
  shape; `tests/test_sheet_light.py` looks for an edge in it, `tools/nested/look-sheets.sh` pictures every panel in every material.
- [x] **atom-glass on KWin's next version** (6.8.80, git master): done 2026-12-23, it builds and runs on both; what differs is in
  `pkg/atom-glass/src/compat.h`. Not seen: two graphics cards each driving a screen there.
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

## 11. Install, as a finished product

Done 2026-12-22 (one command to a finished desktop, `atom uninstall`, your own city and holidays, Fedora, openSUSE and
Debian): `tools/nested/test-install.sh` runs all of it on a machine nobody has touched, in a sandbox.

- [ ] **On a real one.** Its root steps (pacman through pkexec, the AUR terminal, the border plugin) are stand-ins in the
  test: a spare laptop or a virtual machine, once. The CI job `install` runs with the next release tag.

## 13. Memory (plasmashell)

Measure with `tools/memory.py` (PSS+swap); the hourly log is in `~/.local/state/rice/memory.log`.

- [ ] **Check the daily climb once more.** 2026-12-22: the climb to 2 GB is gone (four screens: 0.8 GB fresh, 0.9 GB after
  an evening, 1.2 GB after 23 hours), and nothing Atom does by itself grows: `tools/nested/soak.sh` repeats the launcher,
  panels, notifications, windows, titles, Glimpse, wallpapers and unplugged screens, and each goes flat by the third
  round. Left: read `memory.log` after a normal day on this version (2026-12-23: no shell has run over 2 hours on it
  yet). If it still climbs, it's in what the soak can't do (real apps' tray icons, window previews).
- [ ] **Basic render loop (one render thread for all windows)** (~260 MB). Needs an A/B test by eye
  at 144/160 Hz for smoothness. Last, so the comparison isn't mixed with the other changes.

## 14. New features

- [ ] **More layers in a mix.** A mix (2026-12-22) is a material with a colour, its amount, Liquid glass's frost and
  readable text. Two of the materials' own effects could go over any of them: Sanded glass's grain and Aurora's glow.
  After 15, lab first, and only if the user wants them: both cost a pass on every surface, and KWin's windows need them too.

## 15. Taskbar theming and the materials menu, reworked

- [ ] **Rework both in the lab before any more of it goes into the repo** (the user, 2026-12-22: "extremely chaotic, messy,
  and just straight up weird for UX"). It covers everything that changes how the taskbar and the surfaces look: the bar's
  styles and editor (`qml/AtomBar/editor/`), the Theme page's materials and mixes, and the settings that repeat them.
  Steps 1 and 2 are done (2026-12-23): the map, and three designs in the lab's `look` study (Try it on, Point at it, Whole
  looks), with each material as a close-up drawn by its own shader. Waiting for the user's pick.
  1. Map what's there today: every place a look can be changed, what each control does, what overlaps. Name each
     problem on a screenshot.
  2. In the lab, a few different designs for the whole flow, not a restyle of today's menus: one place to go, few choices
     at a time, the result visible while choosing, easy to undo, usable with a controller.
  3. The user picks and iterates there. Only then QML, and the old menus go in the same step.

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
- [ ] R1 (4): A click on empty space doesn't close the launcher.

### 16e. The Theme page, with batch 15

- [x] M9 (2): Nothing on the Theme page can be undone.
- [x] F23 (2): A saved look is overwritten or deleted with one press, without asking.
- [x] R3 (4): Colours you picked by hand go away with the next wallpaper.
- [x] B28 (2): The first time, the Theme page is empty for up to half a minute.
- [x] B3 (3): When the depth effect can't download, it shows a raw command.
- [x] H7 (3): “It needs a one-time setup first” doesn't say which, or how.
- [ ] F13 (3): The materials all look alike on their cards.
- [ ] F14 (3): Nothing says how far a choice on the Theme page reaches.
- [ ] F17 (3): The strip at the top of the screen is set up inside the settings of the taskbar's app icons.
- [x] F18 (3): A saved look doesn't show or say what it will change.
- [x] H10 (3): Some looks can only be changed by editing a file, icons first of all.
- [ ] I1 (3): Show the real panel in a material while you're choosing it.
- [ ] F12 (3): The same setting has different names and units on the Theme page and in the taskbar editor.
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

- [ ] F8 (4): “Rice” is still what Atom calls itself in several places.
- [ ] F21 (4): The atom command uses other names than the screens do.
- [ ] M10 (3): Setting larger text changes nothing in Atom's own panels, launcher or taskbar.
- [ ] M7 (3): A screen reader finds nothing to read in Atom's own panels.
- [x] M6 (3): Dates and units can't be changed.
- [ ] M6, the rest: Atom only speaks English. Needs every shown text to go through one translation function, page by page;
      Portuguese first.
