# Spindle

**A turntable for your desktop.**

A desktop turntable for your music on macOS, in the spirit of [Vinyl for Mac](https://vinylformac.com).
Your desktop becomes a rendered listening room. The song you're playing shows up on the
record label and on the sleeve leaning against the wall, the record spins, and the tonearm
moves across it as the song plays.

Vinyl only works with Spotify and Apple Music. This works with YouTube Music, through
[Kaset](https://github.com/sozercan/kaset), a free, native YouTube Music app, and also with
Apple Music and Spotify, and with a music tab in Chrome (YouTube Music, Spotify and other players
on the web) through a small browser extension. Pick one in Settings › Music App, or Automatic for
whichever app is playing.

![The listening room](art/previews/room-wide-full.png)

*The scene with placeholder covers. In the app, the left sleeve and the label show the
current song's album art, and the stack on the right shows the last four songs played.*

![Night Train](art/previews/night-train.png)

*Night Train: lyrics on the panel, and the song on a train ticket.*

![Greenhouse](art/previews/greenhouse.png)

*Greenhouse: lyrics on the fogged glass, and the song on a plant label.*

| Late Night | Close-Up | On your own wallpaper |
|---|---|---|
| ![Late Night](art/previews/room-late-night.png) | ![Close-Up](art/previews/room-close-up.png) | ![Wallpaper mode](art/previews/wallpaper-mode.png) |

> A personal project, not affiliated with Vinyl or its makers. All artwork is original:
> the scenes are built from a Blender script in this repo, and nothing is taken or traced from Vinyl.

## What it does

- **Album art in the scene.** The current cover is warped onto the sleeve and the record
  label at the camera's angle, and multiplied with the room's lighting, so the lamp glow,
  window light and plant shadows fall across it.
- **A real-feeling turntable.** The label spins at 33⅓ rpm. The tonearm swings onto the
  record when music starts, creeps inward through the song, and returns to its rest on pause.
  It's rendered every 0.2°, so it moves a pixel or two at a time and eases in as it arrives.
- **Recently played.** Previous songs go onto a stack of sleeves, newest at the front.
  Settings › Now Playing › Recently played clears it.
- **Now playing, on a card.** The song and artist are printed on a little card in a walnut
  stand on the console, lit by the room like everything else. When the song changes, the
  old card is tossed onto a pile beside the stand: it flies out, falls flat face up, lands and
  slides to a stop, so a messy pile of the last 24 songs builds up over time. Settings ›
  Now Playing › Card pile clears it.
- **Synced lyrics.** The line being sung, either painted on the wall above the turntable or
  as subtitles. Lyrics come from [LRCLIB](https://lrclib.net), a free, open lyrics database
  with no account. Only the song's title, artist, album and length are sent, once per song,
  and only while lyrics are turned on. Settings › Lyrics sets their timing, what they do
  while paused (keep showing, dim, fade out, hide, or show "Paused"), and the wall line's
  font, weight, size, colour, opacity, shadow or glow and alignment, with a live preview on
  the scene's wall.
- **Five scenes, or your own wallpaper.** The Listening Room (evening), Late Night (the same
  room lit only by the lamp and candles), Close-Up (in on the turntable and the card), Greenhouse
  (a potting bench at dusk among monstera, orchids, ferns and trailing pothos, where the song card is
  a plant label in a little pot, and a day goes by outside) and Night
  Train (a sleeper cabin with mountains, villages and pines going by outside, where the song card is a
  train ticket). The train moves while music plays; on pause it glides to a stop and the
  curtains draw closed (Settings › Scene can keep them open). In the Greenhouse, Settings › Scene
  picks the sky: a whole day every ten minutes while music plays, the same time as your Mac's clock, or one
  time you choose. The lamps carry the night, the sun throws leaf shadows
  by day. Or just the turntable, standing at
  the bottom of your own wallpaper.
- **Every display, or one.** Pick which displays show the scene.
- **Hide desktop icons and widgets.** One switch for an uninterrupted view. Nothing is moved
  or deleted and Finder's settings aren't touched: Spindle's window just sits in front of
  the icons and widgets (still behind every app window) and catches clicks on the desktop, so
  you can't click a file you can't see. "Click wallpaper to reveal desktop" still works: a
  click shows the desktop and the next brings your windows back. Turn it off and they're back. On your own wallpaper,
  Spindle draws the wallpaper itself to cover them.
- **Light on your Mac.** About 45 MB of memory (53 MB for the Close-Up, 105 MB for the Night Train
  with its moving view and up to about 145 MB with its curtains closed, 150 MB for the Greenhouse while its
  day goes by and about 55 MB whenever it rests: paused, hidden, at one fixed time, or between two pictures by the Mac's clock; 23 MB on your own wallpaper) and
  1% CPU or less while the record spins, lyrics included (the Greenhouse's day also keeps the graphics chip about
  4% busy). The spin runs in Core Animation, so the
  app does no work per frame. Only the curtains need more: most of one core for the two and a half
  seconds they move. It stops completely when windows
  cover the record, the display sleeps, the screen is locked, or the music is paused.
- **Follows a browser tab.** Click the Spindle button in Chrome's toolbar on any music tab
  and the turntable follows that tab: song, cover, progress and lyrics, as with the apps. The
  tab's title gets a ◉ so you can tell which one it is. Spindle switches to Browser by itself.
- **Menu bar only.** No Dock icon. The menu is just the current song, **Settings…** (⌘,) and
  Quit (plus a link to open your music app, or the permission setting, when needed).
  Settings has a search field and a sidebar of sections under a banner of your current
  scene and song: Scene (the Listening Room, with a small picture of each of its three looks below it, the Night Train, the Greenhouse, with its three skies below it the same way, or your own wallpaper), Music App (Kaset, Apple Music, Spotify,
  Automatic or Browser), Now Playing (song card, card pile, recent sleeves), Lyrics, Desktop (hiding icons), Displays, Menu Bar
  (which options also show in the menu as one-click shortcuts) and General (Open at Login).
  Choices are remembered.

## Requirements

- A Mac with Apple silicon, running macOS 14 or later
- Apple's command-line tools (Swift 6, or Xcode 16 or later) to build the app. Check with `swift --version`; if that
  doesn't work, install them and wait for the installer to finish:
  ```bash
  xcode-select --install
  ```
- Somewhere to play music: see the two setups below

Blender is only needed to re-render the scenes (`scripts/export-scenes.sh`). The rendered
scenes are in the repo.

## Setup

Spindle can follow music in one of two ways. Do steps 1 and 2, then **one** of A or B.

| If you listen in | Follow |
|---|---|
| **Google Chrome** (for example Spotify at open.spotify.com) | [A: music in the browser](#a-music-in-the-browser-chrome) |
| **A Mac app**: Spotify, Apple Music or Kaset | [B: music in an app](#b-music-in-an-app) |

### 1. Get the code

```bash
git clone https://github.com/Aarav360/Spindle.git
```

```bash
cd Spindle
```

### 2. Build and run

```bash
scripts/build-app.sh --run
```

This builds `build/Spindle.app` and opens it. It lives in the menu bar (a disc icon), with
no Dock icon. Keep the `Spindle` folder: the app is inside it.

A message that Spindle Toggle was skipped is fine. That's an optional extra for Kaset users.

### A. Music in the browser (Chrome)

You don't need any music app. Safari isn't supported yet. Spotify's web player has been
tried; other music sites may work but haven't all been tested.

1. With Spindle running, open `chrome://extensions` in Chrome and turn on **Developer
   mode** (top right).
2. Click **Load unpacked**, press **⌘⇧G**, paste this path, press Return and click
   **Select**:
   ```
   ~/Library/Application Support/Spindle/Chrome Extension
   ```
3. Pin **Spindle** from Chrome's Extensions (puzzle-piece) menu.
4. Play a song at [open.spotify.com](https://open.spotify.com), then click the **Spindle**
   button in Chrome's toolbar while on that tab.

The record starts turning, and the tab's title and the button get a ◉. You only do steps 1 to
3 once. After restarting Chrome, click the button on your music tab again.

In **Settings…** (from the menu bar icon) › **Music App** › **Browser music** you can see
whether Chrome is connected, pick a tab from a list, and choose what happens when the tab
closes.

**If it doesn't connect:** click the reload arrow on Spindle in `chrome://extensions`. If
that doesn't help, remove it and load it again with the path above.

Good to know:

- **Load the folder in Application Support, not the repo's `Extension/` folder.** The repo's
  copy has no secret, so Spindle refuses it.
- **Each Mac makes its own secret.** Don't copy that folder from another Mac. Chrome sync
  doesn't carry unpacked extensions either, so load it on each Mac.
- **Other sites:** on a site that isn't a known music service, the first click also asks
  Chrome for access to it.
- **Private by design.** The extension only talks to Spindle on this Mac, over
  `127.0.0.1`. Spindle refuses any other origin, then checks the secret. Apart from the
  followed tab's own changes, the only traffic is a small ping every 20 seconds. Tabs are only
  listed when Spindle asks.

### B. Music in an app

Use any of the Spotify app, Apple Music, or
[Kaset](https://github.com/sozercan/kaset) (YouTube Music; Premium for full playback):

```bash
brew install --cask kaset
```

The Spotify app hasn't been tried live yet.

1. Open **Settings…** from the menu bar icon (⌘,) and under **Music App** pick your app, or
   **Automatic** for whichever of the three is playing. Kaset is picked to begin with.
2. Play a song. macOS asks whether Spindle may control the app: click **Allow**. If you
   said no, turn it on in System Settings › Privacy & Security › Automation.

The app is signed ad hoc unless your Mac has an Apple Development certificate (add your
Apple ID in Xcode › Settings › Accounts for a free one). With ad hoc signing, each rebuild
loses that permission, and macOS asks again: click **Allow**.

### Optional

**Settings…** also has **General › Open at Login**, and the scene, lyrics and desktop options.

### Updating

Quit Spindle from its menu, then in the `Spindle` folder:

```bash
git pull
```

```bash
scripts/build-app.sh --run
```

The Chrome extension updates and reloads itself after a rebuild.

## Spindle Toggle

`scripts/build-app.sh` also builds `build/Spindle Toggle.app` (or build just that with
`scripts/build-toggle.sh`). Opening it quits Spindle and Kaset if Spindle is running,
which stops the music; otherwise it opens both. To put it on Vorssaint's radial menu, add an
action, pick **Open an app** and choose the app in `build/`. macOS may ask once to let it
control the two apps.

## Trying things out

Options for testing, mostly without touching your music or your saved settings:

```bash
open build/Spindle.app --args --demo playing        # fake song: try it without touching your music
build/Spindle.app/Contents/MacOS/Spindle --snapshot scene.png   # render the scene with live data to a PNG
build/Spindle.app/Contents/MacOS/Spindle --demo playing --demo-song "Let It Be/The Beatles/243" \
    --scene late-night --lyrics wall --snapshot scene.png         # try a scene and lyrics without changing settings
build/Spindle.app/Contents/MacOS/Spindle --demo paused --lyrics wall --lyric "Hold on" \
    --lyric-style '{"shadow":"glow","size":1.3}' --paused-lyrics '{"mode":"dim","delay":0}' --snapshot lyric.png
build/Spindle.app/Contents/MacOS/Spindle --front --demo playing --demo-cycle 8   # watch song changes, one every 8 s
build/Spindle.app/Contents/MacOS/Spindle --front --demo playing --demo-taps 4,4.5,8,11   # watch pause and play
build/Spindle.app/Contents/MacOS/Spindle --front --demo playing --demo-cycle 4 --demo-pile 10   # watch cards tossed onto a pile
build/Spindle.app/Contents/MacOS/Spindle --demo playing --scene greenhouse --sky fixed --hour 13.5 --snapshot noon.png   # any hour, or --sky clock or cycle
build/Spindle.app/Contents/MacOS/Spindle --source browser --follow-music-tab   # follow the first music tab, just this run
swift test                                             # 122 tests
```

## How it works

```
Kaset ──Apple event "get player info" (JSON)──▶ SpindleCore ──▶ desktop window (Core Animation)
         polled every 1 s playing, 5 s paused,                     plate + sleeve art + card + lyric
         never while Kaset is closed                                + label + tonearm + subtitles
LRCLIB ──one lookup per song, only with lyrics on──▶ synced lines, timed from Kaset's position
Chrome tab ──extension: media session + <video>/<audio>, sent on change──▶ WebSocket on 127.0.0.1
```

- **`Sources/SpindleCore`**: no UI. Talks to Kaset, parses its JSON, decides how often to
  poll, and does the scene maths: the perspective mapping (homography) for the art, which
  tonearm frame to show, and whether windows cover the record.
- **`Sources/Spindle`**: the app. One click-through window per display at desktop level
  (above the wallpaper, below your icons), the menu bar item, and the layer tree:
  - `plate`: the Blender render, with blank sleeves, a blank label and no tonearm
  - `scenery`: the Night Train's view, a still sky and four strips sliding past at their own speeds
  - `curtains`: the Night Train's, 96 pictures from drawn back to closed, decoded in the background
    just ahead of the sweep. Like the tonearm they chase where they should be, so pressing play
    part way turns them round
  - `day` (the Greenhouse): takes over the plate. The room is five renders, each lit by one thing alone
    (lamps, sun from the left, sun from the right, skylight, and what shows through the glass), added
    up by the graphics chip for the hour over a sky it paints itself: ten times a second in the ten-minute day, every 20 seconds by the clock, once for a fixed time. `DayClock`
    says what the light is when; the tonearm and old cards fade between night and noon pictures
  - `sleeves`: album art in a perspective layer per sleeve, multiplied with the plate and
    cut to the visible part with a mask
  - `card`: the song and artist, printed into an image when the song changes and placed on
    the card the same way
  - `card pile`: past cards lying flat on the console, placed in 3D with the scene's camera
    and lit from `pile-light.png`, a render of card stock lying there
  - `wall lyric`: the current line, drawn in the wall's plane in the chosen style, its colour dimmed to the wall's light
  - `label`: album art in the record's plane, multiplied the same way, spinning
  - `arm`: the nearest of 228 tonearm frames, one every 0.2° (each with its own shadow)

The record itself is part of the background picture: grooves look the same at every angle,
so only the label needs to turn. Lyrics use a timer that fires only when the line changes,
so nothing is redrawn between lines.

## The scene

[`art/scene/build_scene.py`](art/scene/build_scene.py) builds the scenes in Blender from
primitives, procedural materials and four CC0 texture scans from [Poly Haven](https://polyhaven.com)
([credits](art/textures/CREDITS.md)). Edit the script rather than the saved `.blend`, which is
rebuilt from it. The turntable, sleeves, card and export are shared; what is around them is in
[`listening_room.py`](art/scene/listening_room.py), [`night_train.py`](art/scene/night_train.py) and
[`greenhouse.py`](art/scene/greenhouse.py), picked with `--place room`, `--place train` or `--place greenhouse`.

Preview a render:

```bash
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python art/scene/build_scene.py -- \
    --framing wide --out preview.png --res 1280x800 --samples 96
```

Re-export the scenes the app uses (the Night Train takes about nine minutes on an M5 Pro; name the ones you want):

```bash
scripts/export-scenes.sh                     # listening-room, late-night, close-up, night-train, greenhouse, turntable-only
scripts/export-scenes.sh late-night
```

Each export writes the background, tonearm frames, sleeve and card masks, placeholder covers
and a `scene.json` that says where everything sits in the picture, including the patch of
wall the lyrics are painted on and the camera and console for the card pile. `--pile-only`
re-renders just the card pile's light into an existing export, in a few seconds. `--mood` picks `evening`, `late` or `day`; `--framing` picks
`wide`, `mid` or `close`; `--turntable-only` renders just the turntable on a transparent
background with its own shadow.

The Greenhouse is exported twice over: as it looks at dusk, then with `--day-only` and `--arm-day`
(see [`day_cycle.py`](art/scene/day_cycle.py)) as the layers of light its moving day is made of.

Each exported scene is then packed by [`scripts/pack-scene.py`](scripts/pack-scene.py), which
makes the files smaller without changing a pixel (except the Greenhouse's layers of light, which are
compressed for the graphics chip with a difference too small to see): masks keep only their transparency, every PNG
is squeezed as hard as PNG allows, the colour Blender leaves under fully see-through pixels (never drawn, but a
third of a tonearm frame's weight) is cleared, and the scenes share one set of placeholder covers in
`App/Scenes/shared`.

## Measuring

[`tools/measure/measure.swift`](tools/measure/measure.swift) samples memory, CPU and
estimated power for an app and its helper processes:

```bash
swift tools/measure/measure.swift Spindle Kaset --minutes 5 --interval 5
```

## Status

Working: reading Kaset, Apple Music, Spotify and a Chrome tab, five scenes and the wallpaper mode with live album art, recent covers,
tonearm, spin and freezing when hidden, the song card, synced lyrics, display choice and
Open at Login (from the built app).

## Known limits

- **Apple silicon only.** The build script builds for `arm64`.
- **Chrome only** for music in the browser; Safari isn't supported yet. Of the web players,
  Spotify has been tried; others may not work as well.
- **The Spotify Mac app** hasn't been tried live.
- **A second display** hasn't been checked by hand.
- **Built from source.** There's no ready-made, notarized download.
- **"Show desktop"** uses a private Dock call, which would rule out the Mac App Store.

## Credits

- Inspired by [Vinyl for Mac](https://vinylformac.com). Spindle isn't affiliated with Vinyl
  or its makers, and none of its artwork is taken or traced from it.
- Textures from [Poly Haven](https://polyhaven.com), CC0: see
  [art/textures/CREDITS.md](art/textures/CREDITS.md).
- Lyrics from [LRCLIB](https://lrclib.net) and its contributors.
- [Kaset](https://github.com/sozercan/kaset), the YouTube Music app Spindle can follow.

## License

[MIT](LICENSE), for the code and the art its scripts make. The Poly Haven textures stay CC0.
