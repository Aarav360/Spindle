import AppKit
import ImageIO
import Observation
import TurntableCore

/// What every desktop window and the menu show. One shared instance.
@MainActor
@Observable
final class DisplayModel {
    var nowPlaying: NowPlaying?
    var status: SourceStatus = .notRunning
    var artwork: NSImage?
    /// The app chosen in Settings, and the one the song is coming from.
    var source: MusicSource = .kaset
    var app: MusicApp?
    /// With Browser: the followed tab, and whether it closed (waiting for a new one).
    var followedTab: FollowedTab?
    var tabClosed = false
    /// Songs played before this one, newest first, for the stack of sleeves. Only songs
    /// with artwork are kept.
    var recent: [RecentCover] = []
    /// Song cards tossed aside as songs changed, lying on the console beside the stand.
    var pile = CardPile()
    /// How far through the song the player is, 0 to 1; `nil` when unknown (an ad, a stream).
    @ObservationIgnored var trackProgress: (@MainActor () -> Double?)?

    static let recentLimit = 4

    /// Called when the song changes: remember the one that just finished.
    func remember(_ track: Track, artwork: NSImage) {
        recent.removeAll { $0.id == track.id }
        recent.insert(RecentCover(id: track.id, artwork: artwork), at: 0)
        if recent.count > Self.recentLimit { recent.removeLast(recent.count - Self.recentLimit) }
    }

    /// The app to name in messages.
    var appName: String {
        if source == .browser { return followedTab?.label ?? "the browser" }
        return app?.name ?? source.app?.name ?? "your music app"
    }

    /// One line for the menu bar menu.
    var summary: String {
        if source == .browser, status == .notRunning {
            if tabClosed { return "Tab closed" }
            return followedTab == nil ? "No tab chosen" : "\(followedTab!.browser.name) isn't connected"
        }
        switch status {
        case .notRunning: return source.app.map { "\($0.name) isn't open" } ?? "No music app is open"
        case .notPermitted: return "Turntable isn't allowed to read \(appName)"
        case .failed: return nowPlaying.map(Self.line) ?? "Can't read \(appName) right now"
        case .connected: return nowPlaying.map(Self.line) ?? "Nothing playing in \(appName)"
        }
    }

    private static func line(_ np: NowPlaying) -> String {
        let text = np.track.artist.isEmpty ? np.track.title : "\(np.track.title) — \(np.track.artist)"
        return np.state == .paused ? "\(text) (paused)" : text
    }
}

struct RecentCover {
    let id: String
    let artwork: NSImage
}

/// Downloads artwork and shrinks it to the size it is drawn at, so a large
/// cover never sits in memory at full resolution. Keeps nothing cached.
@MainActor
final class ArtworkLoader {
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.timeoutIntervalForRequest = 15
        return URLSession(configuration: config)
    }()

    func load(_ url: URL, maxPixels: Int) async -> NSImage? {
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse).map({ $0.statusCode == 200 }) ?? url.isFileURL else { return nil }
        return Self.downsample(data, maxPixels: maxPixels)
    }

    nonisolated static func downsample(_ data: Data, maxPixels: Int) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }
}
