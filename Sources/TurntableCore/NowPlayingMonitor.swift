import Foundation

/// How often to ask the player for its state.
public enum PollPolicy {
    public static let playing: TimeInterval = 1
    public static let paused: TimeInterval = 5
    public static let idle: TimeInterval = 5          // player open, nothing loaded
    public static let notPermitted: TimeInterval = 30 // in case the user allows it in System Settings
    public static let failed: TimeInterval = 5
    /// While the scene can be seen and a song is loaded: fast enough that play and pause
    /// (from the keyboard, say) show at once. Measured: four "get player info" a second
    /// cost Kaset about 0.35% CPU more than one, and each reply takes 2 to 6 ms.
    public static let watched: TimeInterval = 0.25

    /// `nil` means stop polling until the player is launched again.
    public static func interval(for status: SourceStatus, nowPlaying: NowPlaying?, watched: Bool = false) -> TimeInterval? {
        if watched, status == .connected, nowPlaying != nil { return Self.watched }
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

/// Where the song comes from: one of the music apps, or the browser tab Turntable follows.
public enum PlayerSource: Equatable, Hashable, Sendable {
    case app(MusicApp)
    case browserTab

    public var app: MusicApp? {
        if case .app(let a) = self { return a }
        return nil
    }

    /// A browser tab reports its changes itself, so it is never polled on a timer.
    public var pushes: Bool { self == .browserTab }
}

/// How long a pause has to last before the turntable shows it. Players report "paused"
/// for a moment while the next song loads or while seeking; showing those would wind the
/// record down and lift the arm for nothing, and then start again late.
public enum PauseHold {
    /// Right after a song change (within `songChangeWindow` seconds): the new song loading.
    public static let afterSongChange: TimeInterval = 3.5
    public static let songChangeWindow: TimeInterval = 5
    /// A pause where the position just jumped: a seek, which also blips "paused".
    public static let afterSeek: TimeInterval = 0.9
    /// How far the position has to jump from where it should be to count as a seek.
    public static let seekJump: TimeInterval = 2.5
    // Any other pause is real (a key press, the player's button) and shows at once.
}

/// Polls the player on the main run loop, only as often as `PollPolicy` says, and
/// calls `onChange` only when something visible changed.
@MainActor
public final class NowPlayingMonitor {
    public private(set) var nowPlaying: NowPlaying?
    public private(set) var status: SourceStatus = .notRunning
    /// Where `nowPlaying` and `status` came from (the last one tried, if none answered).
    public private(set) var source: PlayerSource?
    /// The app `nowPlaying` came from; nil for a browser tab.
    public var app: MusicApp? { source?.app }
    /// What the player really reported last; `nowPlaying` can still say playing while a
    /// short pause is held back (see `PauseHold`).
    public private(set) var reportedState: PlaybackState?
    private var pausedSince: Date?
    private var pauseHold: TimeInterval = 0
    private var songChangedAt = Date.distantPast

    /// Set while the scene can be seen: then the player is asked four times a second, so
    /// play and pause show at once. Turning it on asks straight away.
    public var watched = false {
        didSet {
            guard watched != oldValue else { return }
            if watched, timer != nil { start() }
        }
    }
    /// When `nowPlaying` was last read from the player.
    public private(set) var polledAt = Date.distantPast
    public var onChange: (@MainActor () -> Void)?

    private let fetch: @Sendable (PlayerSource) async throws -> NowPlaying?
    private let now: @MainActor () -> Date
    private let candidates: @MainActor () -> [PlayerSource]
    private var timer: Timer?
    private var inFlight = false
    private var generation = 0

    /// - Parameters:
    ///   - fetch: reads what one source is playing; runs off the main thread.
    ///   - candidates: the chosen sources that are running now, checked before each poll.
    ///     Empty means none is running. With several, the one playing wins.
    public init(
        sources fetch: @escaping @Sendable (PlayerSource) async throws -> NowPlaying?,
        candidates: @escaping @MainActor () -> [PlayerSource],
        now: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.fetch = fetch
        self.candidates = candidates
        self.now = now
    }

    /// Apps only.
    public convenience init(
        fetch: @escaping @Sendable (MusicApp) async throws -> NowPlaying?,
        candidates: @escaping @MainActor () -> [MusicApp],
        now: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.init(sources: { source in
            guard let app = source.app else { return nil }
            return try await fetch(app)
        }, candidates: { candidates().map(PlayerSource.app) }, now: now)
    }

    /// Seconds into the song right now: the last reading, plus the time since it if playing.
    /// The player is only asked once a second, so this fills the gaps (for lyrics).
    public func estimatedPosition(at date: Date? = nil) -> Double? {
        guard let np = nowPlaying, !np.isAd, let position = np.position else { return nil }
        var t = position
        if reportedState == .playing { t += max(0, (date ?? now()).timeIntervalSince(polledAt)) }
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
        apply(nil, .notRunning, from: source)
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
            pausedSince = nil
            apply(nil, .notRunning, from: source)
            return nil
        }
        // Ask the source read last first, so a playing one answers in one go.
        if let last = source, let i = apps.firstIndex(of: last) { apps.insert(apps.remove(at: i), at: 0) }
        guard !inFlight else {
            // A slow poll is still waiting on the player; try again shortly.
            schedule(after: PollPolicy.playing)
            return PollPolicy.playing
        }
        inFlight = true
        let started = generation
        // The first app that's playing; failing that, the first that answered; failing
        // that, the first error.
        var best: (app: PlayerSource, np: NowPlaying?, status: SourceStatus)?
        var firstFailure: (app: PlayerSource, np: NowPlaying?, status: SourceStatus)?
        for candidate in apps {
            do {
                let np = try await fetch(candidate)
                if np?.state == .playing { best = (candidate, np, .connected); break }
                if best == nil || (best?.np == nil && np != nil) { best = (candidate, np, .connected) }
            } catch {
                guard firstFailure == nil else { continue }
                let keep = candidate == source ? nowPlaying : nil
                switch error as? PlayerError {
                case .notRunning?: firstFailure = (candidate, nil, .notRunning)
                case .notPermitted?: firstFailure = (candidate, nil, .notPermitted)
                default: firstFailure = (candidate, keep, .failed(String(describing: error)))
                }
            }
        }
        let result = best ?? firstFailure!
        let newNowPlaying = holdingShortPauses(result.np)
        let newStatus = result.status
        inFlight = false
        // The player quit (or stop() was called) while this poll was in flight.
        guard started == generation else { return nil }

        apply(newNowPlaying, newStatus, from: result.app)
        var next: TimeInterval?
        if result.app.pushes {
            // A tab says when something changes, so there's nothing to poll. Only a pause
            // being held back needs one more look, when the hold runs out, in case the tab
            // has nothing more to say.
            next = pauseHoldRemaining()
        } else {
            next = PollPolicy.interval(for: newStatus, nowPlaying: newNowPlaying, watched: watched)
            // Just launched and not answering yet: keep trying while it is running.
            if next == nil, !candidates().isEmpty { next = PollPolicy.failed }
        }
        if let next { schedule(after: next) }
        return next
    }

    /// Seconds until a held-back pause shows; nil if none is being held.
    private func pauseHoldRemaining() -> TimeInterval? {
        guard let since = pausedSince, reportedState == .paused, nowPlaying?.state == .playing else { return nil }
        return max(0.05, pauseHold - now().timeIntervalSince(since))
    }

    /// Holds back the pauses players report for a moment while a new song loads or after a
    /// seek (see `PauseHold`): until they've lasted, the song stays "playing". Any other
    /// pause shows at once, as does a song that is paused when first seen.
    private func holdingShortPauses(_ np: NowPlaying?) -> NowPlaying? {
        let t = now()
        let expected = estimatedPosition(at: t)   // where the song should be, from the last reading
        reportedState = np?.state
        guard var np else { pausedSince = nil; return nil }
        let newSong = np.track.id != nowPlaying?.track.id
        if newSong, nowPlaying != nil { songChangedAt = t }
        guard np.state == .paused, nowPlaying?.state == .playing else {
            pausedSince = nil
            return np
        }
        if pausedSince == nil {
            pausedSince = t
            let seek = !newSong && expected.flatMap { e in np.position.map { abs($0 - e) > PauseHold.seekJump } } == true
            pauseHold = t.timeIntervalSince(songChangedAt) < PauseHold.songChangeWindow ? PauseHold.afterSongChange
                : seek ? PauseHold.afterSeek : 0
        }
        // (A millisecond's grace, so a look booked for when the hold ends doesn't land just short.)
        if t.timeIntervalSince(pausedSince!) < pauseHold - 0.001 { np.state = .playing }
        return np
    }

    private func apply(_ np: NowPlaying?, _ newStatus: SourceStatus, from newSource: PlayerSource?) {
        let changed = newStatus != status
            || newSource != source
            || (np == nil) != (nowPlaying == nil)
            || (np.map { !$0.looksSame(as: nowPlaying) } ?? false)
        nowPlaying = np
        status = newStatus
        source = newSource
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
