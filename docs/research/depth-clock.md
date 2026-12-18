# The desk clock's depth effect: research

Atom's desk clock can stand behind the wallpaper's foreground, the way the iPhone and some Android lock screens
put the time behind a photo's subject. This note covers how the phones do it, which model fits anime scenery,
and what was measured on the user's own wallpapers. The code is `atom/depth.py` and `bin/depth.py`.

## How the phones do it

**Apple (iOS 16 and later, "Depth Effect").** The Lock Screen editor runs on-device subject segmentation on the
photo. The subject is cut out and drawn in front of the clock, so the time sits between the background and the
subject. The rules people have pieced together (Apple doesn't publish thresholds):

- The subject's top must reach into the lower part of the time, but only a little. When it covers too much,
  the effect switches off until there's room again ([MacStories review][macstories]).
- No widgets under the clock. An inline widget above the clock (next to the date) can stay. Widgets under the
  clock turn the effect off ([MacStories review][macstories], [MacRumors][macrumors-howto]).
- Busy or abstract pictures with no clear subject don't get it ([iPhoneLife][iphonelife], [MakeUseOf][muo]).
- iOS 26 lets the clock grow taller into the empty space above the subject while staying tucked behind it
  ([MacRumors iOS 26 guide][macrumors-26], [Six Colors][sixcolors]).

**Google (Pixel).** Reports conflict on whether stock Pixels put the clock behind the subject. Coverage of
Android 16 QPR1 describes "Magic Portrait", which frames a cutout of the subject instead
([Android Authority][aa-magic]). Some guides describe a clock-behind-subject option ([Zedge][zedge]), while
third-party modules for Android 17 say the stock Pixel still lacks it ([PixelLockScreenEvolved][pixel-mod]).
Either way it follows Apple's model: a segmented subject over the clock.

**Samsung (One UI 8).** The "Stretch" or adaptive clock reshapes the digits around the subject instead of
hiding them, and it needs the subject to sit high enough to meet the clock ([SlashGear][slashgear],
[Samsung support][samsung]). It has no native clock-behind-subject effect. Users get one through Good Lock's
LockStar.

**What Atom takes from them:**
- Apple's composition: the date and the status line move above the time (iOS keeps them above too), and the
  foreground rises into the lower part of the digits.
- Apple's refusals: no spot, no effect. The plain clock stays where the layout puts it.
- A readability limit like Apple's: the top of the digits stays clear, no digit loses more than about half,
  and the foreground covers 6–30 % of the digits.

## What fits anime scenery

Most of the user's wallpapers are anime scenery: skies, horizons, silhouettes, small figures, cities, trees. A
phone's photo usually has one subject. These pictures often don't. That points to depth over segmentation:

| Model | Kind | Size | CPU time* | Licence | On the user's wallpapers |
| --- | --- | --- | --- | --- | --- |
| isnet-anime (skytnt/anime-seg) | anime character segmentation | 176 MB | 0.74 s | Apache-2.0 | Clean on big characters. Misses scenery entirely (houses, trees, skylines), misses small figures, and bled into clouds on one picture. |
| U²-Net-p | salient object | 4.6 MB | 0.13 s | Apache-2.0 | Blotchy masks, often the wrong "subject" (a cloud, the sky). |
| BiRefNet lite (Swin-T) | dichotomous segmentation | 224 MB | 7.4 s (up to 20 s) | MIT | The crispest masks: people, houses, a tree. Picks one salient thing and ignores layers. Large and slow. |
| **Depth Anything V2 Small (int8)** | **monocular relative depth** | **27 MB** | **0.94 s** | **Apache-2.0** | **Sees the layers: a figure, a railing, a tree, poles and wires, a skyline, a roof. The int8 file looks the same as the fp32 one (99 MB).** |

\* `onnxruntime` 1.32 CPU, 8 threads, on a Ryzen 7 7735HS, per 2560×1440 screen. The job uses 4 threads under
`nice`, so expect about 1.5 s.

Depth Anything V2's Base and Large models are CC-BY-NC-4.0. Only **Small** is Apache-2.0, so Small is the one
Atom can link to and credit.

A combination (depth for the layers, a segmenter for crisp edges) was weighed and dropped. BiRefNet would add
224 MB and up to 20 s per wallpaper. Crisp edges come almost free instead: a **guided filter** (He et al.)
snaps the depth mask's soft edges to the wallpaper's own edges at device resolution.

The comparison sheets (wallpaper | isnet-anime | U²-Net-p | BiRefNet | DA2 int8 | DA2 fp32) and the placement
results are under the team's notes (`out/clock-depth/models-*.jpg`, `placement-18-wallpapers.jpg`,
`closeups-depth.png`).

## From depth to "in front of the clock"

1. **Depth per screen.** The wallpaper is covered and cropped exactly as Plasma 6.8's image wallpaper does it
   (`TransientImage`: decode to cover the screen's device pixels, never upscale, then show a centred crop
   with floored offsets; `depth.fit`). It is scaled to 518 px on the short side (the model's patch is 14) and
   normalised to 0 far … 1 near.
2. **Planes.** The planes the clock can stand on are the depth's own splits: Otsu thresholds with two and three
   classes, kept only where the near and far sides lie well apart.
3. **Placement.** Each spot the layout allows (never the upper-left quadrant) and each plane is scored on the
   cell grid with integral images. Only spots that pass Apple's rules above count. The foreground's outline in
   the digits must also be a real step in depth, which keeps the ground or the sea's smooth slope from counting
   as an object. The spot may not be much busier than the plain clock's (`SLACK`). Out of 18 test wallpapers,
   the effect applied on 9 and the plain clock stayed on the other 9: abstract waves, faces filling the screen,
   and subjects too low or too thin. With layout v6's calmer placement (the plain spot it competes with) it
   applies on 8 of a fresh sample of 18 (`out/clock-depth/final-*`).
4. **The mask.** In front of the chosen plane, for the clock's box, at device pixels: a smooth step across the
   plane, a guided filter with the wallpaper as the guide (radius about 0.4 % of the screen's height), then a
   firm curve that keeps a pixel or two of soft edge.
5. **Drawing.** The clock window cuts the time out where the mask is, and the wallpaper Plasma already draws
   shows through. The result is the same picture as drawing a cutout over the clock. Atom doesn't draw a second
   copy of the wallpaper, whose pixels would have to match Plasma's resampling exactly at fractional scales.
   Only the mask has to line up, and its edges are soft.

## Where the code lives

`depth` is a **native** module (`atom/modules.py` NATIVE_MODULES, `default_enabled: False`), not an optional one
under `modules/`. It changes where Core's clock sits (`_layout`) and how Core's `ClockWindow.qml` draws, and an
optional module can't reach into either (Core never names an optional module, and the module contract has no
seam for moving the clock). What makes it heavy, the venv and the model, lives outside the repo and is downloaded
only when it's on; the code in Core imports neither numpy nor onnxruntime until the job runs.

## Reuse

The voice module's pattern (`modules/voice/bin/atom-voice`) is reused: a venv with pinned packages rebuilt when
its requirements file changes, and models pinned by URL and sha256, downloaded through a `.part` file and
checked before use. Its venv isn't shared. A module never depends on another module being installed, and the
depth venv only needs `onnxruntime`, `numpy` and `Pillow` (about 51 MB of wheels).

[macstories]: https://www.macstories.net/stories/ios-16-the-macstories-review/4
[macrumors-howto]: https://www.macrumors.com/how-to/disable-lock-screen-depth-effect-ios
[iphonelife]: https://iphonelife.com/content/troubleshooting-depth-effect-lock-screen-wallpaper-ios-16
[muo]: https://www.makeuseof.com/fixes-depth-effect-not-working-in-lock-screen/
[macrumors-26]: https://www.macrumors.com/guide/ios-26-lock-screen/
[sixcolors]: https://sixcolors.com/post/2026/06/i-keep-spacing-out-because-im-out-of-my-depth/
[aa-magic]: https://www.androidauthority.com/pixel-magic-portrait-wallpapers-3557769
[zedge]: https://blog.zedge.net/how-to-personalize-your-android-lock-screen-wallpaper/
[pixel-mod]: https://github.com/MrxSiN/PixelLockScreenEvolved
[slashgear]: https://www.slashgear.com/2051912/samsung-smartphone-adaptive-clock-details
[samsung]: https://www.samsung.com/us/support/troubleshoot/TSG10007610/
