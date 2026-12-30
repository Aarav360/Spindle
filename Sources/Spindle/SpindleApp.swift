import AppKit
import os
import SpindleCore

let log = Logger(subsystem: "io.github.aarav360.Spindle", category: "app")

@main
enum SpindleApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
        app.run()
    }
}

/// Command-line options, mainly for testing:
///   --demo playing|paused   fake a song instead of reading Kaset (leaves your music alone)
///   --snapshot out.png      render the turntable with current data to a PNG and quit
///   --front                 float the turntable above all windows (to watch or measure it)
///   --scene NAME            listening-room, late-night, close-up, night-train, greenhouse or
///                           turntable-only, just this run
///   --lyrics STYLE          off, subtitles or wall, just this run
///   --lyric TEXT            show this as the lyric line (for snapshots)
///   --demo-song T/A/SECS    the demo's title, artist and length, e.g. to try lyrics
///   --demo-cycle SECS       with --demo playing: a new song every SECS seconds, each one
///                           "paused" for its first 1.5 s while it loads, as Kaset reports it
///   --demo-taps 4,4.5,9,12  with --demo playing: press play/pause at these seconds after launch
///   --demo-pile N           with --demo: start with N song cards already tossed beside the stand
///   --settings [SECTION]    open the Settings window at launch (scene, nowPlaying, desktop, …)
///   --open-curtains         keep the Night Train's curtains open when paused, just this run
///   --sky NAME              the Greenhouse's sky, just this run: cycle, clock or fixed
///   --hour H                the hour (0-24, e.g. 13.5) a fixed sky stays at, or a cycle starts at
///   --day-pictures FILE     draw the small pictures of the Greenhouse's day that Settings shows, and quit
///   --hide-icons            cover the desktop icons and widgets, just this run
///   --lyric-style JSON      the wall lyric's look, just this run, e.g. '{"shadow":"glow","size":1.3}'
///                           (keys as in WallLyricStyle; anything left out is the default)
///   --paused-lyrics JSON    what lyrics do while paused, just this run, e.g. '{"mode":"dim","delay":0}'
///   --source NAME           automatic, kaset, appleMusic, spotify or browser, just this run
///   --follow-music-tab      with --source browser: follow the first music tab a browser lists
///                           (playing ones first), without going through Settings
struct LaunchOptions {
    var demo: PlaybackState?
    var snapshotPath: String?
    var dayPicturesPath: String?
    var front = false
    var scene: String?
    var lyrics: LyricsStyle?
    var lyric: String?
    var demoSong: [String] = []
    var demoCycle: Double?
    var demoTaps: [Double] = []
    var demoPile = 0
    var openSettings = false
    var settingsPage: String?

    /// Settings given on the command line don't change the saved ones.
    var hideIcons = false
    var openCurtains = false
    var sky: SkyMode?
    var hour: Double?
    var lyricStyle: WallLyricStyle?
    var pausedLyrics: PausedLyrics?
    var source: MusicSource?
    var followMusicTab = false
    var overridesSettings: Bool {
        scene != nil || lyrics != nil || hideIcons || openCurtains || sky != nil || hour != nil || lyricStyle != nil || pausedLyrics != nil || source != nil
    }

    init(_ args: [String] = CommandLine.arguments) {
        func value(after flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        demo = value(after: "--demo").flatMap(PlaybackState.init(rawValue:))
        snapshotPath = value(after: "--snapshot")
        dayPicturesPath = value(after: "--day-pictures")
        front = args.contains("--front")
        scene = value(after: "--scene")
        lyrics = value(after: "--lyrics").flatMap(LyricsStyle.init(rawValue:))
        lyric = value(after: "--lyric")
        demoSong = value(after: "--demo-song")?.components(separatedBy: "/") ?? []
        demoCycle = value(after: "--demo-cycle").flatMap(Double.init)
        demoTaps = value(after: "--demo-taps")?.split(separator: ",").compactMap { Double($0) } ?? []
        demoPile = value(after: "--demo-pile").flatMap(Int.init) ?? 0
        openSettings = args.contains("--settings")
        settingsPage = value(after: "--settings").flatMap { $0.hasPrefix("--") ? nil : $0 }
        hideIcons = args.contains("--hide-icons")
        openCurtains = args.contains("--open-curtains")
        sky = value(after: "--sky").flatMap(SkyMode.init(rawValue:))
        hour = value(after: "--hour").flatMap(Double.init).flatMap { (0...24).contains($0) ? $0 : nil }
        lyricStyle = value(after: "--lyric-style").flatMap { try? JSONDecoder().decode(WallLyricStyle.self, from: Data($0.utf8)) }
        pausedLyrics = value(after: "--paused-lyrics").flatMap { try? JSONDecoder().decode(PausedLyrics.self, from: Data($0.utf8)) }
        source = value(after: "--source").flatMap(MusicSource.init(rawValue:))
        followMusicTab = args.contains("--follow-music-tab")
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let options = LaunchOptions()
    private let model = DisplayModel()
    private let artwork = ArtworkLoader()
    private var monitor: NowPlayingMonitor!
    private var windows: DesktopWindows!
    private var statusItem: StatusItemController!
    private var observers: [NSObjectProtocol] = []
    private var assets: SceneAssets?
    private lazy var settings = makeSettings()
    private var lyrics: LyricsController!
    private var loadedFolder: String?
    private var shownDisplays: Set<String> = []
    private var shownHideIcons = false
    private var shownSource: MusicSource = .kaset
    private var settingsWindow: SettingsWindowController!
    /// The lyric line showing now, if any.
    private var currentLyric: String?
    /// The link to the browser extension, for the Browser music source.
    private var bridge: BrowserBridge!
    private var browserPanel: BrowserPanel!

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let path = options.dayPicturesPath {
            let done = SceneAssets.load(named: SceneChoice.greenhouse.rawValue).map { DayPictures.write($0, to: path) } ?? false
            exit(done ? 0 : 1)
        }
        Migration.copyTurntableSettings()   // before anything reads a setting
        assets = loadAssets()
        shownSource = settings.musicSource
        model.source = shownSource
        loadPile()
        if options.demo == nil, options.snapshotPath == nil { startBridge() }
        monitor = makeMonitor()
        monitor.onChange = { [weak self] in self?.nowPlayingChanged() }
        lyrics = LyricsController(position: { [weak self] in self?.monitor.estimatedPosition() })
        lyrics.onLine = { [weak self] line in
            self?.currentLyric = line
            self?.windows?.showLyric(line)
        }
        model.trackProgress = { [weak self] in
            guard let np = self?.monitor.nowPlaying, !np.isAd,
                  let position = np.position, let duration = np.duration, duration > 0 else { return nil }
            return position / duration
        }

        if let path = options.snapshotPath {
            var line: String?
            lyrics.onLine = { line = $0 }
            lyrics.enabled = settings.lyrics != .off
            monitor.start()
            Task {
                try? await Task.sleep(for: .seconds(4))   // time for a poll, the artwork and lyrics
                Snapshot.write(model: model, assets: assets, options: sceneOptions, lyric: options.lyric ?? line, to: path)
                NSApp.terminate(nil)
            }
            return
        }

        windows = DesktopWindows(floating: options.front, assets: assets, settings: settings)
        windows.options = sceneOptions
        windows.onFrozenChange = { [weak self] in
            guard let self else { return }
            self.monitor.watched = !self.isFrozenEverywhere   // ask the player often while the record can be seen
        }
        windows.rebuild(model: model)
        monitor.watched = !isFrozenEverywhere
        shownDisplays = settings.hiddenDisplays
        shownHideIcons = settings.hideDesktopIcons
        lyrics.enabled = settings.lyrics != .off
        lyrics.offset = settings.lyricsOffset
        if let line = options.lyric { windows.showLyric(line) }
        settingsWindow = SettingsWindowController(settings: settings, display: model,
                                                  changed: { [weak self] in self?.settingsChanged() },
                                                  styleChanged: { [weak self] in self?.lyricLookChanged() },
                                                  currentLyric: { [weak self] in self?.currentLyric },
                                                  clearPile: { [weak self] in self?.clearPile() },
                                                  clearSleeves: { [weak self] in self?.clearSleeves() })
        statusItem = StatusItemController(model: model, settings: settings, changed: { [weak self] in
            self?.settingsChanged()
            self?.settingsWindow.refresh()   // keep an open Settings window in step with the menu
        }, openSettings: { [weak self] in self?.settingsWindow.show() })
        browserPanel = BrowserPanel(settings: settings, bridge: bridge, follow: { [weak self] in self?.follow($0) })
        settingsWindow.browser = browserPanel
        if options.openSettings { settingsWindow.show(page: options.settingsPage.flatMap(SettingsPage.init(rawValue:))) }

        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { note in
            guard Self.isMusicApp(note) else { return }
            MainActor.assumeIsolated { self.monitor.start() }
        })
        observers.append(center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { note in
            let quit = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            if let browser = BrowserKind(bundleID: quit) {
                MainActor.assumeIsolated { self.bridge?.browserQuit(browser) }
                return
            }
            guard Self.isMusicApp(note) else { return }
            MainActor.assumeIsolated {
                // Another chosen app may still be open (Automatic): read that one instead.
                if self.runningApps().isEmpty { self.monitor.sourceDidQuit() } else { self.monitor.start() }
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { self.windows.rebuild(model: self.model) }
        })

        monitor.start()
    }

    // MARK: - Settings

    private func makeSettings() -> Settings {
        guard options.overridesSettings, let scratch = UserDefaults(suiteName: "io.github.aarav360.Spindle.cli") else {
            return Settings()
        }
        scratch.removePersistentDomain(forName: "io.github.aarav360.Spindle.cli")
        let s = Settings(defaults: scratch)
        if let name = options.scene {
            if name == "turntable-only" { s.showRoom = false } else if let c = SceneChoice(rawValue: name) { s.scene = c }
        }
        if let l = options.lyrics { s.lyrics = l }
        if options.hideIcons { s.hideDesktopIcons = true }
        if options.openCurtains { s.closeCurtains = false }
        if let sky = options.sky { s.skyMode = sky }
        if let hour = options.hour { s.skyHour = hour }
        if let style = options.lyricStyle { s.wallLyricStyle = style }
        if let paused = options.pausedLyrics { s.pausedLyrics = paused }
        if let source = options.source { s.musicSource = source }
        return s
    }

    private var sky: SkyTime {
        switch settings.skyMode {
        case .cycle: return .cycle(from: options.hour)
        case .clock: return .clock
        case .fixed: return .fixed(settings.skyHour)
        }
    }

    private var sceneOptions: SceneOptions {
        SceneOptions(songCard: settings.showSongCard, curtains: settings.closeCurtains, sky: sky,
                     lyrics: settings.lyrics,
                     wallLyric: settings.wallLyricStyle, paused: settings.pausedLyrics)
    }

    /// The chosen scene, or the Listening Room if that one isn't there.
    private func loadAssets() -> SceneAssets? {
        let folder = settings.sceneFolder
        loadedFolder = folder
        if let a = SceneAssets.load(named: folder) { return a }
        loadedFolder = SceneChoice.listeningRoom.rawValue
        return folder == loadedFolder ? nil : SceneAssets.load(named: SceneChoice.listeningRoom.rawValue)
    }

    private func settingsChanged() {
        if settings.musicSource != shownSource {
            shownSource = settings.musicSource
            model.source = shownSource
            if shownSource == .browser {
                if let f = settings.followedTab, bridge?.followed == nil { bridge?.follow(f) }
            } else if bridge?.followed != nil {
                bridge?.unfollow()   // take the mark off the tab
            }
            monitor.start()   // read the newly chosen app straight away
            browserPanel?.update()
        }
        windows.options = sceneOptions
        lyrics.enabled = settings.lyrics != .off
        lyrics.offset = settings.lyricsOffset
        if settings.sceneFolder != loadedFolder {
            windows.assets = nil   // let go of the old scene before loading the new one
            windows.rebuild(model: model)
            assets = loadAssets()
            windows.assets = assets
            windows.rebuild(model: model)
        } else if settings.hiddenDisplays != shownDisplays || settings.hideDesktopIcons != shownHideIcons {
            windows.rebuild(model: model)
        }
        shownDisplays = settings.hiddenDisplays
        shownHideIcons = settings.hideDesktopIcons
        log.notice("settings: scene \(self.loadedFolder ?? "none", privacy: .public), lyrics \(self.settings.lyrics.rawValue, privacy: .public), card \(self.settings.showSongCard, privacy: .public), hidden displays \(self.shownDisplays.count, privacy: .public)")
    }

    /// The lyric's look, its paused behaviour or the sky's time changed: just redraw it (this runs many times a
    /// second while a slider moves, so none of `settingsChanged`'s other work).
    private func lyricLookChanged() {
        windows.options = sceneOptions
    }

    private func makeMonitor() -> NowPlayingMonitor {
        if let state = options.demo {
            // A placeholder cover stands in for album art, read from disk, not the network.
            let covers = assets?.placeholderURLs ?? [:]
            let art = covers["recent-3"]?.absoluteString ?? ""
            let song = options.demoSong.map { $0.replacingOccurrences(of: "\"", with: "") }
            let title = song.first ?? "Demo Track", artist = song.count > 1 ? song[1] : "Spindle demo"
            let length = song.count > 2 ? Double(song[2]) ?? 240 : 240
            let json = """
            {"isPlaying":\(state == .playing),"isPaused":\(state == .paused),"isAd":false,"position":60,"duration":\(length),
             "currentTrack":{"name":"\(title)","artist":"\(artist)","album":"","videoId":"demo","artworkURL":"\(art)"}}
            """
            if !options.demoTaps.isEmpty {
                let taps = options.demoTaps
                return NowPlayingMonitor(fetch: { _ in Self.tappedDemo(json: json, taps: taps) }, candidates: { [.kaset] })
            }
            if let cycle = options.demoCycle, assets != nil {
                return NowPlayingMonitor(fetch: { _ in Self.cyclingDemo(cycle: cycle, covers: covers) },
                                         candidates: { [.kaset] })
            }
            return NowPlayingMonitor(fetch: { _ in try PlayerInfoParser.parse(json) }, candidates: { [.kaset] })
        }
        let playerQueue = DispatchQueue(label: "io.github.aarav360.Spindle.player", qos: .utility)
        return NowPlayingMonitor(
            sources: { [weak self] source in
                switch source {
                case .app(let app):
                    return try await withCheckedThrowingContinuation { continuation in
                        playerQueue.async {
                            continuation.resume(with: Result { () throws(PlayerError) in try PlayerReader.read(app) })
                        }
                    }
                case .browserTab:
                    return await MainActor.run { self?.bridge?.nowPlaying() }
                }
            },
            candidates: { [weak self] in self?.sources() ?? [] }
        )
    }

    /// Where to read the song from right now: the followed tab while its browser is
    /// connected, otherwise the chosen apps that are open.
    private func sources() -> [PlayerSource] {
        if settings.musicSource == .browser { return bridge?.isLive == true ? [.browserTab] : [] }
        return runningApps().map(PlayerSource.app)
    }

    // MARK: - Browser

    private func startBridge() {
        let bridge = BrowserBridge(followed: settings.musicSource == .browser ? settings.followedTab : nil)
        self.bridge = bridge
        bridge.installChromeExtension()
        bridge.onState = { [weak self] in
            guard let self, self.settings.musicSource == .browser else { return }
            Task { await self.monitor.refresh() }
        }
        bridge.onConnectionsChanged = { [weak self] in
            guard let self else { return }
            self.followFirstMusicTabIfAsked()
            if self.settings.musicSource == .browser { self.monitor.start() }
            self.browserPanel?.update()
        }
        bridge.onFollowChanged = { [weak self] tab in self?.settings.followedTab = tab }
        bridge.onClosed = { [weak self] tab in self?.tabClosed(tab) }
        bridge.onPick = { [weak self] tab in
            guard let self else { return }
            log.notice("browser link: picked \(tab.service?.name ?? "a tab", privacy: .public) in \(tab.browser.name, privacy: .public)")
            self.settings.followedTab = FollowedTab(tab)
            if self.settings.musicSource != .browser {
                self.settings.musicSource = .browser   // the button means "use this tab"
                self.settingsChanged()
            }
            self.follow(tab)
            self.browserPanel?.update()
            self.settingsWindow?.refresh()
        }
        bridge.start()
    }

    /// The followed tab closed, or its browser quit: do what Settings says.
    private func tabClosed(_ tab: FollowedTab) {
        settings.followedTab = nil
        switch settings.tabClosedPolicy {
        case .waitForMe:
            model.tabClosed = true
        case .reconnect:
            if let service = tab.service, bridge.connected.contains(tab.browser) {
                bridge.reconnect(to: service, in: tab.browser)
            } else {
                model.tabClosed = true
            }
        case .goBack:
            settings.musicSource = settings.previousMusicSource
            settingsChanged()
        }
        monitor.start()
        browserPanel?.update()
        settingsWindow?.refresh()
    }

    /// Follows `tab` (from Settings, or `--follow-music-tab`).
    func follow(_ tab: BrowserTab) {
        let f = FollowedTab(tab)
        settings.followedTab = f
        model.tabClosed = false
        model.followedTab = f
        bridge.follow(f)
        monitor.start()
    }

    private var askedToFollow = false
    private func followFirstMusicTabIfAsked() {
        guard options.followMusicTab, !askedToFollow, settings.musicSource == .browser, !bridge.connected.isEmpty else { return }
        askedToFollow = true
        Task {
            let tabs = await bridge.listTabs().filter { $0.service != nil }
            guard let tab = tabs.first(where: \.playing) ?? tabs.first else {
                log.notice("browser link: no music tab to follow")
                return
            }
            log.notice("browser link: following \(tab.service?.name ?? "a tab", privacy: .public) in \(tab.browser.name, privacy: .public)")
            follow(tab)
        }
    }

    private nonisolated static let demoStart = Date()

    /// For `--demo-cycle`: songs taking turns, each near its end when the next comes, and
    /// each reported paused for its first 1.5 s, as Kaset does while a song loads.
    private nonisolated static func cyclingDemo(cycle: Double, covers: [String: URL]) -> NowPlaying? {
        let songs = [("Night Drive", "The Placeholders", "now-playing"), ("Paper Moon", "Demo Band", "recent-0"),
                     ("Low Tide", "Sample Sisters", "recent-1"), ("Static Bloom", "The Fakes", "recent-2")]
        let elapsed = Date().timeIntervalSince(demoStart)
        let n = Int(elapsed / cycle)
        let t = elapsed - Double(n) * cycle
        let song = songs[n % songs.count]
        let loading = n > 0 && t < 1.5
        let duration = cycle + 1   // each song ends as the next comes, so the arm swings back
        let position = loading ? 0 : t
        return NowPlaying(track: Track(title: song.0, artist: song.1, album: "",
                                       artworkURL: covers[song.2], id: "demo-\(n)"),
                          state: loading ? .paused : .playing, position: position, duration: duration)
    }

    /// For `--demo-taps`: the demo song, paused and played at the given seconds.
    private nonisolated static func tappedDemo(json: String, taps: [Double]) -> NowPlaying? {
        guard var np = try? PlayerInfoParser.parse(json) else { return nil }
        let elapsed = Date().timeIntervalSince(demoStart)
        let flips = taps.filter { $0 <= elapsed }.count
        np.state = flips % 2 == 0 ? .playing : .paused
        var played = 0.0, from = 0.0   // seconds spent playing, for the position
        for (i, tap) in (taps.filter { $0 <= elapsed } + [elapsed]).enumerated() {
            if i % 2 == 0 { played += tap - from }
            from = tap
        }
        np.position = (np.position ?? 0) + played
        return np
    }

    /// The chosen apps that are open right now.
    private func runningApps() -> [MusicApp] {
        settings.musicSource.apps.filter {
            !NSRunningApplication.runningApplications(withBundleIdentifier: $0.bundleID).isEmpty
        }
    }

    private nonisolated static func isMusicApp(_ note: Notification) -> Bool {
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        return MusicApp(bundleID: app?.bundleIdentifier) != nil
    }

    /// The song waiting for its cover before it goes on screen.
    private var pendingSong: String?
    static let coverWait: TimeInterval = 1.5

    /// A new song stays off screen until its cover has loaded (at most `coverWait`), so the
    /// covers, label and card change together in one cross-fade instead of blanking first.
    private func nowPlayingChanged() {
        let np = monitor.nowPlaying
        if let np, np.track.id != model.nowPlaying?.track.id, model.nowPlaying != nil,
           let url = np.track.artworkURL, !isFrozenEverywhere {
            if pendingSong == np.track.id { return }   // already waiting for this one
            pendingSong = np.track.id
            let id = np.track.id
            var shown = false
            let showSong = { [weak self] (image: NSImage?) in
                guard let self, !shown, self.pendingSong == id else { return }
                shown = true
                self.pendingSong = nil
                self.showNowPlaying(cover: image)
            }
            Task {
                let image = await artwork.load(url, maxPixels: 600)
                if shown {
                    // Came after the wait: fade it in on its own, if this song is still on.
                    guard self.model.nowPlaying?.track.artworkURL == url else { return }
                    self.model.artwork = image
                    self.windows?.apply(self.model, animated: true)
                } else {
                    showSong(image)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.coverWait) { showSong(nil) }
            return
        }
        if let np, np.track.id == pendingSong { return }   // e.g. play/pause while waiting: shown with it
        pendingSong = nil
        showNowPlaying(cover: nil)
    }

    /// The card pile lasts from one launch to the next (except in the demos).
    private static let pileKey = "cardPile"

    private func loadPile() {
        if options.demo != nil, let spot = assets?.layout.pile {
            let songs = ["Night Drive", "Paper Moon", "Low Tide", "Static Bloom", "Glass Garden", "Slow Motion",
                         "Golden Hour", "Blue Room", "Weather Report", "Late Bus Home"]
            var dice = DemoDice()   // the same pile every time, so two snapshots can be compared
            for i in 0..<options.demoPile {
                model.pile.toss(title: songs[i % songs.count], artist: "Demo Band", onto: spot, using: &dice)
            }
        }
        guard options.demo == nil, let data = UserDefaults.standard.data(forKey: Self.pileKey),
              let pile = try? JSONDecoder().decode(CardPile.self, from: data) else { return }
        model.pile = pile
    }

    private func savePile() {
        guard options.demo == nil, let data = try? JSONEncoder().encode(model.pile) else { return }
        UserDefaults.standard.set(data, forKey: Self.pileKey)
    }

    /// Takes every card off the pile; they fade away.
    private func clearPile() {
        model.pile.removeAll()
        savePile()
        windows?.apply(model, animated: true)
    }

    /// Takes the recent covers off the stack of sleeves; it fades back to the plain ones.
    private func clearSleeves() {
        model.recent.removeAll()
        windows?.apply(model, animated: true)
    }

    /// Nothing is drawn while every display is covered, so there's no fade to wait for.
    private var isFrozenEverywhere: Bool { windows?.isFrozenEverywhere ?? true }

    private func showNowPlaying(cover: NSImage?) {
        let np = monitor.nowPlaying
        let previousURL = model.nowPlaying?.track.artworkURL
        // A new song: the last one goes on the stack of recently played sleeves, and its card
        // is tossed onto the pile beside the stand.
        if let previous = model.nowPlaying?.track, previous.id != np?.track.id, let art = model.artwork {
            model.remember(previous, artwork: art)
        }
        if let previous = model.nowPlaying, let np, previous.track.id != np.track.id, !previous.isAd,
           !previous.track.title.isEmpty, settings.showSongCard, let spot = assets?.layout.pile {
            model.pile.toss(title: previous.track.title, artist: previous.track.artist, onto: spot)
            savePile()
        }
        model.nowPlaying = np
        model.status = monitor.status
        model.app = monitor.app
        model.followedTab = settings.musicSource == .browser ? (bridge?.followed ?? settings.followedTab) : nil
        if monitor.status == .connected { model.tabClosed = false }
        if let np {
            log.notice("\(np.state.rawValue, privacy: .public): \(np.track.title, privacy: .public) by \(np.track.artist, privacy: .public)\(np.isAd ? " (ad)" : "", privacy: .public)")
        } else {
            log.notice("status: \(String(describing: self.monitor.status), privacy: .public)")
        }

        let url = np?.track.artworkURL
        if url != previousURL { model.artwork = cover }
        windows?.apply(model, animated: true)
        lyrics?.update(np)

        guard url != previousURL, cover == nil, let url else { return }
        Task {
            let image = await artwork.load(url, maxPixels: 600)
            // Ignore a slow download for a song that has already changed.
            guard model.nowPlaying?.track.artworkURL == url else { return }
            model.artwork = image
            windows?.apply(model, animated: true)
        }
    }
}

/// Random numbers that come out the same on every launch (SplitMix64), for the demo's card pile.
private struct DemoDice: RandomNumberGenerator {
    var state: UInt64 = 24
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
