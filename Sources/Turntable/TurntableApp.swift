import AppKit
import os
import TurntableCore

let log = Logger(subsystem: "local.vinylformac.Turntable", category: "app")

@main
enum TurntableApp {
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
///   --scene NAME            listening-room, late-night, close-up or turntable-only, just this run
///   --lyrics STYLE          off, subtitles or wall, just this run
///   --lyric TEXT            show this as the lyric line (for snapshots)
///   --demo-song T/A/SECS    the demo's title, artist and length, e.g. to try lyrics
///   --settings [SECTION]    open the Settings window at launch (scene, nowPlaying, desktop, …)
///   --hide-icons            cover the desktop icons and widgets, just this run
struct LaunchOptions {
    var demo: PlaybackState?
    var snapshotPath: String?
    var front = false
    var scene: String?
    var lyrics: LyricsStyle?
    var lyric: String?
    var demoSong: [String] = []
    var openSettings = false
    var settingsPage: String?

    /// Settings given on the command line don't change the saved ones.
    var hideIcons = false
    var overridesSettings: Bool { scene != nil || lyrics != nil || hideIcons }

    init(_ args: [String] = CommandLine.arguments) {
        func value(after flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        demo = value(after: "--demo").flatMap(PlaybackState.init(rawValue:))
        snapshotPath = value(after: "--snapshot")
        front = args.contains("--front")
        scene = value(after: "--scene")
        lyrics = value(after: "--lyrics").flatMap(LyricsStyle.init(rawValue:))
        lyric = value(after: "--lyric")
        demoSong = value(after: "--demo-song")?.components(separatedBy: "/") ?? []
        openSettings = args.contains("--settings")
        settingsPage = value(after: "--settings").flatMap { $0.hasPrefix("--") ? nil : $0 }
        hideIcons = args.contains("--hide-icons")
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

    func applicationDidFinishLaunching(_ notification: Notification) {
        assets = loadAssets()
        shownSource = settings.musicSource
        model.source = shownSource
        monitor = makeMonitor()
        monitor.onChange = { [weak self] in self?.nowPlayingChanged() }
        lyrics = LyricsController(position: { [weak self] in self?.monitor.estimatedPosition() })
        lyrics.onLine = { [weak self] line in self?.windows?.showLyric(line) }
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
        windows.rebuild(model: model)
        shownDisplays = settings.hiddenDisplays
        shownHideIcons = settings.hideDesktopIcons
        lyrics.enabled = settings.lyrics != .off
        if let line = options.lyric { windows.showLyric(line) }
        settingsWindow = SettingsWindowController(settings: settings, display: model) { [weak self] in self?.settingsChanged() }
        statusItem = StatusItemController(model: model, settings: settings, changed: { [weak self] in
            self?.settingsChanged()
            self?.settingsWindow.refresh()   // keep an open Settings window in step with the menu
        }, openSettings: { [weak self] in self?.settingsWindow.show() })
        if options.openSettings { settingsWindow.show(page: options.settingsPage.flatMap(SettingsPage.init(rawValue:))) }

        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { note in
            guard Self.isMusicApp(note) else { return }
            MainActor.assumeIsolated { self.monitor.start() }
        })
        observers.append(center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { note in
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
        guard options.overridesSettings, let scratch = UserDefaults(suiteName: "local.vinylformac.Turntable.cli") else {
            return Settings()
        }
        scratch.removePersistentDomain(forName: "local.vinylformac.Turntable.cli")
        let s = Settings(defaults: scratch)
        if let name = options.scene {
            if name == "turntable-only" { s.showRoom = false } else if let c = SceneChoice(rawValue: name) { s.scene = c }
        }
        if let l = options.lyrics { s.lyrics = l }
        if options.hideIcons { s.hideDesktopIcons = true }
        return s
    }

    private var sceneOptions: SceneOptions {
        SceneOptions(songCard: settings.showSongCard, lyrics: settings.lyrics)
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
            monitor.start()   // read the newly chosen app straight away
        }
        windows.options = sceneOptions
        lyrics.enabled = settings.lyrics != .off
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

    private func makeMonitor() -> NowPlayingMonitor {
        if let state = options.demo {
            // A placeholder cover stands in for album art, read from disk, not the network.
            let art = assets?.base.appending(path: "covers/recent-3.png").absoluteString ?? ""
            let song = options.demoSong.map { $0.replacingOccurrences(of: "\"", with: "") }
            let title = song.first ?? "Demo Track", artist = song.count > 1 ? song[1] : "Turntable demo"
            let length = song.count > 2 ? Double(song[2]) ?? 240 : 240
            let json = """
            {"isPlaying":\(state == .playing),"isPaused":\(state == .paused),"isAd":false,"position":60,"duration":\(length),
             "currentTrack":{"name":"\(title)","artist":"\(artist)","album":"","videoId":"demo","artworkURL":"\(art)"}}
            """
            return NowPlayingMonitor(fetch: { _ in try PlayerInfoParser.parse(json) }, candidates: { [.kaset] })
        }
        let playerQueue = DispatchQueue(label: "local.vinylformac.Turntable.player", qos: .utility)
        return NowPlayingMonitor(
            fetch: { app in
                try await withCheckedThrowingContinuation { continuation in
                    playerQueue.async {
                        continuation.resume(with: Result { () throws(PlayerError) in try PlayerReader.read(app) })
                    }
                }
            },
            candidates: { [weak self] in self?.runningApps() ?? [] }
        )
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

    private func nowPlayingChanged() {
        let np = monitor.nowPlaying
        let previousURL = model.nowPlaying?.track.artworkURL
        // A new song: the last one goes on the stack of recently played sleeves.
        if let previous = model.nowPlaying?.track, previous.id != np?.track.id, let art = model.artwork {
            model.remember(previous, artwork: art)
        }
        model.nowPlaying = np
        model.status = monitor.status
        model.app = monitor.app
        if let np {
            log.notice("\(np.state.rawValue, privacy: .public): \(np.track.title, privacy: .public) by \(np.track.artist, privacy: .public)\(np.isAd ? " (ad)" : "", privacy: .public)")
        } else {
            log.notice("status: \(String(describing: self.monitor.status), privacy: .public)")
        }

        let url = np?.track.artworkURL
        if url != previousURL { model.artwork = nil }
        windows?.apply(model, animated: true)
        lyrics?.update(np)

        guard url != previousURL, let url else { return }
        Task {
            let image = await artwork.load(url, maxPixels: 600)
            // Ignore a slow download for a song that has already changed.
            guard model.nowPlaying?.track.artworkURL == url else { return }
            model.artwork = image
            windows?.apply(model, animated: true)
        }
    }
}
