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
struct LaunchOptions {
    var demo: PlaybackState?
    var snapshotPath: String?
    var front = false

    init(_ args: [String] = CommandLine.arguments) {
        func value(after flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        demo = value(after: "--demo").flatMap(PlaybackState.init(rawValue:))
        snapshotPath = value(after: "--snapshot")
        front = args.contains("--front")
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

    func applicationDidFinishLaunching(_ notification: Notification) {
        assets = SceneAssets.load()
        monitor = makeMonitor()
        monitor.onChange = { [weak self] in self?.nowPlayingChanged() }
        model.trackProgress = { [weak self] in
            guard let np = self?.monitor.nowPlaying, !np.isAd,
                  let position = np.position, let duration = np.duration, duration > 0 else { return nil }
            return position / duration
        }

        if let path = options.snapshotPath {
            monitor.start()
            Task {
                try? await Task.sleep(for: .seconds(4))   // time for a poll and the artwork download
                Snapshot.write(model: model, assets: assets, to: path)
                NSApp.terminate(nil)
            }
            return
        }

        windows = DesktopWindows(floating: options.front, assets: assets)
        windows.rebuild(model: model)
        statusItem = StatusItemController(model: model)

        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { note in
            guard Self.isKaset(note) else { return }
            MainActor.assumeIsolated { self.monitor.start() }
        })
        observers.append(center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { note in
            guard Self.isKaset(note) else { return }
            MainActor.assumeIsolated { self.monitor.sourceDidQuit() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { self.windows.rebuild(model: self.model) }
        })

        monitor.start()
    }

    private func makeMonitor() -> NowPlayingMonitor {
        if let state = options.demo {
            // A placeholder cover stands in for album art, read from disk, not the network.
            let art = assets?.base.appending(path: "covers/recent-3.png").absoluteString ?? ""
            let json = """
            {"isPlaying":\(state == .playing),"isPaused":\(state == .paused),"isAd":false,"position":60,"duration":240,
             "currentTrack":{"name":"Demo Track","artist":"Turntable demo","album":"","videoId":"demo","artworkURL":"\(art)"}}
            """
            return NowPlayingMonitor(fetch: { json }, isSourceRunning: { true })
        }
        let kasetQueue = DispatchQueue(label: "local.vinylformac.Turntable.kaset", qos: .utility)
        return NowPlayingMonitor(
            fetch: {
                try await withCheckedThrowingContinuation { continuation in
                    kasetQueue.async {
                        continuation.resume(with: Result { () throws(KasetError) in try KasetBridge.playerInfoJSON() })
                    }
                }
            },
            isSourceRunning: {
                !NSRunningApplication.runningApplications(withBundleIdentifier: KasetBridge.bundleID).isEmpty
            }
        )
    }

    private nonisolated static func isKaset(_ note: Notification) -> Bool {
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        return app?.bundleIdentifier == KasetBridge.bundleID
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
        if let np {
            log.notice("\(np.state.rawValue, privacy: .public): \(np.track.title, privacy: .public) by \(np.track.artist, privacy: .public)\(np.isAd ? " (ad)" : "", privacy: .public)")
        } else {
            log.notice("status: \(String(describing: self.monitor.status), privacy: .public)")
        }

        let url = np?.track.artworkURL
        if url != previousURL { model.artwork = nil }
        windows?.apply(model, animated: true)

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
