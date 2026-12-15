import Foundation
import Testing
@testable import TurntableCore

/// A fake player: hands back queued replies in order.
final class FakePlayer: @unchecked Sendable {
    private let lock = NSLock()
    private var replies: [Result<String, Error>]
    init(_ replies: [Result<String, Error>]) { self.replies = replies }
    func next() throws -> String {
        try lock.withLock { replies.isEmpty ? .success("{}") : replies.removeFirst() }.get()
    }
}

@MainActor
@Suite("Polling the player")
struct NowPlayingMonitorTests {
    let playing = PlayerInfoParserTests.playing
    var paused: String {
        playing.replacingOccurrences(of: #""isPlaying":true,"isPaused":false"#, with: #""isPlaying":false,"isPaused":true"#)
    }

    var nextSong: String {
        playing.replacingOccurrences(of: #""videoId":"abc123""#, with: #""videoId":"next456""#)
    }
    func pausedVersion(_ json: String) -> String {
        json.replacingOccurrences(of: #""isPlaying":true,"isPaused":false"#, with: #""isPlaying":false,"isPaused":true"#)
    }

    func monitor(_ player: FakePlayer, running: Bool = true, now: @escaping @MainActor () -> Date = { Date() }) -> (NowPlayingMonitor, Counter) {
        let m = NowPlayingMonitor(fetch: { _ in try PlayerInfoParser.parse(player.next()) }, candidates: { running ? [.kaset] : [] }, now: now)
        let counter = Counter()
        m.onChange = { counter.value += 1 }
        return (m, counter)
    }

    @Test func estimatesPositionBetweenPolls() async {
        var clock = Date(timeIntervalSince1970: 1000)
        let player = FakePlayer([.success(playing), .success(paused)])
        let m = NowPlayingMonitor(fetch: { _ in try PlayerInfoParser.parse(player.next()) }, candidates: { [.kaset] }, now: { clock })
        await m.refresh()
        #expect(m.estimatedPosition() == 45.2)
        clock += 2.5
        #expect(abs(m.estimatedPosition()! - 47.7) < 1e-9)   // playing: the clock runs on
        await m.refresh()
        clock += 10
        #expect(m.estimatedPosition() == 45.2)                 // paused: it stays put
        m.stop()
    }

    @Test func pollsFastWhilePlayingAndSlowWhilePaused() async {
        var clock = Date(timeIntervalSince1970: 1000)
        let (m, _) = monitor(FakePlayer([.success(playing), .success(paused)]), now: { clock })
        #expect(await m.refresh() == PollPolicy.playing)
        #expect(m.status == .connected)
        clock += 1
        #expect(await m.refresh() == PollPolicy.paused)   // a pause where the song was: shown at once
        m.stop()
    }

    @Test func pollsFourTimesASecondWhileTheSceneIsWatched() async {
        let (m, _) = monitor(FakePlayer([.success(playing), .success(paused)]))
        m.watched = true
        #expect(await m.refresh() == PollPolicy.watched)
        #expect(await m.refresh() == PollPolicy.watched)
        m.stop()
    }

    @Test func onlyNotifiesWhenSomethingVisibleChanges() async {
        var clock = Date(timeIntervalSince1970: 1000)
        let later = playing.replacingOccurrences(of: #""position":45.2"#, with: #""position":46.2"#)
        let (m, changes) = monitor(FakePlayer([.success(playing), .success(later), .success(paused)]), now: { clock })
        await m.refresh()   // first song: change
        clock += 1
        await m.refresh()   // same song, one second later: no change
        clock += 1
        await m.refresh()   // paused: change
        #expect(changes.value == 2)
        m.stop()
    }

    @Test func aBlipWhileSeekingNeverShowsAsAPause() async {
        var clock = Date(timeIntervalSince1970: 1000)
        let seeked = paused.replacingOccurrences(of: #""position":45.2"#, with: #""position":150"#)
        let (m, changes) = monitor(FakePlayer([.success(playing), .success(seeked), .success(playing)]), now: { clock })
        await m.refresh()
        clock += 0.5
        await m.refresh()
        #expect(m.nowPlaying?.state == .playing)
        #expect(m.reportedState == .paused)
        clock += 0.5
        await m.refresh()
        #expect(m.nowPlaying?.state == .playing)
        #expect(changes.value == 1)   // only the first song: a seek is not a visible change
        m.stop()
    }

    @Test func aPauseAfterASeekShowsOnceItLasts() async {
        var clock = Date(timeIntervalSince1970: 1000)
        let seeked = paused.replacingOccurrences(of: #""position":45.2"#, with: #""position":150"#)
        let (m, _) = monitor(FakePlayer([.success(playing), .success(seeked), .success(seeked)]), now: { clock })
        await m.refresh()
        clock += 0.5
        await m.refresh()
        #expect(m.nowPlaying?.state == .playing)
        clock += 1
        await m.refresh()
        #expect(m.nowPlaying?.state == .paused)
        m.stop()
    }

    @Test func theNextSongLoadingKeepsTheRecordTurning() async {
        var clock = Date(timeIntervalSince1970: 1000)
        let loading = pausedVersion(nextSong)
        let (m, _) = monitor(FakePlayer([.success(playing), .success(loading), .success(loading), .success(loading),
                                         .success(nextSong)]), now: { clock })
        await m.refresh()
        for _ in 0..<3 {   // three seconds of "paused" while the new song loads
            clock += 1
            await m.refresh()
            #expect(m.nowPlaying?.track.id == "next456")
            #expect(m.nowPlaying?.state == .playing)
        }
        clock += 1
        await m.refresh()
        #expect(m.nowPlaying?.state == .playing)
        m.stop()
    }

    @Test func aNewSongThatStaysPausedShowsPausedInTheEnd() async {
        var clock = Date(timeIntervalSince1970: 1000)
        let loading = pausedVersion(nextSong)
        let (m, _) = monitor(FakePlayer([.success(playing)] + Array(repeating: .success(loading), count: 5)), now: { clock })
        await m.refresh()
        for _ in 0..<5 { clock += 1; await m.refresh() }
        #expect(m.nowPlaying?.state == .paused)
        m.stop()
    }

    @Test func aSongPausedWhenFirstSeenShowsPausedAtOnce() async {
        let (m, _) = monitor(FakePlayer([.success(paused)]))
        await m.refresh()
        #expect(m.nowPlaying?.state == .paused)
        m.stop()
    }

    @Test func stopsPollingWhenPlayerIsNotRunning() async {
        let (m, _) = monitor(FakePlayer([]), running: false)
        #expect(await m.refresh() == nil)
        #expect(m.status == .notRunning)
        #expect(m.nowPlaying == nil)
    }

    @Test func keepsTryingWhenPlayerJustLaunched() async {
        let (m, _) = monitor(FakePlayer([.failure(PlayerError.notRunning)]))
        #expect(await m.refresh() == PollPolicy.failed)
        m.stop()
    }

    @Test func permissionDeniedRetriesSlowly() async {
        let (m, _) = monitor(FakePlayer([.failure(PlayerError.notPermitted)]))
        #expect(await m.refresh() == PollPolicy.notPermitted)
        #expect(m.status == .notPermitted)
        m.stop()
    }

    @Test func quitClearsState() async {
        let (m, _) = monitor(FakePlayer([.success(playing)]))
        await m.refresh()
        #expect(m.nowPlaying != nil)
        m.sourceDidQuit()
        #expect(m.nowPlaying == nil)
        #expect(m.status == .notRunning)
    }

    @Test func badReplyKeepsLastSong() async {
        let (m, _) = monitor(FakePlayer([.success(playing), .success("Player not available")]))
        await m.refresh()
        #expect(await m.refresh() == PollPolicy.failed)
        #expect(m.nowPlaying?.track.title == "So What")
        m.stop()
    }
}

@MainActor final class Counter { var value = 0 }
