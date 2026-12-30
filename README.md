# Spindle

**A turntable for your desktop.**

Spindle turns your Mac's desktop into a rendered listening room. The song you're playing
shows up on the record label and on the sleeve leaning against the wall, the record spins,
and the tonearm moves across it as the song plays.

**[Download Spindle](https://github.com/Aarav360/Spindle/releases/latest/download/Spindle.zip)** (96 MB, Apple silicon, macOS 14 or later), then see
[Setup](#setup).

![The Listening Room](art/previews/room-wide-full.png)

It follows Apple Music, Spotify, YouTube Music (through
[Kaset](https://github.com/sozercan/kaset), a free, native YouTube Music app) and a music tab
in Chrome.

| Night Train | Greenhouse |
|---|---|
| ![Night Train](art/previews/night-train.png) | ![Greenhouse](art/previews/greenhouse.png) |
| Lyrics on the panel, the song on a train ticket | Lyrics on the fogged glass, the song on a plant label |

| Late Night | Close-Up | On your own wallpaper |
|---|---|---|
| ![Late Night](art/previews/room-late-night.png) | ![Close-Up](art/previews/room-close-up.png) | ![Wallpaper mode](art/previews/wallpaper-mode.png) |

The pictures show placeholder covers. In the app, the left sleeve and the label show the
current song's album art, and the stack on the right shows the last four songs played.

> A personal project in the spirit of [Vinyl for Mac](https://vinylformac.com), which only
> works with Spotify and Apple Music. Spindle isn't affiliated with Vinyl or its makers. All
> artwork is original: the scenes are built from a Blender script in this repo, and nothing is
> taken or traced from Vinyl.

## Features

- **Album art in the scene.** The cover is placed on the sleeve and the record label at the
  camera's angle and lit by the room, so lamp glow and plant shadows fall across it.
- **A turntable that behaves like one.** The label spins at 33⅓ rpm. The tonearm swings onto
  the record when music starts, creeps inward through the song and returns on pause.
- **Recently played.** The last four songs stand in a stack of sleeves, newest at the front.
- **The song on a card.** Title and artist are printed on a card in a stand. When the song
  changes, the old card is tossed onto a pile beside it, up to 24 deep.
- **Synced lyrics.** The line being sung, painted on the wall or shown as subtitles.
- **Five scenes, or your own wallpaper.** See [Scenes](#scenes).
- **Every display, or one.** Pick which displays show the scene.
- **Hide desktop icons and widgets.** One switch, and nothing is moved or deleted.
- **Follows a browser tab.** Click the Spindle button in Chrome on any music tab.
- **Menu bar only.** No Dock icon: the current song, Settings (⌘,) and Quit.
- **Light on your Mac.** 1% CPU or less while the record spins, and it stops completely when
  it can't be seen. See [Size and memory](#size-and-memory).

## Scenes

| Scene | What it is |
|---|---|
| **Listening Room** | The room in the evening |
| **Night Train** | A sleeper cabin with mountains, villages and pines going by. The song card is a train ticket |
| **Greenhouse** | A potting bench at dusk among monstera, orchids, ferns and trailing pothos, with a day going by outside. The song card is a plant label in a little pot |
| **On your own wallpaper** | Just the turntable, standing at the bottom of your wallpaper |

- **Late Night** is a second look for the Listening Room: the same room lit only by the lamp
  and candles.
- **Close-Up** is another: in close on the turntable and the song card.
- **The train** moves while music plays. On pause it glides to a stop and the curtains draw
  closed. Settings › Scene can keep them open.
- **The Greenhouse's sky** is yours to pick in Settings › Scene: a whole day every ten minutes
  while music plays, the same time as your Mac's clock, or one time you choose. The lamps
  carry the night, and the sun throws leaf shadows by day.

## Settings

Open **Settings…** from the menu bar icon (⌘,). It has a search field and a sidebar, under a
banner of your current scene and song. Choices are remembered.

| Section | What's there |
|---|---|
| **Scene** | The scene, the Listening Room's three looks, the Greenhouse's three skies, the train's curtains |
| **Music App** | Kaset, Apple Music, Spotify, Automatic (whichever is playing) or Browser |
| **Now Playing** | The song card, and buttons to clear the card pile and the recent sleeves |
| **Lyrics** | Wall or subtitles, timing, what they do while paused, and the wall line's look |
| **Desktop** | Hiding icons and widgets |
| **Displays** | Which displays show the scene |
| **Menu Bar** | Which options also appear in the menu as one-click shortcuts |
| **General** | Open at Login |

A few of these are worth a word more:

- **Lyrics** come from [LRCLIB](https://lrclib.net), a free, open lyrics database with no
  account. Only the song's title, artist, album and length are sent, once per song, and only
  while lyrics are on. While paused they can keep showing, dim, fade out, hide or show
  "Paused". The wall line's font, weight, size, colour, opacity, shadow or glow and alignment
  are yours to set, with a live preview on the scene's wall.
- **Hiding icons** doesn't touch Finder's settings. Spindle's window sits in front of the
  icons and widgets, still behind every app window, and catches clicks on the desktop so you
  can't click a file you can't see. "Click wallpaper to reveal desktop" still works. On your
  own wallpaper, Spindle draws the wallpaper itself to cover them.

## Size and memory

The app is 102 MB on disk, nearly all of it the rendered scenes.

| Scene | Memory at rest |
|---|---|
| On your own wallpaper | 20 MB |
| Listening Room, Late Night | 37 MB |
| Close-Up | 43 MB |
| Greenhouse | 54 MB |
| Night Train | 112 MB |

- **At rest** means paused or hidden behind windows. Measured on a MacBook Pro's built-in
  display (3024 × 1964).
- **The Greenhouse** takes about 150 MB while its day is going by on screen. It is back at
  54 MB whenever it rests: paused, hidden, at one fixed time, or between two pictures by the
  Mac's clock.
- **The Night Train** takes up to about 145 MB with its curtains closed.
- **A full pile of 24 song cards** adds about 12 MB; in the Greenhouse, 14 MB at night and
  29 MB by day.
- **CPU** is 1% or less while the record spins, lyrics included. The Greenhouse's day also
  keeps the graphics chip about 4% busy, and the train's curtains take most of one core for
  the two and a half seconds they move.
- **It stops completely** when windows cover the record, the display sleeps, the screen is
  locked or the music is paused.

## Requirements

- A Mac with Apple silicon, running macOS 14 or later
- Somewhere to play music: see the two setups below

## Setup

Install the app (steps 1 and 2), then connect your music with **one** of A or B.

| If you listen in | Follow |
|---|---|
| **Google Chrome** (for example Spotify at open.spotify.com) | [A: music in the browser](#a-music-in-the-browser-chrome) |
| **A Mac app**: Spotify, Apple Music or Kaset | [B: music in an app](#b-music-in-an-app) |

### 1. Download

Download [Spindle.zip](https://github.com/Aarav360/Spindle/releases/latest/download/Spindle.zip), open it and drag
**Spindle** into your Applications folder.

### 2. Open it

Open Spindle. macOS blocks it the first time, because the app isn't notarized. Go to System
Settings › Privacy & Security, scroll down and click **Open Anyway**. You only do this once
for each version.

Spindle lives in the menu bar (a disc icon), with no Dock icon.

### Or build it yourself

You need Apple's command-line tools (Swift 6, or Xcode 16 or later). Check with
`swift --version`; if that doesn't work, run `xcode-select --install` and wait for the
installer to finish.

```bash
git clone https://github.com/Aarav360/Spindle.git
```

```bash
cd Spindle
```

```bash
scripts/build-app.sh --run
```

This builds `build/Spindle.app` and opens it. Keep the `Spindle` folder: the app is inside
it. A message that Spindle Toggle was skipped is fine. That's an optional extra for Kaset
users.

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

The record starts turning, and the tab's title and the button get a ◉ so you can tell which
tab is followed. Spindle switches to Browser by itself. You only do steps 1 to 3 once. After
restarting Chrome, click the button on your music tab again.

In **Settings… › Music App › Browser music** you can see whether Chrome is connected, pick a
tab from a list, and choose what happens when the tab closes.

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

1. Open **Settings…** from the menu bar icon (⌘,) and under **Music App** pick your app, or
   **Automatic** (picked to begin with) for whichever of the three is playing.
2. Play a song. macOS asks whether Spindle may control the app: click **Allow**. If you
   said no, turn it on in System Settings › Privacy & Security › Automation.

If you build it yourself, the app is signed ad hoc unless your Mac has an Apple Development certificate (add your
Apple ID in Xcode › Settings › Accounts for a free one). With ad hoc signing, each rebuild
loses that permission, and macOS asks again: click **Allow**.

### Updating

Quit Spindle from its menu. If you downloaded it, download it again and replace the copy in
Applications. If the song stops showing afterwards, turn Spindle back on in System Settings ›
Privacy & Security › Automation.

If you built it yourself, run these in the `Spindle` folder:

```bash
git pull
```

```bash
scripts/build-app.sh --run
```

The Chrome extension updates and reloads itself after an update.

## Spindle Toggle

`scripts/build-app.sh` also builds `build/Spindle Toggle.app` (or build just that with
`scripts/build-toggle.sh`). Opening it quits Spindle and Kaset if Spindle is running,
which stops the music; otherwise it opens both. To put it on Vorssaint's radial menu, add an
action, pick **Open an app** and choose the app in `build/`. macOS may ask once to let it
control the two apps.

## Known limits

- **Apple silicon only.** The build script builds for `arm64`.
- **Chrome only** for music in the browser; Safari isn't supported yet. Of the web players,
  Spotify has been tried; others may not work as well.
- **The Spotify Mac app** hasn't been tried live.
- **A second display** hasn't been checked by hand.
- **Not notarized.** macOS blocks a downloaded copy until you allow it.
- **"Show desktop"** uses a private Dock call, which would rule out the Mac App Store.

## Development

[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) covers how the app works, the options for trying
things without touching your music, how the scenes are built and exported from Blender, and
how to measure memory and CPU.

## Credits

- Inspired by [Vinyl for Mac](https://vinylformac.com). Spindle isn't affiliated with Vinyl
  or its makers, and none of its artwork is taken or traced from it.
- Textures from [Poly Haven](https://polyhaven.com), CC0: see
  [art/textures/CREDITS.md](art/textures/CREDITS.md).
- Lyrics from [LRCLIB](https://lrclib.net) and its contributors.
- [Kaset](https://github.com/sozercan/kaset), the YouTube Music app Spindle can follow.

## License

[MIT](LICENSE), for the code and the art its scripts make. The Poly Haven textures stay CC0.
