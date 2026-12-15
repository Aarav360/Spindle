import Foundation

public struct LyricLine: Equatable, Sendable {
    public var time: Double
    public var text: String

    public init(time: Double, text: String) {
        self.time = time
        self.text = text
    }
}

/// Time-stamped lyrics, from an LRC file: lines like `[01:02.50] words`.
public struct SyncedLyrics: Equatable, Sendable {
    /// In time order. Blank lines (instrumental gaps) are kept, so lyrics clear between verses.
    public let lines: [LyricLine]

    public init(lines: [LyricLine]) {
        self.lines = lines.sorted { $0.time < $1.time }
    }

    /// Parses LRC. Lines with several stamps (`[00:12.00][01:30.00] chorus`) appear at each time;
    /// tags such as `[ar: Artist]` and lines without a stamp are skipped.
    public init(lrc: String) {
        var out: [LyricLine] = []
        for raw in lrc.split(whereSeparator: \.isNewline) {
            var rest = Substring(raw)
            var times: [Double] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                guard let t = Self.seconds(tag) else { break }
                times.append(t)
                rest = rest[rest.index(after: close)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            out += times.map { LyricLine(time: $0, text: text) }
        }
        self.init(lines: out)
    }

    /// "mm:ss", "mm:ss.xx" or "mm:ss:xx" to seconds; `nil` for anything else.
    static func seconds(_ tag: Substring) -> Double? {
        let parts = tag.split(separator: ":", maxSplits: 1)
        guard parts.count == 2, let m = Double(parts[0]), m >= 0 else { return nil }
        let s = parts[1].replacingOccurrences(of: ":", with: ".")
        guard let sec = Double(s), sec >= 0, sec < 60 else { return nil }
        return m * 60 + sec
    }

    public var isEmpty: Bool { lines.isEmpty }

    /// The line being sung at `time`, or `nil` before the first one.
    public func index(at time: Double) -> Int? {
        var lo = 0, hi = lines.count   // first line later than `time`
        while lo < hi {
            let mid = (lo + hi) / 2
            if lines[mid].time <= time { lo = mid + 1 } else { hi = mid }
        }
        return lo == 0 ? nil : lo - 1
    }

    public func text(at time: Double) -> String? {
        index(at: time).map { lines[$0].text }
    }

    /// When the next line starts after `time`; `nil` after the last.
    public func nextChange(after time: Double) -> Double? {
        let next = (index(at: time).map { $0 + 1 }) ?? 0
        return next < lines.count ? lines[next].time : nil
    }
}

/// [LRCLIB](https://lrclib.net): a free, open lyrics database with no account or key.
/// Only the song's title, artist, album and length are sent.
public enum LRCLIB {
    public struct Record: Decodable, Equatable, Sendable {
        public var syncedLyrics: String?
        public var instrumental: Bool?
        public var duration: Double?

        public init(syncedLyrics: String?, instrumental: Bool? = nil, duration: Double? = nil) {
            self.syncedLyrics = syncedLyrics
            self.instrumental = instrumental
            self.duration = duration
        }
    }

    static let base = URL(string: "https://lrclib.net/api/")!

    /// Exact match: LRCLIB wants the length within two seconds of its own.
    public static func getURL(title: String, artist: String, album: String, duration: Double?) -> URL {
        var items = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist)]
        if !album.isEmpty { items.append(URLQueryItem(name: "album_name", value: album)) }
        if let duration { items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded())))) }
        return base.appending(path: "get").appending(queryItems: items)
    }

    /// Looser search, for when the exact match fails (a different album, or no length).
    public static func searchURL(title: String, artist: String) -> URL {
        base.appending(path: "search").appending(queryItems: [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist),
        ])
    }

    /// The best search result with synced lyrics: the closest length, within ten seconds if known.
    public static func pick(_ results: [Record], duration: Double?) -> Record? {
        let synced = results.filter { !($0.syncedLyrics ?? "").isEmpty && $0.instrumental != true }
        guard let duration else { return synced.first }
        return synced
            .filter { abs(($0.duration ?? duration) - duration) <= 10 }
            .min { abs(($0.duration ?? duration) - duration) < abs(($1.duration ?? duration) - duration) }
    }

    /// "Song (Official Video)" → "Song"; "Song [Remastered 2011]" → "Song".
    public static func cleanTitle(_ title: String) -> String {
        let noise = ["official", "video", "audio", "lyric", "visualizer", "remaster", "hd", "4k", "mv"]
        var t = title
        for (open, close) in [("(", ")"), ("[", "]")] {
            while let a = t.range(of: open, options: .backwards),
                  let b = t.range(of: close, range: a.upperBound..<t.endIndex) {
                let inner = t[a.upperBound..<b.lowerBound].lowercased()
                guard noise.contains(where: inner.contains) else { break }
                t.removeSubrange(a.lowerBound..<b.upperBound)
            }
        }
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// The header LRCLIB asks clients to send, naming the app. Nothing about the user.
    public static let userAgent = "Turntable/0.2 (personal desktop turntable for YouTube Music)"
}
