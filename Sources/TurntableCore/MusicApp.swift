import Foundation

/// The music apps Turntable can read.
public enum MusicApp: String, CaseIterable, Sendable {
    case kaset, appleMusic, spotify

    public var bundleID: String {
        switch self {
        case .kaset: return "com.sertacozercan.Kaset"
        case .appleMusic: return "com.apple.Music"
        case .spotify: return "com.spotify.client"
        }
    }

    public var name: String {
        switch self {
        case .kaset: return "Kaset"
        case .appleMusic: return "Apple Music"
        case .spotify: return "Spotify"
        }
    }

    public init?(bundleID: String?) {
        guard let app = Self.allCases.first(where: { $0.bundleID == bundleID }) else { return nil }
        self = app
    }
}

/// Reads what a music app is playing. Each call sends a few Apple events and blocks
/// until the app answers: call it off the main thread.
public enum PlayerReader {
    public static func read(_ app: MusicApp) throws(PlayerError) -> NowPlaying? {
        switch app {
        case .kaset:
            do { return try PlayerInfoParser.parse(KasetBridge.playerInfoJSON()) } catch let e as PlayerError {
                throw e
            } catch {
                throw .noReply
            }
        case .appleMusic: return try readAppleMusic()
        case .spotify: return try readSpotify()
        }
    }

    // Both apps describe the player the way iTunes did: `player state` (pPlS) of the
    // application, `current track` (pTrk) with name/artist/album/duration, and
    // `player position` (pPos) in seconds.

    static func state(_ app: MusicApp) throws(PlayerError) -> PlaybackState? {
        let s = try AppleEvents.get(AppleEvents.property("pPlS"), from: app.bundleID)?.enumCodeValue
        switch s {
        case AppleEvents.code("kPSP"), AppleEvents.code("kPSF"), AppleEvents.code("kPSR"): return .playing
        case AppleEvents.code("kPSp"): return .paused
        default: return nil   // stopped
        }
    }

    private static func text(_ code: String, of track: NSAppleEventDescriptor, _ app: MusicApp) throws(PlayerError) -> String? {
        try AppleEvents.optional(AppleEvents.property(code, of: track), from: app.bundleID)?.stringValue
    }

    private static func number(_ code: String, of container: NSAppleEventDescriptor, _ app: MusicApp) throws(PlayerError) -> Double? {
        guard let d = try AppleEvents.optional(AppleEvents.property(code, of: container), from: app.bundleID),
              let n = d.coerce(toDescriptorType: AppleEvents.code("doub"))?.doubleValue else { return nil }
        return n
    }

    static func readAppleMusic() throws(PlayerError) -> NowPlaying? {
        let app = MusicApp.appleMusic
        guard let state = try state(app) else { return nil }
        let track = AppleEvents.property("pTrk")
        guard let title = try text("pnam", of: track, app), !title.isEmpty else { return nil }
        let artist = try text("pArt", of: track, app) ?? ""
        let album = try text("pAlb", of: track, app) ?? ""
        let id = try text("pPIS", of: track, app) ?? "\(title)|\(artist)|\(album)"
        let duration = try number("pDur", of: track, app)
        let position = try number("pPos", of: AppleEvents.application, app)
        let artwork = try MusicArtwork.url(for: id) { () throws(PlayerError) -> Data? in
            // `raw data of artwork 1 of current track`: the cover as stored (JPEG or PNG).
            let art = AppleEvents.element("cArt", index: 1, of: track)
            return try AppleEvents.optional(AppleEvents.property("pRaw", of: art), from: app.bundleID)?.data
        }
        return NowPlaying(track: Track(title: title, artist: artist, album: album, artworkURL: artwork, id: id),
                          state: state, position: position, duration: duration)
    }

    static func readSpotify() throws(PlayerError) -> NowPlaying? {
        let app = MusicApp.spotify
        guard let state = try state(app) else { return nil }
        let track = AppleEvents.property("pTrk")
        let id = try text("ID  ", of: track, app) ?? ""
        let title = try text("pnam", of: track, app) ?? ""
        guard !title.isEmpty || !id.isEmpty else { return nil }
        let artist = try text("pArt", of: track, app) ?? ""
        let album = try text("pAlb", of: track, app) ?? ""
        // Spotify gives the length in milliseconds, and the cover as a URL (`artwork url`).
        let duration = try number("pDur", of: track, app).map { $0 / 1000 }
        let position = try number("pPos", of: AppleEvents.application, app)
        let artwork = try text("aUrl", of: track, app).flatMap(URL.init(string:))
        let isAd = id.hasPrefix("spotify:ad:")
        return NowPlaying(track: Track(title: title, artist: artist, album: album, artworkURL: artwork,
                                       id: id.isEmpty ? "\(title)|\(artist)" : id),
                          state: state, isAd: isAd, position: isAd ? nil : position, duration: duration)
    }
}

/// Apple Music hands over cover art as data, not a URL, so each cover is written once to
/// a small file in Caches and the file's URL is used. Only the last few are kept.
enum MusicArtwork {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var known: [String: URL?] = [:]
    nonisolated(unsafe) private static var order: [String] = []
    static let keep = 6

    static func url(for id: String, fetch: () throws(PlayerError) -> Data?) throws(PlayerError) -> URL? {
        if let cached = lock.withLock({ known[id] }) { return cached }
        let data = try fetch()
        var url: URL?
        if let data, !data.isEmpty, let dir = folder() {
            let file = dir.appending(path: "cover-\(id.filter { $0.isLetter || $0.isNumber }.prefix(40)).img")
            if (try? data.write(to: file, options: .atomic)) != nil { url = file }
        }
        lock.withLock {
            known[id] = url
            order.append(id)
            while order.count > keep {
                let old = order.removeFirst()
                if let f = known.removeValue(forKey: old) ?? nil { try? FileManager.default.removeItem(at: f) }
            }
        }
        return url
    }

    private static func folder() -> URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let dir = caches.appending(path: "local.vinylformac.Turntable/Music covers")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
