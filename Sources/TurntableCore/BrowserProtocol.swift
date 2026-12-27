import Foundation

// What Turntable and its browser extension say to each other, over a WebSocket on
// 127.0.0.1. Every message is a JSON object with a "type". The extension reports changes
// as they happen (no polling); Turntable only asks when Settings is open, or to follow a tab.

/// The browsers the extension runs in.
public enum BrowserKind: String, Codable, CaseIterable, Sendable {
    case chrome, safari

    public var name: String {
        switch self {
        case .chrome: return "Chrome"
        case .safari: return "Safari"
        }
    }

    public var bundleID: String {
        switch self {
        case .chrome: return "com.google.Chrome"
        case .safari: return "com.apple.Safari"
        }
    }

    public init?(bundleID: String?) {
        guard let b = Self.allCases.first(where: { $0.bundleID == bundleID }) else { return nil }
        self = b
    }
}

/// Music sites the extension knows how to read, and lists without being asked.
public enum MusicService: String, Codable, CaseIterable, Sendable {
    case youtubeMusic, spotify, appleMusic, soundcloud, tidal, deezer, amazonMusic, pandora, bandcamp

    public var name: String {
        switch self {
        case .youtubeMusic: return "YouTube Music"
        case .spotify: return "Spotify"
        case .appleMusic: return "Apple Music"
        case .soundcloud: return "SoundCloud"
        case .tidal: return "Tidal"
        case .deezer: return "Deezer"
        case .amazonMusic: return "Amazon Music"
        case .pandora: return "Pandora"
        case .bandcamp: return "Bandcamp"
        }
    }

    /// Hosts the service plays on; a host matches itself and its subdomains.
    public var hosts: [String] {
        switch self {
        case .youtubeMusic: return ["music.youtube.com"]
        case .spotify: return ["open.spotify.com"]
        case .appleMusic: return ["music.apple.com"]
        case .soundcloud: return ["soundcloud.com"]
        case .tidal: return ["listen.tidal.com"]
        case .deezer: return ["deezer.com"]
        case .amazonMusic: return ["music.amazon.com", "music.amazon.co.uk", "music.amazon.de", "music.amazon.ca",
                                   "music.amazon.fr", "music.amazon.it", "music.amazon.es", "music.amazon.co.jp",
                                   "music.amazon.in", "music.amazon.com.au"]
        case .pandora: return ["pandora.com"]
        case .bandcamp: return ["bandcamp.com"]
        }
    }

    /// The service a page belongs to, from its address. Only https pages count.
    public init?(url: URL?) {
        guard let url, url.scheme == "https", let host = url.host()?.lowercased() else { return nil }
        guard let s = Self.allCases.first(where: { s in
            s.hosts.contains { host == $0 || host.hasSuffix("." + $0) }
        }) else { return nil }
        self = s
    }

    public init?(url string: String) {
        self.init(url: URL(string: string))
    }
}

/// One open tab, as the extension lists it.
public struct BrowserTab: Codable, Equatable, Sendable, Identifiable {
    public var browser: BrowserKind
    public var tabId: Int
    public var windowId: Int
    /// The window's place in the browser's window list, front first (1 is the front window).
    public var windowIndex: Int
    public var title: String
    public var url: String
    public var playing: Bool
    /// True for the tab whose window is in front, so the picker can show it first.
    public var active: Bool

    public var id: String { "\(browser.rawValue):\(tabId)" }
    public var service: MusicService? { MusicService(url: url) }
    /// The title without the mark Turntable puts on the tab it follows.
    public var cleanTitle: String { TabMark.strip(title) }

    public init(browser: BrowserKind, tabId: Int, windowId: Int, windowIndex: Int = 1, title: String, url: String,
                playing: Bool = false, active: Bool = false) {
        self.browser = browser
        self.tabId = tabId
        self.windowId = windowId
        self.windowIndex = windowIndex
        self.title = title
        self.url = url
        self.playing = playing
        self.active = active
    }

    enum CodingKeys: String, CodingKey { case browser, tabId, windowId, windowIndex, title, url, playing, active }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        browser = try c.decode(BrowserKind.self, forKey: .browser)
        tabId = try c.decode(Int.self, forKey: .tabId)
        windowId = try c.decode(Int.self, forKey: .windowId)
        windowIndex = try c.decodeIfPresent(Int.self, forKey: .windowIndex) ?? 1
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        url = try c.decodeIfPresent(String.self, forKey: .url) ?? ""
        playing = try c.decodeIfPresent(Bool.self, forKey: .playing) ?? false
        active = try c.decodeIfPresent(Bool.self, forKey: .active) ?? false
    }
}

/// The mark on the followed tab's title, so it's easy to spot among the others.
public enum TabMark {
    public static let prefix = "◉ "

    public static func strip(_ title: String) -> String {
        var t = title
        while t.hasPrefix(prefix) { t.removeFirst(prefix.count) }
        return t
    }
}

/// What the followed tab is playing, as its page reports it.
public struct TabState: Codable, Equatable, Sendable {
    public var tabId: Int
    public var service: MusicService?
    public var title: String
    public var artist: String
    public var album: String
    public var artworkURL: URL?
    /// Seconds into the song when the page reported (`reportedAt`); nil if unknown.
    public var position: Double?
    public var duration: Double?
    public var playbackRate: Double
    public var playing: Bool
    /// Playing but waiting for data: the record keeps turning, the position doesn't move.
    public var buffering: Bool
    public var isAd: Bool
    /// Identifies the song across reports: the site's own ID if it has one.
    public var trackKey: String
    /// When the page took the reading, in milliseconds since 1970 (the page's `Date.now()`).
    public var reportedAt: Double

    public init(tabId: Int, service: MusicService? = nil, title: String, artist: String = "", album: String = "",
                artworkURL: URL? = nil, position: Double? = nil, duration: Double? = nil, playbackRate: Double = 1,
                playing: Bool, buffering: Bool = false, isAd: Bool = false, trackKey: String = "", reportedAt: Date) {
        self.tabId = tabId
        self.service = service
        self.title = title
        self.artist = artist
        self.album = album
        self.artworkURL = artworkURL
        self.position = position
        self.duration = duration
        self.playbackRate = playbackRate
        self.playing = playing
        self.buffering = buffering
        self.isAd = isAd
        self.trackKey = trackKey
        self.reportedAt = reportedAt.timeIntervalSince1970 * 1000
    }

    enum CodingKeys: String, CodingKey {
        case tabId, service, title, artist, album, artworkURL, position, duration, playbackRate, playing, buffering, isAd,
             trackKey, reportedAt
    }

    /// Lenient about what's missing, strict about what's nonsense: a page can say anything.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tabId = try c.decode(Int.self, forKey: .tabId)
        service = (try? c.decodeIfPresent(MusicService.self, forKey: .service)) ?? nil
        title = Self.text(try c.decodeIfPresent(String.self, forKey: .title))
        artist = Self.text(try c.decodeIfPresent(String.self, forKey: .artist))
        album = Self.text(try c.decodeIfPresent(String.self, forKey: .album))
        let art = try c.decodeIfPresent(String.self, forKey: .artworkURL).flatMap(URL.init(string:))
        artworkURL = ["https", "http"].contains(art?.scheme?.lowercased() ?? "") ? art : nil
        duration = Self.seconds(try c.decodeIfPresent(Double.self, forKey: .duration)).flatMap { $0 > 0 ? $0 : nil }
        position = Self.seconds(try c.decodeIfPresent(Double.self, forKey: .position))
        if let d = duration, let p = position { position = min(p, d) }
        let rate = try c.decodeIfPresent(Double.self, forKey: .playbackRate) ?? 1
        playbackRate = rate.isFinite ? min(max(rate, 0), 16) : 1
        playing = try c.decodeIfPresent(Bool.self, forKey: .playing) ?? false
        buffering = try c.decodeIfPresent(Bool.self, forKey: .buffering) ?? false
        isAd = try c.decodeIfPresent(Bool.self, forKey: .isAd) ?? false
        let key = Self.text(try c.decodeIfPresent(String.self, forKey: .trackKey), limit: 300)
        trackKey = key.isEmpty ? "\(service?.rawValue ?? "web")|\(title)|\(artist)" : key
        reportedAt = try c.decode(Double.self, forKey: .reportedAt)
        guard reportedAt.isFinite, reportedAt > 0 else {
            throw DecodingError.dataCorruptedError(forKey: .reportedAt, in: c, debugDescription: "bad time")
        }
    }

    private static func text(_ s: String?, limit: Int = 500) -> String {
        String((s ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(limit))
    }

    private static func seconds(_ v: Double?) -> Double? {
        guard let v, v.isFinite, v >= 0, v < 60 * 60 * 24 * 7 else { return nil }
        return v
    }

    public var reportedDate: Date { Date(timeIntervalSince1970: reportedAt / 1000) }

    /// Seconds into the song at `date`: the reading, moved on by the time since it while
    /// playing (and not waiting for data), at the page's speed. Never past the end.
    public func position(at date: Date) -> Double? {
        guard var p = position else { return nil }
        if playing, !buffering { p += max(0, date.timeIntervalSince(reportedDate)) * playbackRate }
        if let d = duration { p = min(p, d) }
        return p
    }

    /// As the turntable shows it, at `date`. Nothing to show without a title.
    public func nowPlaying(at date: Date) -> NowPlaying? {
        let title = TabMark.strip(self.title)
        guard !title.isEmpty else { return nil }
        return NowPlaying(track: Track(title: title, artist: artist, album: album, artworkURL: artworkURL, id: trackKey),
                          state: playing ? .playing : .paused, isAd: isAd,
                          position: isAd ? nil : position(at: date), duration: duration)
    }
}

/// Messages from the extension.
public enum ExtensionMessage: Equatable, Sendable {
    /// `build` fingerprints the extension's files, so Turntable can see it's out of date.
    case hello(browser: BrowserKind, version: String, token: String, build: String)
    case tabs([BrowserTab])
    case state(TabState)
    /// The followed tab closed (or left the page it was playing).
    case closed(tabId: Int)
    /// The user clicked the extension's toolbar button on this tab: follow it.
    case pick(BrowserTab)
    /// The followed tab's site needs the user's OK (the toolbar button) before it can be read.
    case needsAccess(tabId: Int)
    case ping
    case pong

    public static let protocolVersion = 1

    enum ParseError: Error { case notAnObject, unknownType(String), badVersion }

    private struct Envelope: Decodable { var type: String; var v: Int? }
    private struct Hello: Decodable { var browser: BrowserKind; var version: String; var token: String; var build: String? }
    private struct Tabs: Decodable { var tabs: [BrowserTab] }
    private struct Closed: Decodable { var tabId: Int }
    private struct Pick: Decodable { var tab: BrowserTab }

    /// Parses one message. Unknown types and malformed messages throw; the caller drops them.
    public static func parse(_ data: Data) throws -> ExtensionMessage {
        let d = JSONDecoder()
        let env = try d.decode(Envelope.self, from: data)
        switch env.type {
        case "hello":
            guard env.v == protocolVersion else { throw ParseError.badVersion }
            let h = try d.decode(Hello.self, from: data)
            return .hello(browser: h.browser, version: h.version, token: h.token, build: h.build ?? "")
        case "tabs": return .tabs(try d.decode(Tabs.self, from: data).tabs)
        case "state": return .state(try d.decode(TabState.self, from: data))
        case "closed": return .closed(tabId: try d.decode(Closed.self, from: data).tabId)
        case "needsAccess": return .needsAccess(tabId: try d.decode(Closed.self, from: data).tabId)
        case "pick": return .pick(try d.decode(Pick.self, from: data).tab)
        case "ping": return .ping
        case "pong": return .pong
        default: throw ParseError.unknownType(env.type)
        }
    }
}

/// Messages to the extension.
public enum AppMessage: Equatable, Sendable {
    case listTabs
    /// Follow this tab: mark it and report what it plays.
    case follow(tabId: Int)
    /// Follow the next tab of this service that starts playing (after the followed one closed).
    case followService(MusicService)
    case unfollow
    case ping
    case pong
    /// Reload the extension (development: picks up a changed extension folder).
    case reload

    public var json: Data {
        var o: [String: Any] = [:]
        switch self {
        case .listTabs: o["type"] = "listTabs"
        case .follow(let id): o = ["type": "follow", "tabId": id]
        case .followService(let s): o = ["type": "follow", "service": s.rawValue, "hosts": s.hosts]
        case .unfollow: o["type"] = "unfollow"
        case .ping: o["type"] = "ping"
        case .pong: o["type"] = "pong"
        case .reload: o["type"] = "reload"
        }
        o["v"] = ExtensionMessage.protocolVersion
        return (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])) ?? Data()
    }
}

/// What to do when the followed tab closes or its browser quits.
public enum TabClosedPolicy: String, Codable, CaseIterable, Sendable {
    /// Show "Tab closed" until a tab is picked again.
    case waitForMe
    /// Follow the next tab of the same service that starts playing.
    case reconnect
    /// Switch back to the music app chosen before Browser.
    case goBack

    public var title: String {
        switch self {
        case .waitForMe: return "Wait for me"
        case .reconnect: return "Reconnect to the same site"
        case .goBack: return "Go back to my music app"
        }
    }
}

/// The tab Turntable follows, remembered in Settings. Tab IDs only last as long as the
/// browser does, so after a browser restart this is treated as closed.
public struct FollowedTab: Codable, Equatable, Sendable {
    public var browser: BrowserKind
    public var tabId: Int
    public var service: MusicService?
    /// The site's host, for tabs that aren't on a known service.
    public var host: String
    public var title: String

    public init(browser: BrowserKind, tabId: Int, service: MusicService?, host: String, title: String) {
        self.browser = browser
        self.tabId = tabId
        self.service = service
        self.host = host
        self.title = title
    }

    public init(_ tab: BrowserTab) {
        self.init(browser: tab.browser, tabId: tab.tabId, service: tab.service,
                  host: URL(string: tab.url)?.host() ?? "", title: tab.cleanTitle)
    }

    /// Where the music is coming from, for the menu: "YouTube Music in Chrome".
    public var label: String { "\(service?.name ?? (host.isEmpty ? "A tab" : host)) in \(browser.name)" }
}
