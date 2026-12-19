# TODO

Ideas parked for later. Short on purpose; flesh out when picked up.

**Before changing code, check this list.** If an item here touches the same code, prepare for it
where that's cheap (a seam, a parameter, no new obstacles), or say first that the item should come
before the change.

## Install (to be reworked into a release-grade product)

- **The whole install path, as a finished product** (the user's call, 2026-12-19: reworked later, all at once).
  Today: `install.sh` + `rice.py install` / `setup` / `random`, tried only on this machine. Known gap since 2.0: a
  fresh install keeps KDE's default panel as it is; nothing turns it into an Atom bar (doctor names
  `rice.py bar convert --yes` + `rice.py bar layout default`), and bars made from a template get no Meta+V /
  Meta+U shortcuts (conversion keeps them; giving Meta+V means freeing Klipper's binding first: kglobalaccel
  `setForeignShortcutKeys` on plasmashell's `show-on-mouse-pos`, as panel.free_clipboard_key did before 2.0). Also: a first run with no palette yet, other distros' packages, a
  true fresh-machine test (VM or new user).

## atom_glass (the KWin effect)

- **HDR and colour management.** The effect copies the screen into an 8-bit texture and draws its
  colours with no colour-space conversion. When KWin composites in HDR or a wide-gamut space, the
  tint and rim light come out at the wrong brightness and highlights clip. That matters on TVs.
  Needs: a float or 10-bit capture, the output's colour description from KWin, and the shader working
  in linear light with a conversion in and out.
  The window materials' cross-fade blends its layers in the same 8-bit encoding (`MaterialUnderlay::paint`,
  `drawLayer`): it changes with the rest, there.
- **Survive KWin updates.** The effect uses KWin's C++ effect API, the one API KWin doesn't keep
  stable between releases (a plugin loads only if built for its exact version, patch included).
  - Rebuild the effect on login when KWin's version changed (today: `pkg/atom-glass/build.sh` by hand).
  - A crash guard like KWin's own OpenGL one: if KWin restarts several times right after login, turn
    atom_glass off. Today a broken effect means a desktop that won't come up, and the updater's
    25 s check never sees it, because the effect only loads at the next login.

## Performance

- **Frost cost on big panes.** Each pixel of a window pane takes ~35 texture reads plus 32 shape
  calculations, and the whole mip chain is rebuilt on every frame where something behind the glass
  changes. Heavy on a 4K TV with an integrated GPU. A dual-Kawase blur (the downsample/upsample
  method KWin's own blur uses), done once per capture, would cut the work a lot and stop the mip
  shimmer when content moves behind the glass.

## Memory (plasmashell)

Measure with `tools/memory.py` (PSS+swap); the hourly log is in `~/.local/state/rice/memory.log`.

- **Check the daily climb.** Read the log after a normal day: is the growth toward ~2 GB gone?
  To compare, run one day with `ATOM_KEEP_THP=1`.
- **Merge the Glimpse band and strip into one window** (~48 MB). Wait until the voice work on
  `plasmoids/com.viviatech.glimpse/contents/ui/main.qml` has landed.
- **Basic render loop (one render thread for all windows)** (~260 MB). Needs an A/B test by eye
  at 144/160 Hz for smoothness.

## Security

- **Verify releases.** The updater fetches with `--force +refs/tags/*` and checks no signatures, so
  anyone who gets push access can ship code that gets compiled and loaded into KWin. Fix: signed tags
  checked against an allowed-signers file kept in the repo, and refusing a tag that has moved.

## Materials

- **Card or pane, per surface.** Let people pick which liquid glass each surface wears (today windows wear
  the pane, Atom's popups the card). Reference: https://liquidglass.onemorethink.dev/docs
- **The docked bar's material.** What a docked bar wears; decide after trying it (a style option in the
  Atom Bar rework, [docs/taskbar/](docs/taskbar/README.md)).

## Shell

- **An Atom lock screen.** Today the lock screen is KDE's. The Look-and-Feel package's lockscreen slot
  (public API) could carry the desk clock, its placement and its depth effect.

## Controller

- **Game Keeper settings reach `pad.py` only when it starts** (Apply doesn't restart it).
  `osk_auto` and `osk_position` are read by nothing yet.
- **The on-screen keyboard never auto-shows in XWayland apps** (Steam's search): they have no
  text-input, so KWin's VirtualKeyboard never goes active (Y still opens it). Idea: after an A-click in
  an X11 window, show it if the cursor is the I-beam.

## Known test failures (they also fail on the base code)

- Nested tests: one launcher-wheel check.
- `tools/nested/test-tray.sh` is flaky: now and then its first click on the stack island never reaches the
  shell, and the 5 checks after it fail (1 run of 4 on 2026-12-17, base and fixed tray code alike; it never
  opens a tray menu, so the menu crash wasn't it).
- After Esc, keyboard focus doesn't go back to an app on another screen.
- `tools/nested/test-portal.sh` "keyboard back to the app": the first key typed right after focusing
  the app is lost.
