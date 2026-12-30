# Working on Spindle

How the app is put together, how to try things without touching your music, and how the
scenes are made. For installing and using Spindle, see the [README](../README.md).

- [Trying things out](#trying-things-out)
- [How it works](#how-it-works)
- [The scenes](#the-scenes)
- [Measuring](#measuring)

## Trying things out

These options are for testing. Apart from the first, they run the program inside the app
directly; `S` below stands for `build/Spindle.app/Contents/MacOS/Spindle`. Options that pick
a scene, lyrics or a sky use a scratch copy of the settings, so yours aren't changed.

A fake song, without touching your music:

```bash
open build/Spindle.app --args --demo playing
```

| To | Run |
|---|---|
| Render the scene with live data to a PNG | `S --snapshot scene.png` |
| Try a scene and lyrics | `S --demo playing --demo-song "Let It Be/The Beatles/243" --scene late-night --lyrics wall --snapshot scene.png` |
| Try a lyric's look and what it does while paused | `S --demo paused --lyrics wall --lyric "Hold on" --lyric-style '{"shadow":"glow","size":1.3}' --paused-lyrics '{"mode":"dim","delay":0}' --snapshot lyric.png` |
| Watch song changes, one every 8 s | `S --front --demo playing --demo-cycle 8` |
| Watch pause and play | `S --front --demo playing --demo-taps 4,4.5,8,11` |
| Watch cards tossed onto a pile | `S --front --demo playing --demo-cycle 4 --demo-pile 10` |
| See the Greenhouse at any hour | `S --demo playing --scene greenhouse --sky fixed --hour 13.5 --snapshot noon.png` (or `--sky clock`, `--sky cycle`) |
| Follow the first music tab, just this run | `S --source browser --follow-music-tab` |

`--front` puts the scene above your windows instead of on the desktop. The demo's card pile is
the same on every launch, so two snapshots of it can be compared byte for byte.

Run the tests with:

```bash
swift test
```

## How it works

```
Kaset ──Apple event "get player info" (JSON)──▶ SpindleCore ──▶ desktop window (Core Animation)
         polled every 1 s playing, 5 s paused,                     plate + sleeve art + card + lyric
         never while Kaset is closed                                + label + tonearm + subtitles
LRCLIB ──one lookup per song, only with lyrics on──▶ synced lines, timed from Kaset's position
Chrome tab ──extension: media session + <video>/<audio>, sent on change──▶ WebSocket on 127.0.0.1
```

**`Sources/SpindleCore`** has no UI. It talks to Kaset, parses its JSON, decides how often to
poll, and does the scene maths: the perspective mapping (homography) for the art, which
tonearm frame to show, and whether windows cover the record.

**`Sources/Spindle`** is the app: one click-through window per display at desktop level
(above the wallpaper, below your icons), the menu bar item, and the layer tree. The menu also
offers a link to open your music app, or the permission setting, when one is needed.

| Layer | What it is |
|---|---|
| `plate` | The Blender render, with blank sleeves, a blank label and no tonearm |
| `scenery` | The Night Train's view: a still sky and four strips sliding past at their own speeds |
| `curtains` | The Night Train's: 96 pictures from drawn back to closed, decoded in the background just ahead of the sweep |
| `day` | The Greenhouse's moving day, which takes over the plate (see below) |
| `sleeves` | Album art in a perspective layer per sleeve, multiplied with the plate and cut to the visible part with a mask |
| `card` | The song and artist, printed into an image when the song changes and placed on the card the same way |
| `card pile` | Past cards lying flat on the console, placed in 3D with the scene's camera and lit from `pile-light.png`, a render of card stock lying there |
| `wall lyric` | The current line, drawn in the wall's plane in the chosen style, its colour dimmed to the wall's light |
| `label` | Album art in the record's plane, multiplied the same way, spinning |
| `arm` | The nearest of 228 tonearm frames, one every 0.2°, each with its own shadow |

A few things worth knowing:

- **The record** is part of the background picture. Grooves look the same at every angle, so
  only the label needs to turn. The spin runs in Core Animation, so the app does no work per
  frame.
- **The tonearm** moves a pixel or two at a time, since its frames are 0.2° apart, and eases
  in as it arrives. The curtains chase where they should be in the same way, so pressing play
  part way turns them round.
- **A tossed card** flies out of the stand, falls flat face up, lands and slides to a stop.
- **Lyrics** use a timer that fires only when the line changes, so nothing is redrawn between
  lines.
- **The Greenhouse's day** is five renders of the room, each lit by one thing alone (lamps,
  sun from the left, sun from the right, skylight, and what shows through the glass). The
  graphics chip adds them up for the hour, over a sky it paints itself: ten times a second in
  the ten-minute day, every 20 seconds by the clock, once for a fixed time. `DayClock` says
  what the light is when. The tonearm and old cards fade between night and noon pictures.
- **Memory at rest.** Whenever no new picture of the sky is due, the Greenhouse lets go of
  its five renders and its spare picture and reads them again when needed. Song cards have
  their noon picture only while there is daylight.

## The scenes

Blender is only needed to re-render the scenes. The rendered scenes are in the repo.

[`art/scene/build_scene.py`](../art/scene/build_scene.py) builds the scenes in Blender from
primitives, procedural materials and four CC0 texture scans from
[Poly Haven](https://polyhaven.com) ([credits](../art/textures/CREDITS.md)). Edit the script
rather than the saved `.blend`, which is rebuilt from it. The turntable, sleeves, card and
export are shared; what is around them is in
[`listening_room.py`](../art/scene/listening_room.py),
[`night_train.py`](../art/scene/night_train.py) and
[`greenhouse.py`](../art/scene/greenhouse.py), picked with `--place room`, `--place train` or
`--place greenhouse`.

Preview a render:

```bash
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python art/scene/build_scene.py -- --framing wide --out preview.png --res 1280x800 --samples 96
```

Re-export every scene the app uses (listening-room, late-night, close-up, night-train,
greenhouse, turntable-only):

```bash
scripts/export-scenes.sh
```

Or name the ones you want. The Night Train takes about nine minutes on an M5 Pro.

```bash
scripts/export-scenes.sh late-night
```

Each export writes the background, tonearm frames, sleeve and card masks, placeholder covers
and a `scene.json` that says where everything sits in the picture, including the patch of
wall the lyrics are painted on and the camera and console for the card pile.

| Option | What it does |
|---|---|
| `--mood` | `evening`, `late` or `day` |
| `--framing` | `wide`, `mid` or `close` |
| `--turntable-only` | Just the turntable on a transparent background with its own shadow |
| `--pile-only` | Re-renders just the card pile's light into an existing export, in a few seconds |
| `--day-only`, `--arm-day` | The Greenhouse's layers of light and its noon tonearm frames (see [`day_cycle.py`](../art/scene/day_cycle.py)) |

The Greenhouse is exported twice over: as it looks at dusk, then as the layers of light its
moving day is made of.

### Packing

Each exported scene is then packed by [`scripts/pack-scene.py`](../scripts/pack-scene.py),
which makes the files smaller without changing what is drawn:

- **Masks** keep only their transparency.
- **Every PNG** is squeezed as hard as PNG allows.
- **Hidden colour** is cleared. Blender leaves a colour under fully see-through pixels, which
  is never drawn but is a third of a tonearm frame's weight.
- **Placeholder covers** are shared: one set in `App/Scenes/shared`.
- **The Greenhouse's layers of light** are the one exception to "nothing changes". They are
  compressed for the graphics chip, with a difference too small to see.

## Measuring

[`tools/measure/measure.swift`](../tools/measure/measure.swift) samples memory, CPU and
estimated power for an app and its helper processes:

```bash
swift tools/measure/measure.swift Spindle Kaset --minutes 5 --interval 5
```
