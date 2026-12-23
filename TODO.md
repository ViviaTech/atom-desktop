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
| 9 | Controller and on-screen keyboard | 3, 8 | lock screen done 2026-12-23; the login screen is open |
| 10 | The launcher's look | 2 | large |
| 11 | Install, as a finished product | 3, 4, 5 | large |
| 12 | Glass: HDR and frost cost | 4, 5, 8 | done 2026-12-22, to see on a real HDR screen |
| 13 | Memory | 4, 6 | medium |
| 14 | New features | see each | done 2026-12-22, but for one idea |
| 15 | Taskbar theming and the materials menu, reworked | - | large, lab first |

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
- [ ] **The same on the login screen** (the user, 2026-12-22). Accessibility first: signing in must be possible with no
  physical keyboard, by touch, pointer or controller. The controller service (`atom-plasma-pad`) starts with the user's
  session, so nothing reads the controller before sign-in: it needs its own way in there, with as few rights as possible.
  - Done when it works with a real controller: open the keyboard, type, delete, submit, and a wrong password can be
    corrected.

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
