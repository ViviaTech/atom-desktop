# Changelog

Atom is alpha-only for now: it changes daily, so every release is an alpha (`2.0.0-alpha.N`) and the Beta and
Stable channels stay empty until it's polished. The releases before 2.0.0-alpha.1 (1.0.0 to 1.2.1, and
2.0.0-beta.1) were withdrawn on 2026-12-19: their tags are gone, their notes stay below as history.

## Unreleased

- **A new Games page in Atom's launcher.** The game you're on has its art whole across the top, with depth and its own reflection, and your games
  stand on a shelf under it instead of over it. A few stand in the middle, side by side; more make rows; a big library scrolls.
- **The same page for the mouse.** The game under the pointer is the button: click to play, `⋯` or a right click for its options. Its title
  follows once you slow down, and nothing on the page moves when you go from a controller or the keys to the mouse and back.
- **Atom's rings are waves now.** The one you're on opens into a loop round the app in focus and takes its colour. The soft light they were
  drawn with before is still there: Customize > Launcher > Its rings.
- **The taskbar's own colour, strength and "Keep text readable" work under a maximized window too.** "When a window touches it" now starts as
  "As the bar" and only differs where you choose so; the Full and Drawer styles follow the bar's own settings as well. Your settings are carried over.
- **Atom's commands start about twice as fast** (`atom get` 120 to 53 ms, the Customize page's data 312 to 184 ms): each loads only what it needs,
  and the list of icon themes is remembered until one changes.

## 2.0.0-alpha.6 (2026-12-29)

- **Portable colour analysis & shader checks:** keep OKLab conversion strictly IEEE-754 scalar across CPU vector extensions while keeping NumPy-accelerated clustering, and validate the Gemini wave shader via source hash and `qsb` reflection across Qt shader-compiler versions.

## 2.0.0-alpha.5 (2026-12-29)

**Performance hotfix: faster theme switching, lower GPU and CPU load, and cleaner memory**
- **No more multi-second freezes when switching wallpapers, colour schemes, or screens.** Atom's taskbar no longer creates hidden popup windows at rest for its own widgets (creating popups on demand only when a KDE widget actually opens), cutting 4-screen colour-scheme stalls from ~2 s to ~30 ms and TV Focus display switches from ~3.5 s to ~40 ms.
- **One colour fade per screen.** Widgets on the same screen now share a single palette reader and colour fade, while hidden bars and surfaces skip intermediate frames and snap cleanly once a transition settles (joining smoothly if brought into view mid-fade).
- **Much faster wallpaper switching and Customize loading.** Per-screen backdrop assets are decoded once per wallpaper in parallel across screens and kept in a bounded LRU cache across display toggles, palette analysis is vectorized with NumPy, zone luminance is cached on disk, login-screen staging and terminal logos run asynchronously in the background, multi-key KDE config updates batch in one call, and installed KDE global theme discovery is memoized.
- **Quieter when your screens are off.** The desktop now notices when all displays enter power saving, pausing system sensors (centralized into one subscription to avoid `ksystemstats` leaks), GPU polling, video wallpapers, status history timers, and background watchers while keeping hybrid-laptop discrete GPUs asleep. Display power toggles also skip redundant full reconciles while still syncing Battery Saver and TV Focus.
- **Lower GPU and CPU load during file copies, animations, and desktop use.** Running copy/download progress bars update at a calm 4 Hz instead of redrawing the whole screen at full refresh rate; the Aurora material shader is ~42% faster in dark mode; KWin live glass uniforms allocate zero heap memory per frame and reclaim oversized frost textures; the Gemini taskbar animations share one 25 Hz stepped clock and GPU shader; controller cursor tracking loads only while a controller is connected; and the app drawer's fullscreen edge strip stays out of the way of fullscreen games so KWin can use direct scanout.
- **Cleaner memory when screens disconnect.** Hidden roof, floor, drawer, and desktop widget windows release their scene graphs, and QML/native memory is trimmed cleanly after a screen leaves.

## 2.0.0-alpha.4 (2026-12-27)

**Customize: your desktop, taken apart**
- **One page for how all of it looks and what's on it** (`atom customize`). Your desktop lifts off the screen and comes apart into its layers,
  live: the wallpaper, the desktop, the taskbar, your windows, the launcher, the panels. Press one and it comes forward beside a sheet with
  everything there is to set of it. The whole look, colours, icons, motion, the lock screen, the keyboards' lights, screens, add-ons and what
  you changed lately are along the top.
- **What stands on a layer opens a step further in**: the taskbar, one of its islands, a widget on it. You see each larger under the picture and
  drag it where you want it, off it, or in from the shelf below, which has every widget there is. A line says what letting go will do.
- **The desktop's widgets are placed by hand**: drag them in the picture. They line up with the edges, the middle and each other.
- **KDE's widgets stand on the desktop too** (sticky notes, a calculator, a picture frame, other people's): the list under the picture has them beside
  Atom's. Drag one on, move it, make it bigger, set it, drop it off; Undo knows every step. `atom desk add "Sticky Note"` does it from a terminal.
- **KDE's widgets have their settings there too**, drawn like the rest: no more of KDE's windows. "Configure…" on the taskbar leads to the same sheet.
- **Another screen can be customized from the one you're at**: its desktop takes the place in the picture, and what you like goes to
  every screen in one press.
- **A second taskbar on a screen**, on any free edge, with widgets of its own. One you delete comes back with Undo.
- **Any one of your changes can be taken back alone**, with all that came after it left as it is.
- **There is one taskbar on its page**: the real one, seen close by, whatever edge it's on. What isn't on it waits below.
- **A shortcut that's in use says whose it is**, and one press takes it. A change that couldn't be saved says so, and every change can be undone from
  the line at the bottom.
- **Find anything on it by typing**, by the word you'd use for it. The dot beside a setting says it's not as Atom comes; press it to go back.
- **New to set**: 12 or 24 hours for every clock of Atom's, and the names of your screens. Wallhaven's pictures can be looked through right there.
- **Everything leads there**: a right click on the desktop or on the taskbar, a widget's "Configure…", the launcher's layers button, the search,
  Settings and `Meta+Shift+W`. It takes the place of the Theme page and the taskbar's editor, and has all they had.
- With the mouse, the keys or a controller. Hold Enter (X on a controller) on something to pick it up, and the arrows move it; Y finds, ≡ takes
  back, View shows the desktop alone.
- The list of changes to undo starts afresh with this version.

**What KDE had a window of its own for is there too**
- **Fonts**: the interface's, the wide one and the one for code, seen on real text beside their sheet, with their size. Drop a font on it to install it.
- **Sounds**: the set, how loud, and which moments make one, each a button to hear it. Two are Atom's: a notification that comes, and something that took
  a while and is done. An app that brings a sound of its own is heard with that one.
- **The pointer**: every one that's installed, drawn as it looks, its size, and a place to try each of its shapes.
- **Windows**: which buttons and on which side, corners, border, shadow and who draws the frame. **Motion**: how fast, how windows open, minimize and move,
  what's between desktops. This page has a speed of its own.
- **The files on your desktop**: shown or not, their size, order, room and names.
- **Wallpapers that move**: a video among your pictures plays as your wallpaper, silently, and everything takes its colours from it. It rests under a
  window that fills the screen, in games and on battery, or not, as you like. It needs `ffmpeg`.
- **A picture you add** from somewhere else is copied to your pictures now, as the button said (`atom <image> --keep`).
- **Wallpapers that turn by themselves**, every hour, every day or at each login, from the pictures you choose.
- **A look for the day and one for the night**, by the sun, at a time or by hand (then it's a switch in the Control Center), with warmer light at night.
- **Which apps follow the wallpaper's colours**, each on or off. The splash, the apps' style and KDE's global themes, which say what they'd change first.
- **What stands before the clock**: the wallpaper comes apart into what's near and what's far, and you pick where the clock (or any widget) stands in it.
- **The Control Center's switches** are dragged into the order you like. A right click on any setting has the way back to how Atom comes, and the command for it.
- KDE's own settings show the same, whoever changes them.

**The app drawer** (the strip that was at the top)
- **It can be on any edge**: top, bottom, left or right, but never the taskbar's own; if they'd meet, it moves to the edge across. On a side its apps stand one
  under the other, with their pictures and the music beside them.
- **Or do without it, as on a classic taskbar**: the open apps stand on the taskbar after the pinned ones, or in both places (Customize > Taskbar > The
  open windows). A right click on one has its windows by name, pins it or closes it.
- Its settings are on the Customize page, at Taskbar > App drawer. `atom drawer edge=left` in a terminal.

**The volume pop-up and Alt+Tab are Atom's**
- **The volume, the brightness, the touchpad** and the like show in a small plate in your panels' material: at the bottom, the top or the side, with
  the number or without, or not at all. With the volume over 100% a mark says where 100% is.
- **Going through your windows** (`Alt+Tab`) shows them as cards, live, or as a list of names, in the wallpaper's colours; KDE's own is still
  there to choose. This screen's windows or every screen's, and its key is changed like any other.
- **The calendar** can open on your agenda, start its weeks on the day you like and says the weather of the day you're on.
- **Notifications** stand by the taskbar or in the corner you choose, for as long as you say. **The clipboard** keeps as many as you say, pictures too (from the next login).
- All of it is on the Customize page, at Panels.

**Each of the taskbar's widgets has settings of its own**, on its sheet there, for every screen or for one
- **The launcher's button**: Atom's mark, your system's or a picture of yours, and the page it opens on (Home, Apps or where you were).
- **Your pinned apps**: drag them into order, unpin them, pin another. Open apps are marked with dots, a glow or a line, an app with news has a small
  count, and short of room they fold into one or get smaller, as you like.
- **The system's rings and icons**: which of them show. Quiet apps stand in a stack, each by itself or not at all. A click opens the Control Center or
  the small one (that was in KDE's window for it).
- **The power button** can lock at once; hold it for the page. **The clock** can have the whole date or none, and the seconds. It wears the font for clocks.

**The Customize page moves better**
- It opens at once, and from the launcher as one movement. What the pointer is over lights up again.
- **The left stick of a controller is the pointer** there, in the launcher and on the power page. The D-pad goes from one setting to the next.

**Bluetooth**
- **Headphones that connect without their sound** say so in the Control Center, and a press brings it back.

**Widgets on the desktop**
- **The desktop is a list of widgets now**, each screen's its own: the clock and the music you know, and with them the weather (the next
  hours or the next days), the agenda and the system's rings. `atom desk add weather` puts one there, `atom desk` says what else
  there is.
- **Each finds its own place** in the wallpaper: a calm spot, in line with the clock, never over another one and never in the icons'
  corner. Or say where: `atom desk move weather top left`. It stays there with every wallpaper, on every screen alike.
- **Every one has a size, and something behind it if you like**: a soft shade where the picture is too busy to read on, or glass.
- **As many clocks as you like**: `atom desk add clock` makes a second one with a face and a size of its own.
- With the depth effect any of them can stand behind what's near in the picture: `atom set desk.weather.depth behind`.
- Clawd can sit on another widget than the clock.
- For makers: a widget for the desktop is one more thing an add-on can bring (`atom addon new widget marta.tides`). The shade, the glass,
  the shadow, the depth and the figures come by themselves. What sat on the clock before (`desk_clock_qml`) is a `DeskFigure` now:
  [docs/ADDONS.md](docs/ADDONS.md) says how.
- Undo takes back one widget at a time, however quickly you put them there.

**Every setting in one list**
- **Each setting of Atom's is written down once**: its name, what it can be, what it is until you choose, and whether a screen can
  have its own. The pages, the terminal, Undo, the saved looks and the search all go by that list, so what one of them can change
  the others can too.
- **Any of them from a terminal**: `atom get` lists them, `atom set strip.size 1.4` changes one, and `--screen` does it for one screen
  alone. A value that makes no sense is turned down, with what it can be.
- Your settings.json is brought to the new names by itself, with a copy of the old one beside it (`settings.v2.json`). It holds only
  what you chose; everything else stays as Atom comes.
- **What you choose for every screen holds on a screen you plug in later**, and a screen with a choice of its own keeps it.
- The battery saver does what its page says: the power profile, the keyboards' lights and the laptop's screen can each be left out,
  and it can start by itself when you unplug. Those four were kept but nothing read them.
- Gone: `atom backdrop` and `atom blur` (say `atom material launcher NAME`), and `ui.clock_pt` (the taskbar's clock goes by the
  taskbar's size).

**Whole looks, and one size**
- **Whole looks come with Atom** now: six to walk through, your own saved ones beside them.
- A material's picture shows what it does: a corner of a panel over your wallpaper and a page of text.
- The app drawer's settings are together: pills, a line or nothing, its size, the names, the pictures, the music.
- A size you choose counts for a taskbar you once made bigger by hand, too.

**The desktop's clock**
- **It can look like the lock screen's**: Monument (as wide as the screen, behind what's near in the wallpaper if the depth effect is
  on), Still (large, on the calmest spot) or Orbit (a ring of light the minute goes round). Quiet is the small one you know. Pick it
  on the Customize page under Desktop, where each is drawn on your own wallpaper. Faces you made for the lock screen are there too.
- Clicks go through it: icons and the desktop's menu work under the digits. With icons on the desktop, the upper left stays theirs.
- In a terminal: `atom desk clock`, `atom desk clock monument`.

**Add what others made, or make your own**
- **One way to add anything**: `atom addon add` takes a folder, a .zip or a link (a GitHub page too), whatever it brings: clock faces,
  materials, taskbar styles, widgets and buttons, focus rings, switches, something on the desktop's clock or in the app drawer.
  `atom addon` lists yours; `update`, `on`, `off` and `remove` do what they say, and nothing of a removed one stays behind.
- **You're told before you say yes** what it is, whether it works here, and whether it runs code on your computer or is only a shader or
  only data. Atom keeps its own copy: if its files ever change by themselves it's switched off and asks again.
- **One that crashes the desktop is switched off by itself**, with a notification that says which. From a text console,
  `atom addon off --all` does the same.
- **Making one starts from a working example**: `atom addon new face marta.tides`, and `atom addon link` to see it on your desktop while
  you work on it. Its options need no code: say them once, and Atom draws, checks, keeps and undoes them. All of it is in
  [docs/ADDONS.md](docs/ADDONS.md), and Atom's own faces, styles, rings, materials and modules are the same files.
- **Panels and switches too**: an add-on can bring a panel of its own, opened from the taskbar, a key, the search or a terminal, and switches for the
  Control Center that do whatever they like, with a page of their own if they need one. Atom's calendar, clipboard, Wi-Fi or Do Not
  Disturb are made the same way. `atom addon new panel marta.tides` starts from a focus timer.
- What you had in `~/.config/atom-plasma` (materials, bar-styles, selectors, lock-faces, modules) comes over by itself, with your
  choices. A module of yours is only on if you had switched it on; your folders stay where they are.
- **Your lock screen can wear a face somebody made**: it's tried out on the side first, and one that doesn't open, or stops
  answering, leaves Atom's own there and says so.
- Several figures can stand on the desktop's clock without standing on each other, and a saved look keeps the options of a material you added.

**Your region**
- **Dates, times and temperatures follow your region** (Settings > Region & Language) on the taskbar, the desk, the calendar, the
  launcher and the lock screen: a 12- or 24-hour clock, the day or the month first, the week's first day, °C or °F. Names of
  days and months are in your desktop's language. It takes a new login, as with KDE's own.

**Easier to read, or to listen to**
- **The system's text size counts everywhere**: set larger text in Settings > Fonts and the taskbar, the panels, the launcher, the
  top bar and Atom Settings grow with it at once (Settings the next time it opens), up to one and a half times. A size you
  picked for one screen stays as you picked it.
- **A screen reader finds its way**: every button, switch, slider and card of the taskbar, the panels, the launcher, the power page
  and Atom Settings says what it is and how it stands, plain texts are read, and moving with the keys or a controller says where
  you are. A notification is read once as it comes.
- The System, Network, Storage and usage panels follow the screen's size as the others do (on a TV they were small), and scroll
  when they're taller than the screen.

**The `atom` command**
- **It speaks the pages' names**: `atom material taskbar blur`, `atom material "sanded glass"`, `atom material panels clear`. One
  change to know: `clear` is now the material called Clear, as `blur` is Blur (before, `clear` meant Blur).
- **It answers in words** in a terminal: updates, features, colours, sizes, screens, looks, HDR, tiling. With `--json` or into a
  pipe the answers are the JSON they were.
- `atom` alone says the everyday commands, `atom help hdr` explains one, `atom help all` lists every one. A mistyped word gets the
  one you probably meant.

**Names**
- Atom calls itself Atom everywhere you can read it: widgets, effects, the terminal's colours, Dolphin's menu, every message. The
  status icons' panel is the Control Center, the small one too.
- **Every list in Settings works with the keys and a controller**: the rows of Accessibility, Shortcuts, Window scripts, Search, Autostart
  and Background services, which only the mouse reached. "Defaults" asks first on a page that has no Apply.
- Settings: what you move to is always in sight on a page only a little taller than the window, and Weather & calendar opens at once
  (its list of countries held everything up for two seconds). Atom's keys starts on its first row, not on the button at its end.
- The launcher's right-click menu says "Pin to the taskbar"; its search finds where the taskbar is changed ("edit taskbar", "widgets").

**After an install**
- **The desktop says what to do first**: a card with what your next login still brings, and four things to try: the launcher,
  the top edge, the look and the Control Center (or your controller, when one is connected). Each opens the real thing, and
  gets its tick however you got there. In the meantime it waits as a small "First steps" above the taskbar; Done ends it.
- It comes back once after you log in again, never after an update. Atom Manager and the search have it whenever you want it.

**Keys**
- **Every panel can have a key**: Room, Game Keeper, Gemini, the system's meters and what your add-ons bring are all on Settings > Atom's keys.
  Only a key nobody uses is ever given by itself.
- The clipboard's key (Meta+V) and Claude's (Meta+U) are Atom's own now, no more a taskbar widget's: they work whatever is on your taskbar. What
  you had chosen comes along.
- **`atom open calendar`** opens a panel from a terminal or a script; `atom open` lists them.

**The Control Center**
- It's laid out anew: tall sliders for the volume and the brightness beside Wi-Fi, Bluetooth and Do Not Disturb, and
  your switches as round buttons under them. No half of it stays empty any more.
- **Join a Wi-Fi network right there**: its password is asked for in the list, with a button to see it, and it says when
  it's wrong. Open and hidden networks too, and it tells you when the Wi-Fi is off or nothing is in reach. The Wi-Fi button shows
  the network you're on, and so does the network's name in its panel on the taskbar.
- **Pair a Bluetooth device right there**: "Add a device" looks for what's near, shows the code to compare, and says so when it
  didn't work. Everything that's connected is on the list.
- Do Not Disturb for an hour, until the evening, until tomorrow, or until you turn it off.
- New switches: VPN (with a list when you have several), and airplane mode on laptops. The battery saver's is gone while that feature is off.
- **Arrange**: put the switches in your own order, and hide the ones you never use. With the mouse, the keys or a controller.
- A button that is only an icon says its name after a moment, with the mouse and with the keys.
- What you copied before has a button at the top (Meta+V still opens it).
- The microphone's level is on the Sound devices page.
- Opening it no longer wakes the room's lights when they're out of reach: only the Room panel does, and the Customize page's
  picture of the panels leaves them alone.
- Over a bright window, the small text in panels stays readable on every see-through material.
- A panel never covers the taskbar it came from: if it's too tall for the screen, it scrolls, or puts part of itself beside the rest.

**The launcher and the search**
- Type a word on the desktop and the search has all of it: the first letter used to get lost.
- **Atom's own places are in the search**: the clipboard, the Control Center, the calendar, notifications, the system's meters, Game
  Keeper, every place of the Customize page, Atom Manager and Power, by their name or what you'd call them ("wallpapers", "cpu", "restart").
- "Search the web" is there once, always last, on the engine picked in KDE's settings. Shortcuts such as "gh: atom" keep their own row.
- In the Simplified launcher the big card is always the match that's lit, the list follows the arrows, and after a search from the
  desktop the keys work the next time it opens.
- Atom Manager opened with a shortcut or from Settings: Esc takes you back to what you were doing, not to the
  launcher's Home.
- The key hints at the bottom are easy to read over any wallpaper.
- The Apps page has its categories' icons in every language.
- **Atom's launcher names what's next to your pick**: on Apps and in the search the names before and after it read as a list, each
  with its icon. Turning the ring moves the list; pointing at a name lights its icon, a click opens it, a right click has its menu.

**Undo**
- **Every change of your look can be taken back**: the message that says what happened has an Undo, for ten seconds, and Ctrl+Z
  works at any time (Ctrl+Shift+Z does it again). With a controller it's the menu button (≡) while the message is there.
- Undo brings all of it back: every screen's wallpaper, the colours you picked, materials, taskbars, sizes, the launcher, the
  lock screen and the lighting. A slider you dragged or a list you walked is one step.
- Your last changes are on the Customize page under Changes, each with its time: go back to before one, or take back that one alone.
- A saved look you saved over or deleted comes back the same way.
- The wallpaper shortcuts too: the notification has an Undo.
- **Keep with the next wallpaper**: a small lock beside the accents. Your own colours still go when the wallpaper changes, unless you
  lock them; the notification says so when they do.
- In a terminal: `atom undo`, `atom undo --list`, `atom redo`.

**Saved looks**
- A look's card is drawn from the look itself: its wallpapers, its colours, its taskbar and its materials. Two looks on the same
  wallpaper are two different cards, and a line under each says what's in it.
- Names can have 24 letters.
- A look holds the lock screen and the icons too. Looks you saved before say what they don't have; what's not in a look stays as it is.

**Icons, and music on the desk**
- **Icons** have a place on the Customize page: Atom's coloured set, whose folders follow the wallpaper, and every icon theme you have installed, each
  shown by a few of its own. KDE's Icons page still works, and Atom keeps what you pick there.
- **Music on the desk** can be taken off: what's playing stays off the desktop. The panel on the taskbar still has it.
- In a terminal: `atom icons`, `atom icons <name>`, `atom desk music on|off`.

**The same words everywhere**
- What picks something is always called "Use", the value a setting has by itself always "Normal", and a saved look always a look.
- In a terminal: `atom look save|load|delete <name>` (`atom preset` still works).

**The depth effect**
- Without a connection it says so in words, with a button to try again, and it goes on by itself once you're online. A full disk
  is said too.

**Keyboard lights**
- A Razer keyboard Atom can't light yet has a button, **Set up**: it asks for your password once, and the keys light up. Until then the
  page draws them dark.

**The clipboard (Meta+V)**
- The arrows walk the list from the search field, Enter copies the line, Delete removes it. Ctrl+P (or the pin) keeps a line at the top,
  and it stays when the history is cleared.
- Copied pictures show as pictures, files by their name. (KDE's clipboard only keeps pictures if you let it.)
- Removing a line and "Clear history" can be undone for a few seconds, and a search that finds nothing says so.
- Searching for what's on the clipboard (Alt+Shift+F2) works again.

**The calendar**
- **Connect your calendars in Settings › Weather & calendar**: paste the address Google, Outlook, iCloud, Proton or Nextcloud has for other
  apps, see what's in it, and Apply. As many as you like; each event says which one it's from. Removing one can be taken back
  until you apply. No more command to type, and an empty day leads there.
- Turning to another month takes the chosen day along, and back in this month it's today.
- A calendar that can't be reached for a while keeps its events and says so.

**The desktop and the top strip**
- **A right click on the desktop leads to Atom**: "Customize…", "Edit Taskbar…" and "Settings…". Plasma's own entries (its
  wallpaper window, its edit mode) are one step further, in "Plasma Options". The taskbar's menu is only "Edit Taskbar…".
- The music card shows the whole title: the words run its full width, and the buttons slide in over their end under the pointer.
- **The top corner closes a maximized window**: throw the pointer there and click. The strip no longer opens over a window's buttons, or
  while the pointer is on its way to the corner. Everywhere else along the edge it opens as before.

**The taskbar**
- What's on it is called what you see: "App icons", "Power button", "Status icons", each with a line saying what it does. No more file names.
- On a light desktop the usage rings and lines are dark on pale: they were grey on grey.
- Gemini's meter comes to the taskbar when there's something to show, and says how to get there instead of "0% used".
- Clawd sits down in his seat while a panel covers his spot on the taskbar, and climbs back up after.
- **The taskbar works on the left and right edges.** Everything stays on it, standing up: the clock on two lines, meters as
  rings (point at one for its name and number), a clear mark by each open app, Clawd in his seat. Pinned apps that don't fit go
  into a folder, and panels open beside the bar.
- **A bigger taskbar is bigger all over**: meters, status icons and the clock grow with it, not only the app icons.
- With the taskbar at the top, messages come up under it (they were above the screen's edge, out of sight), and so do panels.
- Clicking another spot on the taskbar while a panel is open opens that one. It often just closed what was open.

**Power**
- **Ctrl+Alt+Del and the PC's power button open Atom's power page**, not KDE's log-out screen (which still comes up by itself if
  the desktop isn't running).
- The page has **Switch user** and **Hibernate** where the PC can do them. With somebody else logged in it says who, and turning the
  PC off waits for a second press.
- Every name and key hint on it is easy to read over any wallpaper, and it no longer picks the action that happens to come up under a
  resting pointer.

**Notifications**
- A notification reads over any window, in every material: it has a ground of its own now.
- **Copying files**: the card says what goes where, how much is done and how long it still takes, with Pause and Stop. Put the card
  away and the copy stays at the top of the notifications list until it's done.
- **Answer a message right there**: Reply turns into a field in the card. Enter sends, Esc goes back, and the card stays while you type.
- The list keeps everything: "2 more" opens an app's others, a press opens the whole message in place with its buttons, and older ones say
  "Yesterday 16:24". It's as tall as the screen allows before it scrolls.
- Clear all, and an app's Clear, can be undone for five seconds.
- The panel is called Notifications, with the apps running in the background as one line at its end.
- With a panel open, new notifications stand beside it instead of over it, and go back to their place when it closes.
- An app without an icon gets the same bell everywhere: on the card, in the list and on the taskbar.
- The taskbar's hints no longer come up under a notification.
- **Do Not Disturb really holds them**: cards still came up while it was on. Only urgent ones do now, and the rest wait in the list. An app
  that asks for quiet (a presentation, a shared screen) gets it too.

**Keys for the panels**
- Meta+S opens the Control Center, Meta+N the notifications and Meta+C the calendar. A key you already use stays yours; they're on KDE's
  Shortcuts page as "Atom Desktop", and the taskbar's hints show them.
- **Every key of Atom's on one page**: Atom's keys, in Atom Settings, lists them by what they're for, as they really are now. Choose one
  and press the keys you'd like instead; one that's in use says by what and only moves if you agree. Each can be tried, taken off or put
  back, and `atom keys` does the same in a terminal.
- The keys for wallpapers, tiling and the game menu work right after installing, without logging out first.
- The notifications list and the System panel answer to the arrow keys and a controller. Delete (X on a controller) puts a message away.

**Game Keeper**
- Each game has a switch, **Let Game Keeper tune it**, in its panel and in Settings. While Steam is open the change waits, and
  it's made as soon as Steam closes. Off puts the game back as it was. No more commands to type.
- Its notices have a button: "Fix it" when Steam broke a game's shader cache (the game gets one of its own), "Undo" when a new
  Proton build made things worse.
- On a smaller screen its panel scrolls, and nothing in it is cut off any more.

**Turning the PC off**
- Shut down and Restart always end with the PC off or restarted. With a game open (or any program that blocks a
  shutdown) KDE closed the desktop, was refused the power off, and left a black screen with the PC still on. Atom now
  asks again as soon as nothing is in the way, for KDE's own prompt too; if it really can't be turned off, you're back at the
  login screen.
- A game started by Game Keeper keeps the screen on while you play, and no longer blocks Shut down, Restart or Sleep.
- If something has to finish first (a system update), the power page names it before anything closes. Sleep says what keeps the
  PC awake instead of doing nothing, and offers to sleep anyway.

**Unlocking with a controller**
- The on-screen keyboard works on the lock screen. Press A, X, Y, Menu or the D-pad, or push the stick, and the password
  prompt and the keyboard come up together, on the pointer's screen. The D-pad or the stick walks the keys, A types,
  X deletes, Menu unlocks, B puts the keyboard away.
- The prompt stays up while you pick letters, and an empty password is never sent by accident.
- Everything else a controller does on the desktop rests while the screen is locked.

**Signing in with a controller**
- After a restart, Plasma's login screen takes a game controller too: press A, X, Y, Menu or the D-pad, or push the stick, and a
  keyboard comes up under the password. It works as on the lock screen, in your keyboard's own layout, accents and AltGr
  included; B puts it away, and then the stick is the pointer.
- It's one command, once, with your password: `~/.config/plasma-rice/bin/boot.py login-keyboard` (`--remove` takes it away,
  `--dry-run` only shows what it would do). `atom doctor` says when an update has a newer one.
- It never stands in the way: a real keyboard always works, also while it shows, and if anything of it fails the login screen
  is as it was.
- "Switch user" and consoles: while another session is on the screen, the controller is no longer read by yours.

**Atom Settings**
- **It opens on what most people come for**: Wi-Fi, Bluetooth, Display, Sound, Look, Notifications, Power and Updates, each with how it
  is now, a wide search over them and the pages you opened last under them. Wi-Fi and Bluetooth have their switch right there, and
  Back from one of the pages comes back to its card.
- Backspace or Delete on a page no longer starts a search for an invisible character.
- In every group the pages used most come first (Display, Sound and Mouse before Drawing Tablet).
- On KDE's pages (startup programs, Bluetooth, shortcuts, windows and the rest) the highlight never starts on a button that
  removes, resets or disconnects something, and what removes or resets asks first, with "Keep it" highlighted. What
  belongs to Atom says so. "Add New" on the Autostart page opens its list with the keys and a controller too.
- The answers to one question stay together under it, on every page of KDE's (Window Behaviour, General Behaviour,
  Mouse and others had them spread over two columns).
- No more `<html>` or stray `&` in names and labels (Sound, Window Behaviour).
- The highlight is a ring and nothing else, so what is filled is what is chosen, and a page with a choice at its top
  starts on the option in use.
- Small grey text on KDE pages is at least 12 pixels and as light as on Atom's own (Region & Language, Bluetooth,
  Desktop Effects).
- No thin frame around a whole page any more.
- Its Customize page has a card for each part of the look, and each opens the real one at that place.
- The arrow keys and the controller's D-pad walk every page of KDE's. They got stuck on its first control before, or changed
  a list's choice in passing (how long until the screen locks, for one). A field or a number is typed in after Enter.
- The lock screen's look can be reached: "How it looks" on Screen Locking, the Customize page there, and the search.
- KDE's galleries (pointers, sounds, window decorations, icons) work with the keys and a controller: the highlight walks the
  cards, Enter picks one, and long lists scroll along.
- KDE's Icons page is in Settings again, and Atom keeps what you pick there: it used to lead to "Saved looks", which has no
  icons. The two splash screens' pages open as KDE's own when something asks for them.
- Features says in plain words what each part does for you, and in full in a small window. A part's own name only shows when
  something it needs is missing. The Claude and Gemini pages' switches read the same way.
- Atom's own pages open with the highlight on their first option instead of in the list on the left, and the sentence at
  the bottom no longer runs under Apply in a small window.

**HDR**
- The Control Center has an HDR switch when a screen that's on can do it. With several, its arrow opens a page to switch each
  one on its own. `rice.py hdr` does the same.

**Panels**
- The panels light up under the pointer again, and their little names show: the Control Center, notifications, the meters' and the
  other panels had gone without since the last change to their keys.
- The faint light at the top of Claude's, Gemini's, the system's, the network's, the storage's and the apps' panels no
  longer ends in a straight edge, like a box inside the panel: it fills the panel up to its round corners and moves
  with it.
- On a screen whose wallpaper is light beside a dark main screen (or the other way round), those panels no longer have
  a second, opaque panel inside: they show the material you picked, like the others.

**The update check**
- **Go back after an update**: Atom Manager says which version you came from and until when you can return to it, with the button
  that does it, settings and desktop layout included. It asks once first.
- Claude reviews the updates without being told the email address of your Claude account: Claude Code adds it to every
  conversation, and this one has no use for it. (When the sign-in is about to run out, Claude Code renews it by itself
  and that one review goes as before.)

**`rice.py doctor`**
- No false alarm about the taskbars when they were restarted while every screen is asleep.

**Ready for the next Plasma**
- Liquid glass and the windows' materials also build and run on KWin as it will be in the next Plasma, where each screen
  is drawn by the graphics card it's plugged into. Nothing changes on today's.

## 2.0.0-alpha.3 (2026-12-22)

**Materials**
- Each screen now has five places, each with its own material: taskbar, launcher, panels, windows and, new, the
  on-screen keyboard. The Theme page's Materials section is redone around them: pick the place, then the material,
  then its options there, on pictures that show each change live.
- The options, per screen or on all of them: its colour (the palette's or any you pick), how much of it, how frosted
  Liquid glass is, and whether text is kept readable. The docked taskbar and the keyboard's keys have their own. Saved
  looks keep them. `atom material modifier` does the same.
- Mixes: keep a material with its options under a name and wear it on any place, on any screen, in one press ("Keep as a
  mix" beside the options, or `atom material mix`).
- Text reads on every material, over any window behind it: Atom works out how little shade that takes. It can be
  turned off per place.
- Liquid glass follows its reference: what carries text is a frosted card that bends at its rim, and only the taskbar
  keeps the clear lens. Log out and in for app windows to get it.
- Clear is really clear, Blur is only a blur, and Sanded glass is a live blur of what's behind it with a fine grain.
  Solid, Satin and Aurora no longer get a dark veil on top.
- Aurora no longer drowns the text over its brightest part on dark wallpapers. Its new Brightness option brings the old
  one back.
- The docked taskbar keeps its material instead of turning into a flat strip.
- A material picked for one screen from the command line no longer goes to all of them.
- Clawd is back on the desk's clock (a Qt update had made him disappear).

**The lock screen**
- Atom has its own now. Three faces: Monument (the default: the time as wide as the screen, part of the scenery), Still
  (the desk's clock, grown) and Orbit (a ring of light with the minute going round it). Each finds its place on every
  wallpaper, in the ink that reads there, with the date and the weather.
- The time can stand behind what's near in the picture, like the desk clock's depth effect.
- The password prompt stays Plasma's own. Atom's part is tried in Plasma's lock screen before it's switched on, and again
  after every Plasma update; if anything in it fails, the picture and the prompt are still there.
- Theme page, Lock screen, or `atom lockscreen NAME` (`plasma` for Plasma's own look). Your own face takes a few lines.

**HDR and dimmed screens**
- Liquid glass and the windows' materials have the right colours there. On an HDR screen light glass was glaring white
  and every tint too bright; so it was, less so, on a screen whose brightness KWin turns down in software. Ordinary
  screens look exactly as before. Log out and in to get it.
- On an HDR screen, what shows through glass keeps the screen's full colours, and through clear glass its highlights too.

**Lighter glass**
- Frosted Liquid glass windows cost the graphics card about a quarter of what they did, and look the same: one filling
  a 4K screen with things moving behind it takes 4.8 ms a frame on a laptop's Radeon 680M (it took 19.5 ms, too long
  for even 60 frames a second) and 1.3 ms on an RTX 4060 (it took 5 ms). What moves behind the frost shimmers less,
  too. Log out and in to get it.

**The taskbar**
- It turns whole only when a window really goes under it, an app is maximized, or tiling is on with a window open;
  not anymore when a window just touches it.
- Free and docked taskbars have the same height, so nothing jumps when it changes (Clawd included).
- A size you pick in the taskbar editor stays: it no longer goes back at the next login or screen change. Set it to its
  screen's own size and it follows the UI size again.
- Three new bar styles beside Islands, in the taskbar editor: Bubbles (round islands floating off the edge), Full (one
  plate from end to end) and Drawer (as long as its widgets, and it slides away when a window needs the room). Each has
  its options, corners and spacing; so does Islands. Making your own takes a few lines now.
- New on the editor's shelf: Buttons. The clipboard, the Theme page, Settings, the Overview, the room's lights, TV focus,
  Game Keeper and the voice agent can each have a button on the bar, and any module can bring its own.
- Quick settings, a lighter control center: this screen's brightness, the sound and four switches in a small panel, with
  "All controls" growing it into the whole. It's a widget on the editor's shelf (no app icons, the wheel over it is the
  volume), or what the status island opens (its settings, "Click the system's icons for").
- Widgets know their role now, so "Alternatives…" swaps them in place: Status and Quick settings, Atom's clock and
  Plasma's, the system rings and Plasma's monitors. The editor offers it only where there is one.
- Two more meters for the bar: Network (how fast it is going, its last three minutes, how much since the start) and
  Storage (how full each disk is; a click opens one).
- The editor's Bar tab lays the whole bar out for you: Atom's, Centred (your apps in the middle) or Quiet (no meters, no
  app icons). A widget that's left out waits with its settings and comes back when you add it again, also from the shelf.
  Bar styles can bring their own, and `atom bar layout NAME` does the same.
- A widget's tooltip no longer opens over its own panel.
- The Atom Desktop global theme brings Atom's taskbar when you tick its layout in System Settings, and to a new user.
- The Theme page has a Taskbar section: each screen's style, its options and its size, a way into the taskbar editor, and
  "Copy to every screen". Atom Settings leads there too.
- The islands can stay on every screen instead of following the pointer, and new screens can come without a taskbar (Theme
  page, Taskbar). The first needs one log out and in after this update.
- Saved looks keep each screen's taskbar style, with its options, edge and length. The widgets on it stay yours.
- In the taskbar editor, drag the bar's inner edge for its size and its ends for its length. Undo now covers everything
  there: size, position, length, visibility too.
- A screen no longer stays without a taskbar after Plasma's layout was reset or put back from a backup, and a taskbar
  you add yourself to a screen whose bar you once deleted counts again.
- An app's menu (Steam, Discord...) opens over the taskbar's app icons again instead of sliding to the screen's left
  edge. A widget you had taken off the bar in the editor, still waiting in the background, was answering for the one
  on the bar.
- Notifications show the app's own icon, with nothing around it, in the pop-ups and on the taskbar. How many are waiting
  is a small number on the icon's corner.
- Text on the accent colour (buttons, the keyboard's Enter key, today in the calendar) follows the wallpaper's palette;
  it was always black.

**The launcher**
- Atom's Games page looks and moves like the Theme page's wallpapers: the store filters with their counts, the
  library's tools beside them, and one grid that scrolls under the focus. The game in focus is never cut.
- Atom's Home, Apps and search are one and the same atom: same ring sizes, same growth in focus, same motion. The
  category you're in stays lit on its ring.
- Atom's Apps: the actions next to an app you point at are that app's, all the way; they used to switch to another app's
  once the pointer left it. Keys pick up from where the pointer was, on every ring.
- Atom Manager moves like the Theme page too: its text fades out where there's more, and the focus never sticks out of it.
- Simplified: no more openings without any apps (it happened wherever Home is taller than the screen).
- The power page over the launcher only dims it: the material (and Sanded glass's grain) is no longer drawn twice.
- Searching with a controller brings the on-screen keyboard up, in both styles, and takes it away again; Y shows or
  hides it while you search.

**Windows and the keyboard**
- The launcher and the power page put away only the windows of the virtual desktop you're on, and closing them never
  takes you to another one.
- Closing the launcher, a panel or the search gives the keyboard back to the app that had it, on another screen too.
- If the desktop shell restarts while the launcher is open, the windows it had put away come back.
- Dragging a window makes the shell do much less work.

**The on-screen keyboard**
- Any size: drag a corner, or use - and + above the keys (the D-pad reaches them too). Its size and place are
  remembered for each screen; the round arrow puts it back.
- Its own material, and another for its keys, with colour, strength and outline (Theme page, Materials). The keys now
  read on Clear.
- A press shows: the key lights up in the accent and a ring leaves it, and it stays lit while you hold it. Held, a key
  types again and again.
- "Keyboard position: top" in Game Keeper's settings works.

**Settings for modules**
- Every module with something to set has its own page in Atom Settings, beside Game Keeper's: the Voice Agent's options
  are all there now, grouped, with a real field for its name. The search finds each of them.
- The Theme page keeps only what you see of a module (Clawd's places, Gemini's star), with a way to the rest.
- Features lists the optional modules too, with Auto, On and Off, and says when Auto means "off until you turn it on".
- A module of your own gets the same page from its `module.json`, with no code (`look` and `section`; modules/README.md).

**Your settings are safe**
- A `settings.json` with a mistake in it is never written over anymore: Atom goes on with the last one that worked and
  says what's wrong. The same goes for saved looks, hand-picked colours and the keyboards' lighting.
- Changes made at the same time from different places (Atom Settings, the Theme page, a controller, an update) all
  stay. Atom Settings saves only what you changed, tells you when something couldn't be saved, and no longer keeps the
  controller's "hold for now" mode for good.
- TV focus and the battery saver note how things were before they change anything, so a switch that's interrupted can
  still be undone. TV focus keeps the desk's layout while the other displays are unplugged.
- A screen change that gets stuck no longer blocks every later wallpaper change.
- `settings.json` can be a link into your dotfiles: it stays one.

**Games**
- Game Keeper leaves names in Steam's file that aren't plain UTF-8 as they are, and no longer forgets a game you hand
  over while a Proton build downloads.
- Your own art for any game or app: `~/.config/atom-plasma/game-art/<app>/header.png` (also `hero`, `logo`,
  `portrait`). It wins over Steam's.
- Game art behind the launcher is always sharp.

**Installing**
- An Arch system without paru or yay installs too: the parts from the AUR (Klassy's borders, the Darkly style, the
  better blur) are left out and named, instead of stopping it. So is one whose build fails.
- On Fedora, openSUSE, Debian and Ubuntu the installer now gives the exact commands to paste, with that distro's
  package names and only what's missing, and goes on when you run it again. It says what isn't packaged there. If Plasma
  is too old it says so first, before anything is downloaded.
- The weather and the holidays are yours: the city of your time zone and your country's public holidays, instead of
  Lisbon's and Portugal's for everybody. The installer asks once (Enter takes its guess), and Atom Settings has a new
  page for it, Weather & calendar: type a city and it says which one it found; pick another country or a region
  (Bavaria, Scotland), or turn the holidays off. Every country's holidays come from KDE's own files, without a
  connection.
- One line does all of it now: when the installer ends, the desktop you're looking at is Atom's, with its taskbar on every
  screen, the launcher, the notifications, the shortcuts, and the colours of the wallpaper you already have. Nothing is
  downloaded to look at. What waits for your next login is said once, and why.
- KDE's own panel makes way for Atom's taskbar, with the apps you had pinned. A panel you changed stays, unless you say
  otherwise.
- Meta+V opens the clipboard's history on a new install too. A key you gave to something else stays yours.
- Files you wrote yourself (Starship, MangoHud, fastfetch, Zen's stylesheets, Dolphin's toolbar) are never written over:
  Atom names them at the end.
- A step that can't be done says what to do about it; run the installer again and it goes on from there, saying what was
  done already.
- New: `atom uninstall`. KDE's own desktop comes back as it was before Atom: its panel, its colours, icons and splash,
  its shortcuts and window effects. It says what it will do and asks first, `--dry-run` lists every change without
  making any, and what you changed yourself since stays. Your Atom settings are kept unless you say `--purge`; wallpapers
  are never touched, and what needs your password is listed for you to paste. It works on copies installed before this too.
- A new taskbar no longer shows your pinned apps as one unknown icon until the next login.
- A Konsole profile of yours called "Tokyo Night" is no longer deleted.
- A home folder behind a link (`/home` on Fedora's atomic desktops) works like any other.
- Meters of modules this machine has no use for no longer sit empty on a new taskbar.

**Updates**
- Releases are signed from now on. Atom checks the signature before it looks at anything else in a release, and only
  offers and installs the ones signed with the key your copy already has. It needs `openssh` for that, and says so
  if it's missing.
- A release that isn't what it was when it came out is refused, and Atom tells you.
- The installer goes on where it stopped when you run it again, instead of saying Atom is already there. It checks the
  release's signature too, before running any of it.
- `atom update rollback` keeps what you changed or committed since the update as a backup branch, never moves a branch
  you've worked on, and only undoes the last update, once, for 30 days.
- A new file of yours that an update would replace counts as a change of your own: it asks first, and keeps yours.
  Your other new files stay where they are.
- Going back after an update that failed, or by hand, now brings back your settings, saved looks and the desktop's
  layout of before the update too, not only Atom's code. What you had until then is kept beside it.
- An update notices a desktop that crashes in the first moments after the restart, and goes back.
- A system update that brings another KWin no longer leaves Atom's live glass off until you build it again by hand. Atom
  does that in the background, so it's there at the next login (`atom builds` shows how its parts stand).
- The live glass can't keep you out of your desktop: a build that crashes KWin is caught before it's installed, and if
  KWin still goes down three times in a row with it, it stays off and Atom tells you.

**Failures show up**
- `atom install` finishes what it can when a step fails, names what didn't work and exits with an error, so an update
  with a part that doesn't build goes back by itself instead of looking fine. A file of yours in the way or a problem in
  a module you added is only mentioned.
- Switching a module on says so when one of its services didn't start, instead of "enabled". Switching Game Keeper, the
  keyboard lights or another built-in one off and on again starts its services again.
- Atom rebuilds its compiled parts whenever something that goes into them changed (a glass or material shader was
  missed before), and after a new Qt version too.
- A module of yours with a mistake in its `module.json`, or a module's settings written wrong, no longer stops theming,
  installing or `atom doctor`: it is left out, and the doctor says which and why.
- `atom` without a command, or with a mistyped one, lists the commands (and the one you probably meant) instead of
  changing the wallpaper.
- The desktop's shell no longer takes a little more memory at every change of a tray icon that brings its own icon folder.
- Tray icons that apps keep in a plain folder of their own show, and so does one an app draws again under the same name.
- The faintest text (captions, times, hints) reads clearly on every panel and card, and the text on a coloured button does
  whatever the accent, in dark and in light. Colours keep their hue, and what read well already stays as it was.
- In KDE's apps, the second of two selected rows is as easy to read as the first.
- A module of your own can say how what it needs is found and bring its own colours to every palette (`probes` and
  `colours` in its `module.json`; modules/README.md).

**Voice agent and update check**
- The voice agent types only into apps on a list: browsers, media players, plain text and office apps. It looks at
  which window has the focus before each step and stops if that changes. The list is yours to change: `atom modules
  set voice type_into "zen, firefox, mpv"`.
- Restarting the desktop, TV focus mode, closing a window or starting a job that changes things: the voice agent does
  it right away when your own words asked for it, in English, Spanish or Portuguese, and otherwise asks and waits for
  a yes. That's checked against what it heard, no longer left to the model.
- The update check's Claude starts with a clean slate: none of your notes, memory, settings, plugins or folders are in
  front of it while it reads web pages. It's told what the PC is (system, model, processor, graphics), and anything
  else you want it to know goes in `update_check.about` in settings.json. It needs a current Claude Code.

**Game controller**
- Game Keeper's pointer speed, scroll speed, deadzone and mode apply the moment you change them, with the controller
  in your hands. "Keyboard comes up by itself" switched off now does what it says: it only comes up with Y.
- The on-screen keyboard comes up in Steam and other apps running through XWayland too: click a text field with A, and
  it's there; click elsewhere, and it goes.
- The controller's keyboard types only for Atom's own shell: other apps that ask it to are told no, its input method
  included.
- Typing a character your layout lacks (é, €) no longer stops the pointer for a moment. A longer text comes out in the
  right order, and the clipboard gets back what it held.
- When the PC is so busy that button presses get lost, a button or a stick no longer stays stuck: Atom asks the
  controller where everything is and goes on from there.

## 2.0.0-alpha.2 (2026-12-19)

**Housekeeping**
- Unused code and an old screenshot tool removed, and the updater's test fixed for CI. Nothing changes on your
  desktop.

## 2.0.0-alpha.1 (2026-12-19)

**Releases: alpha only, for now**
- Atom changes every day, so every release is an alpha for now, and Alpha is the default channel. Beta and Stable
  are still in Atom Manager, empty until Atom is polished. The earlier releases were withdrawn.
- On an empty channel Atom Manager and Settings say so instead of "up to date". Switch to Alpha to keep getting
  updates (`atom update channel alpha`).

**A taskbar of Atom's own, and an editor for it**
- Atom's bars are now Atom's own panel container instead of KDE's panel dressed by Panel Colorizer. They look as
  before, and Plasma still gives them everything a panel has: any edge, auto-hide, every screen, any Plasma widget.
- Right-click the bar, **Edit Taskbar…**: the screen turns into a showroom around your bar. Drag widgets and
  islands along it, drag one off to put it away, bring new ones in from the Widgets shelf, pick the bar's style and
  material, undo and redo (`Ctrl+Z`), then Done. Keys and a controller work everywhere in it. KDE's panel settings
  are inside it too (*Classic panel settings*), and a click on the bar in Plasma's edit mode opens it.
- Bar styles are plugins: Islands is the built-in one, and your own go in `~/.config/atom-plasma/bar-styles/`.
- Your bars switch over by themselves after the update, each keeping its widgets with their settings and shortcuts
  (a backup first: `atom bar convert --undo` goes back). Panels you made yourself stay KDE's; `atom bar convert`
  turns one into an Atom bar if you want it.
- Panel Colorizer is no longer needed: you can uninstall it (`plasma6-applets-panel-colorizer`). The "Bar islands"
  feature is gone with it: the bar always has its islands.
- `atom bar` lists, edits, lays out, creates and converts bars from the command line (see the README).
- Fixed: `atom bar new --screen NAME` made the bar on the main screen.

**The controller keeps the screen awake**
- Playing with a controller no longer lets the screen dim or turn off: button presses and real stick or trigger
  moves count as activity, like the keyboard and mouse do. A controller left lying on the table doesn't.
- Pressing a button while every screen is off wakes them.

**Voice Agent: follow-ups, your voice only, and a quiet stop**
- After it answers it keeps listening for a few seconds, then stays ready for a minute, so you can go on without
  saying its name. Talk that isn't meant for it (someone else in the room, a call) is ignored without a word.
- New option "Stick to your voice" (on): during follow-ups and interruptions it ignores other voices and its own
  echo unless someone calls it by name. It uses a small speaker-recognition model, downloaded at setup.
- Its name and then "abort" ("Neutrino, abort") silences it and ends the conversation quietly. Work it started in
  the background carries on and still reports back.
- Longer requests spoken in several parts get a little more time before it answers, so they aren't cut in half.
- Its light (Horizon) also shows over full-screen apps and while TV focus covers every screen. It's off the
  screen entirely while idle, so full-screen games keep their direct path to the display.
- Steam links start games through Steam. Moving a game to the TV suggests TV focus instead of rearranging screens.
- Fixed: after an answer had finished, the next request was told that it had cut the agent off.

**Materials change with the wallpaper, calmly**
- When the wallpaper changes, the material under see-through app windows fades from the old picture and colours
  to the new ones instead of cutting, as long and along the same curve as Plasma's own wallpaper fade, at your
  animation speed (instant when animations are off). Your own materials fade the same way.
- The taskbar's islands, the launcher and the sheets fade the same way when their material shows the wallpaper
  (Sanded glass, Clear) or when you pick another material. Before, they went blank for a moment while the new
  picture loaded.
- Changing the wallpaper again mid-fade starts from what's on screen, with no jump.

**The desk clock can stand behind the scenery**
- Theme › Desktop › Depth effect puts the wallpaper's foreground in front of the clock's time, as on a phone's
  lock screen: a figure, a tree, a roof or a mountain rises into the lower part of the digits, and the date and
  weather move above the time. It's off by default.
- Turning it on downloads about 78 MB once: a depth model (Depth Anything V2 Small, Apache-2.0) and the runtime
  that runs it, with the progress on the Theme page. Each wallpaper is read once per screen in the background,
  and theming never waits for it.
- Like on the iPhone, it only applies where it reads well: the foreground covers a fair part of the time (8 % or
  more, so a beam or a branch tip clipping a digit doesn't count) but never most of it, the top of the digits
  stays clear, and the spot must be about as calm as the usual one. On other wallpapers (abstract art, a face
  filling the screen, nothing standing in the clock's way) the clock stays as it was.

**The desk clock finds a calmer spot**
- The clock reads the wallpaper the way text sees it: fine texture (foliage, grain, glitter), shapes the size of
  its letters, what stands out (faces, figures, the moon) and the light under each line. It now keeps off faces
  and subjects, off a horizon running through the time, and out of glare that would wash its text out, and
  prefers open space with room around it. Dark text only where it clearly reads better than light.
- Where no calm spot exists, a soft frost fades in behind the clock: the wallpaper itself, blurred and dimmed
  (or lightened, for dark text) in a haze that follows the text's outline, with no box or edge. Theme ›
  Desktop › Clock backing: Off, When needed (the default) or Always. Saved looks keep the choice.
- On a portrait screen the hours stand over the minutes, with a short date. On a small screen the clock keeps
  a readable size and lets go of what doesn't fit, the hourly forecast first, then the status line. The hourly
  forecast (on hover) takes the place of a notice, which hides meanwhile, so a notice no longer pushes it out.
- Theme › Desktop › Clock date: Automatic (the full date, the short one on a portrait screen), Short, Full
  (wherever it fits, portrait screens too) or Hidden. Saved looks keep the choice; `rice.py desk date`.

**Control Center: sound and screens, regrouped**
- The panel is calmer: the sound, the screens and the room each sit on a soft card with a caption. The quick
  toggles and the screens are on the left; what's playing, the sound and the room are on the right.
- Sound: the output with the apps playing on it, then the microphone with who is listening to it. An app with
  several streams (a browser's tabs) is one row: its chevron opens one row per stream, each named by what it
  plays (its own title, or the app's track when only one of its streams can be that, else "Stream 1", "Stream 2").
  Paused streams and streams playing on another output say so. Sound effects stay out of the list. The app's
  level moves all its streams together and keeps how loud each one is compared to the others.
- The Devices pill opens one page with the outputs and the microphones (monitors of outputs left out).
- Screens: one brightness level per screen that can change it (screens that can't aren't listed), and never
  below 1 %, so a screen can't go black.
- Sliders no longer jump back while you drag them, as late answers from PulseAudio or a slow DDC monitor come
  in, and they follow changes made elsewhere once you let go. A volume raised above 100 % elsewhere stays there:
  the slider reaches up to it and a 100 % mark shows. Up to 150 % with Plasma's "Raise maximum volume". DDC
  monitors get one write every 150 ms while you drag, and always the last value.
- Dragging a volume to 0 mutes it and raising it unmutes it, as Plasma's own applet does; unmuting a volume at 0
  brings it to 20 %. An app without an icon in your theme shows a sound glyph instead of an empty disc.
- Keys and controller: the arrows walk the panel (the first key shows where you are, with your selector style).
  Left and Right step a slider. Enter (A) toggles or mutes, the Menu key (X) opens a tile's page or an app's
  streams, and Tab or Ctrl+Tab (LB/RB) jump between groups. Esc (B) steps back from a page to what opened it,
  then closes.
- Wi-Fi, Bluetooth and Sound devices open as a page the sheet narrows round, with no empty glass either side.

**The controller no longer moves twice in Atom Settings**
- Each D-pad press moved two steps in Atom Settings, and the left stick walked the focus while it moved the
  pointer. The Xbox controller over Bluetooth reports one stray key as held for good, and Atom's controller service
  waited for every key to come up before taking the controller, so it never did and Atom read every press twice.
  It now waits only for the controller's buttons.
- With Steam running, Steam mirrors your controller as a virtual one, and Atom read both. Atom now reads only real
  controllers, as its controller service already did.

**Make your own materials**
- A material (what the taskbar, the launcher and the space under windows are made of) is now a small plugin: a
  folder with a short description and one shader function. Add one with `atom material add <folder>`: Atom checks
  it, builds it for the shell and for the windows, and it shows up on the Theme page next to Atom's own, marked
  "Yours". `atom material list` shows them all, `atom material remove` takes one away (screens wearing it go back to
  what they wore before). `docs/examples/materials/ember` is one to start from; `qml/Atom/materials/README.md` says
  how to write one.
- A material can have up to four settings of its own (Ember: how bright its glow is, how high it reaches): sliders
  under the material cards on the Theme page, or `atom material set`. Saved looks keep them.
- A material that moves (Ember drifts slowly) moves on the launcher, the power page and its card, and stands still
  on the taskbar and under windows.
- A material that doesn't build is refused before anything is kept, saying which line is wrong. If one fails later
  anyway (a stricter graphics driver), it draws nothing and everything else carries on.
- Atom's own materials are built the same way now; they look exactly as before.
- Needs a rebuild of Atom's KWin effect (`pkg/atom-glass/build.sh`) and a new login.

**Changing the wallpaper no longer stutters under the Clear window material**
- With the Clear material under app windows, changing the wallpaper froze the whole desktop for about 80 ms on a
  4K screen (one long frame on every screen): KWin loaded the new picture in the middle of drawing. The pictures
  of Clear and Sanded glass now load in the background and go up to the graphics card in small pieces between
  frames, so no frame is held up. Windows keep the old wallpaper under them until the new one is ready, then
  switch to it.
- Needs a rebuild of Atom's KWin effect (`pkg/atom-glass/build.sh`) and a new login.

**Tray menus no longer take the bar down**
- Opening the menu of some tray icons froze the bar for up to 25 seconds and then crashed it, taking every
  island with it until it restarted: KDE's own icons, whose menu the shell itself serves, and apps slow to
  answer. A tray menu now opens at once and fills in as soon as its app answers ("…" until then, "Empty" when
  the app has nothing in it).
- A submenu the app drops while it's open shows nothing, instead of the top menu's entries, and the menu closes
  by itself when its app quits.

**The GPU ring works with any GPUs, and lets a sleeping one sleep**
- With two GPUs or more, Theme › Desktop › GPU rings chooses between one ring for the busiest GPU (the default)
  and a ring for each GPU, a sleeping one's empty and dimmed. Saved looks keep the choice; `rice.py bar gpus`.
- The bar's GPU ring no longer assumes an NVIDIA card next to an AMD integrated GPU: Atom finds your GPUs when it
  starts, however many and whoever makes them (NVIDIA, AMD, Intel), and the ring shows the one doing the most
  work. Without a GPU that can tell its load, there's no GPU ring.
- On laptops with a second GPU, the GPU ring no longer keeps it awake: a GPU that sleeps is shown asleep and isn't
  woken to be read, and an awake NVIDIA that idles is read only every 20 seconds, so it can fall asleep and save
  battery. (Before, the meter kept `nvidia-smi` running all the time, so the NVIDIA never slept.)
- The System popup lists every GPU: its name, load, video memory (or the shared memory an integrated one uses),
  temperature and power, or that it's asleep. Intel's integrated graphics show a load estimated from their
  clock (their busy time needs root), and the popup says what a GPU can't tell, such as their temperature.
- "Most GPU" in the popup works on every GPU, not only NVIDIA, and no longer wakes a sleeping one.

**TV focus in the Control Center**
- A TV focus tile switches TV focus mode on and off: only the TV stays lit, and the desk screens and their
  windows come back as they were when you switch it off. It shows while a TV is connected and switching would
  change something, or while the mode is on (so the way back is always there, even with the feature turned
  off in Settings). The panel closes as you switch, since the screens rearrange under it.
- A power cut or a TV dropping off for a moment no longer makes TV focus forget the desk screens it turned off,
  which left them dark with the tile gone. And whenever the TV is the only lit screen, the tile shows TV focus
  on: switching it off lights the desk screens again where they were.

**Window borders sit on their windows again**
- Since KWin 6.8.4, window borders and rounded corners were drawn too low on windows with a deeper shadow below
  than above: apps that draw their own frame (T3 Code, Discord and other Electron apps) and windows with KDE's
  decoration shadow. The border cut through the title bar and hung below the window. The corners plugin now
  works out which way up KWin hands it the window, so it stays right whatever the KWin version (the upstream
  fix, carried in Atom's build until we move to a newer release of it).

**Settings: every way in opens Atom Settings**
- KDE's settings now open in Atom Settings whichever way you get there: the Control Center's Wi-Fi, Bluetooth
  and Sound settings, every "Configure…" button in KDE's widgets, notifications and apps, settings found in the
  launcher's search, window rules from a window's menu, and settings links. Before, only the Settings entry and
  Meta+I did; everything else opened KDE's System Settings. Fully live after the next login.
- KDE's theming pages (global theme, colours, Plasma style, wallpaper, icons, splash screens) open Atom's Theme
  page at the matching section instead: Atom replaces KDE's customization.
- Pages Atom Settings can't restyle yet (Wi-Fi & networking, decoration and style options, the trash, Info
  Center's) open on their own in one small KDE window, never KDE's whole settings app. `systemsettings --kde`
  still opens KDE's own, on purpose.
- Atom Settings is one window: opening settings again switches the open window to that page (asking first
  about unsaved changes) and brings it forward, even when it was minimized. Pages KDE opens for one device or
  window (a Bluetooth device, a window's rules) open on that device or window.
- The Game Keeper panel's settings button opens Game Keeper's page in Atom Settings again.

**Materials**
- Every screen now wears three materials of its own: one for its taskbar (islands and popups), one for its
  launcher (and the power page), one for its windows. Pick them on the Theme page, in the new Materials section
  under "Editing [screen]": "Wear it on" says where a pick goes (everything, or just the taskbar, the launcher
  or the windows), and every card is drawn by the material itself, over that screen's wallpaper with a window
  behind, so you see whether what's behind shows through. With All screens chosen a pick goes everywhere.
- Windows: Solid, Satin, Aurora, Sanded glass and Clear now go under see-through app windows (terminals, the
  browser, Dolphin, translucent titlebars) too, drawn by KWin through Atom's own effect, so text behind a window
  no longer bleeds through: easy to read on a TV. Blur leaves windows as they were (the default).
  Notifications, the on-screen keyboard, the game menu and Atom Settings wear the windows' material too. The
  effect starts at the next login.
- Liquid glass on windows: every see-through app window gets a liquid glass pane of its own, drawn by KWin over
  what really lies behind it, with the exact values of Liquid Glass UI's glass for dialogs and popups: frosted,
  tinted, a hairline rim, and what lies behind bent towards the centre at its rim, under the app's own
  translucency. Apps that ask for a blur (Dolphin, Zen) get the glass over it, bending the sharp picture.
- The taskbar's islands now really wear the material you pick, the same way the launcher does: one picture of
  the material across the whole screen, each island showing its own part of it. Sanded glass shows the frosted
  wallpaper, never the windows behind.
- The launcher's Liquid glass is now the same liquid glass as the taskbar's, frosted.
- Saved looks keep everything on the Theme page except Misc Modules: wallpapers, colours, materials, the
  launcher's style and size, the selector, the bar sizes and the keyboards' lighting. Looks saved before keep
  working (what they didn't store stays as it is).
- `rice.py material [--screen NAME|all] [--part taskbar,launcher,windows] NAME` (no NAME: what each screen
  wears). `rice.py bar style` and `rice.py backdrop` still work: they set the taskbar's or the launcher's.
- The Launcher's Backdrop and the Desktop's Island style galleries are gone (Materials has both).

**Liquid glass**
- The Liquid glass island style has a new material, ported from Liquid Glass UI: the islands are clear
  lenses that bend, blur and split the wallpaper into colour toward their rims and catch the scene around
  them in their edges; the launcher's jewel is tinted glass; popups are frosted liquid cards.
- Live glass: the islands and popups now bend what is really behind them (windows, video, anything on
  screen), not a picture of the wallpaper. KWin draws it, through Atom's own effect (`atom_glass`) and a small
  Wayland protocol the shell uses to say where its glass is. `rice.py install` builds and sets it up for your
  user (no root); it starts at the next login. Without it (or with a KWin it wasn't built for) the glass reads
  the wallpaper as before, and `rice.py doctor` says why.
- The Liquid glass bar no longer asks KWin for blur behind its islands: the glass does its own.
- Developers: it is one QML type, `LiquidGlass` in `import Atom`, with lens, card, pane and tinted
  materials (`live: true` draws it over the live screen); `tools/glass/preview.py` shows it over a screen's wallpaper,
  `tools/nested/test-liveglass.sh` tests the live glass in a nested session.

**Selectors**
- The highlight that marks the focus is snappier: it no longer slides from item to item, it fades in where it
  lands while the old one fades out round its own item. On the Theme page, Atom Manager, Games and in Atom Settings.
- The sliding one is still there as "Glide": pick either on the Theme page (Launcher, then Selector, where each
  card shows its style moving) or with `rice.py selector glide`.
- Selectors are styles anyone can make: a folder in `~/.config/atom-plasma/selectors/` with a `Motion.qml` (and
  optionally a `Mark.qml` for its own look). How: `qml/Rice/selectors/README.md`.
- Fixed: on some screen sizes (the 1440p here) the Theme page's wallpaper grid drew one tile fewer per row than
  the highlight walked, so the highlight landed on empty space.
- Fixed: on Games, the banners after the eleventh stayed see-through, as if disabled.

**A lighter shell**
- Less memory and much less video memory, most of all on large screens: each shell window now gets a small
  texture atlas instead of one as big as its screen, and the panel and top-switcher windows exist only on the
  screens where you can use them (the pointer's, the bar's, the focused window's).
- plasmashell keeps less freed memory to itself. Apps you start from it are not affected.
- Fixed: with the other screens off (TV focus, a monitor unplugged), their desk clocks piled up on the screen
  that was left.

**Game Keeper** (Atom's games package: the controller, and Steam games kept tuned)
- Game Keeper, which kept Steam/Proton games tuned on its own, is now part of Atom, together with the
  controller: Settings › Atom › Game Keeper (was Controller) holds both. Its new "Steam games" section:
  - Watching, on for everyone: notifications, driver changes (shaders compile again), and Steam's NVIDIA
    shader cache, which breaks past 4 GiB (Game Keeper says so and gives the games handed over their own cache).
  - Opt-in: keep DW-Proton up to date (the build before stays as "DW-Proton Previous"), and a bigger NVIDIA
    shader cache that is never pruned.
  - Games handed over (`gamekeeper adopt <appid>`): performance mode, a session log (`gamekeeper report`), an
    fps log; each game listed with its last session and its cache.
- The module's id is now `gamekeeper` (`gamepad` in settings.json still counts). Its parts start only where
  they can work: the controller with `/dev/uinput`, the tuning with Steam.
- **The game menu**: hold the controller's Guide button in a game (or press Meta+Esc, after your next login) and
  a menu opens centered over the dimmed game: the game's art, how long you've played, live fps, GPU temperature,
  video memory and "Shaders compiling" while they do, and Game Keeper's latest notice for that game. Its tiles:
  Resume, Use the pointer (the controller drives the desktop's pointer over the game, and back), Windows (go to
  another window or the desktop), Launcher and Power (Esc comes back to the menu), Game tools (screenshot, Steam
  overlay, MangoHud, recording), Close game, and Force quit (hold A or Enter for 3 seconds: ends the game and
  everything it started, never Steam itself). While it is open the game gets none of the controller's presses.
- **Game Keeper's panel**: a new button in the Control Center opens a side panel with your games: the last one
  played to continue (or to show, while it runs), the ones before it with their last session, Game Keeper's
  notices, and the controller's mode (Automatic, Desktop, Game). It walks with the keys and the controller too.
- Developers: `gamekeeper menu --json`, `gamekeeper panel --json` and `gamekeeper kill PID [--dry-run]`; `pad.py
  menu` opens the menu for the window in front, `pad.py mode X --save` keeps a mode.

**Controller**
- Settings, Game Keeper explains the controller: a card on top for View + Menu (held a second: switch between the
  game and the desktop) and what every button does on the desktop, in a game, on the on-screen keyboard and in
  the launcher. Searching Settings for "frozen" or "buttons" finds it.
- View + Menu now switches only the window in front, until it closes: a game's launcher can have the pointer
  and the game it starts still gets the controller.
- Fixed: switching back to the game with View + Menu kept game mode on for good, so the desktop after the game
  had a dead controller.
- Fixed: a game could keep View and Menu pressed after the switch (the controller was taken while they were
  still down). Holding them while the launcher was open no longer leaves a half-held switch behind.
- The Controller mode picked in Settings now survives a restart of the controller service.

**On-screen keyboard: a whole keyboard**
- It now has the rest of a laptop keyboard: Esc and F1 to F12 in a short row on top, PrtSc and Del, Home, End,
  PgUp and PgDn down the right side, and all four arrows. Hiding it moved to its top-right corner.
- Ctrl, Super and Alt join Shift and AltGr, and work like Windows' On-Screen Keyboard: tap one and it's on for
  the next key (Ctrl, then C: copy); tap it again and it's locked (a dot) until you tap it a third time. Several
  combine: Ctrl, Shift, then T; Super, then an arrow.
- While they're on, Ctrl, Alt and Shift are really held down, so the controller's pointer gets them too:
  Ctrl+click and Shift+click to pick several files, Ctrl+scroll to zoom. A locked Alt walks the window switcher:
  Alt twice, then Tab, Tab, Tab, then Alt again to pick. The controller's X, Y, LB, RB and Menu type with them.
- Caps (Shift tapped twice) no longer turns shortcuts into other shortcuts: Ctrl+C stays Ctrl+C.

## 1.2.1 (2026-12-07)

**Voice Agent: hearing**
- A custom name can now have its own trained wake word, made on your machine (`atom-voice train-wake`, or
  `atom-voice enroll` to add recordings of your own voice). Without one it listens as before.
- New speech recognition (NVIDIA Parakeet, downloaded once at the next start): faster, and better at English,
  Spanish and Portuguese, including app names.
- Echo cancellation and automatic gain for the microphone (`atom-voice aec on`, or turn the module off and on).

**Voice Agent: doing things**
- Multi-step requests are done right there, with its own tools for windows and screens, apps, YouTube, the
  keyboard, brightness, keyboard lights and room lights. Sonnet is now the default brain.
- It no longer drops a request because someone kept talking nearby, or forgets the conversation a minute after a
  longer task.
- It answers in one language per reply, and never types into a terminal.

## 1.2.0 (2026-12-07)

**Atom Desktop**
- Atom Plasma is now Atom Desktop: a desktop shell built on KDE Plasma. The new name says what Atom is and drops
  "Plasma", which is KDE's own product name. Nothing moves on your machine: same folder, same `rice.py`, same
  settings. The repository is now github.com/ViviaTech/atom-desktop (old links forward) and the website
  viviatechnologies.com/atom.
- The `atom` command: `atom doctor`, `atom random`, `atom displays`... the same commands as `rice.py`.
- Modules come in three tiers: Core; Native (controller, TV focus, tiling, battery saver, keyboard lights, boot and
  login theme, room) and Optional (Claude, Gemini, Voice Agent, update check), plus your own drop-ins in
  `~/.config/atom-plasma/modules/`.

**Atom Settings (new)**
- System Settings in Atom's glass: KDE's own settings pages in an Atom window, Atom's pages first, an explicit
  Apply with a confirmation when you leave unsaved changes, and a new Displays page (drag the screens on a desk
  map; a change reverts by itself after 15 seconds unless you keep it).

**TV focus mode (new)**
- `tv-focus on` keeps only the TV lit and tucks the other screens' windows away; `tv-focus off` brings back the
  exact layout and every window. Unplugging the TV brings the desk screens back by themselves.

**Voice Agent (new module, off by default)**
- "Hey Jarvis" from anywhere: a spoken assistant that checks the system, controls media, volume, and TV focus mode
  (`tv_focus_status`, `tv_focus_on` with spoken confirmation, `tv_focus_off`), looks at the screen, sets timers,
  searches the web and does anything Claude Code can, because it runs as a Claude Code session (on your Claude plan;
  the Anthropic API is an option). It talks like Claude, in a sentence or so, sends lookups to a Haiku subagent in the
  background ("One moment." … "Ran 477, all good."), and asks "Sonnet or Opus?" before real work. With T3 Code
  installed, real work runs as T3 Code threads you can watch there, which can bring in other agents (Gemini, Codex);
  it tells you how they went. After each answer it keeps listening a few seconds, so a conversation needs the name
  once. Turn it on in Theme → Misc Modules.
- Speech runs locally on the CPU (wake word, turn detection, Nemotron streaming speech recognition, Kokoro and
  Supertonic voices in English, Portuguese and Spanish). Idle, only the wake word runs; the big models load on
  demand and unload after ten quiet minutes.
- A light in the top strip while you talk with it: when it hears its name, two sparks run in from the corners and
  a fine filament lights in the middle of the strip. Your voice ripples its strands in toward the centre, its own
  voice ripples them out (in its own colour), they twist slowly while it thinks, and after an answer the line burns
  down like a fuse while it waits for your reply. It lives inside the strip's black, so it reads on any wallpaper;
  nothing shows (or runs) the rest of the time. Turn it off with the module's "Light in the top strip" option.
- Modules can now put their own component in the top strip (`ui.top_qml` in module.json).
- It answers to its name the way people really say it, in English, Spanish or Portuguese: a slightly off
  pronunciation, or a name the recognizer wrote a little wrong ("New Trino", "Nutrino", "Neutrinho"), still wakes it
  and is cut from your request, while ordinary words that merely look alike don't.
- After its name, it checks that what followed sounds like a request for it. Noise, a recognizer that wrote the wrong
  alphabet, a story that mentions its name, or something said to someone else ("Hey Marco, ...") is ignored, with its
  usual soft closing tone. Turn the check off with the module's "Ignore other talk" option.

**Fixes**
- Switching between long sections of the Theme page no longer crashes the desktop.
- The Atom launcher's size slider scales the whole layout evenly.
- KWin scripts now reload through a content-hashed runtime staging path so KWin's QML cache never keeps running an
  older `rice_islands` script in memory (preventing duplicate Clawd overlays across monitors after updates or
  reinstalls); `atom doctor` checks that `rice_islands` reaches `plasmashell`, and the updater reloads KWin scripts
  and restarts active Atom user services automatically.

**Battery saver**
- It works only on battery: its switch in the launcher and the control center shows only while the charger is
  unplugged, and it can't be turned on while plugged in.
- Turning it off (or plugging the charger back in) now always brings the laptop screen's refresh rate back, even
  when the panel came back on another connector (eDP-1 / eDP-2 with the GPU mode) or the lid was closed at the
  time. Ending it on the charger is the display watcher's job now, so it works without the launcher.
- It slows only the laptop's own screen; external monitors keep their refresh rate.
- Plugging the charger back in restores the power profile from before too, unless Plasma's power settings set
  one for the charger.
- Power saving never costs connectivity: the saver leaves Wi-Fi and Bluetooth alone, and `rice.py doctor` warns
  when a Wi-Fi card's power save is on (it stalls the link for seconds on phone hotspots).

**Clawd**
- Unbound Clawd (on by default): the bar's Clawd draws on his own layer above the bar and the windows, so his
  hat, what he holds over his head and his hops are no longer cut off by the bar's top edge. On the island's
  roof nothing is cut off any more either.
- Three new options for the Claude module (Theme → Misc Modules), all applied live: Little Clawd (Clawd's seat in
  the bar; off, he shows only on the roof and in the popup), Claude usage (the double ring and the reset
  countdown; off, the island is just Clawd's seat and he hops straight up from it onto the roof), and Unbound
  Clawd. With both Little Clawd and Claude usage off, the widget leaves the bar.

**Room**
- Room is now a generic, device-agnostic Smart Room Lighting connector driven by user-local drivers in
  `~/.config/atom-plasma/room.json` (zero hardware drivers ship in Atom; it stays completely idle and hidden when
  unconfigured).
- The Room panel drives an auxiliary pixel screen next to the lamp: switch, brightness, and what it shows (the
  library's animations, playing as thumbnails, or its clock), with a way into the driver's pixel studio. The LED strip
  shows only when the driver exposes one (`strip.enabled`). The control center and the status island include the
  screen (All on/off, wheel dimming).

**Update check**
- Updates are graded on three levels instead of "very important or nothing": recommended (Clawd's bubble only),
  important (a notification) and URGENT (a notification that stays). URGENT means a high or critical security
  fix (CVSS 7.0+) or a hole exploited in the wild, and every CVE is checked against NVD and CISA's list of
  exploited holes, not taken on Claude's word.
- It now notices when updates pile up: 10+ days since the last full update or 200+ waiting is recommended,
  30+ days important, and a partial upgrade (packages installed against newer repos without the rest) is
  flagged too. It reminds you once a week and goes away after a full update.
- Many more packages get their changelog and security advisories looked up: media and image libraries,
  compression and archive tools, interpreters, network services, and browser engines.
- The notice keeps every open finding, the highest one first, and a finding raised to a higher level shows
  again. The bar's card and the desk bubble are coloured by level.
- Clawd points the update out, more the more it matters. Its badge takes the level's colour (green, orange,
  red with a shield). Important: when it comes, Clawd notices and points at it; now and then the badge's arrow
  climbs and Clawd glances at it. URGENT: Clawd jumps with a "!", then taps the badge twice and looks at you;
  the badge pings (a hop and a ring going out) every few seconds, and Clawd taps it again about every 40 s. On
  the desktop it taps the bubble beside it, which swells a little (and sends out a red ring when urgent).

## 1.1.5 (2026-12-02)

**Fixes**
- Theme → Desktop: screens with their own pinned taskbar size (`displays.<id>.size`) now show and edit that
  size directly on the Taskbar size slider via a **This screen** toggle (turning it off returns the screen to
  the global slider and Automatic sizing).
- KRunner in Atom's launcher style (`Alt+Space`, `Alt+F2`, typing on the desktop) opens a standalone floating
  glass finder over your open windows instead of popping up the full fullscreen launcher; open windows and the
  taskbar stay visible, and clicking outside or pressing Esc closes it.
- Atom's in-launcher search cursor (`|`) sits tightly against the typed query instead of drifting ~3 spaces to
  the right, stays solid while typing, and clips long queries inside the pill.
- Searched app icons in Atom's search ring and KRunner finder now render at full crisp size (disabling
  `Kirigami.Icon` size-snapping and sizing the single search ring for its own reach with dock magnification,
  also clearing the `Results` label overlap).

## 1.1.4 (2026-11-29)

**Fixes**
- The tiling button on the status island works again (a click did nothing since 1.1.2; Meta+Alt+T still worked).
- With the Liquid or Aurora bar, a maximized window docked the bar but left the islands' glass up over the
  docked floor: the glass now follows the look the bar actually has (touching or maximized).
- Clawd no longer floats a few pixels over the bar after jumping onto its roof while the bar was docked: he
  stands on the island's current top and moves with it as the bar's looks morph.

## 1.1.3 (2026-11-29)

**Launcher**
- Scrolling over the launcher pill on the bar no longer changes the wallpaper: stray scrolls added up and
  changed it seemingly at random. Wallpapers stay one step away in the launcher's Wallpapers page and Meta+Alt+N/B/R.

## 1.1.2 (2026-11-25)

**Surfaces & Materials**
- Unified 7-material library across both the launcher / power backdrop and the taskbar islands + morphing popup sheets:
  Solid, Satin (bead-blasted anodized solid with micro-grain), Aurora (single-pass GPU velvet palette silk mesh with
  zero banding), Sanded glass (frosted wallpaper with fine grain), Blur (clean live KWin blur), Liquid glass
  (single-pass GPU Snell's-law refraction, Cauchy chromatic dispersion, curved bevels and Schlick Fresnel highlights at
  0% idle GPU), and Clear.
- Redesigned Theme Page Launcher and Desktop material galleries as 4×2 grids with live miniature previews (accurate
  bottom-flush notch islands and live GPU shader previews).

**Misc Modules (Claude & Gemini)**
- Added standalone Misc Modules (`Theme → Misc Modules`, `rice.py modules`, `~/.config/atom-plasma/modules/`) so
  optional widgets can be toggled and configured independently or extended with custom user modules.
- Factored Claude + Clawd into an independent module with per-feature toggles (roof mascot, desk clock mascot,
  80% / 95% alerts) and reduced idle popup refresh rate to eliminate 1 Hz bar flicker.
- Added the Gemini usage module (`com.viviatech.geminiusage`): horizon usage meter, selectable Gemini gradient or
  4-colour star, and live event-driven Antigravity gravity waves driven by Gemini CLI hooks (`bin/gemini-hook.sh`, with
  Python fallback when `jq` is absent) and T3 Code session activity (`bin/t3-activity.py`).

**Performance & Fixes**
- Faster launcher and login: warmed launcher stage, shared data fetches, and pre-blurred frost splash.
- Fixed Theme Page focus lens viewport clamping and scroll/drag stability, per-screen palette/bar sync on preset load,
  and taskbar island docking behavior when occluded by maximized windows.
- Moved update-check notices to their own cache file (`cachy-update.json`).

## 1.1.1 (2026-11-23)

**Launcher**
- Atom's rings are continuous across every page (Home, Apps and Search): apps rest directly on the arcs without
  cutout gaps, and the Apps ring uses 16 slots with clear ring-label spacing above the lens and its orbiting dot.
- Light themes keep game art vivid instead of washing it white, with a soft dark shadow on game logos and readable
  top-bar / Library chips over dark artwork.
- Input hints now stay strictly matched to the input in use across the shared Theme page and Atom Manager (no pad
  glyphs or hardcoded "A" / "X" text on keyboard or pointer; hints fade out for the pointer; `F10` is hidden during
  search; the top bar clears its active tab highlight while searching).
- Atom Manager no longer shows a placeholder "up to date" subtitle while its initial status is still loading.
- Fixed an intermittent focus race when opening the launcher with `Meta` where Plasma's collapsing applet popup
  could drop keyboard focus, and fixed the power overlay's ripple origin on monitors offset from `(0, 0)`.

**Updater and Atom Manager**
- Fresh installs with `ATOM_CHANNEL=beta` or `alpha` now persist the chosen channel in settings.
- Backups drop their temporary stash after anchoring it on the `backup/*-changes` branch and rollback applies that
  commit directly, leaving the user's own git stashes untouched.
- Plugin builds query `makepkg --packagelist` (supporting custom `PKGDEST` / `PKGEXT`) and skip `-debug` packages;
  AUR installs properly quote package names and report failures cleanly; command error messages format as plain text.

## 1.1.0 (2026-11-23)

**Atom Manager** (the launcher's settings page, the same in both styles)
- A gear at the launcher's bottom right (or F1, or a pad's View) opens it: who it is (the version, whether it's up
  to date) and four sections. Updates: Check now asks GitHub (read-only: nothing on your desktop changes), what's
  new from the changelog. Health: `rice.py doctor`'s checks, what to fix first (A copies the fix). Credits: the
  people in the history and every project the rice stands on, with the version you have (A opens its page). This
  machine: what a bug report needs, the features on here, Copy for a bug report, Report an issue.
- A dot on the gear while an update waits; a "Critical update!" banner beside it while a security fix waits.
- `rice.py manager [check|doctor]` gives it all as JSON (atom/manager.py).

**Updates and install** (`atom/updater.py`, `install.sh`)
- Releases are git tags on three channels: stable (`1.2.0`, fixes `1.2.1`), beta (`1.3.0-beta.1`), alpha
  (`1.3.0-alpha.4`); pick one in Atom Manager. A tag marked `Critical: yes` puts up the banner and a
  notification that stays until it's answered.
- Atom Manager looks once a day and says so in a notification. Update: your build is kept as a backup branch,
  the new version's needs are checked first (its Plasma range, Wayland), missing packages are installed (one
  password prompt; AUR ones in a terminal), compiled parts are rebuilt, the shell restarts, and if it doesn't
  come back everything goes back as it was. Progress shows live in Atom Manager.
- A build with changes of its own asks first ("Your Atom build seems custom..."); a developer copy (any branch
  but `atom-release`) is never touched unless you switch it to releases.
- `install.sh`: a one-line install for a new machine (checks the system, installs what's missing, the newest
  release on your channel). `rice.py release VERSION [--critical SUMMARY]` cuts a release for maintainers.

**Launcher, polished** (both styles where it applies)
- Atom's rings are drawn in one pass on the GPU, with the same soft gap round every icon on every page and screen;
  turning them and sweeping the pointer draws every frame at 144 Hz again (plasmashell's CPU for the same moves:
  4.2 s -> 2.6 s). The highlight glides on springs straight to its item; the pointer picks at once.
- The launcher's jewel (and the rings' gaps) no longer go blank after it has rested (a Qt Shape bug, worked round in
  WindowRest).
- Hints only for what you're using: the pad's buttons, the keys, or nothing for the pointer; it opens in the look of
  what opened it. Atom's top bar (search, Theme, power, the pages) is reachable with F10, the pad's Menu, or Up.
- Pages in the order Home, Apps, Games; moving to another screen keeps the page, its focus and the search.
- Games: as many columns and rows as fit, sized by the launcher's size. A game's art is shown whole (never zoomed
  or cropped), fading in and out; sharp on the Games page.

**Theme page, redesigned** (the same page in both launcher styles; designed in the Atom lab)
- Everything on one screen, nothing folded away. On the left, two panels of one kind: the screen you're
  editing (your desk to scale, the one you edit framed in the accent, "All screens" beside it) with its
  Wallpapers and Colours, then Everywhere (Saved looks, Launcher, Desktop, Lighting), each showing its
  value now. On the right, the section, whole.
- Wallpapers: a grid of every one, sorted by the accent it would give (a dot says which), filtered by mood,
  badged with the screens it's on. The one in focus previews on the desk map and on the whole page (its
  picture and its palette). Shuffle, the folder and finding more online sit in the header.
- Colours: the moods as pictures of what they make from the screen's hue, the three accents (the colour
  editor opens at a swatch), back to the wallpaper's, and intensity. Saved looks: each as its desk in
  miniature, plus this desk to save. Launcher and Desktop: every style as a picture over your wallpaper,
  sizes as tick sliders. Lighting: both keyboards side by side, each with its keys as they shine.
- Find more online: wallhaven inside the page. Describe what you'd like (or pick a recent search or an idea);
  the results are shaped for the screen you're editing and leave out what you have. Nothing is downloaded until
  you pick one: A adds it to your wallpapers, A again sets it. More brings the next ones. (`wallhaven.py
  --browse` / `--get`.) The old detailed theme panels are gone.
- One focus ring glides over it all: arrows or a pad's D-pad move it, A applies, B goes back to the sections
  and then out, LB/RB step the sections, PgUp/PgDn the screen, Y shuffles, X opens a look's or an accent's
  options. The pointer takes the focus where it rests.

**Bar**
- Docked (a window maximized or touching it), the islands fill the floor to its top: the launcher's jewel no
  longer stops short of it, and the icons sit in the floor's middle. The pins keep their size.

**Launcher styles** (new: settings `launcher.style`, `rice.py launcher style NAME`)
- Two launchers, each its own code: **Simplified** (the rows under a hero, as before; the default) and
  **Atom's** (new): your apps as an atom. Rings round a glass core that shows what has the focus: Pinned,
  Play (games with their art) and Recent on Home; categories, their apps and the app's own actions on Apps;
  a grid of Steam banners with play time and the library's buttons on Games; search as one ring of matches.
  Its Theme page is a dial of sections: your wallpapers as a colour wheel (one ring per mood, each where
  its colour is; the page wears the one you're on), sizes as gauges, choices as rings of options.
- Only the chosen style is loaded; a new choice applies the next time the launcher opens, and a style that
  fails to load falls back to Simplified. Any `ui/styles/NAME/Stage.qml` is a style.
- Simplified's top got the new look: the pages as words with a beam of accent light, a search field,
  plain theme and power buttons, the time with the date, on a gradient from the top edge.
- `rice.py walls-index`: every wallpaper's mood, hue and palette (for the colour wheel), cached.
- `rice.py launcher-data` now carries Steam's play time and last session for each game.

**Game controller** (new: `bin/pad.py`, `atom-plasma-pad.service`, feature `gamepad`)
- A controller drives the desktop: the left stick is the pointer, the right one scrolls, the D-pad and the
  buttons are the keys apps understand, Guide opens the launcher, View every window. Games get the
  controller to themselves.
- An on-screen keyboard (Atom Keyboard, on each screen's sheet) in the screen's palette: the active layout's
  keys from XKB, accented letters, typed as real key presses. It comes up on its own for a text field the
  controller clicked, drags out of the way by its bare parts (never from a key), and View sends it to the
  top of the screen and back.
- Atom Pad's input method (`pkg/atom-pad-im`, a small C program KWin starts as its input method): characters
  the layout can't type (accents on a US layout) go straight into the focused field. Where an app has no
  text-input support, the clipboard still carries them (and gets its own back).
- The launcher reads an Xbox controller's X and Y by their place (X opened the Theme page, Y the menu).

**Launcher**
- A left click on empty space no longer closes it (a missed tile did); a right click still does.

**Theme page**
- Hovering from one wallpaper to the next fades straight between them (it cut back to the wallpaper in use
  first), each one once its picture has loaded; items that show the same picture (colours, sizes) leave it
  alone.
- Every group is closed whenever the page opens, and it opens on what's in use. Your themes sit above the
  groups; the Taskbar group lives inside Desktop.
- Sizes are sliders in steps of 0.05, from 0.80× to 1.80×: the launcher's, and the top bar's, which now has a
  size of its own (it followed the taskbar's; `rice.py top size F`, settings `top.size`); the taskbar's size
  moved into the Taskbar group.
- "Blur style" is now "Backdrop style", with a fourth style, *Noisy only*: the sharp wallpaper under the
  grain (`rice.py backdrop matte|clear|noise|none`; `rice.py blur` still works). Settings move from
  `blur.style` to `backdrop.style` and from `ui.top` to `top.size` on their own (state version 3).

**CI**
- The test job installs libplasma (for qmllint) and the iCal libraries (for the calendar test).

## 1.0.0 (2026-11-15)

The first release: a KDE Plasma 6.8 (Wayland) desktop themed from its wallpapers, with its own shell.

**Theme engine** (`rice.py`, `atom/`)
- Palettes from each wallpaper (OKLab analysis, five moods), applied to KDE, the Plasma Style, KWin's borders,
  terminals, VS Code, Zen, btop, MangoHud, fastfetch, the boot surface, the login screen and RGB keyboards.
- Every screen gets the whole rice when screens come and go (`atom-plasma-displayd`), at a size worked out
  from each monitor's pixel density and viewing distance. Themes (presets) follow monitors between setups.

**Shell** (`qml/Atom`, `pkg/atom-native`, `plasmoids/`, `kwin/`)
- A bar of glass islands that shows on one screen at a time and docks under maximized windows.
- Atom Home: a full-screen launcher with Home, Games, Apps and a Theme page, driven by keyboard, pointer or a
  game controller; its search replaces KRunner.
- A status island with the tray, a control center, notifications by app, the clipboard history, a calendar
  with your Google Calendar, a power page, Glimpse (the task strip), desk widgets and room lights.
- Clawd, Claude Code's creature, on the bar and the desk, fed by Claude Code's hooks and status line.

**For contributors**
- `docs/ARCHITECTURE.md` and `CONTRIBUTING.md`; tests for the engine (golden outputs), QML run offscreen, a
  qmllint pass, the game controller (opt-in), and nested KWin sessions for the shell (`tools/nested/`).
- `rice.py install` sets everything up and migrates older setups (the programs moved to `bin/`, Clawd's
  hooks); `rice.py doctor` checks it.
