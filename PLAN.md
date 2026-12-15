# Vinyl-style turntable for YouTube Music: plan

Personal project for this Mac only. Two parts:

1. **Player:** use [Kaset](https://github.com/sozercan/kaset) (free, open source, native Swift) for YouTube Music, after it passes a measured lightness test.
2. **Turntable:** build our own desktop turntable app, modelled on Vinyl for Mac's Listening Room scene, that reads the current song from Kaset.

## Decisions so far

| Topic | Decision |
|---|---|
| YouTube Music account | Premium. Kaset needs it for full playback. |
| Player | Kaset 0.15.0 (installed through Homebrew). Building our own player would not be lighter: any app that plays Premium YouTube Music has to run YouTube's web player, and that browser view is most of Kaset's weight. |
| Music source for the turntable | YouTube Music only, through Kaset's AppleScript `get player info`, which returns JSON (track, artist, album, artwork URL, playing state, position). The code review showed it reads in-memory state, so it is cheap to call every second. |
| Look | Same layout and feel as Vinyl's scene: room, turntable, three framings (wide, mid, close), album art on the sleeve and label, a stack of recent covers. **We make our own artwork. Nothing is taken or traced from Vinyl.** |
| Rendering | Pre-rendered room images with baked lighting, plus only the moving parts drawn live. No live 3D scene. See "How the turntable draws" below. |
| Power saving | Stop all animation when the window is fully covered, a full-screen app is in front, the screen is locked or asleep, or music is paused. |

## Part 1: Is Kaset light enough?

### Settings to change first

In Kaset settings: App Mode **Music Only**; Apple Intelligence **off**; Smart Shuffle **off**; now-playing notifications **off**; leave the equalizer, extensions, the ambient backdrop and Last.fm **off**. Synced lyrics in Kaset can go **off** too, because the turntable will fetch its own lyrics. **Quit** Kaset (Cmd-Q) when you stop listening: closing the window leaves its hidden web player running.

### The measurement tool

`tools/measure/measure.swift` samples memory, CPU and power for an app **plus the helper processes it owns** (WebKit's web content, GPU and networking processes). Activity Monitor lists those separately, and that is where most of Kaset's memory sits.

```bash
swift tools/measure/measure.swift Kaset --minutes 30 --label playing-hidden --csv results/kaset-playing-hidden.csv
```

- Several apps at once: `swift tools/measure/measure.swift Kaset Safari --minutes 30`
- Ctrl-C stops early and still prints the summary.
- Memory is the same figure as Activity Monitor's Memory column. CPU is % of one core. Power is an estimate from the kernel's energy counter, good for comparing runs on this Mac, not as an absolute figure.

First reading (14 Dec 2026, Kaset 0.15.0, default settings, apparently paused): **about 595 MB in total** (345 MB web content, 194 MB Kaset itself, about 55 MB other helpers), **0.2 to 0.6% CPU**, about 2 mW.

### Test runs

Run each for 30 minutes, same song or playlist, other apps as usual:

1. Kaset playing, window hidden (the normal case).
2. Kaset paused.
3. Kaset playing, window open.
4. Baseline: YouTube Music in Safari, with that as the only tab, playing. Also try Safari's **File > Add to Dock** web app for music.youtube.com: it is the lightest possible "app" and is a real alternative if Kaset fails.
5. Leak check: Kaset playing for 3 hours or more. Look at "change over run".

### Pass mark (my rule of thumb, not an industry standard)

- Memory, playing: no more than the Safari baseline, and ideally under about 600 MB in total.
- CPU: near 0% when paused; under about 3% when playing with the window hidden.
- Memory change over 3 hours: under about 100 MB.
- Never listed under "Apps Using Significant Energy" in the menu bar battery menu.

If Kaset fails, try the Safari web app next, then the [0xjemm WebKit wrapper](https://github.com/0xjemm/youtube-music-macos). The turntable would then need another way to read the current song (macOS 15.4+ blocks the system Now Playing feed for third-party apps), so Kaset passing makes everything simpler.

## Part 2: The turntable app

### Shape of the app

- Native Swift app (AppKit for windows, SwiftUI for settings). Menu bar icon, no Dock icon, launch at login.
- One borderless window per display, placed at desktop level below all other windows and ignoring clicks, on every Space. Each display can be turned on or off.
- Signed locally with Xcode ("Sign to Run Locally"). Nothing is published or notarized.

### Reading the current song

- One reader per app (`PlayerReader`): Kaset's `get player info` JSON, and Apple Music and Spotify through their standard scripting (see M6).
- Only talks to Kaset while it is running. It watches app launch and quit, and never uses a plain `tell application "Kaset"`, because that would start Kaset.
- Polls `get player info` every 1 s while playing, every 5 s while paused, and not at all when Kaset is closed. Updates the scene only when the track or state changes.
- Ignores updates while `isAd` is true, because the position is unreliable then.
- macOS will ask once for permission to let the turntable control Kaset (Automation). That's expected.

### How the turntable draws

The camera never moves, so most of the scene can be a still image:

- **Background plate:** one pre-rendered image per framing (wide, mid, close) with lighting baked in, rendered *without* the record, tonearm and sleeve art so those can be laid on top. Only the current framing's plate is loaded.
- **Record:** a vinyl texture with the album art as the label, spun with a Core Animation rotation. The window server runs that animation, so the app itself uses almost no CPU for it.
- **Tonearm:** a separate layer that swings in on play and out on stop.
- **Sleeve and recent covers:** album art warped into the right perspective once per track change, then shown as a still image.
- **Room light:** an optional slow overlay animation, off in Low Power Mode.
- **Transparent mode:** hide the background plate so the turntable sits on your own wallpaper.

### Power and memory rules

- Animations stop when the window is fully covered (macOS reports this as the window's occlusion state), when the screen sleeps or locks, and when music pauses. While stopped, no timers run except the slow Kaset poll.
- Artwork is shrunk to the size it is drawn at. Only the last few covers are kept, as small thumbnails.
- Targets (mine): under about 80 MB memory; about 0% CPU when hidden or paused; under about 2% while spinning on screen. Each milestone ends with a run of the measurement tool.

### Features (matching Vinyl's list)

| Feature | Milestone |
|---|---|
| Spinning record with album art on the label; stops when paused | M2 |
| Song and artist text | M1 |
| Menu bar icon, launch at login, per-display on/off | M1, M4 |
| Album art on the sleeve; stack of recent covers | M3 |
| Wide, mid and close framings | M3 |
| Transparent mode; hide art while paused; built-in art when nothing plays | M4 |
| Low Power Mode behaviour | M4 |
| Synced lyrics from LRCLIB (one request per track, cached) | M5 |
| More scenes; holiday snow and lights | M6 (later) |

### Artwork

This is the biggest single job. Plan: build the room and turntable in **Blender** (free; installed 14 Dec 2026, version 5.3.1), from shapes and procedural materials, optionally with free CC0 textures (for example Poly Haven), then render one plate per framing plus the separate record, tonearm and sleeve layers. I can write Blender scripts that render the plates consistently. Placeholder art (a plain turntable drawing) is used until then, so M1 and M2 don't wait on it.

## Milestones

| | What | Done when |
|---|---|---|
| M0 | Kaset test (Part 1) | Test runs done, pass or fail decided |
| M1 ✅ | App skeleton: menu bar, desktop windows, song text from Kaset | Song and artist on the desktop follow Kaset |
| M2 ✅ | Spinning record and tonearm on placeholder art; pausing when hidden | Measured: about 0% CPU when covered or paused |
| M3 | Scene artwork in Blender; sleeve and recent covers; three framings | Looks right in all three framings |
| M4 | Settings: transparent mode, displays, launch at login, low power | All settings work and survive a restart |
| M5 | Synced lyrics | Lyrics follow the song |
| M6 | Later: more scenes, holiday mode | Your call |

## Progress

### M1: app skeleton (done 14 Dec 2026)

- Menu bar icon (a disc) whose menu shows the current song, with "Open Kaset" when Kaset is closed, "Open Automation Settings…" when permission is missing, and Quit.
- One click-through window per display at desktop level, rebuilt when displays change. For now it shows a card in the bottom-left corner with the cover, song, artist, album and a "Paused" label. Milestone 2 replaces the card with the turntable.
- Reads Kaset with a direct Apple event (the same as `get player info`). Polls every 1 s while playing and 5 s while paused, stops completely when Kaset quits, and starts again when it opens. It never launches Kaset.
- Cover art is downloaded at 600 px and shrunk on load. Nothing is cached.
- Measured, with Kaset paused: **25 MB, 0.0% CPU**.
- Not yet checked: memory and CPU while music plays (1 s polling), and a second display.

### M2: spinning record and tonearm (done 14 Dec 2026)

- The desktop card is replaced by a placeholder turntable drawn entirely with Core Animation layers. It has a wooden base, a platter, a record with grooves, the album art as the label, a fixed glint over the grooves, and a tonearm with headshell and counterweight. Song and artist sit underneath. Layout math is in `TurntableGeometry` and tested.
- **Playing:** the arm swings onto the outer grooves and the record spins up to 33⅓ rpm over about 1 s. **Paused:** the record slows to a stop over about 1.4 s, keeping its angle, and the arm returns to its rest. The spin is one repeating Core Animation rotation run by the window server, capped at 30 frames a second (20 in Low Power Mode).
- **Freezing:** each window is only as big as the turntable, in the bottom-left corner of each display. All animation stops dead (no frames) when macOS reports the window fully covered, when the displays sleep, or while the screen is locked. It resumes exactly where it stopped.
- Measured over 30 s each, using `--demo` (fake song) so your music wasn't touched:

  | Case | Memory | CPU |
  |---|---|---|
  | Spinning, in view (`--front`) | 19 MB | 0.4% avg, 1.4% peak |
  | Paused, in view | 19 MB | 0.0% |
  | Spinning, covered (frozen) | 19 MB | 0.1% (just the 1 s poll) |

- Not measured: the window server's own cost of drawing the spin. It runs as a system process this tool can't read without sudo. Activity Monitor's Energy tab is the way to compare it.
- Not watched: the spin itself (no screen-recording permission here), and a live switch from covered to uncovered in one run. The freeze at launch was seen in the log.

### M3: scene artwork (done 14 Dec 2026: three scenes and a wallpaper mode)

**Done so far.** `art/scene/build_scene.py` builds the Listening Room in Blender 5.3 from shapes, with four free CC0 texture scans from Poly Haven: walnut veneer for the console, black walnut for the turntable base, an oak plank floor, and plaster tinted deep green for the wall. They total 25 MB in `art/textures/`, with sources in `art/textures/CREDITS.md`. If a texture folder is missing, the script falls back to procedural materials. It renders any framing:

```bash
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python art/scene/build_scene.py -- --framing wide --out out.png --res 1280x800 --samples 64
```

The first draft (`art/previews/room-wide-draft.png`) has a deep green wall, a walnut console with brass legs and pulls, the turntable in the middle, the now-playing sleeve leaning on the left, a fanned stack of recent sleeves on the right, a brass table lamp as the warm key light, soft window light from the left, a vase of dried stems and a framed print. A 1280×800 render takes about 15 s on the GPU.

**Lighting.** The default mood is a cozy **evening**. Dusk-blue light comes from the window on the left, the brass lamp is the warm key light, a candle sits by the vase, and a pendant lamp out of shot pools warm light on the turntable. A floating walnut shelf above the turntable holds books, a small framed print, a brass ball and a ceramic pot. Everything is placed so it really touches what it rests on (sleeves and frames lean with their bottom edge on the surface and top edge on the wall), and the pendant hangs straight over the turntable so contact shadows fall underneath things where the camera can see them. The vase is a turned terracotta bud vase with dried pampas. The table lamp has a glossy deep-teal glazed ceramic gourd base, brass fittings and a pleated linen shade. The shelf has a trailing pothos, cloth-bound books with gilt bands and labels against a travertine bookend, an oak-framed print with a snapshot leaning on it, and a stack of books (page edges out) under a lit beeswax candle; a warm LED strip under it washes the wall. Low amber evening sun comes through a window out of shot and throws the window bars and the pampas onto the wall. Sleeves carry generated placeholder covers in previews (`--sleeves art`); the app's plate must be rendered with `--sleeves white` so real album art can be multiplied over blank fronts (shadows then fall across the art naturally). `--mood day` gives the earlier daylight version, which could become a second scene later. Previews: `art/previews/room-wide-full.png` (evening, 2560×1600) and `art/previews/room-wide-day.png`. The 3D scene is saved as `art/scene/listening-room.blend` for looking around in Blender. It is rebuilt from the script, so edit the script rather than the file.

**More scenes (14 Dec 2026).** `--mood late` is the same room late at night: no sun or pendant, a faint blue moon through the window, the lamp and candles doing the work. `--framing close` comes in on the turntable and the song card, with the sleeves cut by the frame edges (sleeves out of shot are left out of `scene.json`). `--turntable-only` renders just the turntable on a transparent background for wallpaper mode: the room is still there but unseen, so the light falls exactly as in the room, and a small shadow catcher under the plinth keeps only the turntable's own shadow. It uses the same camera as the Listening Room, so it shares its tonearm frames. `scripts/export-scenes.sh` exports all four. The mid framing isn't used.

**How the renders become the app's scene (done 14 Dec 2026).** The camera never moves, so the scene is exported once as pictures plus numbers:

```bash
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python art/scene/build_scene.py -- \
    --framing wide --out /dev/null --res 3024x1964 --samples 192 --export App/Scenes/listening-room [--resume]
sips -s format heic -s formatOptions 90 App/Scenes/listening-room/plate.png --out App/Scenes/listening-room/plate.heic && rm App/Scenes/listening-room/plate.png
```

| File | What it is | How the app uses it |
|---|---|---|
| `plate.heic` | The whole room with blank sleeves, a blank label and no tonearm | Bottom layer, scaled to fill the screen |
| `arm/NNN.png` | 228 renders of the tonearm alone, one every 0.2° from its rest to the run-out, each with its own shadow on the turntable | The nearest frame to the arm's angle, so it moves a pixel or two at a time (see *The smooth tonearm*) |
| `masks/*.png` | Which part of each sleeve front the camera sees (the pampas and vines can cross them) | Cuts the album art to the visible part |
| `covers/*.png` | Generated placeholder covers | Shown on sleeves until real songs have played |
| `scene.json` | Where everything is in the picture: the label's four corners in the record's plane, each sleeve's four corners, the record's outline, the arm frames' rectangle and angles | Places every layer |

- **Record:** the record itself, with its lighting, is part of the plate. Grooves look the same at every angle, so only the label needs to turn. The album art sits in a layer whose perspective transform is worked out from the label's four corners. It spins in that plane and is multiplied over the blank label, so the light on it stays put while the art turns. Core Animation runs the spin; the app does no work per frame.
- **Sleeve art:** each cover is warped onto its sleeve's four corners the same way, multiplied over the white front (so the lamp light, window light and pampas shadows fall across it) and cut with that sleeve's mask. The now-playing sleeve shows the current song; the stack shows the last four songs that had artwork, newest at the front.
- **Tonearm:** pre-rendered frames rather than a flat picture turned on screen, so it stays in true perspective with real shading and shadow.
- **Freezing:** the window now fills the screen, so macOS only calls it covered when the whole desktop is hidden. To know when app windows cover the record, a small invisible, click-through "probe" window sits over the record just above the scene, and macOS reports when it becomes hidden or visible. (Until 15 Dec this was a check every two seconds against the system window list, but that list keeps reporting windows at their old positions when "show desktop" slides them aside, so the record stayed frozen with the desktop revealed. The probe reflects what is really on screen and polls nothing; tested with show desktop on and off.)
- **Fallback:** if the scene files are missing, the app shows the drawn placeholder turntable as before.
- **Snapshots:** `--snapshot` now renders through Core Animation's own offscreen renderer, so perspective and blending come out as they do on screen.
- **Wallpaper mode:** the window turns transparent and the turntable stands centred at the bottom of the screen, clear of the Dock, at about a third of the screen's width.

**Measured (14 Dec 2026, 30 s, demo song playing, record visible and spinning):** Turntable used 45 MB on average (48 MB peak) and 0.1% CPU, plus 4 MB in the system's image decoder while the background loaded. That is up from 19 MB with the drawn placeholder, almost all of it the full-screen background, and inside the 80 MB target. The exported scene is 7.2 MB on disk (background 0.6 MB as HEIC). Not yet checked: a live switch between covered and uncovered, a second display, and a real song playing through Kaset.

### Building and running

```bash
swift test                    # 101 tests: parsing, polling, holding short pauses, choosing between apps, error handling, layout, scene maths, the card pile, the arm, lyrics and their style
scripts/build-app.sh --run    # builds build/Turntable.app and (re)launches it
build/Turntable.app/Contents/MacOS/Turntable --snapshot scene.png   # renders the scene with live data to a PNG
open build/Turntable.app --args --demo playing --front   # fake song, floated above all windows to watch or measure it
build/Turntable.app/Contents/MacOS/Turntable --demo paused --lyrics wall --lyric "Hold on" \
    --lyric-style '{"font":"rounded","shadow":"glow"}' --paused-lyrics '{"mode":"showPaused","delay":0}' --snapshot lyric.png
```

`--lyric-style` and `--paused-lyrics` take JSON with any of the settings' keys (see `WallLyricStyle` and `PausedLyrics`); what's left out is the default, and like `--scene` and `--lyrics` they don't touch the saved settings.

Code: `Sources/TurntableCore` (no UI: Kaset bridge, JSON parsing, polling, scene maths, lyrics parsing) and `Sources/Turntable` (app, menu, settings, windows, text drawing, lyrics timing).

### M4: settings and menu (done 14 Dec 2026)

**Settings…** (⌘,) opens a SwiftUI window with a sidebar of sections (redesigned 15 Dec, in the style of System Settings): Scene, Now Playing, Desktop, Displays, Menu Bar and General, each a page of rows with an icon, a title and a line of explanation, so new settings go in the section they belong to. Every page opens with a banner: a strip of the current scene with the Turntable mark (a record with an amber label on a walnut tile, drawn in SwiftUI), the song, and Kaset's state. A search field at the top of the sidebar narrows the sections by name and keywords ("lyrics", "icons", "login" …) and jumps to the first match. It holds the scenes as thumbnails (read small from each scene's background, only while the window is open), the song card, lyrics, displays and Open at Login. The window is made when opened and let go when closed. Since 15 Dec the menu bar menu is minimal by default (the song, Settings… and Quit, plus Open Kaset or the permission link when needed), and a **Menu bar shortcuts** section in Settings picks which options also appear in the menu, in a fixed order. The available shortcuts: **Scene** (Listening Room, Late Night, Close-Up, or Turntable Only on My Wallpaper), **Lyrics** (Off, Subtitles, On the Wall), **Show Song on the Card**, **Displays** (a tick per display) and **Open at Login**. Choices live in UserDefaults; displays are remembered by their stable UUID, so a monitor keeps its setting across restarts and reconnections, and new displays are on by default. Open at Login uses `SMAppService.mainApp`, which macOS stores itself; it only works from the built `.app`, so the item is greyed out under `swift run`. Switching scenes lets go of the old one before loading the next, so only one background is in memory. Low Power Mode already slows the spin to 20 fps; there is no separate setting.

**Song card.** A cream card in a walnut stand sits in front of the stack. The app prints "Now playing", the title and the artist into a 600×380 image when the song changes, warps it onto the card's four corners and multiplies it with the render, like the sleeves. Long titles shrink to fit on two lines and long artists on one, never splitting a word (15 Dec, after "#BrooklynBloodPop!" wrapped mid-word); wall lyrics shrink the same way to stay within two lines.

**Measured (14 Dec 2026, 12 s each, demo song playing, subtitles on, record spinning):** Listening Room 43 MB and 0.3% CPU; Close-Up 53 MB and 0.2% (its tonearm frames are bigger); wallpaper mode 23 MB and 0.3%. The four exported scenes take 36 MB on disk, most of it the Close-Up's tonearm frames. Not yet checked by clicking through: switching scenes and displays from the menu while running, and Open at Login (it needs the built app and macOS may ask you to approve it in Login Items).

**Hide desktop icons and widgets (14 Dec 2026).** A setting, off by default, in Settings… and the menu. It only changes what's on screen: the scene window moves from desktop level to ten levels above the desktop icons (Finder's icons sit at the desktop-icon level and widgets two above it; app windows are far higher), and stops being click-through so clicks on the hidden desktop do nothing. The windows are panels that never activate the app. In wallpaper mode the window turns opaque and draws the user's wallpaper (`NSWorkspace.desktopImageURL`, decoded at screen size, with the same fill or fit) under the turntable; some moving wallpapers can't be read, and then the icons stay visible. Drawing the wallpaper adds its decoded size to memory: wallpaper mode went from 21 MB to 44 MB with icons hidden. The room scenes cost nothing extra, since they cover the screen anyway. Because the window catches desktop clicks, macOS's "Click wallpaper to reveal desktop" would stop working, so a plain single click on the window toggles show desktop itself through the Dock's `CoreDockSendNotification("com.apple.showdesktop.awake")`. That call is private but needs no permission, and was tested on this Mac (reveal, then restore). It only fires if that setting is Always (the default) or Stage Manager is on. Mission Control's "show desktop" argument was also tried and didn't help. Finder's `CreateDesktop` setting was the other option, but it needs Finder restarted each time and changes a system setting, so it wasn't used.

### M5: synced lyrics (done 14 Dec 2026)

Lyrics come from LRCLIB: first an exact match on title, artist, album and length, then a search picking the synced result closest in length (within ten seconds). YouTube extras such as "(Official Video)" are taken off the title first. Only those song details are sent, with a User-Agent naming the app and nothing about the user, once per song, and only while lyrics are on; the last eight songs' results are kept in memory. The position comes from Kaset's last reading plus the time since, so lines change on time between the once-a-second polls. A single timer fires when the next line is due (and at least every two seconds, to catch skips), and stops while paused. **On the Wall** draws the line in the wall's plane between the turntable and the shelf, in a cream dimmed to match how lit that patch of wall is in each scene; **Subtitles** is a dark band above the Dock. Wallpaper mode has no wall, so it uses subtitles.

### M6: other music apps and an app icon (15 Dec 2026)

**Settings › Music App** picks where the song comes from: Kaset (still the default), Apple Music, Spotify, or Automatic. Apple Music and Spotify are read the way iTunes was scripted: `player state`, `player position` and `current track`'s name, artist, album and duration, each a raw "get" Apple event built from object specifiers (`AppleEvents.swift`), so there's still no AppleScript compiler or `osascript` process. Spotify gives the length in milliseconds and the cover as `artwork url`; its ads have IDs starting `spotify:ad:`. Apple Music gives the cover as data (`raw data of artwork 1 of current track`), so each cover is written once to a small file in Caches (the last six are kept) and drawn from there. Automatic reads every open one of the three, asking the one it read last first, and takes the first that's playing, else the first with a song loaded. An app that refuses or errors doesn't hide one that answers. Each app gets its own Automation prompt the first time. Not supported: players in a web browser, and apps without scripting. Spotify isn't installed on this Mac, so its codes come from its published scripting dictionary and it hasn't been tried live; Apple Music's were read from the Music app's dictionary here. A "Music app" menu shortcut was added too.

**App icon.** `art/icon/make_icon.swift` draws it with Core Graphics (a record with an amber label and a tonearm on a walnut tile, on the macOS icon grid); `App/AppIcon.icns` is made from it with `iconutil`, and the build script copies it in. The Settings banner uses the same icon in the built app.

### M7: song changes (15 Dec 2026)

Recorded a real change in Kaset frame by frame (`--front`, `screencapture -l` about six times a second). Two problems showed. First, the change was two hard cuts: the covers, label and card all switched in one frame to stand-ins, then the real cover popped in when it had downloaded. Second, and the cause of the inconsistency: Kaset reports **paused** for a moment while the next song loads (and while seeking), so the record wound down, the arm went to rest, polling dropped to every 5 s, and the next song was only seen as playing up to 6 s later (seen in the log: paused at 00:40:07, playing at 00:40:13).

Now:
- **Short pauses are held back** (`PauseHold` in `NowPlayingMonitor`): within 5 s of a song change a pause must last 3.5 s before it shows, otherwise 0.9 s (one more poll). Blips never show, and polling stays at once a second through them. A song that's paused when first seen shows paused at once. The lyrics' position estimate still follows the player's real state. The cost: a real pause shows about a second late.
- **One transition:** a new song waits off screen until its cover has loaded (at most 1.5 s; the cover fades in on its own if it's later), then everything changes together: the front sleeve, the label (while the record keeps turning) and the card cross-fade over 0.7 s, and the stack of recent sleeves follows 0.15 s later, a step at a time, as the last song goes onto the pile. The arm swings back at the same moment. Nothing fades while the scene is covered.
- **Seeks:** when the stylus has to move more than a few frames between songs or after a seek, it swings there instead of jumping. (Now one smooth motion; see *The smooth tonearm*.)

**Pause and play at once** (later the same day): a pause from the keyboard's play/pause key took up to 2 s to show (a poll a second, then the pause hold). Watching the media key itself isn't possible without Accessibility or Input Monitoring permission (a test monitor saw no F8 presses), so instead:
- While the scene can be seen (any display not frozen), the player is asked **four times a second** (`PollPolicy.watched`). Measured: Kaset uses about 0.35% more CPU than at once a second, and each reply takes 2 to 6 ms. Covered or asleep, polling falls back to 1 s / 5 s.
- Only blip-like pauses are held back now: right after a song change (3.5 s), or when the position jumped more than 2.5 s from where it should be (a seek, 0.9 s). Any other pause shows at once. In a recording each press showed within 0.03 to 0.26 s.
- Pressing play mid-way through a pause turns everything round from where it is: the arm swings back from its current frame, and the record speeds up again from its current speed (the speed change is now an even acceleration that can start at any speed, timed on the layer's clock so freezing doesn't skew it).
- `--demo-taps 4,4.5,8,11` presses play/pause at those seconds, to check this.

`--demo-cycle SECS` fakes a song change every few seconds, each new song reporting paused for its first 1.5 s as Kaset does, to check this without touching your music. Two recorded changes in a row looked the same.

**The card pile** (later the same day): when the song changes, the old card is tossed onto a pile on the console right of the stand, face up, and the pile builds up untidily over time.
- The cards are placed in 3D: `scene.json` now carries the Blender camera, so the app projects any card pose exactly as Blender would (checked against the card's exported corners to within a pixel). Each card is a perspective layer, like the sleeves.
- Lighting comes from the render too: `pile-light.png` is card stock lying flat over the pile's area, rendered from straight above with everything else hidden but still casting light and shadow (`build_scene.py --pile-only`, a few seconds per scene). Each card's picture is coloured from it texel by texel for where it lands, so it shares the lamp's pool of light and the lamp base's shadow.
- The toss (0.95 s): the card lifts out of the stand, flies in an arc as it tips back flat and turns, lands and slides to a stop at an even deceleration (no jump in speed at landing). It starts looking exactly like the card in the stand (taken from the plate) and takes on the light where it lands. A soft shadow follows it, faint while it's high. The stand shows the new song at once, uncovered as the old card leaves. The motion is 114 precomputed frames run by Core Animation, so nothing runs on the main thread, and nothing at all once it lands.
- Where cards land: scattered around a spot in front of the lamp, mostly turned a little, sometimes the other way round, never behind the card in the stand or over the edge. The last 24 are kept, saved between launches; the bottom card fades away when a new one comes. Ads and an empty card aren't tossed, nor anything while the song card is turned off.
- In Close-Up the pile is just out of shot, so a tossed card flies out of the frame to the right.
- `--demo-pile N` starts the demo with N cards on the pile.
- Settings › Now Playing has a Card pile row: how many cards are on it, and Clear… (asks first). Cards taken away fade out together as one picture, so the ones underneath never show through.
- Next to it, Recently played › Stack of sleeves has its own Clear… (asks first): the covers fade back to the scene's stand-in covers, and the next songs stack up again. Greyed out on your own wallpaper, which has no sleeves.

**The smooth tonearm** (later the same day; from `todo/smooth-arm.md`): the arm used to step a whole frame (a degree) at a time, swinging at 30 frames a second and then, while a song played, jumping a frame every ten seconds or so.
- **First try, dropped:** blending two neighbouring 1° frames for the in-between angles. On screen that read as a blurry double arm that still stepped, so it went.
- **Now:** the frames are rendered every **0.2°** instead of every degree (228 per scene; `build_scene.py --arm-only` re-renders just the arm, a frame every 3 to 4 s, about 15 minutes a scene). The app shows the single nearest frame, so the arm is always sharp, and each change moves its head about 1.6 px in the room scenes and 3 px in the Close-Up, against 8 px and 14 px before. The arm frames take about 75 MB on disk, up from 18 MB. The wallpaper scene uses the Listening Room's frames (its `scene.json` points at `../listening-room/arm/`) rather than keeping a 15 MB copy.
- **One motion** (`ArmChase.step`, a pure function with tests, in degrees): head for where the arm should be at up to 45° a second, picking up speed gently and easing off over the last few degrees, never past it. Play, pause, a turnaround mid-swing, a song change and a seek all use it, timed to the display's refresh (a display link, 60 Hz, 30 in Low Power Mode) for the second or so it takes.
- Once on target it checks every half second (every second in Low Power Mode) whether the next frame is due: in a four-minute song that's a new frame every two seconds or so. A jump of more than 1.5° (a seek) is swung instead. Frozen, nothing runs; on showing again the arm is simply where it should be.

**Lyric style** (later the same day; from `todo/wall-lyrics-style.md`): a new Settings › Lyrics page.
- **Show lyrics:** the Off / Subtitles / On the Wall choice moved here from Now Playing, plus **Timing**, which shows lines up to 1.5 s earlier or later (in tenths) for songs whose timing is off.
- **While paused** (wall and subtitles): Keep showing (as before), Dim (to 10–80%), Fade out, Hide, or Show "❚❚ Paused" in the same style; after at once, 2, 5, 15 or 30 s. The wait happens inside Core Animation (an animation that starts later), so no timer runs while paused, and the blips the pause hold already filters never set it off. Playing again brings the line back over 0.3 s. Checked live: a 0.5 s pause changed nothing; a real one faded from 2 s after it began, and the line was back 0.3 s after play.
- **On the wall:** Classic (the system serif, as before), Modern, Rounded, Typewriter or any installed family; weight; italic (slanted if the font has no italic); size 60–160%; Match the room or a custom colour (dimmed by the wall's light either way); opacity; none, soft shadow or glow with a strength; leading, centre or trailing (right-to-left lyrics flip); Reset to Default. Saved as JSON (`WallLyricStyle`, `PausedLyrics` in TurntableCore, every field optional and clamped).
- **Style presets:** Classic (the default), Gallery, Neon, Liner Notes and Poster, each shown as a tile drawn on the current wall; clicking one sets the whole style, and the tile matching the current style is marked (`WallLyricPreset.matching`).
- **Font menu:** each font is listed in its own face (loaded when the menu first opens; symbol fonts, and fonts that can't write their own name, fall back to the menu font).
- **Preview:** a strip of the current scene's wall at the top of the page with the line warped on in perspective, as on the desktop (the Listening Room's wall on your own wallpaper). It is loaded when the page opens and let go after. Sliders redraw it at once; the desktop follows at most ten times a second and once more on release.
- **Drawing:** the text is now drawn fully opaque and the opacity goes on the layer, so a shadow fades with it. Out of the box it matches the old snapshots in all three scenes to within 3/255. A line is never more than two lines: wider fonts may shrink a little further (to 10.5% of the strip's height), and anything longer ends in "…" (before, a very long line could spill). The line is drawn only when it or the style changes.

**Browser music, part 1: Chrome** (15 Dec 2026; from `todo/browser-music.md`): a new **Browser** music source, which follows one tab.
- **The link:** a WebSocket on `127.0.0.1:47391` (`BrowserBridge`). Only the extension's own origin (`chrome-extension://<fixed id>`, fixed by a `key` in the manifest) gets past the handshake; then its `hello` has to carry a secret Turntable wrote into the extension's folder. A throwaway test first showed Chrome keeps the extension connected with a ping every 20 s (7½ minutes watched), that it reconnects within 2 s of Turntable restarting, and that a page's origin is refused.
- **Reading the page:** the media session (title, artist, album, cover) and the `<video>`/`<audio>` element (position, length, playing), from the extension's own isolated world. On YouTube Music these match the page's values exactly. The player's events say when something changes; bursts (dragging the seek bar fires about 60 a second) are settled for 150 ms and only real changes are sent. Spotify has a fallback that reads its progress bar.
- **No polling:** the monitor's new `PlayerSource.browserTab` reports changes as they come; the position runs on between reports from the time the page took the reading. A pause held back after a seek or song change gets one more look when the hold ends.
- **Picking a tab:** click the extension's toolbar button on the tab (switches the source to Browser). The tab's title and the button get a ◉. On a site outside the nine known services, the same click asks Chrome for access to that site.
- **When the tab closes:** Wait for me (the default; "Tab closed" until another is picked), Reconnect to the same site, or Go back to my music app. A setting, though Settings doesn't show it yet.
- **Installing:** Turntable copies the extension to `~/Library/Application Support/Turntable/Chrome Extension` with the secret; it's loaded there once with Load unpacked. When Turntable has newer extension files, it reloads the extension in Chrome itself.
- **Still to do:** the Browser card in Settings › Music App (tab list, Choose Tab…, the tab-closed choice, setup), the menu line ("YouTube Music in Chrome"), Safari, and trying the other services.

Signing: there is no Apple Development certificate on this Mac, so the app is signed ad hoc. macOS may ask again for permission to control Kaset after a rebuild. Adding your Apple ID in Xcode › Settings › Accounts creates a free certificate, and the build script uses it automatically.

## Open questions

1. Optional: if you buy Vinyl ($9.99), we can check which Apple frameworks it links to, without taking any of its artwork, to confirm the rendering approach.
2. A name for the app.
