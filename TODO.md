# TODO

What's left to do, in batches: things that share code or a decision are together, and a batch comes before the
ones that need it. Regrouped on 2026-12-22 (a full audit, the user's own list, and other agents' reviews). Remove an
item when it's done.

**Before changing code, check this list.** If an item here touches the same code, prepare for it
where that's cheap (a seam, a parameter, no new obstacles), or say first that the item should come
before the change.

| # | Batch | Needs | Size |
|---|---|---|---|
| 0 | The PC doesn't turn off when asked | - | **first**, serious |
| 1 | Finish the taskbar and materials work | - | done 2026-12-22 |
| 2 | Bugs seen every day | 1 | done 2026-12-22 |
| 3 | Nothing gets lost: settings and saved state | 1 | done 2026-12-22 |
| 4 | Failures show up: install steps, builds, CI, tests | 1 | done 2026-12-22 |
| 5 | Updates that can't break the desktop | 4 | done 2026-12-22 |
| 6 | Windows, virtual desktops and keyboard focus | 1 | done 2026-12-22 |
| 7 | Agents and privacy | - | done 2026-12-22 |
| 8 | Materials, liquid glass and the Theme page | 1, 3, 4 | done 2026-12-22 |
| 9 | Controller and on-screen keyboard | 3, 8 | reopened 2026-12-22: the lock and login screens |
| 10 | The launcher's look | 2 | large |
| 11 | Install, as a finished product | 3, 4, 5 | large |
| 12 | Glass: HDR and frost cost | 4, 5, 8 | done 2026-12-22, to see on a real HDR screen |
| 13 | Memory | 4, 6 | medium |
| 14 | New features | see each | done 2026-12-22, but for one idea |
| 15 | Taskbar theming and the materials menu, reworked | - | large, lab first |

The numbers stay when a batch is done. Do 1 to 5 in order (3 and 4 can swap). Between them, or whenever a change of subject helps: 10 after 2, 7 at any
time. "Lab first" means the design is settled in the Atom lab before any QML is written.
**15 comes before anything new in the taskbar's looks or the materials**: until its design is settled, only bug fixes there.

## 0. The PC doesn't turn off when asked

- [ ] **Shut down (and restart, and sleep) from a game leaves the PC on, behind a black screen** (the user, 2026-12-23; it
  happened on 22 Dec at 22:25 and 23 Dec at 00:56, and only the power button got out of it). Cause: Game Keeper starts games
  under CachyOS's `game-performance`, whose plain `systemd-inhibit` blocks *shutdown* as well as sleep. Plasma closes the
  desktop first and asks for the power off after; systemd refuses it, Plasma's helper doesn't notice and stays, and the
  session waits for that helper forever. Any program that blocks a shutdown does the same.
  - A game started by Game Keeper keeps the PC awake, and never blocks a shutdown.
  - Whatever blocks it, a session that ended to turn the PC off ends with the PC off (KDE's own prompt too).
  - Something that must finish (a system update) is named before anything closes.
  - Sleep says who keeps the PC awake instead of doing nothing.

## Small leftovers

- [ ] **A box with a gradient inside a sheet** (the user, 2026-12-23, on Claude's popup over Sanded glass): sometimes a second
  rectangle with square corners shows inside the sheet, exactly at the content's edge: a wash of the accents that stops dead
  there instead of ending with the sheet. No sheet may show an edge of its own content's light, in any material.
- [ ] **atom-glass doesn't build against KWin's next version** (6.8.80, git master, 2026-12-22): `drawWindow`'s
  signature changed; `setEffectBoundingRect`, `makeOpenGLContextCurrent`, `isOpenGLCompositing` and `openglContext`
  are gone. The `kde-nightly` workflow's summary page says what breaks. Needed before Plasma 6.9.
- [ ] The keyboard by itself in XWayland apps: a click on text that can only be selected brings it up too.
- [ ] The update check: Claude Code still puts the signed-in account's email in Claude's context (`--bare` leaves it out,
  and the claude.ai sign-in with it).
- [ ] Glass on a real HDR screen: only seen with a nested KWin drawing as if for one (`tools/nested/test-glass-colours.sh`).

## 9. Controller and on-screen keyboard

- [ ] **The on-screen keyboard on the lock screen and the login screen, by controller too.** It doesn't work properly
  there with the controller (the user, 2026-12-22). Accessibility first: signing in must be possible with no physical
  keyboard, by touch, pointer or controller, the way Windows offers a keyboard on its lock screen.
  - Lock screen: a first version is in progress (the keyboard drawn over the lock screen). The cause is still open; the
    guess is that the controller's input doesn't arrive. Its nested test sends the "show" message itself, so a button
    press on a locked screen has never been tested: from the press, to the keyboard, to the typed password, to unlocked.
  - Login screen: the controller service (`atom-plasma-pad`) starts with the user's session, so nothing reads the
    controller before sign-in. It needs its own way in there, with as few rights as possible.
  - Done when both work with a real controller: open the keyboard, type, delete, submit, and a wrong password can be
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
  round. Left: read `memory.log` after a normal day on this version. If it still climbs, it's in what the soak can't do
  (real apps' tray icons, window previews).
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
  1. Map what's there today: every place a look can be changed, what each control does, what overlaps. Name each
     problem on a screenshot.
  2. In the lab, a few different designs for the whole flow, not a restyle of today's menus: one place to go, few choices
     at a time, the result visible while choosing, easy to undo, usable with a controller.
  3. The user picks and iterates there. Only then QML, and the old menus go in the same step.
