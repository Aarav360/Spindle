# Turntable

A desktop turntable for YouTube Music on macOS, in the spirit of [Vinyl for Mac](https://vinylformac.com).
Your desktop becomes a rendered listening room. The song you're playing shows up on the
record label and on the sleeve leaning against the wall, the record spins, and the tonearm
moves across it as the song plays.

Vinyl only works with Spotify and Apple Music. This works with YouTube Music, through
[Kaset](https://github.com/sozercan/kaset), a free, native YouTube Music app.

![The listening room](art/previews/room-wide-full.png)

*The scene with placeholder covers. In the app, the left sleeve and the label show the
current song's album art, and the stack on the right shows the last four songs played.*

> A personal project, not affiliated with Vinyl or its makers. All artwork is original:
> the room is built from a Blender script in this repo, and nothing is taken or traced from Vinyl.

## What it does

- **Album art in the scene.** The current cover is warped onto the sleeve and the record
  label at the camera's angle, and multiplied with the room's lighting, so the lamp glow,
  window light and plant shadows fall across it.
- **A real-feeling turntable.** The label spins at 33⅓ rpm. The tonearm swings onto the
  record when music starts, moves inward through the song, and returns to its rest on pause.
- **Recently played.** Previous songs go onto a stack of sleeves, newest at the front.
- **Light on your Mac.** About 45 MB of memory and 0.1% CPU while the record spins. The spin
  runs in Core Animation, so the app does no work per frame. It stops completely when windows
  cover the record, the display sleeps, the screen is locked, or the music is paused.
- **Menu bar only.** No Dock icon. The menu shows the current song and quick links to Kaset
  and to the macOS permission setting.

## Requirements

- macOS 14 or later, Apple silicon
- [Kaset](https://github.com/sozercan/kaset) and a YouTube Music account (Premium for full playback):
  ```bash
  brew install --cask kaset
  ```
- Xcode command-line tools (Swift 6) to build

## Build and run

```bash
scripts/build-app.sh --run
```

This builds `build/Turntable.app` and launches it. The first time it reads Kaset, macOS asks
whether Turntable may control Kaset. Click **Allow**. If you said no, turn it on in
System Settings › Privacy & Security › Automation.

The app is signed ad hoc unless your Mac has an Apple Development certificate (add your
Apple ID in Xcode › Settings › Accounts for a free one). With ad hoc signing, macOS may ask
for the Kaset permission again after each rebuild.

Useful options:

```bash
open build/Turntable.app --args --demo playing        # fake song: try it without touching your music
build/Turntable.app/Contents/MacOS/Turntable --snapshot scene.png   # render the scene with live data to a PNG
swift test                                             # 36 tests
```

## How it works

```
Kaset ──Apple event "get player info" (JSON)──▶ TurntableCore ──▶ desktop window (Core Animation)
         polled every 1 s playing, 5 s paused,                     plate + sleeve art + label + tonearm
         never while Kaset is closed
```

- **`Sources/TurntableCore`**: no UI. Talks to Kaset, parses its JSON, decides how often to
  poll, and does the scene maths: the perspective mapping (homography) for the art, which
  tonearm frame to show, and whether windows cover the record.
- **`Sources/Turntable`**: the app. One click-through window per display at desktop level
  (above the wallpaper, below your icons), the menu bar item, and the layer tree:
  - `plate`: the Blender render, with blank sleeves, a blank label and no tonearm
  - `sleeves`: album art in a perspective layer per sleeve, multiplied with the plate and
    cut to the visible part with a mask
  - `label`: album art in the record's plane, multiplied the same way, spinning
  - `arm`: one of 47 pre-rendered tonearm frames, each with its own shadow

The record itself is part of the background picture: grooves look the same at every angle,
so only the label needs to turn.

## The scene

[`art/scene/build_scene.py`](art/scene/build_scene.py) builds the whole room in Blender from
primitives, procedural materials and four CC0 texture scans from [Poly Haven](https://polyhaven.com)
([credits](art/textures/CREDITS.md)). Edit the script rather than the saved `.blend`, which is
rebuilt from it.

Preview a render:

```bash
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python art/scene/build_scene.py -- \
    --framing wide --out preview.png --res 1280x800 --samples 96
```

Re-export the scene the app uses (about 15 minutes on an M-series GPU; `--resume` keeps files already rendered):

```bash
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python art/scene/build_scene.py -- \
    --framing wide --out /dev/null --res 3024x1964 --samples 192 --export App/Scenes/listening-room
sips -s format heic -s formatOptions 90 App/Scenes/listening-room/plate.png --out App/Scenes/listening-room/plate.heic
rm App/Scenes/listening-room/plate.png
```

This writes the background, tonearm frames, sleeve masks, placeholder covers and a
`scene.json` that says where everything sits in the picture.

## Measuring

[`tools/measure/measure.swift`](tools/measure/measure.swift) samples memory, CPU and
estimated power for an app and its helper processes:

```bash
swift tools/measure/measure.swift Turntable Kaset --minutes 5 --interval 5
```

## Status

Working: reading Kaset, the wide framing with live album art, recent covers, tonearm,
spin, and freezing when hidden.

Still to do: mid and close framings, a transparent mode (just the console and turntable over
your own wallpaper), settings (displays, launch at login, low power), and synced lyrics.
[`PLAN.md`](PLAN.md) has the full plan, decisions and measurements.
