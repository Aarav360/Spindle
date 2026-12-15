import Foundation
import TurntableCore

/// Finds synced lyrics for the current song on LRCLIB and says which line is being sung.
///
/// Nothing is fetched while lyrics are off. While they are on, one lookup per song (kept for
/// the last few songs), and a timer that fires only when the line changes, re-checked every
/// couple of seconds in case the song was skipped through. Nothing runs while paused.
@MainActor
final class LyricsController {
    /// The line to show; `nil` to show nothing.
    var onLine: ((String?) -> Void)?
    var enabled = false {
        didSet { if enabled != oldValue { refresh() } }
    }
    /// Seconds to show lines later (positive) or earlier (negative) than the player says.
    var offset = 0.0 {
        didSet { if offset != oldValue { tick() } }
    }

    private let position: @MainActor () -> Double?
    private var song: NowPlaying?
    private var lyrics: SyncedLyrics?
    private var cache: [String: SyncedLyrics] = [:]   // track id → lyrics (empty: none found)
    private var cacheOrder: [String] = []
    private var lookup: Task<Void, Never>?
    private var timer: Timer?
    private var shown: String??   // .none: not yet shown anything

    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.timeoutIntervalForRequest = 15
        config.httpAdditionalHeaders = ["User-Agent": LRCLIB.userAgent]
        return URLSession(configuration: config)
    }()

    init(position: @escaping @MainActor () -> Double?) {
        self.position = position
    }

    /// Call when the song, or whether it plays, changes; and after a seek.
    func update(_ np: NowPlaying?) {
        let newSong = np?.track.id != song?.track.id
        song = np
        if newSong { lyrics = nil; lookup?.cancel(); lookup = nil }
        refresh()
    }

    private func refresh() {
        guard enabled, let np = song, !np.isAd, !np.track.title.isEmpty else {
            stopTimer()
            show(nil)
            return
        }
        if lyrics == nil {
            if let hit = cache[np.track.id] {
                lyrics = hit
            } else if lookup == nil {
                fetch(np.track, duration: np.duration)
            }
        }
        tick()
    }

    private func tick() {
        stopTimer()
        guard enabled, let lyrics, !lyrics.isEmpty, let np = song, let t = position() else { return show(nil) }
        let ahead = LyricsTiming.lead - offset   // a touch early, as the eye expects; then the user's own nudge
        show(lyrics.text(at: t + ahead))
        guard np.state == .playing else { return }
        let wait = lyrics.nextChange(after: t + ahead).map { max(0.05, $0 - t - ahead) } ?? 2
        let timer = Timer(timeInterval: min(wait, 2), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func show(_ line: String?) {
        let text = line.flatMap { $0.isEmpty ? nil : $0 }
        if case .some(let last) = shown, last == text { return }
        shown = .some(text)
        onLine?(text)
    }

    // MARK: - LRCLIB

    private func fetch(_ track: Track, duration: Double?) {
        let id = track.id
        lookup = Task { [weak self, session] in
            let found = await Self.find(track, duration: duration, session: session)
            guard let self, !Task.isCancelled else { return }
            self.remember(found ?? SyncedLyrics(lines: []), for: id)
            self.lookup = nil
            log.notice("lyrics: \(found == nil ? "none found" : "\(found!.lines.count) lines", privacy: .public)")
            if self.song?.track.id == id {
                self.lyrics = self.cache[id]
                self.refresh()
            }
        }
    }

    private func remember(_ lyrics: SyncedLyrics, for id: String) {
        cache[id] = lyrics
        cacheOrder.removeAll { $0 == id }
        cacheOrder.append(id)
        if cacheOrder.count > 8 { cache[cacheOrder.removeFirst()] = nil }
    }

    private nonisolated static func find(_ track: Track, duration: Double?, session: URLSession) async -> SyncedLyrics? {
        // YouTube titles often carry extras that LRCLIB's don't.
        let title = LRCLIB.cleanTitle(track.title)
        let exact = LRCLIB.getURL(title: title, artist: track.artist, album: track.album, duration: duration)
        if let record: LRCLIB.Record = await get(exact, session: session),
           let text = record.syncedLyrics, !text.isEmpty, record.instrumental != true {
            return SyncedLyrics(lrc: text)
        }
        let search = LRCLIB.searchURL(title: title, artist: track.artist)
        if let results: [LRCLIB.Record] = await get(search, session: session),
           let text = LRCLIB.pick(results, duration: duration)?.syncedLyrics {
            return SyncedLyrics(lrc: text)
        }
        return nil
    }

    private nonisolated static func get<T: Decodable>(_ url: URL, session: URLSession) async -> T? {
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
