# Materials

A material is what Atom's surfaces are made of: the taskbar's islands, the launcher (and the power page), the
sheets, notifications, the on-screen keyboard and the game menu, and, drawn by KWin, the space under see-through
app windows. Each screen wears three (one for its taskbar, one for its launcher, one for its windows); pick them on
the Theme page (Materials) or with `atom material NAME`.

Every material is a **field as big as the screen**, and every surface wearing it shows its own cut of that field,
so the islands, the launcher and the windows of one screen wear exactly the same material.

Built in, each one a folder here in the same format as yours:

| id       | name         | kind        | what it is |
|----------|--------------|-------------|------------|
| `solid`  | Solid        | opaque      | The palette's tonal gradient, top-lit. |
| `satin`  | Satin        | opaque      | The same with a brighter light and fine grain. |
| `aurora` | Aurora       | opaque      | The palette's three accents as a soft mesh. |
| `matte`  | Sanded glass | live        | KWin's live blur of whatever is behind, under fine frosted grain. |
| `clear`  | Blur         | live        | KWin's pure live blur of whatever is behind, windows included. |
| `none`   | Clear        | transparent | True transparency: nothing painted, no blur; what lies behind shows straight through. |

Liquid glass (`liquid`) isn't one of these: it bends what lies behind it, so it is a shader of its own
(`qml/Atom/LiquidGlass.qml`), not a field.

## Making your own

A material is a folder (its name is its id: lowercase letters, digits and `-`, a letter first):

```
ember/
    material.json     what it is: name, kind, the inputs it reads, its parameters
    material.glsl     one function: the colour of its field at a point of the screen
```

Check it, build it and keep it:

```
atom material add ~/Downloads/ember          # checks it, builds it for Atom and for KWin, keeps it
atom material ember                          # wear it everywhere (or pick it on the Theme page)
atom material list                           # every material there is (* = worn somewhere)
atom material set ember glow 0.8             # a parameter (or on the Theme page, under the cards)
atom material remove ember
```

`add` copies the folder to `~/.config/atom-plasma/materials/<id>/`; adding one with the same id again replaces it
(edit, add, look). `atom material check PATH` does everything `add` does but keep it. A whole material also fits
in one file, to pass around: a `.glsl` file starting with its manifest in a comment (`add` makes a folder of it):

```glsl
/* material.json
{"format": 1, "name": "Ember", "kind": "opaque", "inputs": ["palette"]}
*/
vec4 atomMaterial(AtomMaterial m) { ... }
```

`docs/examples/materials/ember/` is a small one to start from.

### material.json

| key | | |
|---|---|---|
| `format` | `1` | |
| `name` | required | as the Theme page shows it (up to 32 characters) |
| `description` | | one sentence, on its card |
| `author` | | |
| `kind` | `"opaque"` (default) | a field you compute: it hides whatever is behind; Atom dithers it against banding |
| | `"wallpaper"` | it shows the screen's picture (reads `frost` or `wallpaper`): it hides the windows behind |
| | `"live"` | it lies over KWin's live blur of whatever is behind, windows included: its alpha lets the blur show |
| | `"transparent"` | true transparency with no blur behind: its alpha lets whatever is behind show sharp |
| `inputs` | `["palette"]` | what it reads besides the palette: `"frost"`, `"wallpaper"`, `"time"` (see below) |
| `params` | `[]` | up to 4: `{"id": "glow", "name": "Glow", "min": 0, "max": 1, "step": 0.05, "default": 0.6}` (`step`: at most 100 from `min` to `max`, default 20; each one a slider on the Theme page, under the cards) |
| `grain` | `0` | Atom's fine grain over it (0..1; Sanded glass 0.05, Satin 0.075) |
| `veilScale` | `1` | how much of a surface's veil (the palette's darkest surface laid over it so text reads) it takes: Aurora 0.42, so its colours stay |
| `surfaces` | `{"veil": 0}` | the veil on surfaces carrying icons and text: the bar's islands, the sheets, the keyboard |
| `windows` | `{"veil": 0, "grain": 0}` | how it lies under app windows (KWin); `false`: nothing under them (Blur) |

### material.glsl: the contract

One function, called for every pixel of every surface that wears the material:

```glsl
vec4 atomMaterial(AtomMaterial m)
```

`m` says where on the screen the pixel is and what the screen's palette is:

| field | |
|---|---|
| `vec2 uv` | where on the screen, 0..1 (`(0, 0)`: its top left) |
| `vec2 pos` | the same in logical px (a cell per px lines up across surfaces, as the grain does) |
| `vec2 screen` | the screen's size, logical px |
| `float dpr` | device px per logical px |
| `float light` | 1 on a light palette, else 0 |
| `float time` | seconds (needs `"time"`); 0 where nothing animates, see below |
| `float ripple` | a ripple's glow at this point (0..0.22: the launcher opening as a growing circle); add it or not |
| `vec3 base`, `high` | the palette's darkest surface and a high one |
| `vec3 primary`, `secondary`, `tertiary` | the palette's three accents (from the wallpaper, or picked by hand) |
| `float <param>` | each parameter by its id: `m.glow` |

It returns the field's colour: **non-linear sRGB** (the encoding the palette's colours come in), alpha **not**
premultiplied. Opaque and wallpaper materials are opaque whatever alpha they return; a live material's alpha is how
much of it covers the blur. (Stay in sRGB on every screen: under windows, KWin's effect turns what you return into the
colours of an HDR or dimmed screen.)

What it can call besides GLSL's own functions:

| | |
|---|---|
| `vec3 atomFrost(vec2 uv)` | the screen's wallpaper, frosted (needs `"frost"`). Where the frost comes from is Atom's business: today a pre-blurred copy of the wallpaper; it may become a blur of what is really behind. |
| `vec3 atomWallpaper(vec2 uv)` | the screen's wallpaper, sharp (needs `"wallpaper"`) |
| `float atomHash(vec2 p)` | a stable pseudo-random number in 0..1 for a point (Atom's grain uses it) |

Atom does the rest, the same for every material (`frame.frag`): the surface's shape (rounded corners, a ripple's
circle), the veil, the grain, the light along its top, the hairline rim, the opacity.

**Rules** (`add` refuses a material that breaks one, naming the line): define `atomMaterial` once, with that
signature; no `#version`, `#extension`, `layout`, `uniform`, `in`/`out` globals or samplers (the frame owns them);
no texture reads of your own (`atomFrost`, `atomWallpaper`); loops only as `for (int i = A; i < B; i++)` with whole
numbers and at most 64 turns (no `while`); no constant arrays or array constructors (NVIDIA's GLSL rejects them);
names starting `atom`, `Atom` or `qt_` are Atom's; up to 64 KiB. Your material runs in KWin, under every
see-through window: keep it cheap.

**Time.** A material that moves asks for `"time"`. It moves only where a frame per refresh is affordable: the
launcher and the power page while they show, and its card on the Theme page while the card has the focus or the
pointer. On the taskbar, the sheets and under app windows `time` stays 0. Design it to look right standing still.
It wraps every hour.

## How it is built, where it goes

`add` composes the material into Atom's frame and builds it twice:

- **Qt**: a `.qsb` (Qt's `qsb`, every backend), loaded by Atom Material (`qml/Atom/Material.qml`).
- **KWin**: plain GLSL (the fragment stage, as KWin compiles it: GLSL ES 3.00 or desktop GLSL with KWin's own first
  lines), checked with `glslangValidator` when it's installed. The `atom_glass` effect compiles it at runtime: no
  rebuild of the effect, no relogin.

| | |
|---|---|
| `~/.config/atom-plasma/materials/<id>/` | yours, as added |
| `~/.local/state/rice/materials/<id>/` | its builds, named by a hash of what was built (`<hash>.frag.qsb`, `<hash>.kwin.frag`; `material.frag` is the whole shader, to read) |
| `~/.local/state/rice/materials.json` | the list the shell reads (Atom Prefs): each material's manifest, builds and the frame it was built against |
| settings `material_params.<id>.<param>` | its parameters' values |
| `~/.local/state/rice/window-materials.json` | what KWin draws under windows: per output `material`, `shader` (your build's GLSL), `params`, `frost`, `wallpaper` |

A material built against an older frame is left out until it's rebuilt: `atom material sync` (every re-theme and
pick runs it too) rebuilds what changed. Saved looks keep the materials and their parameters; a look naming one
you've removed leaves that part as it is.

**When a shader fails anyway** (a driver stricter than the checks): the surface draws nothing of the material (Atom
Material hides itself and says why in the journal), and KWin draws no underlay for it (`atom.glass` in the journal,
once). Nothing else breaks.

## For Atom's maintainers

The built-in materials are built into the repo: each folder's `material.frag.qsb`, and `builtin.js` (their
manifests for QML, and the frame's hash). After changing one, or `frame.frag`:

```
python3 -m atom.material_kit build
```

`tests/test_materials.py` says when they're stale. KWin's effect compiles the built-ins in at its own build
(`pkg/atom-glass/material_shader.py`), so they never depend on files at runtime; rebuild it too.

Where a material's pictures come from is Atom's alone, so it can change without touching any material: in the
shader, `atomFrost`/`atomWallpaper` are written in one place (`atom/material_kit.py`, `compose()`: bump `KIT` when
that changes, which rebuilds every material, yours included); on the Qt side `Material.qml`'s two Images feed them;
in KWin `MaterialUnderlay::picturesFor` picks a draw's textures (and which a material reads comes from what its
shader samples). A live blur as the frost goes there.

**Fades.** A new wallpaper, palette or material fades in over the old one, as Plasma's image wallpaper fades (as
long, along the same curve, at the animation speed: window contract `fade`, palette `_wallFade`, both from
`atom/kde.py`). It is the pipeline's: each layer of the fade is a whole material drawn with its own pictures and
colours (KWin `MaterialUnderlay::Layer`, Atom Material's `Layer`), so yours fades like the built-ins, with nothing to
do. Tests: `tests/test_materials.py` (Atom Material, offscreen), `tools/nested/test-material-fade.sh` (KWin).

Tests: `tests/test_materials.py` (the built-ins, offscreen), `tests/test_material_plugins.py` (adding, checking,
removing, the example drawn), `tools/nested/test-window-material.sh` (KWin: built-ins, the example and a broken
shader under a real window).
