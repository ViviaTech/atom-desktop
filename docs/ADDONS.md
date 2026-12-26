# Add-ons

Everything you see of Atom is made of things somebody could make: clock faces, materials, taskbar styles, widgets, buttons,
focus rings, switches. An **add-on** brings one or more of them. It's a folder with an `addon.json` and the files it names,
and Atom's own things are the same folders with the same file: what they can do, yours can.

- [Adding one](#adding-one)
- [Making one](#making-one)
- [addon.json](#addonjson)
- [Options](#options)
- [What it can bring](#what-it-can-bring)
- [On the taskbar](#on-the-taskbar) · [On the desktop's clock](#on-the-desktops-clock) · [In the strip at the top](#in-the-strip-at-the-top) · [Panels](#panels) · [Switches and what works in the background](#switches-and-what-works-in-the-background) · [Hooks](#hooks)
- [What Atom hands your QML](#what-atom-hands-your-qml)
- [Sharing it](#sharing-it)
- [When something goes wrong](#when-something-goes-wrong)

## Adding one

```
atom addon add ~/Downloads/tides.zip        # a folder, a .zip, a .tar.gz, or an https link to one (a GitHub page too)
atom addon                                  # the ones you added
atom addon update tides                     # the newest, from where it came
atom addon off tides                        # and on; everything it brings goes with it
atom addon remove tides
```

Before anything is added you're told what it is, what it brings, whether it works on this machine and what it can do:

| | |
|---|---|
| **Runs code** | It can do anything your own programs can. Add it only if you trust who made it. |
| **Only a shader** | It can't reach your files or the network. A bad one can slow the screen down. |
| **Only data** | Shapes, pictures, words and numbers: nothing in it runs. |

Looking runs nothing of it. Atom keeps **its own copy** of what you said yes to (`~/.config/atom-plasma/addons/`). If a file of
that copy ever changes by itself, the add-on is switched off and asks again. If the desktop crashes twice right after it started,
the add-ons that run code in it are switched off, the desktop starts without them, and a notification says which they are (it may
not have been their doing: try them one by one). From a text console, `atom addon off --all` does the same.

A clock face can be on the **lock screen** too, in the window where your password is typed; the question says so. Before the lock
screen wears one it's tried out on the side: one that doesn't open, or stops answering, never gets there.

## Making one

```
atom addon new bar marta.tides              # a working example, as your own: bar, button, style, face, figure, strip, ring, material, panel, switch, service
atom addon link tides                       # see it on your desktop, used from that folder
atom addon check tides                      # does everything in it work?
```

`new` copies one of [docs/examples](examples) and calls it as you said, all through. A **linked** folder is used where it is: change
a file and it's what the desktop uses at its next start (`systemctl --user restart plasma-plasmashell.service`). Materials are built
when they change; `atom addon link` again, or any change of the look, does it.

An add-on is called by who makes it and what it is, in small letters: `marta.tides`. That name goes everywhere: in the settings, in
commands, and in your QML.

```
tides/
    addon.json          what it is and what it brings
    Face.qml            the files of what it brings, named in addon.json
    plasmoid/           a taskbar widget (a Plasma widget)
    qml/Tides/          a QML module of its own, with a qmldir: import Tides
    systemd/            its units
    setup.py            its hooks
```

Leave out what you don't need. Files that start with a dot, `__pycache__` and the like aren't part of it.

## addon.json

```json
{
  "format": 1,
  "id": "marta.tides",
  "name": "Tides",
  "version": "1.2",
  "atom": "2.0",
  "by": "Marta R.",
  "line": "The sea at your harbour.",
  "options": [
    {"id": "harbour", "type": "choice", "name": "Harbour", "of": {"lisboa": "Lisboa", "porto": "Porto"}, "default": "lisboa", "look": true}
  ],
  "brings": [
    {"kind": "face", "depth": true},
    {"kind": "button", "id": "today", "name": "Today's tides", "panel": "calendar"}
  ]
}
```

| field | | |
|---|---|---|
| `format` | needed | `1` |
| `id` | needed | `maker.name`, small letters, digits and `-` |
| `name` | needed | what people call it |
| `version` | needed | numbers: `"1.2"` |
| `atom` | needed | the Atom you made it with, `"2.0"`. An older Atom refuses it; every later one takes it |
| `brings` | needed | what it adds: [below](#what-it-can-bring) |
| `line` | | what it is, in one sentence |
| `by`, `page` | | who made it, and a link to it |
| `icon` | | the name of a [Material Symbol](https://fonts.google.com/icons) |
| `accent` | | its colour on its card, `"#4488cc"` |
| `words` | | more words to find it by |
| `picture` | | a picture of it |
| `options` | | what can be set: [below](#options) |
| `on` | | `false`: it's added switched off (it does something big, or something you'd want to choose) |
| `needs` | | what the machine has to have: a word Atom knows (`"battery"`, `"steam"`, `"nvidia"`, `"arch"`, `"vscode"` ...: `KNOWN` in [atom/caps.py](../atom/caps.py)), or how to find it: `{"id": "xtide", "name": "XTide", "commands": ["tide"], "paths": ["~/.xtide"]}` (any one of them is enough). A list inside the list means any one of those |
| `colours` | | colours of its own for every palette: `{"tide": "#4488cc"}`, `pal.values.tide` in QML. A name the palette has already stays the palette's |
| `setup`, `hooks` | | [a program that runs with it](#hooks) |

Anything people read can be in several languages: `"name": {"en": "Tides", "pt": "Marés"}` (the English one is needed).

Every path is of a file in the add-on's own folder. A field Atom doesn't know isn't an error: `atom addon check` says so, with the one
you may have meant. A name that starts with `//` is a comment.

## Options

What can be set of an add-on, or of a clock face, a material, a ring or a taskbar style. Atom draws them, checks them, keeps them and
undoes them; a file never has to.

| field | |
|---|---|
| `id` | a word of letters, digits and `_` |
| `type` | `switch` (the default), `choice`, `number`, `text`, `colour`, `data` |
| `name`, `line` | what it's called, and more about it |
| `default` | what it is until somebody chooses. It has to be one it can be |
| `of` | a choice: what there is, each with its name: `{"soft": "Soft", "round": "Round"}` |
| `dots` | a choice: colours to show beside one: `{"soft": ["#aabbcc"]}` |
| `min`, `max`, `step`, `unit` | a number |
| `hint` | a text: what the empty field says |
| `group` | the heading it goes under |
| `look` | `true`: it changes what you see, so it's on the Theme page (a switch or a choice; any other type stays with the rest for now). The rest is on the add-on's page in Atom Settings |
| `hidden` | `true`: on no page (`atom set`), for people who know it. `data`, a list or an object of your own, has to be |

They're in the settings as `modules.marta.tides.config.harbour`, and those of a thing as `faces.marta.tides.size`
(`materials.`, `rings.`). `atom set` changes any of them. In QML:

```qml
import Atom
Prefs.moduleOpt("marta.tides", "harbour")       // always one it can be: the default needs no saying again
Prefs.moduleEnabled("marta.tides")
```

A face, a ring and a style are handed theirs: `options.size`. A material reads its by name: `m.glow`.

## What it can bring

Each thing in `brings` has a `kind`. All of them can have an `id` (where it brings two of a kind; else it's called as the add-on),
a `name`, a `line`, an `icon`, `words`, and a `file`, where it isn't called as Atom expects.

| kind | what it is | its file | example |
|---|---|---|---|
| `bar` | a widget of the taskbar | `plasmoid/` | [cups](examples/bar) |
| `button` | a button of the taskbar | none, or a `BarButton` | [downloads](examples/button) |
| `style` | how a taskbar looks | `Style.qml` | [slate](examples/style) |
| `face` | how the time looks, on the desktop and the lock screen | `Face.qml` | [corner](examples/face) |
| `figure` | something on the desktop's clock, or something it says there | `Figure.qml` | [sprout](examples/figure) |
| `strip` | something in the strip at the top of the screens | `Strip.qml` | [daylight](examples/strip) |
| `ring` | how the focus is shown | `Motion.qml` | [brackets](examples/ring) |
| `material` | what surfaces and windows are made of | `material.glsl` | [ember](examples/material) |
| `panel` | what a taskbar widget opens | (the widget's) | [cups](examples/bar) |
| `switch` | a switch of the Control Center, for the whole add-on | none | [awake](examples/switch) |
| `service` | what works in the background | `systemd/` | [awake](examples/switch) |

Four of them have a page of their own, beside Atom's own ones, with everything they're handed and can say:

- **style**: [qml/AtomBar/styles](../qml/AtomBar/styles/README.md)
- **face**: [qml/AtomLock](../qml/AtomLock/README.md)
- **ring**: [qml/Rice/selectors](../qml/Rice/selectors/README.md)
- **material**: [qml/Atom/materials](../qml/Atom/materials/README.md)

## On the taskbar

**A button** needs no QML: `{"kind": "button", "icon": "waves", "panel": "calendar"}`. A click does one thing:

| | |
|---|---|
| `panel` | opens a panel: one of Atom's (`calendar`, `control`, `clipboard`, `room`, `gamekeeper`, `apps`) or your own |
| `run` | runs a program: `["bin/tides", "--today"]`, a list of words. A path with a `/` is of your folder |
| `toggle` | `true`: turns the add-on on and off. The button is there either way |

With a `file`, its root is a [`BarButton`](../qml/Atom/BarButton.qml): it draws nothing, it says what the button shows now (`lit`,
`news`: a dot, `busy`, `tip`, `present`: off the taskbar while there's nothing to press) and hears the wheel and the other clicks.
Atom draws it as it draws all the others, on every style and edge. It's on the shelf of the taskbar's editor (Edit Taskbar, Widgets).

**A widget** is a Plasma widget (`plasmoid/metadata.json`, `plasmoid/contents/ui/main.qml`), so it can be anything. Say its id:
`{"kind": "bar", "widget": "com.marta.tides"}`; with `"slot": "meters"` or `"status"` it comes with the others of that island on its
own. What makes it one of Atom's taskbar, all in [the example](examples/bar/plasmoid/contents/ui/main.qml):

- `RicePalette` for its colours and `BarContext` for its size: everything is drawn `pal.uiScale * ctx.grow` times its size.
- It works on a taskbar at the side too (`ctx.upright`).
- `readonly property var riceFit: [120]`: how wide it is, so the taskbar can tell when room runs out. One that gets smaller then says how
  wide it is at each step ([BarFit](../qml/Rice/BarFit.qml)).
- `fullRepresentation: Item {}`, even if it's never shown: Plasma draws nothing of a taskbar widget without one.
- `Plasmoid.status` is `HiddenStatus` while `Prefs.moduleEnabled(...)` is false.
- A timer runs only while `Shell.barShown(screenName)`.

## Panels

`{"kind": "panel"}` beside a widget of the taskbar: the panel's content is drawn on Atom's sheet, which grows out of the widget. In the widget:
`PortalHost { widget: root; kind: "marta.tides"; screenName: root.screenName; popup: root.popup }`, and `Shell.toggle(...)` or an Atom
`Island` with the same `kind` opens it. `"keys": "Meta+T"` opens it from anywhere, if nobody has those keys.

## On the desktop's clock

A `figure` is on the desktop's clock, whichever face it wears. `"when": "shown"` names a switch of the add-on's options that takes it off.
Its root fills the clock's window and is **handed what it has a property for**, and nothing else:

| property | |
|---|---|
| `clockWindow` | the clock: `accent`, `dark`, `timeSize`, `setNotice()`, `clearNotice()` |
| `desk` | the desktop: `pal` (the palette), `now`, `weather`, `player`, `screenName` |
| `col`, `timeRow`, `anchorItem` | for one that stands on the digits: their places add up to its own. Several figures get a digit each |
| `hovered` | the pointer is over the clock |

Under a face, only the items it names take clicks (`readonly property var touch: [item]`): every other click goes to the desktop.

It can say something under the time: `clockWindow.setNotice("marta.tides", {active: true, priority: 1, text: "High tide at 14:20",
color: "#4488cc", onClick: () => ...})`, and `clearNotice("marta.tides")` when it's over and in `Component.onDestruction`. One message
is shown at a time, the highest `priority`.

## In the strip at the top

A `strip` is drawn over the band at the top of every screen, and over a fullscreen window if it wants to be. Clicks go through it. Its
root is an `Item` that Atom makes as wide as the screen and as high as the band, handed what it has a property for:

| property | |
|---|---|
| `stripH` | how high the band is: nothing is drawn below it (over a fullscreen window there are a few px more) |
| `screenObj` | the screen: `name`, `width` ... |
| `pal` | the screen's palette |
| `fullscreen` | something covers the screen |

`property bool overlayVisible` says when there is something to show. While it's `false` Atom takes its window away, and a game runs as if
it weren't there. Without the property it shows whenever nothing covers the screen.

## Switches and what works in the background

`{"kind": "switch", "says": {"on": "Doesn't sleep", "off": "Sleeps as usual"}}` is a switch of the Control Center that turns the add-on on
and off, with everything it brings. It's the only thing that stays while the add-on is off (and a button with `toggle`).

`{"kind": "service", "units": ["tides.timer"], "starts": ["tides.service"]}`: systemd units of yours, in `systemd/`. `units` run while the
add-on is on; `starts` are the ones those start (a timer's service), so Atom leaves them alone. Every one of them is a file there, with
a name of your own: a system's unit isn't an add-on's to start or stop. With `needs` (the words of the add-on's `needs`) they only run
where that's there. After an update the ones that run are started again.

A unit finds its files at `%h/.config/atom-plasma/addons/marta.tides/now/`, which is always the version that's on. Write nothing there: a
file that changes switches the add-on off, and an update starts from new ones. What you keep goes in `~/.local/state` or `~/.cache`.

## Hooks

`"setup": "setup.py"` names a program (Python, or anything that can be run) for what files can't say. It's called with one word, and only
for the `hooks` you name (`enable` and `disable` if you don't):

| hook | when | it answers |
|---|---|---|
| `enable`, `disable` | it's switched on or off. Either can be called twice | |
| `install` | `atom install` and every update of Atom, while it's on. `--dry`: say it, do nothing | `{"done": [], "blocked": [], "notes": [], "rewritten": []}` |
| `uninstall` | it's removed, or Atom is. Undo what you did outside your folder. `--purge`: your caches too | the same |
| `doctor` | `atom doctor`, while it's on | `[{"ok": true, "what": "the harbour answers", "fix": ""}]` |

Answers are JSON on the standard output; a hook that fails (an exit status other than 0) is named with the last line it wrote.

## What Atom hands your QML

`import Rice` is how Atom looks: `RicePalette` (the screen's colours, live), `Tokens` (sizes, radii, durations), `Glyph` (icons), `Pill`,
`PopupHeader`, `WatchedJson` (a file, read again when it changes). `import Atom` is the shell: `Prefs` (settings), `Shell` (panels),
`Island`, `BarButton`, `Bus`. Atom's own things use nothing else, so whatever one of them does is an example.

Four habits keep a desktop fast: watch, don't poll; no program started for what a file says; nothing that moves for ever; nothing at all
while nobody sees it (`Shell.barShown(screen)`). Use `Tokens.ms(200)` for durations: they follow the person's animation speed.

These two modules are Atom's inside too, and grow with it. What this page and the four beside it name is kept working for as long as
`format` is 1; for anything else, `atom` in your addon.json says what you tried it with.

## Sharing it

A folder in a repository on GitHub, GitLab or Codeberg is enough: people add its link. So is a `.zip`. To update, raise `version` and
push; `atom addon update` shows people what's new in it and what's gone, and asks.

A material can be one file, with its `addon.json` in the comment it starts with:

```glsl
/* addon.json
{"format": 1, "id": "marta.tides", "name": "Tides", "version": "1.0", "atom": "2.0", "brings": [{"kind": "material"}]}
*/
vec4 atomMaterial(AtomMaterial m) { ... }
```

At most 64 MB and 2000 files. No links to files outside the folder, no `import` of code from anywhere else, and no compiled QML plugin:
Qt would load one while Atom still looks. Names and lines are plain text. It can't use a name of Atom's, of the system's or of another
add-on's (its id, its widget, its QML module, its units).

## When something goes wrong

`atom addon check PATH` compiles every QML file and builds every shader, and names the file, the line and the field. `atom doctor` says what
of the added ones can't be used and why. A face, a style, a ring or a material that doesn't load leaves Atom's own in its place; the
reason is in the journal: `journalctl --user -b -t plasmashell | grep -i tides`.

Folders made for Atom before 2.0.0-alpha.9 (`module.json`, `material.json`, `style.json`, `selector.json`, `face.json`) can still be added
as they are. The ones that were in `~/.config/atom-plasma` came over by themselves.
