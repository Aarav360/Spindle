import Foundation

/// How often to ask the player for its state.
public enum PollPolicy {
    public static let playing: TimeInterval = 1
    public static let paused: TimeInterval = 5
    public static let idle: TimeInterval = 5          // player open, nothing loaded
    public static let notPermitted: TimeInterval = 30 // in case the user allows it in System Settings
    public static let failed: TimeInterval = 5

    /// `nil` means stop polling until the player is launched again.
    public static func interval(for status: SourceStatus, nowPlaying: NowPlaying?) -> TimeInterval? {
        switch status {
        case .notRunning: return nil
        case .notPermitted: return notPermitted
        case .failed: return failed
        case .connected:
            switch nowPlaying?.state {
            case .playing: return playing
            case .paused: return paused
            case nil: return idle
            }
        }
    }
}

/// Polls the player on the main run loop, only as often as `PollPolicy` says, and
/// calls `onChange` only when something visible changed.
@MainActor
public final class NowPlayingMonitor {
    public private(set) var nowPlaying: NowPlaying?
    public private(set) var status: SourceStatus = .notRunning
    /// The app `nowPlaying` and `status` came from (the last one tried, if none answered).
    public private(set) var app: MusicApp?
    /// When `nowPlaying` was last read from the player.
    public private(set) var polledAt = Date.distantPast
    public var onChange: (@MainActor () -> Void)?

    private let fetch: @Sendable (MusicApp) async throws -> NowPlaying?
    private let now: @MainActor () -> Date
    private let candidates: @MainActor () -> [MusicApp]
    private var timer: Timer?
    private var inFlight = false
    private var generation = 0

    /// - Parameters:
    ///   - fetch: reads what one app is playing; runs off the main thread.
    ///   - candidates: the chosen apps that are running now, checked before each poll.
    ///     Empty means none is running. With several, the one playing wins.
    public init(
        fetch: @escaping @Sendable (MusicApp) async throws -> NowPlaying?,
        candidates: @escaping @MainActor () -> [MusicApp],
        now: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.fetch = fetch
        self.candidates = candidates
        self.now = now
    }

    /// Seconds into the song right now: the last reading, plus the time since it if playing.
    /// The player is only asked once a second, so this fills the gaps (for lyrics).
    public func estimatedPosition(at date: Date? = nil) -> Double? {
        guard let np = nowPlaying, !np.isAd, let position = np.position else { return nil }
        var t = position
        if np.state == .playing { t += max(0, (date ?? now()).timeIntervalSince(polledAt)) }
        if let d = np.duration, d > 0 { t = min(t, d) }
        return t
    }

    /// Poll now and keep polling. Call at launch and when the player launches.
    public func start() {
        Task { await refresh() }
    }

    /// Stop polling and clear the state. Call when the player quits.
    public func sourceDidQuit() {
        cancelTimer()
        generation += 1
        apply(nil, .notRunning, from: app)
    }

    public func stop() {
        cancelTimer()
        generation += 1
    }

    /// One poll. Returns the delay before the next one (`nil`: none scheduled).
    @discardableResult
    public func refresh() async -> TimeInterval? {
        cancelTimer()
        var apps = candidates()
        guard !apps.isEmpty else {
            apply(nil, .notRunning, from: app)
            return nil
        }
        // Ask the app read last first, so a playing app answers in one go.
        if let last = app, let i = apps.firstIndex(of: last) { apps.insert(apps.remove(at: i), at: 0) }
        guard !inFlight else {
            // A slow poll is still waiting on the player; try again shortly.
            schedule(after: PollPolicy.playing)
            return PollPolicy.playing
        }
        inFlight = true
        let started = generation
        // The first app that's playing; failing that, the first that answered; failing
        // that, the first error.
        var best: (app: MusicApp, np: NowPlaying?, status: SourceStatus)?
        var firstFailure: (app: MusicApp, np: NowPlaying?, status: SourceStatus)?
        for candidate in apps {
            do {
                let np = try await fetch(candidate)
                if np?.state == .playing { best = (candidate, np, .connected); break }
                if best == nil || (best?.np == nil && np != nil) { best = (candidate, np, .connected) }
            } catch {
                guard firstFailure == nil else { continue }
                let keep = candidate == app ? nowPlaying : nil
                switch error as? PlayerError {
                case .notRunning?: firstFailure = (candidate, nil, .notRunning)
                case .notPermitted?: firstFailure = (candidate, nil, .notPermitted)
                default: firstFailure = (candidate, keep, .failed(String(describing: error)))
                }
            }
        }
        let result = best ?? firstFailure!
        let newNowPlaying = result.np
        let newStatus = result.status
        inFlight = false
        // The player quit (or stop() was called) while this poll was in flight.
        guard started == generation else { return nil }

        apply(newNowPlaying, newStatus, from: result.app)
        var next = PollPolicy.interval(for: newStatus, nowPlaying: newNowPlaying)
        // Just launched and not answering yet: keep trying while it is running.
        if next == nil, !candidates().isEmpty { next = PollPolicy.failed }
        if let next { schedule(after: next) }
        return next
    }

    private func apply(_ np: NowPlaying?, _ newStatus: SourceStatus, from source: MusicApp?) {
        let changed = newStatus != status
            || source != app
            || (np == nil) != (nowPlaying == nil)
            || (np.map { !$0.looksSame(as: nowPlaying) } ?? false)
        nowPlaying = np
        status = newStatus
        app = source
        polledAt = now()
        if changed { onChange?() }
    }

    private func schedule(after interval: TimeInterval) {
        let t = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.refresh() }
            }
        }
        // Let macOS batch this wake-up with others; saves energy.
        t.tolerance = interval * 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func cancelTimer() {
        timer?.invalidate()
        timer = nil
    }
}
